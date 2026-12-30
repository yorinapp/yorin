// Copies the canonical schema migrations into the app's assets (docs/flutter-rewrite.md section 3, "Database").
//
// The source is the iOS GRDB migrator, exported to apps/desktop/crates/yorin-db/migrations/NNN_<identifier>.sql by
// `just desktop-export-schema`. Only the shared files are copied: desktop-only migrations live in its `desktop/`
// folder (`v900+`) and never reach the phone apps. The files are copied byte for byte, plus `index.txt`, which lists
// them in order, one file name per line (Flutter assets cannot be listed at run time).
//
//   dart run tool/sync_migrations.dart          copy, and delete stale .sql files
//   dart run tool/sync_migrations.dart --check  exit 1 when assets/migrations is out of date (CI)
//
// Run from apps/flutter.
import 'dart:io';

import 'package:path/path.dart' as p;

const sourceDir = '../desktop/crates/yorin-db/migrations';
const targetDir = 'assets/migrations';
const indexFile = 'index.txt';

/// `001_v1-j2k-20.sql` and the like: a number, an underscore, the GRDB identifier.
final migrationFile = RegExp(r'^\d{3}_.+\.sql$');

void main(List<String> args) {
  final check = args.contains('--check');
  final source = Directory(sourceDir);
  if (!source.existsSync()) {
    stderr.writeln('Not found: $sourceDir (run from apps/flutter)');
    exit(2);
  }
  final names = source
      .listSync()
      .whereType<File>()
      .map((f) => p.basename(f.path))
      .where(migrationFile.hasMatch)
      .toList()
    ..sort();
  final wanted = <String, String>{
    for (final n in names) n: File(p.join(sourceDir, n)).readAsStringSync(),
    indexFile: '${names.join('\n')}\n',
  };

  final target = Directory(targetDir)..createSync(recursive: true);
  final present = target
      .listSync()
      .whereType<File>()
      .map((f) => p.basename(f.path))
      .where((n) => n == indexFile || n.endsWith('.sql'))
      .toSet();
  final stale = present.difference(wanted.keys.toSet());
  final changed = [
    for (final e in wanted.entries)
      if (!present.contains(e.key) || File(p.join(targetDir, e.key)).readAsStringSync() != e.value) e.key,
  ];

  if (check) {
    if (stale.isEmpty && changed.isEmpty) {
      stdout.writeln('assets/migrations is up to date (${names.length} migrations).');
      return;
    }
    stderr.writeln('assets/migrations is out of date. Changed: $changed, stale: ${stale.toList()}');
    stderr.writeln('Run: dart run tool/sync_migrations.dart');
    exit(1);
  }
  for (final n in stale) {
    File(p.join(targetDir, n)).deleteSync();
  }
  for (final n in changed) {
    File(p.join(targetDir, n)).writeAsStringSync(wanted[n]!);
  }
  stdout.writeln('Synced ${names.length} migrations (${changed.length} written, ${stale.length} removed).');
}
