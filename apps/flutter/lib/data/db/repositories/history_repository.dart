/// Reading history and the Recents queries, ported from iOS `AppDatabase+Recents.swift` and
/// `AppDatabase+RecentsGroups.swift` (J2K's `RecentsPresenter`).
library;

import '../records.dart';
import '../yorin_database.dart';

/// A history entry with its chapter and manga, for Recents. Mirrors iOS `HistoryEntry`.
class HistoryEntry {
  const HistoryEntry({required this.history, required this.chapter, required this.manga});

  final HistoryRecord history;
  final ChapterRecord chapter;
  final MangaRecord manga;

  int get id => history.id ?? 0;
}

/// A new chapter of a library manga, for Recents' updates. Mirrors iOS `UpdateEntry`.
class UpdateEntry {
  const UpdateEntry({required this.chapter, required this.manga});

  final ChapterRecord chapter;
  final MangaRecord manga;

  int get id => chapter.id ?? 0;
}

/// A `LIKE` pattern matching titles that contain [query], its wildcards taken literally (iOS `likePattern`).
String likePattern(String query) =>
    '%${query.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';

class HistoryRepository {
  HistoryRepository(this.db);

  final YorinDatabase db;

  /// Tables the Recents queries read.
  static const recentsTables = {'history', 'chapters', 'mangas'};

  static final _historyJoinColumns = [
    aliasedColumns('h', HistoryRecord.columns, 'h_'),
    aliasedColumns('c', ChapterRecord.columns, 'c_'),
    aliasedColumns('m', MangaRecord.columns, 'm_'),
  ].join(', ');

  static HistoryEntry _entry(Map<String, Object?> r) => HistoryEntry(
        history: HistoryRecord.fromRow(r, 'h_'),
        chapter: ChapterRecord.fromRow(r, 'c_'),
        manga: MangaRecord.fromRow(r, 'm_'),
      );

  /// Records a read: sets the last read time and adds [timeRead] to the total.
  void recordRead(int chapterId, {Millis? at, Millis timeRead = 0}) => db.write({'history'}, (raw) {
        raw.execute('''
          INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, ?)
          ON CONFLICT(history_chapter_id) DO UPDATE SET
              history_last_read = excluded.history_last_read,
              history_time_read = COALESCE(history_time_read, 0) + excluded.history_time_read
        ''', [chapterId, at ?? nowMillis(), timeRead]);
      });

  /// The most recently read chapter of each manga, newest first (iOS `recentHistory`, J2K's grouped history).
  /// Each manga's latest read time is worked out once in a grouped pass over history; a correlated MAX per history
  /// row (the earlier form) re-scanned the manga's history for every row and took ~250 ms on a large library, on
  /// every change to history or chapters.
  List<HistoryEntry> recentHistory({int limit = 50, int offset = 0}) => db.read((raw) => [
        for (final r in raw.select('''
          WITH latest AS (
              SELECT c2.manga_id AS manga_id, MAX(h2.history_last_read) AS last_read
              FROM history h2 JOIN chapters c2 ON c2._id = h2.history_chapter_id
              WHERE h2.history_last_read > 0
              GROUP BY c2.manga_id
          )
          SELECT $_historyJoinColumns FROM latest l
          JOIN history h ON h.history_last_read = l.last_read
          JOIN chapters c ON c._id = h.history_chapter_id AND c.manga_id = l.manga_id
          JOIN mangas m ON m._id = c.manga_id
          ORDER BY h.history_last_read DESC
          LIMIT ? OFFSET ?
        ''', [limit, offset]))
          _entry(r),
      ]);

  /// Every history entry, newest first, a page at a time (iOS `historyUngrouped`). Equal read times keep a fixed
  /// order (newest chapter row first). [query] keeps manga whose title contains it.
  List<HistoryEntry> historyUngrouped({int limit = 500, int offset = 0, String query = ''}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT $_historyJoinColumns FROM history h
          JOIN chapters c ON c._id = h.history_chapter_id
          JOIN mangas m ON m._id = c.manga_id
          WHERE h.history_last_read > 0 AND (? = '' OR m.title LIKE ? ESCAPE '\\')
          ORDER BY h.history_last_read DESC, c._id DESC
          LIMIT ? OFFSET ?
        ''', [query, likePattern(query), limit, offset]))
          _entry(r),
      ]);

  /// Chapters of library manga fetched after the manga was added, newest first (iOS `recentUpdates`, J2K's
  /// `getRecentChapters`). Equal fetch times keep a fixed order so pages never repeat or skip a row.
  List<UpdateEntry> recentUpdates({int limit = 100, int offset = 0, String query = ''}) {
    final cols = [aliasedColumns('c', ChapterRecord.columns, 'c_'), aliasedColumns('m', MangaRecord.columns, 'm_')];
    return db.read((raw) => [
          for (final r in raw.select('''
            SELECT ${cols.join(', ')} FROM chapters c
            JOIN mangas m ON m._id = c.manga_id
            WHERE m.favorite = 1 AND c.date_fetch > m.date_added AND (? = '' OR m.title LIKE ? ESCAPE '\\')
            ORDER BY c.date_fetch DESC, c._id DESC
            LIMIT ? OFFSET ?
          ''', [query, likePattern(query), limit, offset]))
            UpdateEntry(chapter: ChapterRecord.fromRow(r, 'c_'), manga: MangaRecord.fromRow(r, 'm_')),
        ]);
  }

  /// Library manga by the time they were added, newest first (J2K's "New additions").
  List<MangaRecord> recentlyAdded({int limit = 20, String query = ''}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT * FROM mangas WHERE favorite = 1 AND date_added > 0
              AND (? = '' OR title LIKE ? ESCAPE '\\')
          ORDER BY date_added DESC, _id DESC LIMIT ?
        ''', [query, likePattern(query), limit]))
          MangaRecord.fromRow(r),
      ]);

  /// Library manga added since [since] (ms), newest first: the "Recently added" row (iOS `recentlyAdded(since:)`).
  List<MangaRecord> recentlyAddedSince({required Millis since, int limit = 20}) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT * FROM mangas WHERE favorite = 1 AND date_added > 0 AND date_added >= ? '
          'ORDER BY date_added DESC, _id DESC LIMIT ?',
          [since, limit],
        ))
          MangaRecord.fromRow(r),
      ]);

  /// Manga with at least one tracker entry.
  Set<int> trackedMangaIds() =>
      db.read((raw) => {for (final r in raw.select('SELECT DISTINCT manga_id FROM manga_sync')) r['manga_id'] as int});

  /// [recentHistory] now and after each change to the tables it reads.
  Stream<List<HistoryEntry>> watchRecentHistory({int limit = 50}) =>
      db.watch(recentsTables, () => recentHistory(limit: limit));

  /// When each chapter was last read (its history entry), by chapter id; chapters never opened are left out (iOS
  /// `lastReadTimes`).
  Map<int, Millis> lastReadTimes(List<int> chapterIds) {
    if (chapterIds.isEmpty) return {};
    return db.read((raw) {
      final result = <int, Millis>{};
      // In batches, under SQLite's variable limit.
      for (var start = 0; start < chapterIds.length; start += 500) {
        final end = start + 500 > chapterIds.length ? chapterIds.length : start + 500;
        final batch = chapterIds.sublist(start, end);
        for (final r in raw.select(
          'SELECT history_chapter_id, history_last_read FROM history '
          'WHERE history_chapter_id IN (${questionMarks(batch.length)}) AND history_last_read > 0',
          batch,
        )) {
          result[(r['history_chapter_id']! as num).toInt()] = (r['history_last_read']! as num).toInt();
        }
      }
      return result;
    });
  }

  /// The history entry of one chapter, or null.
  HistoryRecord? forChapter(int chapterId) => db.read((raw) {
        final rows = raw.select('SELECT * FROM history WHERE history_chapter_id = ?', [chapterId]);
        return rows.isEmpty ? null : HistoryRecord.fromRow(rows.first);
      });

  void deleteForChapter(int chapterId) => db.write(
        {'history'},
        (raw) => raw.execute('DELETE FROM history WHERE history_chapter_id = ?', [chapterId]),
      );

  /// Removes all history of a manga.
  void deleteForManga(int mangaId) => db.write(
        {'history'},
        (raw) => raw.execute(
          'DELETE FROM history WHERE history_chapter_id IN (SELECT _id FROM chapters WHERE manga_id = ?)',
          [mangaId],
        ),
      );

  /// Removes all reading history (J2K's "Clear history").
  void deleteAll() => db.write({'history'}, (raw) => raw.execute('DELETE FROM history'));
}
