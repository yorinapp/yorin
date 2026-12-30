import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/pre_switch_backup.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('pre_switch_'));
  tearDown(() async => dir.delete(recursive: true));

  Future<File> write(String name, {String body = 'backup', DateTime? modified}) async {
    final file = await File(p.join(dir.path, name)).writeAsString(body);
    if (modified != null) await file.setLastModified(modified);
    return file;
  }

  test('the native apps write to these places', () {
    final paths = AndroidImportPaths.fromSupportDirectory('/data/user/0/app.yorin/files');
    expect(paths.preSwitchBackupDir, '/data/user/0/app.yorin/files/pre-switch-backup');
    expect(PreSwitchBackup.iosDirectory('/var/mobile/Documents'), '/var/mobile/Documents/Backups');
  });

  test('matches only finished pre-switch backups', () {
    expect(PreSwitchBackup.isPreSwitchBackup('yorin-pre-switch-84.tachibk'), isTrue);
    expect(PreSwitchBackup.isPreSwitchBackup('yorin-pre-switch-84.tachibk.partial'), isFalse);
    expect(PreSwitchBackup.isPreSwitchBackup('yorin-pre-switch-.tachibk'), isFalse);
    expect(PreSwitchBackup.isPreSwitchBackup('tachiyomi_2026-11-01_10-00.tachibk'), isFalse);
    expect(PreSwitchBackup.buildOf('yorin-pre-switch-84.tachibk'), 84);
    expect(PreSwitchBackup.buildOf('yorin-pre-switch-x.tachibk'), -1);
  });

  test('finds the highest build, skipping partial, empty and other files', () async {
    await write('yorin-pre-switch-9.tachibk', modified: DateTime(2026, 12, 18));
    await write('yorin-pre-switch-84.tachibk', modified: DateTime(2026, 12, 1));
    await write('yorin-pre-switch-85.tachibk.partial');
    await write('yorin-pre-switch-86.tachibk', body: '');
    await write('tachiyomi_2026-12-19_10-00.tachibk');
    final newest = await PreSwitchBackup.newestIn(dir.path);
    expect(p.basename(newest!.path), 'yorin-pre-switch-84.tachibk');
  });

  test('a missing folder or no backup finds nothing', () async {
    expect(await PreSwitchBackup.newestIn(p.join(dir.path, 'missing')), isNull);
    await write('notes.txt');
    expect(await PreSwitchBackup.newestIn(dir.path), isNull);
  });
}
