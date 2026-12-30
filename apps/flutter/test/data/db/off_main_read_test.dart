// Reads and watches that run on a background isolate (iPhone feedback, 18 Dec: a recap took 138 ms on the UI thread,
// and every reading-progress write re-ran the library's query there).
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/off_main_read.dart';
import 'package:yorin/data/db/yorin_database.dart';

int _count(YorinDatabase db, String table) => db.raw.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int;

(int, String) _countWithIsolate(YorinDatabase db, String table) => (_count(db, table), Isolate.current.debugName ?? '');

Future<YorinDatabase> _file() async {
  final dir = await Directory.systemTemp.createTemp('off_main');
  addTearDown(() => dir.delete(recursive: true));
  final db = YorinDatabase.open('${dir.path}/t.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  return db;
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test(
    'watchOffMainIsolate reads on another isolate, again after writes, once more for writes during a read',
    () async {
      final db = await _file();
      final values = <(int, String)>[];
      final sub = watchOffMainIsolate(db, {'categories'}, 'categories', _countWithIsolate).listen(values.add);
      await _until(() => values.isNotEmpty);
      expect(values.single, (0, 'db-read'));

      for (var i = 0; i < 20; i++) {
        db.write({
          'categories',
        }, (raw) => raw.execute("INSERT INTO categories(name, sort, flags, manga_order) VALUES ('c$i', $i, 0, '')"));
      }
      await _until(() => values.isNotEmpty && values.last.$1 == 20);
      expect(values.last.$1, 20);
      // A burst does not read once per write.
      expect(values.length, lessThan(6));

      // Other tables do not wake it.
      final before = values.length;
      db.write({'mangas'}, (raw) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(values.length, before);
      await sub.cancel();
    },
  );

  test('an in-memory database is watched as before, on this isolate', () async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    expect(databaseFilePath(db), isNull);
    final values = <(int, String)>[];
    final sub = watchOffMainIsolate(db, {'categories'}, 'categories', _countWithIsolate).listen(values.add);
    await pumpEventQueue();
    expect(values.single.$1, 0);
    expect(values.single.$2, isNot('db-read'));
    await sub.cancel();
  });
}
