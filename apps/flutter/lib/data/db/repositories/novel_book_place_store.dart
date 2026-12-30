/// [NovelBookPlace] over the database (iOS `AppDatabase.novelBookDownloaded` and `placeDownloadedBooks`): each runs in
/// one transaction and writes only what the rules changed: library state, categories, the `details` link, and the
/// tracks that moved (deleted from the entry, inserted on the book, so sync sees both).
library;

import 'package:sqlite3/sqlite3.dart';

import '../../../domain/novels/novel_book_place.dart';
import '../records.dart';
import 'novel_repository.dart';

const _tables = {'novel', 'novel_categories', 'novel_external_id', 'novel_track'};

int _int(Object? v) => v == null ? 0 : (v as num).toInt();

extension NovelBookPlaceStore on NovelRepository {
  /// `NovelBookPlace.afterDownload` for the book [bookId] downloaded from [webId]'s page.
  NovelBookNavigate novelBookDownloaded({required int webId, required int bookId, Millis? now}) => db.write(_tables, (raw) {
        final web = _entry(raw, webId);
        final book = _entry(raw, bookId);
        if (web == null || book == null) return NovelBookNavigate.stay;
        final before = [web.copy(), book.copy()];
        final navigate = NovelBookPlace.afterDownload(web, book, now: now ?? nowMillis());
        _store(raw, webId: webId, before: before, after: [web, book]);
        return navigate;
      });

  /// `NovelBookPlace.cleanup` (the startup pass): the files-only entries in the library and their downloaded books.
  /// Returns how many entries left the library.
  int placeDownloadedBooks() => db.write(_tables, (raw) {
        final webIds = [
          for (final r in raw.select('''
            SELECT _id FROM novel n WHERE favorite = 1 AND file_path IS NULL
              AND NOT EXISTS (SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id) ORDER BY _id
          '''))
            _int(r['_id']),
        ];
        var moved = 0;
        for (final webId in webIds) {
          final web = _entry(raw, webId);
          if (web == null || !web.favorite || !NovelBookPlace.filesOnly(web)) continue;
          final prefix = '${web.url}#file:';
          final books = [
            for (final r in raw.select(
              'SELECT _id FROM novel WHERE source_id = ? AND file_path IS NOT NULL AND substr(url, 1, ?) = ? ORDER BY _id',
              [web.sourceId, prefix.runes.length, prefix],
            ))
              ?_entry(raw, _int(r['_id'])),
          ].where((b) => NovelBookPlace.isFile(b, web)).toList();
          if (books.isEmpty) continue;
          final before = [web.copy(), for (final b in books) b.copy()];
          NovelBookPlace.takePlace(web, books);
          _store(raw, webId: webId, before: before, after: [web, ...books]);
          moved++;
        }
        return moved;
      });

  /// The row as the rules see it.
  static NovelBookPlaceEntry? _entry(Database raw, int id) {
    final rows = raw.select('SELECT _id, source_id, url, file_path, favorite, date_added FROM novel WHERE _id = ?', [id]);
    if (rows.isEmpty) return null;
    final novel = rows.first;
    final chapters = _int(raw.select('SELECT COUNT(*) AS n FROM novel_chapter WHERE novel_id = ?', [id]).first['n']);
    final categories = [
      for (final r in raw.select('SELECT category_id FROM novel_categories WHERE novel_id = ? ORDER BY category_id', [id]))
        _int(r['category_id']),
    ];
    final tracks = [
      for (final r in raw.select('SELECT tracker_id, remote_id FROM novel_track WHERE novel_id = ? ORDER BY tracker_id', [id]))
        NovelBookPlaceTrack(tracker: _int(r['tracker_id']), remoteId: _int(r['remote_id'])),
    ];
    final details = raw.select(
      'SELECT value FROM novel_external_id WHERE novel_id = ? AND provider = ?',
      [id, NovelBookPlace.detailsProvider],
    );
    return NovelBookPlaceEntry(
      id: id,
      sourceId: _int(novel['source_id']),
      url: (novel['url'] as String?) ?? '',
      downloaded: novel['file_path'] != null,
      chapterCount: chapters,
      favorite: _int(novel['favorite']) != 0,
      dateAdded: _int(novel['date_added']),
      categories: categories,
      tracks: tracks,
      details: details.isEmpty ? null : details.first['value'] as String?,
    );
  }

  static void _store(
    Database raw, {
    required int webId,
    required List<NovelBookPlaceEntry> before,
    required List<NovelBookPlaceEntry> after,
  }) {
    bool sameList<T>(List<T> a, List<T> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    for (final next in after) {
      final old = before.where((e) => e.id == next.id).firstOrNull;
      if (old == null) continue;
      if (old.favorite != next.favorite || old.dateAdded != next.dateAdded) {
        raw.execute('UPDATE novel SET favorite = ?, date_added = ? WHERE _id = ?', [next.favorite ? 1 : 0, next.dateAdded, next.id]);
      }
      if (!sameList(old.categories, next.categories)) {
        raw.execute('DELETE FROM novel_categories WHERE novel_id = ?', [next.id]);
        for (final c in next.categories) {
          raw.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)', [next.id, c]);
        }
      }
      if (old.details != next.details && next.details != null) {
        raw.execute(
          'INSERT OR REPLACE INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)',
          [next.id, NovelBookPlace.detailsProvider, next.details],
        );
      }
      if (next.id == webId) continue;
      for (final track in next.tracks) {
        if (old.tracks.any((t) => t.tracker == track.tracker)) continue;
        final rows = raw.select('SELECT * FROM novel_track WHERE novel_id = ? AND tracker_id = ?', [webId, track.tracker]);
        if (rows.isEmpty) continue;
        final row = Map<String, Object?>.of(rows.first)
          ..remove('_id')
          ..['novel_id'] = next.id;
        raw.execute('DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?', [webId, track.tracker]);
        final cols = row.keys.toList();
        raw.execute(
          'INSERT INTO novel_track (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})',
          [for (final c in cols) row[c]],
        );
      }
    }
  }
}
