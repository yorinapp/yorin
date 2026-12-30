import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/player/player_providers.dart';
import 'package:yorin/features/player/player_screen.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_platform.dart';

import 'fake_engine.dart';

class _Background implements BackgroundPlayback {
  final updates = <({String title, bool playing})>[];
  final controller = StreamController<PlayerRemoteCommand>.broadcast();
  bool started = false;
  bool stopped = false;

  @override
  Stream<PlayerRemoteCommand> get commands => controller.stream;

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> stop() async => stopped = true;

  @override
  Future<void> update({
    required String title,
    String? subtitle,
    String? artworkUrl,
    required Duration duration,
    required Duration position,
    required bool playing,
    required double rate,
  }) async => updates.add((title: title, playing: playing));
}

class _Pip implements PictureInPicture {
  final controller = StreamController<bool>.broadcast();
  int entered = 0;

  @override
  Stream<bool> get active => controller.stream;

  @override
  Future<bool> enter({required double aspectRatio, String? url, Map<String, String> headers = const {}, int positionMs = 0}) async {
    entered++;
    return true;
  }

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> setAutomatic(bool on, {required double aspectRatio}) async {}
}

void main() {
  testWidgets('now playing follows the player; lock-screen pause pauses; PiP hides the controls', (tester) async {
    final engine = FakeEngine();
    final background = _Background();
    final pip = _Pip();
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        playerEngineFactoryProvider.overrideWithValue(() => engine),
        playerPlatformProvider.overrideWithValue(PlayerPlatform.basic().copyWith(background: background, pip: pip)),
      ],
      child: const CupertinoApp(
        home: PlayerScreen(
          immersive: false,
          args: PlayerArgs(url: 'https://a.example/m.m3u8', title: 'Frieren', subtitle: 'Episode 3'),
        ),
      ),
    ));
    await tester.pump();
    expect(background.started, isTrue);
    expect(background.updates.any((u) => u.title == 'Frieren'), isTrue);

    background.controller.add(PlayerRemoteCommand.pause);
    await tester.pump();
    expect(engine.calls, contains('pause'));

    pip.controller.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 0);

    pip.controller.add(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(background.stopped, isTrue);
  });
}
