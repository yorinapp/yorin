// The reader's bottom bar as iOS draws it since the Translate button: captions on one line, evenly spaced, a small
// caption under each icon when the captions beside them do not fit; the buttons chosen and ordered in Settings ›
// Reader with Translate on by default; Translate under Minimal's gear; and the one-time tip anchored to Translate.
// With READER_BAR_SHOTS set to a folder, each step also leaves a PNG there.
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/reader_chrome.dart';
import 'package:yorin/features/reader/reader_minimal.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reader_settings_sheet.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/settings/widgets/settings_page.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> shot(WidgetTester tester, String name) async {
    final folder = Platform.environment['READER_BAR_SHOTS'];
    if (folder == null) return;
    final file = await captureParityPng(tester, 'reader-bar-$name');
    Directory(folder).createSync(recursive: true);
    file.copySync('$folder/$name.png');
    file.deleteSync();
  }

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, {Size? size, ReaderSettings Function(ReaderSettings s)? settings}) async {
    setUpParityView(tester, dark: true);
    if (size != null) {
      tester.view.physicalSize = size * parityPixelRatio;
      tester.view.display.size = size * parityPixelRatio;
    }
    await tester.pumpWidget(parityApp(dark: true, overrides: readerOverrides(), child: ReaderScreen(args: stripArgs)));
    await paritySettle(tester);
    if (settings != null) await readerContainer(tester).read(readerSettingsProvider.notifier).update(settings);
    await readerPrepare(tester, mode: ReadingMode.webtoon);
    await frames(tester);
  }

  ReaderSettings settingsOf(WidgetTester tester) => readerContainer(tester).read(readerSettingsProvider);

  group('ReaderBarButton', () {
    test('everyone starts with every button, Translate included, in a local list', () {
      expect(ReaderBarButton.standard, contains(ReaderBarButton.translate));
      expect(ReaderBarButton.list(ReaderKeys.barButtons.defaultValue), ReaderBarButton.standard);
      expect(ReaderKeys.barButtons.synced, isFalse);
      expect(ReaderKeys.barTipSeen.defaultValue, isFalse);
      expect(ReaderKeys.barTipSeen.synced, isFalse);
      expect(const ReaderSettings().barButtons, ReaderBarButton.standard);
    });

    test('a stored list keeps its order and drops unknown ids and repeats; empty is a choice', () {
      expect(ReaderBarButton.list(['autoScroll', 'nope', 'translate', 'autoScroll']), [ReaderBarButton.autoScroll, ReaderBarButton.translate]);
      expect(ReaderBarButton.list([]), isEmpty);
    });
  });

  testWidgets('iPhone portrait: icons with one-line captions under them, Translate first-class, tip until Got it', (tester) async {
    await open(tester);
    // Every chosen button plus Settings, in order, each caption one line.
    for (final caption in ['Long strip', 'Translate', 'Auto-scroll', 'Page', 'Settings']) {
      final text = tester.widget<Text>(find.descendant(of: find.byType(ReaderBottomBar), matching: find.text(caption)));
      expect(text.maxLines, 1, reason: caption);
    }
    final xs = [
      for (final caption in ['Long strip', 'Translate', 'Auto-scroll', 'Page', 'Settings'])
        tester.getCenter(find.descendant(of: find.byType(ReaderBottomBar), matching: find.text(caption))).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    // The top bar no longer has a translate menu.
    expect(find.descendant(of: find.byType(ReaderTopBar), matching: find.byIcon(CupertinoIcons.globe)), findsNothing);
    // The tip points at Translate.
    expect(find.byType(ReaderBarTip), findsOneWidget);
    expect(find.textContaining('New: translate pages here.'), findsOneWidget);
    await shot(tester, 'regular-portrait-tip');
    await tester.tap(find.text('Got it'));
    await frames(tester);
    expect(find.byType(ReaderBarTip), findsNothing);
    expect(settingsOf(tester).barTipSeen, isTrue);
    await shot(tester, 'regular-portrait');
  }, variant: parityVariant);

  testWidgets('wide: captions beside the icons in capsules', (tester) async {
    await open(tester, size: const Size(852, 393), settings: (s) => s.copyWith(barTipSeen: true));
    final bar = find.byType(ReaderBottomBar);
    expect(find.descendant(of: bar, matching: find.text('Translate')), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('Long strip')), findsOneWidget);
    // Round buttons carry no caption in this tier.
    expect(find.descendant(of: bar, matching: find.text('Page')), findsNothing);
    await shot(tester, 'regular-wide');
  }, variant: parityVariant);

  testWidgets('the buttons chosen in Settings, in their order; no Translate means none in Minimal and no tip', (tester) async {
    await open(tester, settings: (s) => s.copyWith(barButtons: [ReaderBarButton.autoScroll, ReaderBarButton.readingMode]));
    final bar = find.byType(ReaderBottomBar);
    expect(find.descendant(of: bar, matching: find.text('Translate')), findsNothing);
    expect(tester.getCenter(find.descendant(of: bar, matching: find.byIcon(CupertinoIcons.play_fill))).dx,
        lessThan(tester.getCenter(find.descendant(of: bar, matching: find.text('Long strip'))).dx));
    expect(find.byType(ReaderBarTip), findsNothing);
    await readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
    await frames(tester);
    expect(find.bySemanticsLabel('Translate'), findsNothing);
  }, variant: parityVariant);

  testWidgets('Minimal: Translate fixed under the gear, with the tip; Customise opens the Interface settings', (tester) async {
    await open(tester, settings: (s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
    final gear = tester.getCenter(find.byIcon(CupertinoIcons.gear).first);
    final translate = find.descendant(of: find.byType(MinimalButton), matching: find.byIcon(CupertinoIcons.chat_bubble_text));
    expect(translate, findsOneWidget);
    final at = tester.getCenter(translate);
    expect(at.dx, moreOrLessEquals(gear.dx, epsilon: 1));
    expect(at.dy, moreOrLessEquals(gear.dy + 52, epsilon: 1));
    expect(find.byType(ReaderBarTip), findsOneWidget);
    await shot(tester, 'minimal-tip');
    await tester.tap(find.text('Customise'));
    await frames(tester, 20);
    expect(settingsOf(tester).barTipSeen, isTrue);
    // The settings sheet, on its Interface tab (the Bottom bar buttons section is further down its list).
    expect(find.text('Interface'), findsWidgets);
  }, variant: parityVariant);

  testWidgets('translated: the label stays "Translate", the icon turns accent', (tester) async {
    setUpParityView(tester, dark: true);
    Widget bar(bool translated, double width) => Center(
          child: SizedBox(
            width: width,
            child: ReaderBottomBar(sliderRow: null, items: [
              ReaderBarItem(icon: CupertinoIcons.arrow_down_square, title: 'Vertical', capsule: true, onTap: () {}),
              ReaderBarItem(
                icon: translated ? CupertinoIcons.chat_bubble_text_fill : CupertinoIcons.chat_bubble_text,
                title: 'Translate',
                capsule: true,
                highlighted: translated,
                onTap: () {},
              ),
              ReaderBarItem(icon: CupertinoIcons.play_fill, title: 'Auto-scroll', onTap: () {}),
              ReaderBarItem(icon: CupertinoIcons.slider_horizontal_3, title: 'Quick settings', caption: 'Page', onTap: () {}),
              ReaderBarItem(icon: CupertinoIcons.gear_solid, title: 'Settings', capsule: true, onTap: () {}),
            ]),
          ),
        );
    await tester.pumpWidget(parityApp(
      dark: true,
      child: ColoredBox(
        color: const Color(0xFF202020),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 24, children: [
          bar(false, 373),
          bar(true, 373),
        ]),
      ),
    ));
    await paritySettle(tester);
    expect(find.text('Translated'), findsNothing);
    expect(find.text('Translate'), findsNWidgets(2));
    final accent = tester.widgetList<Text>(find.text('Translate')).map((t) => t.style?.color).toList();
    expect(accent[0], isNot(accent[1]));
    await shot(tester, 'translated-states');
  }, variant: parityVariant);

  testWidgets('Settings: the bottom bar buttons list moves, removes and adds', (tester) async {
    setUpParityView(tester, dark: false);
    await tester.pumpWidget(parityApp(
      dark: false,
      child: Consumer(builder: (context, ref, _) => SettingsPage(title: 'Reader', children: [readerBarButtonsGroup(context, ref)])),
    ));
    await paritySettle(tester);
    await shot(tester, 'settings-section');
    ReaderSettings read() => ProviderScope.containerOf(tester.element(find.byType(SettingsPage))).read(readerSettingsProvider);
    expect(read().barButtons, ReaderBarButton.standard);
    await tester.tap(find.bySemanticsLabel('Move down').first);
    await paritySettle(tester, frames: 2);
    expect(read().barButtons.take(2), [ReaderBarButton.translate, ReaderBarButton.readingMode]);
    await tester.tap(find.bySemanticsLabel('Remove').first);
    await paritySettle(tester, frames: 2);
    expect(read().barButtons, isNot(contains(ReaderBarButton.translate)));
    await tester.tap(find.text('Translate'));
    await paritySettle(tester, frames: 2);
    expect(read().barButtons.last, ReaderBarButton.translate);
  }, variant: parityVariant);
}
