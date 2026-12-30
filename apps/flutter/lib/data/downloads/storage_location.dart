/// Android's "Storage location" (native `StoragePreferences.baseStorageDirectory`, Settings > Data and storage and the
/// onboarding Library step): the folder the user picked with the system's tree picker.
///
/// What the Flutter app does with it, honestly: chapter downloads and local series are read and written with
/// `dart:io` in the app's own storage, which no folder grant can reach, so the chosen folder is (1) copied in once
/// (`downloads/` and `local/`, by [SafMigration]: verified copy, nothing in the folder changed or deleted) and
/// (2) given every automatic backup (`autobackup/`, newest kept as the backup slots say). New downloads are not written
/// to it. Never choosing a folder changes nothing: downloads keep working from the app's storage.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/services/plugins/saf_sync_storage.dart';
import '../settings/setting_keys.dart';
import '../settings/settings_providers.dart';
import 'saf_migration.dart';

abstract final class StorageLocation {
  /// The folder's name as the user knows it: `content://…/tree/primary%3AYorin` is "Yorin"; a path is its last
  /// segment. Empty for nothing chosen.
  static String displayName(String tree) {
    if (tree.isEmpty) return '';
    var id = tree;
    final at = tree.indexOf('/tree/');
    if (tree.startsWith('content://') && at >= 0) {
      id = tree.substring(at + 6);
      final document = id.indexOf('/document/');
      if (document >= 0) id = id.substring(0, document);
    }
    try {
      id = Uri.decodeComponent(id);
    } catch (_) {
      // Left as it is.
    }
    id = id.replaceAll(RegExp(r'[:/]+$'), '');
    final cut = id.lastIndexOf(RegExp(r'[:/]'));
    final name = cut >= 0 ? id.substring(cut + 1) : id;
    return name.isEmpty ? id : name;
  }
}

/// The write side of the chosen folder; a fake in tests.
abstract interface class StorageMirrorPort {
  /// Puts [source] into [child] of [tree] as [name]; true when it arrived complete.
  Future<bool> exportFile(String tree, String child, String name, String source);

  /// Removes our backups in [child] beyond the newest [keep].
  Future<int> pruneBackups(String tree, String child, int keep);
}

class ChannelStorageMirrorPort implements StorageMirrorPort {
  const ChannelStorageMirrorPort();
  static const _channel = MethodChannel('app.yorin/saf_storage');

  @override
  Future<bool> exportFile(String tree, String child, String name, String source) async =>
      (await _channel.invokeMethod<bool>('exportFile', {'tree': tree, 'child': child, 'name': name, 'src': source})) ?? false;

  @override
  Future<int> pruneBackups(String tree, String child, int keep) async =>
      ((await _channel.invokeMethod<num>('pruneBackups', {'tree': tree, 'child': child, 'keep': keep})) ?? 0).toInt();
}

final storageMirrorPortProvider = Provider<StorageMirrorPort>((ref) => const ChannelStorageMirrorPort());

/// The folder child that holds automatic backups (native `StorageManager.AUTOMATIC_BACKUPS_PATH`).
const storageBackupFolder = 'autobackup';

/// Copies a finished automatic backup into the chosen folder, best effort: a folder that is gone or full never fails
/// the backup that was already written.
Future<void> mirrorBackupToStorage(Ref ref, File backup, {required int keep}) async {
  if (!Platform.isAndroid) return;
  try {
    final store = await ref.read(settingsStoreProvider.future);
    final tree = store.get(SettingKeys.androidStorageDir);
    if (tree.isEmpty) return;
    final port = ref.read(storageMirrorPortProvider);
    final name = backup.uri.pathSegments.last;
    if (await port.exportFile(tree, storageBackupFolder, name, backup.path)) {
      await port.pruneBackups(tree, storageBackupFolder, keep < 1 ? 1 : keep);
    }
  } catch (_) {
    // The copy is a convenience; the backup itself is in its own folder.
  }
}

/// Asks for the folder and remembers it, then brings in what the folder holds. Null when cancelled; throws
/// [PlatformException] when no picker exists.
Future<SafMigrationResult?> chooseStorageLocation(WidgetRef ref) async {
  final picked = await SafSyncStorage.pick();
  if (picked == null) return null;
  final store = await ref.read(settingsStoreProvider.future);
  await store.set(SettingKeys.androidStorageDir, picked.uri);
  // A new folder is copied in even when an earlier one finished.
  await store.set(SettingKeys.androidStorageMigratedAt, 0);
  ref.invalidate(safMigrationProvider);
  return ref.read(safMigrationProvider.future).then((r) => r ?? const SafMigrationResult(SafMigrationStatus.nothingToMove));
}
