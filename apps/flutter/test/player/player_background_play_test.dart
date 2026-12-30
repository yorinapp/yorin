import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_native_bridge.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

Future<(PlayerModel, FakeEngine)> _playing(PlayerSettings settings) async {
  final engine = FakeEngine();
  final model = PlayerModel(
    session: PlaybackSession(
      title: 'Frieren',
      kind: PlayerMediaKind.anime,
      episodes: const [PlayerEpisode(id: 1, number: 1)],
      startEpisodeId: 1,
      resolve: (_) async => [MediaStream(url: 'https://cdn.example/ep.mp4', label: 'HD')],
    ),
    engine: engine,
    settings: settings,
    platform: PlayerPlatform.basic(),
    deps: PlayerDeps(),
    autoTimers: false,
  );
  await model.start();
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  engine.calls.clear();
  return (model, engine);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Keep playing in the background is off by default and on the native key', () {
    expect(PlayerSettings().backgroundPlay, isFalse);
    expect(PlayerSettingKeys.backgroundPlay.name, 'player_background_play');
  });

  test('Android: leaving the app pauses unless Keep playing in the background is on', () async {
    final (model, engine) = await _playing(PlayerSettings());
    expect(model.isPlaying, isTrue);
    final bridge = PlayerNativeBridge(model: model, platform: PlayerPlatform.basic(), androidPolicy: true);
    bridge.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(engine.calls, contains('pause'));
    bridge.dispose();
  });

  test('Android: with the setting on the sound goes on', () async {
    final (model, engine) = await _playing(PlayerSettings()..backgroundPlay = true);
    final bridge = PlayerNativeBridge(model: model, platform: PlayerPlatform.basic(), androidPolicy: true);
    bridge.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(engine.calls, isNot(contains('pause')));
    bridge.dispose();
  });

  test('Android: the PiP window keeps playing', () async {
    final (model, engine) = await _playing(PlayerSettings());
    final bridge = PlayerNativeBridge(model: model, platform: PlayerPlatform.basic(), androidPolicy: true);
    bridge.inPip.value = true;
    bridge.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(engine.calls, isNot(contains('pause')));
    bridge.dispose();
  });

  test('other platforms are left as they were', () async {
    final (model, engine) = await _playing(PlayerSettings());
    final bridge = PlayerNativeBridge(model: model, platform: PlayerPlatform.basic(), androidPolicy: false);
    bridge.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(engine.calls, isNot(contains('pause')));
    bridge.dispose();
  });
}
