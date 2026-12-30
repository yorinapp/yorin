/// This device's side of manga folder sync on the app database (iOS `SyncLocalState.swift`, `SyncApply.swift`,
/// `SyncPosition.swift`): its snapshot, read with the `sync_changes` times the schema's triggers keep, and the merged
/// snapshot written back with the other devices' times (`sync_flags.suppress` on, so nothing is stamped "now").
/// No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart' show Database, Row;

import '../../../db/scanlator_filter.dart';
import 'sync_merge.dart';
import 'sync_model.dart';

/// What applying other devices' changes did here.
class SyncApplyReport {
  int mangaAdded = 0;
  int mangaChanged = 0;
  int chaptersChanged = 0;
  int categoriesChanged = 0;
  int tracksChanged = 0;

  int get total => mangaAdded + mangaChanged + chaptersChanged + categoriesChanged + tracksChanged;
}

class SyncOutcome {
  SyncOutcome(this.report, this.snapshot);

  final SyncApplyReport report;

  /// This device's state after the merge, to publish to the others.
  final SyncSnapshot snapshot;
}

/// `sync_changes`, by entity, key and field.
class _Stamps {
  final entries = <String, Map<String, Map<String, Millis>>>{};

  Millis at(String entity, String key, String field) => entries[entity]?[key]?[field] ?? 0;

  static _Stamps read(Database db) {
    final stamps = _Stamps();
    for (final r in db.select('SELECT entity, key, field, updated_at FROM sync_changes')) {
      ((stamps.entries[r['entity'] as String] ??= {})[r['key'] as String] ??= {})[r['field'] as String] =
          (r['updated_at'] as num).toInt();
    }
    return stamps;
  }
}

class _Entry {
  _Entry(this.device, this.updatedAt);
  final SyncPositionDevice? device;
  final Millis updatedAt;
}

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

/// The device behind a chapter's position stamped at [stamp]: another device's when the recorded entry is for that
/// same change, else this device ([local]).
SyncPositionDevice? _positionDevice(_Entry? entry, Millis stamp, SyncPositionDevice? local) {
  if (stamp <= 0) return null;
  if (entry != null && entry.updatedAt == stamp) return entry.device;
  return local;
}

/// This device's side of a sync: its snapshot, and where each synced thing lives in the database.
class SyncLocalState {
  SyncLocalState._(this.device);

  final SyncPositionDevice? device;
  final snapshot = SyncSnapshot();
  final mangaIds = <SyncMangaKey, int>{};
  final categoryIds = <String, int>{};
  // ignore: library_private_types_in_public_api
  late final _Stamps stamps;
  final _positions = <String, _Entry>{};

  static SyncLocalState read(Database db, {SyncPositionDevice? device}) {
    final state = SyncLocalState._(device);
    state.stamps = _Stamps.read(db);
    for (final r in db.select('SELECT key, device_id, device_name, updated_at FROM sync_position_devices')) {
      final id = r['device_id'] as String;
      state._positions[r['key'] as String] = _Entry(
        id.isEmpty ? null : SyncPositionDevice(id, r['device_name'] as String),
        _i(r['updated_at']),
      );
    }
    state.snapshot.categories = state._readCategories(db);
    state.snapshot.manga = state._readManga(db);
    return state;
  }

  List<SyncCategory> _readCategories(Database db) {
    final categories = <SyncCategory>[];
    for (final r in db.select(
      'SELECT _id, name, sort, flags, manga_order, sync_uuid FROM categories WHERE sync_uuid IS NOT NULL',
    )) {
      final id = r['sync_uuid'] as String;
      categoryIds[id] = _i(r['_id']);
      categories.add(
        SyncCategory(
          id: id,
          name: Stamped(r['name'] as String, stamps.at('category', id, 'name')),
          order: Stamped(_i(r['sort']), stamps.at('category', id, 'order')),
          flags: Stamped(_i(r['flags']), stamps.at('category', id, 'flags')),
          sort: Stamped(SyncCategory.syncedSort((r['manga_order'] as String?) ?? ''), stamps.at('category', id, 'sort')),
          deleted: Stamped(false, stamps.at('category', id, 'deleted')),
        ),
      );
    }
    for (final e in (stamps.entries['category'] ?? const {}).entries) {
      if (categoryIds.containsKey(e.key)) continue;
      final deleted = e.value['deleted'];
      if (deleted == null) continue;
      categories.add(SyncCategory(id: e.key, name: const Stamped(''), deleted: Stamped(true, deleted)));
    }
    return categories..sort((a, b) => a.id.compareTo(b.id));
  }

  List<SyncManga> _readManga(Database db) {
    final rows = db.select('''
      SELECT m._id, m.source, m.url, m.title, m.author, m.artist, m.genre, m.status, m.thumbnail_url,
        m.favorite, m.date_added, m.viewer, m.chapter_flags, m.filtered_scanlators,
        s.name AS source_name
      FROM mangas m LEFT JOIN sources s ON s._id = m.source
      WHERE m.favorite = 1
        OR EXISTS (SELECT 1 FROM chapters c JOIN history h ON h.history_chapter_id = c._id WHERE c.manga_id = m._id)
        OR (m.source || char(10) || m.url) IN (SELECT key FROM sync_changes WHERE entity = 'manga')
    ''');
    final custom = <int, Row>{};
    for (final r in db.select('SELECT * FROM manga_custom_info')) {
      custom.putIfAbsent(_i(r['manga_id']), () => r);
    }
    final memberships = <int, List<String>>{};
    for (final r in db.select('''
      SELECT mc.manga_id, c.sync_uuid FROM mangas_categories mc JOIN categories c ON c._id = mc.category_id
      WHERE c.sync_uuid IS NOT NULL
    ''')) {
      (memberships[_i(r['manga_id'])] ??= []).add(r['sync_uuid'] as String);
    }
    final tracks = <int, List<Row>>{};
    for (final r in db.select('SELECT * FROM manga_sync')) {
      (tracks[_i(r['manga_id'])] ??= []).add(r);
    }
    final chapters = _readChapters(db);
    final tombstones = _trackTombstones();

    final manga = <SyncManga>[];
    for (final row in rows) {
      final id = _i(row['_id']);
      final info = custom[id];
      final entry = _entry(row, info);
      mangaIds[entry.key] = id;
      final stored = entry.key.stored;
      entry
        ..categories = Stamped(
          (memberships[id] ?? const <String>[]).toList()..sort(),
          stamps.at('manga', stored, 'categories'),
        )
        ..customInfo = Stamped(info == null ? null : _customInfo(info), stamps.at('manga', stored, 'custom'))
        ..tracks = _tracks(tracks[id] ?? const [], tombstones[stored] ?? const {}, stored)
        ..chapters = chapters[id] ?? [];
      manga.add(entry);
    }
    return manga..sort((a, b) => a.key.compareTo(b.key));
  }

  /// A manga's details and its own settings. The details are the source's: edits travel separately, as `customInfo`.
  SyncManga _entry(Row row, Row? info) {
    final key = SyncMangaKey(_i(row['source']), row['url'] as String);
    final stored = key.stored;
    final entry = SyncManga(key);
    if (info != null) {
      entry
        ..title = info['source_title'] as String
        ..author = info['source_author'] as String?
        ..artist = info['source_artist'] as String?
        ..genre = info['source_genre'] as String?
        ..status = _i(info['source_status']);
    } else {
      entry
        ..title = row['title'] as String
        ..author = row['author'] as String?
        ..artist = row['artist'] as String?
        ..genre = row['genre'] as String?
        ..status = _i(row['status']);
    }
    entry
      ..thumbnailUrl = row['thumbnail_url'] as String?
      ..sourceName = row['source_name'] as String?
      ..library = Stamped(
        SyncLibraryState(_i(row['favorite']) != 0, _i(row['date_added'])),
        stamps.at('manga', stored, 'favorite'),
      )
      ..viewerFlags = Stamped(_i(row['viewer']), stamps.at('manga', stored, 'viewer'))
      ..chapterFlags = Stamped(_i(row['chapter_flags']), stamps.at('manga', stored, 'chapterFlags'))
      ..excludedScanlators = Stamped(
        ScanlatorFilter.decode(row['filtered_scanlators'] as String?).toList()..sort(),
        stamps.at('manga', stored, 'scanlators'),
      );
    return entry;
  }

  static SyncCustomInfo _customInfo(Row info) => SyncCustomInfo(
    title: info['title'] as String?,
    author: info['author'] as String?,
    artist: info['artist'] as String?,
    description: info['description'] as String?,
    genre: info['genre'] as String?,
    status: (info['status'] as num?)?.toInt(),
  );

  List<SyncTrack> _tracks(List<Row> records, Map<int, Millis> removed, String key) {
    final tracks = [for (final r in records) _track(r, key)];
    final present = {for (final t in tracks) t.syncId};
    removed.forEach((syncId, deleted) {
      if (present.contains(syncId)) return;
      tracks.add(
        SyncTrack(
          syncId: syncId,
          link: const Stamped(SyncTrackLink(mediaId: 0, title: '')),
          deleted: Stamped(true, deleted),
        ),
      );
    });
    return tracks..sort((a, b) => a.syncId.compareTo(b.syncId));
  }

  SyncTrack _track(Row r, String key) {
    final syncId = _i(r['sync_id']);
    final stored = '$key\n$syncId';
    return SyncTrack(
      syncId: syncId,
      link: Stamped(
        SyncTrackLink(
          mediaId: _i(r['remote_id']),
          libraryId: (r['library_id'] as num?)?.toInt(),
          title: (r['title'] as String?) ?? '',
          url: (r['remote_url'] as String?) ?? '',
          totalChapters: _i(r['total_chapters']),
          isPrivate: _i(r['private']) != 0,
        ),
        stamps.at('track', stored, 'link'),
      ),
      status: Stamped(_i(r['status']), stamps.at('track', stored, 'status')),
      score: Stamped((r['score'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'score')),
      progress: Stamped((r['last_chapter_read'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'progress')),
      deleted: Stamped(false, stamps.at('track', stored, 'deleted')),
    );
  }

  /// Tracker entries removed here, by manga key and tracker.
  Map<String, Map<int, Millis>> _trackTombstones() {
    final result = <String, Map<int, Millis>>{};
    for (final e in (stamps.entries['track'] ?? const {}).entries) {
      final deleted = e.value['deleted'];
      final split = e.key.lastIndexOf('\n');
      if (deleted == null || split < 0) continue;
      final syncId = int.tryParse(e.key.substring(split + 1));
      if (syncId == null) continue;
      (result[e.key.substring(0, split)] ??= {})[syncId] = deleted;
    }
    return result;
  }

  /// A chapter's fetch time if it arrived as an update (after the manga was added), the only kind Recents shows.
  static Millis? updateFetchTime({required Millis fetched, required Millis added}) => fetched > added ? fetched : null;

  /// Chapters with any state worth syncing: read, bookmarked, started, in history, or changed.
  Map<int, List<SyncChapter>> _readChapters(Database db) {
    final rows = db.select('''
      SELECT c.manga_id, c.url, c.name, c.chapter_number, c.scanlator, c.date_upload, c.source_order,
        c.date_fetch, m.date_added,
        c.read, c.bookmark, c.last_page_read, m.source, m.url AS manga_url,
        h.history_last_read, h.history_time_read
      FROM chapters c
      JOIN mangas m ON m._id = c.manga_id
      LEFT JOIN history h ON h.history_chapter_id = c._id
      WHERE c.read = 1 OR c.bookmark = 1 OR c.last_page_read > 0 OR h.history_id IS NOT NULL
        OR EXISTS (SELECT 1 FROM sync_changes s WHERE s.entity = 'chapter'
          AND s.key = m.source || char(10) || m.url || char(10) || c.url)
    ''');
    final result = <int, List<SyncChapter>>{};
    for (final r in rows) {
      final url = r['url'] as String;
      final key = '${_i(r['source'])}\n${r['manga_url']}\n$url';
      final chapter = SyncChapter(url)
        ..info = SyncChapterInfo(
          name: r['name'] as String,
          number: (r['chapter_number'] as num?)?.toDouble() ?? -1,
          scanlator: r['scanlator'] as String?,
          dateUpload: _i(r['date_upload']),
          sourceOrder: _i(r['source_order']),
          dateFetch: updateFetchTime(fetched: _i(r['date_fetch']), added: _i(r['date_added'])),
        )
        ..read = Stamped(_i(r['read']) != 0, stamps.at('chapter', key, 'read'))
        ..bookmark = Stamped(_i(r['bookmark']) != 0, stamps.at('chapter', key, 'bookmark'));
      chapter.lastPageRead = Stamped(_i(r['last_page_read']), stamps.at('chapter', key, 'lastPage'));
      chapter
        ..lastPageDevice = _positionDevice(_positions[key], chapter.lastPageRead.at, device)
        ..lastRead = _i(r['history_last_read'])
        ..timeRead = _i(r['history_time_read'])
        ..historyCleared = stamps.at('chapter', key, 'historyCleared');
      (result[_i(r['manga_id'])] ??= []).add(chapter);
    }
    for (final list in result.values) {
      list.sort((a, b) => a.url.compareTo(b.url));
    }
    return result;
  }
}

/// This device's state, as it would be published.
SyncSnapshot syncSnapshot(Database db, {SyncPositionDevice? device}) => SyncLocalState.read(db, device: device).snapshot;

/// Merges other devices' snapshots into the database (call inside one transaction) and returns the merged state to
/// publish. Applying the same snapshots again changes nothing.
SyncOutcome applySync(Database db, List<SyncSnapshot> remotes, {SyncPositionDevice? device}) {
  final local = SyncLocalState.read(db, device: device);
  final merged = SyncMerge.merge([local.snapshot, ...remotes]);
  db.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
  final applier = _SyncApplier(db, local);
  try {
    applier.apply(merged);
  } finally {
    db.execute('UPDATE sync_flags SET suppress = 0 WHERE id = 1');
  }
  return SyncOutcome(applier.report, SyncLocalState.read(db, device: device).snapshot);
}

/// Writes a merge result into the database where it differs, with the merged times as the change times.
class _SyncApplier {
  _SyncApplier(this.db, this.local);

  final Database db;
  final SyncLocalState local;
  final report = SyncApplyReport();

  void apply(SyncMergeResult result) {
    _applyAliases(result.categoryAliases);
    for (final category in result.snapshot.categories) {
      _applyCategory(category);
    }
    final localManga = <SyncMangaKey, SyncManga>{};
    for (final m in local.snapshot.manga) {
      localManga.putIfAbsent(m.key, () => m);
    }
    for (final manga in result.snapshot.manga) {
      _applyManga(manga, localManga[manga.key]);
    }
  }

  void _stamp(Millis time, String entity, String key, String field) {
    if (time <= 0 || time <= local.stamps.at(entity, key, field)) return;
    db.execute('''
      INSERT INTO sync_changes(entity, key, field, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)
    ''', [entity, key, field, time]);
  }

  // Categories.

  void _applyAliases(Map<String, String> aliases) {
    for (final alias in (aliases.keys.toList()..sort())) {
      final canonical = aliases[alias]!;
      final id = local.categoryIds[alias];
      if (id == null || local.categoryIds[canonical] != null) continue;
      db.execute('UPDATE categories SET sync_uuid = ? WHERE _id = ?', [canonical, id]);
      db.execute("DELETE FROM sync_changes WHERE entity = 'category' AND key = ?", [canonical]);
      db.execute("UPDATE sync_changes SET key = ? WHERE entity = 'category' AND key = ?", [canonical, alias]);
      local.categoryIds[canonical] = id;
      local.categoryIds.remove(alias);
    }
  }

  void _applyCategory(SyncCategory category) {
    final id = category.id;
    if (category.deleted.value) {
      final rowId = local.categoryIds[id];
      if (rowId != null) {
        db.execute('DELETE FROM categories WHERE _id = ?', [rowId]);
        local.categoryIds.remove(id);
        report.categoriesChanged++;
      }
      _stamp(category.deleted.at, 'category', id, 'deleted');
      return;
    }
    final rowId = local.categoryIds[id];
    if (rowId != null) {
      final row = db.select('SELECT name, sort, flags, manga_order FROM categories WHERE _id = ?', [rowId]).firstOrNull;
      final mangaOrder = (row?['manga_order'] as String?) ?? '';
      // A manual order stays unless another device picked a sort since.
      final sortChanged = SyncCategory.syncedSort(mangaOrder) != category.sort.value;
      if (row?['name'] != category.name.value ||
          _i(row?['sort']) != category.order.value ||
          _i(row?['flags']) != category.flags.value ||
          sortChanged) {
        db.execute('UPDATE categories SET name = ?, sort = ?, flags = ?, manga_order = ? WHERE _id = ?', [
          category.name.value,
          category.order.value,
          category.flags.value,
          sortChanged ? category.sort.value : mangaOrder,
          rowId,
        ]);
        report.categoriesChanged++;
      }
    } else {
      db.execute('INSERT INTO categories (name, sort, flags, manga_order, sync_uuid) VALUES (?, ?, ?, ?, ?)', [
        category.name.value,
        category.order.value,
        category.flags.value,
        category.sort.value,
        id,
      ]);
      local.categoryIds[id] = db.lastInsertRowId;
      report.categoriesChanged++;
    }
    _stamp(category.name.at, 'category', id, 'name');
    _stamp(category.order.at, 'category', id, 'order');
    _stamp(category.flags.at, 'category', id, 'flags');
    _stamp(category.sort.at, 'category', id, 'sort');
    _stamp(category.deleted.at, 'category', id, 'deleted');
  }

  // Manga.

  void _applyManga(SyncManga manga, SyncManga? entry) {
    final key = manga.key.stored;
    final found = _localId(manga);
    if (found == null) return;
    final (mangaId, everything) = found;
    if (!everything) {
      _applyChapters(manga.chapters, mangaId, key);
      return;
    }
    var changed = false;
    final library = manga.library.value;
    if (entry == null ||
        swiftJson(entry.library.value) != swiftJson(library) ||
        entry.viewerFlags.value != manga.viewerFlags.value ||
        entry.chapterFlags.value != manga.chapterFlags.value) {
      db.execute('UPDATE mangas SET favorite = ?, date_added = ?, viewer = ?, chapter_flags = ? WHERE _id = ?', [
        library.favorite ? 1 : 0,
        library.dateAdded,
        manga.viewerFlags.value,
        manga.chapterFlags.value,
        mangaId,
      ]);
      changed = entry != null;
    }
    _stamp(manga.library.at, 'manga', key, 'favorite');
    _stamp(manga.viewerFlags.at, 'manga', key, 'viewer');
    _stamp(manga.chapterFlags.at, 'manga', key, 'chapterFlags');
    if (_applyExcludedScanlators(manga, entry, mangaId) && entry != null) changed = true;
    if (_applyCategories(manga.categories.value, mangaId) && entry != null) changed = true;
    _stamp(manga.categories.at, 'manga', key, 'categories');
    if (swiftJson(entry?.customInfo.value) != swiftJson(manga.customInfo.value)) {
      _applyCustomInfo(manga.customInfo.value, mangaId);
      changed = entry != null;
    }
    _stamp(manga.customInfo.at, 'manga', key, 'custom');
    if (changed) report.mangaChanged++;
    for (final track in manga.tracks) {
      final localTrack = entry?.tracks.where((t) => t.syncId == track.syncId).firstOrNull;
      _applyTrack(track, mangaId, key, localTrack);
    }
    _applyChapters(manga.chapters, mangaId, key);
  }

  /// The manga's row here, and whether to take everything about it or only reading state. A manga missing here is
  /// created only if another device has it in its library.
  (int, bool)? _localId(SyncManga manga) {
    final known = local.mangaIds[manga.key];
    if (known != null) return (known, true);
    final row = db.select('SELECT _id FROM mangas WHERE source = ? AND url = ?', [manga.key.source, manga.key.url]).firstOrNull;
    if (row != null) return (_i(row['_id']), manga.library.value.favorite);
    if (!manga.library.value.favorite) return null;
    final id = _insertStub(manga);
    report.mangaAdded++;
    return (id, true);
  }

  int _insertStub(SyncManga manga) {
    final library = manga.library.value;
    db.execute('''
      INSERT INTO mangas (source, url, title, artist, author, genre, status, thumbnail_url, favorite, initialized,
        viewer, hideTitle, chapter_flags, date_added, filtered_scanlators)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0, ?, ?, ?)
    ''', [
      manga.key.source,
      manga.key.url,
      manga.title.isEmpty ? manga.key.url : manga.title,
      manga.artist,
      manga.author,
      manga.genre,
      manga.status,
      manga.thumbnailUrl,
      library.favorite ? 1 : 0,
      manga.viewerFlags.value,
      manga.chapterFlags.value,
      library.dateAdded,
      ScanlatorFilter.encode(manga.excludedScanlators.value),
    ]);
    final id = db.lastInsertRowId;
    final name = manga.sourceName;
    if (name != null && name.isNotEmpty) {
      db.execute("INSERT OR IGNORE INTO sources (_id, name, lang) VALUES (?, ?, '')", [manga.key.source, name]);
    }
    return id;
  }

  bool _applyExcludedScanlators(SyncManga manga, SyncManga? entry, int mangaId) {
    final wanted = manga.excludedScanlators;
    var changed = false;
    if (entry == null || swiftJson(entry.excludedScanlators.value) != swiftJson(wanted.value)) {
      db.execute('UPDATE mangas SET filtered_scanlators = ? WHERE _id = ?', [ScanlatorFilter.encode(wanted.value), mangaId]);
      changed = true;
    }
    _stamp(wanted.at, 'manga', manga.key.stored, 'scanlators');
    return changed;
  }

  bool _applyCategories(List<String> ids, int mangaId) {
    final wanted = {for (final id in ids) ?local.categoryIds[id]};
    final current = {
      for (final r in db.select('SELECT category_id FROM mangas_categories WHERE manga_id = ?', [mangaId]))
        _i(r['category_id']),
    };
    if (wanted.length == current.length && wanted.containsAll(current)) return false;
    db.execute('DELETE FROM mangas_categories WHERE manga_id = ?', [mangaId]);
    for (final categoryId in wanted.toList()..sort()) {
      db.execute('INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)', [mangaId, categoryId]);
    }
    return true;
  }

  void _applyCustomInfo(SyncCustomInfo? edits, int mangaId) {
    final manga = db.select('SELECT title, author, artist, description, genre, status FROM mangas WHERE _id = ?', [mangaId]).firstOrNull;
    if (manga == null) return;
    final existing = db.select('SELECT * FROM manga_custom_info WHERE manga_id = ?', [mangaId]).firstOrNull;
    if (existing != null) {
      // The source's values back, then the edits on top.
      db.execute(
        'UPDATE mangas SET title = ?, author = ?, artist = ?, description = ?, genre = ?, status = ? WHERE _id = ?',
        [
          existing['source_title'],
          existing['source_author'],
          existing['source_artist'],
          existing['source_description'],
          existing['source_genre'],
          existing['source_status'],
          mangaId,
        ],
      );
    }
    if (edits == null) {
      if (existing != null) db.execute('DELETE FROM manga_custom_info WHERE manga_id = ?', [mangaId]);
      return;
    }
    final source = existing ??
        db.select('SELECT title AS source_title, author AS source_author, artist AS source_artist, '
            'description AS source_description, genre AS source_genre, status AS source_status '
            'FROM mangas WHERE _id = ?', [mangaId]).first;
    db.execute('''
      INSERT OR REPLACE INTO manga_custom_info (manga_id, title, author, artist, description, genre, status,
        source_title, source_author, source_artist, source_description, source_genre, source_status)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''', [
      mangaId,
      edits.title,
      edits.author,
      edits.artist,
      edits.description,
      edits.genre,
      edits.status,
      source['source_title'],
      source['source_author'],
      source['source_artist'],
      source['source_description'],
      source['source_genre'],
      source['source_status'],
    ]);
    db.execute('UPDATE mangas SET title = ?, author = ?, artist = ?, description = ?, genre = ?, status = ? WHERE _id = ?', [
      edits.title ?? source['source_title'],
      edits.author ?? source['source_author'],
      edits.artist ?? source['source_artist'],
      edits.description ?? source['source_description'],
      edits.genre ?? source['source_genre'],
      edits.status ?? source['source_status'],
      mangaId,
    ]);
  }

  // Tracking.

  void _applyTrack(SyncTrack track, int mangaId, String key, SyncTrack? entry) {
    final trackKey = '$key\n${track.syncId}';
    if (track.deleted.value) {
      db.execute('DELETE FROM manga_sync WHERE manga_id = ? AND sync_id = ?', [mangaId, track.syncId]);
      if (db.updatedRows > 0) report.tracksChanged++;
    } else if (entry == null ||
        entry.deleted.value ||
        swiftJson(entry.link.value) != swiftJson(track.link.value) ||
        entry.status.value != track.status.value ||
        entry.score.value != track.score.value ||
        entry.progress.value != track.progress.value) {
      final link = track.link.value;
      final existing = db.select('SELECT _id FROM manga_sync WHERE manga_id = ? AND sync_id = ?', [mangaId, track.syncId]).firstOrNull;
      if (existing == null) {
        db.execute('''
          INSERT INTO manga_sync (manga_id, sync_id, remote_id, library_id, title, last_chapter_read, total_chapters,
            status, score, remote_url, start_date, finish_date, private)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?)
        ''', [
          mangaId, track.syncId, link.mediaId, link.libraryId, link.title, track.progress.value, link.totalChapters, //
          track.status.value, track.score.value, link.url, link.isPrivate ? 1 : 0,
        ]);
      } else {
        db.execute('''
          UPDATE manga_sync SET remote_id = ?, library_id = ?, title = ?, remote_url = ?, total_chapters = ?,
            private = ?, status = ?, score = ?, last_chapter_read = ? WHERE _id = ?
        ''', [
          link.mediaId, link.libraryId, link.title, link.url, link.totalChapters, link.isPrivate ? 1 : 0, //
          track.status.value, track.score.value, track.progress.value, existing['_id'],
        ]);
      }
      report.tracksChanged++;
    }
    _stamp(track.link.at, 'track', trackKey, 'link');
    _stamp(track.status.at, 'track', trackKey, 'status');
    _stamp(track.score.at, 'track', trackKey, 'score');
    _stamp(track.progress.at, 'track', trackKey, 'progress');
    _stamp(track.deleted.at, 'track', trackKey, 'deleted');
  }

  // Chapters.

  /// A chapter not on this device yet is created from its synced details, so its read state and history arrive now.
  void _applyChapters(List<SyncChapter> chapters, int mangaId, String key) {
    if (chapters.isEmpty) return;
    final dateAdded = _i(db.select('SELECT date_added FROM mangas WHERE _id = ?', [mangaId]).firstOrNull?['date_added']);
    _createMissingChapters(chapters, mangaId, dateAdded);
    final byUrl = <String, Row>{};
    for (final row in db.select('''
      SELECT c._id, c.url, c.read, c.bookmark, c.last_page_read, c.date_fetch, h.history_id,
        h.history_last_read, h.history_time_read
      FROM chapters c LEFT JOIN history h ON h.history_chapter_id = c._id
      WHERE c.manga_id = ?
    ''', [mangaId])) {
      byUrl.putIfAbsent(row['url'] as String, () => row);
    }
    for (final chapter in chapters) {
      final row = byUrl[chapter.url];
      if (row == null) continue;
      final id = _i(row['_id']);
      var changed = false;
      if ((_i(row['read']) != 0) != chapter.read.value ||
          (_i(row['bookmark']) != 0) != chapter.bookmark.value ||
          _i(row['last_page_read']) != chapter.lastPageRead.value) {
        db.execute('UPDATE chapters SET read = ?, bookmark = ?, last_page_read = ? WHERE _id = ?', [
          chapter.read.value ? 1 : 0,
          chapter.bookmark.value ? 1 : 0,
          chapter.lastPageRead.value,
          id,
        ]);
        changed = true;
      }
      if (_applyHistory(chapter, row, id)) changed = true;
      _adoptFetchTime(chapter, row, id, dateAdded);
      if (changed) report.chaptersChanged++;
      final chapterKey = '$key\n${chapter.url}';
      _recordPositionDevice(chapter, chapterKey);
      _stamp(chapter.read.at, 'chapter', chapterKey, 'read');
      _stamp(chapter.bookmark.at, 'chapter', chapterKey, 'bookmark');
      _stamp(chapter.lastPageRead.at, 'chapter', chapterKey, 'lastPage');
      _stamp(chapter.historyCleared, 'chapter', chapterKey, 'historyCleared');
    }
  }

  /// Another device's newer position: remember which device, so this one can say so.
  void _recordPositionDevice(SyncChapter chapter, String key) {
    if (chapter.lastPageRead.at <= local.stamps.at('chapter', key, 'lastPage')) return;
    final device = chapter.lastPageDevice;
    db.execute('''
      INSERT INTO sync_position_devices(key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET device_id = excluded.device_id, device_name = excluded.device_name,
        updated_at = excluded.updated_at
    ''', [key, device?.id ?? '', device?.name ?? '', chapter.lastPageRead.at]);
  }

  void _createMissingChapters(List<SyncChapter> chapters, int mangaId, Millis dateAdded) {
    final existing = {
      for (final r in db.select('SELECT url FROM chapters WHERE manga_id = ?', [mangaId])) r['url'] as String,
    };
    for (final chapter in chapters) {
      if (existing.contains(chapter.url)) continue;
      final info = chapter.info;
      if (info == null) continue;
      // When another device fetched it as an update, so Recents' updates match; else "when added", so synced
      // chapters don't show up as new in Updates.
      db.execute('''
        INSERT INTO chapters (manga_id, url, name, scanlator, read, bookmark, last_page_read, pages_left,
          chapter_number, source_order, date_fetch, date_upload) VALUES (?, ?, ?, ?, 0, 0, 0, 0, ?, ?, ?, ?)
      ''', [
        mangaId, chapter.url, info.name, info.scanlator, info.number, info.sourceOrder, //
        info.dateFetch ?? dateAdded, info.dateUpload,
      ]);
    }
  }

  /// A chapter here only as "came with the manga" takes another device's update fetch time.
  void _adoptFetchTime(SyncChapter chapter, Row row, int chapterId, Millis dateAdded) {
    final localFetch = _i(row['date_fetch']);
    final remote = chapter.info?.dateFetch;
    if (remote == null || remote <= dateAdded || localFetch > dateAdded) return;
    db.execute('UPDATE chapters SET date_fetch = ? WHERE _id = ?', [remote, chapterId]);
  }

  bool _applyHistory(SyncChapter chapter, Row row, int chapterId) {
    final historyId = row['history_id'];
    if (!chapter.hasHistory) {
      if (historyId == null) return false;
      db.execute('DELETE FROM history WHERE history_chapter_id = ?', [chapterId]);
      return true;
    }
    if (historyId != null &&
        _i(row['history_last_read']) == chapter.lastRead &&
        _i(row['history_time_read']) == chapter.timeRead) {
      return false;
    }
    db.execute('''
      INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, ?)
      ON CONFLICT(history_chapter_id) DO UPDATE SET
        history_last_read = excluded.history_last_read,
        history_time_read = excluded.history_time_read
    ''', [chapterId, chapter.lastRead, chapter.timeRead]);
    return true;
  }
}
