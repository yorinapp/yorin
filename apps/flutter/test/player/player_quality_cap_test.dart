import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_logic.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

const _master = '#EXTM3U\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360\n360/index.m3u8\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720\n720/index.m3u8\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080\n1080/index.m3u8\n';

/// The system engines (AVPlayer, Media3): no bitrate cap of their own.
class _SystemEngine extends FakeEngine {
  _SystemEngine() : super(startsOnOpen: true);

  final opens = <PlayerArgs>[];

  @override
  bool get capsHlsItself => false;

  @override
  Future<void> open(PlayerArgs args) async {
    opens.add(args);
    await super.open(args);
  }
}

class _Cellular implements NetworkPath {
  const _Cellular();
  @override
  Future<bool> isExpensive() async => true;
}

(PlayerModel, _SystemEngine, List<int?>) _make({int? defaultQuality, int? cellularQuality, bool cellular = false}) {
  final engine = _SystemEngine();
  final caps = <int?>[];
  final settings = PlayerSettings()
    ..defaultQuality = defaultQuality
    ..defaultQualityCellular = cellularQuality
    ..cellularPolicy = CellularPolicy.always
    ..onlineSubtitlesAuto = false;
  final model = PlayerModel(
    session: PlaybackSession(
      title: 'Frieren',
      kind: PlayerMediaKind.anime,
      episodes: const [PlayerEpisode(id: 1, number: 1)],
      startEpisodeId: 1,
      resolve: (_) async => [
        MediaStream(url: 'https://cdn.example/master.m3u8', label: 'HD-1', container: StreamContainer.hls),
      ],
    ),
    engine: engine,
    settings: settings,
    platform: cellular ? PlayerPlatform.basic().copyWith(network: const _Cellular()) : PlayerPlatform.basic(),
    deps: PlayerDeps(
      fetch: (url, _) async => utf8.encode(_master),
      proxyUrl: (url, headers, {maxBitrate}) async {
        caps.add(maxBitrate);
        return Uri.parse('http://127.0.0.1:9/r0/x/${url.pathSegments.last}');
      },
    ),
    autoTimers: false,
  );
  return (model, engine, caps);
}

Future<void> _settle() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('picking a quality reopens the stream through the proxy with that variant as the cap', () async {
    final (model, engine, caps) = _make();
    await model.start();
    await _settle();
    expect(engine.opens.single.url, 'https://cdn.example/master.m3u8', reason: 'Auto: no cap, no proxy');
    final q720 = model.qualities.firstWhere((q) => q.height == 720);
    model.selectQuality(q720);
    await _settle();
    expect(caps, [2500000]);
    expect(engine.opens.last.url, startsWith('http://127.0.0.1:9/r0/'));
    expect(engine.opens.last.maxBitrate, 2500000);
    model.selectQuality(PlayerQuality.auto);
    await _settle();
    expect(engine.opens.last.url, 'https://cdn.example/master.m3u8', reason: 'Auto removes the cap');
  });

  test('Default quality applies to the stream that is playing, and Cellular when on mobile data', () async {
    final (model, engine, caps) = _make(defaultQuality: 1080, cellularQuality: 360, cellular: true);
    await model.start();
    await _settle();
    expect(model.quality.height, 360);
    expect(caps, [800000]);
    expect(engine.opens.last.maxBitrate, 800000);
  });

  test('a default quality that is the best variant needs no reopen', () async {
    final (model, engine, caps) = _make(defaultQuality: 1080);
    await model.start();
    await _settle();
    expect(model.quality.height, 1080);
    expect(engine.opens.length, 1);
    expect(caps, isEmpty);
  });
}
