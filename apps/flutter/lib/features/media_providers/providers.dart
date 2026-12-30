import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/settings/settings_providers.dart';
import '../../domain/media/media_http.dart';
import '../../sources/js/js_sources_provider.dart';
import '../../sources/media/media_providers.dart';
import 'core/torbox.dart';
import 'core/torrent_models.dart';
import 'nuvio_plugins.dart';
import 'runtime/nuvio_host.dart';
import 'runtime/nuvio_scripts.dart';
import 'torbox/torbox_service.dart';
import 'torrent/torrent_engine.dart';
import 'torrent/torrent_probes.dart';
import 'torrent/torrent_settings.dart';
import 'torrent/torrent_streaming.dart';

/// The prelude, crypto-js and the SkyStream adapter (assets under `lib/features/media_providers/resources/`).
final nuvioScriptsProvider = FutureProvider<NuvioScripts>((ref) => NuvioScripts.load());

/// The Movies & TV ids a title already has, and where a found TMDB id is stored. The app overrides it with the
/// database (`media_external_id`); the default stores nothing, so ids are looked up each time.
final externalIdStoreProvider = Provider<ExternalIdStore?>((ref) => null);

/// TMDB's id for an IMDb id with the build's own TMDB token, when it has one (the app overrides it with its TMDB
/// client); null falls back to the user's own key.
final tmdbFindProvider = Provider<TmdbFindByImdb?>((ref) => null);

/// The Nuvio and SkyStream plugin manager.
final nuvioPluginsProvider = FutureProvider<NuvioPlugins>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  final scripts = await ref.watch(nuvioScriptsProvider.future);
  final transport = await ref.watch(mediaTransportProvider.future);
  final plugins = NuvioPlugins(
    directory: p.join(root.path, 'Plugins'),
    host: NuvioHost(
      engines: ref.watch(jsEnginesProvider),
      scripts: scripts,
      transport: transport,
      log: (level, message) => stderr.writeln('[$level] $message'),
    ),
    transport: transport,
    secrets: ref.watch(mediaSecretStoreProvider),
    tmdbFind: ref.watch(tmdbFindProvider),
  );
  await plugins.loadKey();
  ref.onDispose(plugins.dispose);
  return plugins;
});

/// The stored repositories, refreshed after every change (add, update, remove, switch, TMDB key).
/// Not an `async*` body: one that waits on [nuvioPluginsProvider] while both are disposed (a screen closed before
/// the plug-ins loaded) throws from its cancelled generator, an uncaught error.
final nuvioReposProvider = StreamProvider<List<NuvioRepoState>>((ref) {
  final repos = StreamController<List<NuvioRepoState>>();
  StreamSubscription<void>? changes;
  ref.watch(nuvioPluginsProvider.future).then(
    (plugins) {
      if (repos.isClosed) return;
      repos.add([...plugins.repos]);
      changes = plugins.changes.listen((_) {
        if (!repos.isClosed) repos.add([...plugins.repos]);
      });
    },
    onError: (Object error, StackTrace stack) {
      if (!repos.isClosed) repos.addError(error, stack);
    },
  );
  ref.onDispose(() {
    changes?.cancel();
    repos.close();
  });
  return repos.stream;
});

/// The HTTP client the TorBox calls go through.
final torBoxHttpProvider = Provider<MediaHttp>((ref) => DioMediaHttp());

final torBoxServiceProvider = FutureProvider<TorBoxService>((ref) async {
  final service = TorBoxService(http: ref.watch(torBoxHttpProvider), secrets: ref.watch(mediaSecretStoreProvider));
  await service.load();
  ref.onDispose(service.dispose);
  return service;
});

/// TorBox's connection state for Settings: `(connected, account)`, refreshed after every change.
final torBoxStateProvider = StreamProvider<({bool connected, TorBoxAccount? account})>((ref) async* {
  final service = await ref.watch(torBoxServiceProvider.future);
  yield (connected: service.connected, account: service.account);
  await for (final _ in service.changes) {
    yield (connected: service.connected, account: service.account);
  }
});

/// The torrent engine: the FFI one where the library is bundled, else the unavailable one. The app may override it
/// with a plugin-backed engine.
final torrentEngineProvider = Provider<TorrentEngine>((ref) => FfiTorrentEngine.tryOpen() ?? const UnavailableTorrentEngine());

final vpnProbeProvider = Provider<VpnProbe>((ref) => platformVpnProbe());

final freeSpaceProbeProvider = Provider<FreeSpaceProbe>((ref) => const ChannelFreeSpace());

/// Where torrents download: emptied by the engine at launch.
final torrentCacheDirectoryProvider = FutureProvider<String>((ref) async {
  final base = await getTemporaryDirectory();
  return p.join(base.path, 'torrents');
});

final torrentStreamingProvider = Provider<TorrentStreaming>((ref) {
  final streaming = TorrentStreaming(
    engine: ref.watch(torrentEngineProvider),
    vpnProbe: ref.watch(vpnProbeProvider),
    freeSpaceProbe: ref.watch(freeSpaceProbeProvider),
    settings: () => ref.read(torrentSettingsProvider),
    cacheDirectory: () => ref.read(torrentCacheDirectoryProvider.future),
  );
  ref.listen(torrentSettingsProvider, (_, _) => unawaited(streaming.settingsChanged()));
  ref.onDispose(streaming.dispose);
  return streaming;
});

/// The player's offer path (torrents and TorBox placeholders), once TorBox has loaded its key.
final streamOffersProvider = FutureProvider<StreamOffers>((ref) async {
  final torbox = await ref.watch(torBoxServiceProvider.future);
  return StreamOffers(torbox: torbox, torrents: ref.watch(torrentStreamingProvider));
});

/// What torrent streaming allows now (the picker lists torrents only when [TorrentAvailability.allowed]).
final torrentAvailabilityProvider = FutureProvider.autoDispose<TorrentAvailability>((ref) {
  ref.watch(torrentSettingsProvider);
  return ref.watch(torrentStreamingProvider).availability();
});

/// Whether the settings store is open (the torrent settings read from it).
final mediaProvidersReadyProvider = Provider<bool>((ref) => ref.watch(settingsStoreProvider).hasValue);
