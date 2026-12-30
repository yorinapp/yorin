/// Stats, reading habits and recaps, ported from iOS `AppDatabase+Stats.swift`, `+Habits.swift`, `+ReadLog.swift`,
/// `+ReadingPace.swift`, `+SeriesStats.swift` and `+Recaps.swift`.
library;

import '../records.dart';
import '../yorin_database.dart';

int _i(Object? v) => v == null ? 0 : (v as num).toInt();
int? _iOrNull(Object? v) => v == null ? null : (v as num).toInt();
double _d(Object? v) => v == null ? 0 : (v as num).toDouble();

/// Totals for J2K's Stats screen. Mirrors iOS `LibraryStats`.
class LibraryStats {
  const LibraryStats({this.readDuration = 0, this.trackedManga = 0, this.meanScore, this.trackerCounts = const {}});

  final Millis readDuration;
  final int trackedManga;

  /// Average tracker score of library manga with a score, or null.
  final double? meanScore;

  /// Library manga per tracker id.
  final Map<int, int> trackerCounts;
}

/// One read chapter in the history: when it was last read and how long it was read in total.
class ReadingLogEntry {
  const ReadingLogEntry({required this.lastRead, required this.timeRead});

  final Millis lastRead;
  final Millis timeRead;

  @override
  bool operator ==(Object other) => other is ReadingLogEntry && other.lastRead == lastRead && other.timeRead == timeRead;

  @override
  int get hashCode => Object.hash(lastRead, timeRead);
}

/// One read chapter with its series, for reading insights.
class ReadingSessionEntry {
  const ReadingSessionEntry({
    required this.lastRead,
    required this.timeRead,
    required this.mangaId,
    required this.title,
    this.genre,
  });

  final Millis lastRead;
  final Millis timeRead;
  final int mangaId;
  final String title;

  /// As stored, comma separated.
  final String? genre;
}

/// A chapter finished (marked read by hand or read to its last page), with its series. Each chapter finishes once.
class ChapterFinish {
  const ChapterFinish({
    required this.chapterId,
    required this.mangaId,
    required this.finishedAt,
    required this.mangaTitle,
    this.chapterName,
    this.chapterNumber,
  });

  final int chapterId;
  final int mangaId;
  final Millis finishedAt;
  final String mangaTitle;

  /// Null once the source dropped the chapter.
  final String? chapterName;
  final double? chapterNumber;

  int get id => chapterId;
}

/// A chapter finished, named by source, series url and chapter url (the Reading plan's `finishedToday`).
class PlanFinish {
  const PlanFinish({required this.source, required this.mangaUrl, required this.chapterUrl});

  final int source;
  final String mangaUrl;
  final String chapterUrl;
}

/// A series' latest read, for catch-up: when it was, which chapter, and how many chapters are unread now.
class SeriesLastRead {
  const SeriesLastRead({
    required this.manga,
    required this.lastRead,
    required this.chapterId,
    required this.chapterName,
    required this.chapterNumber,
    required this.unread,
  });

  final MangaRecord manga;
  final Millis lastRead;
  final int chapterId;
  final String chapterName;
  final double chapterNumber;
  final int unread;

  int get id => manga.id ?? 0;
}

/// One read chapter with everything needed to describe it elsewhere (custom edits applied). Mirrors iOS
/// `ReadChapterEntry`.
class ReadChapterEntry {
  const ReadChapterEntry({
    required this.sourceId,
    this.sourceName,
    required this.mangaUrl,
    required this.mangaTitle,
    this.thumbnailUrl,
    this.genre,
    required this.chapterUrl,
    required this.chapterName,
    required this.chapterNumber,
    required this.lastRead,
    required this.timeRead,
    this.read = true,
  });

  final int sourceId;
  final String? sourceName;
  final String mangaUrl;
  final String mangaTitle;
  final String? thumbnailUrl;
  final String? genre;
  final String chapterUrl;
  final String chapterName;
  final double chapterNumber;
  final Millis lastRead;
  final Millis timeRead;

  /// The chapter is marked read (finished).
  final bool read;
}

/// One chapter with reading time and progress, for estimating how long chapters take to read.
class ReadingPaceSample {
  const ReadingPaceSample({
    required this.timeRead,
    required this.lastPageRead,
    required this.pagesLeft,
    required this.read,
  });

  final Millis timeRead;
  final int lastPageRead;
  final int pagesLeft;
  final bool read;
}

/// One series' reading record, for its stats.
class SeriesReadingRecord {
  const SeriesReadingRecord({this.timeRead = 0, this.finishTimes = const [], this.firstRead, this.lastRead});

  final Millis timeRead;

  /// First finishes, oldest first.
  final List<Millis> finishTimes;

  /// The earliest read or finish known; null when the series was never read.
  final Millis? firstRead;
  final Millis? lastRead;
}

/// A series with reading history, for recaps, with its chapter counts.
class RecapSeriesInfo {
  const RecapSeriesInfo({required this.manga, required this.totalChapters, required this.readChapters});

  final MangaRecord manga;
  final int totalChapters;
  final int readChapters;

  /// Every chapter read.
  bool get isCaughtUp => totalChapters > 0 && readChapters >= totalChapters;
}

class StatsRepository {
  StatsRepository(this.db);

  final YorinDatabase db;

  LibraryStats libraryStats() => db.read((raw) {
        final duration = raw.select('''
          SELECT COALESCE(SUM(h.history_time_read), 0) AS v FROM history h
          JOIN chapters c ON c._id = h.history_chapter_id
          JOIN mangas m ON m._id = c.manga_id WHERE m.favorite = 1
        ''').first['v'];
        final tracked = raw.select('''
          SELECT COUNT(DISTINCT t.manga_id) AS v FROM manga_sync t JOIN mangas m ON m._id = t.manga_id
          WHERE m.favorite = 1
        ''').first['v'];
        final mean = raw.select('''
          SELECT AVG(t.score) AS v FROM manga_sync t JOIN mangas m ON m._id = t.manga_id
          WHERE m.favorite = 1 AND t.score > 0
        ''').first['v'];
        final counts = <int, int>{
          for (final r in raw.select('''
            SELECT t.sync_id AS k, COUNT(*) AS v FROM manga_sync t JOIN mangas m ON m._id = t.manga_id
            WHERE m.favorite = 1 GROUP BY t.sync_id
          '''))
            _i(r['k']): _i(r['v']),
        };
        return LibraryStats(
          readDuration: _i(duration),
          trackedManga: _i(tracked),
          meanScore: mean == null ? null : (mean as num).toDouble(),
          trackerCounts: counts,
        );
      });

  /// Every history entry with its series, library or not, oldest first.
  List<ReadingSessionEntry> readingSessions({Millis since = 1}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT h.history_last_read AS a, COALESCE(h.history_time_read, 0) AS b, m._id AS c, m.title AS d,
              m.genre AS e
          FROM history h
          JOIN chapters c ON c._id = h.history_chapter_id
          JOIN mangas m ON m._id = c.manga_id
          WHERE h.history_last_read >= ? ORDER BY h.history_last_read ASC
        ''', [since]))
          ReadingSessionEntry(
            lastRead: _i(r['a']),
            timeRead: _i(r['b']),
            mangaId: _i(r['c']),
            title: r['d']! as String,
            genre: r['e'] as String?,
          ),
      ]);

  /// Every history entry read at or after [since], library or not, newest first: the raw material for reading
  /// streaks and weekly totals.
  List<ReadingLogEntry> readingLog({Millis since = 1}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT history_last_read AS a, COALESCE(history_time_read, 0) AS b FROM history
          WHERE history_last_read >= ? ORDER BY history_last_read DESC
        ''', [since]))
          ReadingLogEntry(lastRead: _i(r['a']), timeRead: _i(r['b'])),
      ]);

  /// Chapters with a history entry read at or after [since] (and after 0), oldest first. Library or not; chapters
  /// marked read without history are left out.
  List<ReadChapterEntry> readChapterLog({required Millis since}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT m.source AS source, s.name AS source_name, m.url AS manga_url,
                 COALESCE(ci.title, m.title) AS title, m.thumbnail_url AS thumb,
                 COALESCE(ci.genre, m.genre) AS genre, c.url AS chapter_url, c.name AS chapter_name,
                 c.chapter_number AS number, COALESCE(h.history_last_read, 0) AS last_read,
                 COALESCE(h.history_time_read, 0) AS time_read, c.read AS read
          FROM chapters c
          JOIN mangas m ON m._id = c.manga_id
          JOIN history h ON h.history_chapter_id = c._id
          LEFT JOIN sources s ON s._id = m.source
          LEFT JOIN manga_custom_info ci ON ci.manga_id = m._id
          WHERE h.history_last_read > 0 AND h.history_last_read >= ?
          ORDER BY h.history_last_read ASC
        ''', [since]))
          ReadChapterEntry(
            sourceId: _i(r['source']),
            sourceName: r['source_name'] as String?,
            mangaUrl: r['manga_url']! as String,
            mangaTitle: r['title']! as String,
            thumbnailUrl: r['thumb'] as String?,
            genre: r['genre'] as String?,
            chapterUrl: r['chapter_url']! as String,
            chapterName: r['chapter_name']! as String,
            chapterNumber: _d(r['number']),
            lastRead: _i(r['last_read']),
            timeRead: _i(r['time_read']),
            read: _i(r['read']) != 0,
          ),
      ]);

  /// The most recently read chapters that have reading time, newest first.
  List<ReadingPaceSample> readingPaceSamples({int limit = 60}) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT h.history_time_read AS t, c.last_page_read AS p, c.pages_left AS l, c.read AS r
          FROM history h
          JOIN chapters c ON c._id = h.history_chapter_id
          WHERE COALESCE(h.history_time_read, 0) > 0
          ORDER BY h.history_last_read DESC LIMIT ?
        ''', [limit]))
          ReadingPaceSample(timeRead: _i(r['t']), lastPageRead: _i(r['p']), pagesLeft: _i(r['l']), read: _i(r['r']) != 0),
      ]);

  SeriesReadingRecord seriesReadingRecord(int mangaId) => db.read((raw) {
        final history = raw.select('''
          SELECT COALESCE(SUM(h.history_time_read), 0) AS total,
              MIN(NULLIF(h.history_last_read, 0)) AS first, MAX(h.history_last_read) AS last
          FROM history h JOIN chapters c ON c._id = h.history_chapter_id
          WHERE c.manga_id = ?
        ''', [mangaId]).first;
        final finishes = [
          for (final r in raw.select(
            'SELECT finished_at FROM chapter_finishes WHERE manga_id = ? ORDER BY finished_at',
            [mangaId],
          ))
            _i(r['finished_at']),
        ];
        final firstHistory = _iOrNull(history['first']);
        final lastHistory = _iOrNull(history['last']);
        final firsts = [firstHistory, if (finishes.isNotEmpty) finishes.first].whereType<int>().where((v) => v > 0);
        final lasts = [lastHistory, if (finishes.isNotEmpty) finishes.last].whereType<int>().where((v) => v > 0);
        return SeriesReadingRecord(
          timeRead: _i(history['total']),
          finishTimes: finishes,
          firstRead: firsts.isEmpty ? null : firsts.reduce((a, b) => a < b ? a : b),
          lastRead: lasts.isEmpty ? null : lasts.reduce((a, b) => a > b ? a : b),
        );
      });

  /// Every series with at least one history entry, with its chapter counts, keyed by id.
  Map<int, RecapSeriesInfo> recapSeries() => db.read((raw) {
        final series = <int, RecapSeriesInfo>{};
        for (final r in raw.select('''
          SELECT m.*,
              (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id) AS recap_total,
              (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id AND c.read = 1) AS recap_read
          FROM mangas m
          WHERE m._id IN (
              SELECT c.manga_id FROM history h JOIN chapters c ON c._id = h.history_chapter_id
              WHERE h.history_last_read > 0
          )
        ''')) {
          final manga = MangaRecord.fromRow(r);
          final id = manga.id;
          if (id == null) continue;
          series[id] = RecapSeriesInfo(
            manga: manga,
            totalChapters: _i(r['recap_total']),
            readChapters: _i(r['recap_read']),
          );
        }
        return series;
      });

  // MARK: Habits (not in J2K): chapter_finishes keeps each chapter's first finish, reading_days the active reading
  // time per local day.

  /// Chapters finished in `start ..< end`, oldest first.
  List<ChapterFinish> chapterFinishes(Millis start, Millis end) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT f.chapter_id AS a, f.manga_id AS b, f.finished_at AS c, m.title AS d, c.name AS e,
              c.chapter_number AS f
          FROM chapter_finishes f
          JOIN mangas m ON m._id = f.manga_id
          LEFT JOIN chapters c ON c._id = f.chapter_id
          WHERE f.finished_at >= ? AND f.finished_at < ?
          ORDER BY f.finished_at
        ''', [start, end]))
          ChapterFinish(
            chapterId: _i(r['a']),
            mangaId: _i(r['b']),
            finishedAt: _i(r['c']),
            mangaTitle: r['d']! as String,
            chapterName: r['e'] as String?,
            chapterNumber: r['f'] == null ? null : _d(r['f']),
          ),
      ]);

  /// Chapters finished in `start ..< end` as the Reading plan names them.
  List<PlanFinish> planFinishes(Millis start, Millis end) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT m.source AS a, m.url AS b, c.url AS c
          FROM chapter_finishes f
          JOIN mangas m ON m._id = f.manga_id
          JOIN chapters c ON c._id = f.chapter_id
          WHERE f.finished_at >= ? AND f.finished_at < ?
          ORDER BY f.finished_at
        ''', [start, end]))
          PlanFinish(source: _i(r['a']), mangaUrl: r['b']! as String, chapterUrl: r['c']! as String),
      ]);

  /// When each chapter was finished, for counts per day and streaks.
  List<Millis> finishTimes({Millis since = 0}) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT finished_at FROM chapter_finishes WHERE finished_at >= ? ORDER BY finished_at',
          [since],
        ))
          _i(r['finished_at']),
      ]);

  /// Adds active reading time to local days ("2026-11-14").
  void addReadingTime(Map<String, Millis> perDay) {
    final added = {
      for (final e in perDay.entries)
        if (e.value > 0) e.key: e.value,
    };
    if (added.isEmpty) return;
    db.write({'reading_days'}, (raw) {
      for (final e in added.entries) {
        raw.execute(
          'INSERT INTO reading_days(day, time_read) VALUES (?, ?) '
          'ON CONFLICT(day) DO UPDATE SET time_read = time_read + excluded.time_read',
          [e.key, e.value],
        );
      }
    });
  }

  /// Active reading time per local day, from [since] ("2026-01-01") on.
  Map<String, Millis> readingTimes({String since = ''}) => db.read((raw) => {
        for (final r in raw.select('SELECT day, time_read FROM reading_days WHERE day >= ?', [since]))
          r['day']! as String: _i(r['time_read']),
      });

  /// Each series' latest read with unread chapters left: one series ([mangaId]), or the library's.
  List<SeriesLastRead> seriesLastRead({int? mangaId}) => db.read((raw) {
        // SQLite takes the bare columns from the row holding the MAX. One series' lookup (the title page) reads only
        // that series' history, not the whole table.
        final rows = raw.select('''
          WITH latest AS (
              SELECT c.manga_id AS latest_manga, MAX(h.history_last_read) AS latest_read,
                  c._id AS latest_chapter, c.name AS latest_name, c.chapter_number AS latest_number
              FROM history h JOIN chapters c ON c._id = h.history_chapter_id
              WHERE h.history_last_read > 0 AND (?1 IS NULL OR c.manga_id = ?1)
              GROUP BY c.manga_id
          )
          SELECT m.*, l.latest_read, l.latest_chapter, l.latest_name, l.latest_number,
              (SELECT COUNT(*) FROM chapters u WHERE u.manga_id = m._id AND u.read = 0) AS latest_unread
          FROM latest l JOIN mangas m ON m._id = l.latest_manga
          WHERE (?1 IS NULL AND m.favorite = 1) OR m._id = ?1
          ORDER BY l.latest_read
        ''', [mangaId]);
        return [
          for (final r in rows)
            if (_i(r['latest_unread']) > 0)
              SeriesLastRead(
                manga: MangaRecord.fromRow(r),
                lastRead: _i(r['latest_read']),
                chapterId: _i(r['latest_chapter']),
                chapterName: r['latest_name']! as String,
                chapterNumber: _d(r['latest_number']),
                unread: _i(r['latest_unread']),
              ),
        ];
      });
}
