/// What the Sources pages list: the extensions repositories offer (`CatalogEntry`), the ones installed
/// (`InstalledExtensionItem`) and the repositories themselves (`RepoItem`), over both runtimes: JS extensions
/// (`jsExtensionManagerProvider`) and Mihon extensions (`lib/sources/mihon`, Android).
library;

import 'dart:io';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../sources/mihon/repository_keys.dart' show decodeRepositoryKeys, repositoryAddress;
import '../../sources/hosted/hosted_sources.dart';
import '../../sources/hosted/server_hosted_sources.dart';
import '../../sources/js/js_models.dart';
import '../../sources/js/js_extension_manager.dart' show JsExtensionManager;
import '../../sources/js/js_sources_provider.dart';
import '../../sources/mihon/mihon_models.dart';
import '../../data/db/media_records.dart' show MediaSourceRepoRecord;
import '../../data/db/novel_records.dart' show NovelSourceRepoRecord;
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_repo.dart';
import '../../sources/mihon/available_offers.dart';
import '../../sources/mihon/content_warnings.dart';
import '../../sources/mihon/mihon_sources.dart';
import '../../sources/novel/novel_providers.dart';
import '../../sources/novel/novel_repo.dart';
import '../../sources/runtime/aix/aix_runtime.dart';
import '../../sources/runtime/aix/aix_sources.dart';
import '../../sources/runtime/runtime_providers.dart' show aixRuntimeProvider;
import '../../sources/mihon/aniyomi_media_source.dart' show AniyomiRepoEntry;
import '../browse/browse_prefs.dart';
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import 'language_defaults.dart';
import 'source_format_status.dart' show sourceFormats;
import '../novels/browse/novel_hub.dart' show novelCorruptProvider;
import '../browse/source_sections.dart' show languageName, onDeviceKind;
import '../media_providers/nuvio_plugins.dart' show NuvioRepoState;
import '../media_providers/providers.dart' show nuvioPluginsProvider, nuvioReposProvider;
import 'repository_siblings.dart' show repositoryLabel;
import '../../l10n/l10n.dart';

/// The kinds of title Sources is split by (iOS `ExtensionsTab`); the chips of Settings › Sources.
enum SourcesTab {
  manga,
  anime,
  moviesTV,
  novels;

  /// The section's name, in the device's language.
  String get title => switch (this) {
        SourcesTab.manga => currentL10n().browseTabManga,
        SourcesTab.anime => currentL10n().browseTabAnime,
        SourcesTab.moviesTV => currentL10n().browseTabMoviesTV,
        SourcesTab.novels => currentL10n().browseTabBooks,
      };
}

enum CatalogRuntime {
  js('JS'),
  mihon('Mihon'),

  /// Anime and movie scripts of a media.json or Zangetsu repository.
  media('Media'),

  /// LNReader plugins of a book plugin repository.
  novel('Plugin'),

  /// A Nuvio or SkyStream provider: set up when its repository is added, not installed on its own.
  provider('Plugin'),

  /// An Aidoku source (`.aix` package) of an Aidoku source list, run by the `yorin_aix` plugin (iOS).
  aidoku('Aidoku'),

  /// A Shosetsu or IReader extension of a repository, or a Kotatsu parsers file (sources step 4): installed through the
  /// host's `hosted.install` and then an extension of the host like a Mihon one (Android).
  hosted('Hosted');

  const CatalogRuntime(this.label);
  final String label;
}

/// One extension a repository offers, from either runtime (iOS `AvailableItem`).
class CatalogEntry {
  const CatalogEntry({
    required this.id,
    required this.runtime,
    required this.pkg,
    required this.name,
    required this.lang,
    required this.versionName,
    required this.repository,
    required this.tabs,
    this.iconUrl,
    this.installed = false,
    this.hasUpdate = false,
    this.runnable = true,
    this.nsfw = false,
    this.js,
    this.mihon,
    this.mihonRepository,
    this.media,
    this.novel,
    this.providerRepository,
    this.aix,
    this.hosted,
    this.unverified = false,
    this.popular = false,
    String? detail,
  }) : _detail = detail; // ignore: prefer_initializing_formals

  /// `js:<pkg>`, `mihon:<pkg>`, `media:<id>`, `novel:<plugin id>` or `provider:<repository>|<id>`.
  final String id;
  final CatalogRuntime runtime;
  final String pkg;
  final String name;
  final String lang;
  final String versionName;

  /// The repository index address that lists it.
  final String repository;
  final Set<SourcesTab> tabs;
  final String? iconUrl;
  final bool installed;
  final bool hasUpdate;

  /// False for an extension this build cannot run (a newer host API, an unsupported library version).
  final bool runnable;
  final bool nsfw;
  final JsExtensionInfo? js;
  final MihonAvailableExtension? mihon;
  final MihonRepository? mihonRepository;
  final MediaRepoEntry? media;
  final NovelRepoEntry? novel;

  /// The Nuvio or SkyStream repository of a [CatalogRuntime.provider] entry; [pkg] is the provider's id.
  final String? providerRepository;

  /// The list entry of a [CatalogRuntime.aidoku] entry; [pkg] is the Aidoku source id.
  final AixListEntry? aix;

  /// What installing a [CatalogRuntime.hosted] entry needs.
  final HostedOffer? hosted;

  /// From a repository Yorin does not check (a Zangetsu media repository).
  final bool unverified;

  /// Marked popular by the repository (iOS `AvailableItem.popular`; no repository format says so yet).
  final bool popular;
  final String? _detail;

  /// "English · v1.2" (iOS `AvailableItem.detail`): JS packages show their version as the index has it ("English ·
  /// 1.4.2"), Aidoku lists theirs as "v15".
  String get detail => _detail ?? '${languageName(lang)} · v$versionName';

  /// The installed JS extension's id of a Paperback, Mana, Suwatte or Seanime manga source (it lists under the media
  /// repository but runs as `js:shim.<format>.<id>`); null for the others.
  String? get shimExtensionId {
    final format = media?.mangaShimFormat;
    return format == null ? null : 'js:${JsExtensionManager.shimPackage(format, media!.scriptId)}';
  }

  /// True when this offer is a newer version than [other]'s (the same id from another repository).
  bool isNewerThan(CatalogEntry other) {
    if (mihon != null && other.mihon != null) return mihon!.versionCode > other.mihon!.versionCode;
    if (js != null && other.js != null) return js!.versionCode > other.js!.versionCode;
    if (media != null && other.media != null) return media!.isNewerThan(other.media!);
    if (novel != null && other.novel != null) return novel!.isNewerThan(other.novel!.version);
    if (aix != null && other.aix != null) return aix!.info.version > other.aix!.info.version;
    return false;
  }

  CatalogEntry copyWith({bool? installed, bool? hasUpdate}) => CatalogEntry(
        id: id,
        runtime: runtime,
        pkg: pkg,
        name: name,
        lang: lang,
        versionName: versionName,
        repository: repository,
        tabs: tabs,
        iconUrl: iconUrl,
        installed: installed ?? this.installed,
        hasUpdate: hasUpdate ?? this.hasUpdate,
        runnable: runnable,
        nsfw: nsfw,
        js: js,
        mihon: mihon,
        mihonRepository: mihonRepository,
        media: media,
        novel: novel,
        providerRepository: providerRepository,
        aix: aix,
        hosted: hosted,
        unverified: unverified,
        popular: popular,
        detail: _detail,
      );
}

/// An installed extension, with the sources it brought.
class InstalledExtensionItem {
  const InstalledExtensionItem({
    required this.id,
    required this.runtime,
    required this.pkg,
    required this.name,
    required this.lang,
    required this.versionName,
    required this.sourceIds,
    required this.sourceNames,
    required this.tabs,
    this.repository,
    this.icon,
    this.iconUrl,
    this.hasUpdate = false,
    this.brokenReason,
    this.nsfw = false,
    this.unverified = false,
    this.mihon,
  });

  final String id;
  final CatalogRuntime runtime;
  final String pkg;
  final String name;
  final String lang;
  final String versionName;
  final List<int> sourceIds;
  final List<String> sourceNames;
  final Set<SourcesTab> tabs;
  final String? repository;
  final File? icon;

  /// The icon address (the extension's, or the one its repository lists).
  final String? iconUrl;
  final bool hasUpdate;

  /// Set when it is installed but cannot load.
  final String? brokenReason;

  /// Marked adult: "18+" in the manga packages' detail.
  final bool nsfw;

  /// An anime or movie script from a repository Yorin does not check (Zangetsu): "Unverified repo".
  final bool unverified;

  /// The host's record of a Mihon or Aniyomi extension (loaded or not, shared or private).
  final MihonInstalledExtension? mihon;

  bool get isBroken => brokenReason != null;

  /// Installed system-wide as its own app (native "shared"): Android removes it, and has its App info.
  bool get isShared => mihon?.isShared ?? false;

  /// Not signed by an added repository's key and not trusted yet (native `Reason.Untrusted`).
  bool get isUntrusted => mihon?.isUntrusted ?? false;

  /// An Aniyomi extension (a Mihon-family one that serves anime) running on this device.
  bool get isAnimeOnDevice => runtime == CatalogRuntime.mihon && tabs.contains(SourcesTab.anime);

  /// iOS `SourceListItem.badge`.
  String get badge => switch (runtime) {
        CatalogRuntime.novel => currentL10n().browseBadgeNovel,
        CatalogRuntime.media => tabs.contains(SourcesTab.anime) ? currentL10n().browseBadgeAnime : currentL10n().browseBadgeMoviesTV,
        CatalogRuntime.mihon => tabs.contains(SourcesTab.anime) ? currentL10n().browseBadgeAnime : currentL10n().browseBadgeManga,
        CatalogRuntime.provider => currentL10n().browseBadgePlugin,
        CatalogRuntime.js || CatalogRuntime.aidoku => currentL10n().browseBadgeManga,
        CatalogRuntime.hosted => tabs.contains(SourcesTab.novels) ? currentL10n().browseBadgeNovel : currentL10n().browseBadgeManga,
      };

  /// iOS `SourceListItem.detail`: the language, with "18+" for an adult manga package, or "English · On this iPhone"
  /// for an extension running on this device.
  String get detail {
    final language = lang.isEmpty ? '' : languageName(lang);
    final parts = [
      language,
      if (runtime == CatalogRuntime.mihon) currentL10n().browseOnThisDeviceCapitalized(onDeviceKind),
      if (nsfw && (runtime == CatalogRuntime.js || runtime == CatalogRuntime.aidoku)) '18+',
    ];
    return parts.where((p) => p.isNotEmpty).join(' · ');
  }

  /// iOS `SourceListItem.version`: a JS package's version as its index has it, "v…" for the others; empty for a
  /// package that cannot load.
  String get version => versionName.isEmpty ? '' : (runtime == CatalogRuntime.js ? versionName : 'v$versionName');
}

/// A repository the user added.
class RepoItem {
  const RepoItem({
    required this.url,
    required this.name,
    required this.runtime,
    this.offered = 0,
    this.installed = 0,
    this.updates = 0,
    this.error,
    this.tabs = const {SourcesTab.manga},
    this.signed,
    this.skyStream = false,
    this.formatName,
  });

  /// The format's name ("Shosetsu repositories") of a [CatalogRuntime.hosted] repository.
  final String? formatName;

  /// Checked by hash (our manga and media repositories), unverified (Zangetsu), or not applicable.
  final bool? signed;
  final String url;
  final String name;
  final CatalogRuntime runtime;
  final int offered;
  final int installed;
  final int updates;
  final Object? error;
  final Set<SourcesTab> tabs;

  /// A SkyStream plugin repository (a [CatalogRuntime.provider] one), not a Nuvio one.
  final bool skyStream;

  String get formatLabel {
    final l10n = currentL10n();
    return switch (runtime) {
      CatalogRuntime.js => l10n.browseFormatMangaRepo,
      CatalogRuntime.media => l10n.browseFormatMediaRepo,
      CatalogRuntime.novel => l10n.browseFormatBookRepo,
      CatalogRuntime.provider => skyStream ? l10n.browseFormatSkyStreamRepo : l10n.browseFormatNuvioRepo,
      CatalogRuntime.aidoku => l10n.browseFormatAidokuList,
      CatalogRuntime.hosted => formatName ?? l10n.browseFormatRepo,
      CatalogRuntime.mihon => tabs.contains(SourcesTab.anime) && !tabs.contains(SourcesTab.manga)
          ? l10n.browseFormatAniyomiRepo
          : l10n.browseFormatMihonRepo,
    };
  }

  String get detail {
    final l10n = currentL10n();
    final parts = [formatLabel];
    if (offered > 0) parts.add(l10n.browseRepoSourcesLower(offered));
    if (signed case final signed?) parts.add(signed ? l10n.browseSignedLower : l10n.browseUnverifiedLower);
    return parts.join(' · ');
  }
}

/// A repository index and what it answered.
class MihonRepoLoad {
  const MihonRepoLoad(this.url, {this.repository, this.error});
  final String url;
  final MihonRepository? repository;
  final Object? error;
}

/// Mihon and Aniyomi repository addresses the user added (iOS `manga.localExtensions.repositories`); the
/// JavaScript ones are `extensionRepositories`.
final mihonRepoUrlsProvider = Provider<List<String>>(
  (ref) => ref.watch(stringsSettingProvider(SettingKeys.localExtensionRepositories)),
);

/// Every Mihon repository's index, loaded again with [Ref.invalidate]. Empty off Android.
/// Empty while "Run extensions on this iPhone" is off or the runtime is not in the build (iOS `hub.enabled &&
/// hub.isInBuild`).
final mihonRepositoriesProvider = FutureProvider<List<MihonRepoLoad>>((ref) async {
  if (!ref.watch(mihonEnabledProvider)) return const [];
  final urls = ref.watch(mihonRepoUrlsProvider);
  final extensions = ref.watch(mihonExtensionsProvider);
  final loads = await Future.wait([
    for (final url in urls)
      extensions.repository(url).then<MihonRepoLoad>(
            (repository) => MihonRepoLoad(url, repository: repository),
            onError: (Object error) => MihonRepoLoad(url, error: error),
          ),
  ]);
  // Native `enableAdditionalSubLanguages`: the first time the available extensions are known and the user has not
  // chosen languages, the device language's sub-languages (zh-Hans, es-419, pt-BR, ...) are enabled with the defaults.
  try {
    final store = ref.read(settingsStoreProvider).value;
    if (store != null && defaultTargetPlatform == TargetPlatform.android) {
      await enableSubLanguagesOnFirstRun(
        store,
        available: [for (final load in loads) ...?load.repository?.extensions.expand((e) => e.sources.map((s) => s.lang))],
        deviceLanguage: ref.read(deviceLanguageProvider),
      );
    }
  } catch (_) {
    // The choice stays as it is; the next load tries again.
  }
  return loads;
});

/// Every language the repositories' extensions offer, whatever the user has enabled (native `GetExtensionLanguages`):
/// what the Languages sheet lists. The catalog itself only holds the enabled ones.
final offeredLanguagesProvider = Provider<Set<String>>((ref) => {
      for (final e in ref.watch(catalogProvider)) e.lang,
      for (final load in ref.watch(mihonRepositoriesProvider).value ?? const <MihonRepoLoad>[])
        for (final ext in load.repository?.extensions ?? const <MihonAvailableExtension>[])
          for (final source in ext.sources) source.lang,
    });

/// The Mihon extensions installed, as the host lists them; reloads when the source list does.
final mihonInstalledProvider = FutureProvider<List<MihonInstalledExtension>>((ref) async {
  // Hosted extensions installed on a connected Yorin server are listed like the ones on this device.
  final onServers = [for (final e in ref.watch(serverHostedProvider).extensions) e.extension];
  if (!ref.watch(mihonEnabledProvider)) return onServers;
  ref.watch(mihonSourceInfosProvider);
  return [...await ref.watch(mihonExtensionsProvider).installed(), ...onServers];
});

/// The Aidoku source lists the user added (iOS `AidokuSourceLists`, UserDefaults `aidokuSourceLists`).
final aidokuListUrlsProvider = Provider<List<String>>((ref) => ref.watch(stringsSettingProvider(aidokuSourceListsKey)));

/// Every Aidoku list, read by the runtime; read again with [Ref.invalidate]. Empty where Aidoku does not run.
final aidokuListsProvider = FutureProvider<List<RepoIndexLoad<List<AixListEntry>>>>((ref) async {
  final runtime = ref.watch(aixRuntimeProvider);
  if (!runtime.isSupported) return const [];
  return Future.wait([
    for (final url in ref.watch(aidokuListUrlsProvider))
      if (Uri.tryParse(url) case final address?)
        runtime.fetchList(address).then<RepoIndexLoad<List<AixListEntry>>>(
              (entries) => RepoIndexLoad(url, entries.firstOrNull?.listName ?? '', index: entries),
              onError: (Object error) => RepoIndexLoad<List<AixListEntry>>(url, '', error: error),
            ),
  ]);
});

/// An Aidoku list entry as a catalog entry (iOS `AvailableItem(aidoku:)`).
CatalogEntry aidokuCatalogEntry(AixListEntry entry, {required String repository, required bool runnable, bool installed = false, bool hasUpdate = false}) =>
    CatalogEntry(
      id: 'aix:${entry.info.id}',
      runtime: CatalogRuntime.aidoku,
      pkg: entry.info.id,
      name: entry.info.name,
      lang: entry.info.lang,
      versionName: '${entry.info.version}',
      repository: repository,
      tabs: const {SourcesTab.manga},
      iconUrl: entry.info.iconUrl,
      installed: installed,
      hasUpdate: hasUpdate,
      runnable: runnable,
      nsfw: entry.info.nsfw,
      aix: entry,
      // iOS `SourceEntry.versionName` for Aidoku: "v\(entry.version)".
      detail: '${languageName(entry.info.lang)} · v${entry.info.version}',
    );

/// A media or novel repository the user added, and what its index answered.
class RepoIndexLoad<T> {
  const RepoIndexLoad(this.url, this.name, {this.index, this.error});
  final String url;

  /// The name the store remembers ('' when none).
  final String name;
  final T? index;
  final Object? error;
}

/// The anime and movie repositories (media.json, Zangetsu) and their indexes; read again with [Ref.invalidate].
final mediaRepoIndexesProvider = FutureProvider<List<RepoIndexLoad<MediaRepoIndex>>>((ref) async {
  final manager = await ref.watch(mediaSourceManagerProvider.future);
  final records = await manager.repositories();
  return Future.wait([
    for (final MediaSourceRepoRecord record in records)
      if (Uri.tryParse(record.url) case final url?)
        manager.fetchIndex(url).then<RepoIndexLoad<MediaRepoIndex>>(
              (index) => RepoIndexLoad(record.url, record.name, index: index),
              onError: (Object error) => RepoIndexLoad<MediaRepoIndex>(record.url, record.name, error: error),
            ),
  ]);
});

/// The book plugin repositories (LNReader) and their indexes; read again with [Ref.invalidate].
final novelRepoIndexesProvider = FutureProvider<List<RepoIndexLoad<NovelRepoIndex>>>((ref) async {
  final manager = await ref.watch(novelSourceManagerProvider.future);
  final records = await manager.repositories();
  return Future.wait([
    for (final NovelSourceRepoRecord record in records)
      if (Uri.tryParse(record.url) case final url?)
        manager.fetchIndex(url).then<RepoIndexLoad<NovelRepoIndex>>(
              (index) => RepoIndexLoad(record.url, record.name, index: index),
              onError: (Object error) => RepoIndexLoad<NovelRepoIndex>(record.url, record.name, error: error),
            ),
  ]);
});

/// A media repository's source as a catalog entry (iOS `AvailableItem(MediaRepoEntry)`): Anime unless its types
/// are only films and series, Movies & TV when it has those.
/// [listedIn] is the repository that offers it: a Seanime marketplace's entry keeps its own manifest's address.
CatalogEntry mediaCatalogEntry(MediaRepoEntry entry, {required bool installed, bool hasUpdate = false, String? listedIn}) {
  final types = {for (final t in entry.types) t.toLowerCase()};
  final anime = (types.isEmpty || types.contains('anime')) && !entry.isMangaShim;
  return CatalogEntry(
    id: 'media:${entry.id}',
    runtime: CatalogRuntime.media,
    pkg: '${entry.id}',
    name: entry.name,
    lang: entry.lang,
    versionName: entry.version,
    repository: listedIn ?? entry.repository.toString(),
    tabs: {
      if (anime) SourcesTab.anime,
      if (entry.isMangaShim) SourcesTab.manga,
      if (types.intersection(const {'tv', 'movie', 'movies', 'series'}).isNotEmpty) SourcesTab.moviesTV,
    },
    iconUrl: entry.iconUrl?.toString(),
    installed: installed,
    hasUpdate: hasUpdate,
    runnable: entry.isSupported,
    nsfw: entry.nsfw,
    media: entry,
    unverified: !entry.isVerified,
  );
}

/// A book plugin repository's plugin as a catalog entry (iOS `AvailableItem(NovelRepoEntry)`).
CatalogEntry novelCatalogEntry(NovelRepoEntry entry, {required bool installed, bool hasUpdate = false}) => CatalogEntry(
      id: 'novel:${entry.pluginId}',
      runtime: CatalogRuntime.novel,
      pkg: entry.pluginId,
      name: entry.name,
      lang: entry.lang,
      versionName: entry.version,
      repository: entry.repository.toString(),
      tabs: const {SourcesTab.novels},
      iconUrl: entry.iconUrl?.toString(),
      installed: installed,
      hasUpdate: hasUpdate,
      // An IReader entry that is only an APK or a JAR needs the JVM host: listed, not installable.
      runnable: entry.unsupportedReason == null,
      novel: entry,
    );

Set<SourcesTab> _mihonTabs(bool anime) => {anime ? SourcesTab.anime : SourcesTab.manga};

/// Whether the repository's [entry] is newer than the version a shim source was installed from.
bool shimHasUpdate(MediaRepoEntry entry, String installedVersion) =>
    SemanticVersion(entry.version).compareTo(SemanticVersion(installedVersion)) > 0;

/// Every extension the repositories offer, marked installed and with updates.
final catalogProvider = Provider<List<CatalogEntry>>((ref) {
  final entries = <CatalogEntry>[];
  final js = ref.watch(jsExtensionsProvider).value;
  if (js != null) {
    final byPkg = {for (final a in js.available) a.pkg: a};
    for (final info in js.available) {
      final installed = js.installed[info.pkg];
      final manager = ref.read(jsExtensionManagerProvider).value;
      final icon = manager?.iconUrl(info);
      // The manager does not say which repository listed an entry; its icon address, built from that repository,
      // does.
      final listedIn = icon == null
          ? null
          : js.repositories.where((r) => info.iconUrl(Uri.parse(r)) == icon).firstOrNull;
      entries.add(CatalogEntry(
        id: 'js:${info.pkg}',
        runtime: CatalogRuntime.js,
        pkg: info.pkg,
        name: info.name,
        lang: info.lang,
        versionName: info.versionName,
        repository: listedIn ?? installed?.repository ?? '',
        tabs: const {SourcesTab.manga},
        iconUrl: icon?.toString(),
        installed: installed != null,
        hasUpdate: installed != null && info.versionCode > installed.info.versionCode,
        runnable: info.api <= jsHostApiLevel,
        nsfw: info.nsfw,
        js: info,
        detail: '${languageName(info.lang)} · ${info.versionName}',
      ));
    }
    // Installed ones whose repository is gone still list, so they can be updated or removed.
    for (final MapEntry(:key, :value) in js.installed.entries) {
      if (byPkg.containsKey(key)) continue;
      entries.add(CatalogEntry(
        id: 'js:$key',
        runtime: CatalogRuntime.js,
        pkg: key,
        name: value.info.name,
        lang: value.info.lang,
        versionName: value.info.versionName,
        repository: value.repository,
        tabs: const {SourcesTab.manga},
        installed: true,
        js: value.info,
        detail: '${languageName(value.info.lang)} · ${value.info.versionName}',
      ));
    }
  }
  final languages = ref.watch(filterLanguagesProvider);
  final warnings = ref.watch(enabledContentWarningsProvider);
  final installedMihon = {for (final e in ref.watch(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[]) e.pkgName: e};
  // Every repository lists everything its own index offers, also what another repository shares (desktop 0206d7d2d):
  // one entry per (repository, id). [uniqueCatalogProvider] folds them for the installed and updates views.
  for (final load in ref.watch(mihonRepositoriesProvider).value ?? const <MihonRepoLoad>[]) {
    final repository = load.repository;
    if (repository == null) continue;
    final seen = <String>{};
    for (final ext in repository.extensions) {
      if (!seen.add(ext.pkg)) continue;
      final installed = installedMihon[ext.pkg];
      // Native `GetExtensionsByType`: an extension that is not installed is listed once per source in an enabled
      // language, named after the source, unless its content warning is switched off.
      for (final offer in mihonOffers(ext, installed: installed != null, languages: languages, warnings: warnings)) {
        entries.add(CatalogEntry(
          id: offer.id,
          runtime: CatalogRuntime.mihon,
          pkg: ext.pkg,
          name: offer.name,
          lang: offer.lang,
          versionName: ext.versionName,
          repository: load.url,
          tabs: _mihonTabs(ext.isAnime),
          iconUrl: ext.iconUrl,
          installed: installed != null,
          hasUpdate: installed != null && ext.versionCode > installed.versionCode,
          // Native `AvailableItem(LocalAvailableExtension…)`: only the lib version decides. An extension whose install
          // the host refused stays under NOT INSTALLED with its Install pill (the failure shows in the queue card).
          runnable: ext.isSupportedLib,
          nsfw: ContentWarnings.isFlagged(ext.contentWarning),
          mihon: ext,
          mihonRepository: repository,
        ));
      }
    }
  }
  final installedMedia = {
    for (final s in [...?ref.watch(installedMediaSourcesProvider).value, ...?ref.watch(installedMediaOffersProvider).value]) s.id: s.entry,
  };
  // Paperback, Mana, Suwatte and Seanime manga sources install as JS manga extensions (`shim.<format>.<id>`).
  final installedShims = ref.watch(jsExtensionsProvider).value?.installed ?? const {};
  for (final load in ref.watch(mediaRepoIndexesProvider).value ?? const <RepoIndexLoad<MediaRepoIndex>>[]) {
    final seenMedia = <int>{};
    for (final entry in load.index?.entries ?? const <MediaRepoEntry>[]) {
      if (!seenMedia.add(entry.id)) continue;
      final installed = installedMedia[entry.id];
      final shim = entry.mangaShimFormat;
      final shimExtension = shim == null ? null : installedShims[JsExtensionManager.shimPackage(shim, entry.scriptId)];
      entries.add(mediaCatalogEntry(
        entry,
        listedIn: load.url,
        installed: installed != null || shimExtension != null,
        // A shim source is a JS extension that remembers the repository version it was installed from.
        hasUpdate: installed != null ? entry.isNewerThan(installed) : shimExtension != null && shimHasUpdate(entry, shimExtension.info.versionName),
      ));
    }
  }
  final installedNovels = {
    for (final p in ref.watch(installedNovelPluginsProvider).value ?? const <InstalledNovelPlugin>[]) p.pluginId: p,
  };
  for (final load in ref.watch(novelRepoIndexesProvider).value ?? const <RepoIndexLoad<NovelRepoIndex>>[]) {
    final seenNovels = <String>{};
    for (final entry in load.index?.entries ?? const <NovelRepoEntry>[]) {
      if (!seenNovels.add(entry.pluginId)) continue;
      final installed = installedNovels[entry.pluginId];
      entries.add(novelCatalogEntry(entry, installed: installed != null, hasUpdate: installed != null && entry.isNewerThan(installed.version)));
    }
  }
  final installedAix = {for (final s in ref.watch(aixInstalledProvider).value?.sources ?? const <AixSourceInfo>[]) s.id: s};
  for (final load in ref.watch(aidokuListsProvider).value ?? const <RepoIndexLoad<List<AixListEntry>>>[]) {
    final seenAix = <String>{};
    for (final entry in load.index ?? const <AixListEntry>[]) {
      if (!seenAix.add(entry.info.id)) continue;
      final installed = installedAix[entry.info.id];
      entries.add(aidokuCatalogEntry(
        entry,
        repository: load.url,
        runnable: true,
        installed: installed != null,
        hasUpdate: installed != null && entry.info.version > installed.version,
      ));
    }
  }
  final installedHosted = {for (final e in ref.watch(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[]) e.pkgName: e};
  for (final load in ref.watch(hostedRepositoriesProvider).value ?? const <HostedRepoLoad>[]) {
    final seenHosted = <String>{};
    for (final entry in load.listing?.entries ?? const <HostedRepoEntry>[]) {
      if (!seenHosted.add(entry.pkg)) continue;
      entries.add(hostedCatalogEntry(entry, load.repo, installed: entry.installed || installedHosted.containsKey(entry.pkg)));
    }
  }
  return entries;
});

/// A Shosetsu or IReader repository entry as a catalog entry.
CatalogEntry hostedCatalogEntry(HostedRepoEntry entry, HostedRepoRef repo, {required bool installed}) => CatalogEntry(
      id: 'hosted:${repo.format}:${entry.pkg}',
      runtime: CatalogRuntime.hosted,
      pkg: entry.pkg,
      name: entry.name,
      lang: entry.lang,
      versionName: entry.version,
      repository: repo.url,
      tabs: const {SourcesTab.novels},
      iconUrl: entry.iconUrl,
      installed: installed,
      hasUpdate: entry.hasUpdate,
      hosted: HostedOffer(format: repo.format, url: entry.apkUrl, jarUrl: entry.jarUrl, repoUrl: repo.url, id: entry.id),
      detail: '${languageName(entry.lang)}${entry.version.isEmpty ? '' : ' · v${entry.version}'}',
    );

/// [catalogProvider] with one entry per id for the installed and updates views: when several repositories offer the
/// same id the newest version wins, the first one listed on a tie (iOS `SourcesModel` keeps the newest).
final uniqueCatalogProvider = Provider<List<CatalogEntry>>((ref) => uniqueCatalog(ref.watch(catalogProvider)));

/// See [uniqueCatalogProvider].
List<CatalogEntry> uniqueCatalog(List<CatalogEntry> entries) {
  final byId = <String, CatalogEntry>{};
  final order = <String>[];
  for (final entry in entries) {
    final current = byId[entry.id];
    if (current == null) {
      byId[entry.id] = entry;
      order.add(entry.id);
    } else if (entry.isNewerThan(current)) {
      byId[entry.id] = entry;
    }
  }
  return [for (final id in order) byId[id]!];
}

/// The extensions installed, from both runtimes, with their sources.
final installedExtensionsProvider = Provider<List<InstalledExtensionItem>>((ref) {
  final items = <InstalledExtensionItem>[];
  // Shim sources (Paperback, Mana, Suwatte, Seanime manga) are JS extensions whose updates the media catalog knows.
  final shimUpdates = {
    for (final e in ref.watch(uniqueCatalogProvider))
      if (e.installed && e.hasUpdate && e.media?.mangaShimFormat != null)
        JsExtensionManager.shimPackage(e.media!.mangaShimFormat!, e.media!.scriptId),
  };
  final js = ref.watch(jsExtensionsProvider).value;
  if (js != null) {
    for (final ext in js.installed.values) {
      items.add(InstalledExtensionItem(
        id: 'js:${ext.info.pkg}',
        runtime: CatalogRuntime.js,
        pkg: ext.info.pkg,
        name: ext.info.name,
        lang: ext.info.lang,
        versionName: ext.info.versionName,
        sourceIds: [for (final s in ext.sources) s.id],
        sourceNames: [for (final s in ext.sources) s.name],
        tabs: const {SourcesTab.manga},
        repository: ext.repository,
        icon: ext.icon,
        hasUpdate: js.hasUpdate(ext) || shimUpdates.contains(ext.info.pkg),
        nsfw: ext.info.nsfw,
      ));
    }
    for (final broken in js.broken.values) {
      items.add(InstalledExtensionItem(
        id: 'js:${broken.pkg}',
        runtime: CatalogRuntime.js,
        pkg: broken.pkg,
        name: broken.pkg,
        lang: '',
        versionName: '',
        sourceIds: const [],
        sourceNames: const [],
        tabs: const {SourcesTab.manga},
        brokenReason: broken.reason,
      ));
    }
  }
  final catalog = {for (final e in ref.watch(uniqueCatalogProvider)) e.id: e};
  for (final ext in ref.watch(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[]) {
    final offered = catalog['mihon:${ext.pkgName}'];
    items.add(InstalledExtensionItem(
      id: 'mihon:${ext.pkgName}',
      runtime: CatalogRuntime.mihon,
      pkg: ext.pkgName,
      name: ext.displayName,
      lang: ext.lang,
      versionName: ext.versionName,
      sourceIds: [for (final s in ext.sources) s.id],
      sourceNames: [for (final s in ext.sources) s.name],
      tabs: _mihonTabs(ext.family == MihonFamily.anime),
      repository: offered?.repository,
      iconUrl: offered?.iconUrl,
      // Native `ExtensionIconFetcher`: the package's own icon, so a shared extension that came from no repository has
      // one too; the repository's picture is only the fallback.
      icon: ext.iconPath == null ? null : File(ext.iconPath!),
      hasUpdate: (offered?.hasUpdate ?? false) || ref.watch(serverHostedProvider).updates.contains(ext.pkgName),
      // Native `Extension.NotLoaded`: listed with why it doesn't load; untrusted ones get their own line and Trust.
      brokenReason: ext.loaded || ext.isUntrusted ? null : (ext.message ?? ext.reason ?? ''),
      mihon: ext,
    ));
  }
  // Hayase extensions are listed with the media sources: they are installed and removed the same way.
  for (final source in [
    ...?ref.watch(installedMediaSourcesProvider).value,
    ...?ref.watch(installedMediaOffersProvider).value,
  ]) {
    // Aniyomi extensions on this device are listed once, as their extension above (iOS `mediaItems` leaves out
    // `app.localExtensions.sourceIDs`).
    if (source.entry is AniyomiRepoEntry) continue;
    final offered = catalog['media:${source.id}'];
    final entry = source.entry;
    final types = {for (final t in entry.types) t.toLowerCase()};
    items.add(InstalledExtensionItem(
      id: 'media:${source.id}',
      runtime: CatalogRuntime.media,
      pkg: '${source.id}',
      name: entry.name,
      lang: entry.lang,
      versionName: entry.version,
      sourceIds: [source.id],
      sourceNames: [entry.name],
      tabs: {
        if (types.isEmpty || types.contains('anime')) SourcesTab.anime,
        if (types.intersection(const {'tv', 'movie', 'movies', 'series'}).isNotEmpty) SourcesTab.moviesTV,
      },
      repository: entry.repository.toString(),
      iconUrl: entry.iconUrl?.toString(),
      hasUpdate: offered?.hasUpdate ?? false,
      unverified: !entry.isVerified,
    ));
  }
  for (final plugin in ref.watch(installedNovelPluginsProvider).value ?? const <InstalledNovelPlugin>[]) {
    final offered = catalog['novel:${plugin.pluginId}'];
    items.add(InstalledExtensionItem(
      id: 'novel:${plugin.pluginId}',
      runtime: CatalogRuntime.novel,
      pkg: plugin.pluginId,
      name: plugin.name,
      lang: plugin.lang,
      versionName: plugin.version,
      sourceIds: [plugin.id],
      sourceNames: [plugin.name],
      tabs: const {SourcesTab.novels},
      repository: plugin.repository.isEmpty ? null : plugin.repository,
      iconUrl: plugin.iconUrl,
      hasUpdate: offered?.hasUpdate ?? false,
    ));
  }
  // iOS `novelItems`: a plugin whose file changed since install is listed, not loading, so it can be reinstalled.
  for (final plugin in ref.watch(novelCorruptProvider)) {
    items.add(InstalledExtensionItem(
      id: 'novel:${plugin.pluginId}',
      runtime: CatalogRuntime.novel,
      pkg: plugin.pluginId,
      name: plugin.name,
      lang: '',
      versionName: '',
      sourceIds: [plugin.id],
      sourceNames: [plugin.name],
      tabs: const {SourcesTab.novels},
      brokenReason: currentL10n().browseFileChanged,
    ));
  }
  final aix = ref.watch(aixInstalledProvider).value ?? const AixInstalled();
  for (final source in aix.sources) {
    final offered = catalog['aix:${source.id}'];
    items.add(InstalledExtensionItem(
      id: 'aix:${source.id}',
      runtime: CatalogRuntime.aidoku,
      pkg: source.id,
      name: source.name,
      lang: source.lang,
      versionName: '${source.version}',
      sourceIds: [?source.appId],
      sourceNames: [source.name],
      tabs: const {SourcesTab.manga},
      repository: source.listUrl ?? offered?.repository,
      iconUrl: source.iconUrl ?? offered?.iconUrl,
      hasUpdate: offered?.hasUpdate ?? false,
      nsfw: source.nsfw,
    ));
  }
  for (final broken in aix.broken) {
    items.add(InstalledExtensionItem(
      id: 'aix:${broken.id}',
      runtime: CatalogRuntime.aidoku,
      pkg: broken.id,
      name: broken.id,
      lang: '',
      versionName: '',
      sourceIds: const [],
      sourceNames: const [],
      tabs: const {SourcesTab.manga},
      brokenReason: broken.reason,
    ));
  }
  items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return items;
});

/// The repositories the user added, with how much of each is installed.
final repoItemsProvider = Provider<List<RepoItem>>((ref) {
  final catalog = ref.watch(catalogProvider);
  // iOS `buildRepos.label`: `AppModel.repositoryLabel`, or the address.
  String label(String url) => Uri.tryParse(url) == null ? url : repositoryLabel(Uri.parse(url));
  final items = <RepoItem>[];
  final js = ref.watch(jsExtensionsProvider).value;
  for (final url in js?.repositories ?? const <String>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.js && e.repository == url).toList();
    items.add(RepoItem(
      url: url,
      name: label(url),
      runtime: CatalogRuntime.js,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      signed: true,
    ));
  }
  for (final load in ref.watch(mihonRepositoriesProvider).value ?? const <MihonRepoLoad>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.mihon && e.repository == load.url).toList();
    // Native shows the name its `extension_store` row keeps, so it stays while the index can't be read.
    final name = (load.repository?.name.isNotEmpty ?? false)
        ? load.repository!.name
        : (decodeRepositoryKeys(ref.watch(stringsSettingProvider(SettingKeys.localExtensionRepositoryNames)))[repositoryAddress(load.url)] ?? '');
    // iOS `onDevice`: Anime when every extension it lists is an anime one, else Manga.
    final extensions = load.repository?.extensions ?? const <MihonAvailableExtension>[];
    final anime = extensions.isNotEmpty && extensions.every((e) => e.isAnime);
    final tabs = {for (final e in mine) ...e.tabs};
    items.add(RepoItem(
      url: load.url,
      name: name.isEmpty ? label(load.url) : name,
      runtime: CatalogRuntime.mihon,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      error: load.error,
      tabs: tabs.isEmpty ? {anime ? SourcesTab.anime : SourcesTab.manga} : tabs,
    ));
  }
  // iOS lists a repository under the tabs of what it offers, or under its kind's tab while it offers nothing.
  for (final load in ref.watch(mediaRepoIndexesProvider).value ?? const <RepoIndexLoad<MediaRepoIndex>>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.media && e.repository == load.url).toList();
    final name = load.index?.name.isNotEmpty == true ? load.index!.name : load.name;
    final tabs = {for (final e in mine) ...e.tabs};
    items.add(RepoItem(
      url: load.url,
      name: name.isEmpty ? label(load.url) : name,
      runtime: CatalogRuntime.media,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      error: load.error,
      tabs: tabs.isEmpty ? const {SourcesTab.moviesTV} : tabs,
      signed: load.index == null ? null : load.index!.format == MediaRepoFormat.shiori,
    ));
  }
  for (final load in ref.watch(hostedRepositoriesProvider).value ?? const <HostedRepoLoad>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.hosted && e.repository == load.repo.url).toList();
    final name = load.listing?.name ?? '';
    items.add(RepoItem(
      url: load.repo.url,
      name: name.isEmpty ? label(load.repo.url) : name,
      runtime: CatalogRuntime.hosted,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      error: load.error,
      tabs: const {SourcesTab.novels},
      formatName: sourceFormats[load.repo.format]?.name,
    ));
  }
  for (final load in ref.watch(novelRepoIndexesProvider).value ?? const <RepoIndexLoad<NovelRepoIndex>>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.novel && e.repository == load.url).toList();
    final name = load.index?.name.isNotEmpty == true ? load.index!.name : load.name;
    items.add(RepoItem(
      url: load.url,
      name: name.isEmpty ? label(load.url) : name,
      runtime: CatalogRuntime.novel,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      error: load.error,
      tabs: const {SourcesTab.novels},
    ));
  }
  // iOS adds the Nuvio and SkyStream plugin repositories too; with nothing in the catalog they sit under Movies & TV
  // (`SourceRepoItem.tab`), as well as under ADD-ONS.
  final plugins = ref.watch(nuvioPluginsProvider).value;
  for (final NuvioRepoState repo in ref.watch(nuvioReposProvider).value ?? const <NuvioRepoState>[]) {
    final manifest = plugins?.manifest(repo);
    items.add(RepoItem(
      url: repo.url,
      name: manifest?.name ?? label(repo.url),
      runtime: CatalogRuntime.provider,
      offered: repo.providers.length,
      installed: repo.providers.where((p) => p.enabled).length,
      tabs: const {SourcesTab.moviesTV},
      skyStream: manifest?.isSkyStream ?? false,
    ));
  }
  for (final load in ref.watch(aidokuListsProvider).value ?? const <RepoIndexLoad<List<AixListEntry>>>[]) {
    final mine = catalog.where((e) => e.runtime == CatalogRuntime.aidoku && e.repository == load.url).toList();
    items.add(RepoItem(
      url: load.url,
      name: load.name.isEmpty ? label(load.url) : load.name,
      runtime: CatalogRuntime.aidoku,
      offered: mine.length,
      installed: mine.where((e) => e.installed).length,
      updates: mine.where((e) => e.hasUpdate).length,
      error: load.error,
    ));
  }
  return items;
});
