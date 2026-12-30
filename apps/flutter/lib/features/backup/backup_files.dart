/// Picking, saving and sharing files for backups. The platform side is behind [BackupFilesPort]; the plugin that
/// implements it is `file_picker` (`FilePicker.platform.pickFiles(withData: true)`, `saveFile(bytes:)` and
/// `getDirectoryPath()`), with `share_plus` as the fallback for saving on iOS. Until wired, every call reports
/// that files are not available.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A file the user picked.
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

abstract interface class BackupFilesPort {
  /// Asks for a backup file (`.tachibk`, `.proto.gz`, `.pas4`, or any file); null when cancelled.
  Future<PickedFile?> pickBackupFile();

  /// Lets the user save [bytes] as [fileName] (the Files export picker on iOS, the save dialog elsewhere). True when
  /// saved.
  Future<bool> saveFile(String fileName, Uint8List bytes);

  /// Asks for a folder for automatic backups; its path, or null when cancelled. On iOS a folder in iCloud Drive
  /// keeps backups in iCloud.
  Future<String?> pickFolder();

  /// Runs [body] with the picked folder at [path] open, given the folder's current path. On iOS a folder outside
  /// the app (iCloud Drive, another provider) is kept as a security-scoped bookmark and every use resolves it and
  /// starts and stops accessing it (iOS `AutomaticBackups.withFolder`, `SyncController.runOnce`), so it keeps
  /// working after a relaunch. Elsewhere it just runs [body] with [path].
  Future<T> withFolder<T>(String path, Future<T> Function(String path) body);
}

class FilesUnavailableException implements Exception {
  const FilesUnavailableException();
  @override
  String toString() => "Files can't be opened on this device.";
}

/// The default until `file_picker` is wired: nothing can be picked or saved.
class UnavailableBackupFilesPort implements BackupFilesPort {
  const UnavailableBackupFilesPort();

  @override
  Future<PickedFile?> pickBackupFile() => throw const FilesUnavailableException();

  @override
  Future<bool> saveFile(String fileName, Uint8List bytes) => throw const FilesUnavailableException();

  @override
  Future<String?> pickFolder() => throw const FilesUnavailableException();

  @override
  Future<T> withFolder<T>(String path, Future<T> Function(String path) body) => body(path);
}

final backupFilesPortProvider = Provider<BackupFilesPort>((ref) => const UnavailableBackupFilesPort());
