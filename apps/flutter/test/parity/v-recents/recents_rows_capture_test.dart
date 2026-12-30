// Parity captures of the manga Recents History rows as `design-reference/ios-sim/recents-*.png`: Reading 1…5 read
// minutes ago, the Today pill (chapters finished today from the habit store: "Nothing yet"), a row swiped left
// (Download, Remove) and right (Read), the long-press menu after a tap elsewhere closed the swipe, and the Movies &
// TV empty state. Writes to `design-reference/flutter-ios/`.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/habits/today_views.dart' show HabitsHeader;
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/recents/media_recents.dart';
import 'package:yorin/features/recents/reading_activity.dart';
import 'package:yorin/features/recents/recents_hooks.dart';
import 'package:yorin/features/recents/recents_model.dart';
import 'package:yorin/features/recents/recents_paging.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/sources/manga_source.dart';

import '../parity_harness.dart';
import '../v-library/library_fixtures.dart' show fixedMode;

final _now = DateTime.now().millisecondsSinceEpoch;

MangaRecord _manga(int id) => MangaRecord(id: id, source: 1, url: '/$id', title: 'Reading $id', favorite: true);

final _history = [
  for (var i = 1; i <= 6; i++)
    HistoryEntry(
      history: HistoryRecord(id: i, chapterId: 1000 + i, lastRead: _now - i * 60000),
      chapter: ChapterRecord(id: 1000 + i, mangaId: i, url: '/c$i', name: 'Chapter 2', chapterNumber: 2, lastPageRead: 3),
      manga: _manga(i),
    ),
];

class _FixedRecents extends RecentsNotifier {
  @override
  RecentsState build() => RecentsState(
        loaded: true,
        history: PagedRows(entries: _history),
        activity: ReadingActivity.from([for (final h in _history) ReadingLogEntry(lastRead: h.history.lastRead, timeRead: 0)]),
      );

  @override
  Future<void> load({String? query}) async {}
}

class _Downloads implements RecentsDownloads {
  const _Downloads();
  @override
  bool supports(MangaRecord manga) => true;
  @override
  DownloadIndicator indicator(ChapterRecord chapter) => const DownloadNone();
  @override
  void toggle(ChapterRecord chapter, MangaRecord manga) {}
  @override
  void scan(MangaRecord manga, List<ChapterRecord> chapters) {}
}

final _overrides = [
  databaseProvider.overrideWithValue(YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir))),
  recentsProvider.overrideWith(_FixedRecents.new),
  sourceFamiliesProvider.overrideWithValue(const []),
  recentsDownloadsProvider.overrideWithValue(const _Downloads()),
  // As the app wires it (`feature_overrides.dart`).
  recentsActionsProvider.overrideWithValue(
    RecentsActions(
      habitsHeader: (context, showsToday) => HabitsHeader(
        showsPickUpAgain: true,
        showsToday: showsToday,
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      ),
    ),
  ),
];

Future<void> _openHistory(WidgetTester tester) async {
  await tester.tap(find.text('History'));
  await tester.pump();
  await paritySettle(tester);
}

Future<void> _swipe(WidgetTester tester, String title, double dx) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(title)), kind: PointerDeviceKind.touch);
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(Offset(dx / 10, 0));
    await tester.pump(const Duration(milliseconds: 40));
  }
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadParityFonts);

  parityCapture('recents-history', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: _openHistory);

  parityCapture('recents-swipe', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await _openHistory(tester);
    await _swipe(tester, 'Reading 1', -110);
  });

  parityCapture('recents-swipe-right', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await _openHistory(tester);
    await _swipe(tester, 'Reading 1', 80);
    expect(find.bySemanticsLabel('Read'), findsOneWidget);
  });

  parityCapture('recents-long', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await _openHistory(tester);
    final closed = tester.getTopLeft(find.text('Reading 1')).dx;
    await _swipe(tester, 'Reading 1', 80);
    expect(tester.getTopLeft(find.text('Reading 1')).dx, greaterThan(closed));
    // A tap elsewhere closes the open swipe action.
    await tester.tapAt(const Offset(300, 140));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.text('Reading 1')).dx, closed);
    await tester.longPress(find.text('Reading 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });

  parityCapture(
    'recents-moviestv',
    tab: ParityTab.recents,
    overrides: [
      ..._overrides,
      fixedMode(LibraryMode.moviesTV),
      mediaRecentsHistoryProvider.overrideWith((ref, mode) => Stream.value(const [])),
      mediaRecentsUpdatesProvider.overrideWith((ref, mode) => Stream.value(const [])),
      mediaRecentsUpcomingProvider.overrideWith((ref, mode) async => const []),
    ],
    (context) => const RecentsScreen(),
  );
}
