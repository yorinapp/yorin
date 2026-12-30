// Parity captures of the Recents tab, as `design-reference/ios/recents-*.png` (Grouped, the reading card with a
// one-day streak of 7 chapters today, New additions: The Potion Contest and Webtoons added seconds ago, then
// Continue reading), plus the History view and the options sheet. Writes to `design-reference/flutter-ios/`.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/features/recents/reading_activity.dart';
import 'package:yorin/features/recents/recents_model.dart';
import 'package:yorin/features/recents/recents_paging.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/sources/manga_source.dart';

import 'harness.dart';

final _now = DateTime.now().millisecondsSinceEpoch;

MangaRecord _manga(int id, String title) =>
    MangaRecord(id: id, source: 1, url: '/$id', title: title, favorite: true, dateAdded: _now - 27000 + (id == 1 ? 1000 : id));

final _mangas = [_manga(1, 'The Potion Contest'), for (var i = 5; i >= 1; i--) _manga(100 + i, 'Webtoon $i')];

final _history = [
  for (var i = 0; i < 7; i++)
    HistoryEntry(
      history: HistoryRecord(id: i + 1, chapterId: 1000 + i, lastRead: _now - 3600000 - i * 60000),
      chapter: ChapterRecord(id: 1000 + i, mangaId: 101 + i, url: '/c$i', name: 'Chapter ${i + 1}', chapterNumber: i + 1.0, lastPageRead: 3),
      manga: _manga(101 + i, 'Webtoon ${i + 1}'),
    ),
];

class _FixedRecents extends RecentsNotifier {
  @override
  RecentsState build() => RecentsState(
        loaded: true,
        added: _mangas,
        history: PagedRows(entries: _history),
        activity: ReadingActivity.from([for (final h in _history) ReadingLogEntry(lastRead: h.history.lastRead, timeRead: 0)]),
      );

  @override
  Future<void> load({String? query}) async {}
}

final _overrides = [
  databaseProvider.overrideWithValue(YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir))),
  recentsProvider.overrideWith(_FixedRecents.new),
  sourceFamiliesProvider.overrideWithValue(const []),
];

void main() {
  setUpAll(loadParityFonts);

  parityCapture('recents', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen());

  parityCapture('recents-history', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await tester.tap(find.text('History'));
    await tester.pump();
  });

  parityCapture('recents-options', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await tester.tap(find.bySemanticsLabel('Display options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });

  parityCapture('recents-update-menu', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await tester.tap(find.bySemanticsLabel('Library update'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  parityCapture('recents-row-menu', tab: ParityTab.recents, overrides: _overrides, (context) => const RecentsScreen(),
      prepare: (tester) async {
    await tester.longPress(find.text('Webtoon 4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });
}
