// iPhone feedback, 17 Dec: Recents was slow, and "Pick up again" drew its cards on top of each other.
import 'dart:io';
import 'dart:isolate';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/repositories/stats_repository.dart' show SeriesLastRead;
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/habits/today_views.dart';
import 'package:yorin/features/recents/reading_activity.dart';
import 'package:yorin/features/recents/recents_model.dart';
import 'package:yorin/sources/manga_source.dart';

YorinDatabase _memory() => YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));

/// [mangas] manga of [perManga] chapters each; history on every chapter whose index is in [readAt] (index: time).
void _seed(YorinDatabase db, {int mangas = 3, int perManga = 4, Map<(int, int), int> readAt = const {}}) {
  final raw = db.raw;
  for (var m = 1; m <= mangas; m++) {
    raw.execute(
      'INSERT INTO mangas (_id, source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, '
      'date_added) VALUES (?, 1, ?, ?, 0, 1, 1, 0, 0, 0, 1)',
      [m, '/m/$m', 'Manga $m'],
    );
    for (var i = 0; i < perManga; i++) {
      final id = m * 100 + i;
      raw.execute(
        'INSERT INTO chapters (_id, manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, '
        'source_order, date_fetch, date_upload) VALUES (?, ?, ?, ?, 0, 0, 0, 0, ?, ?, 2, 2)',
        [id, m, '/c/$id', 'Chapter ${i + 1}', i + 1.0, perManga - i],
      );
      if (readAt[(m, i)] case final at?) {
        raw.execute('INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, 0)', [id, at]);
      }
    }
  }
}

String? _isolateName(YorinDatabase db, int _) => Isolate.current.debugName;

MangaRecord _manga(int id, String title) => MangaRecord(id: id, source: 1, url: '/$id', title: title, favorite: true);

void main() {
  group('recentHistory', () {
    test('one row per manga at its latest read, newest first, paged', () {
      final db = _memory();
      addTearDown(db.close);
      _seed(db, readAt: {(1, 0): 10, (1, 2): 30, (2, 1): 50, (2, 3): 20, (3, 0): 40});
      final repo = HistoryRepository(db);
      final rows = repo.recentHistory();
      expect([for (final r in rows) (r.manga.id, r.chapter.id, r.history.lastRead)], [(2, 201, 50), (3, 300, 40), (1, 102, 30)]);
      expect([for (final r in repo.recentHistory(limit: 1, offset: 1)) r.manga.id], [3]);
    });

    test('an unread history row (time 0) never counts', () {
      final db = _memory();
      addTearDown(db.close);
      _seed(db, mangas: 1, readAt: {(1, 0): 0});
      expect(HistoryRepository(db).recentHistory(), isEmpty);
    });
  });

  test('ReadingActivity reads the same days whatever the log order', () {
    final now = DateTime(2026, 12, 17, 12);
    int at(int daysAgo, int hour) => DateTime(2026, 12, 17 - daysAgo, hour).millisecondsSinceEpoch;
    final log = [
      for (final (d, h) in [(0, 9), (0, 1), (1, 23), (1, 0), (2, 12), (5, 3), (9, 8), (9, 7)])
        ReadingLogEntry(lastRead: at(d, h), timeRead: 60000),
    ];
    final sorted = ReadingActivity.from(log, now: now);
    final shuffled = ReadingActivity.from([log[5], log[0], log[7], log[2], log[1], log[6], log[3], log[4]], now: now);
    for (final a in [sorted, shuffled]) {
      expect([for (final d in a.days) d.chapters], [0, 1, 0, 0, 1, 2, 2]);
      expect(a.chapters, 6);
      expect(a.streak, 3);
      expect(a.readToday, isTrue);
    }
  });

  test('Recents queries run on a background isolate against a database file, with the same rows', () async {
    final dir = await Directory.systemTemp.createTemp('recents_isolate');
    addTearDown(() => dir.delete(recursive: true));
    final db = YorinDatabase.open('${dir.path}/t.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    _seed(db, readAt: {(1, 0): 10, (2, 1): 50});
    final path = databaseFilePath(db);
    expect(path, isNotNull);
    expect(databaseFilePath(_memory()), isNull);
    const args = (historyLimit: 300, updatesLimit: 300, query: '');
    final off = await readOffMainIsolate(db, path, args, readRecentsFirstPage);
    final here = readRecentsFirstPage(db, args);
    expect([for (final e in off.history) e.id], [for (final e in here.history) e.id]);
    expect(off.chapters.keys.toSet(), here.chapters.keys.toSet());
    expect(off.activity.hasHistory, isTrue);
  });

  test('readOffMainIsolate really reads on another isolate (it falls back silently when the closure cannot cross)', () async {
    final dir = await Directory.systemTemp.createTemp('recents_isolate_name');
    addTearDown(() => dir.delete(recursive: true));
    final db = YorinDatabase.open('${dir.path}/t.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final name = await readOffMainIsolate(db, databaseFilePath(db), 0, _isolateName);
    expect(name, 'db-read');
  });

  test('changes while Recents is off screen reload it only when it shows again', () async {
    final db = _memory();
    _seed(db, readAt: {(1, 0): 10});
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db), sourceFamiliesProvider.overrideWithValue(const [])],
    );
    addTearDown(() {
      container.dispose();
      db.close();
    });
    container.listen(recentsProvider, (_, _) {});
    final notifier = container.read(recentsProvider.notifier);
    await notifier.load(query: '');
    expect(container.read(recentsProvider).history.entries, hasLength(1));

    notifier.setVisible(false);
    HistoryRepository(db).recordRead(201, at: 20);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(container.read(recentsProvider).history.entries, hasLength(1), reason: 'no reload off screen');

    notifier.setVisible(true);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(recentsProvider).history.entries, hasLength(2));
  });

  testWidgets('Pick up again lays its cards out side by side at their own size', (tester) async {
    final palette = AppTheme.tachiyomi.palette(dark: true);
    final series = [
      for (final (id, title) in [(1, 'A very long series title that will not fit in the card'), (2, 'Second')])
        SeriesLastRead(manga: _manga(id, title), lastRead: 1, chapterId: id, chapterName: 'Ch. 1', chapterNumber: 1, unread: id * 10),
    ];
    final db = _memory();
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sourceFamiliesProvider.overrideWithValue(const []),
        pickUpAgainProvider.overrideWithValue(series),
      ],
      child: YorinTheme(
        palette: palette,
        dark: true,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: true),
          home: const CupertinoPageScaffold(child: SafeArea(child: HabitsHeader(showsPickUpAgain: true, showsToday: false))),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final first = tester.getRect(find.ancestor(of: find.text('10 new'), matching: find.byType(Container)).first);
    final second = tester.getRect(find.ancestor(of: find.text('20 new'), matching: find.byType(Container)).first);
    expect(first.width, lessThan(400));
    expect(first.height, 52 + 48);
    expect(second.left, greaterThanOrEqualTo(first.right + 10 - 0.5));
    // The long title is cut to one line inside the 140-point column, not drawn over the next card.
    final title = tester.getRect(find.textContaining('A very long series'));
    expect(title.width, lessThanOrEqualTo(140));
    expect(tester.getRect(find.text('Second')).left, greaterThan(first.right));
  });
}
