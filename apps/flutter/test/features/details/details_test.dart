import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/chapter_row.dart';
import 'package:yorin/features/details/details_providers.dart';
import 'package:yorin/features/details/manga_header.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import '../harness.dart';

void main() {
  test('chapter details read date then scanlator', () {
    // Local time: the date shows in the reader's own time zone.
    final date = DateTime(2026, 11, 30, 23, 30).millisecondsSinceEpoch;
    expect(chapterDetails(SourceChapter(url: '/c', name: 'C', dateUpload: date, scanlator: ' Scans ')),
        ['Nov 30, 2026', 'Scans']);
    expect(chapterDetails(const SourceChapter(url: '/c', name: 'C')), isEmpty);
  });

  test('Read starts at the oldest chapter', () {
    expect(firstChapterIndex(const []), isNull);
    expect(firstChapterIndex(const [SourceChapter(url: 'b', name: '2'), SourceChapter(url: 'a', name: '1')]), 1);
  });

  test('manga keys compare by source and URL', () {
    const a = MangaKey(1, SourceManga(url: '/x', title: 'A'));
    const b = MangaKey(1, SourceManga(url: '/x', title: 'B'));
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == const MangaKey(2, SourceManga(url: '/x', title: 'A')), isFalse);
    expect(statusTitle(MangaStatus.onHiatus), 'On hiatus');
  });

  testWidgets('a link with only url and title opens the details from the source', (tester) async {
    final demo = DemoSource();
    await tester.pumpWidget(browseHarness([demo],
        initialLocation: '${Routes.manga(DemoSource.sourceId)}?url=${Uri.encodeComponent('/manga/3')}&title=x'));
    await settle(tester);
    expect(find.text(demo.titleOf(3)), findsOneWidget);
    expect(find.text('${demo.chapterCountOf(3)} chapters'), findsOneWidget);
  });

  testWidgets('a link without a title says so', (tester) async {
    await tester.pumpWidget(browseHarness([DemoSource()], initialLocation: Routes.manga(DemoSource.sourceId)));
    await settle(tester);
    expect(find.text('Title not found'), findsOneWidget);
  });

  testWidgets('failed details and chapters show the error; pulling down retries', (tester) async {
    final flaky = FlakySource();
    await tester.pumpWidget(browseHarness([flaky]));
    await settle(tester);
    GoRouter.of(tester.element(find.text('Browse').first))
        .push(Routes.manga(flaky.id), extra: const SourceManga(url: '/m/1', title: 'Flaky 1'));
    await settle(tester);
    // The listing's title shows at once; a failed refresh shows one banner offering the WebView, as on iOS.
    expect(find.text('Flaky 1'), findsOneWidget);
    expect(find.text('The site did not answer.'), findsOneWidget);
    flaky.failing = false;
    // Pull to refresh tries again.
    await tester.fling(find.byType(CustomScrollView).last, const Offset(0, 400), 1000);
    await settle(tester);
    // The source now answers with no chapters, which the sync refuses to store.
    expect(find.text('No chapters found'), findsOneWidget);
  });

  testWidgets('a long description folds to three lines with More and Less', (tester) async {
    await tester.pumpWidget(CupertinoApp(
      home: Center(
        child: SizedBox(width: 200, child: MangaDescription(text: List.filled(40, 'word').join(' '))),
      ),
    ));
    expect(find.text('More'), findsOneWidget);
    final folded = tester.getSize(find.byType(MangaDescription)).height;
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Less'), findsOneWidget);
    expect(tester.getSize(find.byType(MangaDescription)).height, greaterThan(folded));

    await tester.pumpWidget(const CupertinoApp(home: Center(child: MangaDescription(text: 'Short.'))));
    expect(find.text('More'), findsNothing);
  });
}
