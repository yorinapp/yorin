/// J2K's automatic backups (`BackupCreatorJob`; iOS `AutomaticBackups`): every few hours, into a folder, keeping the
/// newest few. The folder is one the user picks (iCloud Drive, so backups sync and restore anywhere) or, by default,
/// `Documents/Backups`, which shows in the Files app.
library;

import '../notifications/notification_providers.dart' show backupNotifierProvider;
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/backup/backup_providers.dart';
import '../../data/backup/backup_parts.dart';
import '../../data/backup/backup_service.dart';
import '../../data/downloads/storage_location.dart' show mirrorBackupToStorage;
import 'backup_files.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../domain/novels/novel_ids.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../../sources/novel/novel_providers.dart' show installedNovelPluginsProvider;
import '../../sources/novel/novel_repo.dart' show InstalledNovelPlugin;
import '../novels/reader/novel_reader_storage.dart' show novelReaderStorageProvider;
import '../settings/background_schedule.dart';

abstract final class AutomaticBackupKeys {
  static const interval = IntKey('backup_interval', SettingKind.int, 12, synced: false);
  static const slots = IntKey('backup_slots', SettingKind.int, 2, synced: false);

  /// Unix seconds of the last automatic backup, 0 never.
  static const last = DoubleKey('last_auto_backup_timestamp', SettingKind.double, 0, synced: false);

  /// The picked folder's path; empty is the local `Backups` folder.
  static const folder = StringKey('backup_folder_path', SettingKind.string, '', synced: false);
}

/// J2K's choices: off, every 6 or 12 hours, daily, weekly.
const automaticBackupIntervals = [0, 6, 12, 24, 168];
const automaticBackupSlotRange = (min: 1, max: 5);

/// A backup file in the folder.
@immutable
class BackupFile {
  const BackupFile({required this.path, required this.size, required this.modified});

  final String path;
  final int size;
  final DateTime modified;

  String get fileName => p.basename(path);

  /// The name without its extension (`.tachibk`, `.proto.gz`).
  String get displayName => fileName.replaceFirst(RegExp(r'\.(tachibk|proto\.gz)$'), '');
}

@immutable
class AutoBackupState {
  const AutoBackupState({
    this.interval = 12,
    this.slots = 2,
    this.lastBackup,
    this.lastError,
    this.lastErrorDate,
    this.folder = '',
    this.working = false,
  });

  final int interval;
  final int slots;
  final DateTime? lastBackup;
  final String? lastError;
  final DateTime? lastErrorDate;

  /// The picked folder, empty for the local one.
  final String folder;
  final bool working;

  bool get usesPickedFolder => folder.isNotEmpty;

  /// "On this iPhone" (iOS's words; "device" elsewhere) or the picked folder's name. State without a
  /// BuildContext takes the strings as a parameter (lib/l10n/l10n.dart): the page passes `context.l10n`.
  String folderName(L10n l10n) => usesPickedFolder ? p.basename(folder) : l10n.backupOnThisDevice(localDeviceNoun());

  /// When the next automatic backup is due, or null when they are off.
  DateTime? get nextBackup =>
      interval > 0 ? (lastBackup ?? DateTime.now()).add(Duration(hours: interval)) : null;

  AutoBackupState copyWith({
    int? interval,
    int? slots,
    Object? lastBackup = _keep,
    Object? lastError = _keep,
    Object? lastErrorDate = _keep,
    String? folder,
    bool? working,
  }) => AutoBackupState(
    interval: interval ?? this.interval,
    slots: slots ?? this.slots,
    lastBackup: identical(lastBackup, _keep) ? this.lastBackup : lastBackup as DateTime?,
    lastError: identical(lastError, _keep) ? this.lastError : lastError as String?,
    lastErrorDate: identical(lastErrorDate, _keep) ? this.lastErrorDate : lastErrorDate as DateTime?,
    folder: folder ?? this.folder,
    working: working ?? this.working,
  );
}

const _keep = Object();

/// Whether automatic backups are on and the interval has passed since [last].
bool isBackupDue({required int interval, required DateTime? last, DateTime? now}) {
  if (interval <= 0) return false;
  if (last == null) return true;
  return (now ?? DateTime.now()).difference(last) >= Duration(hours: interval);
}

/// Our backups beyond the newest [keep], by name (names sort by date). Other files are left alone.
List<String> backupsToPrune(Iterable<String> fileNames, {required int keep}) {
  final ours = [
    for (final n in fileNames)
      if (n.startsWith('tachiyomi_') && n.endsWith('.tachibk')) n,
  ]..sort((a, b) => b.compareTo(a));
  return ours.skip(keep).toList();
}

bool isBackupFileName(String name) => name.endsWith('.tachibk') || name.endsWith('.proto.gz');

class AutomaticBackups extends Notifier<AutoBackupState> {
  /// Runs [body] with the backup folder open for reading and writing (iOS `withFolder`): a picked folder through
  /// its security-scoped bookmark, else the local one. Tests override [localBackupFolderProvider].
  Future<T> _withFolder<T>(Future<T> Function(Directory dir) body) async {
    final picked = state.folder;
    if (picked.isNotEmpty) {
      return ref.read(backupFilesPortProvider).withFolder(picked, (path) => body(Directory(path)));
    }
    final dir = await ref.read(localBackupFolderProvider)();
    await dir.create(recursive: true);
    return body(dir);
  }

  @override
  AutoBackupState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const AutoBackupState();
    final last = store.get(AutomaticBackupKeys.last);
    return AutoBackupState(
      interval: store.get(AutomaticBackupKeys.interval),
      slots: store.get(AutomaticBackupKeys.slots),
      lastBackup: last > 0 ? DateTime.fromMillisecondsSinceEpoch((last * 1000).round()) : null,
      folder: store.get(AutomaticBackupKeys.folder),
    );
  }

  Future<void> setInterval(int hours) async {
    state = state.copyWith(interval: hours);
    await ref.read(settingsStoreProvider).value?.set(AutomaticBackupKeys.interval, hours);
    await reschedule();
  }

  Future<void> setSlots(int slots) async {
    final clamped = slots.clamp(automaticBackupSlotRange.min, automaticBackupSlotRange.max);
    state = state.copyWith(slots: clamped);
    await ref.read(settingsStoreProvider).value?.set(AutomaticBackupKeys.slots, clamped);
  }

  /// Remembers a folder the user picked (for example in iCloud Drive); null goes back to the local folder.
  Future<void> setFolder(String? path) async {
    state = state.copyWith(folder: path ?? '');
    await ref.read(settingsStoreProvider).value?.set(AutomaticBackupKeys.folder, path ?? '');
  }

  /// Asks the system to run the background task at the shortest of the update, backup, health and Friends (Arena)
  /// intervals.
  Future<void> reschedule() => ref.read(backgroundScheduleProvider).reschedule(backupHours: state.interval);

  /// Backups in the folder, newest first.
  Future<List<BackupFile>> backups() async {
    try {
      return await _withFolder((dir) async {
        final files = <BackupFile>[];
        await for (final entity in dir.list()) {
          if (entity is! File || !isBackupFileName(p.basename(entity.path))) continue;
          final stat = await entity.stat();
          files.add(BackupFile(path: entity.path, size: stat.size, modified: stat.modified));
        }
        files.sort((a, b) => b.fileName.compareTo(a.fileName));
        return files;
      });
    } catch (_) {
      // iOS `(try? withFolder { … }) ?? []`: a folder that can't be opened lists nothing.
      return const [];
    }
  }

  /// Reads a file: inside the backup folder through the folder's access, otherwise directly (iOS `read`).
  Future<Uint8List> read(String path) async {
    try {
      return await _withFolder((_) => File(path).readAsBytes());
    } catch (_) {
      return File(path).readAsBytes();
    }
  }

  /// What a backup is made with: sources by id, and the Books options of this device.
  Future<Uint8List> buildBytes({bool includeNovelsOverride = true, BackupParts? parts}) {
    final service = ref.read(backupServiceProvider);
    final store = ref.read(settingsStoreProvider).value;
    final names = <int, String>{for (final s in ref.read(sourcesProvider)) s.id: s.name};
    // iOS `NovelBackupPreferences.options`: the installed novel sources' names and the novel reader's look.
    final novelNames = <int, String>{
      for (final plugin in ref.read(installedNovelPluginsProvider).value ?? const <InstalledNovelPlugin>[])
        NovelIds.lnreaderSourceId(plugin.pluginId): plugin.name,
    };
    return service.exportOffMain(
      sourceNames: names,
      novelSourceNames: novelNames,
      includeNovels: store?.get(SettingKeys.backupIncludeNovels) ?? true,
      fullChapterLists: store?.get(SettingKeys.backupFullNovelChapters) ?? false,
      // The novel reader's look is app settings and books: left out with either.
      extraSettings: parts != null && !(parts.appSettings && parts.novels) ? const [] : ref.read(novelReaderStorageProvider).backupSettings(),
      parts: parts,
    );
  }

  /// Writes a backup now and prunes old ones beyond the slots. Returns the file written.
  Future<File> backUpNow() async {
    state = state.copyWith(working: true);
    final notifier = ref.read(backupNotifierProvider);
    unawaited(notifier.started(restore: false));
    var ok = false;
    try {
      final bytes = await buildBytes();
      final file = await _withFolder((dir) async {
        final file = File(p.join(dir.path, backupFileName()));
        await file.writeAsBytes(bytes, flush: true);
        final names = [await for (final e in dir.list()) if (e is File) p.basename(e.path)];
        for (final old in backupsToPrune(names, keep: state.slots < 1 ? 1 : state.slots)) {
          try {
            await File(p.join(dir.path, old)).delete();
          } on FileSystemException {
            // A file that cannot be removed stays; the next backup tries again.
          }
        }
        return file;
      });
      // Android's chosen storage folder gets a copy too (`autobackup/`).
      unawaited(mirrorBackupToStorage(ref, file, keep: state.slots));
      final now = DateTime.now();
      state = state.copyWith(lastBackup: now, lastError: null, lastErrorDate: null);
      await ref.read(settingsStoreProvider).value?.set(AutomaticBackupKeys.last, now.millisecondsSinceEpoch / 1000);
      ok = true;
      return file;
    } finally {
      unawaited(notifier.finished(restore: false, ok: ok));
      state = state.copyWith(working: false);
    }
  }

  /// Backs up if automatic backups are on and the interval has passed. Called on launch, when the app comes back or
  /// goes to the background, and from the background task.
  Future<void> backUpIfDue({DateTime? now}) async {
    if (state.working || !isBackupDue(interval: state.interval, last: state.lastBackup, now: now)) return;
    try {
      await backUpNow();
    } catch (error) {
      state = state.copyWith(lastError: '$error', lastErrorDate: DateTime.now());
    }
  }
}

final automaticBackupsProvider = NotifierProvider<AutomaticBackups, AutoBackupState>(AutomaticBackups.new);

/// `Documents/Backups`, visible in Files › On My iPhone.
final localBackupFolderProvider = Provider<Future<Directory> Function()>(
  (ref) => () async => Directory(p.join((await getApplicationDocumentsDirectory()).path, 'Backups')),
);

/// What iOS calls this device in its texts: "iPhone" or "iPad" (by the screen's shortest side, as size classes
/// do); "device" on other platforms.
String localDeviceNoun() {
  if (defaultTargetPlatform != TargetPlatform.iOS) return 'device';
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null) return 'iPhone';
  final size = view.physicalSize / view.devicePixelRatio;
  return size.shortestSide >= 600 ? 'iPad' : 'iPhone';
}
