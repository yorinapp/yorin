/// Chapter rows, ported from iOS `AppDatabase.swift` (MARK: Chapters) and `AppDatabase+RecentsGroups.swift`, with
/// the source-sync merge (J2K's `syncChaptersWithSource`).
library;

import 'package:sqlite3/sqlite3.dart';

import '../../../domain/manga.dart';
import '../chapter_recognition.dart';
import '../records.dart';
import '../yorin_database.dart';
import '../../../l10n/l10n.dart';

/// What a chapter sync changed. Mirrors the pair J2K's `syncChaptersWithSource` returns.
class ChapterSyncResult {
  const ChapterSyncResult({required this.added, required this.removed});

  static const empty = ChapterSyncResult(added: [], removed: []);

  /// Chapters that are new to the user (re-added chapters and auto-read duplicates excluded).
  final List<ChapterRecord> added;
  final List<ChapterRecord> removed;
}

/// The source returned no chapters; the stored list is left alone (iOS `ChapterSyncError.noChapters`).
class NoChaptersException implements Exception {
  const NoChaptersException();

  @override
  String toString() => currentL10n().coreNoChaptersFound;
}

/// The comparison half of J2K's `syncChaptersWithSource`, without the database: which chapters to add, change and
/// delete, numbers recognised and re-uploads detected. Mirrors iOS `ChapterSyncPlan`.
class ChapterSyncPlan {
  ChapterSyncPlan({
    required List<SourceChapter> sourceChapters,
    required List<ChapterRecord> stored,
    required MangaRecord manga,
    bool markDuplicateReadAsRead = false,
    required Millis now,
  }) {
    final incoming = recordsFrom(sourceChapters, manga);
    final byUrl = <String, ChapterRecord>{};
    for (final c in stored) {
      byUrl.putIfAbsent(c.url, () => c);
    }
    for (final chapter in incoming) {
      final existing = byUrl[chapter.url];
      if (existing != null) {
        if (_differs(existing, chapter)) {
          toChange.add(existing.copyWith(
            scanlator: chapter.scanlator,
            clearScanlator: chapter.scanlator == null,
            name: chapter.name,
            dateUpload: chapter.dateUpload,
            chapterNumber: chapter.chapterNumber,
            sourceOrder: chapter.sourceOrder,
          ));
        }
      } else {
        toAdd.add(chapter);
      }
    }
    final incomingUrls = {for (final c in incoming) c.url};
    toDelete.addAll(stored.where((c) => !incomingUrls.contains(c.url)));

    if (markDuplicateReadAsRead) {
      final readNumbers = {for (final c in stored) if (c.read && c.isRecognizedNumber) c.chapterNumber};
      for (var i = 0; i < toAdd.length; i++) {
        if (toAdd[i].isRecognizedNumber && readNumbers.contains(toAdd[i].chapterNumber)) {
          toAdd[i] = toAdd[i].copyWith(read: true);
          _duplicateReadUrls.add(toAdd[i].url);
        }
      }
    }
    if (!isEmpty) _assignFetchDates(now);
  }

  final toAdd = <ChapterRecord>[];
  final toChange = <ChapterRecord>[];
  final toDelete = <ChapterRecord>[];
  final _reAddedUrls = <String>{};
  final _duplicateReadUrls = <String>{};

  bool get isEmpty => toAdd.isEmpty && toChange.isEmpty && toDelete.isEmpty;

  ChapterSyncResult get result => ChapterSyncResult(
        added: [
          for (final c in toAdd)
            if (!_reAddedUrls.contains(c.url) && !_duplicateReadUrls.contains(c.url)) c,
        ],
        removed: [
          for (final c in toDelete)
            if (!toAdd.any((a) => a.url == c.url)) c,
        ],
      );

  /// Fetch dates go up from the oldest new chapter, so sorting by fetch date keeps source order. A chapter replacing a
  /// deleted one with the same number keeps its read state and fetch date.
  void _assignFetchDates(Millis now) {
    final deletedNumbers = {for (final c in toDelete) c.chapterNumber};
    final deletedReadNumbers = {for (final c in toDelete) if (c.read) c.chapterNumber};
    var fetchTime = now;
    for (var i = toAdd.length - 1; i >= 0; i--) {
      var chapter = toAdd[i].copyWith(dateFetch: fetchTime);
      fetchTime += 1;
      final number = chapter.chapterNumber;
      if (chapter.isRecognizedNumber && deletedNumbers.contains(number)) {
        if (deletedReadNumbers.contains(number)) chapter = chapter.copyWith(read: true);
        ChapterRecord? original;
        for (final d in toDelete) {
          if (d.chapterNumber == number && (original == null || d.dateFetch < original.dateFetch)) original = d;
        }
        if (original != null) chapter = chapter.copyWith(dateFetch: original.dateFetch);
        _reAddedUrls.add(chapter.url);
      }
      toAdd[i] = chapter;
    }
  }

  /// The source's chapters as rows: duplicates by url dropped, names cleaned, numbers recognised, in source order.
  static List<ChapterRecord> recordsFrom(List<SourceChapter> chapters, MangaRecord manga) {
    final seen = <String>{};
    final mangaId = manga.id ?? 0;
    final result = <ChapterRecord>[];
    for (final chapter in chapters) {
      if (!seen.add(chapter.url)) continue;
      final name = ChapterSanitizer.sanitize(chapter.name, manga.title);
      result.add(ChapterRecord(
        mangaId: mangaId,
        url: chapter.url,
        name: name,
        scanlator: chapter.scanlator,
        chapterNumber: ChapterRecognition.parseChapterNumber(name, manga.title, current: chapter.chapterNumber),
        sourceOrder: result.length,
        dateUpload: chapter.dateUpload,
      ));
    }
    return result;
  }

  static bool _differs(ChapterRecord stored, ChapterRecord incoming) =>
      stored.scanlator != incoming.scanlator ||
      stored.name != incoming.name ||
      stored.dateUpload != incoming.dateUpload ||
      stored.chapterNumber != incoming.chapterNumber ||
      stored.sourceOrder != incoming.sourceOrder;
}

class ChapterRepository {
  ChapterRepository(this.db);

  final YorinDatabase db;

  static const _orderBySource = 'ORDER BY source_order';

  ChapterRecord? byId(int id) => db.read((raw) {
        final rows = raw.select('SELECT * FROM chapters WHERE _id = ?', [id]);
        return rows.isEmpty ? null : ChapterRecord.fromRow(rows.first);
      });

  /// Chapters of a manga in source order (newest first).
  List<ChapterRecord> chaptersOf(int mangaId) => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM chapters WHERE manga_id = ? $_orderBySource', [mangaId]))
          ChapterRecord.fromRow(r),
      ]);

  /// When each chapter came out (its upload date, else when it was found), by manga id, for the release-period rule
  /// of library updates.
  Map<int, List<int>> releaseDatesByManga() => db.read((raw) {
        final out = <int, List<int>>{};
        for (final r in raw.select('SELECT manga_id, date_upload, date_fetch FROM chapters')) {
          final upload = (r['date_upload'] as num?)?.toInt() ?? 0;
          final fetch = (r['date_fetch'] as num?)?.toInt() ?? 0;
          final date = upload > 0 ? upload : fetch;
          if (date > 0) (out[(r['manga_id']! as num).toInt()] ??= []).add(date);
        }
        return out;
      });

  Stream<List<ChapterRecord>> watchChaptersOf(int mangaId) => db.watch({'chapters'}, () => chaptersOf(mangaId));

  /// The chapters of each manga, in source order (iOS `chapters(mangaIDs:)`).
  Map<int, List<ChapterRecord>> chaptersOfMany(List<int> mangaIds) {
    if (mangaIds.isEmpty) return {};
    return db.read((raw) {
      final marks = List.filled(mangaIds.length, '?').join(', ');
      final result = <int, List<ChapterRecord>>{};
      for (final r in raw.select('SELECT * FROM chapters WHERE manga_id IN ($marks) $_orderBySource', mangaIds)) {
        final c = ChapterRecord.fromRow(r);
        (result[c.mangaId] ??= []).add(c);
      }
      return result;
    });
  }

  /// Inserts new rows (their ids are ignored) and returns them with their ids.
  List<ChapterRecord> insertAll(List<ChapterRecord> chapters) => db.write({'chapters'}, (raw) {
        final cols = ChapterRecord.columns.skip(1).toList();
        final stmt = raw.prepare(
          'INSERT INTO chapters (${cols.join(', ')}) VALUES (${List.filled(cols.length, '?').join(', ')})',
        );
        try {
          final inserted = <ChapterRecord>[];
          for (final c in chapters) {
            stmt.execute(c.values);
            inserted.add(c.withId(raw.lastInsertRowId));
          }
          return inserted;
        } finally {
          stmt.close();
        }
      });

  /// Merges the chapter list a source returned into the database. Port of J2K's `syncChaptersWithSource` (iOS
  /// `syncChapters`): new chapters are inserted, changed ones updated, missing ones deleted, numbers recognised, and
  /// chapters a source re-uploads keep their read state and fetch date. The manga's `last_update` follows the newest
  /// upload date (or [now] when chapters were added without dates).
  ///
  /// [markDuplicateReadAsRead] is J2K's "mark duplicate read chapters as read" for new chapters whose number was
  /// already read. Throws [NoChaptersException] when [sourceChapters] is empty.
  ChapterSyncResult syncChapters(
    List<SourceChapter> sourceChapters,
    MangaRecord manga, {
    bool markDuplicateReadAsRead = false,
    Millis? now,
  }) {
    if (sourceChapters.isEmpty) throw const NoChaptersException();
    final mangaId = manga.id;
    if (mangaId == null) return ChapterSyncResult.empty;
    final at = now ?? nowMillis();

    return db.write({'chapters', 'mangas'}, (raw) {
      final dbChapters = [
        for (final r in raw.select('SELECT * FROM chapters WHERE manga_id = ?', [mangaId])) ChapterRecord.fromRow(r),
      ];
      final plan = ChapterSyncPlan(
        sourceChapters: sourceChapters,
        stored: dbChapters,
        manga: manga,
        markDuplicateReadAsRead: markDuplicateReadAsRead,
        now: at,
      );

      if (plan.isEmpty) {
        var newest = 0;
        for (final c in dbChapters) {
          if (c.dateUpload > newest) newest = c.dateUpload;
        }
        if (newest != 0 && newest != manga.lastUpdate) {
          raw.execute('UPDATE mangas SET last_update = ? WHERE _id = ?', [newest, mangaId]);
        }
        return ChapterSyncResult.empty;
      }

      for (final c in plan.toDelete) {
        raw.execute('DELETE FROM chapters WHERE _id = ?', [c.id]);
      }
      final cols = ChapterRecord.columns.skip(1).toList();
      final insert = raw.prepare('INSERT INTO chapters (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})');
      try {
        for (var i = 0; i < plan.toAdd.length; i++) {
          insert.execute(plan.toAdd[i].values);
          plan.toAdd[i] = plan.toAdd[i].withId(raw.lastInsertRowId);
        }
      } finally {
        insert.close();
      }
      for (final c in plan.toChange) {
        _update(raw, c);
      }

      final newest = (raw.select('SELECT MAX(date_upload) AS m FROM chapters WHERE manga_id = ?', [mangaId]).first['m']
              as num?)
          ?.toInt() ??
          0;
      final lastUpdate = newest != 0 ? newest : (plan.toAdd.isNotEmpty ? at : manga.lastUpdate);
      // iOS saves the whole manga record it was given; only last_update is the sync's to change.
      raw.execute('UPDATE mangas SET last_update = ? WHERE _id = ?', [lastUpdate, mangaId]);
      return plan.result;
    });
  }

  static void _update(Database raw, ChapterRecord c) {
    final cols = ChapterRecord.columns.skip(1).toList();
    raw.execute('UPDATE chapters SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?', [...c.values, c.id]);
  }

  /// Saves a whole chapter row (an existing id is required).
  void save(ChapterRecord chapter) => db.write({'chapters'}, (raw) => _update(raw, chapter));

  /// Unread chapters of a manga, in source order.
  List<ChapterRecord> unreadChaptersOf(int mangaId) => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM chapters WHERE manga_id = ? AND read = 0 $_orderBySource', [mangaId]))
          ChapterRecord.fromRow(r),
      ]);

  /// Marks chapters read or unread. Unread chapters lose their progress, as in J2K. With [finishedAt], chapters
  /// marked read are logged as finished then (once per chapter, `chapter_finishes`).
  void setRead(List<int> chapterIds, bool read, {Millis? finishedAt}) =>
      db.write({'chapters', 'chapter_finishes'}, (raw) {
        for (final id in chapterIds) {
          raw.execute(
            read
                ? 'UPDATE chapters SET read = 1 WHERE _id = ?'
                : 'UPDATE chapters SET read = 0, last_page_read = 0, pages_left = 0 WHERE _id = ?',
            [id],
          );
        }
        if (read && finishedAt != null) _logFinishes(raw, chapterIds, finishedAt);
      });

  void setBookmark(List<int> chapterIds, bool bookmark) => db.write({'chapters'}, (raw) {
        for (final id in chapterIds) {
          raw.execute('UPDATE chapters SET bookmark = ? WHERE _id = ?', [bookmark ? 1 : 0, id]);
        }
      });

  /// Saves reader progress. With [finishedAt], a chapter read to its end is logged as finished then, unless it
  /// already was; returns whether it was newly logged.
  bool setProgress(
    int chapterId, {
    required int lastPageRead,
    required int pagesLeft,
    required bool read,
    Millis? finishedAt,
  }) =>
      db.write({'chapters', 'chapter_finishes'}, (raw) {
        raw.execute(
          'UPDATE chapters SET last_page_read = ?, pages_left = ?, read = (read OR ?) WHERE _id = ?',
          [lastPageRead, pagesLeft, read ? 1 : 0, chapterId],
        );
        if (!read || finishedAt == null) return false;
        return _logFinishes(raw, [chapterId], finishedAt) > 0;
      });

  /// iOS `HabitsSchema.logFinishes`.
  static int _logFinishes(Database raw, List<int> chapterIds, Millis at) {
    var logged = 0;
    for (final id in chapterIds) {
      raw.execute('''
        INSERT OR IGNORE INTO chapter_finishes(chapter_id, manga_id, finished_at)
        SELECT _id, manga_id, ? FROM chapters WHERE _id = ? AND read = 1
      ''', [at, id]);
      logged += raw.updatedRows;
    }
    return logged;
  }
}
