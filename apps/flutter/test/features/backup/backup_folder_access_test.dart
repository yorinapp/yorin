import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/backup/automatic_backups.dart';
import 'package:yorin/features/backup/backup_files.dart';
import 'package:yorin/features/backup/backup_settings_screen.dart' show backupErrorText;

/// Stands in for the iOS bookmark: the stored path resolves to [resolved], and every use is recorded.
class _BookmarkedFolders implements BackupFilesPort {
  _BookmarkedFolders(this.resolved);
  final String resolved;
  final opened = <String>[];
  var open = 0;

  @override
  Future<T> withFolder<T>(String path, Future<T> Function(String path) body) async {
    opened.add(path);
    open++;
    try {
      return await body(resolved);
    } finally {
      open--;
    }
  }

  @override
  Future<PickedFile?> pickBackupFile() async => null;

  @override
  Future<String?> pickFolder() async => null;

  @override
  Future<bool> saveFile(String fileName, Uint8List bytes) async => false;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('yorin-backups'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ProviderContainer> container(_BookmarkedFolders port, {String folder = '/picked/iCloud/Yorin'}) async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(AutomaticBackupKeys.folder, folder);
    final c = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        backupFilesPortProvider.overrideWithValue(port),
        localBackupFolderProvider.overrideWithValue(() async => Directory('${dir.path}/local')),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a picked folder is listed and read through its bookmark (iOS withFolder), access closed after', () async {
    File('${dir.path}/tachiyomi_2026-12-01_10-00.tachibk').writeAsBytesSync([1, 2, 3]);
    File('${dir.path}/notes.txt').writeAsStringSync('x');
    final port = _BookmarkedFolders(dir.path);
    final c = await container(port);
    final backups = c.read(automaticBackupsProvider.notifier);

    final files = await backups.backups();
    expect(files.map((f) => f.fileName), ['tachiyomi_2026-12-01_10-00.tachibk']);
    expect(port.opened, ['/picked/iCloud/Yorin']);
    expect(port.open, 0);

    expect(await backups.read(files.single.path), [1, 2, 3]);
    expect(port.opened, hasLength(2));
    expect(port.open, 0);
  });

  test('the local folder needs no bookmark', () async {
    final port = _BookmarkedFolders(dir.path);
    final c = await container(port, folder: '');
    expect(await c.read(automaticBackupsProvider.notifier).backups(), isEmpty);
    expect(port.opened, isEmpty);
  });

  test('errors show without Dart or channel wrappers (iOS localizedDescription)', () {
    expect(backupErrorText(Exception('Not a backup')), 'Not a backup');
    expect(backupErrorText(PlatformException(code: 'bookmark', message: 'No access')), 'No access');
    expect(backupErrorText(const FilesUnavailableException()), "Files can't be opened on this device.");
  });
}
