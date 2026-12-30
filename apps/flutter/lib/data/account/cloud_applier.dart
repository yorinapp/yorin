/// Writes pulled rows that win the merge into the app's tables, and keeps `cloud_sync_rows`, the server's last known
/// copy of each row (iOS `MangaData/Cloud/AppDatabase+CloudSync.swift` and the applying half of `CloudNovels.swift`).
/// No Flutter imports.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';
import 'cloud_json.dart';
import 'cloud_local_reader.dart';
import 'cloud_row.dart';
import 'cloud_sync_engine.dart';

int? _int(Object? v) => v == null ? null : (v as num).toInt();
int _b(bool v) => v ? 1 : 0;

/// `cloud_sync_rows`: the server's last known copy of each row.
abstract final class CloudKnownRows {
  static String _id(CloudTable table, String key) => '${table.name}\u0001$key';

  static Map<String, CloudRow> read(Database db) {
    final out = <String, CloudRow>{};
    for (final row in db.select('SELECT tbl, key, updated_at, deleted, kind, data FROM cloud_sync_rows')) {
      final parsed = _parse(row);
      if (parsed != null) out[_id(parsed.table, parsed.key)] = parsed;
    }
    return out;
  }

  static CloudRow? lookup(Map<String, CloudRow> known, CloudTable table, String key) => known[_id(table, key)];

  /// The server's copy of one row, read from the table.
  static CloudRow? find(Database db, CloudTable table, String key) {
    final rows = db.select(
      'SELECT tbl, key, updated_at, deleted, kind, data FROM cloud_sync_rows WHERE tbl = ? AND key = ?',
      [table.name, key],
    );
    return rows.isEmpty ? null : _parse(rows.first);
  }

  static List<CloudRow> pending(Database db) => db
      .select('SELECT tbl, key, updated_at, deleted, kind, data FROM cloud_sync_rows WHERE pending = 1')
      .map(_parse)
      .whereType<CloudRow>()
      .toList();

  static int pendingCount(Database db) =>
      _int(db.select('SELECT COUNT(*) AS n FROM cloud_sync_rows WHERE pending = 1').first['n']) ?? 0;

  static JsonMap? data(CloudTable table, String key, Database db) {
    final rows = db.select('SELECT data FROM cloud_sync_rows WHERE tbl = ? AND key = ?', [table.name, key]);
    if (rows.isEmpty) return null;
    try {
      return Cj.object(jsonDecode(rows.first['data'] as String? ?? '{}'));
    } on FormatException {
      return null;
    }
  }

  static CloudRow? _parse(Row row) {
    final table = CloudTable.fromName(row['tbl'] as String?);
    if (table == null) return null;
    final key = row['key'] as String;
    JsonMap data;
    try {
      data = Map.of(Cj.object(jsonDecode(row['data'] as String? ?? '{}')) ?? const {});
    } on FormatException {
      data = {};
    }
    final parsed = CloudRow(
      table: table,
      kind: row['kind'] as String?,
      data: data,
      updatedAt: _int(row['updated_at'])!,
      deleted: (_int(row['deleted']) ?? 0) != 0,
    );
    switch (table) {
      case CloudTable.library:
        parsed.itemKey = key;
      case CloudTable.categories:
        parsed.categoryKey = key;
      case CloudTable.progress:
        final split = key.indexOf('\n');
        if (split < 0) return null;
        parsed
          ..itemKey = key.substring(0, split)
          ..unitKey = key.substring(split + 1);
    }
    return parsed;
  }

  static void store(CloudRow row, {required bool pending, required Database db}) {
    db.execute('''
      INSERT INTO cloud_sync_rows(tbl, key, updated_at, deleted, kind, data, pending) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(tbl, key) DO UPDATE SET updated_at = excluded.updated_at, deleted = excluded.deleted,
        kind = excluded.kind, data = excluded.data, pending = excluded.pending
    ''', [row.table.name, row.key, row.updatedAt, _b(row.deleted), row.kind, Cj.encode(row.data), _b(pending)]);
  }
}

/// Which novel source ids hold whole books (imported files, Project Gutenberg, OPDS servers) rather than web novels
/// (iOS `NovelBookSources`). The app registers its book servers; account sync reads this to give a novel it
/// creates from another device's row the right kind.
abstract final class NovelBookSources {
  static final _registered = <int>{};

  /// `md5("novel/local")` and `md5("novel/gutenberg")`.
  static final localSourceId = sourceIdForKey('novel/local');
  static final gutenbergSourceId = sourceIdForKey('novel/gutenberg');

  static int sourceIdForKey(String key) {
    final digest = md5.convert(utf8.encode(key)).bytes;
    var high = 0;
    for (var i = 0; i < 8; i++) {
      high = (high << 8) | digest[i];
    }
    return high & 0x7FFFFFFFFFFFFFFF;
  }

  static void register(Iterable<int> ids) => _registered.addAll(ids);

  /// The ids registered so far (a copy, to hand to a background isolate).
  static Set<int> get registered => {..._registered};

  static bool contains(int id) => id == localSourceId || id == gutenbergSourceId || _registered.contains(id);

  /// The kind code (0 web, 1 light, 2 book) of a novel an account-sync row creates.
  static int inferredKind({String? declared, required int sourceId, required String url, int? siblingKind}) {
    if (declared != null) {
      final index = novelSyncNames.indexOf(declared.toLowerCase());
      if (index >= 0) return index;
    }
    if (url.startsWith('sha256:') || contains(sourceId)) return 2;
    return siblingKind ?? 0;
  }
}

/// Writes pulled rows that win the merge into the app's tables.
class CloudApplier {
  CloudApplier(this.db, this.offset, {this.remember = true}) : reader = CloudLocalReader(db) {
    for (final row in reader.categories()) {
      _categories.putIfAbsent(row.key, () => row);
    }
  }

  final Database db;
  final Millis offset;

  /// Whether applied rows are kept as the server's copy (`cloud_sync_rows`). Folder sync passes false: its rows
  /// are not the server's, and a row that has to wait is simply read again from the file next time.
  final bool remember;
  final CloudLocalReader reader;
  final report = CloudApplyReport();

  /// This device's category rows by key, kept current as rows are applied.
  final _categories = <String, CloudRow>{};

  void withSuppressedTracking(void Function() body) {
    db.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
    try {
      body();
    } finally {
      db.execute('UPDATE sync_flags SET suppress = 0 WHERE id = 1');
    }
  }

  void merge(CloudRow incoming) {
    final found = reader.local(incoming, _categories);
    final local = found?.copy(updatedAt: found.updatedAt + offset);
    var pending = false;
    var known = incoming;
    if (CloudMerge.incomingWins(local, incoming)) {
      report.wrote = true;
      pending = !_apply(incoming);
      // The history time just written counts as a local change (on the sending device's clock); remembering the
      // copy at that time too keeps the row from being pushed straight back.
      final history = historyTime(incoming);
      if (!pending && history != null) {
        known = incoming.copy(updatedAt: math.max(incoming.updatedAt, history + offset));
      }
    }
    if (remember) CloudKnownRows.store(known, pending: pending, db: db);
  }

  /// A progress row's `read_at` / `seen_at`.
  static Millis? historyTime(CloudRow row) {
    if (row.table != CloudTable.progress || row.deleted) return null;
    final time = Cj.integer(row.data['read_at'] ?? row.data['seen_at']);
    return time != null && time > 0 ? time : null;
  }

  /// The server's time on this device's clock, for the change stamps.
  Millis localTime(CloudRow row) => math.max(1, row.updatedAt - offset);

  /// Returns false when the row has to wait (its title, chapter or episode isn't here).
  bool _apply(CloudRow row) {
    switch (row.table) {
      case CloudTable.categories:
        _applyCategory(row);
        return true;
      case CloudTable.library:
        final novel = CloudKeys.parseNovel(row.itemKey);
        if (novel != null) {
          _applyNovelLibrary(row, novel.source, novel.url);
          return true;
        }
        final item = CloudKeys.parseItem(row.itemKey);
        if (item == null) return true;
        item.manga ? _applyMangaLibrary(row, item.source, item.url) : _applyMediaLibrary(row, item.source, item.url);
        return true;
      case CloudTable.progress:
        final novel = CloudKeys.parseNovel(row.itemKey);
        if (novel != null) return _applyNovelChapter(row, novel.source, novel.url);
        final item = CloudKeys.parseItem(row.itemKey);
        if (item == null) return true;
        return item.manga ? _applyChapter(row, item.source, item.url) : _applyEpisode(row, item.source, item.url);
    }
  }

  void stamp(String changes, String entity, String key, String field, Millis time) {
    db.execute('''
      INSERT INTO $changes(entity, key, field, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)
    ''', [entity, key, field, time]);
  }

  /// A winning library row's pin (`syncPinnedAt`): its value when it has the field, else the local one; never pinned
  /// out of the library.
  void _applyPin(CloudRow row, String table, int id, bool favorite, String changes, String entity, String key, int time) {
    final current = db.select('SELECT pinned_at FROM $table WHERE _id = ?', [id]).firstOrNull;
    final local = _int(current?['pinned_at']) ?? 0;
    final pin = LibraryPins.synced(local: local, favorite: favorite, data: row.data);
    if (pin != local) db.execute('UPDATE $table SET pinned_at = ? WHERE _id = ?', [pin, id]);
    if (row.data.containsKey('pinned_at')) stamp(changes, entity, key, 'pinned', time);
  }

  // Categories.

  static (String, String)? _categoryTables(String kind) => switch (kind) {
    CloudKeys.mangaCategoryKind => ('categories', 'sync_changes'),
    CloudKeys.mediaCategoryKind => ('media_category', 'media_sync_changes'),
    CloudKeys.novelCategoryKind => ('novel_category', 'novel_sync_changes'),
    _ => null,
  };

  static String _insertCategory(String table) => table == 'categories'
      ? "INSERT INTO categories (name, sort, flags, manga_order) VALUES (?, ?, 0, '')"
      : 'INSERT INTO $table (name, sort) VALUES (?, ?)';

  void _applyCategory(CloudRow row) {
    final parsed = CloudKeys.parseCategory(row.categoryKey);
    if (parsed == null) return;
    // An unknown kind (a newer build's) is skipped, never applied to another kind's categories.
    final tables = _categoryTables(parsed.kind);
    if (tables == null) return;
    final (table, changes) = tables;
    final time = localTime(row);
    final matches = db
        .select('SELECT _id, name, sync_uuid FROM $table')
        .where((r) => (r['name'] as String).toLowerCase() == parsed.name)
        .toList();
    if (row.deleted) {
      for (final match in matches) {
        db.execute('DELETE FROM $table WHERE _id = ?', [match['_id']]);
        final uuid = match['sync_uuid'] as String?;
        if (uuid != null) stamp(changes, 'category', uuid, 'deleted', time);
      }
      if (matches.isNotEmpty) report.categories++;
      _categories.remove(row.categoryKey);
      return;
    }
    final displayName = Cj.string(row.data['name']) ?? parsed.name;
    final order = (Cj.number(row.data['order']) ?? 0).truncate();
    String? uuid;
    if (matches.isNotEmpty) {
      db.execute('UPDATE $table SET name = ?, sort = ? WHERE _id = ?', [displayName, order, matches.first['_id']]);
      uuid = matches.first['sync_uuid'] as String?;
    } else {
      db.execute(_insertCategory(table), [displayName, order]);
      final id = db.lastInsertRowId;
      final found = db.select('SELECT sync_uuid FROM $table WHERE _id = ?', [id]);
      uuid = found.isEmpty ? null : found.first['sync_uuid'] as String?;
    }
    if (uuid != null) {
      stamp(changes, 'category', uuid, 'name', time);
      stamp(changes, 'category', uuid, 'order', time);
    }
    if (parsed.kind == CloudKeys.mediaCategoryKind) {
      final categoryId = matches.isNotEmpty ? matches.first['_id'] : db.lastInsertRowId;
      final local = db.select('SELECT section FROM $table WHERE _id = ?', [categoryId]).firstOrNull;
      final section = MediaCategorySection.synced(local: local?['section'] as String?, data: row.data);
      db.execute('UPDATE $table SET section = ? WHERE _id = ? AND section IS NOT ?',
          [section?.name, categoryId, section?.name]);
      if (uuid != null && row.data.containsKey('section')) stamp(changes, 'category', uuid, 'section', time);
    }
    db.execute(
      'DELETE FROM cloud_sync_category_tombstones WHERE kind = ? AND lower(name) = ? AND updated_at <= ?',
      [parsed.kind, parsed.name, time],
    );
    report.categories++;
    _categories[row.categoryKey] = row.copy(updatedAt: time);
  }

  /// The local category for a key, created (from the server's copy when known) if missing.
  int? _categoryId(String key, String kind) {
    final parsed = CloudKeys.parseCategory(key);
    final tables = _categoryTables(kind);
    if (parsed == null || tables == null) return null;
    final table = tables.$1;
    for (final row in db.select('SELECT _id, name FROM $table')) {
      if ((row['name'] as String).toLowerCase() == parsed.name) return _int(row['_id']);
    }
    final known = CloudKnownRows.data(CloudTable.categories, key, db);
    final displayName = Cj.string(known?['name']) ?? parsed.name;
    final knownOrder = Cj.number(known?['order']);
    final order = knownOrder != null
        ? knownOrder.truncate()
        : _int(db.select('SELECT COALESCE(MAX(sort), -1) + 1 AS n FROM $table').first['n']) ?? 0;
    db.execute(_insertCategory(table), [displayName, order]);
    final id = db.lastInsertRowId;
    if (kind == CloudKeys.mediaCategoryKind && known != null) {
      final section = MediaCategorySection.synced(data: known);
      db.execute('UPDATE $table SET section = ? WHERE _id = ?', [section?.name, id]);
    }
    return id;
  }

  List<int>? _wantedCategories(CloudRow row, String kind) {
    final keys = Cj.array(row.data['categories']);
    if (keys == null) return null;
    return keys.map(Cj.string).whereType<String>().map((k) => _categoryId(k, kind)).whereType<int>().toList();
  }

  void _setCategories(String link, String column, int id, List<int> wanted) {
    db.execute('DELETE FROM $link WHERE $column = ?', [id]);
    for (final category in (wanted.toSet().toList()..sort())) {
      db.execute('INSERT INTO $link ($column, category_id) VALUES (?, ?)', [id, category]);
    }
  }

  // Library.

  Millis? addedAt(CloudRow row) {
    final value = row.data['added_at'];
    if (value is String) return CloudTime.parse(value);
    return Cj.integer(value);
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  void _applyMangaLibrary(CloudRow row, int source, String url) {
    final key = '$source\n$url';
    final time = localTime(row);
    var id = reader.mangaId(source, url);
    if (row.deleted) {
      if (id == null) return;
      db.execute('UPDATE mangas SET favorite = 0 WHERE _id = ?', [id]);
      stamp('sync_changes', 'manga', key, 'favorite', time);
      report.library++;
      return;
    }
    final favorite = Cj.boolean(row.data['favorite']) ?? true;
    final title = Cj.string(row.data['title']) ?? '';
    final cover = Cj.string(row.data['cover']);
    if (id == null) {
      // Details and chapters come from the source when the title is opened or updated.
      db.execute('''
        INSERT INTO mangas (source, url, title, status, thumbnail_url, favorite, initialized, viewer, hideTitle,
          chapter_flags, date_added) VALUES (?, ?, ?, 0, ?, ?, 0, 0, 0, 0, ?)
      ''', [source, url, title.isEmpty ? url : title, cover, _b(favorite), favorite ? addedAt(row) ?? _now : 0]);
      id = db.lastInsertRowId;
      report.added++;
    } else {
      final current = db.select('''
        SELECT favorite, date_added, EXISTS (SELECT 1 FROM manga_custom_info WHERE manga_id = ?) AS edited
        FROM mangas WHERE _id = ?
      ''', [id, id]).firstOrNull;
      final wasFavorite = (_int(current?['favorite']) ?? 0) != 0;
      final edited = (_int(current?['edited']) ?? 0) != 0;
      final dateAdded = favorite && !wasFavorite ? addedAt(row) ?? _now : _int(current?['date_added']) ?? 0;
      db.execute('UPDATE mangas SET favorite = ?, date_added = ? WHERE _id = ?', [_b(favorite), dateAdded, id]);
      // The user's own edits to the title stay.
      if (title.isNotEmpty && !edited) db.execute('UPDATE mangas SET title = ? WHERE _id = ?', [title, id]);
      if (cover != null && cover.isNotEmpty) {
        db.execute('UPDATE mangas SET thumbnail_url = ? WHERE _id = ?', [cover, id]);
      }
      report.library++;
    }
    final wanted = favorite ? _wantedCategories(row, CloudKeys.mangaCategoryKind) : null;
    if (wanted != null) {
      _setCategories('mangas_categories', 'manga_id', id, wanted);
      stamp('sync_changes', 'manga', key, 'categories', time);
    }
    _applyPin(row, 'mangas', id, favorite, 'sync_changes', 'manga', key, time);
    stamp('sync_changes', 'manga', key, 'favorite', time);
  }

  void _insertExternalIds(String table, String column, int id, CloudRow row, List<String> providers) {
    final ids = Cj.object(row.data['external_ids']) ?? const {};
    for (final provider in ids.keys.toList()..sort()) {
      if (!providers.contains(provider)) continue;
      final value = ids[provider];
      final text = value is String ? value : (value is num ? '${Cj.integer(value)}' : null);
      if (text == null || text.isEmpty) continue;
      db.execute('INSERT OR IGNORE INTO $table ($column, provider, value) VALUES (?, ?, ?)', [id, provider, text]);
    }
  }

  void _applyMediaLibrary(CloudRow row, int source, String url) {
    final key = '$source\n$url';
    final time = localTime(row);
    var id = reader.mediaId(source, url);
    if (row.deleted) {
      if (id == null) return;
      db.execute('UPDATE media SET favorite = 0 WHERE _id = ?', [id]);
      stamp('media_sync_changes', 'media', key, 'favorite', time);
      report.library++;
      return;
    }
    final favorite = Cj.boolean(row.data['favorite']) ?? true;
    final title = Cj.string(row.data['title']) ?? '';
    final cover = Cj.string(row.data['cover']);
    if (id == null) {
      db.execute(
        'INSERT INTO media (kind, source_id, url, title, thumbnail_url, favorite, date_added) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          CloudKeys.mediaKind(row.kind).code, source, url, title.isEmpty ? url : title, cover, _b(favorite), //
          favorite ? addedAt(row) ?? _now : 0,
        ],
      );
      id = db.lastInsertRowId;
      report.added++;
    } else {
      final current = db.select('SELECT favorite, date_added FROM media WHERE _id = ?', [id]).firstOrNull;
      final wasFavorite = (_int(current?['favorite']) ?? 0) != 0;
      final dateAdded = favorite && !wasFavorite ? addedAt(row) ?? _now : _int(current?['date_added']) ?? 0;
      db.execute('UPDATE media SET favorite = ?, date_added = ? WHERE _id = ?', [_b(favorite), dateAdded, id]);
      if (title.isNotEmpty) db.execute('UPDATE media SET title = ? WHERE _id = ?', [title, id]);
      if (cover != null && cover.isNotEmpty) db.execute('UPDATE media SET thumbnail_url = ? WHERE _id = ?', [cover, id]);
      report.library++;
    }
    // Ids this device already has are kept.
    _insertExternalIds('media_external_id', 'media_id', id, row, CloudLocalReader.externalProviders);
    final wanted = favorite ? _wantedCategories(row, CloudKeys.mediaCategoryKind) : null;
    if (wanted != null) {
      _setCategories('media_categories', 'media_id', id, wanted);
      stamp('media_sync_changes', 'media', key, 'categories', time);
    }
    _applyPin(row, 'media', id, favorite, 'media_sync_changes', 'media', key, time);
    stamp('media_sync_changes', 'media', key, 'favorite', time);
  }

  void _applyNovelLibrary(CloudRow row, int source, String url) {
    final key = '$source\n$url';
    final time = localTime(row);
    var id = reader.novelId(source, url);
    if (row.deleted) {
      if (id == null) return;
      db.execute('UPDATE novel SET favorite = 0 WHERE _id = ?', [id]);
      stamp('novel_sync_changes', 'novel', key, 'favorite', time);
      report.library++;
      return;
    }
    final favorite = Cj.boolean(row.data['favorite']) ?? true;
    final title = Cj.string(row.data['title']) ?? '';
    final cover = Cj.string(row.data['cover']);
    if (id == null) {
      final sibling = db.select('SELECT kind FROM novel WHERE source_id = ? LIMIT 1', [source]).firstOrNull;
      final kind = NovelBookSources.inferredKind(
        declared: Cj.string(row.data['novel_kind']),
        sourceId: source,
        url: url,
        siblingKind: _int(sibling?['kind']),
      );
      db.execute(
        'INSERT INTO novel (kind, source_id, url, title, cover_url, favorite, date_added, file_sha256) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          kind, source, url, title.isEmpty ? url : title, cover, _b(favorite), //
          favorite ? addedAt(row) ?? _now : 0,
          kind == 2 && url.startsWith('sha256:') ? url.substring('sha256:'.length) : null,
        ],
      );
      id = db.lastInsertRowId;
      report.added++;
    } else {
      final current = db.select('SELECT favorite, date_added FROM novel WHERE _id = ?', [id]).firstOrNull;
      final wasFavorite = (_int(current?['favorite']) ?? 0) != 0;
      final dateAdded = favorite && !wasFavorite ? addedAt(row) ?? _now : _int(current?['date_added']) ?? 0;
      db.execute('UPDATE novel SET favorite = ?, date_added = ? WHERE _id = ?', [_b(favorite), dateAdded, id]);
      if (title.isNotEmpty) db.execute('UPDATE novel SET title = ? WHERE _id = ?', [title, id]);
      if (cover != null && cover.isNotEmpty) db.execute('UPDATE novel SET cover_url = ? WHERE _id = ?', [cover, id]);
      report.library++;
    }
    _insertExternalIds('novel_external_id', 'novel_id', id, row, CloudLocalReader.novelExternalProviders);
    final wanted = favorite ? _wantedCategories(row, CloudKeys.novelCategoryKind) : null;
    if (wanted != null) {
      _setCategories('novel_categories', 'novel_id', id, wanted);
      stamp('novel_sync_changes', 'novel', key, 'categories', time);
    }
    _applyPin(row, 'novel', id, favorite, 'novel_sync_changes', 'novel', key, time);
    stamp('novel_sync_changes', 'novel', key, 'favorite', time);
  }

  // Progress.

  bool _applyChapter(CloudRow row, int source, String url) {
    final mangaId = reader.mangaId(source, url);
    if (mangaId == null || !row.unitKey.startsWith('ch:')) return false;
    final chapterUrl = row.unitKey.substring(3);
    var chapterId = _int(db.select('SELECT _id FROM chapters WHERE manga_id = ? AND url = ?', [mangaId, chapterUrl])
        .firstOrNull?['_id']);
    if (chapterId == null) {
      if (row.deleted) return true;
      // Created from the synced details, as the folder sync does; the source fills in the rest.
      final dateAdded = _int(db.select('SELECT date_added FROM mangas WHERE _id = ?', [mangaId]).firstOrNull?['date_added']);
      db.execute('''
        INSERT INTO chapters (manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number,
          source_order, date_fetch, date_upload) VALUES (?, ?, ?, 0, 0, 0, 0, ?, 0, ?, 0)
      ''', [
        mangaId, chapterUrl, Cj.string(row.data['name']) ?? chapterUrl, Cj.number(row.data['chapter_number']) ?? -1, //
        dateAdded ?? 0,
      ]);
      chapterId = db.lastInsertRowId;
    }
    final read = row.deleted ? false : Cj.boolean(row.data['read']) ?? false;
    final lastPage = row.deleted ? 0 : (Cj.number(row.data['last_page']) ?? 0).truncate();
    db.execute('UPDATE chapters SET read = ?, last_page_read = ? WHERE _id = ?', [_b(read), lastPage, chapterId]);
    final readAt = Cj.integer(row.data['read_at']);
    if (!row.deleted && readAt != null && readAt > 0) {
      // Recents and Continue reading: the other device's history time, never moving a later one back.
      db.execute('''
        INSERT INTO history(history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, 0)
        ON CONFLICT(history_chapter_id) DO UPDATE
        SET history_last_read = MAX(COALESCE(history_last_read, 0), excluded.history_last_read)
      ''', [chapterId, readAt]);
    }
    final key = '$source\n$url\n$chapterUrl';
    final time = localTime(row);
    stamp('sync_changes', 'chapter', key, 'read', time);
    stamp('sync_changes', 'chapter', key, 'lastPage', time);
    report.progress++;
    return true;
  }

  bool _applyEpisode(CloudRow row, int source, String url) {
    final mediaId = reader.mediaId(source, url);
    if (mediaId == null) return false;
    final media = db.select('SELECT kind, season_number FROM media WHERE _id = ?', [mediaId]).firstOrNull;
    final kind = CloudMediaKind.fromCode(_int(media?['kind']));
    final mediaSeason = (media?['season_number'] as num?)?.toDouble() ?? -1;
    final episodes = db
        .select('SELECT _id, url, episode_number, season_number, duration_ms FROM media_episode WHERE media_id = ?',
            [mediaId])
        .where((e) =>
            CloudKeys.episode(
              kind: kind,
              season: (e['season_number'] as num?)?.toDouble() ?? -1,
              mediaSeason: mediaSeason,
              number: (e['episode_number'] as num?)?.toDouble() ?? -1,
            ) ==
            row.unitKey)
        .toList();
    if (episodes.isEmpty) return row.deleted;
    final watched = row.deleted ? false : Cj.boolean(row.data['watched']) ?? false;
    final position = row.deleted ? 0 : row.positionMs;
    final duration = Cj.integer(row.data['duration_ms']) ?? 0;
    final time = localTime(row);
    for (final episode in episodes) {
      final localDuration = _int(episode['duration_ms']) ?? 0;
      db.execute('UPDATE media_episode SET seen = ?, position_ms = ?, duration_ms = ? WHERE _id = ?',
          [_b(watched), position, math.max(localDuration, duration), episode['_id']]);
      final key = '$source\n$url\n${episode['url']}';
      stamp('media_sync_changes', 'episode', key, 'seen', time);
      stamp('media_sync_changes', 'episode', key, 'position', time);
    }
    final seenAt = Cj.integer(row.data['seen_at']);
    if (!row.deleted && seenAt != null && seenAt > 0) {
      // One history entry per episode key (the one already in history, else the first copy).
      final ids = [for (final e in episodes) _int(e['_id'])!];
      final marks = List.filled(ids.length, '?').join(',');
      final existing = _int(db
          .select('SELECT episode_id FROM media_history WHERE episode_id IN ($marks) ORDER BY last_seen DESC', ids)
          .firstOrNull?['episode_id']);
      db.execute('''
        INSERT INTO media_history(episode_id, last_seen) VALUES (?, ?)
        ON CONFLICT(episode_id) DO UPDATE SET last_seen = MAX(last_seen, excluded.last_seen)
      ''', [existing ?? ids.first, seenAt]);
    }
    report.progress++;
    return true;
  }

  /// A novel chapter takes the row's `read`, `locator` and `progress` together.
  bool _applyNovelChapter(CloudRow row, int source, String url) {
    final novelId = reader.novelId(source, url);
    if (novelId == null || !row.unitKey.startsWith('ch:')) return false;
    final chapterUrl = row.unitKey.substring(3);
    var chapterId = _int(
        db.select('SELECT _id FROM novel_chapter WHERE novel_id = ? AND url = ?', [novelId, chapterUrl]).firstOrNull?['_id']);
    if (chapterId == null) {
      if (row.deleted) return true;
      final order = _int(db.select('SELECT COALESCE(MAX(source_order) + 1, 0) AS n FROM novel_chapter WHERE novel_id = ?',
              [novelId]).first['n']) ??
          0;
      db.execute('INSERT INTO novel_chapter (novel_id, url, name, number, source_order) VALUES (?, ?, ?, ?, ?)', [
        novelId, chapterUrl, Cj.string(row.data['name']) ?? chapterUrl, Cj.number(row.data['chapter_number']) ?? -1, //
        order,
      ]);
      chapterId = db.lastInsertRowId;
    }
    final time = localTime(row);
    final read = row.deleted ? false : Cj.boolean(row.data['read']) ?? false;
    final rawLocator = row.deleted ? null : Cj.string(row.data['locator']);
    final locator = rawLocator == null || rawLocator.isEmpty ? null : rawLocator;
    final progress = row.deleted ? 0.0 : (Cj.number(row.data['progress']) ?? 0).clamp(0.0, 1.0);
    final readAt = row.deleted ? 0 : Cj.integer(row.data['read_at']) ?? 0;
    db.execute('''
      UPDATE novel_chapter SET read = ?, locator = ?, progress = ?, last_read = MAX(last_read, ?) WHERE _id = ?
    ''', [_b(read), locator, progress, math.max(readAt, locator == null && progress == 0 ? 0 : time), chapterId]);
    if (readAt > 0) {
      db.execute('''
        INSERT INTO novel_history(chapter_id, last_read, read_duration_ms) VALUES (?, ?, 0)
        ON CONFLICT(chapter_id) DO UPDATE SET last_read = MAX(last_read, excluded.last_read)
      ''', [chapterId, readAt]);
    }
    final key = '$source\n$url\n$chapterUrl';
    stamp('novel_sync_changes', 'chapter', key, 'read', time);
    stamp('novel_sync_changes', 'chapter', key, 'locator', time);
    report.progress++;
    return true;
  }
}
