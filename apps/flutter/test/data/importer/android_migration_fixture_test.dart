// The in-place update from a recorded native Android install (contracts/fixtures/migration/android), without a device:
// tool/update_test/android/run.py does the same on an emulator, with the secrets and the files in shared storage.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/import_models.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';


const _fixture = '../../contracts/fixtures/migration/android';

void main() {
  test('the recorded native Android install comes over whole, and the old files stay as they were', () async {
    final root = Directory.systemTemp.createTempSync('yorin-android-fixture-');
    addTearDown(() => root.deleteSync(recursive: true));
    // The folder's name is the application id, which names the main preferences file.
    final data = Directory(p.join(root.path, 'app.yorin.nightly'));
    for (final e in Directory(_fixture).listSync(recursive: true).whereType<File>()) {
      final target = p.join(data.path, p.relative(e.path, from: _fixture));
      Directory(p.dirname(target)).createSync(recursive: true);
      e.copySync(target);
    }
    final expected = jsonDecode(File('$_fixture/expected.json').readAsStringSync()) as Map<String, Object?>;
    final paths = AndroidImportPaths.fromSupportDirectory(p.join(data.path, 'files'));
    final migrations = loadMigrationsFromDirectory(migrationAssetDir);
    final backend = MemorySettingsBackend();
    final outcome = await AndroidDataImporter(paths: paths, migrations: migrations, settings: SettingsStore(backend), useIsolate: false).run();
    expect(outcome.status, ImportStatus.imported, reason: '${outcome.error} ${outcome.errors}');
    expect(outcome.failedTitles, isEmpty);

    final db = YorinDatabase.open(paths.target, migrations);
    addTearDown(db.close);
    int count(String sql) => db.raw.select(sql).first.values.first! as int;
    final library = expected['library']! as Map<String, Object?>;
    expect(count('SELECT COUNT(*) FROM mangas WHERE favorite = 1'), library['favorites']);
    expect(count('SELECT COUNT(*) FROM chapters WHERE read = 1'), library['chaptersRead']);
    expect(count('SELECT COUNT(*) FROM history'), library['history']);
    expect(count('SELECT COUNT(*) FROM manga_sync'), library['tracks']);
    for (final MapEntry(:key, :value) in (expected['tables']! as Map<String, Object?>).entries) {
      expect(count('SELECT COUNT(*) FROM $key'), value, reason: key);
    }
    expect(
      count('SELECT (SELECT COUNT(*) FROM mangas WHERE pinned_at > 0) + (SELECT COUNT(*) FROM media WHERE pinned_at > 0) + (SELECT COUNT(*) FROM novel WHERE pinned_at > 0)'),
      expected['pins'],
    );
    expect([for (final r in db.raw.select('SELECT name FROM categories')) r['name']], containsAll(expected['categories']! as List));
    for (final MapEntry(:key, :value) in (expected['settings']! as Map<String, Object?>).entries) {
      final got = backend.read(key);
      expect(got is List ? ([...got]..sort()) : got, value, reason: key);
    }
    for (final name in const ['media_continue_hidden', 'player_stream_memory', 'reader_series_auto_scroll_speeds']) {
      expect(backend.read(name), isNotNull, reason: name);
    }

    for (final name in AndroidImportPaths.legacyDatabases.take(3)) {
      expect(File(paths.legacyDb(name)).existsSync(), isTrue, reason: '$name stays');
    }
  });
}
