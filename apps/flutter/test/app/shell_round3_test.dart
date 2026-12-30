// Shell parity, round 3: the status bar style once the reader is gone, the iOS 26 large sheet (no scaled-back page,
// top under the status bar), Customize Browse's sheet toolbar, the mode coach under UI tests, and the mode switch's
// haptic (iOS RootView, Routes, MediaOnboarding, CustomizeBrowseSheet, MediaModeChip).
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/app.dart' show appStatusBarStyle;
import 'package:yorin/app/debug_seeds.dart' show debugSeedLaunch;
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/page_sheet.dart';
import 'package:yorin/design/widgets/sheet_insets.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart' show NavBarMetrics;
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart';
import 'package:yorin/features/media_show/discover/media_onboarding.dart';
import 'package:yorin/features/settings/customize_browse_screen.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;

import '../parity/parity_harness.dart';

void main() {
  setUpAll(loadParityFonts);

  group('Status bar (UIKit default after the reader)', () {
    test('dark icons in light mode, light icons in dark mode', () {
      expect(appStatusBarStyle(dark: false).statusBarIconBrightness, Brightness.dark);
      expect(appStatusBarStyle(dark: false).statusBarBrightness, Brightness.light);
      expect(appStatusBarStyle(dark: true).statusBarIconBrightness, Brightness.light);
      expect(appStatusBarStyle(dark: true).statusBarBrightness, Brightness.dark);
    });
  });

  group('Page sheet (iOS 26 .sheet at the large detent)', () {
    testWidgets('the page behind stays in place, dimmed; the sheet starts 1 point under the status bar',
        (tester) async {
      late BuildContext host;
      final palette = AppTheme.tachiyomi.palette(dark: false);
      await tester.pumpWidget(YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 62, bottom: 34),
              viewPadding: const EdgeInsets.only(top: 62, bottom: 34),
            ),
            child: child!,
          ),
          home: Builder(builder: (context) {
            host = context;
            return const CupertinoPageScaffold(child: Center(child: Text('Behind')));
          }),
        ),
      ));
      final behindBefore = tester.getRect(find.text('Behind'));
      unawaited(showPageSheet<void>(host, (_) => const SizedBox.expand(key: Key('sheet'))));
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.byKey(const Key('sheet'))))! as PageSheetRoute<void>;
      expect(route.delegatedTransition, isNull);
      expect(route.barrierColor, PageSheetRoute.dim);
      expect(tester.getTopLeft(find.byKey(const Key('sheet'))).dy, closeTo(63, 0.5));
      // Not scaled back: the presenting page keeps its frame.
      expect(tester.getRect(find.text('Behind', skipOffstage: false)), behindBefore);
    });
  });

  group('Customize Browse sheet toolbar', () {
    testWidgets('Done 16 points from the top and side, its own button; the title its own header', (tester) async {
      setUpParityView(tester, dark: false);
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('yorin/extensions/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(parityApp(
        dark: false,
        tab: ParityTab.browse,
        overrides: [mihonSupportedProvider.overrideWithValue(false)],
        child: const CustomizeBrowseSheet(mode: LibraryMode.manga),
      ));
      await paritySettle(tester);
      final sheet = tester.getRect(find.byType(CustomizeBrowseSheet));
      final done = find.bySemanticsLabel('Done');
      expect(done, findsOneWidget);
      final doneRect = tester.getRect(done);
      expect(doneRect.top - sheet.top, closeTo(SheetInsets.barTop, 0.5));
      expect(sheet.right - doneRect.right, closeTo(NavBarMetrics.edge, 0.5));
      final doneNode = tester.getSemantics(done);
      expect(doneNode.label, 'Done');
      expect(doneNode.flagsCollection.isButton, isTrue);
      expect(doneNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      final title = tester.getSemantics(find.text('Customize Browse'));
      expect(title.label, 'Customize Browse');
      expect(title.flagsCollection.isHeader, isTrue);
      expect(title.flagsCollection.isButton, isFalse);
      semantics.dispose();
    }, variant: parityVariant);
  });

  group('Mode coach and mode switch', () {
    late SettingsStore store;
    setUp(() => store = SettingsStore(MemorySettingsBackend()));
    tearDown(() => debugSeedLaunch = false);

    Future<ProviderContainer> pump(WidgetTester tester, {required bool welcomeHidden}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))],
        child: CupertinoApp(
          home: MediaOnboardingHost(
            welcomeHidden: welcomeHidden,
            child: const CupertinoPageScaffold(child: Center(child: Text('Tabs'))),
          ),
        ),
      ));
      await tester.pump();
      return ProviderScope.containerOf(tester.element(find.text('Tabs')));
    }

    testWidgets('a seeded (UI test) launch never shows the coach (Onboarding.Launch.isTesting)', (tester) async {
      unawaited(store.set(DiscoverKeys.onboarded, true));
      debugSeedLaunch = true;
      await pump(tester, welcomeHidden: true);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('Switch modes here'), findsNothing);
    });

    testWidgets('switchTo plays the selection haptic only when the mode changed (MediaModeSwitch)', (tester) async {
      unawaited(store.set(DiscoverKeys.onboarded, true));
      unawaited(store.set(DiscoverKeys.chipCoachShown, true));
      final calls = <String?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments as String?);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final container = await pump(tester, welcomeHidden: true);
      expect(container.read(modeProvider.notifier).switchTo(LibraryMode.anime), isTrue);
      expect(calls, ['HapticFeedbackType.selectionClick']);
      expect(container.read(modeProvider.notifier).switchTo(LibraryMode.anime), isFalse);
      expect(calls, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });
  });
}
