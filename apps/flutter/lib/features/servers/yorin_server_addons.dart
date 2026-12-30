/// A Yorin server's CloudStream extensions as managed Stremio add-ons (iOS `YorinServerHub.syncAddons`, which installs
/// through `StremioHub`). Without this the server's extensions are listed and installed on the server, but nothing in
/// the app (Browse, Search, a title's streams) ever asks them.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../stremio/core/stremio_addons.dart' show StremioSecrets;
import '../stremio/data/stremio_hub.dart';
import '../../sources/runtime/yorin_server/cloudstream_repo_logic.dart' show CloudStreamRepoLogic;
import '../../sources/runtime/yorin_server/yorin_server_client.dart' show YorinServerRepo;
import 'yorin_server_hub.dart';

/// Installs each server extension's manifest in the add-on store; the row key is the one the store keeps it under.
class StremioManagedAddons implements ManagedAddonSink {
  StremioManagedAddons(this._ref);
  final Ref _ref;

  @override
  Future<ManagedAddon?> install(String manifestUrl) async {
    final hub = _ref.read(stremioHubProvider.notifier);
    await hub.start();
    final preview = await hub.preview(manifestUrl);
    await hub.install(preview);
    final key = StremioSecrets.isSecret(manifestUrl: preview.url, configurable: preview.manifest.configurable)
        ? StremioSecrets.placeholderKey(preview.url)
        : preview.url;
    return ManagedAddon(rowKey: key, name: preview.manifest.name);
  }

  @override
  Future<void> remove(String rowKey) async {
    final hub = _ref.read(stremioHubProvider.notifier);
    await hub.start();
    final addon = _ref.read(stremioHubProvider).byKey(rowKey);
    if (addon != null) await hub.remove(addon);
  }
}

/// The overrides that hand the server's extensions to the add-on store and mark them as managed by that server.
final yorinServerAddonOverrides = [
  managedAddonSinkProvider.overrideWith(StremioManagedAddons.new),
  stremioAddonOwnerProvider.overrideWith((ref, key) {
    ref.watch(yorinServerHubProvider);
    for (final s in ref.read(yorinServerHubProvider.notifier).allRecords) {
      if (s.addons.values.contains(key)) return StremioAddonOwner(name: s.name, isPaused: s.isPaused, isCompanion: s.isCompanion);
    }
    return null;
  }),
  stremioAddonIconProvider.overrideWith((ref, key) {
    ref.watch(yorinServerHubProvider);
    return ref.read(yorinServerHubProvider.notifier).iconUrlForAddon(key);
  }),
  stremioAddonExtensionTypesProvider.overrideWith((ref, key) {
    ref.watch(yorinServerHubProvider);
    return ref.read(yorinServerHubProvider.notifier).extensionTypesForAddon(key);
  }),
  stremioAddonRepoNameProvider.overrideWith((ref, key) {
    ref.watch(yorinServerHubProvider);
    return ref.read(yorinServerHubProvider.notifier).repoNameForAddon(key);
  }),
  stremioCloudStreamReposProvider.overrideWith((ref) {
    ref.watch(yorinServerHubProvider);
    final servers = ref.read(yorinServerHubProvider.notifier).allRecords;
    final cache = ref.read(yorinServerHubProvider.notifier).repoCache;
    return [
      for (final server in servers)
        for (final repo in cache[server.serverId] ?? const <YorinServerRepo>[])
          (
            serverId: server.serverId,
            url: repo.url,
            name: repo.name,
            installed: repo.extensions.where((e) => e.isInstalled).length,
            total: repo.extensionCount,
            updates: repo.extensions.where(CloudStreamRepoLogic.hasUpdate).length,
            paused: server.isPaused,
          ),
    ];
  }),
  stremioAddonAnimeKindProvider.overrideWith((ref, manifestUrl) {
    ref.watch(yorinServerHubProvider);
    for (final s in ref.read(yorinServerHubProvider.notifier).allRecords) {
      final kind = s.animeAddons[manifestUrl];
      if (kind != null) return kind;
    }
    return null;
  }),
];
