import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart';
import 'package:yorin/features/media_show/discover/media_onboarding.dart';

/// iOS `ModeChipCoach`: over the whole root view, a catcher that absorbs any tap and dismisses; only the bubble is
/// an accessibility element. The tab bar is UIKit's here, so a tab selection dismisses it too, as does a mode switch.
void main() {
  late SettingsStore store;
  late int behind;

  setUp(() {
    store = SettingsStore(MemorySettingsBackend());
    // Anime's sheet is not part of these tests.
    unawaited(store.set(DiscoverKeys.onboarded, true));
    behind = 0;
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))],
      child: CupertinoApp(
        home: MediaOnboardingHost(
          child: CupertinoPageScaffold(
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => behind++,
                child: const SizedBox(width: 300, height: 300, child: Text('Tabs')),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.text('Tabs')));
  }

  testWidgets('a tap anywhere is absorbed and only dismisses the tip', (tester) async {
    await pump(tester);
    expect(find.text('Switch modes here'), findsOneWidget);
    await tester.tap(find.text('Tabs'), warnIfMissed: false);
    await tester.pump();
    expect(behind, 0);
    expect(find.text('Switch modes here'), findsNothing);
    expect(store.get(DiscoverKeys.chipCoachShown), isTrue);
  });

  testWidgets('selecting a tab dismisses the tip', (tester) async {
    await pump(tester);
    expect(find.text('Switch modes here'), findsOneWidget);
    MediaOnboardingHost.tabSelected(tester.element(find.text('Tabs')));
    await tester.pump();
    expect(find.text('Switch modes here'), findsNothing);
    expect(store.get(DiscoverKeys.chipCoachShown), isTrue);
  });

  testWidgets('a mode switch dismisses the tip', (tester) async {
    final container = await pump(tester);
    container.read(modeProvider.notifier).select(LibraryMode.anime);
    await tester.pump();
    expect(find.text('Switch modes here'), findsNothing);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Switch modes here'), findsNothing);
  });

  testWidgets('only the bubble is in the accessibility tree, as a button with a hint and identifier', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    final bubble = find.bySemanticsIdentifier('media.coach');
    expect(bubble, findsOneWidget);
    final data = tester.getSemantics(bubble).getSemanticsData();
    expect(data.hint, 'Dismisses the tip');
    expect(data.label, startsWith('Switch modes here. Tap to move between'));
    expect(data.flagsCollection.isButton, isTrue);
    // No full-screen tappable node: the catcher is excluded.
    final screen = tester.getSize(find.byType(MediaOnboardingHost));
    final tappable = find.semantics.byPredicate(
      (node) => node.getSemanticsData().hasAction(SemanticsAction.tap) && node.rect.size == screen,
    );
    expect(tappable, findsNothing);
    handle.dispose();
  });

  test('the tip names the switched-on features, not the visible modes (iOS modesTip)', () {
    expect(ModeChipCoach.tip(media: false, novels: false), 'Tap to move between Manga.');
    expect(ModeChipCoach.tip(media: true, novels: false), 'Tap to move between Manga, Anime and Movies & TV.');
    expect(ModeChipCoach.tip(media: true, novels: true), 'Tap to move between Manga, Anime, Movies & TV and Books.');
    expect(ModeChipCoach.tip(media: false, novels: true), 'Tap to move between Manga and Books.');
  });
}
