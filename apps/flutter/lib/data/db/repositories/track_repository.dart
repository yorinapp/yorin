/// Tracker entries (`manga_sync`), ported from iOS `AppDatabase+Recents.swift` (MARK: Tracking) and
/// `AppDatabase+LibraryTracks.swift`.
library;

import '../records.dart';
import '../yorin_database.dart';

/// A tracker entry as the library needs it: its status for cover badges and its title, which is often the series'
/// name in another language, for search. Mirrors iOS `LibraryTrack`.
class LibraryTrack {
  const LibraryTrack({required this.syncId, required this.status, required this.title});

  /// Which tracker (J2K's TrackManager ids).
  final int syncId;
  final int status;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is LibraryTrack && other.syncId == syncId && other.status == status && other.title == title;

  @override
  int get hashCode => Object.hash(syncId, status, title);
}

class TrackRepository {
  TrackRepository(this.db);

  final YorinDatabase db;

  static const tables = {'manga_sync'};

  /// A manga's tracker entries, in tracker order.
  List<TrackRecord> tracksOf(int mangaId) => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM manga_sync WHERE manga_id = ? ORDER BY sync_id', [mangaId]))
          TrackRecord.fromRow(r),
      ]);

  Stream<List<TrackRecord>> watchTracksOf(int mangaId) => db.watch(tables, () => tracksOf(mangaId));

  /// Every entry on one tracker for library manga, for refresh jobs.
  List<TrackRecord> tracksOn(int syncId) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT t.* FROM manga_sync t JOIN mangas m ON m._id = t.manga_id
          WHERE t.sync_id = ? AND m.favorite = 1 ORDER BY t._id
        ''', [syncId]))
          TrackRecord.fromRow(r),
      ]);

  /// Saves a tracker entry, new or changed; the table keeps one per manga and tracker, as J2K's (`ON CONFLICT
  /// REPLACE`). An existing entry is updated in place rather than replaced, so sync sees which of its fields changed.
  TrackRecord save(TrackRecord track) => db.write(tables, (raw) {
        final cols = TrackRecord.columns.skip(1).toList();
        final existing = raw.select(
          'SELECT _id FROM manga_sync WHERE manga_id = ? AND sync_id = ?',
          [track.mangaId, track.syncId],
        );
        if (existing.isNotEmpty) {
          final id = (existing.first['_id']! as num).toInt();
          raw.execute(
            'UPDATE manga_sync SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?',
            [...track.values, id],
          );
          return track.copyWith(id: id);
        }
        raw.execute(
          'INSERT INTO manga_sync (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})',
          track.values,
        );
        return track.copyWith(id: raw.lastInsertRowId);
      });

  void delete(int mangaId, int syncId) => db.write(
        tables,
        (raw) => raw.execute('DELETE FROM manga_sync WHERE manga_id = ? AND sync_id = ?', [mangaId, syncId]),
      );

  /// Manga with at least one tracker entry.
  Set<int> trackedMangaIds() => db.read(
        (raw) => {for (final r in raw.select('SELECT DISTINCT manga_id FROM manga_sync')) (r['manga_id']! as num).toInt()},
      );

  /// Every library manga's tracker entries, by manga id, in tracker order.
  Map<int, List<LibraryTrack>> libraryTracks() => db.read((raw) {
        final result = <int, List<LibraryTrack>>{};
        for (final r in raw.select('''
          SELECT t.manga_id, t.sync_id, t.status, t.title FROM manga_sync t
          JOIN mangas m ON m._id = t.manga_id WHERE m.favorite = 1
          ORDER BY t.manga_id, t.sync_id
        ''')) {
          (result[(r['manga_id']! as num).toInt()] ??= []).add(LibraryTrack(
            syncId: (r['sync_id']! as num).toInt(),
            status: (r['status']! as num).toInt(),
            title: (r['title'] as String?) ?? '',
          ));
        }
        return result;
      });

  /// [libraryTracks] now and after each change to the tables it reads.
  Stream<Map<int, List<LibraryTrack>>> watchLibraryTracks() => db.watch({'manga_sync', 'mangas'}, libraryTracks);
}
