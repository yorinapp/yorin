/// This device's side of media folder sync on the app database (iOS `MangaData/Sync/MediaSyncLocalState.swift`,
/// `MediaSyncApply.swift`): its snapshot, read with the `media_sync_changes` times the schema's triggers keep, and
/// the merged snapshot written back with the other devices' times (`sync_flags.suppress` on, so nothing is stamped
/// "now"). No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart' show Database, Row;

import '../manga/sync_model.dart';
import '../sync_support.dart';
import 'media_sync_merge.dart';
import 'media_sync_model.dart';

/// What applying other devices' media changes did here.
class MediaSyncApplyReport {
  int mediaAdded = 0;
  int mediaChanged = 0;
  int episodesChanged = 0;
  int categoriesChanged = 0;
  int tracksChanged = 0;

  int get total => mediaAdded + mediaChanged + episodesChanged + categoriesChanged + tracksChanged;
}

class MediaSyncOutcome {
  MediaSyncOutcome(this.report, this.snapshot);

  final MediaSyncApplyReport report;

  /// This device's media state after the merge, to publish.
  final MediaSyncSnapshot snapshot;
}

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

/// This device's side of a media sync: its snapshot, and where each synced thing lives in the database.
class MediaSyncLocalState {
  MediaSyncLocalState._(this.device);

  final SyncPositionDevice? device;
  final snapshot = MediaSyncSnapshot();
  final mediaIds = <MediaSyncKey, int>{};
  final categoryIds = <String, int>{};
  late final SyncStampTable stamps;
  late final Map<String, SyncPositionEntry> _positions;

  static MediaSyncLocalState read(Database db, {SyncPositionDevice? device}) {
    final state = MediaSyncLocalState._(device);
    state.stamps = SyncStampTable.read(db, 'media_sync_changes');
    state._positions = SyncPositionEntry.read(db, 'media_sync_position_devices');
    state.snapshot.categories = state._readCategories(db);
    state.snapshot.media = state._readMedia(db);
    return state;
  }

  List<SyncCategory> _readCategories(Database db) {
    final categories = <SyncCategory>[];
    for (final r in db.select('SELECT _id, name, sort, flags, sync_uuid FROM media_category')) {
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

  List<MediaSyncEntry> _readMedia(Database db) {
    final rows = db.select('''
      SELECT m._id, m.source_id, m.url, m.kind, m.title, m.thumbnail_url, m.background_url, m.year,
        m.favorite, m.date_added, m.episode_flags, m.viewer_flags
      FROM media m
      WHERE m.favorite = 1
        OR EXISTS (SELECT 1 FROM media_episode e JOIN media_history h ON h.episode_id = e._id
          WHERE e.media_id = m._id)
        OR (m.source_id || char(10) || m.url) IN (SELECT key FROM media_sync_changes WHERE entity = 'media')
    ''');
    final memberships = <int, List<String>>{};
    for (final r in db.select('''
      SELECT mc.media_id, c.sync_uuid FROM media_categories mc JOIN media_category c ON c._id = mc.category_id
    ''')) {
      (memberships[_i(r['media_id'])] ??= []).add(r['sync_uuid'] as String);
    }
    final externalIds = <int, Map<String, String>>{};
    for (final r in db.select('SELECT media_id, provider, value FROM media_external_id')) {
      (externalIds[_i(r['media_id'])] ??= {})[r['provider'] as String] = r['value'] as String;
    }
    final tracks = <int, List<Row>>{};
    for (final r in db.select('SELECT * FROM media_track')) {
      (tracks[_i(r['media_id'])] ??= []).add(r);
    }
    final episodes = _readEpisodes(db);
    final tombstones = _trackTombstones();

    final media = <MediaSyncEntry>[];
    for (final r in rows) {
      final id = _i(r['_id']);
      final key = MediaSyncKey(_i(r['source_id']), r['url'] as String);
      final stored = key.stored;
      mediaIds[key] = id;
      media.add(
        MediaSyncEntry(key)
          ..kind = _i(r['kind'])
          ..title = r['title'] as String
          ..thumbnailUrl = r['thumbnail_url'] as String?
          ..backgroundUrl = r['background_url'] as String?
          ..year = (r['year'] as num?)?.toInt()
          ..externalIds = externalIds[id] ?? {}
          ..library = Stamped(
            SyncLibraryState(_i(r['favorite']) != 0, _i(r['date_added'])),
            stamps.at('media', stored, 'favorite'),
          )
          ..episodeFlags = Stamped(_i(r['episode_flags']), stamps.at('media', stored, 'episodeFlags'))
          ..viewerFlags = Stamped(_i(r['viewer_flags']), stamps.at('media', stored, 'viewerFlags'))
          ..categories = Stamped((memberships[id] ?? const <String>[]).toList()..sort(), stamps.at('media', stored, 'categories'))
          ..tracks = _tracks(tracks[id] ?? const [], tombstones[stored] ?? const {}, stored)
          ..episodes = episodes[id] ?? [],
      );
    }
    return media..sort((a, b) => a.key.compareTo(b.key));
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
                total: _i(r['total_episodes']),
                isPrivate: _i(r['private']) != 0,
              ),
              stamps.at('track', stored, 'link'),
            ),
            status: Stamped(_i(r['status']), stamps.at('track', stored, 'status')),
            score: Stamped((r['score'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'score')),
            progress: Stamped((r['last_episode_seen'] as num?)?.toDouble() ?? 0, stamps.at('track', stored, 'progress')),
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

  /// Tracker entries removed here, by media key and tracker.
  Map<String, Map<int, Millis>> _trackTombstones() => trackTombstones(stamps);

  /// Episodes with any state worth syncing: seen, bookmarked, started, in history, or changed (an explicit "unseen"
  /// is a change too). Episodes nobody touched are not synced; each device lists those from the source itself.
  Map<int, List<MediaSyncEpisode>> _readEpisodes(Database db) {
    final rows = db.select('''
      SELECT e.media_id, e.url, e.name, e.episode_number, e.season_number, e.source_order, e.date_upload,
        e.seen, e.bookmark, e.position_ms, e.duration_ms, m.source_id, m.url AS media_url,
        h.last_seen, h.watch_duration_ms
      FROM media_episode e
      JOIN media m ON m._id = e.media_id
      LEFT JOIN media_history h ON h.episode_id = e._id
      WHERE e.seen = 1 OR e.bookmark = 1 OR e.position_ms > 0 OR h._id IS NOT NULL
        OR EXISTS (SELECT 1 FROM media_sync_changes s WHERE s.entity = 'episode'
          AND s.key = m.source_id || char(10) || m.url || char(10) || e.url)
    ''');
    final result = <int, List<MediaSyncEpisode>>{};
    for (final r in rows) {
      final url = r['url'] as String;
      final key = '${_i(r['source_id'])}\n${r['media_url']}\n$url';
      final episode = MediaSyncEpisode(url)
        ..info = MediaSyncEpisodeInfo(
          name: r['name'] as String,
          number: (r['episode_number'] as num?)?.toDouble() ?? -1,
          season: (r['season_number'] as num?)?.toDouble() ?? -1,
          sourceOrder: _i(r['source_order']),
          dateUpload: _i(r['date_upload']),
        )
        ..seen = Stamped(_i(r['seen']) != 0, stamps.at('episode', key, 'seen'))
        ..bookmark = Stamped(_i(r['bookmark']) != 0, stamps.at('episode', key, 'bookmark'));
      episode
        ..position = Stamped(_i(r['position_ms']), stamps.at('episode', key, 'position'))
        ..positionDevice = SyncPositionEntry.deviceFor(_positions[key], episode.position.at, device)
        ..durationMs = _i(r['duration_ms'])
        ..lastSeen = _i(r['last_seen'])
        ..watchMs = _i(r['watch_duration_ms'])
        ..historyCleared = stamps.at('episode', key, 'historyCleared');
      (result[_i(r['media_id'])] ??= []).add(episode);
    }
    for (final list in result.values) {
      list.sort((a, b) => a.url.compareTo(b.url));
    }
    return result;
  }
}

/// Tracker removals in a stamp table (`track` entity keys end in `\n<trackerId>`), by entry key and tracker. Shared
/// with the novels file.
Map<String, Map<int, Millis>> trackTombstones(SyncStampTable stamps) {
  final result = <String, Map<int, Millis>>{};
  for (final e in (stamps.entries['track'] ?? const {}).entries) {
    final deleted = e.value['deleted'];
    final split = e.key.lastIndexOf('\n');
    if (deleted == null || split < 0) continue;
    final trackerId = int.tryParse(e.key.substring(split + 1));
    if (trackerId == null) continue;
    (result[e.key.substring(0, split)] ??= {})[trackerId] = deleted;
  }
  return result;
}

/// This device's media state, as it would be published.
MediaSyncSnapshot mediaSyncSnapshot(Database db, {SyncPositionDevice? device}) =>
    MediaSyncLocalState.read(db, device: device).snapshot;

/// Merges other devices' media snapshots into the database (call inside one transaction) and returns the merged state
/// to publish. Applying the same snapshots again changes nothing.
MediaSyncOutcome applyMediaSync(Database db, List<MediaSyncSnapshot> remotes, {SyncPositionDevice? device}) {
  final local = MediaSyncLocalState.read(db, device: device);
  final merged = MediaSyncMerge.merge([local.snapshot, ...remotes]);
  db.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
  final applier = _MediaApplier(db, local);
  try {
    applier.apply(merged);
  } finally {
    db.execute('UPDATE sync_flags SET suppress = 0 WHERE id = 1');
  }
  return MediaSyncOutcome(applier.report, MediaSyncLocalState.read(db, device: device).snapshot);
}

/// Writes a media merge result into the database where it differs, with the merged times as the change times.
class _MediaApplier {
  _MediaApplier(this.db, this.local);

  final Database db;
  final MediaSyncLocalState local;
  final report = MediaSyncApplyReport();

  void apply(MediaSyncMergeResult result) {
    _applyAliases(result.categoryAliases);
    for (final category in result.snapshot.categories) {
      _applyCategory(category);
    }
    final localMedia = <MediaSyncKey, MediaSyncEntry>{};
    for (final m in local.snapshot.media) {
      localMedia.putIfAbsent(m.key, () => m);
    }
    for (final entry in result.snapshot.media) {
      _applyEntry(entry, localMedia[entry.key]);
    }
  }

  void _stamp(Millis time, String entity, String key, String field) {
    if (time <= 0 || time <= local.stamps.at(entity, key, field)) return;
    db.execute('''
      INSERT INTO media_sync_changes(entity, key, field, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)
    ''', [entity, key, field, time]);
  }

  // Categories.

  void _applyAliases(Map<String, String> aliases) {
    for (final alias in (aliases.keys.toList()..sort())) {
      final canonical = aliases[alias]!;
      final id = local.categoryIds[alias];
      if (id == null || local.categoryIds[canonical] != null) continue;
      db.execute('UPDATE media_category SET sync_uuid = ? WHERE _id = ?', [canonical, id]);
      db.execute("DELETE FROM media_sync_changes WHERE entity = 'category' AND key = ?", [canonical]);
      db.execute("UPDATE media_sync_changes SET key = ? WHERE entity = 'category' AND key = ?", [canonical, alias]);
      local.categoryIds[canonical] = id;
      local.categoryIds.remove(alias);
    }
  }

  void _applyCategory(SyncCategory category) {
    final id = category.id;
    if (category.deleted.value) {
      final rowId = local.categoryIds[id];
      if (rowId != null) {
        db.execute('DELETE FROM media_category WHERE _id = ?', [rowId]);
        local.categoryIds.remove(id);
        report.categoriesChanged++;
      }
      _stamp(category.deleted.at, 'category', id, 'deleted');
      return;
    }
    final rowId = local.categoryIds[id];
    if (rowId != null) {
      final row = db.select('SELECT name, sort, flags FROM media_category WHERE _id = ?', [rowId]).firstOrNull;
      if (row?['name'] != category.name.value ||
          _i(row?['sort']) != category.order.value ||
          _i(row?['flags']) != category.flags.value) {
        db.execute('UPDATE media_category SET name = ?, sort = ?, flags = ? WHERE _id = ?', [
          category.name.value,
          category.order.value,
          category.flags.value,
          rowId,
        ]);
        report.categoriesChanged++;
      }
    } else {
      db.execute('INSERT INTO media_category (name, sort, flags, sync_uuid) VALUES (?, ?, ?, ?)', [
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

  void _applyEntry(MediaSyncEntry entry, MediaSyncEntry? current) {
    final key = entry.key.stored;
    final found = _localId(entry);
    if (found == null) return;
    final (mediaId, everything) = found;
    if (!everything) {
      _applyEpisodes(entry.episodes, mediaId, key);
      return;
    }
    var changed = false;
    final library = entry.library.value;
    if (current == null ||
        swiftJson(current.library.value) != swiftJson(library) ||
        current.episodeFlags.value != entry.episodeFlags.value ||
        current.viewerFlags.value != entry.viewerFlags.value) {
      db.execute('UPDATE media SET favorite = ?, date_added = ?, episode_flags = ?, viewer_flags = ? WHERE _id = ?', [
        library.favorite ? 1 : 0,
        library.dateAdded,
        entry.episodeFlags.value,
        entry.viewerFlags.value,
        mediaId,
      ]);
      changed = current != null;
    }
    _stamp(entry.library.at, 'media', key, 'favorite');
    _stamp(entry.episodeFlags.at, 'media', key, 'episodeFlags');
    _stamp(entry.viewerFlags.at, 'media', key, 'viewerFlags');
    if (_applyCategories(entry.categories.value, mediaId) && current != null) changed = true;
    _stamp(entry.categories.at, 'media', key, 'categories');
    _applyExternalIds(entry.externalIds, mediaId);
    if (changed) report.mediaChanged++;
    for (final track in entry.tracks) {
      final localTrack = current?.tracks.where((t) => t.trackerId == track.trackerId).firstOrNull;
      _applyTrack(track, mediaId, key, localTrack);
    }
    _applyEpisodes(entry.episodes, mediaId, key);
  }

  /// The entry's row here, and whether to take everything about it or only watch state. An entry missing here is
  /// created only if another device has it in its library.
  (int, bool)? _localId(MediaSyncEntry entry) {
    final known = local.mediaIds[entry.key];
    if (known != null) return (known, true);
    final existing = db.select('SELECT _id FROM media WHERE source_id = ? AND url = ?', [entry.key.source, entry.key.url]);
    if (existing.isNotEmpty) return (_i(existing.first['_id']), entry.library.value.favorite);
    if (!entry.library.value.favorite) return null;
    db.execute('''
      INSERT INTO media (kind, source_id, url, title, thumbnail_url, background_url, year, favorite, date_added,
        episode_flags, viewer_flags) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)
    ''', [
      entry.kind >= 0 && entry.kind <= 3 ? entry.kind : 0,
      entry.key.source,
      entry.key.url,
      entry.title.isEmpty ? entry.key.url : entry.title,
      entry.thumbnailUrl,
      entry.backgroundUrl,
      entry.year,
      entry.library.value.dateAdded,
      entry.episodeFlags.value,
      entry.viewerFlags.value,
    ]);
    report.mediaAdded++;
    return (db.lastInsertRowId, true);
  }

  /// Adds external ids this device does not know yet; ids it has are kept.
  void _applyExternalIds(Map<String, String> ids, int mediaId) {
    for (final provider in (ids.keys.toList()..sort())) {
      final value = ids[provider]!;
      if (value.isEmpty) continue;
      db.execute('INSERT OR IGNORE INTO media_external_id (media_id, provider, value) VALUES (?, ?, ?)', [mediaId, provider, value]);
    }
  }

  bool _applyCategories(List<String> ids, int mediaId) {
    final wanted = {for (final id in ids) ?local.categoryIds[id]};
    final current = {
      for (final r in db.select('SELECT category_id FROM media_categories WHERE media_id = ?', [mediaId])) _i(r['category_id']),
    };
    if (wanted.length == current.length && wanted.containsAll(current)) return false;
    db.execute('DELETE FROM media_categories WHERE media_id = ?', [mediaId]);
    for (final categoryId in wanted.toList()..sort()) {
      db.execute('INSERT INTO media_categories (media_id, category_id) VALUES (?, ?)', [mediaId, categoryId]);
    }
    return true;
  }

  // Tracking.

  void _applyTrack(MediaSyncTrack track, int mediaId, String key, MediaSyncTrack? entry) {
    final trackKey = '$key\n${track.trackerId}';
    if (track.deleted.value) {
      db.execute('DELETE FROM media_track WHERE media_id = ? AND tracker_id = ?', [mediaId, track.trackerId]);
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
        INSERT INTO media_track (media_id, tracker_id, remote_id, library_id, title, last_episode_seen, total_episodes,
          status, score, remote_url, start_date, finish_date, private) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        mediaId,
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

  // Episodes.

  /// An episode not here yet is created from its synced details, so its state and history arrive now (`date_fetch`
  /// = 0: it never shows as new in Updates).
  void _applyEpisodes(List<MediaSyncEpisode> episodes, int mediaId, String key) {
    if (episodes.isEmpty) return;
    _createMissingEpisodes(episodes, mediaId);
    final rows = db.select('''
      SELECT e._id, e.url, e.seen, e.bookmark, e.position_ms, e.duration_ms, h._id AS history_id,
        h.last_seen, h.watch_duration_ms
      FROM media_episode e LEFT JOIN media_history h ON h.episode_id = e._id
      WHERE e.media_id = ?
    ''', [mediaId]);
    final byUrl = <String, Row>{};
    for (final r in rows) {
      byUrl.putIfAbsent(r['url'] as String, () => r);
    }
    for (final episode in episodes) {
      final row = byUrl[episode.url];
      if (row == null) continue;
      final id = _i(row['_id']);
      var changed = false;
      final seen = _i(row['seen']) != 0;
      final bookmark = _i(row['bookmark']) != 0;
      final position = _i(row['position_ms']);
      final duration = _i(row['duration_ms']);
      final wantedDuration = duration > episode.durationMs ? duration : episode.durationMs;
      if (seen != episode.seen.value ||
          bookmark != episode.bookmark.value ||
          position != episode.position.value ||
          duration != wantedDuration) {
        db.execute('UPDATE media_episode SET seen = ?, bookmark = ?, position_ms = ?, duration_ms = ? WHERE _id = ?', [
          episode.seen.value ? 1 : 0,
          episode.bookmark.value ? 1 : 0,
          episode.position.value,
          wantedDuration,
          id,
        ]);
        changed = seen != episode.seen.value || bookmark != episode.bookmark.value || position != episode.position.value;
      }
      if (_applyHistory(episode, row, id)) changed = true;
      if (changed) report.episodesChanged++;
      final episodeKey = '$key\n${episode.url}';
      _recordPositionDevice(episode, episodeKey);
      _stamp(episode.seen.at, 'episode', episodeKey, 'seen');
      _stamp(episode.bookmark.at, 'episode', episodeKey, 'bookmark');
      _stamp(episode.position.at, 'episode', episodeKey, 'position');
      _stamp(episode.historyCleared, 'episode', episodeKey, 'historyCleared');
    }
  }

  /// Another device's newer position: remember which device, so this one can say so.
  void _recordPositionDevice(MediaSyncEpisode episode, String key) {
    if (episode.position.at <= local.stamps.at('episode', key, 'position')) return;
    final device = episode.positionDevice;
    db.execute('''
      INSERT INTO media_sync_position_devices(key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET device_id = excluded.device_id, device_name = excluded.device_name,
        updated_at = excluded.updated_at
    ''', [key, device?.id ?? '', device?.name ?? '', episode.position.at]);
  }

  void _createMissingEpisodes(List<MediaSyncEpisode> episodes, int mediaId) {
    final existing = {for (final r in db.select('SELECT url FROM media_episode WHERE media_id = ?', [mediaId])) r['url'] as String};
    for (final episode in episodes) {
      final info = episode.info;
      if (info == null || existing.contains(episode.url)) continue;
      db.execute('''
        INSERT INTO media_episode (media_id, url, name, episode_number, season_number, source_order, date_upload)
        VALUES (?, ?, ?, ?, ?, ?, ?)
      ''', [mediaId, episode.url, info.name, info.number, info.season, info.sourceOrder, info.dateUpload]);
    }
  }

  bool _applyHistory(MediaSyncEpisode episode, Row row, int episodeId) {
    final historyId = row['history_id'];
    if (!episode.hasHistory) {
      if (historyId == null) return false;
      db.execute('DELETE FROM media_history WHERE episode_id = ?', [episodeId]);
      return true;
    }
    if (historyId != null && _i(row['last_seen']) == episode.lastSeen && _i(row['watch_duration_ms']) == episode.watchMs) {
      return false;
    }
    db.execute('''
      INSERT INTO media_history (episode_id, last_seen, watch_duration_ms) VALUES (?, ?, ?)
      ON CONFLICT(episode_id) DO UPDATE SET
        last_seen = excluded.last_seen,
        watch_duration_ms = excluded.watch_duration_ms
    ''', [episodeId, episode.lastSeen, episode.watchMs]);
    return true;
  }
}
