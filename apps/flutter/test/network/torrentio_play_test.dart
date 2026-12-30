/// Real network: Torrentio answers The Shawshank Redemption (tt0111161) with torrents only; Play lists them as P2P
/// offers after the web streams, and the player starts the first one and opens its loopback stream (the reported
/// "Torrentio can't find streams"). Run with `flutter test test/network/torrentio_play_test.dart`.
@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/core/torrent_models.dart';
import 'package:yorin/features/media_providers/torrent/torrent_engine.dart';
import 'package:yorin/features/media_providers/torrent/torrent_probes.dart';
import 'package:yorin/features/media_providers/torrent/torrent_settings.dart';
import 'package:yorin/features/media_providers/torrent/torrent_streaming.dart';
import 'package:yorin/features/media_sources/stream_jobs.dart';
import 'package:yorin/features/stremio/core/stremio_client.dart';
import 'package:yorin/features/stremio/core/stremio_streams.dart' as addon;
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_offers.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import '../player/fake_engine.dart';

const _torrentio = 'https://torrentio.strem.fun/manifest.json';

/// The engine side: a started torrent is served on a loopback URL.
class _LoopbackTorrents implements TorrentEngine {
  final opened = <String>[];

  @override
  bool get isAvailable => true;
  @override
  Future<void> init(String cacheDir) async {}
  @override
  Future<void> configure({required int uploadKbps, required int cacheGb}) async {}
  @override
  Future<TorrentOpened> open({
    required String infoHash,
    int? fileIdx,
    List<String> sources = const [],
    String? filename,
    int season = 0,
    int episode = 0,
    String? name,
  }) async {
    opened.add(infoHash);
    return TorrentOpened(id: opened.length, url: 'http://127.0.0.1:7/t/${opened.length}/$infoHash.mkv');
  }

  @override
  Future<void> close(int id) async {}
  @override
  Future<void> closeAll() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<TorrentStreamStatus?> status(int id) async => const TorrentStreamStatus(phase: TorrentPhase.findingPeers);
  @override
  Future<void> pauseAll() async {}
  @override
  Future<void> resumeAll() async {}
  @override
  Future<int> cacheBytes() async => 0;
  @override
  Future<int> clearCache() async => 0;
}

class _NoVpn implements VpnProbe {
  @override
  Future<VpnCheck> check() async => const VpnCheck(active: false);
}

/// `LivePlayerOffers` without Riverpod: the real torrent streaming on the loopback engine.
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

/// The device's free space, as the Runner's `app.yorin/storage` channel reports it: 20 GB, so Torrentio's 4K remuxes
/// (40-60 GB) don't fit and Play must skip them, as iOS does.
class _FreeSpace implements FreeSpaceProbe {
  _FreeSpace(this.bytes);
  final int bytes;
  var reads = 0;
  @override
  Future<int?> freeBytes() async {
    reads += 1;
    return bytes;
  }
}

void main() {
  test('Torrentio returns streams for tt0111161 and the first torrent reaches the player', () async {
    final client = StremioClient(http: DioMediaHttp());
    final raw = await client.streams(_torrentio, type: 'movie', videoId: 'tt0111161');
    final result = StreamJobs.adapt(addon.StremioStreams.map(raw, addonName: 'Torrentio'));
    // ignore: avoid_print
    print('Torrentio: ${raw.length} streams, ${result.streams.length} web, ${result.torrents.length} torrents');
    expect(result.torrents, isNotEmpty, reason: 'Torrentio answers with info hashes');

    final engine = _LoopbackTorrents();
    final free = _FreeSpace(20 * 1000 * 1000 * 1000);
    final torrents = TorrentStreaming(
      engine: engine,
      vpnProbe: _NoVpn(),
      freeSpaceProbe: free,
      settings: () => const TorrentSettings(acknowledged: true),
      cacheDirectory: () async => '/tmp/yorin-torrent-test',
    );
    final offers = await torrents.offers(result.torrents);
    // Free space was read before the list came back: Play decides on a real reading, never on "unknown".
    expect(free.reads, 1);
    expect(torrents.lastFreeBytes, free.bytes);
    final tooBig = [
      for (final o in offers)
        if (torrents.spaceProblemNow(o.url) != null) o.url,
    ];
    // ignore: avoid_print
    print('${tooBig.length} of ${offers.length} torrents are too big for ${free.bytes ~/ 1000000000} GB free');
    expect(offers.first.url, startsWith('yorin-torrent://'));
    expect(offers.first.label, 'Torrentio · P2P');

    // What Play hands the player (`stremioPlayStreams`): web streams, then the torrents as offers.
    final listed = [...result.streams, ...offers];
    final video = FakeEngine(startsOnOpen: false);
    final model = PlayerModel(
      session: PlaybackSession(
        title: 'The Shawshank Redemption',
        kind: PlayerMediaKind.movie,
        episodes: const [PlayerEpisode(id: 1, number: 1)],
        startEpisodeId: 1,
        resolve: (_) async => listed,
      ),
      engine: video,
      settings: PlayerSettings(),
      platform: PlayerPlatform.basic(),
      deps: PlayerDeps(offers: _Offers(torrents)),
      autoTimers: false,
    );
    await model.start();
    expect(model.phase, isNot(PlayerPhase.failed), reason: model.failureMessage);
    // The ranker's best torrent (by quality) started, and its loopback stream is what the player opened.
    expect(engine.opened, hasLength(1));
    expect(result.torrents.map((t) => t.infoHash), contains(engine.opened.single));
    // The torrent that started fits: a too-big 4K was skipped, not started and failed.
    expect(tooBig, isNot(contains(model.activeOfferUrl)));
    final started = result.torrents.firstWhere((t) => t.infoHash == engine.opened.single);
    expect(TorrentSpace.fits(TorrentSpace.sizeOf(started), free: free.bytes), isTrue);
    expect(video.opened?.url, 'http://127.0.0.1:7/t/1/${engine.opened.single}.mkv');
    // A torrent waits for peers: the engine gives it mpv's 100 s network timeout, not 20 s (iOS `waitsForPeers`).
    expect(video.opened?.waitsForPeers, isTrue);
    // ignore: avoid_print
    print('Playing ${model.activeOfferUrl} → ${video.opened?.url}');
    // The load claimed it: torrent streaming no longer counts it as unclaimed.
    expect(torrents.isTorrent(video.opened?.url), isTrue);
    model.close();
    torrents.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));
}
