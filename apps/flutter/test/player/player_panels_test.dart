import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/player/player_providers.dart';
import 'package:yorin/features/player/player_screen.dart';
import 'package:yorin/features/player/player_sheets.dart';
import 'package:yorin/features/player/player_subtitle_overlay.dart';
import 'package:yorin/features/player/player_widgets.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_model.dart';

import 'fake_engine.dart';

/// iOS `PlayerControls` haptics, `PlayerSpeedPanel`'s adaptive grid and `SubtitleStylePreview`'s sample.
void main() {
  late List<String> haptics;

  Future<void> pumpPlayer(WidgetTester tester) async {
    final engine = FakeEngine();
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    haptics = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        playerEngineFactoryProvider.overrideWithValue(() => engine),
        playerDepsProvider.overrideWithValue(PlayerDeps(fetch: (url, headers) async => '#EXTM3U\n'.codeUnits)),
      ],
      child: CupertinoApp(
        home: PlayerScreen(
          immersive: false,
          onClose: () {},
          args: const PlayerArgs(url: 'https://a.example/m.m3u8', title: 'Frieren', subtitle: 'Episode 3'),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('icon buttons and +10s press, the play disc toggles (iOS Haptics events)', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.text('+10s'));
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
    haptics.clear();
    await tester.tap(find.byKey(const Key('player.play')));
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    haptics.clear();
    await tester.tap(find.bySemanticsLabel('Speed'));
    expect(haptics.first, 'HapticFeedbackType.mediumImpact');
  });

  testWidgets('speed presets fill each row evenly, as an adaptive grid of 64 pt columns', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.bySemanticsLabel('Speed'));
    await tester.pumpAndSettle();
    final chips = find.byType(PlayerChip);
    expect(chips, findsNWidgets(PlayerSpeedPanel.presets.length));
    final widths = {for (var i = 0; i < PlayerSpeedPanel.presets.length; i++) tester.getSize(chips.at(i)).width.toStringAsFixed(2)};
    expect(widths, hasLength(1), reason: 'every capsule as wide as its column');
    expect(double.parse(widths.single), greaterThanOrEqualTo(64));
  });

  test('adaptive columns follow SwiftUI: floor((width + spacing) / (minimum + spacing))', () {
    expect(PlayerSpeedPanel.adaptiveColumns(300, minimum: 64, spacing: 8), 4);
    expect(PlayerSpeedPanel.adaptiveColumns(352, minimum: 64, spacing: 8), 5);
    expect(PlayerSpeedPanel.adaptiveColumns(40, minimum: 64, spacing: 8), 1);
  });

  test("the subtitle preview's sample is iOS's, with an italic second line", () {
    expect(SubtitleStylePreview.sampleLines, ["I'll keep walking until I reach the end.", '<i>Even if it takes a thousand years.</i>']);
  });
}
