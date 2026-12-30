/// The schema migrations: the iOS GRDB migrator, exported per identifier (docs/flutter-rewrite.md section 3).
///
/// `tool/sync_migrations.dart` copies the shared files into `assets/migrations/` with an `index.txt` that lists
/// them in order. The app reads them from the asset bundle (`migration_assets.dart`), tests from the file system.
/// No Flutter imports here.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// One GRDB migration, named by the identifier iOS registers it under.
class Migration {
  const Migration(this.id, this.sql);

  final String id;
  final String sql;

  @override
  String toString() => 'Migration($id)';
}

/// The file listing the migrations in order.
const migrationIndexFile = 'index.txt';

/// The asset folder the migrations ship in.
const migrationAssetDir = 'assets/migrations';

/// The GRDB identifier in an exported file name: `012_v8-title-alias.sql` is `v8-title-alias`.
String migrationIdOf(String fileName) {
  final base = p.basename(fileName);
  final underscore = base.indexOf('_');
  if (underscore < 0 || !base.endsWith('.sql')) {
    throw FormatException('Not a migration file name', fileName);
  }
  return base.substring(underscore + 1, base.length - '.sql'.length);
}

/// The file names in `index.txt`, in order. Blank lines are ignored.
List<String> parseMigrationIndex(String text) =>
    [for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()];

/// Reads the index, then each file it names, through [read] (an asset bundle or the file system).
Future<List<Migration>> loadMigrations(Future<String> Function(String fileName) read) async {
  final names = parseMigrationIndex(await read(migrationIndexFile));
  final migrations = <Migration>[];
  for (final name in names) {
    migrations.add(Migration(migrationIdOf(name), await read(name)));
  }
  _checkUnique(migrations);
  return migrations;
}

/// The migrations in a folder laid out like `assets/migrations/` (tests and tools).
List<Migration> loadMigrationsFromDirectory(String dir) {
  final names = parseMigrationIndex(File(p.join(dir, migrationIndexFile)).readAsStringSync());
  final migrations = [
    for (final name in names) Migration(migrationIdOf(name), File(p.join(dir, name)).readAsStringSync()),
  ];
  _checkUnique(migrations);
  return migrations;
}

void _checkUnique(List<Migration> migrations) {
  final ids = <String>{};
  for (final m in migrations) {
    if (!ids.add(m.id)) throw StateError('Duplicate migration identifier ${m.id}');
  }
}
