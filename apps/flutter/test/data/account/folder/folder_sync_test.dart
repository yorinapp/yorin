import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_row.dart';
import 'package:yorin/data/account/folder/folder_sync.dart';
import 'package:yorin/features/account/sync/sync_schedule.dart';

CloudRow _library(String key, int at, {bool deleted = false}) => CloudRow(
  table: CloudTable.library,
  itemKey: key,
  kind: 'manga',
  data: {'title': key, 'favorite': !deleted},
  updatedAt: at,
  deleted: deleted,
);

CloudRow _progress(String key, String unit, int at, int page) => CloudRow(
  table: CloudTable.progress,
  itemKey: key,
  unitKey: unit,
  data: {'position_ms': page, 'read': false},
  updatedAt: at,
);

CloudRow _category(String name, int at) =>
    CloudRow(table: CloudTable.categories, categoryKey: 'manga:${name.toLowerCase()}', data: {'name': name, 'order': 1}, updatedAt: at);

void main() {
  const phone = FolderSyncDevice(installId: 'aaaa', name: 'iPhone', model: 'ios', appVersion: '1.0');

  group('FolderSyncFile', () {
    test('round-trips rows of every table through gzipped JSON', () async {
      final file = FolderSyncFile(
        device: phone,
        writtenAt: 1700000000000,
        rows: [
          _library('manga:1:/a', 1000),
          _progress('manga:1:/a', 'ch:/a/1', 2000, 7),
          _category('Reading', 3000),
          _library('manga:1:/gone', 4000, deleted: true),
        ],
      );
      final decoded = await FolderSyncFile.read(await file.encoded());
      expect(decoded.device, phone);
      expect(decoded.writtenAt, 1700000000000);
      expect(decoded.rows.length, 4);
      expect(decoded.rowsFingerprint, file.rowsFingerprint);
      expect(decoded.libraryCount, 1);
    });

    test('the fingerprint does not depend on the order of the rows', () {
      final a = FolderSyncFile(device: phone, writtenAt: 1, rows: [_library('manga:1:/a', 1), _library('manga:1:/b', 2)]);
      final b = FolderSyncFile(device: phone, writtenAt: 9, rows: [_library('manga:1:/b', 2), _library('manga:1:/a', 1)]);
      expect(a.rowsFingerprint, b.rowsFingerprint);
    });

    test('a file from a newer format is refused with the device named', () {
      expect(
        () => FolderSyncFile.decode({
          'fv': 9,
          'mr': 9,
          'd': phone.toJson(),
          'at': 1,
          'rows': const [],
        }),
        throwsA(isA<FolderSyncNewerFormat>().having((e) => e.deviceName, 'device', 'iPhone')),
      );
    });

    test('rows of unknown tables or without keys are skipped', () {
      final file = FolderSyncFile.decode({
        'fv': 1,
        'mr': 1,
        'd': phone.toJson(),
        'at': 1,
        'rows': [
          {'t': 'future', 'item_key': 'x', 'updated_at': '2026-01-01T00:00:00.000Z', 'data': {}},
          {'t': 'library', 'item_key': '', 'updated_at': '2026-01-01T00:00:00.000Z', 'data': {}},
          {'t': 'library', 'item_key': 'manga:1:/a', 'kind': 'manga', 'updated_at': '2026-01-01T00:00:00.000Z', 'data': {}},
        ],
      });
      expect(file.rows.length, 1);
    });
  });

  group('FolderSyncFolder', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('folder_sync_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('writes and lists device files, ignoring temp files and iCloud placeholders', () async {
      final folder = FolderSyncFolder(temp);
      expect((await folder.list()).ready, isEmpty);
      await folder.write([1, 2, 3], 'aaaa');
      await folder.write([4], 'bbbb');
      File('${folder.rowsDirectory.path}/.cccc.json.gz.icloud').writeAsStringSync('');
      File('${folder.rowsDirectory.path}/notes.txt').writeAsStringSync('x');
      final listing = await folder.list();
      expect([for (final f in listing.ready) f.uri.pathSegments.last], ['aaaa.json.gz', 'bbbb.json.gz']);
      expect(listing.pending, ['cccc.json.gz']);
      await folder.remove('aaaa');
      expect((await folder.list()).ready.length, 1);
    });

    test('placeholderTarget names the real file', () {
      expect(FolderSyncFolder.placeholderTarget('.x.json.gz.icloud'), 'x.json.gz');
      expect(FolderSyncFolder.placeholderTarget('x.json.gz'), isNull);
      expect(FolderSyncFolder.placeholderTarget('.x.txt.icloud'), isNull);
    });
  });

  group('SyncSchedule', () {
    final now = DateTime(2026, 12, 15, 12);
    test('manual never syncs on its own, automatic always', () {
      for (final t in SyncTrigger.values) {
        expect(SyncSchedule.shouldSync(frequency: SyncFrequency.manual, trigger: t, now: now), isFalse);
        expect(SyncSchedule.shouldSync(frequency: SyncFrequency.automatic, trigger: t, now: now), isTrue);
      }
    });
    test('daily waits 24 hours and ignores reading', () {
      final recent = now.subtract(const Duration(hours: 3));
      final old = now.subtract(const Duration(hours: 25));
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.daily, trigger: SyncTrigger.foreground, lastSync: recent, now: now), isFalse);
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.daily, trigger: SyncTrigger.foreground, lastSync: old, now: now), isTrue);
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.daily, trigger: SyncTrigger.readingPosition, lastSync: old, now: now), isFalse);
      expect(SyncSchedule.nextAutomaticSync(frequency: SyncFrequency.daily, lastSync: recent, now: now), recent.add(const Duration(hours: 24)));
    });
  });
}
