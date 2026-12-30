/// Adding and removing repositories (iOS `SourcesPageModel` add/remove, the Add sheet's link handling).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart' show ExtensionHostException;

import '../../data/settings/setting_keys.dart';
import '../../sources/hosted/hosted_sources.dart';
import '../../sources/js/js_http.dart';
import '../../sources/js/js_sources_provider.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/mihon/mihon_models.dart';
import '../../sources/mihon/local_runtime.dart' show localRuntimeChannelProvider;
import '../../sources/mihon/mihon_sources.dart';
import '../../sources/mihon/repository_keys.dart';
import '../../sources/novel/novel_providers.dart';
import '../../sources/runtime/aix/aix_sources.dart' show aidokuSourceListsKey, aixInstalledProvider;
import '../browse/browse_prefs.dart';
import '../media_providers/providers.dart' show nuvioPluginsProvider;
import 'sources_catalog.dart';
import 'source_links.dart';
import '../../l10n/l10n.dart';

/// What adding a link did.
sealed class AddOutcome {
  const AddOutcome();
}

/// A repository was added: [name] for the confirmation line.
class AddedRepository extends AddOutcome {
  const AddedRepository(this.kind, this.url, this.name);
  final SourceLinkKind kind;
  final String url;
  final String name;
}

/// Something other features handle (a server, an add-on, a plugin repository) was added by a [SourceLinkHandler].
class AddedOther extends AddOutcome {
  const AddedOther(this.kind, this.message);
  final SourceLinkKind kind;
  final String message;
}

/// The link cannot be added here; [message] says why.
class AddRefused extends AddOutcome {
  const AddRefused(this.kind, this.message);
  final SourceLinkKind kind;
  final String message;
}

/// Adds the kinds of link other features own (Stremio add-ons, Jellyfin and Suwayomi servers, Nuvio and SkyStream
/// repositories, novel plugin repositories, OPDS catalogues). Those features register one in
/// [sourceLinkHandlersProvider]; Sources calls the first that [handles] the detected kind.
abstract interface class SourceLinkHandler {
  bool handles(SourceLinkKind kind);

  /// Adds [url] (detected as [kind], with the fetched [body] when there was one) and returns a confirmation line,
  /// or throws with the reason.
  Future<String> add(SourceLinkKind kind, String url, String? body);
}

final sourceLinkHandlersProvider = Provider<List<SourceLinkHandler>>((ref) => const []);

class SourceRepositories {
  SourceRepositories(this.ref);
  final Ref ref;

  /// Fetches [url] for detection; null when it cannot be fetched (it may still be detected by its address).
  Future<String?> fetch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return null;
    try {
      final response = await ref.read(jsRepoTransportProvider).send(JsHttpRequest(url: uri, headers: {'Cache-Control': 'no-cache'}));
      if (!response.isSuccessful) return null;
      return response.text;
    } catch (_) {
      return null;
    }
  }

  /// Adds whatever [link] is: an add-repo link (`tachiyomi://add-repo?url=…`) or an address.
  Future<AddOutcome> add(String link) async {
    final url = SourceLinks.repositoryUrlFrom(link) ?? link.trim();
    if (url.isEmpty) return AddRefused(SourceLinkKind.unknown, currentL10n().browsePasteLinkFirst);
    final body = await fetch(url);
    final kind = SourceLinks.detectLink(url, fetched: body);
    if (kind == SourceLinkKind.unknown && body == null) {
      return AddRefused(SourceLinkKind.unknown, currentL10n().browseCouldNotReach);
    }
    switch (kind) {
      case SourceLinkKind.mangaRepo:
        final manager = await ref.read(jsExtensionManagerProvider.future);
        try {
          await manager.addRepository(url);
        } catch (error) {
          return AddRefused(kind, currentL10n().browseCouldNotAddRepo('$error'));
        }
        return AddedRepository(kind, url, Uri.tryParse(url)?.host ?? url);
      case SourceLinkKind.unsupported:
        return _addMihon(url);
      default:
        for (final handler in ref.read(sourceLinkHandlersProvider)) {
          if (!handler.handles(kind)) continue;
          try {
            return AddedOther(kind, await handler.add(kind, url, body));
          } catch (error) {
            return AddRefused(kind, '$error');
          }
        }
        return AddRefused(kind, _notHere(kind));
    }
  }

  /// iOS `SourcesPageModel.addRepository`: adds a repository of the detected kind; returns an error message, or null.
  Future<String?> addRepository(Uri url, SourceLinkKind kind) async {
    final text = url.toString();
    try {
      switch (kind) {
        case SourceLinkKind.mangaRepo:
          final manager = await ref.read(jsExtensionManagerProvider.future);
          final key = _key(text);
          final known = ref.read(jsExtensionsProvider).value?.repositories ?? const <String>[];
          if (!known.any((r) => _key(r) == key)) await manager.addRepository(text);
          await _mirrorJs(add: text);
        case SourceLinkKind.mediaRepo:
          await (await ref.read(mediaSourceManagerProvider.future)).addRepository(url);
          ref.invalidate(mediaRepoIndexesProvider);
        case SourceLinkKind.novelRepo:
          await (await ref.read(novelSourceManagerProvider.future)).addRepository(url);
          ref.invalidate(novelRepoIndexesProvider);
        case SourceLinkKind.aidokuList:
          // iOS `SourcesPageModel.addRepository`, `.aidokuList`: remembered in `aidokuSourceLists`.
          final lists = ref.read(aidokuListUrlsProvider);
          if (!lists.any((l) => _key(l) == _key(text))) {
            await ref.read(stringsSettingProvider(aidokuSourceListsKey).notifier).set([...lists, text]);
          }
          ref.invalidate(aidokuListsProvider);
        default:
          break;
      }
    } catch (error) {
      return installErrorText(error);
    }
    return null;
  }

  /// Keeps the `extension_repos` setting (what backups carry) in step with the JS manager.
  Future<void> _mirrorJs({String? add, String? remove}) async {
    final notifier = ref.read(stringsSettingProvider(SettingKeys.extensionRepositories).notifier);
    final current = ref.read(stringsSettingProvider(SettingKeys.extensionRepositories));
    final next = [
      for (final r in current)
        if (remove == null || _key(r) != _key(remove)) r,
      if (add != null && !current.any((r) => _key(r) == _key(add))) add,
    ];
    if (next.length != current.length || add != null && !current.contains(add)) await notifier.set(next);
  }

  /// iOS `SourcesPageModel.key`: addresses compared without case, trailing slashes or the scheme's `s`.
  static String _key(String text) {
    var value = text.toLowerCase();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value.replaceAll('http://', 'https://');
  }

  /// Remembers a Shosetsu or IReader repository (once) for [format].
  Future<void> rememberHostedRepository(String format, String url) async {
    final repo = HostedRepoRef(format, url);
    final key = SettingKeys.hostedSourceRepositories;
    final lines = ref.read(stringsSettingProvider(key));
    if (!lines.any((line) => HostedRepoRef.parse(line)?.url == url && HostedRepoRef.parse(line)?.format == format)) {
      await ref.read(stringsSettingProvider(key).notifier).set([...lines, repo.line]);
    }
    ref.invalidate(hostedRepositoriesProvider);
  }

  /// A Mihon or Aniyomi repository whose extensions run on this device (Android): remembers it and returns what it
  /// lists. Throws when it can't be read.
  ///
  /// Native `LocalExtensionsHub.addRepository`: the link is trimmed, the runtime starts and the index is fetched (not
  /// read from a remembered listing), and the same address is kept once.
  Future<MihonRepository> addDeviceRepository(String link) async {
    final url = DeviceRepositoryLink.normalise(link);
    final repository = await ref.read(mihonExtensionsProvider).repository(url, fresh: true);
    await _rememberDeviceRepository(url);
    return repository;
  }

  /// Native drops a removed store's row, key included.
  Future<void> _forgetRepositoryKey(List<String> remaining) async {
    final notifier = ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryKeys).notifier);
    final lines = ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryKeys));
    final kept = pruneRepositoryKeys(lines, remaining);
    if (kept.join('\n') != lines.join('\n')) await notifier.set(kept);
    final names = ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryNames));
    final keptNames = pruneRepositoryKeys(names, remaining);
    if (keptNames.join('\n') != names.join('\n')) {
      await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryNames).notifier).set(keptNames);
    }
  }

  Future<void> _rememberDeviceRepository(String url) async {
    final urls = ref.read(mihonRepoUrlsProvider);
    if (!urls.contains(url)) {
      await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositories).notifier).set([...urls, url]);
    }
    ref.invalidate(mihonRepositoriesProvider);
  }

  Future<AddOutcome> _addMihon(String url) async {
    if (!ref.read(mihonSupportedProvider)) {
      return AddRefused(SourceLinkKind.unsupported, currentL10n().browseAndroidRepoHere);
    }
    try {
      final link = DeviceRepositoryLink.normalise(url);
      final repository = await ref.read(mihonExtensionsProvider).repository(link, fresh: true);
      await _rememberDeviceRepository(link);
      return AddedRepository(SourceLinkKind.unsupported, link, repository.name.isEmpty ? link : repository.name);
    } catch (error) {
      return AddRefused(SourceLinkKind.unsupported, currentL10n().browseCouldNotReadRepo('$error'));
    }
  }

  String _notHere(SourceLinkKind kind) => switch (kind) {
        SourceLinkKind.unknown => currentL10n().browseRepoNotRecognised,
        _ => currentL10n().browseAddedFromOwnPage(SourceLinks.pluralLabel(kind)),
      };

  Future<void> remove(RepoItem repo) async {
    switch (repo.runtime) {
      case CatalogRuntime.js:
        final manager = await ref.read(jsExtensionManagerProvider.future);
        await manager.removeRepository(repo.url);
        await _mirrorJs(remove: repo.url);
      case CatalogRuntime.mihon:
        // Native `hub.removeRepository(record)`: the remembered listing goes too, so its extensions stop offering
        // updates and a later add reads the index again.
        final urls = ref.read(mihonRepoUrlsProvider).where((u) => u != repo.url).toList();
        await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositories).notifier).set(urls);
        await _forgetRepositoryKey(urls);
        await ref.read(localRuntimeChannelProvider).forgetRepository(repo.url);
        ref.invalidate(mihonRepositoriesProvider);
      case CatalogRuntime.media:
        await (await ref.read(mediaSourceManagerProvider.future)).removeRepository(Uri.parse(repo.url));
        ref.invalidate(mediaRepoIndexesProvider);
      case CatalogRuntime.novel:
        await (await ref.read(novelSourceManagerProvider.future)).removeRepository(Uri.parse(repo.url));
        ref.invalidate(novelRepoIndexesProvider);
      case CatalogRuntime.provider:
        (await ref.read(nuvioPluginsProvider.future)).remove(repo.url);
      case CatalogRuntime.hosted:
        final kept = [
          for (final line in ref.read(stringsSettingProvider(SettingKeys.hostedSourceRepositories)))
            if (HostedRepoRef.parse(line)?.url != repo.url) line,
        ];
        await ref.read(stringsSettingProvider(SettingKeys.hostedSourceRepositories).notifier).set(kept);
        ref.invalidate(hostedRepositoriesProvider);
      case CatalogRuntime.aidoku:
        final lists = ref.read(aidokuListUrlsProvider).where((l) => _key(l) != _key(repo.url)).toList();
        await ref.read(stringsSettingProvider(aidokuSourceListsKey).notifier).set(lists);
        ref.invalidate(aidokuListsProvider);
    }
  }

  /// Reads every repository again (pull to refresh).
  /// A repository page's pull to refresh. For one whose extensions run on this device it is iOS
  /// `LocalExtensionsHub.refresh` (`addRepository`): the runtime starts and the index is fetched again, not read from
  /// the last listing.
  Future<void> refreshRepository(String url) async {
    if (ref.read(mihonRepoUrlsProvider).contains(url)) {
      try {
        await ref.read(mihonExtensionsProvider).repository(url, fresh: true);
      } on Object {
        // The page shows the repository's load error after the reload below.
      }
    }
    await refresh();
  }

  Future<void> refresh() async {
    ref.invalidate(mihonRepositoriesProvider);
    ref.invalidate(mediaRepoIndexesProvider);
    ref.invalidate(novelRepoIndexesProvider);
    ref.invalidate(aidokuListsProvider);
    ref.invalidate(aixInstalledProvider);
    ref.invalidate(hostedRepositoriesProvider);
    try {
      final manager = await ref.read(jsExtensionManagerProvider.future);
      await manager.refresh();
    } catch (_) {
      // One repository failing does not hide the others; the rows show what loaded.
    }
    ref.invalidate(mihonInstalledProvider);
  }
}

/// A short sentence for an error (no `Exception: ` prefix).
String installErrorText(Object error) {
  if (error is ExtensionHostException) return error.message;
  final text = '$error';
  for (final prefix in const ['Exception: ', 'Bad state: ', 'Invalid argument(s): ']) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

final sourceRepositoriesProvider = Provider<SourceRepositories>(SourceRepositories.new);
