import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/player/player_providers.dart';
import 'package:yorin/features/player/player_screen.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/stream_headers.dart';

import 'fake_engine.dart';

void main() {
  late FakeEngine engine;
  var closed = 0;
  setUp(StreamUserAgent.plainHosts.clear);

  /// A phone held landscape (800 x 360) unless [physicalSize] / [pixelRatio] say otherwise. The model's playlist
  /// fetch (qualities for the .m3u8) is faked: no network in widget tests.
  Future<void> pumpPlayer(
    WidgetTester tester, {
    Size physicalSize = const Size(2400, 1080),
    double pixelRatio = 3,
    bool startsOnOpen = true,
  }) async {
    engine = FakeEngine(startsOnOpen: startsOnOpen);
    closed = 0;
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = pixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        playerEngineFactoryProvider.overrideWithValue(() => engine),
        playerDepsProvider.overrideWithValue(PlayerDeps(fetch: (url, headers) async => '#EXTM3U\n'.codeUnits)),
      ],
      child: CupertinoApp(
        home: PlayerScreen(
          immersive: false,
          onClose: () => closed++,
          args: const PlayerArgs(url: 'https://a.example/m.m3u8', title: 'Frieren', subtitle: 'Episode 3'),
        ),
      ),
    ));
    await tester.pump();
    // What opening the stream did (stop, rate, play) is not under test: each test looks at its own calls.
    engine.calls.clear();
  }

  bool controlsShown(WidgetTester tester) =>
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity == 1;

  testWidgets('opens the args through the engine and shows the title', (tester) async {
    await pumpPlayer(tester);
    expect(engine.opened?.url, 'https://a.example/m.m3u8');
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Episode 3'), findsOneWidget);
    expect(find.text('0:00 / 24:00', findRichText: true), findsOneWidget);
  });

  testWidgets('controls hide after 4 s while playing, and a tap brings them back', (tester) async {
    await pumpPlayer(tester);
    expect(controlsShown(tester), isTrue);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(controlsShown(tester), isFalse);
    await tester.tap(find.byKey(const Key('player.surface')));
    await tester.pumpAndSettle();
    expect(controlsShown(tester), isTrue);
  });

  testWidgets('controls stay while paused', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const Key('player.play')));
    await tester.pump();
    // iOS `PlayerModel.togglePlay` pauses the engine (not a toggle), so the engine sees `pause`.
    expect(engine.calls, contains('pause'));
    expect(engine.state.playing, isFalse);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(controlsShown(tester), isTrue);
  });

  testWidgets('without episodes the transport is only the disc; the +10s chip seeks from the position', (tester) async {
    await pumpPlayer(tester);
    // iOS `PlayerTransport`: previous and next only when the session shows episodes, never ±10 s buttons.
    expect(find.bySemanticsLabel('Back 10 seconds'), findsNothing);
    expect(find.bySemanticsLabel('Previous episode'), findsNothing);
    expect(find.bySemanticsLabel('Next episode'), findsNothing);
    engine.emit(engine.state.copyWith(position: const Duration(seconds: 30)));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('+10s'));
    expect(engine.calls, ['seek 40']);
  });

  testWidgets('dragging the seek bar seeks where the finger lifts, and the controls stay while scrubbing',
      (tester) async {
    await pumpPlayer(tester);
    final bar = find.byKey(const Key('player.seekbar'));
    final rect = tester.getRect(bar);
    final gesture = await tester.startGesture(rect.centerLeft + const Offset(4, 0));
    await gesture.moveTo(rect.center);
    await tester.pump(const Duration(seconds: 6));
    expect(controlsShown(tester), isTrue);
    await gesture.up();
    await tester.pump();
    expect(engine.calls, ['seek 720']);
  });

  testWidgets('the seek bar steps ±10 s for assistive technology', (tester) async {
    await pumpPlayer(tester);
    engine.emit(engine.state.copyWith(position: const Duration(seconds: 30)));
    await tester.pump();
    await tester.pump();
    final bar = tester.widget<Semantics>(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Playback position'),
    );
    bar.properties.onIncrease!();
    bar.properties.onDecrease!();
    expect(engine.calls, ['seek 40', 'seek 20']);
  });

  testWidgets('back button closes; leaving disposes the engine', (tester) async {
    // On an iPad-sized window: on a phone held landscape the chevron leaves full screen instead (iOS
    // `PlayerFullScreenPolicy.backExitsFullScreen`), covered by the next test.
    await pumpPlayer(tester, physicalSize: const Size(2732, 2048), pixelRatio: 2);
    await tester.tap(find.byKey(const Key('player.back')));
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox());
    expect(engine.disposed, isTrue);
  });

  testWidgets('on a phone held landscape the back button leaves full screen, not the player', (tester) async {
    await pumpPlayer(tester);
    expect(find.bySemanticsLabel('Exit full screen'), findsWidgets);
    await tester.tap(find.byKey(const Key('player.back')));
    expect(closed, 0);
  });

  testWidgets('an error before playback shows the error card', (tester) async {
    // The stream must not have started: after it played, iOS keeps the player and only flashes "Playback failed".
    await pumpPlayer(tester, startsOnOpen: false);
    // The first 403 goes out once more with the plain User-Agent (the stream had none of its own); the second fails.
    for (var i = 0; i < 2; i++) {
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await tester.pump();
      await tester.pump();
    }
    expect(find.text("Can't play this episode"), findsOneWidget);
    expect(find.text('The server refused this stream'), findsOneWidget);
    expect(find.text('HTTP error 403 Forbidden'), findsOneWidget);
    await tester.tap(find.text('Close'));
    expect(closed, 1);
  });

  testWidgets('the dead-end card says the reason in words, with the raw text and the count under it', (tester) async {
    await pumpPlayer(tester, startsOnOpen: false);
    // The first 403 goes out once more with the plain User-Agent; the second ends in the dead-end card.
    for (var i = 0; i < 2; i++) {
      engine.emit(engine.state.copyWith(error: 'HTTP 403'));
      await tester.pump();
      await tester.pump();
    }
    expect(find.text('The server refused this stream'), findsOneWidget);
    expect(find.text('HTTP 403'), findsOneWidget);
    expect(find.textContaining('Last error'), findsNothing);
    expect(find.text('Tried 1 stream.'), findsOneWidget);
  });

  testWidgets('a web page answer reads as such', (tester) async {
    await pumpPlayer(tester, startsOnOpen: false);
    engine.emit(engine.state.copyWith(error: 'NOT_A_VIDEO'));
    await tester.pump();
    await tester.pump();
    expect(find.text('The server sent a web page instead of a video'), findsOneWidget);
  });

  testWidgets('in a short player at large text the dead-end card scrolls, drops its icon and keeps every button',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPlayer(tester, physicalSize: const Size(2400, 600), startsOnOpen: false);
    // The first 403 goes out once more with the plain User-Agent; the second ends in the dead-end card.
    for (var i = 0; i < 2; i++) {
      engine.emit(engine.state.copyWith(error: 'HTTP 403'));
      await tester.pump();
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('player.deadend.scroll')), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.exclamationmark_triangle_fill), findsNothing);
    await tester.ensureVisible(find.text('Close'));
    await tester.pump();
    await tester.tap(find.text('Close'));
    expect(closed, 1);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('portrait: the dead-end card hides the controls and spills over the watch page without clipping',
      (tester) async {
    // A phone held upright: the video is a 16:9 frame ~220 pt tall, smaller than the card with a long reason.
    await pumpPlayer(tester, physicalSize: const Size(1170, 2532), startsOnOpen: false);
    engine.emit(engine.state.copyWith(
      error: 'Torrentio · P2P: Not enough free space for this torrent: needs 53.7 GB, 20.1 GB free. Pick a smaller '
          'stream, or free up space on this device and try again.',
    ));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('player.deadend')), findsOneWidget);
    // iOS: `if model.controlsVisible, !model.locked, !model.isDeadEnd`.
    expect(controlsShown(tester), isFalse);
    final card = tester.getRect(find.byKey(const Key('player.deadend')));
    expect(card.height, greaterThan(1170 / 3 * 9 / 16), reason: 'taller than the video frame');
    // Every way out is on screen and answers a tap.
    await tester.tap(find.text('Close'));
    expect(closed, 1);
  });

  testWidgets('an error after the stream played keeps the player and flashes the reason', (tester) async {
    await pumpPlayer(tester);
    for (var i = 0; i < 2; i++) {
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await tester.pump();
      await tester.pump();
    }
    expect(find.text("Can't play this episode"), findsNothing);
    expect(find.text('Playback failed: HTTP error 403 Forbidden'), findsOneWidget);
    expect(closed, 0);
  });
}
