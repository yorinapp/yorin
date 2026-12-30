// Reader round 2 parity: only a drag on the pages hides the menu (iOS `ReaderTouchState` watches the pages' scroll
// view only), so dragging the page slider leaves the menu open; a drag on the pages still hides it.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/paged_viewer.dart';
import 'package:yorin/features/reader/reader_chrome.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reading_mode.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> open(WidgetTester tester) async {
    setUpParityView(tester, dark: true);
    await tester.pumpWidget(parityApp(dark: true, overrides: readerOverrides(), child: ReaderScreen(args: stripArgs)));
    await paritySettle(tester);
    await readerPrepare(tester, mode: ReadingMode.leftToRight);
  }

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  ReaderState state(WidgetTester tester) => readerContainer(tester).read(readerProvider(stripArgs));

  testWidgets('dragging the page slider keeps the menu open', (tester) async {
    await open(tester);
    expect(state(tester).menuVisible, isTrue);
    final slider = find.byType(ReaderPageSlider);
    expect(slider, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await frames(tester);
    expect(state(tester).menuVisible, isTrue);
  }, variant: parityVariant);

  testWidgets('dragging the pages hides the menu', (tester) async {
    await open(tester);
    expect(state(tester).menuVisible, isTrue);
    final pages = tester.getRect(find.byType(PagedViewer));
    final gesture = await tester.startGesture(Offset(pages.center.dx, pages.top + pages.height * 0.35));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(-15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await frames(tester);
    expect(state(tester).menuVisible, isFalse);
  }, variant: parityVariant);
}
