import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/saf_migration.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

class FakePort implements SafStoragePort {
  FakePort({this.bytes = 100, this.free = 1000, this.failed = 0, this.has = const {'downloads', 'local'}});
  final int bytes;
  final int free;
  final int failed;
  final Set<String> has;
  final copied = <String>[];

  @override
  Future<({bool exists, int bytes, int files})> measure(String tree, String child) async =>
      (exists: has.contains(child), bytes: has.contains(child) ? bytes : 0, files: has.contains(child) ? 2 : 0);

  @override
  Future<({int copied, int failed, int skipped})> copy(String tree, String child, String dest) async {
    copied.add('$child>$dest');
    return (copied: 2, failed: failed, skipped: 0);
  }

  @override
  Future<int> freeBytes(String dest) async => free;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('saf_migration'));
  tearDown(() => tmp.deleteSync(recursive: true));

  SettingsStore store({String dir = 'content://tree/Yorin'}) =>
      SettingsStore(MemorySettingsBackend({SettingKeys.androidStorageDir.name: dir}));

  SafMigration migration(SafStoragePort port, SettingsStore s) =>
      SafMigration(port: port, store: s, downloadsRoot: Directory('${tmp.path}/Downloads'), localRoot: Directory('${tmp.path}/local'));

  test('copies downloads and local, then marks it done', () async {
    final port = FakePort();
    final s = store();
    final r = await migration(port, s).run();
    expect(r.status, SafMigrationStatus.moved);
    expect(r.files, 4);
    expect(port.copied, ['downloads>${tmp.path}/Downloads', 'local>${tmp.path}/local']);
    expect(s.get(SettingKeys.androidStorageMigratedAt), greaterThan(0));
    // Done once: a second run does nothing.
    expect((await migration(port, s).run()).status, SafMigrationStatus.nothingToMove);
    expect(port.copied.length, 2);
  });

  test('not enough space copies nothing and is retried', () async {
    final port = FakePort(bytes: 900, free: 1000);
    final s = store();
    expect((await migration(port, s).run()).status, SafMigrationStatus.notEnoughSpace);
    expect(port.copied, isEmpty);
    expect(s.get(SettingKeys.androidStorageMigratedAt), 0);
  });

  test('a failed file leaves the marker unset', () async {
    final s = store();
    expect((await migration(FakePort(failed: 1), s).run()).status, SafMigrationStatus.incomplete);
    expect(s.get(SettingKeys.androidStorageMigratedAt), 0);
  });

  test('no old folder or nothing in it', () async {
    expect((await migration(FakePort(), store(dir: '')).run()).status, SafMigrationStatus.nothingToMove);
    final s = store();
    expect((await migration(FakePort(has: {}), s).run()).status, SafMigrationStatus.nothingToMove);
    expect(s.get(SettingKeys.androidStorageMigratedAt), greaterThan(0));
  });
}
