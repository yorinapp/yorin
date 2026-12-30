// Parity captures of the player on an iPhone in portrait, as `design-reference/ios/player-*.png`: the bundled
// "Player fixtures" session (three episodes, the first playing at 0:07 of 0:12 with an opening segment), with the
// controls hidden (`player`) and shown (`player-controls`), plus each portrait sheet and the landscape More menu.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/player/player_providers.dart';
import 'package:yorin/features/player/player_screen.dart';
import 'package:yorin/player/playback_session.dart';

import 'package:yorin/player/player_model.dart';

import '../../player/fake_engine.dart';
import 'player_parity_harness.dart';

/// The fixture clip: a dark slate frame with a row of white blocks, like the test clip's first seconds.
class _FixtureEngine extends FakeEngine {
  @override
  Future<void> open(args) async {
    opened = args;
    emit(state.copyWith(
      playing: true,
      duration: const Duration(seconds: 12),
      position: const Duration(seconds: 7),
      buffered: const Duration(seconds: 12),
    ));
  }

  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => ColoredBox(
        color: const Color(0xFF3A3848),
        child: Align(
          alignment: const Alignment(-0.8, -0.6),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
            for (var i = 0; i < 6; i++) const SizedBox(width: 20, height: 28, child: ColoredBox(color: Color(0xFFF2F2F2))),
          ]),
        ),
      );
}

PlaybackSession _session() {
  final mp4 = MediaStream(
    url: 'https://fixtures.example/local.mp4',
    label: 'Local MP4',
    quality: '720p',
    skips: const [SkipSegment(type: SkipType.op, startMs: 1500, endMs: 5500)],
  );
  return PlaybackSession(
    title: 'Player fixtures',
    synopsis: 'Bundled test clips for the player: a local MP4 with a WebVTT track and an opening segment, a proxied '
        'HLS stream with headers, and a filler episode.',
    episodes: const [
      PlayerEpisode(id: 1, number: 1, season: 1, title: 'Local MP4', durationMs: 12000, positionMs: 1000),
      PlayerEpisode(id: 2, number: 2, season: 1, title: 'Proxied HLS'),
      PlayerEpisode(id: 3, number: 3, season: 1, title: 'Filler', filler: true),
    ],
    startEpisodeId: 1,
    startPositionMs: 7000,
    incognito: true,
    resolve: (_) async => [mp4],
  );
}

final _overrides = [
  playerEngineFactoryProvider.overrideWithValue(_FixtureEngine.new),
  playerDepsProvider.overrideWithValue(PlayerDeps(fetch: (url, headers) async => '#EXTM3U\n'.codeUnits)),
];

Widget _player(BuildContext context) => PlayerScreen(immersive: false, session: _session(), onClose: () {});

PlayerModel _model(WidgetTester tester) {
  final state = tester.state(find.byType(PlayerScreen));
  return (state as dynamic).debugModel as PlayerModel;
}

void main() {
  setUpAll(loadParityFonts);

  parityCapture('player', overrides: _overrides, _player, prepare: (tester) async {
    await tester.pump(const Duration(seconds: 5));
  });

  parityCapture('player-controls', overrides: _overrides, _player);

  for (final sheet in PlayerSheet.values) {
    parityCapture('player-sheet-${sheet.name}', overrides: _overrides, _player, prepare: (tester) async {
      _model(tester).openSheet(sheet);
      await tester.pump(const Duration(milliseconds: 600));
    });
  }

  landscapeCaptures();
}

/// Landscape (full screen) on the same iPhone: the controls, the More menu and a side panel.
void landscapeCaptures() {
  for (final dark in const [false, true]) {
    final suffix = dark ? 'dark' : 'light';
    for (final (name, prepare) in <(String, Future<void> Function(WidgetTester))>[
      ('player-landscape', (tester) async {}),
      ('player-landscape-more', (tester) async {
        await tester.tap(find.bySemanticsLabel('More'));
        await tester.pump(const Duration(milliseconds: 500));
      }),
      ('player-landscape-sources', (tester) async {
        _model(tester).openSheet(PlayerSheet.sources);
        await tester.pump(const Duration(milliseconds: 600));
      }),
    ]) {
      testWidgets('$name ($suffix)', (tester) async {
        setUpParityView(tester, dark: dark);
        tester.view.physicalSize = Size(parityScreen.height, parityScreen.width) * parityPixelRatio;
        tester.view.padding = const FakeViewPadding(left: paritySafeTop * parityPixelRatio, right: paritySafeTop * parityPixelRatio, bottom: 21 * parityPixelRatio);
        tester.view.viewPadding = tester.view.padding;
        await tester.pumpWidget(parityApp(dark: dark, overrides: _overrides, child: Builder(builder: _player)));
        await paritySettle(tester);
        await prepare(tester);
        await paritySettle(tester, frames: 3);
        await captureParityPng(tester, '$name-$suffix');
      }, variant: parityVariant);
    }
  }
}
