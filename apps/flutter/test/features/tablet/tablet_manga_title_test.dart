// The tablet title pages (v2) at 1366x1024: the anime page and the manga page.
import 'package:cupertino_ui/cupertino_ui.dart' show CustomScrollView, Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/details_screen.dart';

import '../../parity/parity_harness.dart';
import '../../parity/v-details/details_fixtures.dart';

void _tablet(WidgetTester tester) {
  setUpParityView(tester, dark: true);
  tester.view.physicalSize = const Size(1366, 1024);
  tester.view.devicePixelRatio = 1;
  tester.view.display.size = const Size(1366, 1024);
  tester.view.display.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24);
}

SourceManga _paper() => const SourceManga(
      url: 'paper-crowns',
      title: 'Paper Crowns',
      thumbnailUrl: null,
      author: 'A. Writer',
      description: 'A queen who never wore her crown, and the cartographer who kept the map of her kingdom.',
      genres: ['Fantasy'],
      status: MangaStatus.ongoing,
      initialized: true,
    );

void main() {
  setUpAll(loadParityFonts);

  testWidgets('the manga page has the header, the quick row, two columns and the scrubber', (tester) async {
    _tablet(tester);
    final source = FixtureSource(
      id: 4243,
      name: 'Example Scans',
      details_: _paper(),
      chapters_: [
        for (var i = 150; i >= 1; i--)
          SourceChapter(
            url: 'paper/$i',
            name: 'Chapter $i',
            chapterNumber: i.toDouble(),
            dateUpload: DateTime(2026, 12, 20).subtract(Duration(days: 150 - i)).millisecondsSinceEpoch,
          ),
      ],
    );
    await tester.pumpWidget(parityApp(
      child: MangaDetailsScreen(sourceId: source.id, manga: _paper()),
      dark: true,
      pushed: true,
      overrides: detailsOverrides([source]),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Start Ch. 1'), findsWidgets);
    expect(find.text('Newest first'), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);
    // Two columns of chapter cards.
    final c150 = tester.getTopLeft(find.text('Chapter 150')).dy;
    expect(tester.getTopLeft(find.text('Chapter 149')).dy, c150);
    expect(tester.getTopLeft(find.text('Chapter 148')).dy, greaterThan(c150));
    // The scrubber's bubble.
    expect(find.text('Ch. 150'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -700));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Ch. 150'), findsNothing);
  }, variant: parityVariant);
}
