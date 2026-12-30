// iPhone feedback of 17 Dec, reader: a tap that stops a fling of the long strip only stops it (iOS
// `ReaderTouchState.wasScrolling`), and the reader settings sheet's Buttons page keeps its back button at the leading
// edge instead of over the title.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reader_settings_sheet.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/viewer_handle.dart';
import 'package:yorin/features/reader/webtoon_viewer.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> frames(WidgetTester tester, [int count = 12]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, {ReadingMode mode = ReadingMode.webtoon, bool menu = false, bool minimal = false}) async {
    setUpParityView(tester, dark: true);
    await tester.pumpWidget(parityApp(dark: true, overrides: readerOverrides(), child: ReaderScreen(args: stripArgs)));
    await paritySettle(tester);
    if (minimal) {
      readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
    }
    await readerPrepare(tester, mode: mode, menu: menu);
  }

  ReaderState state(WidgetTester tester) => readerContainer(tester).read(readerProvider(stripArgs));

  testWidgets('a tap that stops a fling of the strip does not show the menu', (tester) async {
    await open(tester);
    final strip = find.byType(WebtoonViewer);
    final centre = tester.getCenter(strip);
    await tester.fling(strip, const Offset(0, -400), 3000);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final scrollable = tester.state<ScrollableState>(find.descendant(of: strip, matching: find.byType(Scrollable)));
    expect(scrollable.position.isScrollingNotifier.value, isTrue, reason: 'the strip is still gliding');
    await tester.tapAt(centre);
    await frames(tester);
    expect(state(tester).menuVisible, isFalse);
    // The strip stopped where the tap caught it.
    final stopped = scrollable.position.pixels;
    await frames(tester);
    expect(scrollable.position.pixels, stopped);

    // A tap on the still strip shows the menu as usual.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.tapAt(centre);
    await frames(tester);
    expect(state(tester).menuVisible, isTrue);
  }, variant: parityVariant);

  testWidgets('a tap during a scroll the reader drives (a tap zone) still counts as a tap', (tester) async {
    await open(tester);
    final strip = find.byType(WebtoonViewer);
    final handle = tester.state(strip) as ReaderViewerHandle;
    final scrollable = tester.state<ScrollableState>(find.descendant(of: strip, matching: find.byType(Scrollable)));
    unawaited(scrollable.position.animateTo(600, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    await tester.pump(const Duration(milliseconds: 50));
    expect(scrollable.position.isScrollingNotifier.value, isTrue);
    expect(handle.scrolling, isFalse);
    await tester.tapAt(tester.getCenter(strip));
    await frames(tester);
    expect(state(tester).menuVisible, isTrue);
  }, variant: parityVariant);

  testWidgets('the Buttons page puts its back button at the leading edge, clear of the title', (tester) async {
    await open(tester, mode: ReadingMode.leftToRight, menu: true, minimal: true);
    await tester.tap(find.byIcon(CupertinoIcons.gear).first);
    await frames(tester, 14);
    await tester.tap(find.text('Interface'));
    await frames(tester, 14);
    unawaited(Navigator.of(tester.element(find.text('Interface'))).push(
      CupertinoPageRoute<void>(builder: (_) => const MinimalButtonsPicker()),
    ));
    await frames(tester, 14);
    final back = tester.getRect(find.byIcon(CupertinoIcons.chevron_back));
    final title = tester.getRect(find.text('Buttons'));
    expect(back.right, lessThan(title.left));
    expect(back.left, lessThan(80));
    expect((back.center.dy - title.center.dy).abs(), lessThan(4));
  }, variant: parityVariant);
}
