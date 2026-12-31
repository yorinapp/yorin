import 'dart:io';

import '../mihon/legacy_novel_ids.dart';
import '../mihon/mihon_novels.dart' show mihonNovelPluginsProvider;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/db/novel_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/novel_repository.dart';
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../js/js_sources_provider.dart';
import '../runtime/json_file_store.dart';
import '../runtime/runtime_providers.dart';
import 'novel_browser_mode.dart';
import 'novel_js_context.dart';
import 'novel_repo.dart';
import 'novel_source_manager.dart';
import 'novel_storage.dart';
import 'novel_transport.dart';

/// The `novel_source_repo` table through F2's [NovelRepository].
class DatabaseNovelRepoStore implements NovelRepoStore {
  DatabaseNovelRepoStore(this._repository);

  final NovelRepository _repository;

  @override
  Future<List<NovelSourceRepoRecord>> novelSourceRepos() async => _repository.sourceRepos();

  @override
  Future<void> saveNovelSourceRepo(NovelSourceRepoRecord repo) async => _repository.saveSourceRepo(repo);

  @override
  Future<void> removeNovelSourceRepo(String url) async => _repository.removeSourceRepo(url);
}

/// The repository store; tests override it with [InMemoryNovelRepoStore].
final novelRepoStoreProvider = Provider<NovelRepoStore>(
  (ref) => DatabaseNovelRepoStore(ref.watch(novelRepositoryProvider)),
);

/// The bundled novel runtime scripts, checked against `SHA256SUMS`.
final novelScriptsProvider = FutureProvider<NovelScripts>((ref) => NovelRuntimeAssets.load());

/// Requests of novel plugins: a guarded client on the shared cookies, with the WebView hand-off.
final novelTransportProvider = FutureProvider<NovelHttpTransport>((ref) async {
  final clients = await ref.watch(sourceHttpClientsProvider.future);
  return ClientNovelTransport(clients.client(guarded: true));
});

/// A per-plugin transport that replaces the shared one. Null: the manager gives each plugin a
/// [BrowserModeNovelTransport] (iOS `NovelBrowserTransport`), which fetches the hosts whose "Load through browser"
/// switch is on from a hidden page of the shared [browserTransportProvider].
final novelBrowserTransportProvider = Provider<NovelHttpTransport Function(String pluginId)?>((ref) => null);

/// The "Load through browser" switches and the hosts each plugin asked: `<app support>/novel-browser-hosts.json`.
final novelBrowserHostsStoreProvider = FutureProvider<NovelBrowserHosts>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  return NovelBrowserHosts(JsonFileStore(File(p.join(root.path, 'novel-browser-hosts.json'))));
});

/// The plugins' key-value storage: `<app support>/novel-plugin-storage.json`.
final novelPluginStorageProvider = FutureProvider<NovelPluginStorage>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  return FileNovelPluginStorage(JsonFileStore(File(p.join(root.path, 'novel-plugin-storage.json'))));
});

/// The novel sources: plugins in `<app support>/novel-plugins/<sourceId>/`.
final novelSourceManagerProvider = FutureProvider<NovelSourceManager>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  final hosts = await ref.watch(novelBrowserHostsStoreProvider.future);
  final clients = await ref.watch(sourceHttpClientsProvider.future);
  final guarded = await ref.watch(novelTransportProvider.future);
  NovelHttpTransport browserModeTransport(String pluginId) => BrowserModeNovelTransport(
        inner: guarded,
        hosts: hosts,
        pluginId: pluginId,
        browser: clients.browserTransport,
        userAgents: clients.userAgents,
      );
  final manager = NovelSourceManager(
    store: ref.watch(novelRepoStoreProvider),
    plugins: NovelPluginStore(Directory(p.join(root.path, 'novel-plugins'))),
    engines: ref.watch(jsEnginesProvider),
    scripts: await ref.watch(novelScriptsProvider.future),
    transport: await ref.watch(novelTransportProvider.future),
    storage: await ref.watch(novelPluginStorageProvider.future),
    pluginTransport: ref.watch(novelBrowserTransportProvider) ?? browserModeTransport,
    log: (level, message) => debugPrint('[$level] $message'),
  );
  // The Tsundoku sources of installed extensions are novel sources too (a novel never takes the plugin's place: its
  // id is the source's own).
  ref.listen(mihonNovelPluginsProvider, (_, next) => manager.setExternal(next), fireImmediately: true);
  // A source that changed its id: what was saved under the old one follows it, on every load of the source list.
  ref.listen(legacyNovelIdMovesProvider, (_, moves) async {
    if (moves.isEmpty) return;
    try {
      final store = await ref.read(settingsStoreProvider.future);
      await moveLegacyNovelIds(moves, ref.read(novelRepositoryProvider), store);
    } catch (e) {
      debugPrint('[error] Could not move saved novels to their source\'s new id: $e');
    }
  }, fireImmediately: true);
  ref.onDispose(manager.dispose);
  return manager;
});

/// Installed plugins (valid ones), refreshed after every install and uninstall.
final installedNovelPluginsProvider = StreamProvider<List<InstalledNovelPlugin>>((ref) async* {
  final manager = await ref.watch(novelSourceManagerProvider.future);
  yield manager.installed().valid;
  await for (final _ in manager.changes) {
    yield manager.installed().valid;
  }
});
