/// Reads this device's library, progress and categories as contract rows (iOS `MangaData/Cloud/CloudLocalRows.swift`
/// and the reading half of `CloudNovels.swift`).
///
/// A row's `updated_at` is the latest change time of the fields it carries, from the folder sync's change tracking
/// (`sync_changes`, `media_sync_changes`, `novel_sync_changes`), on this device's clock. Data from before change
/// tracking has no stamps; it falls back to the date added or the last read, so it still syncs, and loses to anything
/// newer. No Flutter imports.
library;

import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';
import 'cloud_json.dart';
import 'cloud_row.dart';

int? _int(Object? v) => v == null ? null : (v as num).toInt();
double? _double(Object? v) => v == null ? null : (v as num).toDouble();
bool _bool(Object? v) => v != null && (v as num) != 0;

/// The novel kinds as account sync names them (`NovelKind.syncName`): web 0, light 1, book 2.
const novelSyncNames = ['web', 'light', 'book'];

class CloudLocalReader {
  CloudLocalReader(this.db);

  final Database db;

  /// Tracker ids (`BackupFieldPlan.TrackerID`): MyAnimeList 1, AniList 2.
  static const myAnimeListId = 1;
  static const aniListId = 2;
  static const externalProviders = ['anilist', 'mal', 'tmdb', 'imdb'];
  static const novelExternalProviders = ['anilist', 'mal', 'hardcover', 'openlibrary', 'isbn'];

  // Library.

  /// Manga in the library, removed from it (a `favorite` change without the flag), or with reading progress.
  List<CloudRow> mangaLibrary({int? source, String? url, Millis? sinceLocal}) {
    final filters = <String>[];
    final args = <Object?>[];
    if (source != null && url != null) {
      filters.add('m.source = ? AND m.url = ?');
      args.addAll([source, url]);
    }
    const key = 'm.source || char(10) || m.url';
    final rows = db.select('''
      SELECT * FROM (
        SELECT m._id, m.source, m.url, m.title, m.thumbnail_url, m.favorite, m.date_added, m.pinned_at,
          (SELECT MAX(s.updated_at) FROM sync_changes s WHERE s.entity = 'manga' AND s.key = $key
            AND s.field IN ('favorite', 'categories', 'pinned')) AS stamp
        FROM mangas m
        WHERE ${[...filters, '1'].join(' AND ')} AND (m.favorite = 1
          OR EXISTS (SELECT 1 FROM sync_changes s WHERE s.entity = 'manga' AND s.key = $key AND s.field = 'favorite')
          OR EXISTS (SELECT 1 FROM chapters c WHERE c.manga_id = m._id AND (c.read = 1 OR c.last_page_read > 0)))
      ) WHERE ? IS NULL OR COALESCE(stamp, date_added, 0) > ?
    ''', [...args, sinceLocal, sinceLocal]);
    if (rows.isEmpty) return const [];
    final single = source != null ? _int(rows.first['_id']) : null;
    final categories = _categoriesOf('mangas_categories', 'manga_id', 'categories', CloudKeys.mangaCategoryKind, single);
    final ids = _mangaExternalIds(single);
    return [
      for (final row in rows)
        _libraryRow(
          id: _int(row['_id'])!,
          itemKey: CloudKeys.manga(_int(row['source'])!, row['url'] as String),
          kind: 'manga',
          source: _int(row['source'])!,
          url: row['url'] as String,
          title: row['title'] as String? ?? '',
          cover: row['thumbnail_url'] as String?,
          favorite: _bool(row['favorite']),
          pinnedAt: _int(row['pinned_at']) ?? 0,
          dateAdded: _int(row['date_added']) ?? 0,
          stamp: _int(row['stamp']),
          categories: categories,
          ids: ids,
        ),
    ];
  }

  CloudRow _libraryRow({
    required int id,
    required String itemKey,
    required String kind,
    required int source,
    required String url,
    required String title,
    required String? cover,
    required bool favorite,
    required int pinnedAt,
    required int dateAdded,
    required int? stamp,
    required Map<int, List<String>> categories,
    required Map<int, JsonMap> ids,
    JsonMap extra = const {},
  }) {
    final data = <String, Object?>{
      'title': title,
      'cover': cover,
      'source_id': '$source',
      'url': url,
      ...extra,
      'favorite': favorite,
      'pinned_at': LibraryPins.rowField(pinnedAt: pinnedAt, favorite: favorite),
      'categories': categories[id] ?? const <String>[],
      'external_ids': ids[id] ?? const <String, Object?>{},
      if (dateAdded > 0) 'added_at': CloudTime.format(dateAdded),
    };
    return CloudRow(
      table: CloudTable.library,
      itemKey: itemKey,
      kind: kind,
      data: data,
      updatedAt: stamp ?? dateAdded,
    );
  }

  Map<int, List<String>> _categoriesOf(String link, String column, String table, String kind, int? id) {
    final rows = db.select('''
      SELECT l.$column AS owner, c.name FROM $link l JOIN $table c ON c._id = l.category_id
      WHERE ? IS NULL OR l.$column = ? ORDER BY c.sort
    ''', [id, id]);
    final result = <int, List<String>>{};
    for (final row in rows) {
      result.putIfAbsent(_int(row['owner'])!, () => []).add(CloudKeys.category(kind, row['name'] as String));
    }
    return result;
  }

  /// MyAnimeList and AniList ids from the manga's tracker entries.
  Map<int, JsonMap> _mangaExternalIds(int? mangaId) {
    final rows = db.select('''
      SELECT manga_id, sync_id, remote_id FROM manga_sync
      WHERE sync_id IN ($myAnimeListId, $aniListId) AND remote_id > 0 AND (? IS NULL OR manga_id = ?)
    ''', [mangaId, mangaId]);
    final result = <int, JsonMap>{};
    for (final row in rows) {
      final name = _int(row['sync_id']) == aniListId ? 'anilist' : 'mal';
      result.putIfAbsent(_int(row['manga_id'])!, () => {})[name] = '${_int(row['remote_id'])}';
    }
    return result;
  }

  Map<int, JsonMap> _externalIds(String table, String column, List<String> providers, int? id) {
    final list = providers.map((p) => "'$p'").join(', ');
    final rows = db.select('''
      SELECT $column AS owner, provider, value FROM $table
      WHERE provider IN ($list) AND (? IS NULL OR $column = ?)
    ''', [id, id]);
    final result = <int, JsonMap>{};
    for (final row in rows) {
      result.putIfAbsent(_int(row['owner'])!, () => {})[row['provider'] as String] = row['value'] as String;
    }
    return result;
  }

  /// Anime, movies and TV in the library, removed from it, or with watch progress.
  List<CloudRow> mediaLibrary({int? source, String? url, Millis? sinceLocal}) {
    final filters = <String>[];
    final args = <Object?>[];
    if (source != null && url != null) {
      filters.add('m.source_id = ? AND m.url = ?');
      args.addAll([source, url]);
    }
    const key = 'm.source_id || char(10) || m.url';
    final rows = db.select('''
      SELECT * FROM (
        SELECT m._id, m.kind, m.source_id, m.url, m.title, m.thumbnail_url, m.favorite, m.date_added, m.pinned_at,
          (SELECT MAX(s.updated_at) FROM media_sync_changes s WHERE s.entity = 'media' AND s.key = $key
            AND s.field IN ('favorite', 'categories', 'pinned')) AS stamp
        FROM media m
        WHERE ${[...filters, '1'].join(' AND ')} AND (m.favorite = 1
          OR EXISTS (SELECT 1 FROM media_sync_changes s WHERE s.entity = 'media' AND s.key = $key AND s.field = 'favorite')
          OR EXISTS (SELECT 1 FROM media_episode e WHERE e.media_id = m._id AND (e.seen = 1 OR e.position_ms > 0)))
      ) WHERE ? IS NULL OR COALESCE(stamp, date_added, 0) > ?
    ''', [...args, sinceLocal, sinceLocal]);
    if (rows.isEmpty) return const [];
    final single = source != null ? _int(rows.first['_id']) : null;
    final categories =
        _categoriesOf('media_categories', 'media_id', 'media_category', CloudKeys.mediaCategoryKind, single);
    final ids = _externalIds('media_external_id', 'media_id', externalProviders, single);
    return [
      for (final row in rows)
        _libraryRow(
          id: _int(row['_id'])!,
          itemKey: CloudKeys.media(_int(row['source_id'])!, row['url'] as String),
          kind: CloudKeys.kindOf(CloudMediaKind.fromCode(_int(row['kind']))),
          source: _int(row['source_id'])!,
          url: row['url'] as String,
          title: row['title'] as String? ?? '',
          cover: row['thumbnail_url'] as String?,
          favorite: _bool(row['favorite']),
          pinnedAt: _int(row['pinned_at']) ?? 0,
          dateAdded: _int(row['date_added']) ?? 0,
          stamp: _int(row['stamp']),
          categories: categories,
          ids: ids,
        ),
    ];
  }

  /// Novels in the library, removed from it, or with reading progress.
  List<CloudRow> novelLibrary({int? source, String? url, Millis? sinceLocal}) {
    final filters = <String>[];
    final args = <Object?>[];
    if (source != null && url != null) {
      filters.add('n.source_id = ? AND n.url = ?');
      args.addAll([source, url]);
    }
    const key = 'n.source_id || char(10) || n.url';
    final rows = db.select('''
      SELECT * FROM (
        SELECT n._id, n.source_id, n.url, n.kind, n.title, n.cover_url, n.favorite, n.date_added, n.pinned_at,
          (SELECT MAX(s.updated_at) FROM novel_sync_changes s WHERE s.entity = 'novel' AND s.key = $key
            AND s.field IN ('favorite', 'categories', 'pinned')) AS stamp
        FROM novel n
        WHERE ${[...filters, '1'].join(' AND ')} AND (n.favorite = 1
          OR EXISTS (SELECT 1 FROM novel_sync_changes s WHERE s.entity = 'novel' AND s.key = $key AND s.field = 'favorite')
          OR EXISTS (SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id
            AND (c.read = 1 OR c.progress > 0 OR c.locator IS NOT NULL)))
      ) WHERE ? IS NULL OR COALESCE(stamp, date_added, 0) > ?
    ''', [...args, sinceLocal, sinceLocal]);
    if (rows.isEmpty) return const [];
    final single = source != null ? _int(rows.first['_id']) : null;
    final categories =
        _categoriesOf('novel_categories', 'novel_id', 'novel_category', CloudKeys.novelCategoryKind, single);
    final ids = _externalIds('novel_external_id', 'novel_id', novelExternalProviders, single);
    return [
      for (final row in rows)
        _libraryRow(
          id: _int(row['_id'])!,
          itemKey: CloudKeys.novel(_int(row['source_id'])!, row['url'] as String),
          kind: 'novel',
          source: _int(row['source_id'])!,
          url: row['url'] as String,
          title: row['title'] as String? ?? '',
          cover: remoteCover(row['cover_url'] as String?),
          favorite: _bool(row['favorite']),
          pinnedAt: _int(row['pinned_at']) ?? 0,
          dateAdded: _int(row['date_added']) ?? 0,
          stamp: _int(row['stamp']),
          categories: categories,
          ids: ids,
          extra: {'novel_kind': novelSyncNames[(_int(row['kind']) ?? 0).clamp(0, 2)]},
        ),
    ];
  }

  /// A cover that is a web address; a local file path never syncs.
  static String? remoteCover(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('/') || trimmed.startsWith('~') || trimmed.toLowerCase().startsWith('file:')) return null;
    return trimmed;
  }

  // Progress.

  /// Chapters read, started, opened (a history entry), or marked unread after being read.
  List<CloudRow> chapterProgress({int? mangaId, Millis? sinceLocal}) {
    const key = 'm.source || char(10) || m.url || char(10) || c.url';
    const stamped = "s.entity = 'chapter' AND s.key = $key AND s.field IN ('read', 'lastPage')";
    final rows = db.select('''
      SELECT * FROM (
        SELECT m.source, m.url AS manga_url, c.url, c.name, c.read, c.last_page_read, c.chapter_number,
          (SELECT MAX(s.updated_at) FROM sync_changes s WHERE $stamped) AS stamp,
          (SELECT h.history_last_read FROM history h WHERE h.history_chapter_id = c._id) AS last_read
        FROM chapters c JOIN mangas m ON m._id = c.manga_id
        WHERE (? IS NULL OR c.manga_id = ?)
          AND (c.read = 1 OR c.last_page_read > 0 OR EXISTS (SELECT 1 FROM sync_changes s WHERE $stamped)
            OR EXISTS (SELECT 1 FROM history h WHERE h.history_chapter_id = c._id AND h.history_last_read > 0))
      ) WHERE ? IS NULL OR MAX(COALESCE(stamp, 0), COALESCE(last_read, 0)) > ?
    ''', [mangaId, mangaId, sinceLocal, sinceLocal]);
    return [
      for (final row in rows)
        () {
          final stamp = _int(row['stamp']);
          final rawLast = _int(row['last_read']);
          final lastRead = rawLast != null && rawLast > 0 ? rawLast : null;
          return CloudRow(
            table: CloudTable.progress,
            itemKey: CloudKeys.manga(_int(row['source'])!, row['manga_url'] as String),
            unitKey: CloudKeys.chapter(row['url'] as String),
            data: {
              'read': _bool(row['read']),
              'last_page': (_int(row['last_page_read']) ?? 0).toDouble(),
              'chapter_number': _double(row['chapter_number']) ?? -1,
              'name': row['name'] as String? ?? '',
              if (lastRead != null) 'read_at': lastRead.toDouble(),
            },
            updatedAt: math.max(stamp ?? 0, lastRead ?? 0),
          );
        }(),
    ];
  }

  /// Episodes watched, started, opened, or marked unwatched; one row per episode key (sub, dub and mirrors share
  /// one), from the one changed last.
  List<CloudRow> episodeProgress({int? mediaId, Millis? sinceLocal}) {
    const key = 'm.source_id || char(10) || m.url || char(10) || e.url';
    const stamped = "s.entity = 'episode' AND s.key = $key AND s.field IN ('seen', 'position')";
    final rows = db.select('''
      SELECT * FROM (
        SELECT m.kind, m.source_id, m.url AS media_url, m.season_number AS media_season, e.url, e.name, e.seen,
          e.position_ms, e.duration_ms, e.episode_number, e.season_number,
          (SELECT MAX(s.updated_at) FROM media_sync_changes s WHERE $stamped) AS stamp,
          (SELECT h.last_seen FROM media_history h WHERE h.episode_id = e._id) AS last_seen
        FROM media_episode e JOIN media m ON m._id = e.media_id
        WHERE (? IS NULL OR e.media_id = ?)
          AND (e.seen = 1 OR e.position_ms > 0 OR EXISTS (SELECT 1 FROM media_sync_changes s WHERE $stamped)
            OR EXISTS (SELECT 1 FROM media_history h WHERE h.episode_id = e._id AND h.last_seen > 0))
      ) WHERE ? IS NULL OR MAX(COALESCE(stamp, 0), COALESCE(last_seen, 0)) > ?
    ''', [mediaId, mediaId, sinceLocal, sinceLocal]);
    final best = <String, CloudRow>{};
    final order = <String>[];
    for (final row in rows) {
      final kind = CloudMediaKind.fromCode(_int(row['kind']));
      final number = _double(row['episode_number']) ?? -1;
      final unit = CloudKeys.episode(
        kind: kind,
        season: _double(row['season_number']) ?? -1,
        mediaSeason: _double(row['media_season']) ?? -1,
        number: number,
      );
      if (unit == null) continue;
      final stamp = _int(row['stamp']);
      final rawSeen = _int(row['last_seen']);
      final lastSeen = rawSeen != null && rawSeen > 0 ? rawSeen : null;
      final resolvedSeason = kind == CloudMediaKind.movie ? 0 : int.tryParse(unit.split(':')[1]) ?? 1;
      final candidate = CloudRow(
        table: CloudTable.progress,
        itemKey: CloudKeys.media(_int(row['source_id'])!, row['media_url'] as String),
        unitKey: unit,
        data: {
          'watched': _bool(row['seen']),
          'position_ms': (_int(row['position_ms']) ?? 0).toDouble(),
          'duration_ms': (_int(row['duration_ms']) ?? 0).toDouble(),
          'episode_number': kind == CloudMediaKind.movie ? 1.0 : number,
          'season': resolvedSeason.toDouble(),
          'name': row['name'] as String? ?? '',
          if (lastSeen != null) 'seen_at': lastSeen.toDouble(),
        },
        updatedAt: math.max(stamp ?? 0, lastSeen ?? 0),
      );
      final current = best[candidate.key];
      if (current == null) {
        best[candidate.key] = candidate;
        order.add(candidate.key);
      } else if (candidate.updatedAt > current.updatedAt ||
          (candidate.updatedAt == current.updatedAt && candidate.positionMs > current.positionMs)) {
        best[candidate.key] = candidate;
      }
    }
    return [for (final key in order) best[key]!];
  }

  /// Novel chapters read, started, opened, or changed.
  List<CloudRow> novelProgress({int? novelId, Millis? sinceLocal}) {
    const key = 'n.source_id || char(10) || n.url || char(10) || c.url';
    const stamped = "s.entity = 'chapter' AND s.key = $key AND s.field IN ('read', 'locator')";
    final rows = db.select('''
      SELECT * FROM (
        SELECT n.source_id, n.url AS novel_url, c.url, c.name, c.number, c.read, c.locator, c.progress,
          (SELECT MAX(s.updated_at) FROM novel_sync_changes s WHERE $stamped) AS stamp,
          (SELECT h.last_read FROM novel_history h WHERE h.chapter_id = c._id) AS last_read
        FROM novel_chapter c JOIN novel n ON n._id = c.novel_id
        WHERE (? IS NULL OR c.novel_id = ?)
          AND (c.read = 1 OR c.progress > 0 OR c.locator IS NOT NULL
            OR EXISTS (SELECT 1 FROM novel_sync_changes s WHERE $stamped)
            OR EXISTS (SELECT 1 FROM novel_history h WHERE h.chapter_id = c._id AND h.last_read > 0))
      ) WHERE ? IS NULL OR MAX(COALESCE(stamp, 0), COALESCE(last_read, 0)) > ?
    ''', [novelId, novelId, sinceLocal, sinceLocal]);
    return [
      for (final row in rows)
        () {
          final stamp = _int(row['stamp']);
          final rawLast = _int(row['last_read']);
          final lastRead = rawLast != null && rawLast > 0 ? rawLast : null;
          final progress = _double(row['progress']) ?? 0;
          return CloudRow(
            table: CloudTable.progress,
            itemKey: CloudKeys.novel(_int(row['source_id'])!, row['novel_url'] as String),
            unitKey: CloudKeys.chapter(row['url'] as String),
            data: {
              'read': _bool(row['read']),
              'locator': row['locator'] as String? ?? '',
              'progress': progress,
              'position_ms': positionMs(progress),
              'chapter_number': _double(row['number']) ?? -1,
              'name': row['name'] as String? ?? '',
              if (lastRead != null) 'read_at': lastRead.toDouble(),
            },
            updatedAt: math.max(stamp ?? 0, lastRead ?? 0),
          );
        }(),
    ];
  }

  /// `round(progress × 1,000,000)`.
  static double positionMs(double progress) => (progress.clamp(0, 1) * 1000000).roundToDouble();

  // Categories.

  /// Manga, media and novel categories, and tombstones for names deleted or renamed here.
  List<CloudRow> categories() {
    final rows = <String, CloudRow>{};
    void add(CloudRow row) {
      final current = rows[row.key];
      if (current == null) {
        rows[row.key] = row;
      } else if (current.deleted == row.deleted) {
        // Between two of a kind, the later change.
        if (row.updatedAt > current.updatedAt) rows[row.key] = row;
      } else {
        // A live category beats a tombstone of the same name.
        final live = (current.deleted ? row : current).copy(updatedAt: math.max(current.updatedAt, row.updatedAt));
        rows[row.key] = live;
      }
    }

    for (final (table, changes, kind) in const [
      ('categories', 'sync_changes', CloudKeys.mangaCategoryKind),
      ('media_category', 'media_sync_changes', CloudKeys.mediaCategoryKind),
      ('novel_category', 'novel_sync_changes', CloudKeys.novelCategoryKind),
    ]) {
      final live = db.select('''
        SELECT c.name, c.sort, ${table == 'media_category' ? 'c.section' : 'NULL'} AS section,
          (SELECT MAX(s.updated_at) FROM $changes s WHERE s.entity = 'category' AND s.key = c.sync_uuid
            AND s.field IN ('name', 'order'${table == 'media_category' ? ", 'section'" : ''})) AS stamp
        FROM $table c
      ''');
      for (final row in live) {
        final name = row['name'] as String;
        add(CloudRow(
          table: CloudTable.categories,
          categoryKey: CloudKeys.category(kind, name),
          data: {
            'name': name,
            'order': (_int(row['sort']) ?? 0).toDouble(),
            'kind': kind,
            // Media categories always write their library: `anime`, `movies` or `""` (shared).
            if (table == 'media_category') 'section': MediaCategorySection.parse(row['section'] as String?)?.name ?? '',
          },
          updatedAt: _int(row['stamp']) ?? 0,
        ));
      }
    }
    for (final row in db.select('SELECT kind, name, updated_at FROM cloud_sync_category_tombstones')) {
      final kind = row['kind'] as String;
      final name = row['name'] as String;
      add(CloudRow(
        table: CloudTable.categories,
        categoryKey: CloudKeys.category(kind, name),
        data: {'name': name, 'kind': kind},
        updatedAt: _int(row['updated_at'])!,
        deleted: true,
      ));
    }
    return rows.values.toList()..sort((a, b) => a.categoryKey.compareTo(b.categoryKey));
  }

  // One row.

  /// This device's version of the row [incoming] names, on this device's clock; null when there is none.
  CloudRow? local(CloudRow incoming, Map<String, CloudRow> categories) {
    switch (incoming.table) {
      case CloudTable.categories:
        return categories[incoming.categoryKey];
      case CloudTable.library:
        final novel = CloudKeys.parseNovel(incoming.itemKey);
        if (novel != null) return novelLibrary(source: novel.source, url: novel.url).firstOrNull;
        final item = CloudKeys.parseItem(incoming.itemKey);
        if (item == null) return null;
        return item.manga
            ? mangaLibrary(source: item.source, url: item.url).firstOrNull
            : mediaLibrary(source: item.source, url: item.url).firstOrNull;
      case CloudTable.progress:
        final novel = CloudKeys.parseNovel(incoming.itemKey);
        if (novel != null) {
          final id = novelId(novel.source, novel.url);
          if (id == null) return null;
          return novelProgress(novelId: id).where((r) => r.unitKey == incoming.unitKey).firstOrNull;
        }
        final item = CloudKeys.parseItem(incoming.itemKey);
        if (item == null) return null;
        if (item.manga) {
          final id = mangaId(item.source, item.url);
          if (id == null) return null;
          return chapterProgress(mangaId: id).where((r) => r.unitKey == incoming.unitKey).firstOrNull;
        }
        final id = mediaId(item.source, item.url);
        if (id == null) return null;
        return episodeProgress(mediaId: id).where((r) => r.unitKey == incoming.unitKey).firstOrNull;
    }
  }

  int? _id(String sql, List<Object?> args) {
    final rows = db.select(sql, args);
    return rows.isEmpty ? null : _int(rows.first.values.first);
  }

  int? mangaId(int source, String url) => _id('SELECT _id FROM mangas WHERE source = ? AND url = ?', [source, url]);
  int? mediaId(int source, String url) => _id('SELECT _id FROM media WHERE source_id = ? AND url = ?', [source, url]);
  int? novelId(int source, String url) => _id('SELECT _id FROM novel WHERE source_id = ? AND url = ?', [source, url]);
}
