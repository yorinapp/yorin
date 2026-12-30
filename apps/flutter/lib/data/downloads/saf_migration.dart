/// Brings the downloads and the local source the native Android app kept in the folder the user picked into the app's
/// own storage, once (PARITY_AUDIT D4, `PARITY_PLAN.md` "Downloads in the user-picked folder").
///
/// Native `StorageManager` kept `downloads/<Source>/<manga>/<chapter>`, `local/` and `autobackup/` under
/// `StoragePreferences.baseStorageDirectory` (a `content://` tree URI as a rule). The Flutter app reads files with
/// `dart:io`, so the Kotlin side (`SafStorage.kt`, channel `app.yorin/saf_storage`) copies `downloads/` into
/// `<support>/Downloads` and `local/` into `<documents>/local`: the same layout, so every downloaded chapter is found.
/// The copy checks free space first, skips files that already arrived (an interrupted run continues), and never
/// changes or deletes the user's folder. The marker is set only when nothing failed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/notifications/notification_backend.dart';
import '../../features/notifications/notification_providers.dart';
import '../../l10n/l10n.dart';
import '../importer/android_importer.dart' show AndroidImportPaths;
import '../importer/legacy_settings.dart';
import '../settings/setting_keys.dart';
import '../settings/settings_providers.dart';
import '../settings/settings_store.dart';
import 'download_providers.dart';

/// The platform side; a fake in tests.
abstract interface class SafStoragePort {
  /// Whether [child] exists under [tree], its size in bytes and file count.
  Future<({bool exists, int bytes, int files})> measure(String tree, String child);

  /// Copies [child] of [tree] into [dest].
  Future<({int copied, int failed, int skipped})> copy(String tree, String child, String dest);

  Future<int> freeBytes(String dest);
}

class ChannelSafStoragePort implements SafStoragePort {
  const ChannelSafStoragePort();
  static const _channel = MethodChannel('app.yorin/saf_storage');

  @override
  Future<({bool exists, int bytes, int files})> measure(String tree, String child) async {
    final r = (await _channel.invokeMapMethod<String, Object?>('measure', {'tree': tree, 'child': child}))!;
    return (exists: r['exists'] == true, bytes: (r['bytes'] as num).toInt(), files: (r['files'] as num).toInt());
  }

  @override
  Future<({int copied, int failed, int skipped})> copy(String tree, String child, String dest) async {
    final r = (await _channel.invokeMapMethod<String, Object?>('copy', {'tree': tree, 'child': child, 'dest': dest}))!;
    return (copied: (r['copied'] as num).toInt(), failed: (r['failed'] as num).toInt(), skipped: (r['skipped'] as num).toInt());
  }

  @override
  Future<int> freeBytes(String dest) async => ((await _channel.invokeMethod<num>('freeBytes', {'dest': dest})) ?? 0).toInt();
}

enum SafMigrationStatus { nothingToMove, moved, notEnoughSpace, incomplete }

class SafMigrationResult {
  const SafMigrationResult(this.status, {this.files = 0, this.failed = 0});
  final SafMigrationStatus status;
  final int files;
  final int failed;
}

class SafMigration {
  SafMigration({required this.port, required this.store, required this.downloadsRoot, required this.localRoot, this.legacyPrefsDir});

  final SafStoragePort port;
  final SettingsStore store;
  final Directory downloadsRoot;
  final Directory localRoot;

  /// `shared_prefs` of the old app, for an install whose importer ran before the folder was remembered.
  final String? legacyPrefsDir;

  bool get isDone => store.get(SettingKeys.androidStorageMigratedAt) > 0;

  /// The folder the old app used, or null.
  String? get folder {
    final known = store.get(SettingKeys.androidStorageDir);
    if (known.isNotEmpty) return known;
    final dir = legacyPrefsDir;
    if (dir == null) return null;
    final main = LegacyPreferences.read(dir).main;
    final found = main.string('${androidAppStatePrefix}storage_dir') ?? main.string('storage_dir');
    return found == null || found.isEmpty ? null : found;
  }

  Future<SafMigrationResult> run({DateTime? now}) async {
    if (isDone) return const SafMigrationResult(SafMigrationStatus.nothingToMove);
    final tree = folder;
    if (tree == null) return const SafMigrationResult(SafMigrationStatus.nothingToMove);
    final pairs = [('downloads', downloadsRoot), ('local', localRoot)];
    var needed = 0;
    final present = <(String, Directory)>[];
    for (final (child, dest) in pairs) {
      final m = await port.measure(tree, child);
      if (!m.exists || m.files == 0) continue;
      needed += m.bytes;
      present.add((child, dest));
    }
    if (present.isEmpty) {
      await store.set(SettingKeys.androidStorageMigratedAt, (now ?? DateTime.now()).millisecondsSinceEpoch);
      return const SafMigrationResult(SafMigrationStatus.nothingToMove);
    }
    final free = await port.freeBytes(downloadsRoot.parent.path);
    // Files already copied by an earlier run do not need room again, so only refuse when the whole is far too big.
    if (free < needed * 1.05 && !await _mostlyCopied(present)) {
      return const SafMigrationResult(SafMigrationStatus.notEnoughSpace);
    }
    var copied = 0;
    var failed = 0;
    for (final (child, dest) in present) {
      final r = await port.copy(tree, child, dest.path);
      copied += r.copied + r.skipped;
      failed += r.failed;
    }
    if (failed > 0) return SafMigrationResult(SafMigrationStatus.incomplete, files: copied, failed: failed);
    await store.set(SettingKeys.androidStorageMigratedAt, (now ?? DateTime.now()).millisecondsSinceEpoch);
    return SafMigrationResult(SafMigrationStatus.moved, files: copied);
  }

  Future<bool> _mostlyCopied(List<(String, Directory)> present) async {
    for (final (_, dest) in present) {
      if (await dest.exists()) return true;
    }
    return false;
  }
}

/// Runs the copy once in the background on Android, with a progress and a result notification. Read once at startup.
final safMigrationProvider = FutureProvider<SafMigrationResult?>((ref) async {
  if (!Platform.isAndroid) return null;
  final store = await ref.watch(settingsStoreProvider.future);
  if (store.get(SettingKeys.androidStorageMigratedAt) > 0) return null;
  final support = await getApplicationSupportDirectory();
  final documents = await getApplicationDocumentsDirectory();
  final migration = SafMigration(
    port: const ChannelSafStoragePort(),
    store: store,
    downloadsRoot: await ref.watch(downloadsRootProvider.future),
    localRoot: Directory(p.join(documents.path, 'local')),
    legacyPrefsDir: AndroidImportPaths.fromSupportDirectory(support.path).sharedPrefsDir,
  );
  if (migration.folder == null) return null;
  final backend = ref.read(notificationBackendProvider);
  final l10n = currentL10n();
  Future<void> post(String title, String body, {bool ongoing = false}) async {
    try {
      await backend.show(AppNotification(
        identifier: 'storage-migration',
        title: title,
        body: body,
        channel: NotificationChannel.downloaderProgress,
        ongoing: ongoing,
        autoCancel: !ongoing,
        progress: ongoing ? (done: 0, total: 0) : null,
      ));
    } catch (_) {
      // No permission: the copy still runs.
    }
  }

  await post(l10n.notifyStorageMovingTitle, l10n.notifyStorageMovingBody, ongoing: true);
  final SafMigrationResult result;
  try {
    result = await migration.run();
  } on PlatformException {
    await backend.cancel('storage-migration');
    return null;
  }
  switch (result.status) {
    case SafMigrationStatus.moved:
      await post(l10n.notifyStorageMovedTitle, l10n.notifyStorageMovedBody(result.files));
    case SafMigrationStatus.notEnoughSpace || SafMigrationStatus.incomplete:
      await post(l10n.notifyStorageFailedTitle, l10n.notifyStorageFailedBody);
    case SafMigrationStatus.nothingToMove:
      await backend.cancel('storage-migration');
  }
  if (result.files > 0) ref.invalidate(downloadsRootProvider);
  return result;
});
