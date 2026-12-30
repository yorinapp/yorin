/// The app database: SQLite with the iOS schema (docs/flutter-rewrite.md section 3, "Database").
///
/// The migrations are the iOS GRDB ones and are recorded in GRDB's own `grdb_migrations` table, exactly as
/// `apps/desktop/crates/yorin-db` does, so one file moves between the apps and each only runs what it is missing.
/// On iOS the file is the one `AppDatabase.swift` opens (`Application Support/tachiyomi.sqlite`), so it opens in
/// place. No Flutter imports here.
library;

import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

import 'migrations.dart';

/// The file was migrated by a newer app (another device or a newer iOS build). Opening it could lose data.
class NewerSchemaException implements Exception {
  NewerSchemaException(this.unknownIds);

  final List<String> unknownIds;

  @override
  String toString() => 'NewerSchemaException: the database has migrations this version does not know: $unknownIds';
}

/// A migration left rows pointing at missing parents; it was rolled back.
class ForeignKeyViolationException implements Exception {
  ForeignKeyViolationException(this.migrationId);

  final String migrationId;

  @override
  String toString() => 'ForeignKeyViolationException: migration $migrationId left foreign key violations';
}

class YorinDatabase {
  YorinDatabase._(this.raw, this.migrations);

  /// The file name iOS uses, in Application Support.
  static const fileName = 'tachiyomi.sqlite';

  /// The open connection. Repositories use it through [read] and [write].
  final Database raw;

  /// Every migration this build knows, in order.
  final List<Migration> migrations;

  final _changes = StreamController<Set<String>>.broadcast(sync: true);

  /// Opens (or creates) the database at [path], turns on WAL and brings it to the latest schema.
  /// Throws [NewerSchemaException] when the file has migrations this build does not know.
  static YorinDatabase open(String path, List<Migration> migrations) {
    final db = YorinDatabase._(sqlite3.open(path), migrations);
    try {
      db._configure();
      db.raw.select('PRAGMA journal_mode = WAL');
      db.migrate();
      return db;
    } catch (_) {
      db.raw.close();
      rethrow;
    }
  }

  /// An in-memory database at the latest schema (tests and previews).
  static YorinDatabase openInMemory(List<Migration> migrations) {
    final db = YorinDatabase._(sqlite3.openInMemory(), migrations);
    db._configure();
    db.migrate();
    return db;
  }

  /// Wraps a connection without migrating it (tests that build an older database by hand).
  static YorinDatabase wrap(Database raw, List<Migration> migrations) {
    final db = YorinDatabase._(raw, migrations);
    db._configure();
    return db;
  }

  /// The connection settings GRDB uses on iOS: foreign keys on, a busy timeout instead of instant SQLITE_BUSY.
  void _configure() {
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA busy_timeout = 5000');
  }

  /// Identifiers already applied, from `grdb_migrations` (created if missing, with GRDB's exact definition).
  List<String> applied() {
    raw.execute('CREATE TABLE IF NOT EXISTS grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)');
    return [for (final row in raw.select('SELECT identifier FROM grdb_migrations')) row['identifier'] as String];
  }

  /// Runs the missing migrations in order. Returns the identifiers it ran; running it again is a no-op.
  ///
  /// Each runs as GRDB's default (`ForeignKeyChecks.deferred`, GRDB `Migration.swift`) runs it: foreign keys are
  /// switched off outside the transaction, the migration runs in `BEGIN IMMEDIATE`, `PRAGMA foreign_key_check`
  /// must be empty before commit, and foreign keys are switched back on whatever happened. With foreign keys on, a
  /// migration that rebuilds a parent table (SQLite's 12-step ALTER TABLE) would cascade-delete its child rows.
  List<String> migrate() {
    final done = applied().toSet();
    final known = {for (final m in migrations) m.id};
    final unknown = done.where((id) => !known.contains(id)).toList()..sort();
    if (unknown.isNotEmpty) throw NewerSchemaException(unknown);

    final ran = <String>[];
    for (final m in migrations.where((m) => !done.contains(m.id))) {
      final foreignKeys = raw.select('PRAGMA foreign_keys').first.values.first == 1;
      if (foreignKeys) raw.execute('PRAGMA foreign_keys = OFF');
      try {
        raw.execute('BEGIN IMMEDIATE');
        try {
          raw.execute(m.sql);
          raw.execute('INSERT INTO grdb_migrations (identifier) VALUES (?)', [m.id]);
          if (foreignKeys && raw.select('PRAGMA foreign_key_check').isNotEmpty) {
            throw ForeignKeyViolationException(m.id);
          }
          raw.execute('COMMIT');
        } catch (_) {
          if (!raw.autocommit) raw.execute('ROLLBACK');
          rethrow;
        }
      } finally {
        if (foreignKeys) raw.execute('PRAGMA foreign_keys = ON');
      }
      ran.add(m.id);
    }
    return ran;
  }

  /// The schema as SQLite stores it, in the format of the exported `schema.snapshot` (same filter and order as
  /// desktop's `schema_snapshot`).
  String schemaSnapshot() {
    final rows = raw.select(r"""
      SELECT type, name, tbl_name, sql FROM sqlite_master
      WHERE name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations' AND name NOT LIKE 'desktop\_%' ESCAPE '\'
      ORDER BY type, name
    """);
    return [
      for (final r in rows) '${r['type']} ${r['name']} ON ${r['tbl_name']}\n${r['sql'] ?? '-'}\n',
    ].join('\n');
  }

  /// Runs a read.
  T read<T>(T Function(Database db) body) => body(raw);

  /// Runs [body] in a transaction, then tells [changes] listeners that [tables] changed. Nested calls join the
  /// outer transaction and notify when it commits.
  T write<T>(Set<String> tables, T Function(Database db) body) {
    if (!raw.autocommit) {
      final result = body(raw);
      _pending.addAll(tables);
      return result;
    }
    raw.execute('BEGIN IMMEDIATE');
    final T result;
    try {
      result = body(raw);
      raw.execute('COMMIT');
    } catch (_) {
      if (!raw.autocommit) raw.execute('ROLLBACK');
      _pending.clear();
      rethrow;
    }
    final changed = {...tables, ..._pending};
    _pending.clear();
    if (changed.isNotEmpty) _changes.add(changed);
    return result;
  }

  final _pending = <String>{};

  /// Tables changed by a committed [write], or reported through [notifyChanged].
  Stream<Set<String>> get changes => _changes.stream;

  /// Reports changes made outside [write] (a backup restore, a sync apply).
  void notifyChanged(Set<String> tables) {
    if (tables.isNotEmpty) _changes.add(tables);
  }

  /// [query] now, and again after changes to one of [tables]. Errors are delivered on the stream.
  ///
  /// Changes made in one go (a loop of writes, a library update storing many titles) run [query] once, in a
  /// microtask after the last of them, rather than once per write: the queries run on the UI isolate, and re-running
  /// the library's for each of a hundred writes was a visible stall. Listeners got each value a microtask later
  /// anyway, so they still see every settled state.
  Stream<T> watch<T>(Set<String> tables, T Function() query) {
    late final StreamController<T> controller;
    StreamSubscription<Set<String>>? sub;
    var scheduled = false;
    void emit() {
      try {
        controller.add(query());
      } catch (e, s) {
        controller.addError(e, s);
      }
    }

    void schedule() {
      if (scheduled) return;
      scheduled = true;
      scheduleMicrotask(() {
        scheduled = false;
        if (sub != null && !controller.isClosed) emit();
      });
    }

    controller = StreamController<T>(
      onListen: () {
        emit();
        sub = changes.where((changed) => changed.any(tables.contains)).listen((_) => schedule());
      },
      onCancel: () {
        sub?.cancel();
        sub = null;
      },
    );
    return controller.stream;
  }

  void close() {
    _changes.close();
    raw.close();
  }
}
