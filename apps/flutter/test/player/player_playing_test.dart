import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/player/media_kit_engine.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

final _a = MediaStream(url: 'https://cdn.example/a.m3u8', label: 'A', container: StreamContainer.hls);
final _b = MediaStream(url: 'https://cdn.example/b.m3u8', label: 'B', container: StreamContainer.hls);

PlayerModel _model(FakeEngine engine) => PlayerModel(
  session: PlaybackSession(
    title: 'Frieren',
    kind: PlayerMediaKind.anime,
    episodes: const [PlayerEpisode(id: 1, number: 1)],
    startEpisodeId: 1,
    resolve: (_) async => [_a, _b],
  ),
  engine: engine,
  settings: PlayerSettings(),
  platform: PlayerPlatform.basic(),
  autoTimers: false,
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('playing again after a pause shows Pause (iOS playingChanged)', () async {
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model(engine);
    await model.start();
    engine.emit(engine.state.copyWith(playing: true, duration: const Duration(minutes: 24), position: const Duration(seconds: 1)));
    await _settle();
    expect(model.streamStarted, isTrue);
    expect(model.isPlaying, isTrue);

    // Paused outside the button (an interruption), then mpv plays again.
    engine.emit(engine.state.copyWith(playing: false));
    await _settle();
    expect(model.isPlaying, isFalse);
    expect(model.phase, PlayerPhase.paused);
    engine.emit(engine.state.copyWith(playing: true));
    await _settle();
    expect(model.isPlaying, isTrue);
    expect(model.phase, PlayerPhase.playing);
    model.close();
  });

  test("the previous stream's late states don't start the next one before the engine's reset", () async {
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model(engine);
    await model.start();
    engine.emit(engine.state.copyWith(playing: true, duration: const Duration(minutes: 24), position: const Duration(minutes: 3)));
    await _settle();
    expect(model.streamStarted, isTrue);

    // Switch streams; a stale tick from A arrives before B's open resets the engine.
    model.select(_b);
    engine.emit(engine.state.copyWith(position: const Duration(minutes: 3, seconds: 1)));
    await _settle();
    await _settle();
    expect(model.activeStream, _b);
    expect(model.streamStarted, isFalse, reason: "A's tick must not count as B starting");
    expect(model.phase, PlayerPhase.loading);

    // B's own data starts it, and it stays playing.
    engine.emit(const PlayerState().copyWith(playing: true, duration: const Duration(minutes: 24), position: const Duration(seconds: 1)));
    await _settle();
    expect(model.streamStarted, isTrue);
    expect(model.isPlaying, isTrue);
    expect(model.phase, PlayerPhase.playing);
    model.close();
  });

  test('a web stream gets the 20 s network timeout, not a torrent\'s 100 s', () async {
    final engine = FakeEngine(startsOnOpen: false);
    final model = _model(engine);
    await model.start();
    expect(engine.opened?.waitsForPeers, isFalse);
    model.close();
  });

  test("mpv gets iOS MPVEngine's options: 2x volume boost, no auto subtitles, bigger buffers", () {
    final options = Map.fromEntries(MediaKitEngine.engineOptions.map((o) => MapEntry(o.$1, o.$2)));
    expect(options['volume-max'], '200');
    expect(options['sub-auto'], 'no');
    expect(options['embeddedfonts'], 'yes');
    expect(options['demuxer-max-bytes'], '${96 * 1024 * 1024}');
    expect(options['demuxer-max-back-bytes'], '${32 * 1024 * 1024}');
  });
}
