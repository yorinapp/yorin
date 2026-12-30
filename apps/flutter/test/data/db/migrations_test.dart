import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

/// The canonical export, next to the desktop crate (tests run from apps/flutter).
const canonicalDir = '../desktop/crates/yorin-db/migrations';

List<Migration> shipped() => loadMigrationsFromDirectory(migrationAssetDir);

void main() {
  group('migration files', () {
    test('identifiers come from the file names', () {
      expect(migrationIdOf('012_v8-title-alias.sql'), 'v8-title-alias');
      expect(migrationIdOf('assets/migrations/008_habits-reading-log.sql'), 'habits-reading-log');
      expect(() => migrationIdOf('index.txt'), throwsFormatException);
      expect(parseMigrationIndex('a.sql\n\n b.sql \n'), ['a.sql', 'b.sql']);
    });

    test('assets/migrations matches the canonical export (run tool/sync_migrations.dart if not)', () {
      final canonical = Directory(canonicalDir)
          .listSync()
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .where((n) => RegExp(r'^\d{3}_.+\.sql$').hasMatch(n))
          .toList()
        ..sort();
      final index = parseMigrationIndex(File(p.join(migrationAssetDir, migrationIndexFile)).readAsStringSync());
      expect(index, canonical);
      for (final name in canonical) {
        expect(
          File(p.join(migrationAssetDir, name)).readAsStringSync(),
          File(p.join(canonicalDir, name)).readAsStringSync(),
          reason: name,
        );
      }
    });

    test('order is the iOS registration order, not alphabetical by identifier', () {
      final ids = shipped().map((m) => m.id).toList();
      expect(ids.first, 'v1-j2k-20');
      expect(ids.indexOf('v8-title-alias'), greaterThan(ids.indexOf('v102-media-sync')));
      expect(ids.any((id) => id.contains('desktop')), isFalse);
    });
  });

  group('YorinDatabase', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('yorin-db-test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('a fresh database reaches the iOS schema snapshot', () {
      final db = YorinDatabase.openInMemory(shipped());
      addTearDown(db.close);
      expect(db.applied().toSet(), shipped().map((m) => m.id).toSet());
      final expected = File(p.join(canonicalDir, 'schema.snapshot')).readAsStringSync();
      expect(db.schemaSnapshot().trimRight(), expected.trimRight());
    });

    test('opening twice is a no-op, with WAL and foreign keys on', () {
      final path = p.join(tmp.path, YorinDatabase.fileName);
      final first = YorinDatabase.open(path, shipped());
      final before = first.schemaSnapshot();
      first.close();

      final db = YorinDatabase.open(path, shipped());
      addTearDown(db.close);
      expect(db.migrate(), isEmpty);
      expect(db.schemaSnapshot(), before);
      expect(db.raw.select('PRAGMA journal_mode').first.values.first, 'wal');
      expect(db.raw.select('PRAGMA foreign_keys').first.values.first, 1);
      expect(db.raw.select('SELECT COUNT(*) AS n FROM grdb_migrations').first['n'], shipped().length);
    });

    test('grdb_migrations has GRDB\'s exact definition', () {
      final db = YorinDatabase.openInMemory(shipped());
      addTearDown(db.close);
      final sql = db.raw.select("SELECT sql FROM sqlite_master WHERE name = 'grdb_migrations'").first['sql'];
      expect(sql, 'CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)');
    });

    test('a database stopped halfway (an older app) only gets the rest, keeping its rows', () {
      final migrations = shipped();
      final raw = sqlite3.openInMemory();
      final db = YorinDatabase.wrap(raw, migrations);
      addTearDown(db.close);
      db.applied();
      for (final m in migrations.take(3)) {
        raw.execute(m.sql);
        raw.execute('INSERT INTO grdb_migrations VALUES (?)', [m.id]);
      }
      raw.execute("INSERT INTO categories(_id, name, sort, flags, manga_order) VALUES (1, 'Reading', 0, 0, '')");

      final ran = db.migrate();
      expect(ran, migrations.skip(3).map((m) => m.id).toList());
      // v4 gave the existing category a sync identity.
      final uuid = raw.select('SELECT sync_uuid FROM categories WHERE _id = 1').first['sync_uuid'] as String?;
      expect(uuid?.length, 32);
    });

    test('a database from the future is refused, like desktop, and left untouched', () {
      final path = p.join(tmp.path, YorinDatabase.fileName);
      YorinDatabase.open(path, shipped())
        ..raw.execute("INSERT INTO grdb_migrations VALUES ('v999-from-the-future')")
        ..close();

      expect(
        () => YorinDatabase.open(path, shipped()),
        throwsA(isA<NewerSchemaException>().having((e) => e.unknownIds, 'unknownIds', ['v999-from-the-future'])),
      );
      final raw = sqlite3.open(path);
      addTearDown(raw.close);
      expect(raw.select('SELECT COUNT(*) AS n FROM grdb_migrations').first['n'], shipped().length + 1);
    });

    test('a migration that fails rolls back and records nothing', () {
      final broken = [...shipped().take(2), const Migration('v3-broken', 'CREATE TABLE ok_table(x); SELECT nope;')];
      final raw = sqlite3.openInMemory();
      final db = YorinDatabase.wrap(raw, broken);
      addTearDown(db.close);
      expect(db.migrate, throwsA(isA<SqliteException>()));
      expect(db.applied(), ['v1-j2k-20', 'v2-source-names']);
      expect(raw.select("SELECT name FROM sqlite_master WHERE name = 'ok_table'"), isEmpty);
      // Foreign keys are back on after the failure.
      expect(raw.select('PRAGMA foreign_keys').first.values.first, 1);
    });

    test('a migration that rebuilds a parent table keeps its child rows (GRDB deferred foreign key checks)', () {
      const rebuild = Migration('v2-rebuild-categories', '''
        CREATE TABLE categories_new(_id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, sort INTEGER NOT NULL,
            flags INTEGER NOT NULL, manga_order TEXT NOT NULL);
        INSERT INTO categories_new SELECT _id, name, sort, flags, manga_order FROM categories;
        DROP TABLE categories;
        ALTER TABLE categories_new RENAME TO categories;
      ''');
      final raw = sqlite3.openInMemory();
      final db = YorinDatabase.wrap(raw, shipped().take(1).toList());
      addTearDown(db.close);
      db.migrate();
      raw
        ..execute("INSERT INTO categories(_id, name, sort, flags, manga_order) VALUES (1, 'Reading', 0, 0, '')")
        ..execute('INSERT INTO mangas(_id, source, url, title, status, favorite, initialized, viewer, hideTitle, '
            "chapter_flags) VALUES (1, 1, '/m', 'M', 0, 1, 1, 0, 0, 0)")
        ..execute('INSERT INTO mangas_categories(manga_id, category_id) VALUES (1, 1)');

      final next = YorinDatabase.wrap(raw, [...shipped().take(1), rebuild]);
      expect(next.migrate(), ['v2-rebuild-categories']);
      expect(raw.select('SELECT * FROM mangas_categories'), hasLength(1));
      expect(raw.select('PRAGMA foreign_keys').first.values.first, 1);
    });

    test('a migration leaving foreign key violations is rolled back', () {
      final bad = [
        ...shipped().take(1),
        const Migration('v2-orphans', 'PRAGMA defer_foreign_keys = ON; '
            "INSERT INTO chapters(manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, "
            "source_order, date_fetch, date_upload) VALUES (42, '/c', 'c', 0, 0, 0, 0, 1, 0, 0, 0);"),
      ];
      final db = YorinDatabase.wrap(sqlite3.openInMemory(), bad);
      addTearDown(db.close);
      expect(db.migrate, throwsA(isA<ForeignKeyViolationException>()));
      expect(db.applied(), ['v1-j2k-20']);
      expect(db.raw.select('SELECT * FROM chapters'), isEmpty);
    });

    test('foreign keys cascade', () {
      final db = YorinDatabase.openInMemory(shipped());
      addTearDown(db.close);
      db.raw
        ..execute("INSERT INTO media(_id, source_id, url, title) VALUES (1, 7, '/a', 'Show')")
        ..execute("INSERT INTO media_episode(media_id, url, name) VALUES (1, '/a/1', 'E1')")
        ..execute('DELETE FROM media WHERE _id = 1');
      expect(db.raw.select('SELECT * FROM media_episode'), isEmpty);
    });
  });
}
