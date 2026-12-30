// Reader round 3 parity: the settings sheet's tabs each open at their top, picker and value rows are one element
// labelled by their title with the choice as value, the page number pill carries the chapter and its identifier,
// the reader's glass follows Reduce Transparency and Increase Contrast, quick settings chips stay on one line, and
// the sheet lists show the scroll indicator.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/reduce_transparency.dart';
import 'package:yorin/features/reader/reader_chrome.dart';
import 'package:yorin/features/reader/reader_quick_settings.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings_sheet.dart' show SheetListChrome;
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/settings/widgets/settings_controls.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('the Interface tab opens at its top, with each row named by its title', (tester) async {
    final semantics = tester.ensureSemantics();
    setUpParityView(tester, dark: true);
    await tester.pumpWidget(parityApp(dark: true, overrides: readerOverrides(), child: ReaderScreen(args: stripArgs)));
    await paritySettle(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    await tester.tap(find.text('Settings'));
    await frames(tester);
    // The sheet's list shows the scroll indicator.
    expect(find.byType(CupertinoScrollbar), findsWidgets);
    // Up to the large detent, then down the Reading tab.
    await tester.drag(find.text('For this series'), const Offset(0, -300));
    await frames(tester, 16);
    for (var i = 0; i < 4; i++) {
      await tester.dragFrom(const Offset(201, 600), const Offset(0, -400));
      await frames(tester);
    }
    final list = find.descendant(of: find.byType(SheetListChrome), matching: find.byType(Scrollable)).first;
    expect(tester.state<ScrollableState>(list).position.pixels, greaterThan(0));
    await tester.tap(find.text('Interface'));
    await frames(tester);
    expect(tester.state<ScrollableState>(list).position.pixels, 0);
    expect(find.text('Regular'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Show shortcuts'), 200, scrollable: list);
    await frames(tester);
    // A menu picker is one button labelled by its title, its choice the value (iOS `Picker`).
    final slider = find.bySemanticsLabel('Slider position');
    expect(slider, findsOneWidget);
    expect(tester.getSemantics(slider).value, isNotEmpty);
    // "Tap / Show shortcuts" is one element (iOS `LabeledContent`).
    final tap = find.bySemanticsLabel('Tap');
    expect(tap, findsOneWidget);
    expect(tester.getSemantics(tap).value, 'Show shortcuts');
    semantics.dispose();
  }, variant: parityVariant);

  testWidgets('a value row without an action is one element', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(parityApp(dark: true, child: const SettingsValueRow(title: 'Version', value: '1.0')));
    await tester.pump();
    final row = find.bySemanticsLabel('Version');
    expect(row, findsOneWidget);
    expect(tester.getSemantics(row).value, '1.0');
    expect(find.bySemanticsLabel('1.0'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the page number pill has the chapter as its value and its identifier', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(parityApp(dark: true, child: const Center(child: PageNumberPill(page: 2, count: 12, chapter: 'Chapter 3'))));
    await tester.pump();
    final pill = find.bySemanticsLabel('Page 3 of 12');
    expect(pill, findsOneWidget);
    final node = tester.getSemantics(pill);
    expect(node.value, 'Chapter 3');
    expect(node.getSemanticsData().identifier, 'reader-page-number');
    semantics.dispose();
  });

  group('reader glass', () {
    tearDown(() => ReduceTransparency.debugValue = null);

    testWidgets('Reduce Transparency draws a solid fill without blur', (tester) async {
      ReduceTransparency.debugValue = true;
      await tester.pumpWidget(parityApp(dark: true, child: const Center(child: ReaderGlass(child: SizedBox(width: 100, height: 40)))));
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);
      final fills = tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(ReaderGlass), matching: find.byType(DecoratedBox)))
          .map((box) => (box.decoration as BoxDecoration).color);
      expect(fills, contains(ReaderGlass.solid));
    });

    testWidgets('the glass blurs by default with a 12% hairline, 40% with Increase Contrast', (tester) async {
      ReduceTransparency.debugValue = false;
      Color? hairline() => tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(ReaderGlass), matching: find.byType(DecoratedBox)))
          .map((box) => (box.decoration as BoxDecoration).border)
          .whereType<Border>()
          .first
          .top
          .color;
      await tester.pumpWidget(parityApp(dark: true, child: const Center(child: ReaderGlass(child: SizedBox(width: 100, height: 40)))));
      await tester.pump();
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(hairline()!.a, closeTo(0.12, 0.01));
      await tester.pumpWidget(parityApp(dark: true,
        child: const MediaQuery(
          data: MediaQueryData(highContrast: true),
          child: Center(child: ReaderGlass(child: SizedBox(width: 100, height: 40))),
        ),
      ));
      await tester.pump();
      expect(hairline()!.a, closeTo(0.4, 0.01));
    });
  });

  testWidgets('a crowded chip row stays on one line and truncates', (tester) async {
    await tester.pumpWidget(parityApp(dark: true,
      child: Center(
        child: SizedBox(
          width: 260,
          child: QuickChipRow(children: [
            QuickToggleChip(title: 'Scale to fit screen', icon: CupertinoIcons.zoom_in, on: false, onTap: () {}),
            QuickToggleChip(title: 'Automatic zoom start', icon: CupertinoIcons.viewfinder, on: false, onTap: () {}),
            QuickToggleChip(title: 'Crop borders', icon: CupertinoIcons.crop, on: true, onTap: () {}),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final tops = [for (final e in find.byType(QuickChipLabel).evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy];
    expect(tops.toSet(), hasLength(1));
    final icon = tester.widget<Icon>(find.descendant(of: find.byType(QuickChipLabel).first, matching: find.byType(Icon)));
    expect(icon.size, 13);
  });
}
