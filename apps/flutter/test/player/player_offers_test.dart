import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/core/torrent_models.dart';
import 'package:yorin/features/media_providers/torrent/torrent_engine.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_offers.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

/// A torrent engine that starts listed torrents on a loopback URL (iOS `PlayerModel.startOffer` in tests).
class FakeOffers implements PlayerOffers {
  FakeOffers({this.acknowledged = true, this.failStart});

  @override
  bool acknowledged;
  final String? failStart;
  final calls = <String>[];
  final started = <String, String>{};

  @override
  Future<void> acknowledge() async {
    calls.add('acknowledge');
    acknowledged = true;
  }

  @override
  bool isOffer(String? url) => url?.startsWith('yorin-') ?? false;

  @override
  bool isTorrentOffer(String? url) => url?.startsWith('yorin-torrent://') ?? false;

  @override
  bool isTorrent(String? url) => started.containsValue(url);

  @override
  bool isStarted(String? url) => isTorrent(url);

  @override
  StremioTorrent? torrentFor(String url) => null;

  @override
  String? spaceProblem(String offerUrl) => null;

  @override
  Future<MediaStream> start(String url) async {
    calls.add('start $url');
    if (failStart != null) throw Exception(failStart);
    final loopback = 'http://127.0.0.1:9/t/${started.length}/video.mkv';
    started[url] = loopback;
    return MediaStream(url: loopback, label: 'Torrentio', container: StreamContainer.mkv);
  }

  @override
  void keepOnly(String? url) => calls.add('keepOnly $url');

  @override
  void playerClosed() => calls.add('playerClosed');

  @override
  Future<TorrentStreamStatus?> status(String url) async =>
      const TorrentStreamStatus(phase: TorrentPhase.findingPeers, peers: 3, length: 1900000000);
}

PlayerModel _model(List<MediaStream> streams, FakeOffers offers, {FakeEngine? engine}) => PlayerModel(
  session: PlaybackSession(
    title: 'The Shawshank Redemption',
    kind: PlayerMediaKind.movie,
    episodes: const [PlayerEpisode(id: 1, number: 1)],
    startEpisodeId: 1,
    resolve: (_) async => streams,
  ),
  engine: engine ?? FakeEngine(startsOnOpen: false),
  settings: PlayerSettings(),
  platform: PlayerPlatform.basic(),
  deps: PlayerDeps(offers: offers, fetch: (_, _) async => '#EXTM3U\n'.codeUnits),
  autoTimers: false,
);

final _torrent = MediaStream(url: 'yorin-torrent://abc:0', label: 'Torrentio · P2P', quality: '1080p');
final _web = MediaStream(url: 'https://cdn.example/movie.m3u8', label: 'Debrid', container: StreamContainer.hls);

void main() {
  test('a torrent-only title plays: the offer starts, its loopback stream loads with the torrent deadline', () async {
    final offers = FakeOffers();
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model([_torrent], offers, engine: engine);
    await model.start();
    expect(offers.calls, contains('start yorin-torrent://abc:0'));
    expect(engine.opened?.url, 'http://127.0.0.1:9/t/0/video.mkv');
    // The started torrent is claimed by the load, so torrent streaming doesn't close it as unclaimed.
    expect(offers.calls, contains('keepOnly http://127.0.0.1:9/t/0/video.mkv'));
    expect(model.activeOfferUrl, 'yorin-torrent://abc:0');
    expect(model.lastStartDeadline, 100);
    await Future<void>.delayed(Duration.zero);
    expect(model.torrentLoadingLine, 'Finding peers (3)… · 1.9 GB');
    model.close();
    expect(offers.calls.last, 'playerClosed');
  });

  test('web and debrid streams play before listed torrents', () async {
    final offers = FakeOffers();
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model([_torrent, _web], offers, engine: engine);
    await model.start();
    expect(engine.opened?.url, _web.url);
    expect(model.streams.last.stream.url, _torrent.url);
    expect(model.lastStartDeadline, 20);
  });

  test('a listed torrent waits for the one-time explanation, then starts', () async {
    final offers = FakeOffers(acknowledged: false);
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model([_torrent], offers, engine: engine);
    await model.start();
    expect(model.torrentConsent?.stream.url, _torrent.url);
    expect(offers.calls.where((c) => c.startsWith('start')), isEmpty);
    model.answerTorrentConsent(true);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(offers.calls, contains('acknowledge'));
    expect(offers.calls, contains('start ${_torrent.url}'));
  });

  test('a torrent that gets no peers is started again once', () async {
    final offers = FakeOffers();
    final model = _model([_torrent, _web], offers);
    // Only the torrent is offered first: the web stream joins later.
    model.session.pinnedStreamUrl = _torrent.url;
    await model.start();
    expect(offers.calls.where((c) => c.startsWith('start')).length, 1);
    model.streamFailed('No peers found for this torrent');
    await Future<void>.delayed(Duration.zero);
    expect(model.toast, 'No peers yet · retrying…');
    expect(offers.calls.where((c) => c.startsWith('start')).length, 2);
    expect(offers.calls, contains('keepOnly null'));
  });

  test('the dead end reads the same for movies and episodes', () {
    expect(TorrentLoadingLine.of(null), 'Getting torrent info…');
    expect(
      TorrentLoadingLine.of(
        const TorrentStreamStatus(phase: TorrentPhase.streaming, peers: 12, have: 76000000, length: 1900000000),
      ),
      'Buffering 4% of 1.9 GB · 12 peers',
    );
  });
}
