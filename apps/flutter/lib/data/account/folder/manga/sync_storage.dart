/// Where the sync folder's files live: `<picked folder>/Shiori Sync/<directory>/<file>` (iOS `SyncFolder.swift`,
/// Android `SyncFiles.kt`). A plain folder is read with `dart:io`; an Android document tree (the
/// `content://` URI the native app's `folder_sync_tree_uri` holds) through the `app.yorin/sync_folder` channel, so
/// the folder a user picked in the native app keeps working with no new pick. No Flutter imports except the channel,
/// which lives in `sync_saf_storage.dart`.
library;

import 'dart:io';

/// The folder's name inside the picked one. Never changes: every app reads it.
const syncFolderName = 'Shiori Sync';

abstract interface class SyncStorage {
  /// File names in `Shiori Sync/<directory>` (empty when it does not exist yet), placeholders included.
  Future<List<String>> list(String directory);

  /// A file's bytes, or null when it is not there.
  Future<List<int>?> read(String directory, String name);

  /// Writes a file whole, so a drive never hands out a half-written one. Creates the directory.
  Future<void> write(String directory, String name, List<int> bytes);

  /// Removes a file; a missing one is not an error.
  Future<void> remove(String directory, String name);

  /// Whether a file exists.
  Future<bool> exists(String directory, String name);
}

class IoSyncStorage implements SyncStorage {
  const IoSyncStorage(this.root);

  final Directory root;

  Directory _dir(String directory) =>
      Directory('${root.path}${Platform.pathSeparator}$syncFolderName${Platform.pathSeparator}$directory');

  File _file(String directory, String name) => File('${_dir(directory).path}${Platform.pathSeparator}$name');

  @override
  Future<List<String>> list(String directory) async {
    final dir = _dir(directory);
    if (!await dir.exists()) return const [];
    return [
      await for (final e in dir.list(followLinks: false))
        if (e is File) e.uri.pathSegments.last,
    ];
  }

  @override
  Future<List<int>?> read(String directory, String name) async {
    final file = _file(directory, name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String directory, String name, List<int> bytes) async {
    await _dir(directory).create(recursive: true);
    final target = _file(directory, name);
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
  }

  @override
  Future<void> remove(String directory, String name) async {
    final file = _file(directory, name);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<bool> exists(String directory, String name) => _file(directory, name).exists();
}

/// The real file name behind an iCloud placeholder (`.name.json.icloud`), if [name] is one for [extension].
String? syncPlaceholderTarget(String name, String extension) {
  if (!name.startsWith('.') || !name.endsWith('.icloud')) return null;
  final target = name.substring(1, name.length - '.icloud'.length);
  return target.endsWith('.$extension') ? target : null;
}

/// The files of one directory, split into ready ones and ones still downloading from a cloud drive.
Future<({List<String> ready, List<String> pending})> listSyncFiles(
  SyncStorage storage,
  String directory,
  String extension,
) async {
  final ready = <String>[];
  final pending = <String>[];
  for (final name in await storage.list(directory)) {
    final placeholder = syncPlaceholderTarget(name, extension);
    if (placeholder != null) {
      pending.add(placeholder);
      continue;
    }
    if (name.startsWith('.') || !name.endsWith('.$extension')) continue;
    ready.add(name);
  }
  ready.sort();
  pending.removeWhere(ready.contains);
  return (ready: ready, pending: pending);
}
