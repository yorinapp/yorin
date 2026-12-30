// Parity captures of manga details, as `design-reference/ios/manga-details-*.png` (The Potion Contest, pushed on the
// Browse tab) and `manga-details-local-*.png` (the local Strip Test, pushed on Library). Writes to
// `design-reference/flutter-ios/`.
import 'package:flutter_test/flutter_test.dart';

import 'package:yorin/features/details/chapter_row.dart';
import 'package:yorin/features/details/details_screen.dart';

import '../parity_harness.dart';
import 'details_fixtures.dart';

/// Lets the database load and the covers decode (real I/O), then draws.
Future<void> _loaded(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await precacheParityImages(tester);
}

void main() {
  setUpAll(loadParityFonts);

  parityCapture(
    'manga-details',
    tab: ParityTab.browse,
    pushed: true,
    overridesFor: (_) => detailsOverrides([potionSource]),
    (context) => MangaDetailsScreen(sourceId: potionSource.id, manga: potion),
    prepare: _loaded,
  );

  parityCapture(
    'manga-details-local',
    tab: ParityTab.library,
    pushed: true,
    overridesFor: (_) => detailsOverrides([stripSource]),
    (context) => const MangaDetailsScreen(sourceId: 0, manga: strip),
    prepare: _loaded,
  );

  // A title whose extension is not installed and has no chapters (iOS: "Source 7770003", the "No chapters" card).
  parityCapture(
    'manga-details-no-source',
    tab: ParityTab.library,
    pushed: true,
    overridesFor: (_) => detailsOverrides(const []),
    (context) => MangaDetailsScreen(sourceId: 7770003, manga: potion),
    prepare: _loaded,
  );

  // A downward swipe on the sort and filter sheet closes it, as an iOS sheet.
  parityCapture(
    'manga-details-chapter-options-swiped',
    tab: ParityTab.browse,
    pushed: true,
    overridesFor: (_) => detailsOverrides([potionSource]),
    (context) => MangaDetailsScreen(sourceId: potionSource.id, manga: potion),
    prepare: (t) async {
      await _loaded(t);
      await t.tap(find.bySemanticsLabel('Sort and filter chapters'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Sort by'), findsOneWidget);
      await t.fling(find.text('Sort by'), const Offset(0, 300), 1500);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Sort by'), findsNothing);
    },
  );

  extraCaptures();
}

/// The sheets, menus and states of the page that have no reference shot: compared with the Swift code.
void extraCaptures() {
  Future<void> open(WidgetTester tester, Finder target, {bool long = false}) async {
    await _loaded(tester);
    long ? await tester.longPress(target) : await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  final row = find.descendant(of: find.byType(ChapterRow), matching: find.text('Episode 6'));
  for (final (name, prepare) in <(String, Future<void> Function(WidgetTester))>[
    ('manga-details-sort-menu', (t) => open(t, find.bySemanticsLabel('Sort chapters'))),
    ('manga-details-more-menu', (t) => open(t, find.bySemanticsLabel('More'))),
    ('manga-details-share-menu', (t) => open(t, find.bySemanticsLabel('Share').first)),
    ('manga-details-chapter-menu', (t) => open(t, row, long: true)),
    ('manga-details-chapter-options', (t) => open(t, find.bySemanticsLabel('Sort and filter chapters'))),
    ('manga-details-categories', (t) => open(t, find.text('Add to library'), long: true)),
    ('manga-details-share-card', (t) async {
      await open(t, find.bySemanticsLabel('Share').first);
      await t.tap(find.text('Share as image'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await precacheParityImages(t);
      await t.pump(const Duration(milliseconds: 100));
    }),
    ('manga-details-selecting', (t) async {
      await open(t, row, long: true);
      await t.tap(find.text('Select'));
      await t.pump(const Duration(milliseconds: 500));
    }),
  ]) {
    parityCapture(
      name,
      tab: ParityTab.browse,
      pushed: true,
      overridesFor: (_) => detailsOverrides([potionSource]),
      (context) => MangaDetailsScreen(sourceId: potionSource.id, manga: potion),
      prepare: prepare,
    );
  }
}
