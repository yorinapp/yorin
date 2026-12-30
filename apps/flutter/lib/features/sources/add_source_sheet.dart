/// The Add sheet (iOS `SourcesAddSheet`): one box for everything. A pasted link is detected
/// ([AddLinkDetector]) and gets the one step it needs: a repository shows a preview and a pick list ("Add repo and
/// install N"), an add-on its card ("Install add-on"), a server its sign-in, a Mihon or Aniyomi repository is added
/// to the extensions on this device (or explained). A connected Yorin server is offered Mihon and CloudStream
/// repositories. Nothing is added until a button says so.
library;

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../design/haptics.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import 'package:yorin_extensions/yorin_extensions.dart' show ExtensionHostException;
import '../../sources/hosted/hosted_sources.dart';
import '../../sources/js/js_models.dart' show jsHostApiLevel;
import '../../sources/js/js_extension_manager.dart' show JsExtensionManager;
import '../../domain/sources/source_rows.dart';
import '../../sources/js/js_http.dart' show JsHttpRequest;
import '../../sources/mihon/content_warnings.dart';
import '../../sources/mihon/mihon_models.dart' show MihonInstalledExtension;
import '../../sources/js/js_sources_provider.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_repo.dart';
import '../../sources/mihon/local_runtime.dart' show localRuntimeActionsProvider;
import '../../sources/mihon/mihon_sources.dart';
import '../../sources/novel/novel_providers.dart';
import '../../sources/runtime/aix/method_channel_aix_runtime.dart' show AixJson;
import '../../sources/runtime/runtime_providers.dart' show aixRuntimeProvider;
import '../../sources/runtime/yorin_server/yorin_server_rules.dart' show RepoKind;
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart' show languageName;
import '../media_providers/core/nuvio_manifest.dart' show NuvioMediaType;
import '../media_providers/nuvio_plugins.dart' show NuvioRepositoryPreview;
import '../media_providers/providers.dart' show nuvioPluginsProvider;
import '../novels/books/book_server_sheet.dart' show showBookServerSheet;
import '../servers/jellyfin_hub.dart' show jellyfinHubProvider;
import '../servers/suwayomi_hub.dart' show suwayomiHubProvider;
import '../cloudstream_companion/companion_hub.dart' show cloudStreamCompanionProvider;
import '../cloudstream_companion/companion_logic.dart' show CloudStreamLinks;
import '../cloudstream_companion/companion_ui.dart' show showCloudStreamInstallSheet;
import '../servers/yorin_server_hub.dart' show CloudStreamRepoPreview, RepoOffer, yorinServerHubProvider;
import '../servers/cloudstream_repo_page.dart' show openCloudStreamRepo, openYorinServerPage;
import '../stremio/core/tv_discover_rows.dart' show TvDiscoverRows;
import '../stremio/data/stremio_hub.dart' show StremioAddonPreview, stremioHubProvider;
import '../stremio/ui/addons_ui.dart' show StremioAddonLogo;
import '../stremio/ui/tv_discover_model.dart' show TvDiscoverText, tvDiscoverPrefsProvider;
import 'add_link_detection.dart';
import 'repo_page_resolver.dart';
import 'install_queue.dart';
import 'repositories.dart';
import 'repository_siblings.dart';
import 'sheet_frame.dart';
import 'source_links.dart';
import 'source_widgets.dart';
import 'sources_catalog.dart';
import 'sources_logic.dart';
import 'pick_list.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Opens the Add sheet, with [link] filled in and checked (a tapped `tachiyomi://add-repo?url=…`, the clipboard).
Future<void> showAddSourceSheet(BuildContext context, {String link = '', VoidCallback? onChanged}) => showSourcesSheet<void>(
      context,
      title: context.l10n.browseAddTitle,
      heightFactor: 0.93,
      doneLabel: '',
      // iOS: the sheet has its own `NavigationStack`; "N more in these languages" pushes the repository's list inside it.
      navigates: true,
      // iOS: a `.cancellationAction` xmark, a glass circle in the tint colour. A bare [GlassIconButton] so the bar
      // does not put it on a second piece of glass; the sheet is on the root navigator.
      leading: GlassIconButton(
        icon: CupertinoIcons.xmark,
        symbol: 'xmark',
        iconSize: 17,
        color: context.palette.primary,
        semanticLabel: context.l10n.commonClose,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
      // iOS `openServer` and `openRepo`: the sheet closes, then the page that opened it shows the server or the
      // CloudStream repository.
      builder: (_) => AddSourceSheet(
        initialLink: link,
        onChanged: onChanged,
        openServer: (id) => openYorinServerPage(context, id),
        openRepo: (serverId, url) => openCloudStreamRepo(context, serverId: serverId, url: url),
      ),
    );

/// Whether Mihon and Aniyomi extensions can run on this device, and whether that is turned on (iOS
/// `LocalExtensionsHub.isInBuild`, `enabled`). Android has them on until turned off; the iPhone build has no runtime yet.
final deviceExtensionsProvider = Provider<({bool inBuild, bool enabled})>((ref) {
  return (inBuild: ref.watch(mihonSupportedProvider), enabled: ref.watch(localExtensionsEnabledProvider));
});

/// The sources of an Aidoku source list (`index.min.json`: `{"name", "sources": [{"id", "name", "version",
/// "iconURL", "downloadURL", "languages", "contentRating"}]}`), as MangaKit `AixSourceList` reads it.
({String name, List<CatalogEntry> items}) parseAidokuList(String body, Uri url, {required bool runnable, Set<String> installed = const {}}) {
  final Object? root;
  try {
    root = jsonDecode(body);
  } on FormatException {
    throw FormatException(currentL10n().browseNotAidokuList);
  }
  if (root is List) {
    final first = root.firstOrNull;
    if (first is Map && first['id'] != null && first['file'] != null && first['pkg'] == null) {
      throw FormatException(currentL10n().browseOldAidokuList);
    }
    throw FormatException(currentL10n().browseNotAidokuList);
  }
  if (root is! Map || root['sources'] is! List) throw FormatException(currentL10n().browseNotAidokuList);
  final listName = root['name'];
  final name = listName is String && listName.isNotEmpty ? listName : (url.host.isEmpty ? currentL10n().browseSourceList : url.host);
  final items = <CatalogEntry>[];
  for (final source in (root['sources'] as List).whereType<Map>()) {
    final entry = AixJson.entry(source.cast<String, Object?>(), listUrl: url, listName: name);
    if (entry == null) continue;
    items.add(aidokuCatalogEntry(entry, repository: url.toString(), runnable: runnable, installed: installed.contains(entry.info.id)));
  }
  return (name: name, items: items);
}

/// Where the sheet is.
sealed class _Stage {
  const _Stage();
}

class _Input extends _Stage {
  const _Input();
}

class _Detecting extends _Stage {
  const _Detecting();
}

class _Repo extends _Stage {
  const _Repo(this.preview);
  final RepoPreview preview;
}

class _Addon extends _Stage {
  const _Addon(this.preview);
  final StremioAddonPreview preview;
}

class _Server extends _Stage {
  const _Server(this.kind, this.url, this.name);
  final SourceLinkKind kind;
  final Uri url;
  final String name;
}

class _Message extends _Stage {
  const _Message(this.text);
  final String text;
}

/// The repository couldn't be read: Try again or Edit link.
class _Failed extends _Stage {
  const _Failed(this.message);
  final String message;
}

/// A Mihon or Aniyomi link while extensions on this device are off: the switch is needed.
class _NeedsExtensions extends _Stage {
  const _NeedsExtensions(this.text);
  final String text;
}

/// A repository found beside the one pasted (its other index files), with how many sources it lists.
class RepoSibling {
  const RepoSibling(this.kind, this.url, this.count);
  final SourceLinkKind kind;
  final Uri url;
  final int count;

  /// "This repository also has 12 anime and movie sources".
  String get message {
    final l10n = currentL10n();
    return switch (kind) {
      SourceLinkKind.mediaRepo => l10n.browseSiblingMedia(count),
      SourceLinkKind.novelRepo => l10n.browseSiblingBook(count),
      _ => l10n.browseSiblingManga(count),
    };
  }
}

/// A repository read for the sheet, not added yet (iOS `RepoPreview`).
class RepoPreview {
  const RepoPreview({
    required this.kind,
    required this.url,
    required this.name,
    required this.signed,
    required this.items,
    this.plugins = const [],
    this.siblings = const [],
    this.formatName,
    this.hostedFormat,
    this.localLink,
  });

  /// A Mihon or Aniyomi repository that runs on this device, added with this link.
  final String? localLink;
  final SourceLinkKind kind;
  final Uri url;

  /// `kotatsu`, `shosetsu` or `ireader` for a file or repository the host runs (sources step 4); null for the others.
  final String? hostedFormat;
  final String name;

  /// The foreign format's name ("Sora modules"), shown instead of the kind's label.
  final String? formatName;

  /// Checked by hash (true), not checked (false), or not applicable (null).
  final bool? signed;
  final List<CatalogEntry> items;
  final List<NuvioRepositoryPreview> plugins;
  final List<RepoSibling> siblings;

  RepoPreview withSiblings(List<RepoSibling> siblings) =>
      RepoPreview(kind: kind, url: url, name: name, signed: signed, items: items, plugins: plugins, siblings: siblings, formatName: formatName, hostedFormat: hostedFormat, localLink: localLink);

  RepoPreview withFormatName(String? formatName) =>
      RepoPreview(kind: kind, url: url, name: name, signed: signed, items: items, plugins: plugins, siblings: siblings, formatName: formatName, hostedFormat: hostedFormat, localLink: localLink);

  /// iOS `SourceRepoItem.formatLabel`.
  static String formatLabel(SourceLinkKind kind, [L10n? l10n]) {
    final t = l10n ?? currentL10n();
    return switch (kind) {
      SourceLinkKind.mangaRepo => t.browseFormatMangaRepo,
      SourceLinkKind.aidokuList => t.browseFormatAidokuList,
      SourceLinkKind.mediaRepo => t.browseFormatMediaRepo,
      SourceLinkKind.novelRepo => t.browseFormatBookRepo,
      SourceLinkKind.nuvioRepo => t.browseFormatNuvioRepo,
      SourceLinkKind.skystreamRepo => t.browseFormatSkyStreamRepo,
      _ => t.browseFormatRepo,
    };
  }
}

class AddSourceSheet extends ConsumerStatefulWidget {
  const AddSourceSheet({super.key, this.initialLink = '', this.onChanged, this.openServer, this.openRepo});
  final String initialLink;

  /// Opens a Yorin server's page (where its CloudStream extensions are installed); the sheet closes first.
  final void Function(int serverId)? openServer;

  /// Opens a CloudStream repository's extensions; the sheet closes first.
  final void Function(int serverId, String url)? openRepo;

  /// The page that opened the sheet reads again.
  final VoidCallback? onChanged;

  /// The kinds of link the box takes (iOS "The same box also takes").
  static List<String> takes(L10n l10n) => [
        l10n.browseTakesMangaRepos,
        l10n.browseTakesMediaRepos,
        l10n.browseTakesStremio,
        l10n.browseTakesAidoku,
        l10n.browseTakesBookPlugins,
        l10n.browseTakesNuvio,
        l10n.browseTakesOpds,
        l10n.browseTakesJellyfin,
        'Suwayomi',
      ];

  @override
  ConsumerState<AddSourceSheet> createState() => _AddSourceSheetState();
}

class _AddSourceSheetState extends ConsumerState<AddSourceSheet> {
  late final _link = TextEditingController(text: widget.initialLink);
  final _user = TextEditingController();
  final _password = TextEditingController();
  _Stage _stage = const _Input();
  final _ticked = ValueNotifier<Set<String>>({});
  final _search = TextEditingController();
  final _linkFocus = FocusNode();
  var _working = false;
  String? _error;
  var _showInDiscover = true;
  var _showsWhatToAdd = false;
  RepoOffer? _yorinOffer;
  var _yorinAdded = false;

  /// The pasted CloudStream repository's name and extensions, shown on the offer card.
  CloudStreamRepoPreview? _yorinPreview;
  var _yorinAdding = false;

  /// Bumped by every check, so a slow answer to an older one is dropped.
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    _link.addListener(_rebuild);
    _user.addListener(_rebuild);
    _ticked.addListener(_rebuild);
    if (widget.initialLink.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _detect());
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _link.dispose();
    _user.dispose();
    _password.dispose();
    _ticked.dispose();
    _search.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  /// Closes the whole sheet (iOS `dismiss()`), also from a page pushed inside it.
  void _close() {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _pasteOrCheck() async {
    if (_link.text.isEmpty) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      _link.text = data?.text ?? '';
    }
    await _detect();
  }

  // MARK: Detect

  Future<void> _detect() async {
    final text = _link.text.trim();
    if (text.isEmpty) return;
    final generation = ++_generation;
    _ticked.value = {};
    _search.clear();
    setState(() {
      _error = null;
      _yorinOffer = null;
      _yorinAdded = false;
      _yorinPreview = null;
      _stage = const _Detecting();
    });
    bool stale() => !mounted || generation != _generation;
    final detection = await ref.read(addLinkDetectorProvider).detect(text);
    if (stale()) return;
    if (!detection.isAddress) {
      setState(() => _stage = _Message('${context.l10n.browseNotWebAddress} ${AddLinkDetector.works(context.l10n)}'));
      return;
    }
    // A CloudStream repository on Android runs in the CloudStream add-on: added at once when it is installed,
    // otherwise the install sheet (native `SourcesViewModel.readCloudStream`).
    if (await _cloudStreamAddon(detection, generation)) return;
    if (stale()) return;
    final yorin = ref.read(yorinServerHubProvider.notifier);
    try {
      final stage = await _open(detection);
      if (stale()) return;
      setState(() {
        _stage = stage;
        if (stage is _Repo) _ticked.value = _seedTicks(stage.preview);
      });
      final offer = await yorin.offer(detection.text);
      final preview = offer?.kind == RepoKind.cloudstream ? await yorin.cloudStreamPreview(offer!.url) : null;
      if (stale()) return;
      setState(() {
        _yorinOffer = offer;
        _yorinPreview = preview;
      });
      final target = detection.target;
      if (detection.siblings.isNotEmpty && target != null && stage is _Repo) {
        await _attachSiblings(detection.siblings, target, generation);
      }
    } catch (error) {
      if (stale()) return;
      setState(() => _stage = _Failed(installErrorText(error)));
      final offer = await yorin.offer(detection.text);
      final preview = offer?.kind == RepoKind.cloudstream ? await yorin.cloudStreamPreview(offer!.url) : null;
      if (!stale()) {
        setState(() {
          _yorinOffer = offer;
          _yorinPreview = preview;
        });
      }
    }
  }

  /// Handles a CloudStream repository link with the CloudStream add-on. True when it took the link (the sheet closed,
  /// was dismissed or says why it could not add it).
  Future<bool> _cloudStreamAddon(LinkDetection detection, int generation) async {
    final companion = ref.read(cloudStreamCompanionProvider.notifier);
    if (!companion.supported) return false;
    final text = detection.target?.toString() ?? detection.text;
    final isCloudStreamScheme = CloudStreamLinks.isCloudStreamLink(detection.text);
    if (detection.kind != SourceLinkKind.skystreamRepo && !isCloudStreamScheme) return false;
    final info = await companion.readLink(isCloudStreamScheme ? detection.text : text);
    if (!mounted || generation != _generation) return true;
    if (info == null) {
      if (!isCloudStreamScheme) return false;
      setState(() => _stage = _Message(context.l10n.browseCsAddFailed));
      return true;
    }
    if (ref.read(cloudStreamCompanionProvider).installed) {
      try {
        await companion.addRepository(info.url);
        widget.onChanged?.call();
        _close();
      } on Object catch (error) {
        if (mounted && generation == _generation) setState(() => _stage = _Message('$error'));
      }
      return true;
    }
    setState(() => _stage = const _Input());
    final added = await showCloudStreamInstallSheet(context, info);
    if (!mounted) return true;
    if (added) {
      widget.onChanged?.call();
      _close();
    }
    return true;
  }

  Future<_Stage> _open(LinkDetection detection) async {
    final l10n = context.l10n;
    final text = detection.target?.toString() ?? detection.text;
    final address = detection.target;
    if (detection.notice != null) return _Message(detection.notice!);
    // Kotatsu parsers, Shosetsu and IReader repositories (sources step 4): the Android host and iOS's shared Kotlin host
    // run them; a device without `hosted.*` says so.
    final hostedFormat = detection.format;
    if (hostedFormat != null && HostedFormats.all.contains(hostedFormat)) {
      final name = detection.formatInfo?.name ?? hostedFormat;
      if (!HostedFormats.supportedHere) return _Message(HostedFormats.notOnIphone(name));
      // IReader on iOS: entries with a `js` bundle run through the JS shim (no JVM needed), so that path goes first;
      // the shared host is only for an index of APK/JAR-only entries, and only while it is on and answers.
      if (hostedFormat == HostedFormats.ireader && defaultTargetPlatform == TargetPlatform.iOS && address != null) {
        final js = await _repoPreview(detection.kind, address, text, body: detection.body);
        final jsPreview = js.withFormatName(name);
        if (jsPreview.items.any((e) => e.runnable) || !ref.read(mihonEnabledProvider)) return _Repo(jsPreview);
        try {
          return _Repo(await _hostedPreview(hostedFormat, detection));
        } on ExtensionHostException catch (_) {
          return _Repo(jsPreview);
        }
      }
      return _Repo(await _hostedPreview(hostedFormat, detection));
    }
    // A format that doesn't run on this device says so, in the contract's words, and adds nothing.
    if (detection.formatMissing) return _Message(detection.formatInfo!.message);
    switch (detection.kind) {
      case SourceLinkKind.unsupported:
        final family = RepositoryLinkCheck.familyOfUrl(text);
        // Mihon and Aniyomi repositories run on this device when extensions on it are on: they join the Extension
        // repositories of Manga or Anime, like any other.
        final device = ref.read(deviceExtensionsProvider);
        final onAndroid = defaultTargetPlatform == TargetPlatform.android;
        if (device.inBuild && (device.enabled || onAndroid)) {
          try {
            return _Repo(await _devicePreview(text, address));
          } catch (error) {
            // Android runs both families, so a failure is the real reason (network, not a repository, a format it
            // can't read), never the iPhone's "runs through a server" text.
            if (onAndroid) return _Failed(installErrorText(error));
            // Explained below, as when the runtime can't take it.
          }
        }
        if (defaultTargetPlatform == TargetPlatform.iOS && device.inBuild && !device.enabled && family != null) {
          return _NeedsExtensions(
            l10n.browseNeedsDeviceExtensions(_device),
          );
        }
        if (onAndroid) return _Message(l10n.browseCouldNotReadRepo('extensions can not run in this build'));
        return _Message(RepositoryLinkCheck.message(family ?? ApkFamily.mihon));
      case SourceLinkKind.unknown:
        if (address != null && address.scheme.startsWith('http')) {
          // A link that didn't answer at all is an error to try again, not an unknown kind.
          if (detection.body == null) {
            if (await _failureOf(address) case final message?) return _Failed(message);
          }
          return const _Message(SourceNotices.noIndex);
        }
        return _Message('${l10n.browseUnknownLink} ${AddLinkDetector.works(context.l10n)}');
      case SourceLinkKind.stremioAddon:
        return _Addon(await ref.read(stremioHubProvider.notifier).preview(text));
      case SourceLinkKind.jellyfinServer || SourceLinkKind.opdsServer || SourceLinkKind.suwayomiServer:
        if (address == null) return const _Input();
        return _Server(detection.kind, address, address.host.isEmpty ? l10n.browseServer : address.host);
      default:
        if (address == null) return const _Input();
        final preview = await _repoPreview(detection.kind, address, text, body: detection.body);
        final shim = const {'sora', 'hayase', 'paperback', 'mana', 'suwatte', 'seanime', 'ireader'}.contains(detection.format);
        return _Repo(shim ? preview.withFormatName(detection.formatInfo?.name) : preview);
    }
  }

  /// Why [address] can't be read, in words; null when it answers.
  Future<String?> _failureOf(Uri address) async {
    final l10n = context.l10n;
    try {
      final response = await ref
          .read(jsRepoTransportProvider)
          .send(JsHttpRequest(url: address, headers: const {'Cache-Control': 'no-cache'}))
          .timeout(const Duration(seconds: 8));
      return response.status >= 400 ? l10n.browseSiteAnswered(response.status) : null;
    } catch (error) {
      return installErrorText(error);
    }
  }

  /// A Mihon or Aniyomi repository that runs on this device: what it offers, before it is added.
  Future<RepoPreview> _devicePreview(String text, Uri? address) async {
    final link = DeviceRepositoryLink.normalise(text);
    final repository = await ref.read(mihonExtensionsProvider).repository(link, fresh: true);
    final installed = {for (final e in ref.read(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[]) e.pkgName: e};
    final url = address ?? Uri.parse(link);
    final anime = repository.extensions.any((e) => e.isAnime) && !repository.extensions.any((e) => !e.isAnime);
    final seen = <String>{};
    return RepoPreview(
      kind: anime ? SourceLinkKind.mediaRepo : SourceLinkKind.mangaRepo,
      url: url,
      name: repository.name.isEmpty ? repositoryLabel(url) : repository.name,
      signed: repository.signingKey != null,
      localLink: link,
      items: [
        for (final ext in repository.extensions)
          if (seen.add(ext.pkg))
            CatalogEntry(
              id: 'mihon:${ext.pkg}',
              runtime: CatalogRuntime.mihon,
              pkg: ext.pkg,
              name: ext.displayName,
              lang: ext.lang,
              versionName: ext.versionName,
              repository: link,
              tabs: {ext.isAnime ? SourcesTab.anime : SourcesTab.manga},
              iconUrl: ext.iconUrl,
              installed: installed.containsKey(ext.pkg),
              runnable: ext.isSupportedLib,
              nsfw: ContentWarnings.isFlagged(ext.contentWarning),
              mihon: ext,
              mihonRepository: repository,
            ),
      ],
    );
  }

  /// What a Kotatsu parsers file or a Shosetsu or IReader repository offers, from the host.
  Future<RepoPreview> _hostedPreview(String format, LinkDetection detection) async {
    final address = detection.target ?? Uri.parse(detection.text);
    final name = detection.formatInfo?.name ?? format;
    final installedPkgs = {for (final e in ref.read(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[]) e.pkgName};
    if (format == HostedFormats.kotatsu) {
      final file = address.pathSegments.isEmpty ? 'parsers.jar' : address.pathSegments.last;
      final label = file.replaceFirst(RegExp(r'\.jar$', caseSensitive: false), '');
      final pkg = 'kotatsu:${label.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
      return RepoPreview(
        kind: SourceLinkKind.unsupported,
        url: address,
        name: label,
        signed: null,
        formatName: name,
        hostedFormat: format,
        items: [
          CatalogEntry(
            id: 'hosted:kotatsu:$address',
            runtime: CatalogRuntime.hosted,
            pkg: pkg,
            name: label,
            lang: 'all',
            versionName: '',
            repository: address.toString(),
            tabs: const {SourcesTab.manga},
            installed: installedPkgs.contains(pkg),
            hosted: HostedOffer(format: format, url: address.toString()),
            detail: 'Parsers file',
          ),
        ],
      );
    }
    final listing = await ref.read(hostedSourcesProvider).repository(format, address.toString());
    final repo = HostedRepoRef(format, address.toString());
    return RepoPreview(
      kind: SourceLinkKind.unsupported,
      url: address,
      name: listing.name.isEmpty ? repositoryLabel(address) : listing.name,
      signed: null,
      formatName: name,
      hostedFormat: format,
      items: [for (final e in listing.entries) hostedCatalogEntry(e, repo, installed: e.installed || installedPkgs.contains(e.pkg))],
    );
  }

  static String get _device => defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'other';

  Future<RepoPreview> _repoPreview(SourceLinkKind kind, Uri address, String text, {String? body}) async {
    final l10n = context.l10n;
    final name = repositoryLabel(address);
    switch (kind) {
      case SourceLinkKind.mangaRepo:
        final manager = await ref.read(jsExtensionManagerProvider.future);
        final index = await manager.fetchIndex(address.toString());
        final installed = ref.read(jsExtensionsProvider).value?.installed ?? const {};
        final items = [
          for (final info in index)
            CatalogEntry(
              id: 'js:${info.pkg}',
              runtime: CatalogRuntime.js,
              pkg: info.pkg,
              name: info.name,
              lang: info.lang,
              versionName: info.versionName,
              repository: address.toString(),
              tabs: const {SourcesTab.manga},
              iconUrl: info.iconUrl(address).toString(),
              installed: installed.containsKey(info.pkg),
              runnable: info.api <= jsHostApiLevel,
              nsfw: info.nsfw,
              js: info,
              detail: '${languageName(info.lang)} · ${info.versionName}',
            ),
        ];
        return RepoPreview(kind: kind, url: address, name: name, signed: true, items: items);
      case SourceLinkKind.aidokuList:
        final runtime = ref.read(aixRuntimeProvider);
        final text = body ?? await fetchLinkText(ref.read(jsRepoTransportProvider), address);
        if (text == null) throw Exception(l10n.browseCouldNotReach);
        final installed = {for (final s in (await runtime.installed()).sources) s.id};
        final list = parseAidokuList(text, address, runnable: runtime.isSupported, installed: installed);
        return RepoPreview(kind: kind, url: address, name: list.name, signed: null, items: list.items);
      case SourceLinkKind.mediaRepo:
        final manager = await ref.read(mediaSourceManagerProvider.future);
        final index = await manager.fetchIndex(address, reload: true);
        final installed = {for (final s in manager.installedSources()) s.id};
        final installedShims = (await ref.read(jsExtensionManagerProvider.future)).state.installed;
        for (final e in index.entries) {
          final shim = e.mangaShimFormat;
          if (shim != null && installedShims.containsKey(JsExtensionManager.shimPackage(shim, e.scriptId))) installed.add(e.id);
        }
        return RepoPreview(
          kind: kind,
          url: address,
          name: index.name.isEmpty ? name : index.name,
          signed: index.format == MediaRepoFormat.shiori,
          items: [for (final e in index.entries) mediaCatalogEntry(e, installed: installed.contains(e.id))],
        );
      case SourceLinkKind.novelRepo:
        final manager = await ref.read(novelSourceManagerProvider.future);
        final index = await manager.fetchIndex(address);
        final installed = {for (final p in manager.installed().valid) p.pluginId};
        return RepoPreview(
          kind: kind,
          url: address,
          name: index.name.isEmpty ? name : index.name,
          signed: null,
          items: [for (final e in index.entries) novelCatalogEntry(e, installed: installed.contains(e.pluginId))],
        );
      case SourceLinkKind.nuvioRepo || SourceLinkKind.skystreamRepo:
        final plugins = await ref.read(nuvioPluginsProvider.future);
        final previews = <NuvioRepositoryPreview>[];
        Object? failure;
        for (final attempt in await plugins.previews(text)) {
          if (attempt.preview case final preview?) {
            previews.add(preview);
          } else {
            failure = attempt.error;
          }
        }
        if (previews.isEmpty) {
          throw failure ?? Exception(RepositoryLinkCheck.message(null, field: RepositoryField.plugins));
        }
        final items = [
          for (final preview in previews)
            for (final entry in preview.manifest.providers)
              CatalogEntry(
                id: 'provider:${preview.url}|${entry.id}',
                runtime: CatalogRuntime.provider,
                pkg: entry.id,
                name: entry.name,
                lang: 'all',
                versionName: entry.version ?? '',
                repository: preview.url,
                tabs: const {SourcesTab.anime, SourcesTab.moviesTV},
                runnable: plugins.usable(entry),
                providerRepository: preview.url,
                detail: [
                  if (entry.version != null) 'v${entry.version}',
                  if (entry.supportedTypes.isNotEmpty)
                    [for (final t in entry.supportedTypes) t == NuvioMediaType.movie ? l10n.browseNuvioMovies : l10n.browseNuvioTV].join(' ${l10n.browseAnd} '),
                ].join(' · '),
              ),
        ];
        // The label comes from what the repository actually is, not from its address.
        final actual = previews.first.manifest.isSkyStream ? SourceLinkKind.skystreamRepo : SourceLinkKind.nuvioRepo;
        return RepoPreview(kind: actual, url: address, name: previews.first.manifest.name, signed: null, items: items, plugins: previews);
      default:
        throw Exception(RepositoryLinkCheck.message(null, field: RepositoryField.plugins));
    }
  }

  /// Looks for the other repositories beside the one on screen and lists the ones that exist.
  Future<void> _attachSiblings(List<SiblingCandidate> candidates, Uri primary, int generation) async {
    final found = await ref.read(addLinkDetectorProvider).probeRepositories(candidates);
    final siblings = <RepoSibling>[];
    for (final (kind, url) in found) {
      try {
        final preview = await _repoPreview(kind, url, url.toString());
        if (preview.items.isNotEmpty) siblings.add(RepoSibling(kind, url, preview.items.length));
      } catch (_) {
        // A sibling that can't be read is not offered.
      }
    }
    if (!mounted || generation != _generation || siblings.isEmpty) return;
    final stage = _stage;
    if (stage is! _Repo || stage.preview.url != primary) return;
    setState(() => _stage = _Repo(stage.preview.withSiblings(siblings)));
  }

  SourcePickList _list(List<CatalogEntry> items) => SourcePickList.make(
        [for (final e in items) pickOf(e)],
        languages: ref.read(languageOrderProvider),
        showEvery: ref.read(showEveryLanguageProvider),
      );

  /// Your languages' popular sources are ticked; a short list ticks all of it; a plugin repo ticks every provider
  /// that runs.
  Set<String> _seedTicks(RepoPreview preview) {
    if (preview.kind == SourceLinkKind.nuvioRepo || preview.kind == SourceLinkKind.skystreamRepo) {
      return {for (final e in preview.items) if (e.runnable) e.id};
    }
    return _list(preview.items).seed;
  }

  // MARK: Actions

  Future<void> _addRepository(RepoPreview preview, {required bool install}) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final chosen =
          install ? [for (final e in preview.items) if (_ticked.value.contains(e.id) && !e.installed && e.runnable) e] : const <CatalogEntry>[];
      final repositories = ref.read(sourceRepositoriesProvider);
      // Read before the awaits: the sheet may be closed by the time the repository is added.
      final queue = ref.read(installQueueProvider.notifier);
      if (preview.localLink case final link?) {
        await repositories.addDeviceRepository(link);
      } else if (preview.hostedFormat != null) {
        // A Shosetsu or IReader repository is kept for later; a Kotatsu parsers file is only installed.
        if (preview.hostedFormat != HostedFormats.kotatsu) {
          await repositories.rememberHostedRepository(preview.hostedFormat!, preview.url.toString());
        }
      } else if (preview.kind == SourceLinkKind.nuvioRepo || preview.kind == SourceLinkKind.skystreamRepo) {
        final plugins = await ref.read(nuvioPluginsProvider.future);
        for (final plugin in preview.plugins) {
          await plugins.add(url: plugin.url, manifest: plugin.manifest, text: plugin.text);
        }
        if (install) {
          final wanted = {for (final e in chosen) e.id};
          for (final item in preview.items) {
            if (item.runnable && !wanted.contains(item.id) && item.providerRepository != null) {
              plugins.setEnabled(repoUrl: item.providerRepository!, id: item.pkg, on: false);
            }
          }
        }
      } else if (preview.kind == SourceLinkKind.aidokuList) {
        // Without the Aidoku runtime (`yorin_aix`) nothing in the list can run here: say so, rather than the hint to
        // paste an Aidoku list the user just pasted.
        if (!ref.read(aixRuntimeProvider).isSupported) {
          throw Exception(context.l10n.browseAidokuUnsupported);
        }
        if (await repositories.addRepository(preview.url, preview.kind) case final message?) {
          if (mounted) setState(() => _error = message);
          Haptics.play(HapticEvent.failure);
          return;
        }
      } else if (await repositories.addRepository(preview.url, preview.kind) case final message?) {
        if (mounted) setState(() => _error = message);
        Haptics.play(HapticEvent.failure);
        return;
      }
      // The repository's other index files, found when it was checked. A failure here doesn't undo the repository.
      for (final sibling in preview.siblings) {
        await repositories.addRepository(sibling.url, sibling.kind);
      }
      queue.enqueue([for (final e in chosen) if (e.runtime != CatalogRuntime.provider) e]);
      Haptics.play(HapticEvent.success);
      widget.onChanged?.call();
      _close();
    } catch (error) {
      if (mounted) setState(() => _error = installErrorText(error));
      Haptics.play(HapticEvent.failure);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _installAddon(StremioAddonPreview preview) async {
    setState(() => _working = true);
    try {
      await ref.read(stremioHubProvider.notifier).install(preview);
      if (!_showInDiscover) {
        final discover = ref.read(tvDiscoverPrefsProvider.notifier);
        for (final catalog in preview.manifest.catalogs) {
          final row = TvDiscoverRows.rowId(preview.manifest.id, catalog);
          if (row != null && !ref.read(tvDiscoverPrefsProvider).hidden.contains(row)) discover.toggle(row);
        }
      }
      Haptics.play(HapticEvent.success);
      widget.onChanged?.call();
      _close();
    } catch (error) {
      if (mounted) setState(() => _error = installErrorText(error));
      Haptics.play(HapticEvent.failure);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _addServer(_Server server) async {
    if (server.kind == SourceLinkKind.opdsServer) {
      await showBookServerSheet(
        context,
        initialAddress: server.url.toString(),
        saved: () {
          widget.onChanged?.call();
          _close();
        },
      );
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final address = server.url.toString();
      if (server.kind == SourceLinkKind.jellyfinServer) {
        await ref.read(jellyfinHubProvider.notifier).add(address: address, username: _user.text, password: _password.text);
      } else {
        await ref.read(suwayomiHubProvider.notifier).add(name: '', address: address, username: _user.text, password: _password.text);
      }
      Haptics.play(HapticEvent.success);
      widget.onChanged?.call();
      _close();
    } catch (error) {
      if (mounted) setState(() => _error = installErrorText(error));
      Haptics.play(HapticEvent.failure);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _addToYorinServer(RepoOffer offer) async {
    setState(() => _yorinAdding = true);
    try {
      await ref.read(yorinServerHubProvider.notifier).add(offer);
      if (mounted) {
        setState(() {
          _yorinAdded = true;
          _error = null;
        });
      }
      widget.onChanged?.call();
    } catch (error) {
      if (mounted) setState(() => _error = installErrorText(error));
    } finally {
      if (mounted) setState(() => _yorinAdding = false);
    }
  }

  // MARK: Build

  @override
  Widget build(BuildContext context) {
    final stage = _stage;
    final offer = _yorinOffer;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700 && MediaQuery.sizeOf(context).shortestSide >= 600;
        final bottom = _buttons(stage, wide);
        return Column(
      children: [
        Expanded(
          child: wide && stage is _Repo ? _columns(context, stage.preview) : ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _field(context),
              ...switch (stage) {
                _Input() => [
                    _hint(context, context.l10n.browseAddHint),
                    _takes(context),
                    _whatToAdd(context),
                  ],
                _Detecting() => const [SourcePickSkeleton()],
                _Repo(:final preview) => _repoView(context, preview),
                _Addon(:final preview) => _addonView(context, preview),
                _Server() => _serverView(context, stage),
                _NeedsExtensions(:final text) => [
                    _messageLine(context, text),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SourcesPrimaryButton(
                        label: context.l10n.browseTurnOnDeviceExtensions(_device),
                        onPressed: () async {
                          // iOS `localExtensions.setEnabled(true)`, then the link is detected again and added.
                          await ref.read(localRuntimeActionsProvider).setEnabled(true);
                          await _detect();
                        },
                      ),
                    ),
                  ],
                // A repository a Yorin server takes is described on its card instead.
                _Message(:final text) => offer == null ? [_messageLine(context, text), _takes(context)] : const <Widget>[],
                _Failed(:final message) => offer != null
                    ? const <Widget>[]
                    : [
                        SourcePickError(
                          message: message,
                          retry: _detect,
                          edit: () {
                            setState(() => _stage = const _Input());
                            _linkFocus.requestFocus();
                          },
                        ),
                      ],
              },
              if (offer != null) _yorinOfferCard(context, offer),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _labelLine(_error!, CupertinoIcons.exclamationmark_triangle_fill, CupertinoColors.systemOrange, IosType.footnote),
                ),
            ],
          ),
        ),
        ?bottom,
      ],
        );
      },
    );
  }

  // MARK: Field

  Widget _field(BuildContext context) {
    final palette = context.palette;
    final secondary = secondaryLabel(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Container(
        height: 46,
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: ShapeDecoration(
          color: palette.onSurface.withValues(alpha: 0.08),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.link, size: 17, color: secondary),
            const SizedBox(width: 8),
            Expanded(
              child: CupertinoTextField(
                controller: _link,
                focusNode: _linkFocus,
                placeholder: context.l10n.browseAddPlaceholder,
                placeholderStyle: IosType.body.copyWith(color: tertiaryLabel(context)),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                decoration: null,
                padding: EdgeInsets.zero,
                style: IosType.body.copyWith(color: palette.onSurface),
                onSubmitted: (_) => _detect(),
              ),
            ),
            const SizedBox(width: 8),
            // iOS: Check runs detect without touching focus, so the keyboard stays up. Part of the field's tap
            // region, so the tap is not a tap outside it.
            TextFieldTapRegion(
              // `Button(link.isEmpty ? "Paste" : "Check")`: a button for VoiceOver and the UI tests.
              child: Semantics(
                container: true,
                button: true,
                onTap: _pasteOrCheck,
                child: GestureDetector(
                onTap: _pasteOrCheck,
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: palette.onSurface.withValues(alpha: 0.1),
                    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(_link.text.isEmpty ? context.l10n.browsePaste : context.l10n.browseCheck, style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
                ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
        child: Text(text, style: IosType.footnote.copyWith(color: secondaryLabel(context))),
      );

  /// Source lists' "What can I add here?" (iOS `DisclosureGroup`, Android's folded text): which links work on this
  /// platform and where the others go. Folded until asked for.
  Widget _whatToAdd(BuildContext context) {
    final l10n = context.l10n;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final lines = android
        ? [
            (CupertinoIcons.checkmark_circle_fill, CupertinoColors.systemGreen, l10n.browseWhatToAddMihonRepos),
            (CupertinoIcons.checkmark_circle_fill, CupertinoColors.systemGreen, l10n.browseWhatToAddAniyomiRepos),
            (CupertinoIcons.xmark_circle, CupertinoColors.systemRed, l10n.browseWhatToAddAidokuNotHere),
          ]
        : [
            (CupertinoIcons.checkmark_circle_fill, CupertinoColors.systemGreen, l10n.browseWhatToAddYorinRepos),
            (CupertinoIcons.checkmark_circle_fill, CupertinoColors.systemGreen, l10n.browseWhatToAddAidoku),
            (CupertinoIcons.arrow_right_circle, secondaryLabel(context), l10n.browseWhatToAddMihonViaSuwayomi),
            (CupertinoIcons.xmark_circle, CupertinoColors.systemRed, l10n.browseWhatToAddAniyomiAndroidOnly),
            (CupertinoIcons.arrow_right_circle, secondaryLabel(context), l10n.browseWhatToAddAddonsPlugins),
          ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _showsWhatToAdd,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showsWhatToAdd = !_showsWhatToAdd),
              child: Row(
                children: [
                  Expanded(child: Text(l10n.browseWhatToAdd, style: IosType.subheadline.copyWith(color: context.palette.primary))),
                  Icon(_showsWhatToAdd ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right, size: 14, color: context.palette.primary),
                ],
              ),
            ),
          ),
          if (_showsWhatToAdd)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (icon, color, text) in lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _labelLine(text, icon, color, IosType.footnote, textColor: secondaryLabel(context)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _takes(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SourcesSectionLabel(context.l10n.browseTakesHeader),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final name in AddSourceSheet.takes(context.l10n))
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
                  child: Center(
                    widthFactor: 1,
                    child: Text(name, style: IosType.footnote.copyWith(fontWeight: FontWeight.w500, color: secondaryLabel(context))),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// SwiftUI's `Label`: the icon centred on the first line, 10 points before the text.
  Widget _labelLine(String text, IconData icon, Color color, TextStyle style, {Color? textColor}) {
    final size = (style.fontSize ?? 15) + 1;
    final line = (style.fontSize ?? 15) * (style.height ?? 1.2);
    return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: EdgeInsets.only(top: ((line - size) / 2).clamp(0, 8)), child: Icon(icon, size: size, color: color)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: style.copyWith(color: textColor ?? color))),
        ],
      );
  }

  /// iOS `.message`: `Label(text, systemImage: "info.circle")`, subheadline, secondary.
  Widget _messageLine(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.all(20),
        child: _labelLine(text, CupertinoIcons.info_circle, secondaryLabel(context), IosType.subheadline),
      );

  Widget _card(BuildContext context, {required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) =>
      SourcesCard(padding: padding, child: child);

  // MARK: Repo

  bool _isAdded(RepoPreview preview) {
    if (preview.hostedFormat == HostedFormats.kotatsu) return false;
    final known = [
      for (final repo in ref.watch(repoItemsProvider)) repo.url,
      ...ref.watch(mihonRepoUrlsProvider),
      ...ref.watch(aidokuListUrlsProvider),
    ].map(SourcesLogic.repositoryKey);
    return known.contains(SourcesLogic.repositoryKey(preview.localLink ?? preview.url.toString()));
  }

  SourcePickActions _pickActions(RepoPreview preview, bool added) {
    final entries = {for (final e in preview.items) e.id: e};
    return SourcePickActions(
      added: added,
      entries: entries,
      toggle: (group) {
        final next = {..._ticked.value};
        group.isTicked(next) ? next.removeAll([for (final p in group.picks) p.id]) : next.addAll(group.ids);
        _ticked.value = next;
        Haptics.play(HapticEvent.selection);
      },
      get: (group) => ref
          .read(installQueueProvider.notifier)
          .enqueue([for (final id in group.ids) if (entries[id] case final e? when e.runtime != CatalogRuntime.provider) e]),
    );
  }

  String _format(BuildContext context, RepoPreview preview) {
    if (preview.localLink != null) {
      return preview.kind == SourceLinkKind.mediaRepo ? context.l10n.browseAniyomiExtensions : context.l10n.browseMihonExtensions;
    }
    return preview.formatName ?? RepoPreview.formatLabel(preview.kind, context.l10n);
  }

  Widget _selectAll(BuildContext context, SourcePickList list) {
    final accent = context.palette.readableAccent(context.palette.background);
    final count = list.shown.where((g) => g.ids.isNotEmpty).length;
    return SourcesSectionLabel(
      context.l10n.browsePickWhatToInstall,
      trailing: GestureDetector(
        onTap: count == 0 ? null : () => _ticked.value = {for (final g in list.shown) ...g.ids},
        child: Text(
          context.l10n.browseSelectAll(count),
          style: IosType.footnote.semibold.copyWith(color: count == 0 ? accent.withValues(alpha: 0.4) : accent),
        ),
      ),
    );
  }

  /// The siblings found beside it and the unverified note.
  List<Widget> _notes(BuildContext context, RepoPreview preview) => [
        if (preview.siblings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final sibling in preview.siblings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _labelLine(sibling.message, CupertinoIcons.plus_circle_fill, context.palette.onSurface, IosType.footnote.copyWith(fontWeight: FontWeight.w500)),
                  ),
                Text(context.l10n.browseAddingAddsThese, style: IosType.footnote.copyWith(color: secondaryLabel(context))),
              ],
            ),
          ),
        if (preview.signed == false) _hint(context, context.l10n.browseUnverifiedHint),
      ];

  /// The first rows, then a way to the whole list (and the other languages).
  Widget _rows(BuildContext context, RepoPreview preview, SourcePickList list, SourcePickActions actions, {required int limit}) {
    final shown = list.shown.take(limit).toList();
    final remaining = list.shown.length - shown.length;
    final secondary = secondaryLabel(context);
    return SourcePickCard(
      groups: shown,
      ticked: _ticked.value,
      actions: actions,
      footer: [
        if (remaining > 0 || list.hiddenEntries > 0)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).push(
              YorinPageRoute<void>(builder: (_) => SourcePickPage(title: preview.name, list: list, ticked: _ticked, actions: actions)),
            ),
            child: SizedBox(
              height: 46,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        remaining > 0 ? context.l10n.browseMoreInYourLanguages(remaining) : context.l10n.browseMoreInOtherLanguages(list.hiddenEntries),
                        style: IosType.subheadline.copyWith(color: secondary),
                      ),
                    ),
                    Icon(CupertinoIcons.chevron_right, size: 13, weight: 600, color: tertiaryLabel(context)),
                  ],
                ),
              ),
            ),
          ),
        if (preview.items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(context.l10n.browseRepoNoSources, style: IosType.subheadline.copyWith(color: secondary)),
          ),
      ],
    );
  }

  Widget _padded(Widget child, {double top = 0}) => Padding(padding: EdgeInsets.fromLTRB(16, top, 16, 0), child: child);

  List<Widget> _repoView(BuildContext context, RepoPreview preview) {
    final list = _list(preview.items);
    final added = _isAdded(preview);
    final actions = _pickActions(preview, added);
    return [
      _repoCard(context, preview, list),
      if (added) _padded(SourcePickAddedBanner(installed: list.all.where((g) => g.installed).length), top: 12),
      ..._notes(context, preview),
      _selectAll(context, list),
      Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), child: SourceLanguageChips(list: list)),
      _padded(_rows(context, preview, list, actions, limit: 6)),
    ];
  }

  /// iPad: the link, the repository and its languages on the left; the pick list with search on the right.
  Widget _columns(BuildContext context, RepoPreview preview) {
    final list = _list(preview.items);
    final added = _isAdded(preview);
    final actions = _pickActions(preview, added);
    final text = _search.text.trim().toLowerCase();
    final shown = text.isEmpty
        ? list
        : SourcePickList(shown: [for (final g in list.all) if (g.name.toLowerCase().contains(text)) g], entries: list.entries);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 300,
          child: ListView(
            children: [
              _field(context),
              _repoCard(context, preview, list),
              SourcesSectionLabel(context.l10n.browseLanguageSection),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: SourceLanguageChips(list: list)),
              ..._notes(context, preview),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (added) _padded(SourcePickAddedBanner(installed: list.all.where((g) => g.installed).length), top: 8),
              _selectAll(context, list),
              SourcePickSearchField(controller: _search, count: list.entries, onChanged: (_) => setState(() {})),
              const SizedBox(height: 8),
              _padded(_rows(context, preview, shown, actions, limit: 7)),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _labelLine(_error!, CupertinoIcons.exclamationmark_triangle_fill, CupertinoColors.systemOrange, IosType.footnote),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _repoCard(BuildContext context, RepoPreview preview, SourcePickList list) {
    final palette = context.palette;
    final signed = preview.signed;
    final line = [
      context.l10n.browseRepoFormatLine(_format(context, preview), list.entries),
      if (list.languageCount > 0) context.l10n.browseLanguagesCount(list.languageCount),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: _card(
        context,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SourceIconView(name: preview.name, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(preview.name, style: IosType.headline.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 2),
                      Text(line, style: IosType.caption.copyWith(color: secondaryLabel(context))),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (signed != null)
                  _FactChip(
                    text: signed ? context.l10n.browseSigned : context.l10n.browseUnverified,
                    icon: signed ? CupertinoIcons.checkmark : CupertinoIcons.exclamationmark_triangle_fill,
                    tint: signed ? CupertinoColors.systemGreen : CupertinoColors.systemOrange,
                  ),
                _FactChip(text: context.l10n.browseWorksOn(_worksOn(context)), tint: secondaryLabel(context)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// iOS "Works on iPhone" or "iPad"; on Android the phone or tablet.
  static String _worksOn(BuildContext context) {
    final tablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    if (defaultTargetPlatform == TargetPlatform.iOS) return tablet ? 'iPad' : 'iPhone';
    return tablet ? 'tablet' : 'other';
  }

  // MARK: Add-on

  List<Widget> _addonView(BuildContext context, StremioAddonPreview preview) {
    final palette = context.palette;
    final manifest = preview.manifest;
    final catalogs = manifest.catalogs.length;
    final provides = [
      if (manifest.resourceNames.any((r) => r.toLowerCase() == 'stream')) context.l10n.browseProvidesStreams,
      if (catalogs > 0) context.l10n.browseProvidesCatalogs(catalogs),
      if (manifest.resourceNames.any((r) => r.toLowerCase() == 'subtitles')) context.l10n.browseProvidesSubtitles,
    ];
    final accent = palette.readableAccent(palette.background);
    return [
      SourcesSectionLabel(context.l10n.browseAStremioAddon),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _card(
          context,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StremioAddonLogo(url: manifest.logo, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(manifest.name, style: IosType.headline.copyWith(color: palette.onSurface)),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.browseAddonTypes(manifest.types.map(TvDiscoverText.typeName).join(' ${context.l10n.browseAnd} ').toLowerCase()),
                          style: IosType.footnote.copyWith(color: secondaryLabel(context)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (provides.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 6, runSpacing: 6, children: [for (final p in provides) _FactChip(text: p, tint: accent)]),
              ],
              if (manifest.configurationRequired) ...[
                const SizedBox(height: 12),
                _labelLine(context.l10n.browseAddonNeedsSetup, CupertinoIcons.gear_solid, CupertinoColors.systemOrange, IosType.footnote),
              ],
              if (catalogs > 0) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Text(context.l10n.browseShowCatalogsInDiscover, style: IosType.body.copyWith(color: palette.onSurface))),
                    CupertinoSwitch(
                      value: _showInDiscover,
                      activeTrackColor: palette.primary,
                      onChanged: (on) => setState(() => _showInDiscover = on),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  // MARK: Server

  static String _serverLabel(L10n l10n, SourceLinkKind kind) => switch (kind) {
        SourceLinkKind.jellyfinServer => l10n.browseServerJellyfin,
        SourceLinkKind.opdsServer => l10n.browseServerOpds,
        _ => l10n.browseServerSuwayomi,
      };

  List<Widget> _serverView(BuildContext context, _Server server) {
    final palette = context.palette;
    return [
      SourcesSectionLabel(_serverLabel(context.l10n, server.kind).toUpperCase()),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _card(
          context,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SourceIconView(name: server.name, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(server.name, style: IosType.headline.copyWith(color: palette.onSurface)),
                        const SizedBox(height: 2),
                        Text(
                          '${_serverLabel(context.l10n, server.kind)} · ${server.url.host.isEmpty ? server.url : server.url.host}',
                          style: IosType.footnote.copyWith(color: secondaryLabel(context)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (server.kind != SourceLinkKind.opdsServer) ...[
                _input(context, server.kind == SourceLinkKind.jellyfinServer ? context.l10n.browseUser : context.l10n.browseUserOptional, _user, secure: false),
                const SizedBox(height: 12),
                _input(context, context.l10n.browsePassword, _password, secure: true),
              ] else
                Text(context.l10n.browseBookServersSignIn, style: IosType.footnote.copyWith(color: secondaryLabel(context))),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _input(BuildContext context, String title, TextEditingController controller, {required bool secure}) {
    final palette = context.palette;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(
        color: palette.onSurface.withValues(alpha: 0.08),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(10)),
      ),
      alignment: Alignment.centerLeft,
      child: CupertinoTextField(
        controller: controller,
        placeholder: title,
        placeholderStyle: IosType.body.copyWith(color: tertiaryLabel(context)),
        obscureText: secure,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.none,
        autofillHints: secure ? const [AutofillHints.password] : const [AutofillHints.username],
        decoration: null,
        padding: EdgeInsets.zero,
        style: IosType.body.copyWith(color: palette.onSurface),
      ),
    );
  }

  // MARK: Yorin server

  /// The pasted Mihon or CloudStream repository, and the Yorin server that runs its extensions (this iPhone's
  /// CloudStream engine, or a connected server): what it is, what's in it, where it runs, Add, then Open.
  Widget _yorinOfferCard(BuildContext context, RepoOffer offer) {
    final palette = context.palette;
    final secondary = secondaryLabel(context);
    final engine = offer.kind == RepoKind.mihon ? 'Mihon' : 'CloudStream';
    final onThisIPhone = ref.read(yorinServerHubProvider.notifier).server(offer.serverId)?.isOnThisIPhone == true;
    final preview = _yorinPreview;
    final name = preview?.name ?? context.l10n.browseEngineRepository(engine);
    final count = preview == null ? null : context.l10n.browseExtensionsCount(preview.extensions.length);
    final names = preview?.namesLine;
    final description = preview?.description;
    final cloudstream = offer.kind == RepoKind.cloudstream;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: _card(
        context,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SourceIconView(name: name, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          SourceBadge(engine.toUpperCase()),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              count == null ? context.l10n.browseRepository : context.l10n.browseRepositoryWithCount(count),
                              style: IosType.caption.copyWith(color: secondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (description != null) ...[
              const SizedBox(height: 14),
              Text(description, maxLines: 3, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: secondary)),
            ],
            if (names != null && names.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(names, maxLines: 3, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
            ],
            const SizedBox(height: 14),
            _labelLine(
              onThisIPhone ? context.l10n.browseRunsOnThisIPhone : context.l10n.browseRunsOnServer(offer.serverName),
              onThisIPhone ? CupertinoIcons.device_phone_portrait : serverRackIcon,
              secondary,
              IosType.footnote,
            ),
            const SizedBox(height: 14),
            if (_yorinAdded) ...[
              _labelLine(
                cloudstream ? context.l10n.browseAddedInstallFromList : context.l10n.browseAddedInstallOnServer(offer.serverName),
                CupertinoIcons.checkmark_circle_fill,
                CupertinoColors.systemGreen,
                IosType.subheadline.semibold,
              ),
              if (cloudstream && widget.openRepo != null) ...[
                const SizedBox(height: 14),
                Semantics(
                  identifier: 'sources.add.yorinServer.open',
                  child: SourcesPrimaryButton(
                    label: context.l10n.browseOpenNamed(name),
                    onPressed: () {
                      _close();
                      widget.openRepo!(offer.serverId, offer.url);
                    },
                  ),
                ),
              ] else if (widget.openServer != null) ...[
                const SizedBox(height: 14),
                Semantics(
                  identifier: 'sources.add.yorinServer.open',
                  child: SourcesPrimaryButton(
                    label: context.l10n.browseOpenNamed(offer.serverName),
                    onPressed: () {
                      _close();
                      widget.openServer!(offer.serverId);
                    },
                  ),
                ),
              ],
            ] else if (_yorinAdding)
              Row(
                children: [
                  const CupertinoActivityIndicator(),
                  const SizedBox(width: 8),
                  Text(context.l10n.browseAdding, style: IosType.subheadline.copyWith(color: secondary)),
                ],
              )
            else
              Semantics(
                identifier: 'sources.add.yorinServer',
                child: SourcesPrimaryButton(label: context.l10n.browseAddRepository, onPressed: () => _addToYorinServer(offer)),
              ),
          ],
        ),
      ),
    );
  }

  // MARK: Buttons

  Widget? _buttons(_Stage stage, bool wide) {
    switch (stage) {
      case _Repo(:final preview):
        if (_isAdded(preview)) return null;
        final chosen = [for (final e in preview.items) if (_ticked.value.contains(e.id) && !e.installed && e.runnable) e];
        final count = _list(preview.items).chosen(_ticked.value);
        final pluginCount = preview.plugins.isEmpty ? 0 : chosen.length;
        final primary = Semantics(
          label: pluginCount > 0 ? context.l10n.browseAddRepoAndSetUp(pluginCount) : null,
          child: SourcesPrimaryButton(
            label: chosen.isEmpty ? context.l10n.browseAddRepo : context.l10n.browseAddRepoAndInstall(count),
            busy: _working,
            onPressed: _working ? null : () => _addRepository(preview, install: true),
          ),
        );
        final secondary = chosen.isEmpty
            ? null
            : SourcesSecondaryButton(label: context.l10n.browseOnlyAddRepo, onPressed: _working ? null : () => _addRepository(preview, install: false));
        return SourcesBottomBar(
          child: wide
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (secondary != null) ...[SizedBox(width: 220, child: secondary), const SizedBox(width: 10)],
                    SizedBox(width: 300, child: primary),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [primary, if (secondary != null) ...[const SizedBox(height: 8), secondary]],
                ),
        );
      case _Addon(:final preview):
        final replacing = ref.read(stremioHubProvider.notifier).replacedBy(preview) != null;
        return SourcesBottomBar(
          child: SourcesPrimaryButton(
            label: replacing ? context.l10n.browseUpdateAddon : context.l10n.browseInstallAddon,
            busy: _working,
            onPressed: _working ? null : () => _installAddon(preview),
          ),
        );
      case _Server():
        return SourcesBottomBar(
          child: SourcesPrimaryButton(
            label: switch (stage.kind) {
              SourceLinkKind.jellyfinServer => context.l10n.browseSignInAndAdd,
              SourceLinkKind.opdsServer => context.l10n.browseContinueButton,
              _ => context.l10n.browseAdd,
            },
            busy: _working,
            onPressed: _working || (stage.kind == SourceLinkKind.jellyfinServer && _user.text.isEmpty) ? null : () => _addServer(stage),
          ),
        );
      default:
        return null;
    }
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip({required this.text, required this.tint, this.icon});
  final String text;
  final Color tint;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: ShapeDecoration(color: tint.withValues(alpha: 0.14), shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 11, color: tint), const SizedBox(width: 4)],
            Text(text, style: IosType.caption.semibold.copyWith(color: tint)),
          ],
        ),
      );
}
