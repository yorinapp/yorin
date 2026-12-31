/// The novel tables: novels, chapters, reading progress and history, categories, tracks and plugin repositories.
/// Ported from iOS `Novels/AppDatabase+Novels.swift` and `NovelLibraryFilter.swift`.
library;

import 'package:sqlite3/sqlite3.dart';

import '../../../domain/novels/novel_ids.dart';
import '../novel_records.dart';
import '../off_main_read.dart';
import '../../../domain/library_pins.dart';
import '../library_pin_store.dart';
import '../records.dart';
import '../yorin_database.dart';

int _i(Object? v) => v == null ? 0 : (v as num).toInt();
double _d(Object? v) => v == null ? 0 : (v as num).toDouble();

/// A novel library entry with the counts the library shows. Mirrors iOS `LibraryNovel`.
class LibraryNovel {
  const LibraryNovel({
    required this.novel,
    required this.unread,
    required this.readCount,
    required this.totalChapters,
    required this.lastRead,
    required this.latestFetch,
    required this.categoryIds,
    required this.newChapters,
    required this.progress,
    this.pinnedAt = 0,
  });

  factory LibraryNovel.fromRow(Map<String, Object?> r) {
    final total = _i(r['total']);
    final readCount = _i(r['read_count']);
    final partial = _d(r['partial']);
    final progress = total > 0 ? ((readCount + partial) / total).clamp(0.0, 1.0) : 0.0;
    return LibraryNovel(
      novel: NovelRecord.fromRow(r),
      unread: _i(r['unread']),
      readCount: readCount,
      totalChapters: total,
      lastRead: _i(r['last_read']),
      latestFetch: _i(r['latest_fetch']),
      newChapters: _i(r['new_chapters']),
      progress: progress,
      pinnedAt: LibraryPins.pinnedAt(_i(r['pinned_at'])),
      categoryIds: [for (final s in ((r['category_ids'] as String?) ?? '').split(',')) ?int.tryParse(s)],
    );
  }

  final NovelRecord novel;

  /// When it was pinned to the top of the library, in ms; 0 = not pinned.
  final Millis pinnedAt;
  final int unread;
  final int readCount;
  final int totalChapters;

  /// When a chapter of this novel was last read, 0 if never.
  final Millis lastRead;

  /// Newest `date_fetch` among its chapters.
  final Millis latestFetch;

  /// Categories it belongs to; empty means the default category.
  final List<int> categoryIds;

  /// Unread chapters fetched after both the last read and the day it was added.
  final int newChapters;

  /// 0...1 over the chapter list: read chapters plus the progress of the one in progress.
  final double progress;

  int get id => novel.id ?? 0;
}

/// A chapter that turned up in a library update, for the Updates list.
class NovelUpdate {
  const NovelUpdate({
    required this.novel,
    required this.chapterId,
    required this.chapterName,
    required this.chapterNumber,
    required this.chapterRead,
    required this.fetched,
  });

  final NovelRecord novel;
  final int chapterId;
  final String chapterName;
  final double chapterNumber;
  final bool chapterRead;
  final Millis fetched;

  int get id => chapterId;
}

/// A Recents row: a novel with the chapter last read.
class NovelRecent {
  const NovelRecent({
    required this.novel,
    required this.chapterId,
    required this.chapterName,
    required this.chapterProgress,
    required this.chapterRead,
    required this.lastRead,
  });

  final NovelRecord novel;
  final int chapterId;
  final String chapterName;
  final double chapterProgress;
  final bool chapterRead;
  final Millis lastRead;

  int get id => novel.id ?? 0;
}

/// One reader progress write: the locator JSON, the progress inside the chapter and whether the chapter counts as
/// read now (which never clears it).
class NovelProgress {
  const NovelProgress({this.locator, required this.progress, this.markRead = false, this.readMs = 0});

  final String? locator;
  final double progress;
  final bool markRead;

  /// Reading time since the previous write, added to the history's total.
  final int readMs;
}

enum NovelLibrarySort {
  title('Title'),
  lastRead('Last read'),
  dateAdded('Date added'),
  unread('Unread chapters');

  const NovelLibrarySort(this.label);
  final String label;
}

/// What the Novels library shows: filter chips (kinds, downloaded, unread), a category, a search text and a sort.
/// Mirrors iOS `NovelLibraryFilter`.
class NovelLibraryFilter {
  const NovelLibraryFilter({
    this.kinds = const {},
    this.downloadedOnly = false,
    this.unreadOnly = false,
    this.categoryId,
    this.query = '',
    this.sort = NovelLibrarySort.title,
  });

  /// Empty means every kind.
  final Set<NovelKind> kinds;
  final bool downloadedOnly;
  final bool unreadOnly;

  /// Null: every category.
  final int? categoryId;
  final String query;
  final NovelLibrarySort sort;

  bool get isActive => kinds.isNotEmpty || downloadedOnly || unreadOnly || categoryId != null || query.isNotEmpty;

  /// [downloaded] holds the novels with a downloaded chapter; books (imported files, Gutenberg and any source
  /// [isBookSource] names) count as downloaded since they are whole on the device.
  List<LibraryNovel> apply(
    List<LibraryNovel> items, {
    required Set<int> downloaded,
    bool Function(int sourceId)? isBookSource,
  }) {
    bool book(int id) =>
        id == NovelIds.localSourceId || id == NovelIds.gutenbergSourceId || (isBookSource?.call(id) ?? false);
    final text = query.trim().toLowerCase();
    final filtered = items.where((item) {
      if (kinds.isNotEmpty && !kinds.contains(item.novel.kind)) return false;
      if (unreadOnly && item.unread == 0) return false;
      if (downloadedOnly && !downloaded.contains(item.id) && !book(item.novel.sourceId)) return false;
      if (categoryId != null && !item.categoryIds.contains(categoryId)) return false;
      if (text.isNotEmpty &&
          !item.novel.title.toLowerCase().contains(text) &&
          !(item.novel.author ?? '').toLowerCase().contains(text)) {
        return false;
      }
      return true;
    }).toList();
    int byTitle(LibraryNovel a, LibraryNovel b) => a.novel.title.toLowerCase().compareTo(b.novel.title.toLowerCase());
    int desc(int a, int b, LibraryNovel x, LibraryNovel y) => a == b ? byTitle(x, y) : b.compareTo(a);
    filtered.sort(
      (a, b) => switch (sort) {
        NovelLibrarySort.title => byTitle(a, b),
        NovelLibrarySort.lastRead => desc(a.lastRead, b.lastRead, a, b),
        NovelLibrarySort.dateAdded => desc(a.novel.dateAdded, b.novel.dateAdded, a, b),
        NovelLibrarySort.unread => desc(a.unread, b.unread, a, b),
      },
    );
    return filtered;
  }
}

class NovelRepository {
  NovelRepository(this.db);

  final YorinDatabase db;

  static const libraryTables = {'novel', 'novel_chapter', 'novel_history', 'novel_categories'};

  static NovelRecord? _fetch(Database raw, int id) {
    final rows = raw.select('SELECT * FROM novel WHERE _id = ?', [id]);
    return rows.isEmpty ? null : NovelRecord.fromRow(rows.first);
  }

  static NovelRecord? _bySource(Database raw, int sourceId, String url) {
    final rows = raw.select('SELECT * FROM novel WHERE source_id = ? AND url = ?', [sourceId, url]);
    return rows.isEmpty ? null : NovelRecord.fromRow(rows.first);
  }

  static NovelRecord _insert(Database raw, NovelRecord novel) {
    final cols = NovelRecord.columns.skip(1).toList();
    raw.execute('INSERT INTO novel (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', novel.values);
    return novel.copyWith(id: raw.lastInsertRowId);
  }

  static void _update(Database raw, NovelRecord novel) {
    final cols = NovelRecord.columns.skip(1).toList();
    raw.execute('UPDATE novel SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?', [...novel.values, novel.id]);
  }

  static void _insertChapter(Database raw, NovelChapterRecord c) {
    final cols = NovelChapterRecord.columns.skip(1).toList();
    raw.execute('INSERT INTO novel_chapter (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', c.values);
  }

  static void _updateChapter(Database raw, NovelChapterRecord c) {
    final cols = NovelChapterRecord.columns.skip(1).toList();
    raw.execute('UPDATE novel_chapter SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?', [...c.values, c.id]);
  }

  // MARK: Novels

  NovelRecord? byId(int id) => db.read((raw) => _fetch(raw, id));

  NovelRecord? bySource(int sourceId, String url) => db.read((raw) => _bySource(raw, sourceId, url));

  /// The stored novel for a source listing entry, inserting it if new. A known novel keeps its data, except a missing
  /// cover is filled in.
  NovelRecord networkToLocal(NovelRecord novel) => db.write({'novel'}, (raw) {
    final stored = _bySource(raw, novel.sourceId, novel.url);
    if (stored != null) {
      if (stored.coverUrl == null && novel.coverUrl != null) {
        final filled = stored.copyWith(coverUrl: novel.coverUrl);
        _update(raw, filled);
        return filled;
      }
      return stored;
    }
    return _insert(raw, novel);
  });

  /// Applies what a source's details call returned and marks the novel initialized.
  NovelRecord? updateDetails(int id, NovelDetails details, {Millis? now}) => db.write({'novel'}, (raw) {
    final novel = _fetch(raw, id);
    if (novel == null) return null;
    final updated = novel.copyWith(
      title: details.title,
      author: details.author,
      artist: details.artist,
      description: details.description,
      genre: details.genres?.join(', '),
      status: details.status,
      coverUrl: details.coverUrl,
      initialized: true,
      lastUpdate: now ?? nowMillis(),
    );
    _update(raw, updated);
    return updated;
  });

  /// Moves the novels saved under source [from] to [to], with their folder sync stamps; a source changed its id (Android
  /// `NovelRepository.moveSource`). Where both ids have the same novel, the one with nothing of the user's is deleted;
  /// if both have, the old one stays.
  void moveSource(int from, int to) {
    if (db.read((raw) => raw.select('SELECT 1 FROM novel WHERE source_id = ? LIMIT 1', [from])).isEmpty) return;
    db.write(libraryTables, (raw) {
      // Not the user's changes: nothing is stamped for sync, the existing stamps move with their novels.
      raw.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
      for (final row in raw.select('SELECT * FROM novel WHERE source_id = ?', [from])) {
        final novel = NovelRecord.fromRow(row);
        final other = _bySource(raw, to, novel.url);
        if (other != null) {
          final empty = [other.id!, novel.id!].where((id) => !_hasUserData(raw, id)).firstOrNull;
          if (empty == null) continue;
          raw.execute('DELETE FROM novel WHERE _id = ?', [empty]);
          if (empty == novel.id) continue;
        }
        raw.execute('UPDATE novel SET source_id = ? WHERE _id = ?', [to, novel.id]);
        // Keys start `source_id\nurl`: the novel's stamps, its chapters' and its tracks'.
        final oldKey = '$from\n${novel.url}';
        raw.execute(
          'UPDATE OR REPLACE novel_sync_changes SET key = ? || substr(key, instr(key, char(10))) '
          "WHERE entity != 'category' AND (key = ? OR instr(key, ? || char(10)) = 1)",
          ['$to', oldKey, oldKey],
        );
        raw.execute(
          'UPDATE OR REPLACE novel_sync_position_devices SET key = ? || substr(key, instr(key, char(10))) '
          'WHERE key = ? OR instr(key, ? || char(10)) = 1',
          ['$to', oldKey, oldKey],
        );
      }
      raw.execute('UPDATE sync_flags SET suppress = 0 WHERE id = 1');
    });
  }

  /// Whether deleting the novel would lose something of the user's.
  static bool _hasUserData(Database raw, int id) => raw.select('''
        SELECT 1 FROM novel n WHERE n._id = ? AND (n.favorite = 1 OR n.file_path IS NOT NULL OR EXISTS (
          SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id AND (
            c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0
            OR EXISTS (SELECT 1 FROM novel_history h WHERE h.chapter_id = c._id))))
      ''', [id]).isNotEmpty;

  NovelRecord save(NovelRecord novel) => db.write({'novel'}, (raw) {
    if (novel.id == null) return _insert(raw, novel);
    _update(raw, novel);
    return novel;
  });

  /// Adds to or removes from the library. Adding stamps `date_added`; removing clears categories.
  void setFavorite(int novelId, bool favorite, {List<int> categories = const [], Millis? now}) =>
      db.write({'novel', 'novel_categories'}, (raw) {
        final novel = _fetch(raw, novelId);
        if (novel == null) return;
        _update(raw, novel.copyWith(favorite: favorite, dateAdded: favorite ? (now ?? nowMillis()) : null));
        raw.execute('DELETE FROM novel_categories WHERE novel_id = ?', [novelId]);
        if (favorite) {
          for (final c in categories.toSet()) {
            raw.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)', [novelId, c]);
          }
        }
      });

  /// The library ([kinds] null = every kind), with chapter counts and progress, by title.
  List<LibraryNovel> library({Set<NovelKind>? kinds}) => db.read((raw) {
    final args = <Object?>[];
    var kindFilter = '';
    if (kinds != null) {
      final values = [for (final k in kinds) k.code]..sort();
      args.addAll(values);
      kindFilter = ' AND n.kind IN (${questionMarks(values.length)})';
    }
    return [
      for (final r in raw.select('''
            SELECT n.*,
                (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 0) AS unread,
                (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 1) AS read_count,
                (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id) AS total,
                (SELECT COALESCE(SUM(c.progress), 0) FROM novel_chapter c
                    WHERE c.novel_id = n._id AND c.read = 0) AS partial,
                (SELECT MAX(h.last_read) FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id
                    WHERE c.novel_id = n._id) AS last_read,
                (SELECT MAX(c.date_fetch) FROM novel_chapter c WHERE c.novel_id = n._id) AS latest_fetch,
                (SELECT GROUP_CONCAT(k.category_id) FROM novel_categories k WHERE k.novel_id = n._id) AS category_ids,
                (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 0 AND c.date_fetch > 0
                    AND c.date_fetch > MAX(n.date_added, COALESCE((SELECT MAX(h.last_read) FROM novel_history h
                        JOIN novel_chapter x ON x._id = h.chapter_id WHERE x.novel_id = n._id), 0))
                ) AS new_chapters
            FROM novel n WHERE n.favorite = 1$kindFilter
            ORDER BY n.title COLLATE NOCASE
          ''', args))
        LibraryNovel.fromRow(r),
    ];
  });

  /// Library novels and books added since [since] (ms), newest first: the "Recently added" row.
  List<NovelRecord> recentlyAddedNovels({required Millis since, int limit = 20}) => db.read(
    (raw) => [
      for (final r in raw.select(
        'SELECT * FROM novel WHERE favorite = 1 AND date_added > 0 AND date_added >= ? '
        'ORDER BY date_added DESC, _id DESC LIMIT ?',
        [since, limit],
      ))
        NovelRecord.fromRow(r),
    ],
  );

  /// Pins (at [at], default now; the sync clock when signed in) or unpins library titles.
  void setPinned(Iterable<int> ids, bool pinned, {Millis? at}) => db.write({
    'novel',
  }, (raw) => LibraryPinStore.setPinned(raw, LibraryPinKind.novel, ids, pinned, at ?? nowMillis()));

  /// The query runs on a background isolate ([watchOffMainIsolate]), as the manga library's does: with a big library
  /// its counts over every episode or chapter stalled the UI isolate, which on Android is the main thread, after every
  /// write (an account sync applying page after page).
  Stream<List<LibraryNovel>> watchLibrary({Set<NovelKind>? kinds}) =>
      watchOffMainIsolate(db, libraryTables, kinds, _readLibrary);

  /// Replaces the given providers' ids; providers not named are kept.
  void setExternalIds(int novelId, Map<String, String> ids) => db.write({'novel_external_id'}, (raw) {
    for (final e in ids.entries) {
      raw.execute('INSERT OR REPLACE INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)', [
        novelId,
        e.key,
        e.value,
      ]);
    }
  });

  Map<String, String> externalIds(int novelId) => db.read((raw) {
    final result = <String, String>{};
    for (final r in raw.select('SELECT provider, value FROM novel_external_id WHERE novel_id = ?', [novelId])) {
      result.putIfAbsent(r['provider']! as String, () => r['value']! as String);
    }
    return result;
  });

  // MARK: Chapters

  /// Chapters in source order (the source's first item first).
  List<NovelChapterRecord> chaptersOf(int novelId) => db.read(
    (raw) => [
      for (final r in raw.select('SELECT * FROM novel_chapter WHERE novel_id = ? ORDER BY source_order', [novelId]))
        NovelChapterRecord.fromRow(r),
    ],
  );

  Stream<List<NovelChapterRecord>> watchChaptersOf(int novelId) =>
      db.watch({'novel_chapter'}, () => chaptersOf(novelId));

  NovelChapterRecord? chapter(int id) => db.read((raw) {
    final rows = raw.select('SELECT * FROM novel_chapter WHERE _id = ?', [id]);
    return rows.isEmpty ? null : NovelChapterRecord.fromRow(rows.first);
  });

  /// Stores the chapter list a source returned, in its order. New chapters get `date_fetch` = [now]; known ones (same
  /// url) keep their read state and locator and take the source's details; chapters the source dropped are removed
  /// unless they carry state or history. The first sync of a novel is never "new": its chapters get `date_fetch` = 0.
  ///
  /// Returns how many chapters were new (0 on a first sync).
  int syncChapters(List<NovelChapterRecord> list, int novelId, {Millis? now}) => db.write({'novel_chapter'}, (raw) {
    final at = now ?? nowMillis();
    final stored = [
      for (final r in raw.select('SELECT * FROM novel_chapter WHERE novel_id = ?', [novelId]))
        NovelChapterRecord.fromRow(r),
    ];
    final byUrl = <String, NovelChapterRecord>{};
    for (final c in stored) {
      byUrl.putIfAbsent(c.url, () => c);
    }
    final firstSync = stored.isEmpty;
    var added = 0;
    for (var order = 0; order < list.length; order++) {
      final incoming = list[order];
      final known = byUrl.remove(incoming.url);
      if (known != null) {
        _updateChapter(
          raw,
          known.copyWith(
            name: incoming.name,
            number: incoming.number,
            volume: incoming.volume,
            sourceOrder: order,
            dateUpload: incoming.dateUpload,
          ),
        );
      } else {
        _insertChapter(raw, incoming.copyWith(novelId: novelId, sourceOrder: order, dateFetch: firstSync ? 0 : at));
        if (!firstSync) added += 1;
      }
    }
    final withHistory = {
      for (final r in raw.select(
        '''
            SELECT h.chapter_id FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id
            WHERE c.novel_id = ?
          ''',
        [novelId],
      ))
        _i(r['chapter_id']),
    };
    for (final gone in byUrl.values) {
      final id = gone.id;
      if (gone.hasState || id == null || withHistory.contains(id)) continue;
      raw.execute('DELETE FROM novel_chapter WHERE _id = ?', [id]);
    }
    return added;
  });

  /// Marks chapters read or unread. Unread also clears the locator and progress, so it starts over.
  void setRead(List<int> chapterIds, bool read) {
    if (chapterIds.isEmpty) return;
    db.write({'novel_chapter'}, (raw) {
      final reset = read ? '' : ', locator = NULL, progress = 0';
      raw.execute('UPDATE novel_chapter SET read = ?$reset WHERE _id IN (${questionMarks(chapterIds.length)})', [
        read ? 1 : 0,
        ...chapterIds,
      ]);
    });
  }

  void setBookmark(List<int> chapterIds, bool bookmark) {
    if (chapterIds.isEmpty) return;
    db.write({'novel_chapter'}, (raw) {
      raw.execute('UPDATE novel_chapter SET bookmark = ? WHERE _id IN (${questionMarks(chapterIds.length)})', [
        bookmark ? 1 : 0,
        ...chapterIds,
      ]);
    });
  }

  /// One progress write from the reader: locator and progress, the read mark (which never clears it), `last_read` and
  /// history. Incognito callers skip this entirely.
  void saveProgress(int chapterId, NovelProgress progress, {Millis? at}) =>
      db.write({'novel_chapter', 'novel_history'}, (raw) {
        final rows = raw.select('SELECT * FROM novel_chapter WHERE _id = ?', [chapterId]);
        if (rows.isEmpty) return;
        final time = at ?? nowMillis();
        final chapter = NovelChapterRecord.fromRow(rows.first);
        _updateChapter(
          raw,
          chapter.copyWith(
            locator: progress.locator,
            clearLocator: progress.locator == null,
            progress: progress.progress.clamp(0.0, 1.0),
            read: chapter.read || progress.markRead,
            lastRead: chapter.lastRead > time ? chapter.lastRead : time,
          ),
        );
        raw.execute(
          '''
          INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?)
          ON CONFLICT(chapter_id) DO UPDATE SET
              last_read = MAX(last_read, excluded.last_read),
              read_duration_ms = read_duration_ms + excluded.read_duration_ms
        ''',
          [chapterId, time, progress.readMs < 0 ? 0 : progress.readMs],
        );
      });

  /// Flags chapters as saved on this device (the file itself is the app's to write).
  void setDownloaded(List<int> chapterIds, bool downloaded) {
    if (chapterIds.isEmpty) return;
    db.write({'novel_chapter'}, (raw) {
      raw.execute('UPDATE novel_chapter SET downloaded = ? WHERE _id IN (${questionMarks(chapterIds.length)})', [
        downloaded ? 1 : 0,
        ...chapterIds,
      ]);
    });
  }

  /// The novels that have at least one downloaded chapter.
  Set<int> idsWithDownloads() => db.read(
    (raw) => {
      for (final r in raw.select('SELECT DISTINCT novel_id FROM novel_chapter WHERE downloaded = 1')) _i(r['novel_id']),
    },
  );

  static final _novelColumns = aliasedColumns('n', NovelRecord.columns, 'n_');

  /// The newest read chapters, one per novel, for Recents.
  List<NovelRecent> recents({int limit = 100}) => db.read(
    (raw) => [
      for (final r in raw.select(
        '''
          SELECT $_novelColumns, c._id AS chapter_id, c.name AS chapter_name, c.progress AS chapter_progress,
              c.read AS chapter_read, h.last_read AS history_last_read
          FROM novel_history h
          JOIN novel_chapter c ON c._id = h.chapter_id
          JOIN novel n ON n._id = c.novel_id
          WHERE h.last_read = (
              SELECT MAX(h2.last_read) FROM novel_history h2 JOIN novel_chapter c2 ON c2._id = h2.chapter_id
              WHERE c2.novel_id = n._id)
          GROUP BY n._id
          ORDER BY h.last_read DESC
          LIMIT ?
        ''',
        [limit],
      ))
        NovelRecent(
          novel: NovelRecord.fromRow(r, 'n_'),
          chapterId: _i(r['chapter_id']),
          chapterName: r['chapter_name']! as String,
          chapterProgress: _d(r['chapter_progress']),
          chapterRead: _i(r['chapter_read']) != 0,
          lastRead: _i(r['history_last_read']),
        ),
    ],
  );

  Stream<List<NovelRecent>> watchRecents({int limit = 100}) =>
      db.watch({'novel', 'novel_chapter', 'novel_history'}, () => recents(limit: limit));

  /// Chapters that library updates found in library novels, newest first. Chapters present at a novel's first fetch
  /// have no fetch date and never appear.
  List<NovelUpdate> updates({Millis since = 0, int limit = 200}) => db.read(
    (raw) => [
      for (final r in raw.select(
        '''
          SELECT $_novelColumns, c._id AS chapter_id, c.name AS chapter_name, c.number AS chapter_number,
              c.read AS chapter_read, c.date_fetch AS chapter_fetched
          FROM novel_chapter c JOIN novel n ON n._id = c.novel_id
          WHERE n.favorite = 1 AND c.date_fetch > ?
          ORDER BY c.date_fetch DESC, c.source_order DESC
          LIMIT ?
        ''',
        [since, limit],
      ))
        NovelUpdate(
          novel: NovelRecord.fromRow(r, 'n_'),
          chapterId: _i(r['chapter_id']),
          chapterName: r['chapter_name']! as String,
          chapterNumber: _d(r['chapter_number']),
          chapterRead: _i(r['chapter_read']) != 0,
          fetched: _i(r['chapter_fetched']),
        ),
    ],
  );

  /// Clears the reading history of one novel (read marks stay).
  void removeHistory(int novelId) => db.write({'novel_history'}, (raw) {
    raw.execute('DELETE FROM novel_history WHERE chapter_id IN (SELECT _id FROM novel_chapter WHERE novel_id = ?)', [
      novelId,
    ]);
  });

  // MARK: Categories

  List<NovelCategoryRecord> categories() => db.read(
    (raw) => [for (final r in raw.select('SELECT * FROM novel_category ORDER BY sort')) NovelCategoryRecord.fromRow(r)],
  );

  Stream<List<NovelCategoryRecord>> watchCategories() => db.watch({'novel_category'}, categories);

  NovelCategoryRecord createCategory(String name) => db.write({'novel_category'}, (raw) {
    final last = (raw.select('SELECT MAX(sort) AS m FROM novel_category').first['m'] as num?)?.toInt() ?? -1;
    final uuid = newSyncUuid();
    raw.execute('INSERT INTO novel_category (name, sort, flags, sync_uuid) VALUES (?, ?, 0, ?)', [
      name,
      last + 1,
      uuid,
    ]);
    return NovelCategoryRecord(id: raw.lastInsertRowId, name: name, order: last + 1, syncUuid: uuid);
  });

  void renameCategory(int id, String name) => db.write({
    'novel_category',
  }, (raw) => raw.execute('UPDATE novel_category SET name = ? WHERE _id = ?', [name, id]));

  void deleteCategory(int id) => db.write({
    'novel_category',
    'novel_categories',
  }, (raw) => raw.execute('DELETE FROM novel_category WHERE _id = ?', [id]));

  /// Sets the order of all categories to the given id order.
  void reorderCategories(List<int> ids) => db.write({'novel_category'}, (raw) {
    for (var i = 0; i < ids.length; i++) {
      raw.execute('UPDATE novel_category SET sort = ? WHERE _id = ?', [i, ids[i]]);
    }
  });

  /// Replaces a novel's categories.
  void setCategories(int novelId, List<int> categoryIds) => db.write({'novel_categories'}, (raw) {
    raw.execute('DELETE FROM novel_categories WHERE novel_id = ?', [novelId]);
    for (final c in categoryIds.toSet()) {
      raw.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)', [novelId, c]);
    }
  });

  List<int> categoryIdsOf(int novelId) => db.read(
    (raw) => [
      for (final r in raw.select('SELECT category_id FROM novel_categories WHERE novel_id = ? ORDER BY category_id', [
        novelId,
      ]))
        _i(r['category_id']),
    ],
  );

  // MARK: Tracks

  List<NovelTrackRecord> tracksOf(int novelId) => db.read(
    (raw) => [
      for (final r in raw.select('SELECT * FROM novel_track WHERE novel_id = ? ORDER BY tracker_id', [novelId]))
        NovelTrackRecord.fromRow(r),
    ],
  );

  /// Inserts or replaces the novel's record for that tracker (one per tracker).
  NovelTrackRecord saveTrack(NovelTrackRecord track) => db.write({'novel_track'}, (raw) {
    final cols = NovelTrackRecord.columns.skip(1).toList();
    raw.execute('INSERT INTO novel_track (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', track.values);
    return NovelTrackRecord.fromRow(raw.select('SELECT * FROM novel_track WHERE _id = ?', [raw.lastInsertRowId]).first);
  });

  void deleteTrack(int novelId, int trackerId) => db.write({
    'novel_track',
  }, (raw) => raw.execute('DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?', [novelId, trackerId]));

  // MARK: Plugin repositories

  List<NovelSourceRepoRecord> sourceRepos() => db.read(
    (raw) => [
      for (final r in raw.select('SELECT * FROM novel_source_repo ORDER BY position, added_at'))
        NovelSourceRepoRecord.fromRow(r),
    ],
  );

  /// Adds a repository, or updates the name and kind of the one with the same url (keeping its position).
  NovelSourceRepoRecord saveSourceRepo(NovelSourceRepoRecord repo) => db.write({'novel_source_repo'}, (raw) {
    final existing = raw.select('SELECT * FROM novel_source_repo WHERE url = ?', [repo.url]);
    if (existing.isNotEmpty) {
      final stored = NovelSourceRepoRecord.fromRow(existing.first);
      raw.execute('UPDATE novel_source_repo SET name = ?, kind = ? WHERE _id = ?', [repo.name, repo.kind, stored.id]);
      return NovelSourceRepoRecord(
        id: stored.id,
        url: stored.url,
        name: repo.name,
        kind: repo.kind,
        addedAt: stored.addedAt,
        position: stored.position,
      );
    }
    final position =
        ((raw.select('SELECT MAX(position) AS m FROM novel_source_repo').first['m'] as num?)?.toInt() ?? -1) + 1;
    raw.execute('INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES (?, ?, ?, ?, ?)', [
      repo.url,
      repo.name,
      repo.kind,
      repo.addedAt,
      position,
    ]);
    return NovelSourceRepoRecord(
      id: raw.lastInsertRowId,
      url: repo.url,
      name: repo.name,
      kind: repo.kind,
      addedAt: repo.addedAt,
      position: position,
    );
  });

  void removeSourceRepo(String url) =>
      db.write({'novel_source_repo'}, (raw) => raw.execute('DELETE FROM novel_source_repo WHERE url = ?', [url]));

  /// Sets the order of all repositories to the given url order.
  void reorderSourceRepos(List<String> urls) => db.write({'novel_source_repo'}, (raw) {
    for (var i = 0; i < urls.length; i++) {
      raw.execute('UPDATE novel_source_repo SET position = ? WHERE url = ?', [i, urls[i]]);
    }
  });
}

List<LibraryNovel> _readLibrary(YorinDatabase db, Set<NovelKind>? kinds) => NovelRepository(db).library(kinds: kinds);
