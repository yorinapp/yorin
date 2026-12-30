// Backups made and restored on a background isolate (Android tester, 19 Dec: a restore and the launch's automatic
// backup of a big library ran on the UI isolate, which on Android is the main thread, so the app stopped
// responding).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/backup_restore.dart';
import 'package:yorin/data/backup/backup_service.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

Future<YorinDatabase> _file(String name) async {
  final dir = await Directory.systemTemp.createTemp('backup_off_main');
  addTearDown(() => dir.delete(recursive: true));
  final db = YorinDatabase.open('${dir.path}/$name.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  return db;
}

void main() {
  test('a file database exports and restores off the UI isolate, and the restore is announced', () async {
    const codec = BackupCodec(appId: ShioriExtras.iosAppId);
    final source = await _file('source');
    for (var i = 0; i < 50; i++) {
      source.raw.execute(
        'INSERT INTO mangas (source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, '
        "date_added) VALUES (1, '/m$i', 'M$i', 0, 1, 1, 0, 0, 0, 5)",
      );
    }
    final bytes = await BackupService(db: source, codec: codec).exportOffMain(sourceNames: {1: 'Source'});
    expect(codec.decode(bytes).manga, hasLength(50));

    final target = await _file('target');
    final heard = <Set<String>>[];
    final sub = target.changes.listen(heard.add);
    addTearDown(sub.cancel);
    final outcome = await BackupService(db: target, codec: codec).restoreFile(bytes);
    expect(outcome.result.mangaRestored, 50);
    expect(target.raw.select('SELECT COUNT(*) AS n FROM mangas WHERE favorite = 1').first['n'], 50);
    expect(heard.single, restoreTables);

    // A file that is not a backup still fails as one.
    await expectLater(
      BackupService(db: target, codec: codec).restoreFile([1, 2, 3]),
      throwsA(isNot(isA<ArgumentError>())),
    );
  });
}
