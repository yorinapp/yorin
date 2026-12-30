import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/services/plugins/saf_sync_storage.dart';
import '../../../data/account/folder/folder_sync.dart';
import '../../../data/account/folder/folder_sync_all.dart';
import '../../../data/account/folder/manga/manga_folder_sync.dart' show syncDevicesDirectory, syncFileExtension;
import '../../../data/account/folder/manga/sync_extras.dart' show AppSyncExtras, DatabaseMangaLookup;
import '../../../data/account/folder/manga/sync_storage.dart';
import '../../../data/settings/setting_keys.dart' show SettingKeys;
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../l10n/l10n.dart';
import '../../backup/backup_files.dart';
import '../../details/custom_covers.dart' show customCoversProvider;
import '../../settings/background_schedule.dart' show backgroundScheduleProvider;
import '../account_controller.dart';
import '../account_providers.dart';
import '../account_state.dart';
import 'sync_schedule.dart';

/// What Settings › Sync shows (iOS `SyncController`'s observed state).
class FolderSyncState {
  const FolderSyncState({
    this.folderPath,
    this.pickedName,
    this.frequency = SyncFrequency.automatic,
    this.lastSync,
    this.nextAutomaticSync,
    this.isSyncing = false,
    this.lastError,
    this.peers = const [],
    this.pending = const [],
    this.problems = const [],
    this.lastChanges = 0,
  });

  final String? folderPath;

  /// A document tree's display name (Android).
  final String? pickedName;
  final SyncFrequency frequency;
  final DateTime? lastSync;
  final DateTime? nextAutomaticSync;
  final bool isSyncing;
  final String? lastError;
  final List<FolderSyncPeer> peers;

  /// Device files still downloading from a cloud drive.
  final List<String> pending;
  final List<String> problems;

  /// Changes the last run took in from the other devices.
  final int lastChanges;

  bool get isConfigured => folderPath != null;

  /// The folder's last path component, for the row.
  String? get folderName {
    final path = folderPath;
    if (path == null) return null;
    if (path.startsWith('content://')) return pickedName ?? Uri.decodeComponent(path.split('%2F').last.split('%3A').last);
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  FolderSyncState copyWith({
    String? Function()? folderPath,
    SyncFrequency? frequency,
    DateTime? Function()? lastSync,
    DateTime? Function()? nextAutomaticSync,
    bool? isSyncing,
    String? Function()? lastError,
    List<FolderSyncPeer>? peers,
    List<String>? pending,
    List<String>? problems,
    int? lastChanges,
  }) => FolderSyncState(
    folderPath: folderPath != null ? folderPath() : this.folderPath,
    pickedName: pickedName,
    frequency: frequency ?? this.frequency,
    lastSync: lastSync != null ? lastSync() : this.lastSync,
    nextAutomaticSync: nextAutomaticSync != null ? nextAutomaticSync() : this.nextAutomaticSync,
    isSyncing: isSyncing ?? this.isSyncing,
    lastError: lastError != null ? lastError() : this.lastError,
    peers: peers ?? this.peers,
    pending: pending ?? this.pending,
    problems: problems ?? this.problems,
    lastChanges: lastChanges ?? this.lastChanges,
  );
}

/// Folder sync between devices (iOS `App/Sync/SyncController.swift`, `SyncLifecycle.swift`): keeps the picked folder
/// and the frequency, runs [FolderSyncRunner] on the schedule's triggers and "Sync now", and lists the other devices
/// seen in the folder. Call [start] once at launch.
final folderSyncControllerProvider = NotifierProvider<FolderSyncController, FolderSyncState>(FolderSyncController.new);

/// The engine as other features see it ([FolderSyncEngine]): "Sync now" with a summary line.
final folderSyncEngineProvider = Provider<FolderSyncEngine>((ref) => _ControllerEngine(ref));

class _ControllerEngine implements FolderSyncEngine {
  _ControllerEngine(this._ref);
  final Ref _ref;

  @override
  Future<String> sync() async {
    final controller = _ref.read(folderSyncControllerProvider.notifier);
    await controller.syncNow();
    final state = _ref.read(folderSyncControllerProvider);
    if (state.lastError != null) throw StateError(state.lastError!);
    return FolderSyncController.summary(state);
  }
}

class FolderSyncController extends Notifier<FolderSyncState> {
  /// Reading positions go out this long after the last turn (iOS `ReadingPositionSync.interval`).
  static const readingInterval = Duration(seconds: 30);

  /// Wait before the first sync of a launch, so it comes after the other chores.
  static const launchDelay = Duration(seconds: 3);

  SettingsStore? _store;
  Timer? _scheduled;
  DateTime? _scheduledAt;
  Future<void>? _running;
  bool _runAgain = false;
  bool _started = false;
  bool _disposed = false;
  StreamSubscription<Set<String>>? _observation;
  StreamSubscription<String>? _settingsWatch;
  AppLifecycleListener? _lifecycle;

  @override
  FolderSyncState build() {
    _store = ref.watch(settingsStoreProvider).value;
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _scheduled?.cancel();
      _observation?.cancel();
      _observation = null;
      _settingsWatch?.cancel();
      _settingsWatch = null;
      _lifecycle?.dispose();
      _lifecycle = null;
    });
    if (_started) {
      _started = false;
      scheduleMicrotask(start);
    }
    final store = _store;
    if (store == null) return const FolderSyncState();
    final path = store.get(AccountKeys.folderPath);
    final frequency = SyncFrequency.stored(store.get(AccountKeys.folderFrequency));
    final last = store.get(AccountKeys.folderLastSync);
    final lastSync = last > 0 ? DateTime.fromMillisecondsSinceEpoch(last) : null;
    return FolderSyncState(
      folderPath: path.isEmpty ? null : path,
      pickedName: store.get(AccountKeys.folderName).isEmpty ? null : store.get(AccountKeys.folderName),
      frequency: frequency,
      lastSync: lastSync,
      nextAutomaticSync: SyncSchedule.nextAutomaticSync(frequency: frequency, lastSync: lastSync, now: DateTime.now()),
      peers: _loadPeers(),
    );
  }

  List<FolderSyncPeer> _loadPeers() {
    try {
      final list = jsonDecode(_store?.get(AccountKeys.folderPeers) ?? '[]');
      if (list is! List) return const [];
      return list.map(FolderSyncPeer.fromJson).whereType<FolderSyncPeer>().toList();
    } on FormatException {
      return const [];
    }
  }

  /// The short line for a settings row.
  static String summary(FolderSyncState state) {
    final changes = state.lastChanges;
    final others = state.peers.length;
    final l10n = currentL10n();
    return changes == 0 ? l10n.accountSyncUpToDate(others) : l10n.accountSyncChangesFrom(changes, others);
  }

  // Lifecycle.

  /// Launch: syncs once things have settled and keeps the triggers (coming back, leaving, changes) going. Safe to call
  /// more than once.
  void start() {
    if (_started) return;
    _started = true;
    if (_store == null) return;
    _lifecycle ??= AppLifecycleListener(
      onResume: () => schedule(SyncTrigger.foreground, after: const Duration(seconds: 1)),
      onHide: syncBeforeSuspending,
    );
    _observation ??= ref.read(cloudDatabaseProvider).observeChanges(() {
      // A change while reading goes out like a reading position, so a steady stream of page turns syncs once.
      readingPositionChanged();
    });
    // A synced setting that changes is stamped now, so the latest change wins on every device; with a folder set, it
    // goes out like a reading position (iOS `SyncController` watching the defaults).
    _settingsWatch ??= _store!.changes.where((name) => SettingKeys.byName[name]?.synced ?? false).listen((_) {
      if (state.folderPath == null) return;
      unawaited(_extras().noteChanged().then((changed) {
        if (changed && !_disposed) readingPositionChanged();
      }));
    });
    schedule(SyncTrigger.foreground, after: launchDelay);
  }

  AppSyncExtras _extras() => AppSyncExtras(
    settings: _store!,
    covers: ref.read(customCoversProvider),
    manga: DatabaseMangaLookup(ref.read(cloudDatabaseProvider).database),
  );

  // Folder.

  /// Remembers the picked folder; null stops syncing (the folder's files stay).
  Future<void> setFolder(String? path) async {
    await _store?.set(AccountKeys.folderPath, path ?? '');
    _scheduled?.cancel();
    state = state.copyWith(
      folderPath: () => path,
      lastError: () => null,
      peers: path == null ? const [] : null,
      pending: const [],
      problems: const [],
      lastSync: path == null ? () => null : null,
    );
    // The once-a-day frequency asks the background schedule for a daily wake-up only while a folder is set.
    unawaited(ref.read(backgroundScheduleProvider).reschedule());
    if (path == null) {
      await _store?.set(AccountKeys.folderName, '');
      await _store?.set(AccountKeys.folderLastSync, 0);
      await _store?.set(AccountKeys.folderPeers, '[]');
    } else {
      unawaited(syncNow());
    }
  }

  /// Asks for a folder with the app's file picker and starts syncing it. False when cancelled.
  Future<bool> chooseFolder() async {
    // Android keeps the folder as a document tree (the native app's `folder_sync_tree_uri`), picked through the
    // sync folder channel, which holds the grant; elsewhere the folder is a path.
    if (Platform.isAndroid) {
      final picked = await SafSyncStorage.pick();
      if (picked == null) return false;
      await _store?.set(AccountKeys.folderName, picked.name);
      await setFolder(picked.uri);
      return true;
    }
    final path = await ref.read(backupFilesPortProvider).pickFolder();
    if (path == null || path.isEmpty) return false;
    await setFolder(path);
    return true;
  }

  Future<void> setFrequency(SyncFrequency frequency) async {
    await _store?.set(AccountKeys.folderFrequency, frequency.name);
    state = state.copyWith(
      frequency: frequency,
      nextAutomaticSync: () =>
          SyncSchedule.nextAutomaticSync(frequency: frequency, lastSync: state.lastSync, now: DateTime.now()),
    );
    unawaited(ref.read(backgroundScheduleProvider).reschedule());
  }

  // Running.

  FolderSyncDevice _device() {
    final account = ref.read(accountControllerProvider);
    final info = ref.read(accountDeviceInfoProvider);
    return FolderSyncDevice(
      installId: account.deviceId,
      name: ref.read(accountControllerProvider.notifier).deviceName,
      model: info.platform.name,
      appVersion: info.appVersion,
    );
  }

  /// "Sync now": runs at once, whatever the frequency. A request during a run runs again afterwards.
  Future<void> syncNow() async {
    final running = _running;
    if (running != null) {
      _runAgain = true;
      return running;
    }
    final run = _loop();
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Future<void> _loop() async {
    do {
      _runAgain = false;
      await _runOnce();
    } while (_runAgain && !_disposed);
  }

  Future<void> _runOnce() async {
    final path = state.folderPath;
    if (path == null || _disposed) return;
    final device = _device();
    if (device.installId.isEmpty) {
      state = state.copyWith(lastError: () => currentL10n().accountSyncStillStarting);
      return;
    }
    state = state.copyWith(isSyncing: true);
    try {
      final result = await _withStorage(path, (storage) {
        final cloud = ref.read(cloudDatabaseProvider);
        final store = _store;
        final runner = YorinFolderSyncRunner(
          cloud: cloud,
          storage: storage,
          device: device,
          // The synced settings and custom covers travel in the manga file (iOS `AppSyncExtras`).
          extras: store == null ? null : _extras(),
        );
        return runner.run();
      });
      if (_disposed) return;
      final now = DateTime.now();
      await _store?.set(AccountKeys.folderLastSync, now.millisecondsSinceEpoch);
      await _store?.set(AccountKeys.folderPeers, jsonEncode([for (final p in result.peers) p.toJson()]));
      state = state.copyWith(
        isSyncing: false,
        lastSync: () => now,
        nextAutomaticSync: () => SyncSchedule.nextAutomaticSync(frequency: state.frequency, lastSync: now, now: now),
        lastError: () => null,
        peers: result.peers,
        pending: result.pending,
        problems: result.problems,
        lastChanges: result.changes,
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(isSyncing: false, lastError: () => e is FileSystemException ? e.message : '$e');
    }
  }

  /// Runs [body] on the folder at [path]: a document tree (Android) or a path, through the folder's security-scoped
  /// bookmark on iOS (`SyncController.runOnce`).
  Future<T> _withStorage<T>(String path, Future<T> Function(SyncStorage storage) body) {
    if (SafSyncStorage.isTree(path)) return body(SafSyncStorage(path));
    return ref.read(backupFilesPortProvider).withFolder(path, (path) async {
      final directory = Directory(path);
      if (!await directory.exists()) throw FileSystemException(currentL10n().accountSyncFolderGone);
      return body(IoSyncStorage(directory));
    });
  }

  // Triggers.

  /// Whether [trigger] may start a sync now, given the frequency and the last sync.
  bool allows(SyncTrigger trigger, {DateTime? now}) =>
      SyncSchedule.shouldSync(frequency: state.frequency, trigger: trigger, lastSync: state.lastSync, now: now ?? DateTime.now());

  /// An automatic sync after [after], replacing one already waiting (a burst of triggers syncs once).
  void schedule(SyncTrigger trigger, {Duration after = const Duration(seconds: 1)}) {
    if (!state.isConfigured || !allows(trigger)) return;
    _scheduled?.cancel();
    _scheduledAt = DateTime.now().add(after);
    _scheduled = Timer(after, () {
      _scheduledAt = null;
      unawaited(syncNow());
    });
  }

  /// After a chapter is finished: soon, but not on every page turn.
  void chapterFinished() => schedule(SyncTrigger.chapterFinished, after: const Duration(seconds: 5));

  /// The reading or watch position moved: sent within half a minute, so another device can pick up where this one
  /// is. A sync already due sooner is left alone, so steady page turns do not keep pushing it back.
  void readingPositionChanged() {
    final at = _scheduledAt;
    if (at != null && at.difference(DateTime.now()) <= readingInterval) return;
    schedule(SyncTrigger.readingPosition, after: readingInterval);
  }

  /// A background wake-up (the platform's periodic task): the once-a-day sync, if due.
  Future<void> backgroundRefresh() async {
    if (!state.isConfigured || state.frequency != SyncFrequency.daily || !allows(SyncTrigger.backgroundRefresh)) return;
    await syncNow();
  }

  /// Going to the background: sync right away.
  void syncBeforeSuspending() {
    if (!state.isConfigured || !allows(SyncTrigger.background)) return;
    _scheduled?.cancel();
    unawaited(syncNow());
  }

  /// Removes another device's file, for devices no longer in use. What it synced stays.
  Future<void> forget(FolderSyncPeer peer) async {
    final path = state.folderPath;
    if (path == null) return;
    try {
      await _withStorage(
        path,
        (storage) => storage.remove(syncDevicesDirectory, '${peer.id}.$syncFileExtension'),
      );
      final peers = state.peers.where((p) => p.id != peer.id).toList();
      await _store?.set(AccountKeys.folderPeers, jsonEncode([for (final p in peers) p.toJson()]));
      state = state.copyWith(peers: peers);
    } catch (e) {
      state = state.copyWith(lastError: () => '$e');
    }
  }
}
