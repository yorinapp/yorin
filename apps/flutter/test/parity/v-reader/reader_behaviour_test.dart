// The reader's controls behave as on iOS: the centre opens the menu, the side zones turn pages, the mode menu sets
// the series' mode, Settings opens the settings sheet (Reading and Interface), the sliders button the quick settings
// panel (a tap on the page closes it), the list button the chapter list, and the Interface tab switches to Minimal.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/features/reader/paged_viewer.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_minimal.dart';
import 'package:yorin/features/reader/reader_quick_settings.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reading_mode.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> open(WidgetTester tester) async {
    setUpParityView(tester, dark: true);
    await tester.pumpWidget(parityApp(dark: true, overrides: readerOverrides(), child: ReaderScreen(args: stripArgs)));
    await paritySettle(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight, menu: false);
  }

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  ReaderState state(WidgetTester tester) => readerContainer(tester).read(readerProvider(stripArgs));

  testWidgets('tap zones turn pages and the centre shows the menu', (tester) async {
    await open(tester);
    final size = tester.getSize(find.byType(PagedViewer));
    expect(find.text('1 / 30'), findsOneWidget);
    await tester.tapAt(Offset(size.width * 0.9, size.height / 2));
    await frames(tester);
    expect(state(tester).page, 1);
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await frames(tester);
    expect(state(tester).menuVisible, isTrue);
    expect(find.text('Chapter 01'), findsOneWidget);
    // Captions stay on one line (iOS since the Translate button): under the icon when they do not fit beside it.
    expect(find.text('Left to right'), findsOneWidget);
    // A second tap within the debounce is dropped; after it, the centre hides the menu.
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await frames(tester);
    expect(state(tester).menuVisible, isFalse);
  }, variant: parityVariant);

  testWidgets('Settings opens the settings sheet with its two tabs', (tester) async {
    await open(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    await tester.tap(find.text('Settings'));
    await frames(tester);
    expect(find.text('Reader settings'), findsOneWidget);
    expect(find.text('For this series'), findsOneWidget);
    await tester.tap(find.text('Interface'));
    await frames(tester);
    expect(find.text('Show on screen'), findsOneWidget);
    await tester.tap(find.text('Minimal'));
    await frames(tester);
    expect(readerContainer(tester).read(readerSettingsProvider).overlayStyle, ReaderOverlayStyle.minimal);
  }, variant: parityVariant);

  testWidgets('quick settings open from the bar and close on a page tap', (tester) async {
    await open(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    await tester.tap(find.byIcon(CupertinoIcons.slider_horizontal_3));
    await frames(tester);
    expect(find.byType(ReaderQuickSettings), findsOneWidget);
    expect(state(tester).menuVisible, isFalse);
    await tester.tapAt(const Offset(201, 200));
    await frames(tester);
    expect(find.byType(ReaderQuickSettings), findsNothing);
    expect(state(tester).menuVisible, isFalse);
  }, variant: parityVariant);

  testWidgets('the chapter list opens the chapter picked', (tester) async {
    await open(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    await tester.tap(find.byIcon(CupertinoIcons.list_bullet));
    await frames(tester);
    expect(find.text('Chapters'), findsOneWidget);
    await tester.tap(find.text('Chapter 02'));
    await frames(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await frames(tester);
    expect(state(tester).chapterIndex, 0);
  }, variant: parityVariant);

  testWidgets('the Minimal style shows its edge controls', (tester) async {
    await open(tester);
    readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    expect(find.byType(ReaderMinimalOverlay), findsOneWidget);
    expect(find.text('Ch. 1 · Chapter 01'), findsOneWidget);
  }, variant: parityVariant);
  testWidgets('the status bar shows light content over the reader menu', (tester) async {
    await open(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    final style = tester.binding.renderViews.first.debugLayer!.find<SystemUiOverlayStyle>(const Offset(40, 20));
    expect(style?.statusBarBrightness, Brightness.dark);
  }, variant: parityVariant);

  testWidgets('the settings sheet opens at the medium detent and a swipe up on its list grows it to large', (tester) async {
    await open(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
    await tester.tap(find.text('Settings'));
    await frames(tester);
    // The medium detent: 450 of 874 points, 8 in from the bottom; the title 37 below the sheet's top.
    expect(tester.getCenter(find.text('Reader settings')).dy, closeTo(874 - 8 - 450 + 37, 1.5));
    // At the medium detent the picker values are in the label colour, at the large one in the accent.
    Color? valueColor() => tester.widget<Text>(find.textContaining('Default (').first).style?.color;
    final label = tester.element(find.text('Reader settings')).palette.onSurface;
    expect(valueColor(), label);
    await tester.drag(find.text('For this series'), const Offset(0, -250));
    await frames(tester, 16);
    // The large detent sits under the status bar (62); the list did not scroll.
    expect(tester.getCenter(find.text('Reader settings')).dy, closeTo(62 + 37, 1.5));
    expect(find.text('For this series'), findsOneWidget);
    expect(valueColor(), isNot(label));
    // Pulled down from the list's top, it goes back to medium.
    await tester.drag(find.text('For this series'), const Offset(0, 260));
    await frames(tester, 16);
    expect(tester.getCenter(find.text('Reader settings')).dy, closeTo(874 - 8 - 450 + 37, 1.5));
    // A short quick swipe from the sheet's top (XCUITest's swipeUp) also goes on to large.
    await tester.timedDrag(find.text('Reader settings'), const Offset(0, -90), const Duration(milliseconds: 120));
    await frames(tester, 16);
    expect(tester.getCenter(find.text('Reader settings')).dy, closeTo(62 + 37, 1.5));
  }, variant: parityVariant);
}
