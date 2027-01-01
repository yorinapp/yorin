import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../features/media_show/catalog/catalog_providers.dart' show aniListClientProvider;
import '../../features/media_show/catalog/seanime_media.dart';
import '../js/js_sources_provider.dart';
import '../js/js_shim_scripts.dart' show MangaShimFormat;
import '../mihon/aniyomi_media_source.dart';
import '../novel/mana_source.dart';
import '../novel/novel_providers.dart';
import '../runtime/json_file_store.dart';
import '../runtime/runtime_providers.dart';
import 'media_errors.dart';
import 'media_prelude.dart';
import 'media_settings_store.dart';
import 'shim_repos.dart';
import 'source_shims.dart';
import 'media_source_manager.dart';
import 'media_transport.dart';

/// The `media_source_repo` table through F2's [MediaRepository].
class DatabaseMediaRepoStore implements MediaRepoStore {
  DatabaseMediaRepoStore(this._repository);

  final MediaRepository _repository;

  @override
  Future<List<MediaSourceRepoRecord>> mediaSourceRepos() async => _repository.sourceRepos();

  @override
  Future<void> saveMediaSourceRepo(MediaSourceRepoRecord repo) async => _repository.saveSourceRepo(repo);

  @override
  Future<void> removeMediaSourceRepo(String url) async => _repository.removeSourceRepo(url);
}

/// The repository store; tests override it with [InMemoryMediaRepoStore].
final mediaRepoStoreProvider = Provider<MediaRepoStore>(
  (ref) => DatabaseMediaRepoStore(ref.watch(mediaRepositoryProvider)),
);

/// Secrets of media source settings.
final mediaSecretStoreProvider = Provider<MediaSecretStore>((ref) => SecureMediaSecretStore());

/// The bundled media prelude, checked against its pin.
final mediaPreludeProvider = FutureProvider<String>((ref) => MediaPrelude.load());

/// Requests of media scripts: guarded, the shared cookies, the WebView's User-Agents.
final mediaTransportProvider = FutureProvider<MediaHttpTransport>((ref) async {
  final clients = await ref.watch(sourceHttpClientsProvider.future);
  return DioMediaTransport(cookies: clients.cookies, userAgents: clients.userAgents);
});

/// The media sources: `<app support>/MediaSources/<id>/`, loaded at first use.
final mediaSourceManagerProvider = FutureProvider<MediaSourceManager>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  final clients = await ref.watch(sourceHttpClientsProvider.future);
  final manager = MediaSourceManager(
    directory: Directory(p.join(root.path, 'MediaSources')),
    store: ref.watch(mediaRepoStoreProvider),
    engines: ref.watch(jsEnginesProvider),
    prelude: await ref.watch(mediaPreludeProvider.future),
    shims: await SourceShims.load(),
    shimScripts: await ref.watch(jsShimScriptsProvider.future),
    // Paperback, Mana, Suwatte and Seanime manga sources install as JS manga extensions; reinstalling updates one
    // in place and keeps its settings and secure state (they live under the package's `shim.` keys).
    mangaShims: (entry, code) async {
      final format = entry.mangaShimFormat;
      if (format == null) throw MediaRuntimeException.load('${entry.name} is not a manga source');
      final shimEntry = (jsonDecode(ShimRepos.loadEntry(entry)) as Map).cast<String, Object?>();
      if (format == MangaShimFormat.mana && ManaBooks.isDocumentSource(code)) {
        // A Mana book source (chapters sent as documents) reads in Novels.
        final novels = await ref.read(novelSourceManagerProvider.future);
        await novels.installManaBook(ManaBooks.novelEntry(shimEntry, scriptUrl: entry.scriptUrl, iconUrl: entry.iconUrl), code);
        return;
      }
      final js = await ref.read(jsExtensionManagerProvider.future);
      await js.installShim(
        format: format,
        id: entry.scriptId,
        entry: shimEntry,
        code: code,
        repository: entry.repository.toString(),
        versionName: entry.version,
      );
    },
    transport: await ref.watch(mediaTransportProvider.future),
    settings: MediaSettingsStore(
      JsonFileStore(File(p.join(root.path, 'media-settings.json'))),
      ref.watch(mediaSecretStoreProvider),
    ),
    downloads: clients.client(),
    mediaLookup: (query) => SeanimeMedia.forSearch(ref.read(aniListClientProvider), query),
    log: (level, message) => debugPrint('[$level] $message'),
  );
  ref.onDispose(manager.dispose);
  await manager.loadInstalled();
  // Installed Aniyomi extensions' anime sources, kept current as extensions are installed and removed.
  try {
    manager.setExternalSources(
      await ref.read(aniyomiMediaSourcesProvider.future).timeout(const Duration(seconds: 15), onTimeout: () => const []),
    );
  } catch (e) {
    debugPrint('[warn] Aniyomi sources: $e');
  }
  ref.listen(aniyomiMediaSourcesProvider, (_, next) => next.whenData(manager.setExternalSources));
  return manager;
});

/// Installed media sources, refreshed after every install, uninstall and reload.
final installedMediaSourcesProvider = StreamProvider<List<InstalledMediaSource>>((ref) async* {
  final manager = await ref.watch(mediaSourceManagerProvider.future);
  yield manager.installedSources();
  await for (final _ in manager.changes) {
    yield manager.installedSources();
  }
});

/// Installed Hayase extensions (torrent, subtitle and web-seed sources), refreshed like [installedMediaSourcesProvider].
final installedMediaOffersProvider = StreamProvider<List<InstalledMediaSource>>((ref) async* {
  final manager = await ref.watch(mediaSourceManagerProvider.future);
  yield manager.offerSources();
  await for (final _ in manager.changes) {
    yield manager.offerSources();
  }
});

/// Installed sources that could not be loaded.
final brokenMediaSourcesProvider = Provider<List<BrokenMediaSource>>((ref) {
  ref.watch(installedMediaSourcesProvider);
  return ref.watch(mediaSourceManagerProvider).value?.brokenSources() ?? const [];
});
