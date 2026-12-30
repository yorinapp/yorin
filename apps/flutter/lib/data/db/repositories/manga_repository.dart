/// Manga rows and the library, ported from iOS `AppDatabase.swift` (MARK: Manga, Library).
library;

import 'package:sqlite3/sqlite3.dart';

import '../../../domain/manga.dart';
import '../custom_info.dart';
import '../../../domain/library_pins.dart';
import '../library_pin_store.dart';
import '../records.dart';
import '../scanlator_filter.dart';
import '../yorin_database.dart';

/// What a migration carries over. Mirrors J2K's `MigrationFlags` (iOS `MigrationOptions`).
class MigrationOptions {
  const MigrationOptions({this.chapters = true, this.categories = true, this.tracking = true});

  static const all = MigrationOptions();

  final bool chapters;
  final bool categories;
  final bool tracking;
}

/// A library entry with the counts J2K's library shows. Mirrors iOS `LibraryManga`.
class LibraryManga {
  const LibraryManga({
    required this.manga,
    required this.unread,
    required this.read,
    required this.bookmarks,
    required this.totalChapters,
    required this.lastRead,
    required this.latestFetch,
    required this.categoryIds,
    this.pinnedAt = 0,
  });

  factory LibraryManga.fromRow(Map<String, Object?> r) {
    int n(String key) => (r[key] as num?)?.toInt() ?? 0;
    final ids = (r['category_ids'] as String?) ?? '';
    return LibraryManga(
      manga: MangaRecord.fromRow(r),
      unread: n('unread'),
      read: n('read_count'),
      bookmarks: n('bookmarks'),
      totalChapters: n('total'),
      lastRead: n('last_read'),
      latestFetch: n('latest_fetch'),
      categoryIds: [for (final s in ids.split(',')) ?int.tryParse(s)],
      pinnedAt: LibraryPins.pinnedAt(n('pinned_at')),
    );
  }

  final MangaRecord manga;

  /// Unread chapters, excluding scanlators hidden for this manga.
  final int unread;
  final int read;
  final int bookmarks;
  final int totalChapters;

  /// When a chapter of this manga was last read, 0 if never.
  final Millis lastRead;

  /// Newest `date_fetch` among its chapters.
  final Millis latestFetch;

  /// Categories it belongs to; empty means the default category.
  final List<int> categoryIds;

  /// When it was pinned to the top of the library, in ms; 0 = not pinned.
  final Millis pinnedAt;

  int get id => manga.id ?? 0;

  /// The same entry with its stored manga replaced (after a relink).
  LibraryManga withManga(MangaRecord updated) => LibraryManga(
        manga: updated,
        unread: unread,
        read: read,
        bookmarks: bookmarks,
        totalChapters: totalChapters,
        lastRead: lastRead,
        latestFetch: latestFetch,
        categoryIds: categoryIds,
        pinnedAt: pinnedAt,
      );
}

class MangaRepository {
  MangaRepository(this.db);

  final YorinDatabase db;

  /// Tables the library query reads; a change to any re-runs [watchLibrary].
  static const libraryTables = {'mangas', 'chapters', 'history', 'mangas_categories'};

  /// iOS `AppDatabase.librarySQL`, including `ScanlatorFilter.visibleSQL` for the unread count.
  static const librarySql = '''
SELECT mangas.*,
    (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = mangas._id AND c.read = 0
        AND COALESCE(instr(mangas.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0) AS unread,
    (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = mangas._id AND c.read = 1) AS read_count,
    (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = mangas._id AND c.bookmark = 1) AS bookmarks,
    (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = mangas._id) AS total,
    (SELECT MAX(h.history_last_read) FROM history h JOIN chapters c ON c._id = h.history_chapter_id
        WHERE c.manga_id = mangas._id) AS last_read,
    (SELECT MAX(c.date_fetch) FROM chapters c WHERE c.manga_id = mangas._id) AS latest_fetch,
    (SELECT GROUP_CONCAT(mc.category_id) FROM mangas_categories mc WHERE mc.manga_id = mangas._id) AS category_ids
FROM mangas
WHERE mangas.favorite = 1
ORDER BY mangas.title COLLATE NOCASE
''';

  MangaRecord? byId(int id) => db.read((raw) {
        final rows = raw.select('SELECT * FROM mangas WHERE _id = ?', [id]);
        return rows.isEmpty ? null : MangaRecord.fromRow(rows.first);
      });

  MangaRecord? byUrl(String url, int source) => db.read((raw) {
        final rows = raw.select('SELECT * FROM mangas WHERE url = ? AND source = ?', [url, source]);
        return rows.isEmpty ? null : MangaRecord.fromRow(rows.first);
      });

  /// Points an entry at where its source keeps it now, keeping the library data (Android `updateRemoteLocation`). Another
  /// entry already at [url] that nobody uses (not in the library, nothing read, no history) is taken over by this one;
  /// a used one blocks it. False when nothing changed.
  bool relink(int mangaId, String url) => db.write({'mangas', 'chapters', 'history'}, (raw) {
        final mine = _fetch(raw, mangaId);
        if (mine == null || mine.url == url) return false;
        final others = raw.select('SELECT _id FROM mangas WHERE url = ? AND source = ? AND _id != ?', [url, mine.source, mangaId]);
        for (final row in others) {
          final otherId = row['_id'] as int;
          final used = raw.select(
            'SELECT 1 FROM mangas WHERE _id = ? AND favorite = 1 '
            'UNION ALL SELECT 1 FROM chapters WHERE manga_id = ? AND (read = 1 OR last_page_read > 0) '
            'UNION ALL SELECT 1 FROM history h JOIN chapters c ON c._id = h.history_chapter_id WHERE c.manga_id = ? LIMIT 1',
            [otherId, otherId, otherId],
          );
          if (used.isNotEmpty) return false;
          raw.execute('DELETE FROM chapters WHERE manga_id = ?', [otherId]);
          raw.execute('DELETE FROM mangas WHERE _id = ?', [otherId]);
        }
        raw.execute('UPDATE mangas SET url = ? WHERE _id = ?', [url, mangaId]);
        return true;
      });

  /// Inserts a new row ([manga.id] null) or updates the stored one. Returns it with its id.
  MangaRecord save(MangaRecord manga) => db.write({'mangas'}, (raw) {
        final cols = MangaRecord.columns.skip(1).toList();
        if (manga.id == null) {
          raw.execute(
            'INSERT INTO mangas (${cols.join(', ')}) VALUES (${List.filled(cols.length, '?').join(', ')})',
            manga.values,
          );
          return manga.copyWith(id: raw.lastInsertRowId);
        }
        raw.execute(
          'UPDATE mangas SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?',
          [...manga.values, manga.id],
        );
        return manga;
      });

  /// The stored manga for a source listing entry, inserting it if new. iOS `networkToLocalManga`: a known manga
  /// keeps its data, except a missing thumbnail is filled in when it is not in the library.
  ///
  /// A title already stored as it is is only read: a write tells every watcher of `mangas` (the library, Recents)
  /// to query again, and opening a title page did that each time.
  MangaRecord networkToLocal(SourceManga manga, int source) {
    final known = byUrl(manga.url, source);
    if (known != null && !_wantsThumbnail(known, manga)) return known;
    return db.write({'mangas'}, (raw) {
      final stored = byUrl(manga.url, source);
      if (stored != null) {
        if (_wantsThumbnail(stored, manga)) return save(stored.copyWith(thumbnailUrl: manga.thumbnailUrl));
        return stored;
      }
      return save(MangaRecord.fromSource(source, manga));
    });
  }

  static bool _wantsThumbnail(MangaRecord stored, SourceManga manga) =>
      !stored.favorite && stored.thumbnailUrl == null && manga.thumbnailUrl != null;

  /// Adds to or removes from the library. Adding stamps `date_added`; the manga's categories are replaced by
  /// [categories] (the default category is not stored), removing clears them.
  void setFavorite(int mangaId, bool favorite, {List<int> categories = const [], Millis? now}) =>
      db.write({'mangas', 'mangas_categories'}, (raw) {
        if (favorite) {
          raw.execute('UPDATE mangas SET favorite = 1, date_added = ? WHERE _id = ?', [now ?? nowMillis(), mangaId]);
        } else {
          raw.execute('UPDATE mangas SET favorite = 0 WHERE _id = ?', [mangaId]);
        }
        raw.execute('DELETE FROM mangas_categories WHERE manga_id = ?', [mangaId]);
        if (favorite) {
          for (final c in categories.where((c) => c != CategoryRecord.defaultId)) {
            raw.execute('INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)', [mangaId, c]);
          }
        }
      });

  /// Pins (at [at], default now; the sync clock when signed in) or unpins library titles.
  void setPinned(Iterable<int> ids, bool pinned, {Millis? at}) => db.write(
        {'mangas'},
        (raw) => LibraryPinStore.setPinned(raw, LibraryPinKind.manga, ids, pinned, at ?? nowMillis()),
      );

  /// Library manga, sorted by title (case-insensitive), with their counts and categories.
  List<LibraryManga> library() =>
      db.read((raw) => [for (final r in raw.select(librarySql)) LibraryManga.fromRow(r)]);

  /// [library] now and after each change to the tables it reads.
  Stream<List<LibraryManga>> watchLibrary() => db.watch(libraryTables, library);

  /// The manga row, or null (inside a write).
  static MangaRecord? _fetch(Database raw, int id) {
    final rows = raw.select('SELECT * FROM mangas WHERE _id = ?', [id]);
    return rows.isEmpty ? null : MangaRecord.fromRow(rows.first);
  }

  static void _update(Database raw, MangaRecord manga) {
    final cols = MangaRecord.columns.skip(1).toList();
    raw.execute('UPDATE mangas SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?', [...manga.values, manga.id]);
  }

  static MangaCustomInfo? _fetchCustom(Database raw, int mangaId) {
    final rows = raw.select('SELECT * FROM manga_custom_info WHERE manga_id = ?', [mangaId]);
    return rows.isEmpty ? null : MangaCustomInfo.fromRow(rows.first);
  }

  static void _saveCustom(Database raw, MangaCustomInfo info) {
    const cols = MangaCustomInfo.columns;
    // An upsert, not INSERT OR REPLACE: a replace is a delete plus an insert, which the sync triggers would log.
    raw.execute(
      'INSERT INTO manga_custom_info (${cols.join(', ')}) VALUES (${questionMarks(cols.length)}) '
      'ON CONFLICT(manga_id) DO UPDATE SET ${cols.skip(1).map((c) => '$c = excluded.$c').join(', ')}',
      info.values,
    );
  }

  /// Stores details a source returned (iOS `updateDetails`). The user's edits stay on top of whatever the source now
  /// says, and the manga is marked initialized.
  ///
  /// With [keepTitle] a library series keeps its title (native: the title follows the source only for a series
  /// outside the library, unless "Update library titles to match source" is on).
  MangaRecord? updateDetails(int mangaId, SourceManga network, {bool keepTitle = false}) =>
      db.write({'mangas', 'manga_custom_info'}, (raw) {
        var manga = _fetch(raw, mangaId);
        if (manga == null) return null;
        final custom = _fetchCustom(raw, mangaId);
        if (custom != null) manga = custom.restoreSource(manga);
        final keptTitle = keepTitle && manga.favorite ? manga.title : null;
        manga = manga.applyingSource(network).copyWith(initialized: true, title: keptTitle);
        if (custom != null) {
          final info = custom.recordSource(manga);
          _saveCustom(raw, info);
          manga = info.applyEdits(manga);
        }
        _update(raw, manga);
        return manga;
      });

  /// The stored edits of a manga, or null.
  MangaCustomInfo? customInfo(int mangaId) => db.read((raw) => _fetchCustom(raw, mangaId));

  /// Saves the user's edits (J2K's `CustomMangaManager.saveMangaInfo`): only fields that differ from the source are
  /// kept, and an edit that changes nothing removes the entry. Returns the manga with the edits applied.
  MangaRecord? setCustomInfo(int mangaId, MangaInfoEdit edit) =>
      db.write({'mangas', 'manga_custom_info'}, (raw) {
        var manga = _fetch(raw, mangaId);
        if (manga == null) return null;
        final existing = _fetchCustom(raw, mangaId);
        if (existing != null) manga = existing.restoreSource(manga);
        final changes = edit.changesFrom(manga);
        if (changes.isEmpty) {
          if (existing != null) raw.execute('DELETE FROM manga_custom_info WHERE manga_id = ?', [mangaId]);
        } else {
          final info = (existing ?? MangaCustomInfo.create(mangaId, manga, changes)).withEdit(changes);
          _saveCustom(raw, info);
          manga = info.applyEdits(manga);
        }
        _update(raw, manga);
        return manga;
      });

  /// Drops the edits and puts the source's values back (the dialog's "Reset").
  MangaRecord? resetCustomInfo(int mangaId) => setCustomInfo(mangaId, const MangaInfoEdit());

  /// Stores the scanlators hidden for a manga, returning the updated manga.
  MangaRecord? setExcludedScanlators(int mangaId, Set<String> scanlators) => db.write({'mangas'}, (raw) {
        final manga = _fetch(raw, mangaId);
        if (manga == null) return null;
        final updated = manga.withFilteredScanlators(ScanlatorFilter.encode(scanlators));
        raw.execute('UPDATE mangas SET filtered_scanlators = ? WHERE _id = ?', [updated.filteredScanlators, mangaId]);
        return updated;
      });

  /// Stores the chapter sort, filter and display bits.
  void setChapterFlags(int mangaId, int flags) => db.write(
        {'mangas'},
        (raw) => raw.execute('UPDATE mangas SET chapter_flags = ? WHERE _id = ?', [flags, mangaId]),
      );

  /// Gives [mangaIds] the bits of [flags] under [mask] and leaves their other chapter flags alone (Mihon
  /// `SetMangaChapterFlags.awaitSetAllFlags`).
  void applyChapterFlags(Iterable<int> mangaIds, int flags, int mask) => db.write({'mangas'}, (raw) {
        for (final id in mangaIds) {
          raw.execute('UPDATE mangas SET chapter_flags = (chapter_flags & ?) | ? WHERE _id = ?', [~mask & 0x7FFFFFFF, flags & mask, id]);
        }
      });

  /// Stores the reading mode and orientation bits (`viewer`).
  void setViewerFlags(int mangaId, int flags) => db.write(
        {'mangas'},
        (raw) => raw.execute('UPDATE mangas SET viewer = ? WHERE _id = ?', [flags, mangaId]),
      );

  /// Puts every series back on the app's reader settings (native `resetViewerFlags`): reading mode and orientation.
  void resetViewerFlags() => db.write(
        {'mangas'},
        (raw) => raw.execute('UPDATE mangas SET viewer = 0 WHERE viewer != 0'),
      );

  /// Stores a new cover url (a custom cover or a refreshed one).
  void setThumbnail(int mangaId, String? url) => db.write(
        {'mangas'},
        (raw) => raw.execute('UPDATE mangas SET thumbnail_url = ? WHERE _id = ?', [url, mangaId]),
      );

  /// Library manga, by title, for jobs that walk the library.
  List<MangaRecord> favorites() => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM mangas WHERE favorite = 1 ORDER BY title COLLATE NOCASE'))
          MangaRecord.fromRow(r),
      ]);

  /// Library manga with this title (case-insensitive), for J2K's duplicate check before adding.
  List<MangaRecord> libraryWithTitle(String title) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT * FROM mangas WHERE favorite = 1 AND lower(title) = lower(?) ORDER BY _id',
          [title.trim()],
        ))
          MangaRecord.fromRow(r),
      ]);

  /// Moves (or copies) a library entry to the same series on another source. Port of J2K's
  /// `MigrationProcessAdapter.migrateMangaInternal` (iOS `migrate(from:to:options:replace:)`); the new manga's
  /// chapters must already be synced from its source. [replace] ("Migrate") removes the old manga from the library and
  /// keeps its date added; false ("Copy") keeps both.
  void migrate(
    int oldId,
    int newId, {
    MigrationOptions options = MigrationOptions.all,
    required bool replace,
    Millis? now,
  }) =>
      db.write({'mangas', 'chapters', 'history', 'mangas_categories', 'manga_sync'}, (raw) {
        final old = _fetch(raw, oldId);
        final fresh = _fetch(raw, newId);
        if (old == null || fresh == null) return;

        if (options.chapters) _migrateChapters(raw, oldId, newId);
        if (options.categories) {
          raw.execute('DELETE FROM mangas_categories WHERE manga_id = ?', [newId]);
          raw.execute(
            'INSERT INTO mangas_categories (manga_id, category_id) '
            'SELECT ?, category_id FROM mangas_categories WHERE manga_id = ?',
            [newId, oldId],
          );
        }
        if (options.tracking) {
          final cols = TrackRecord.columns.skip(2).join(', ');
          raw.execute(
            'INSERT INTO manga_sync (manga_id, $cols) SELECT ?, $cols FROM manga_sync WHERE manga_id = ?',
            [newId, oldId],
          );
        }

        if (replace) raw.execute('UPDATE mangas SET favorite = 0 WHERE _id = ?', [oldId]);
        _update(
          raw,
          fresh.copyWith(
            favorite: true,
            dateAdded: replace ? old.dateAdded : (now ?? nowMillis()),
            chapterFlags: old.chapterFlags,
            viewerFlags: old.viewerFlags,
          ),
        );
      });

  /// Chapters with the same number copy read, bookmark, fetch date and history; chapters up to the highest number read
  /// are marked read.
  static void _migrateChapters(Database raw, int oldId, int newId) {
    final oldChapters = [
      for (final r in raw.select('SELECT * FROM chapters WHERE manga_id = ?', [oldId])) ChapterRecord.fromRow(r),
    ];
    var maxRead = 0.0;
    for (final c in oldChapters.where((c) => c.read)) {
      if (c.chapterNumber > maxRead) maxRead = c.chapterNumber;
    }
    final oldHistory = {
      for (final r in raw.select(
        'SELECT * FROM history WHERE history_chapter_id IN (SELECT _id FROM chapters WHERE manga_id = ?)',
        [oldId],
      ))
        (r['history_chapter_id']! as num).toInt(): HistoryRecord.fromRow(r),
    };
    final newChapters = [
      for (final r in raw.select('SELECT * FROM chapters WHERE manga_id = ?', [newId])) ChapterRecord.fromRow(r),
    ];
    for (var chapter in newChapters.where((c) => c.isRecognizedNumber)) {
      ChapterRecord? previous;
      for (final o in oldChapters) {
        if (o.isRecognizedNumber && o.chapterNumber == chapter.chapterNumber) {
          previous = o;
          break;
        }
      }
      if (previous != null) {
        chapter = chapter.copyWith(bookmark: previous.bookmark, read: previous.read, dateFetch: previous.dateFetch);
        final history = oldHistory[previous.id];
        if (history != null) {
          raw.execute(
            'INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, ?) '
            'ON CONFLICT(history_chapter_id) DO UPDATE SET '
            'history_last_read = excluded.history_last_read, history_time_read = excluded.history_time_read',
            [chapter.id, history.lastRead, history.timeRead],
          );
        }
      } else if (chapter.chapterNumber <= maxRead) {
        chapter = chapter.copyWith(read: true);
      }
      raw.execute(
        'UPDATE chapters SET read = ?, bookmark = ?, date_fetch = ? WHERE _id = ?',
        [chapter.read ? 1 : 0, chapter.bookmark ? 1 : 0, chapter.dateFetch, chapter.id],
      );
    }
  }

  /// J2K's "Clear database": deletes manga outside the library that have no reading history, with their chapters.
  /// Returns how many were deleted.
  int deleteNonLibraryManga() => db.write({'mangas', 'chapters', 'mangas_categories', 'manga_sync'}, (raw) {
        raw.execute(
          'DELETE FROM mangas WHERE favorite = 0 AND _id NOT IN ('
          'SELECT c.manga_id FROM chapters c JOIN history h ON h.history_chapter_id = c._id)',
        );
        return raw.updatedRows;
      });

  // MARK: Sources

  /// Remembers a source's name, for when its extension is missing.
  void rememberSource(int id, String name, String lang) => db.write({'sources'}, (raw) {
        raw.execute(
          'INSERT INTO sources (_id, name, lang) VALUES (?, ?, ?) '
          'ON CONFLICT(_id) DO UPDATE SET name = excluded.name, lang = excluded.lang',
          [id, name, lang],
        );
      });

  String? sourceName(int id) => db.read((raw) {
        final rows = raw.select('SELECT name FROM sources WHERE _id = ?', [id]);
        return rows.isEmpty ? null : rows.first['name'] as String;
      });

  /// Every remembered source.
  List<SourceRecord> sources() =>
      db.read((raw) => [for (final r in raw.select('SELECT * FROM sources ORDER BY name')) SourceRecord.fromRow(r)]);
}
