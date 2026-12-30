/// This device's side of novels folder sync on the app database (iOS `MangaData/Sync/NovelSyncLocalState.swift`,
/// `NovelSyncApply.swift`): its snapshot, read with the `novel_sync_changes` times the schema's triggers keep, and
/// the merged snapshot written back with the other devices' times (`sync_flags.suppress` on). No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart' show Database, Row;

import '../../../backup/backup_sql.dart' show novelVolumeName, novelVolumeNumber, remoteCover;
import '../manga/sync_model.dart';
import '../media/media_sync_database.dart' show trackTombstones;
import '../media/media_sync_model.dart';
import '../sync_support.dart';
import 'novel_sync_merge.dart';
import 'novel_sync_model.dart';

/// What applying other devices' novel changes did here.
class NovelSyncApplyReport {
  int novelsAdded = 0;
  int novelsChanged = 0;
  int chaptersChanged = 0;
  int categoriesChanged = 0;
  int tracksChanged = 0;

  int get total => novelsAdded + novelsChanged + chaptersChanged + categoriesChanged + tracksChanged;
}

class NovelSyncOutcome {
  NovelSyncOutcome(this.report, this.snapshot);

  final NovelSyncApplyReport report;

  /// This device's novel state after the merge, to publish.
  final NovelSyncSnapshot snapshot;
}

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

/// This device's side of a novel sync: its snapshot, and where each synced thing lives in the database.
class NovelSyncLocalState {
  NovelSyncLocalState._(this.device);

  final SyncPositionDevice? device;
  final snapshot = NovelSyncSnapshot();
  final novelIds = <NovelSyncKey, int>{};
  final categoryIds = <String, int>{};
  late final SyncStampTable stamps;
  late final Map<String, SyncPositionEntry> _positions;

  static NovelSyncLocalState read(Database db, {SyncPositionDevice? device}) {
    final state = NovelSyncLocalState._(device);
    state.stamps = SyncStampTable.read(db, 'novel_sync_changes');
    state._positions = SyncPositionEntry.read(db, 'novel_sync_position_devices');
    state.snapshot.categories = state._readCategories(db);
    state.snapshot.novels = state._readNovels(db);
    return state;
  }

  List<SyncCategory> _readCategories(Database db) {
    final categories = <SyncCategory>[];
    for (final r in db.select('SELECT _id, name, sort, flags, sync_uuid FROM novel_category')) {
      final id = r['sync_uuid'] as String;
      categoryIds[id] = _i(r['_id']);
      categories.add(
        SyncCategory(
          id: id,
          name: Stamped(r['name'] as String, stamps.at('category', id, 'name')),
          order: Stamped(_i(r['sort']), stamps.at('category', id, 'order')),
          flags: Stamped(_i(r['flags']), stamps.at('category', id, 'flags')),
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

  List<NovelSyncEntry> _readNovels(Database db) {
    final rows = db.select('''
      SELECT n._id, n.source_id, n.url, n.kind, n.title, n.author, n.cover_url,
        n.favorite, n.date_added, n.chapter_flags, n.viewer_flags
      FROM novel n
      WHERE n.favorite = 1
        OR EXISTS (SELECT 1 FROM novel_chapter c JOIN novel_history h ON h.chapter_id = c._id
          WHERE c.novel_id = n._id)
        OR (n.source_id || char(10) || n.url) IN (SELECT key FROM novel_sync_changes WHERE entity = 'novel')
    ''');
    final memberships = <int, List<String>>{};
    for (final r in db.select('''
      SELECT nc.novel_id, c.sync_uuid FROM novel_categories nc JOIN novel_category c ON c._id = nc.category_id
    ''')) {
      (memberships[_i(r['novel_id'])] ??= []).add(r['sync_uuid'] as String);
    }
    final externalIds = <int, Map<String, String>>{};
    for (final r in db.select('SELECT novel_id, provider, value FROM novel_external_id')) {
      (externalIds[_i(r['novel_id'])] ??= {})[r['provider'] as String] = r['value'] as String;
    }
    final tracks = <int, List<Row>>{};
    for (final r in db.select('SELECT * FROM novel_track')) {
      (tracks[_i(r['novel_id'])] ??= []).add(r);
    }
    final chapters = _readChapters(db);
    final tombstones = trackTombstones(stamps);

    final novels = <NovelSyncEntry>[];
    for (final r in rows) {
      final id = _i(r['_id']);
      final key = NovelSyncKey(_i(r['source_id']), r['url'] as String);
      final stored = key.stored;
      novelIds[key] = id;
      final author = r['author'] as String?;
      novels.add(
        NovelSyncEntry(key)
          ..kind = _i(r['kind'])
          ..title = r['title'] as String
          ..author = author == null || author.isEmpty ? null : author
          ..thumbnailUrl = remoteCover(r['cover_url'] as String?)
          ..externalIds = externalIds[id] ?? {}
          ..library = Stamped(
            SyncLibraryState(_i(r['favorite']) != 0, _i(r['date_added'])),
            stamps.at('novel', stored, 'favorite'),
          )
          ..chapterFlags = Stamped(_i(r['chapter_flags']), stamps.at('novel', stored, 'chapterFlags'))
          ..viewerFlags = Stamped(_i(r['viewer_flags']), stamps.at('novel', stored, 'viewerFlags'))
          ..categories = Stamped((memberships[id] ?? const <String>[]).toList()..sort(), stamps.at('novel', stored, 'categories'))
          ..tracks = _tracks(tracks[id] ?? const [], tombstones[stored] ?? const {}, stored)
          ..chapters = chapters[id] ?? [],
      );
    }
    return novels..sort((a, b) => a.key.compareTo(b.key));
  }

  List<MediaSyncTrack> _tracks(List<Row> records, Map<int, Millis> removed, String key) {
    final tracks = [
      for (final r in records)
        () {
          final trackerId = _i(r['tracker_id']);
          final stored = '$key\n$trackerId';
          return MediaSyncTrack(
            trackerId: trackerId,
            link: Stamped(
              MediaSyncTrackLink(
                remoteId: _i(r['remote_id']),
                libraryId: (r['library_id'] as num?)?.toInt(),
                title: (r['title'] as String?) ?? '',
                url: (r['remote_url'] as String?) ?? '',
                total: _i(r['total_chapters']),
                isPrivate: _i(r['private']) != 0,
              ),
              stamps.at('track', stored, 'link'),
            ),
            status: Stamped(_i(r['status']), stamps.at('track', stored, 'status')),
            score: Stamped((r['score'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'score')),
            progress: Stamped((r['last_chapter_read'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'progress')),
            dates: Stamped([_i(r['start_date']), _i(r['finish_date'])], stamps.at('track', stored, 'dates')),
            deleted: Stamped(false, stamps.at('track', stored, 'deleted')),
          );
        }(),
    ];
    final present = {for (final t in tracks) t.trackerId};
    removed.forEach((trackerId, deleted) {
      if (present.contains(trackerId)) return;
      tracks.add(
        MediaSyncTrack(
          trackerId: trackerId,
          link: const Stamped(MediaSyncTrackLink(remoteId: 0, title: '')),
          deleted: Stamped(true, deleted),
        ),
      );
    });
    return tracks..sort((a, b) => a.trackerId.compareTo(b.trackerId));
  }

  /// Chapters with any state worth syncing: read, bookmarked, started, in history, or changed. Chapters nobody
  /// touched are not synced; each device lists those from the source itself.
  Map<int, List<NovelSyncChapter>> _readChapters(Database db) {
    final rows = db.select('''
      SELECT c.novel_id, c.url, c.name, c.number, c.volume, c.date_upload, c.read, c.bookmark, c.locator,
        c.progress, n.source_id, n.url AS novel_url, h.last_read, h.read_duration_ms
      FROM novel_chapter c
      JOIN novel n ON n._id = c.novel_id
      LEFT JOIN novel_history h ON h.chapter_id = c._id
      WHERE c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0 OR h._id IS NOT NULL
        OR EXISTS (SELECT 1 FROM novel_sync_changes s WHERE s.entity = 'chapter'
          AND s.key = n.source_id || char(10) || n.url || char(10) || c.url)
    ''');
    final result = <int, List<NovelSyncChapter>>{};
    for (final r in rows) {
      final url = r['url'] as String;
      final key = '${_i(r['source_id'])}\n${r['novel_url']}\n$url';
      final chapter = NovelSyncChapter(url)
        ..info = NovelSyncChapterInfo(
          name: r['name'] as String,
          number: (r['number'] as num?)?.toDouble() ?? -1,
          volume: novelVolumeName((r['volume'] as num?)?.toDouble() ?? -1),
          dateUpload: _i(r['date_upload']),
        )
        ..read = Stamped(_i(r['read']) != 0, stamps.at('chapter', key, 'read'))
        ..bookmark = Stamped(_i(r['bookmark']) != 0, stamps.at('chapter', key, 'bookmark'));
      chapter
        ..locator = Stamped(
          NovelSyncLocator((r['locator'] as String?) ?? '', (r['progress'] as num?)?.toDouble() ?? 0),
          stamps.at('chapter', key, 'locator'),
        )
        ..locatorDevice = SyncPositionEntry.deviceFor(_positions[key], chapter.locator.at, device)
        ..lastRead = _i(r['last_read'])
        ..readMs = _i(r['read_duration_ms'])
        ..historyCleared = stamps.at('chapter', key, 'historyCleared');
      (result[_i(r['novel_id'])] ??= []).add(chapter);
    }
    for (final list in result.values) {
      list.sort((a, b) => a.url.compareTo(b.url));
    }
    return result;
  }
}

/// This device's novel state, as it would be published.
NovelSyncSnapshot novelSyncSnapshot(Database db, {SyncPositionDevice? device}) =>
    NovelSyncLocalState.read(db, device: device).snapshot;

/// Merges other devices' novel snapshots into the database (call inside one transaction) and returns the merged state
/// to publish. Applying the same snapshots again changes nothing.
NovelSyncOutcome applyNovelSync(Database db, List<NovelSyncSnapshot> remotes, {SyncPositionDevice? device}) {
  final local = NovelSyncLocalState.read(db, device: device);
  final merged = NovelSyncMerge.merge([local.snapshot, ...remotes]);
  db.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
  final applier = _NovelApplier(db, local);
  try {
    applier.apply(merged);
  } finally {
    db.execute('UPDATE sync_flags SET suppress = 0 WHERE id = 1');
  }
  return NovelSyncOutcome(applier.report, NovelSyncLocalState.read(db, device: device).snapshot);
}

/// Writes a novel merge result into the database where it differs, with the merged times as the change times.
class _NovelApplier {
  _NovelApplier(this.db, this.local);

  final Database db;
  final NovelSyncLocalState local;
  final report = NovelSyncApplyReport();

  void apply(NovelSyncMergeResult result) {
    _applyAliases(result.categoryAliases);
    for (final category in result.snapshot.categories) {
      _applyCategory(category);
    }
    final localNovels = <NovelSyncKey, NovelSyncEntry>{};
    for (final n in local.snapshot.novels) {
      localNovels.putIfAbsent(n.key, () => n);
    }
    for (final entry in result.snapshot.novels) {
      _applyEntry(entry, localNovels[entry.key]);
    }
  }

  void _stamp(Millis time, String entity, String key, String field) {
    if (time <= 0 || time <= local.stamps.at(entity, key, field)) return;
    db.execute('''
      INSERT INTO novel_sync_changes(entity, key, field, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)
    ''', [entity, key, field, time]);
  }

  // Categories.

  void _applyAliases(Map<String, String> aliases) {
    for (final alias in (aliases.keys.toList()..sort())) {
      final canonical = aliases[alias]!;
      final id = local.categoryIds[alias];
      if (id == null || local.categoryIds[canonical] != null) continue;
      db.execute('UPDATE novel_category SET sync_uuid = ? WHERE _id = ?', [canonical, id]);
      db.execute("DELETE FROM novel_sync_changes WHERE entity = 'category' AND key = ?", [canonical]);
      db.execute("UPDATE novel_sync_changes SET key = ? WHERE entity = 'category' AND key = ?", [canonical, alias]);
      local.categoryIds[canonical] = id;
      local.categoryIds.remove(alias);
    }
  }

  void _applyCategory(SyncCategory category) {
    final id = category.id;
    if (category.deleted.value) {
      final rowId = local.categoryIds[id];
      if (rowId != null) {
        db.execute('DELETE FROM novel_category WHERE _id = ?', [rowId]);
        local.categoryIds.remove(id);
        report.categoriesChanged++;
      }
      _stamp(category.deleted.at, 'category', id, 'deleted');
      return;
    }
    final rowId = local.categoryIds[id];
    if (rowId != null) {
      final row = db.select('SELECT name, sort, flags FROM novel_category WHERE _id = ?', [rowId]).firstOrNull;
      if (row?['name'] != category.name.value ||
          _i(row?['sort']) != category.order.value ||
          _i(row?['flags']) != category.flags.value) {
        db.execute('UPDATE novel_category SET name = ?, sort = ?, flags = ? WHERE _id = ?', [
          category.name.value,
          category.order.value,
          category.flags.value,
          rowId,
        ]);
        report.categoriesChanged++;
      }
    } else {
      db.execute('INSERT INTO novel_category (name, sort, flags, sync_uuid) VALUES (?, ?, ?, ?)', [
        category.name.value,
        category.order.value,
        category.flags.value,
        id,
      ]);
      local.categoryIds[id] = db.lastInsertRowId;
      report.categoriesChanged++;
    }
    _stamp(category.name.at, 'category', id, 'name');
    _stamp(category.order.at, 'category', id, 'order');
    _stamp(category.flags.at, 'category', id, 'flags');
    _stamp(category.deleted.at, 'category', id, 'deleted');
  }

  // Entries.

  void _applyEntry(NovelSyncEntry entry, NovelSyncEntry? current) {
    final key = entry.key.stored;
    final found = _localId(entry);
    if (found == null) return;
    final (novelId, everything) = found;
    if (!everything) {
      _applyChapters(entry.chapters, novelId, key);
      return;
    }
    var changed = false;
    final library = entry.library.value;
    if (current == null ||
        swiftJson(current.library.value) != swiftJson(library) ||
        current.chapterFlags.value != entry.chapterFlags.value ||
        current.viewerFlags.value != entry.viewerFlags.value) {
      db.execute('UPDATE novel SET favorite = ?, date_added = ?, chapter_flags = ?, viewer_flags = ? WHERE _id = ?', [
        library.favorite ? 1 : 0,
        library.dateAdded,
        entry.chapterFlags.value,
        entry.viewerFlags.value,
        novelId,
      ]);
      changed = current != null;
    }
    _stamp(entry.library.at, 'novel', key, 'favorite');
    _stamp(entry.chapterFlags.at, 'novel', key, 'chapterFlags');
    _stamp(entry.viewerFlags.at, 'novel', key, 'viewerFlags');
    if (_applyCategories(entry.categories.value, novelId) && current != null) changed = true;
    _stamp(entry.categories.at, 'novel', key, 'categories');
    _applyExternalIds(entry.externalIds, novelId);
    if (changed) report.novelsChanged++;
    for (final track in entry.tracks) {
      final localTrack = current?.tracks.where((t) => t.trackerId == track.trackerId).firstOrNull;
      _applyTrack(track, novelId, key, localTrack);
    }
    _applyChapters(entry.chapters, novelId, key);
  }

  /// The entry's row here, and whether to take everything about it or only read state. An entry missing here is
  /// created only if another device has it in its library.
  (int, bool)? _localId(NovelSyncEntry entry) {
    final known = local.novelIds[entry.key];
    if (known != null) return (known, true);
    final existing = db.select('SELECT _id FROM novel WHERE source_id = ? AND url = ?', [entry.key.source, entry.key.url]);
    if (existing.isNotEmpty) return (_i(existing.first['_id']), entry.library.value.favorite);
    if (!entry.library.value.favorite) return null;
    final kind = entry.kind >= 0 && entry.kind <= 2 ? entry.kind : 0;
    const book = 2;
    const shaPrefix = 'sha256:';
    db.execute('''
      INSERT INTO novel (source_id, url, title, author, cover_url, kind, favorite, date_added, chapter_flags,
        viewer_flags, file_sha256) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)
    ''', [
      entry.key.source,
      entry.key.url,
      entry.title.isEmpty ? entry.key.url : entry.title,
      entry.author,
      entry.thumbnailUrl,
      kind,
      entry.library.value.dateAdded,
      entry.chapterFlags.value,
      entry.viewerFlags.value,
      kind == book && entry.key.url.startsWith(shaPrefix) ? entry.key.url.substring(shaPrefix.length) : null,
    ]);
    report.novelsAdded++;
    return (db.lastInsertRowId, true);
  }

  /// Adds external ids this device does not know yet; ids it has are kept.
  void _applyExternalIds(Map<String, String> ids, int novelId) {
    for (final provider in (ids.keys.toList()..sort())) {
      final value = ids[provider]!;
      if (value.isEmpty) continue;
      db.execute('INSERT OR IGNORE INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)', [novelId, provider, value]);
    }
  }

  bool _applyCategories(List<String> ids, int novelId) {
    final wanted = {for (final id in ids) ?local.categoryIds[id]};
    final current = {
      for (final r in db.select('SELECT category_id FROM novel_categories WHERE novel_id = ?', [novelId])) _i(r['category_id']),
    };
    if (wanted.length == current.length && wanted.containsAll(current)) return false;
    db.execute('DELETE FROM novel_categories WHERE novel_id = ?', [novelId]);
    for (final categoryId in wanted.toList()..sort()) {
      db.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)', [novelId, categoryId]);
    }
    return true;
  }

  // Tracking.

  void _applyTrack(MediaSyncTrack track, int novelId, String key, MediaSyncTrack? entry) {
    final trackKey = '$key\n${track.trackerId}';
    if (track.deleted.value) {
      db.execute('DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?', [novelId, track.trackerId]);
      if (db.updatedRows > 0) report.tracksChanged++;
    } else if (entry == null ||
        entry.deleted.value ||
        swiftJson(entry.link.value) != swiftJson(track.link.value) ||
        entry.status.value != track.status.value ||
        entry.score.value != track.score.value ||
        entry.progress.value != track.progress.value ||
        swiftJson(entry.dates.value) != swiftJson(track.dates.value)) {
      final link = track.link.value;
      final dates = track.dates.value;
      // One record per tracker: the table replaces an existing one.
      db.execute('''
        INSERT INTO novel_track (novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, total_chapters,
          status, score, remote_url, start_date, finish_date, private) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        novelId,
        track.trackerId,
        link.remoteId,
        link.libraryId,
        link.title,
        track.progress.value,
        link.total,
        track.status.value,
        track.score.value,
        link.url,
        dates.isNotEmpty ? dates[0] : 0,
        dates.length > 1 ? dates[1] : 0,
        link.isPrivate ? 1 : 0,
      ]);
      report.tracksChanged++;
    }
    _stamp(track.link.at, 'track', trackKey, 'link');
    _stamp(track.status.at, 'track', trackKey, 'status');
    _stamp(track.score.at, 'track', trackKey, 'score');
    _stamp(track.progress.at, 'track', trackKey, 'progress');
    _stamp(track.dates.at, 'track', trackKey, 'dates');
    _stamp(track.deleted.at, 'track', trackKey, 'deleted');
  }

  // Chapters.

  /// A chapter not here yet is created from its synced details, so its state and history arrive now (`date_fetch`
  /// = 0: it never shows as new in Updates), at the end of the list until the source's next refresh orders it.
  void _applyChapters(List<NovelSyncChapter> chapters, int novelId, String key) {
    if (chapters.isEmpty) return;
    _createMissingChapters(chapters, novelId);
    final rows = db.select('''
      SELECT c._id, c.url, c.read, c.bookmark, c.locator, c.progress, h._id AS history_id,
        h.last_read, h.read_duration_ms
      FROM novel_chapter c LEFT JOIN novel_history h ON h.chapter_id = c._id
      WHERE c.novel_id = ?
    ''', [novelId]);
    final byUrl = <String, Row>{};
    for (final r in rows) {
      byUrl.putIfAbsent(r['url'] as String, () => r);
    }
    for (final chapter in chapters) {
      final row = byUrl[chapter.url];
      if (row == null) continue;
      final id = _i(row['_id']);
      final chapterKey = '$key\n${chapter.url}';
      var changed = false;
      final read = _i(row['read']) != 0;
      final bookmark = _i(row['bookmark']) != 0;
      final storedLocator = row['locator'] as String?;
      final progress = (row['progress'] as num?)?.toDouble() ?? 0;
      final wanted = chapter.locator.value;
      final wantedLocator = wanted.locator.isEmpty ? null : wanted.locator;
      final locatorDiffers = storedLocator != wantedLocator || progress != wanted.progress;
      if (read != chapter.read.value || bookmark != chapter.bookmark.value || locatorDiffers) {
        // The locator's time is the chapter's `last_read`: it decides which locator wins in a backup.
        final lastRead = locatorDiffers ? chapter.locator.at : 0;
        db.execute('''
          UPDATE novel_chapter SET read = ?, bookmark = ?, locator = ?, progress = ?,
            last_read = MAX(last_read, ?) WHERE _id = ?
        ''', [chapter.read.value ? 1 : 0, chapter.bookmark.value ? 1 : 0, wantedLocator, wanted.progress, lastRead, id]);
        changed = true;
      }
      if (_applyHistory(chapter, row, id)) changed = true;
      if (changed) report.chaptersChanged++;
      _recordLocatorDevice(chapter, chapterKey);
      _stamp(chapter.read.at, 'chapter', chapterKey, 'read');
      _stamp(chapter.bookmark.at, 'chapter', chapterKey, 'bookmark');
      _stamp(chapter.locator.at, 'chapter', chapterKey, 'locator');
      _stamp(chapter.historyCleared, 'chapter', chapterKey, 'historyCleared');
    }
  }

  /// Another device's newer locator: remember which device, so this one can say so.
  void _recordLocatorDevice(NovelSyncChapter chapter, String key) {
    if (chapter.locator.at <= local.stamps.at('chapter', key, 'locator')) return;
    final device = chapter.locatorDevice;
    db.execute('''
      INSERT INTO novel_sync_position_devices(key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET device_id = excluded.device_id, device_name = excluded.device_name,
        updated_at = excluded.updated_at
    ''', [key, device?.id ?? '', device?.name ?? '', chapter.locator.at]);
  }

  void _createMissingChapters(List<NovelSyncChapter> chapters, int novelId) {
    final existing = {for (final r in db.select('SELECT url FROM novel_chapter WHERE novel_id = ?', [novelId])) r['url'] as String};
    for (final chapter in chapters) {
      final info = chapter.info;
      if (info == null || existing.contains(chapter.url)) continue;
      final order = _i(db.select('SELECT COALESCE(MAX(source_order) + 1, 0) AS o FROM novel_chapter WHERE novel_id = ?', [novelId]).first['o']);
      db.execute('''
        INSERT INTO novel_chapter (novel_id, url, name, number, volume, source_order, date_upload)
        VALUES (?, ?, ?, ?, ?, ?, ?)
      ''', [novelId, chapter.url, info.name, info.number, novelVolumeNumber(info.volume), order, info.dateUpload]);
    }
  }

  bool _applyHistory(NovelSyncChapter chapter, Row row, int chapterId) {
    final historyId = row['history_id'];
    if (!chapter.hasHistory) {
      if (historyId == null) return false;
      db.execute('DELETE FROM novel_history WHERE chapter_id = ?', [chapterId]);
      return true;
    }
    if (historyId != null && _i(row['last_read']) == chapter.lastRead && _i(row['read_duration_ms']) == chapter.readMs) {
      return false;
    }
    db.execute('''
      INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?)
      ON CONFLICT(chapter_id) DO UPDATE SET
        last_read = excluded.last_read,
        read_duration_ms = excluded.read_duration_ms
    ''', [chapterId, chapter.lastRead, chapter.readMs]);
    return true;
  }
}
