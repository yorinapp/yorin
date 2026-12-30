/// This device's side of account sync on the app database (iOS `AppDatabase+CloudSync.swift`,
/// `AppDatabase+LocalProgress.swift`). No Flutter imports.
library;

import 'dart:async';

import '../db/off_main_read.dart';
import '../db/yorin_database.dart';
import 'cloud_applier.dart';
import 'cloud_json.dart';
import 'cloud_local_reader.dart';
import 'cloud_row.dart';
import 'cloud_sync_engine.dart';

/// Where this device stands on one title, as contract rows (Continue on: "you already continued here").
class LocalUnitProgress {
  const LocalUnitProgress({required this.unitKey, required this.position, required this.updatedAt, this.finished = false});

  final String unitKey;

  /// Media: milliseconds; manga: the 0-based page.
  final int position;

  /// Milliseconds on this device's clock.
  final Millis updatedAt;

  /// The chapter is read or the episode watched.
  final bool finished;
}

class CloudDatabase implements CloudSyncLocal {
  CloudDatabase(this.database);

  final YorinDatabase database;

  /// The tables a pulled row can change, for the app's live queries.
  static const appliedTables = {
    'mangas', 'chapters', 'history', 'categories', 'mangas_categories', //
    'media', 'media_episode', 'media_history', 'media_category', 'media_categories', 'media_external_id',
    'novel', 'novel_chapter', 'novel_history', 'novel_category', 'novel_categories', 'novel_external_id',
  };

  /// Tables whose changes cloud sync pushes (the change-tracking triggers fire on them).
  static const trackedTables = {
    'mangas', 'chapters', 'history', 'categories', 'mangas_categories', 'manga_sync', //
    'media', 'media_episode', 'media_history', 'media_category', 'media_categories', 'media_external_id',
    'novel', 'novel_chapter', 'novel_history', 'novel_category', 'novel_categories', 'novel_external_id',
  };

  /// Local rows the server doesn't have yet: newer than the server's last known copy, and with [since], changed
  /// after it. Times are on the server's clock ([offset] = server − device). Unknown fields from the server's copy
  /// are kept.
  @override
  Future<List<CloudRow>> changedRows({required Millis? since, required Millis offset}) =>
      readOffMainIsolate(database, databaseFilePath(database), (since: since, offset: offset), _changedRows);

  /// Remembers rows the server accepted.
  @override
  Future<void> recordPushed(List<CloudRow> rows) => writeOffMainIsolate(database, const {}, rows, _recordPushed);

  /// Applies pulled rows with the contract's merge rule, in one transaction, on a background isolate: a page of a
  /// thousand rows took seconds on the UI isolate, which on Android is the main thread ("isn't responding").
  @override
  Future<CloudApplyReport> apply(List<CloudRow> rows, {required Millis offset}) async {
    if (rows.isEmpty) return CloudApplyReport();
    return writeOffMainIsolate(database, appliedTables, (
      rows: rows,
      offset: offset,
      remember: true,
      books: NovelBookSources.registered,
    ), _apply, changed: _appliedSomething);
  }

  /// Everything this device holds as contract rows, for the folder sync file (no server copies involved).
  Future<List<CloudRow>> allRows() => readOffMainIsolate(database, databaseFilePath(database), null, _allRows);

  /// Applies another device's folder-sync rows with the contract's merge rule. Times are on the devices' own clocks
  /// (no server offset) and nothing is remembered as the server's copy.
  Future<CloudApplyReport> applyFromFolder(List<CloudRow> rows) async {
    if (rows.isEmpty) return CloudApplyReport();
    return writeOffMainIsolate(database, appliedTables, (
      rows: rows,
      offset: 0,
      remember: false,
      books: NovelBookSources.registered,
    ), _apply, changed: _appliedSomething);
  }

  /// Tries the pulled rows still waiting for their title, chapter or episode.
  @override
  Future<CloudApplyReport> retryPending({required Millis offset}) => writeOffMainIsolate(
    database,
    appliedTables,
    (offset: offset, books: NovelBookSources.registered),
    _retryPending,
    changed: _appliedSomething,
  );

  /// A page whose rows all lost the merge (or a retry with nothing waiting) changed nothing the screens show: their
  /// live queries are not run again for it.
  static bool _appliedSomething(CloudApplyReport report) => report.wrote || report.total > 0;

  /// Library entries, read or watched units and categories on this device.
  Future<CloudLocalCounts> counts() => readOffMainIsolate(database, databaseFilePath(database), null, _counts);

  /// Calls [onChange] after every write that touched something cloud sync pushes. Cancel the subscription to stop.
  StreamSubscription<Set<String>> observeChanges(void Function() onChange) => database.changes
      .where((tables) => tables.any(trackedTables.contains) && !_applying)
      .listen((_) => onChange());

  /// A sync's own apply is not a change to push.
  bool _applying = false;

  /// Runs [body] with [observeChanges] silenced.
  Future<T> quietly<T>(Future<T> Function() body) async {
    _applying = true;
    try {
      return await body();
    } finally {
      _applying = false;
    }
  }

  /// Signing out: forgets what the server holds. Local data stays.
  Future<void> forget() async {
    database.write(const {}, (db) => db.execute('DELETE FROM cloud_sync_rows'));
  }

  /// This device's progress rows for the title with [itemKey] (`manga:` or `media:`); empty when it is not here.
  Future<List<LocalUnitProgress>> localProgress(String itemKey) async {
    final item = CloudKeys.parseItem(itemKey);
    if (item == null) return const [];
    return database.read((db) {
      final reader = CloudLocalReader(db);
      if (item.manga) {
        final id = reader.mangaId(item.source, item.url);
        if (id == null) return const <LocalUnitProgress>[];
        return [
          for (final r in reader.chapterProgress(mangaId: id))
            LocalUnitProgress(
              unitKey: r.unitKey,
              position: Cj.integer(r.data['last_page']) ?? 0,
              updatedAt: r.updatedAt,
              finished: Cj.boolean(r.data['read']) ?? false,
            ),
        ];
      }
      final id = reader.mediaId(item.source, item.url);
      if (id == null) return const <LocalUnitProgress>[];
      return [
        for (final r in reader.episodeProgress(mediaId: id))
          LocalUnitProgress(
            unitKey: r.unitKey,
            position: r.positionMs,
            updatedAt: r.updatedAt,
            finished: Cj.boolean(r.data['watched']) ?? false,
          ),
      ];
    });
  }
}

CloudLocalCounts _counts(YorinDatabase database, Object? _) => database.read((db) {
    int count(String sql) => (db.select(sql).first.values.first as num?)?.toInt() ?? 0;
    return CloudLocalCounts(
      library: count('''
        SELECT (SELECT COUNT(*) FROM mangas WHERE favorite = 1) + (SELECT COUNT(*) FROM media WHERE favorite = 1)
          + (SELECT COUNT(*) FROM novel WHERE favorite = 1)
      '''),
      progress: count('''
        SELECT (SELECT COUNT(*) FROM chapters WHERE read = 1) + (SELECT COUNT(*) FROM media_episode WHERE seen = 1)
          + (SELECT COUNT(*) FROM novel_chapter WHERE read = 1)
      '''),
      categories: count('''
        SELECT (SELECT COUNT(*) FROM categories) + (SELECT COUNT(*) FROM media_category)
          + (SELECT COUNT(*) FROM novel_category)
      '''),
    );
  });

List<CloudRow> _changedRows(YorinDatabase database, ({Millis? since, Millis offset}) args) => database.read((db) {
  final (:since, :offset) = args;
  final reader = CloudLocalReader(db);
  final sinceLocal = since == null ? null : since - offset;
  final rows = <CloudRow>[
    ...reader.categories().where((r) => since == null || r.updatedAt + offset > since),
    ...reader.mangaLibrary(sinceLocal: sinceLocal),
    ...reader.mediaLibrary(sinceLocal: sinceLocal),
    ...reader.novelLibrary(sinceLocal: sinceLocal),
    ...reader.chapterProgress(sinceLocal: sinceLocal),
    ...reader.episodeProgress(sinceLocal: sinceLocal),
    ...reader.novelProgress(sinceLocal: sinceLocal),
  ];
  if (rows.isEmpty) return const <CloudRow>[];
  // Every server copy is read (and its JSON decoded) only when many rows changed: after a sign-in that is the whole
  // library, but a sync after reading a chapter has a handful, looked up one by one.
  final known = rows.length > 200 ? CloudKnownRows.read(db) : null;
  final out = <CloudRow>[];
  for (final local in rows) {
    final row = local.copy(updatedAt: local.updatedAt + offset);
    final copy = known == null ? CloudKnownRows.find(db, row.table, row.key) : CloudKnownRows.lookup(known, row.table, row.key);
    if (copy != null) {
      if (row.updatedAt <= copy.updatedAt) continue;
      row.data = {...copy.data, ...row.data};
    } else if (row.deleted) {
      // A tombstone for something the server never had.
      continue;
    }
    out.add(row);
  }
  return out;
});

void _recordPushed(YorinDatabase database, List<CloudRow> rows) {
  final db = database.raw;
  for (final row in rows) {
    CloudKnownRows.store(row, pending: false, db: db);
  }
}

/// Runs in [writeOffMainIsolate]'s transaction, on its isolate: the book sources the app registered are passed in,
/// as that isolate starts without them.
CloudApplyReport _apply(
  YorinDatabase database,
  ({List<CloudRow> rows, Millis offset, bool remember, Set<int> books}) args,
) {
  NovelBookSources.register(args.books);
  final db = database.raw;
  final applier = CloudApplier(db, args.offset, remember: args.remember);
  applier.withSuppressedTracking(() {
    // Categories first, so library rows find theirs.
    for (final table in const [CloudTable.categories, CloudTable.library, CloudTable.progress]) {
      for (final row in args.rows.where((r) => r.table == table)) {
        applier.merge(row);
      }
    }
  });
  if (args.remember) applier.report.pending = CloudKnownRows.pendingCount(db);
  return applier.report;
}

CloudApplyReport _retryPending(YorinDatabase database, ({Millis offset, Set<int> books}) args) {
  NovelBookSources.register(args.books);
  final db = database.raw;
  final pending = CloudKnownRows.pending(db);
  final applier = CloudApplier(db, args.offset);
  if (pending.isNotEmpty) {
    applier.withSuppressedTracking(() {
      for (final row in pending) {
        applier.merge(row);
      }
    });
  }
  applier.report.pending = CloudKnownRows.pendingCount(db);
  return applier.report;
}

List<CloudRow> _allRows(YorinDatabase database, Object? _) => database.read((db) {
  final reader = CloudLocalReader(db);
  return [
    ...reader.categories(),
    ...reader.mangaLibrary(),
    ...reader.mediaLibrary(),
    ...reader.novelLibrary(),
    ...reader.chapterProgress(),
    ...reader.episodeProgress(),
    ...reader.novelProgress(),
  ];
});
