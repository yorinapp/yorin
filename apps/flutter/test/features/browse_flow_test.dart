import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/features/reader/paged_viewer.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart' show readerProvider;
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/webtoon_viewer.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import 'harness.dart';

// Double-tap zoom is on by default (as on iOS), so a single tap lands only after the 300 ms double-tap timeout, and a
// page it turns then slides for 250 ms: taps wait 600 ms, or the next gesture catches the page mid-slide.
const _tapFrames = 6;

/// These flows are the phone's: on the default 800 x 600 test surface Browse would take its tablet layout.
void _phoneTest(String description, Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await body(tester);
  });
}

void main() {
  _phoneTest('browse, a source, a title, then read: tap zones turn pages and the mode switches', (tester) async {
    final demo = DemoSource();
    await tester.pumpWidget(browseHarness([demo]));
    await settle(tester);

    // The Browse tab: the demo source, one row with its language, under Installed, with its Latest pill.
    expect(find.text('Browse'), findsWidgets);
    expect(find.textContaining(RegExp('installed · 1', caseSensitive: false)), findsOneWidget);
    expect(find.text('English'), findsWidgets);
    expect(find.text('Latest'), findsOneWidget);

    await tester.tap(find.text('Demo'));
    await settle(tester);
    expect(find.text(demo.titleOf(0)), findsOneWidget);

    await tester.tap(find.text(demo.titleOf(0)));
    await settle(tester);
    // Details: the header, the chapters and the Read button on the oldest chapter.
    expect(find.text('Demo Author 1'), findsOneWidget);
    // The Suggestions section sits between the header and the chapters, so the chapter header is under the fold.
    await tester.scrollUntilVisible(find.text('3 chapters'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3 chapters'), findsOneWidget);
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await settle(tester);
    expect(find.text('Start reading'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    // The chapter list sits under the fold, newest first: scroll down to the newest chapter, then back to the top.
    final details = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Chapter 3'), 200, scrollable: details);
    expect(find.text('Chapter 3'), findsOneWidget);
    tester.state<ScrollableState>(details).position.jumpTo(0);
    await settle(tester);

    // The reader's mode pill belongs to the wider layout this test was written on (the default 800 x 600 surface).
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    await settle(tester);
    await tester.tap(find.text('Start reading'));
    await settle(tester);
    final pages = demo.pageCountOf(0, 1);
    expect(find.byType(PagedViewer), findsOneWidget);
    expect(find.text('1 / $pages'), findsOneWidget);

    // Right to left by default: the left third is the next page, the right third the previous one.
    final size = tester.getSize(find.byType(PagedViewer));
    await tester.tapAt(Offset(size.width * 0.1, size.height / 2));
    await settle(tester, frames: _tapFrames);
    expect(find.text('2 / $pages'), findsOneWidget);
    await tester.tapAt(Offset(size.width * 0.9, size.height / 2));
    await settle(tester, frames: _tapFrames);
    expect(find.text('1 / $pages'), findsOneWidget);

    // The centre opens the menu: chapter title and the reading mode. (The hidden menu stays in the tree, faded out
    // and ignoring touches, so "shown" means hit-testable.)
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await settle(tester, frames: _tapFrames);
    expect(find.text('Chapter 1').hitTestable(), findsOneWidget);
    expect(find.text('Right to left'), findsOneWidget);
    await tester.tap(find.text('Right to left'));
    await settle(tester, frames: 4);
    await tester.tap(find.text('Left to right'));
    await settle(tester);
    expect(find.text('Left to right'), findsOneWidget);
    expect(find.text('Right to left'), findsNothing);

    // Close the menu, then the right third turns forward in left to right.
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await settle(tester, frames: _tapFrames);
    expect(find.text('Chapter 1').hitTestable(), findsNothing);
    await tester.tapAt(Offset(size.width * 0.9, size.height / 2));
    await settle(tester, frames: _tapFrames);
    expect(find.text('2 / $pages'), findsOneWidget);

    // Swiping turns the page as well.
    await tester.fling(find.byType(PagedViewer), const Offset(-400, 0), 1500);
    await settle(tester, frames: _tapFrames);
    expect(find.text('3 / $pages'), findsOneWidget);
  });

  _phoneTest('the Latest pill opens the latest listing, and the grid loads more as it scrolls', (tester) async {
    final demo = DemoSource();
    await tester.pumpWidget(browseHarness([demo]));
    await settle(tester);
    await tester.tap(find.text('Latest'));
    await settle(tester);
    // The page keeps the source's name as its title (iOS `Source.displayName`); the latest titles come first.
    expect(find.text('Demo (EN)'), findsOneWidget);
    expect(find.text(demo.titleOf(demo.titleCount - 1)), findsOneWidget);
    expect(find.text(demo.titleOf(0)), findsNothing);

    // The last title of the latest listing is on page 3; scrolling reaches it.
    final grid = find.descendant(of: find.byType(CustomScrollView).last, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text(demo.titleOf(0)), 300, scrollable: grid);
    expect(find.text(demo.titleOf(0)), findsOneWidget);
  });

  _phoneTest('searching a source shows its matches or No results found', (tester) async {
    final demo = DemoSource();
    await tester.pumpWidget(browseHarness([demo], initialLocation: Routes.source(DemoSource.sourceId)));
    await settle(tester);
    // The search field waits above the first row, as `.searchable`'s drawer does: folded under the bar (the page
    // scrolls under it), faded out; pulling down a little reveals it.
    double fieldOpacity() => tester
        .widget<Opacity>(find.ancestor(of: find.byType(CupertinoSearchTextField), matching: find.byType(Opacity)).first)
        .opacity;
    expect(fieldOpacity(), 0);
    await tester.drag(find.text(demo.titleOf(0)), const Offset(0, 80));
    await settle(tester);
    expect(find.byType(CupertinoSearchTextField), findsOneWidget);
    expect(fieldOpacity(), 1);
    await tester.enterText(find.byType(CupertinoSearchTextField), demo.titleOf(5));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(find.text(demo.titleOf(5)), findsWidgets);
    expect(find.text(demo.titleOf(6)), findsNothing);

    await tester.enterText(find.byType(CupertinoSearchTextField), 'zzz');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(find.text('No results found'), findsOneWidget);
  });

  _phoneTest('a failing source shows Retry, and Retry loads it', (tester) async {
    final flaky = FlakySource();
    await tester.pumpWidget(browseHarness([flaky], initialLocation: Routes.source(flaky.id)));
    await settle(tester);
    expect(find.text('The site did not answer.'), findsOneWidget);
    flaky.failing = false;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Flaky 1'), findsOneWidget);
  });

  _phoneTest('pulling the listing down loads it again from the first page', (tester) async {
    final flaky = FlakySource()..failing = false;
    await tester.pumpWidget(browseHarness([flaky], initialLocation: Routes.source(flaky.id)));
    await settle(tester);
    // Page 1, then page 2 from the endless scroll.
    expect(flaky.popularCalls, 2);
    await tester.fling(find.text('Flaky 1'), const Offset(0, 400), 1000);
    await settle(tester, frames: 12);
    expect(flaky.popularCalls, greaterThan(2));
    expect(find.text('Flaky 1'), findsOneWidget);
  });

  _phoneTest('a long-strip title opens in the long strip, and scrolling it moves the page counter', (tester) async {
    final demo = DemoSource();
    final manga = await demo.details((await demo.popular(1)).mangas[DemoSource.longStripIndex]);
    final chapters = await demo.chapters(manga);
    late GoRouter router;
    await tester.pumpWidget(browseHarness([demo]));
    router = GoRouter.of(tester.element(find.text('Browse').first));
    final args = ReaderArgs(sourceId: demo.id, manga: manga, chapters: chapters, chapterIndex: chapters.length - 1);
    router.push(Routes.reader, extra: args);
    await settle(tester);
    // iOS opens a series in the app default (no guess from the page shape): pick Long strip for the series, as the
    // reader's Reading mode menu does.
    final container = ProviderScope.containerOf(tester.element(find.byType(PagedViewer)));
    final reader = container.read(readerProvider(args).notifier);
    await reader.setSeries(container.read(readerProvider(args)).series.copyWith(readingMode: ReadingMode.webtoon));
    await settle(tester);
    expect(find.byType(WebtoonViewer), findsOneWidget);
    expect(find.text('1 / ${demo.pageCountOf(DemoSource.longStripIndex, 1)}'), findsOneWidget);

    // Scrolling the strip moves the page counter.
    // A demo strip page is 3.5 times as tall as it is wide, so it takes two long drags to reach the next one.
    await tester.drag(find.byType(WebtoonViewer), const Offset(0, -2000));
    await settle(tester, frames: 2);
    await tester.drag(find.byType(WebtoonViewer), const Offset(0, -2000));
    await settle(tester, frames: 4);
    expect(find.text('1 / ${demo.pageCountOf(DemoSource.longStripIndex, 1)}'), findsNothing);

    // The centre of the L-shaped zones opens the menu; the next chapter starts at the top of its own strip.
    final size = tester.getSize(find.byType(WebtoonViewer));
    final centre = Offset(size.width / 2, size.height / 2);
    await tester.tapAt(centre);
    await settle(tester, frames: _tapFrames);
    await tester.tap(find.byIcon(CupertinoIcons.forward_end_fill));
    await settle(tester);
    await tester.tapAt(centre);
    await settle(tester, frames: _tapFrames);
    expect(find.text('1 / ${demo.pageCountOf(DemoSource.longStripIndex, 2)}'), findsOneWidget);
    final strip = tester.state<ScrollableState>(
      find.descendant(of: find.byType(WebtoonViewer), matching: find.byType(Scrollable)),
    );
    // iOS `ReaderModel.open`: the chapter's pages, then its transition, scrolled to the first item (nothing above it).
    expect(strip.position.pixels, 0);

    // Closing goes back to where the reader was opened from.
    await tester.tapAt(centre);
    await settle(tester, frames: _tapFrames);
    await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
    await settle(tester);
    expect(find.byType(WebtoonViewer), findsNothing);
    expect(find.textContaining(RegExp('installed · 1', caseSensitive: false)), findsOneWidget);
  });
}
