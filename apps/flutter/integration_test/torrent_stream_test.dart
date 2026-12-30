// Real network, real engine: Torrentio answers The Shawshank Redemption (tt0111161), the bundled Rust engine
// (packages/yorin_torrent, found with dlsym in the app binary) starts the player's best torrent, and media_kit reads
// the loopback stream until it knows the video's length. Proves "Torrentio can't find streams" end to end on iOS.
//
//   flutter run -t integration_test/torrent_stream_test.dart -d "Yorin Test"   (prints "All tests passed!")
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/core/torrent_models.dart';
import 'package:yorin/features/media_providers/torrent/torrent_engine.dart';
import 'package:yorin/features/media_providers/torrent/torrent_probes.dart';
import 'package:yorin/features/media_providers/torrent/torrent_settings.dart';
import 'package:yorin/features/media_providers/torrent/torrent_streaming.dart';
import 'package:yorin/features/media_sources/stream_jobs.dart';
import 'package:yorin/features/stremio/core/stremio_client.dart';
import 'package:yorin/features/stremio/core/stremio_streams.dart' as addon;
import 'package:yorin/player/media_kit_engine.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_offers.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

const _torrentio = 'https://torrentio.strem.fun/manifest.json';

class _NoVpn implements VpnProbe {
  @override
  Future<VpnCheck> check() async => const VpnCheck(active: false);
}

class _FreeSpace implements FreeSpaceProbe {
  @override
  Future<int?> freeBytes() async => 20 * 1000 * 1000 * 1000;
}

/// `LivePlayerOffers` without Riverpod.
class _Offers implements PlayerOffers {
  _Offers(this.torrents);
  final TorrentStreaming torrents;

  @override
  bool get acknowledged => true;
  @override
  Future<void> acknowledge() async {}
  @override
  bool isOffer(String? url) => TorrentStreaming.isOffer(url);
  @override
  bool isTorrentOffer(String? url) => TorrentStreaming.isOffer(url);
  @override
  bool isTorrent(String? url) => torrents.isTorrent(url);
  @override
  bool isStarted(String? url) => torrents.isTorrent(url);
  @override
  StremioTorrent? torrentFor(String url) => torrents.torrentFor(url);
  @override
  String? spaceProblem(String offerUrl) => torrents.spaceProblemNow(offerUrl);
  @override
  Future<MediaStream> start(String url) => torrents.startOffer(url);
  @override
  void keepOnly(String? url) => torrents.keepOnly(url);
  @override
  void playerClosed() => torrents.playerClosed();
  @override
  Future<TorrentStreamStatus?> status(String url) => torrents.status(url);
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  test('Torrentio tt0111161 plays through the bundled engine into the player', () async {
    final engine = FfiTorrentEngine.tryOpen();
    expect(engine, isNotNull, reason: 'the yorin_torrent_* symbols are in the app binary');

    final raw = await StremioClient(http: DioMediaHttp()).streams(_torrentio, type: 'movie', videoId: 'tt0111161');
    final result = StreamJobs.adapt(addon.StremioStreams.map(raw, addonName: 'Torrentio'));
    // ignore: avoid_print
    print('Torrentio: ${raw.length} streams, ${result.torrents.length} torrents');
    expect(result.torrents, isNotEmpty);

    final cache = await Directory.systemTemp.createTemp('torrents');
    final torrents = TorrentStreaming(
      engine: engine!,
      vpnProbe: _NoVpn(),
      freeSpaceProbe: _FreeSpace(),
      settings: () => const TorrentSettings(enabled: true, requireVpn: false, acknowledged: true),
      cacheDirectory: () async => cache.path,
    );
    expect(await torrents.availability(), TorrentAvailability.allowed);
    final offers = await torrents.offers(result.torrents);

    final video = MediaKitEngine(withVideo: false);
    await (video.player.platform as NativePlayer).setProperty('ao', 'null');
    final model = PlayerModel(
      session: PlaybackSession(
        title: 'The Shawshank Redemption',
        kind: PlayerMediaKind.movie,
        episodes: const [PlayerEpisode(id: 1, number: 1)],
        startEpisodeId: 1,
        resolve: (_) async => [...result.streams, ...offers],
      ),
      engine: video,
      settings: PlayerSettings(),
      platform: PlayerPlatform.basic(),
      deps: PlayerDeps(offers: _Offers(torrents)),
      autoTimers: false,
    );
    await model.start();
    final url = model.activeStream?.url;
    // ignore: avoid_print
    print('Player opened ${model.activeOfferUrl} → $url (phase ${model.phase}, ${model.failureMessage})');
    expect(url, startsWith('http://127.0.0.1:'));
    // A torrent waits for peers: mpv's network timeout is 100 s, not media_kit's 5 s (iOS `waitsForPeers`).
    final timeout = await (video.player.platform as NativePlayer).getProperty('network-timeout');
    // ignore: avoid_print
    print('mpv network-timeout $timeout');
    expect(double.parse(timeout), 100);

    // The engine finds peers and serves the file; mpv reads its header and learns the length.
    final deadline = DateTime.now().add(const Duration(minutes: 4));
    while (video.state.duration == Duration.zero && DateTime.now().isBefore(deadline)) {
      final status = await torrents.status(url!);
      // ignore: avoid_print
      print('torrent ${status?.phase} peers ${status?.peers} down ${status?.downBps} B/s have ${status?.have}');
      if (video.state.error != null) break;
      await Future<void>.delayed(const Duration(seconds: 5));
    }
    // ignore: avoid_print
    print('player: duration ${video.state.duration}, error ${video.state.error}');
    expect(video.state.duration, greaterThan(const Duration(minutes: 60)), reason: '${video.state.error}');
    model.close();
    await engine.closeAll();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
