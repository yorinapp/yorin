import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_small_stores.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/features/stremio/data/stremio_storage.dart' show StremioKeys;

void main() {
  late Directory root;
  late AndroidImportPaths paths;
  late MemoryStremioAccountPrefs stremio;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_small_stores');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'), packageName: 'app.yorin');
    for (final d in [paths.supportDir, paths.databasesDir, paths.sharedPrefsDir]) {
      Directory(d).createSync(recursive: true);
    }
    stremio = MemoryStremioAccountPrefs();
  });
  tearDown(() => root.deleteSync(recursive: true));

  void prefs(String name, String body) => File(p.join(paths.sharedPrefsDir, '$name.xml')).writeAsStringSync('<map>$body</map>');
  LegacySmallStoresImport import() => LegacySmallStoresImport(stremio: stremio);

  test('the Stremio account details come across; what this app holds already stays', () async {
    prefs('stremio_import', '''
<string name="stremio_import_email">me@example.test</string>
<long name="stremio_import_last_mtime" value="1700000000123" />
<long name="stremio_import_last_at" value="1700000500000" />''');
    await stremio.setInt(StremioKeys.lastImportAt, 5);
    final issues = await import().apply(paths);
    expect(issues, isEmpty);
    expect(stremio.string(StremioKeys.email), 'me@example.test');
    expect(stremio.integer(StremioKeys.lastMtime), 1700000000123);
    expect(stremio.integer(StremioKeys.lastImportAt), 5);
  });

  test('no Stremio file is no change', () async {
    await import().apply(paths);
    expect(stremio.values, isEmpty);
  });

  test('queued chapter downloads are named, in queue order; unknown chapters are left out', () async {
    final db = sqlite3.open(paths.legacyDb(AndroidImportPaths.mangaDb));
    db.execute('CREATE TABLE manga(id INTEGER PRIMARY KEY, remote_title TEXT)');
    db.execute('CREATE TABLE chapter(id INTEGER PRIMARY KEY, manga_id INTEGER, remote_name TEXT)');
    db.execute("INSERT INTO manga VALUES (1, 'First Series'), (2, 'Second Series')");
    db.execute("INSERT INTO chapter VALUES (10, 1, 'Chapter 1'), (11, 1, 'Chapter 2'), (20, 2, 'Chapter 9')");
    db.close();
    prefs('active_downloads', '''
<string name="20">{"mangaId":2,"chapterId":20,"order":0}</string>
<string name="11">{"mangaId":1,"chapterId":11,"order":2}</string>
<string name="10">{"mangaId":1,"chapterId":10,"order":1}</string>
<string name="99">{"mangaId":9,"chapterId":99,"order":3}</string>
<string name="bad">not json</string>''');
    final issues = await import().apply(paths);
    expect(issues, hasLength(1));
    expect(issues.single.area, MigrationArea.downloads);
    expect(issues.single.items, ['Second Series · Chapter 9', 'First Series · Chapter 1', 'First Series · Chapter 2']);
  });

  test('an empty queue is no issue', () async {
    prefs('active_downloads', '');
    expect(await import().apply(paths), isEmpty);
  });
}
