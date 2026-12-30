/// Background scheduling of library updates, ported from iOS `LibraryUpdater` (the `BGTaskScheduler` half). The
/// rules are pure Dart; what the operating system does (BGTaskScheduler on iOS, WorkManager on Android) sits behind
/// [LibraryUpdateScheduler] and [NetworkGate], implemented by the platform layer.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ids the platform layer registers its background tasks with (iOS `LibraryUpdater.backgroundTaskID`). They match the
/// iOS Info.plist, so installed apps keep working.
abstract final class LibraryUpdateTasks {
  static const refresh = 'app.yorin.ios.libraryUpdate';

  /// A longer run iOS grants while the phone is idle (usually overnight on the charger).
  static const processing = 'app.yorin.ios.libraryUpdateFull';
}

/// Asks the system to run library updates in the background. iOS decides when it really runs; each wake-up checks
/// whether an update is due ([isUpdateDue]).
abstract interface class LibraryUpdateScheduler {
  /// Replaces what was scheduled: the refresh task after [refreshHours] (see [refreshInterval]), and with
  /// [processingHours] above 0 the longer processing task after that many hours. Both off (null, 0) cancels.
  Future<void> schedule({required int? refreshHours, required int processingHours});

  Future<void> cancel();
}

class NoopLibraryUpdateScheduler implements LibraryUpdateScheduler {
  const NoopLibraryUpdateScheduler();
  @override
  Future<void> schedule({required int? refreshHours, required int processingHours}) async {}
  @override
  Future<void> cancel() async {}
}

final libraryUpdateSchedulerProvider = Provider<LibraryUpdateScheduler>((ref) => const NoopLibraryUpdateScheduler());

/// Whether automatic updates may use the current network: J2K's Wi-Fi restriction.
abstract interface class NetworkGate {
  Future<bool> allowsAutomaticUpdate({required bool onlyOnWifi});
}

class AlwaysAllowNetworkGate implements NetworkGate {
  const AlwaysAllowNetworkGate();
  @override
  Future<bool> allowsAutomaticUpdate({required bool onlyOnWifi}) async => true;
}

final networkGateProvider = Provider<NetworkGate>((ref) => const AlwaysAllowNetworkGate());

/// Hours until the refresh task should next run: the shortest of the update, backup and source health check
/// intervals that are on and the Arena alerts' check (hourly while on), or null when all are off.
int? refreshInterval({
  required int updateHours,
  required int backupHours,
  int healthHours = 0,
  int? arenaHours,
  int folderHours = 0,
}) {
  final on = [updateHours, backupHours, healthHours, arenaHours ?? 0, folderHours].where((h) => h > 0);
  return on.isEmpty ? null : on.reduce((a, b) => a < b ? a : b);
}

/// Whether a background wake-up should update the library: automatic updates are on and the last update is an
/// interval ago (less a few minutes, as the system runs tasks a little early or late). [last] is Unix seconds.
bool isUpdateDue({required int intervalHours, required double last, DateTime? now}) {
  if (intervalHours <= 0) return false;
  if (last <= 0) return true;
  final nowSeconds = (now ?? DateTime.now()).millisecondsSinceEpoch / 1000;
  return nowSeconds - last >= intervalHours * 3600 - 15 * 60;
}

/// Schedules what [intervalHours] (automatic updates) and the other periodic jobs ask for.
Future<void> scheduleBackgroundUpdate(
  LibraryUpdateScheduler scheduler, {
  required int intervalHours,
  int backupHours = 0,
  int healthHours = 0,
  int? arenaHours,
  int folderHours = 0,
}) async {
  final hours = refreshInterval(
    updateHours: intervalHours,
    backupHours: backupHours,
    healthHours: healthHours,
    arenaHours: arenaHours,
    folderHours: folderHours,
  );
  if (hours == null) return scheduler.cancel();
  await scheduler.schedule(refreshHours: hours, processingHours: intervalHours > 0 ? intervalHours : 0);
}
