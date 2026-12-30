/// Background wake-ups (iOS BGAppRefreshTask / BGProcessingTask, Android WorkManager): a fresh isolate runs
/// [yorinAppBackgroundDispatcher], which bootstraps the same providers as the app without UI and runs the library
/// update plus the app's periodic jobs. The Friends build registers its own dispatcher (`main_friends.dart`) that
/// adds the social overrides; this file never imports `lib/social/`.
library;

import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:workmanager/workmanager.dart';

import '../data/db/providers.dart';
import '../data/downloads/download_providers.dart';
import '../data/importer/ios_import_bootstrap.dart' show iosImportPending;
import '../data/settings/setting_keys.dart';
import '../data/tracking/track_retry_schedule.dart' show trackRetryTask;
import '../data/tracking/tracking_manager.dart' show trackingManagerProvider;
import '../data/settings/setting_value.dart';
import '../data/settings/settings_providers.dart';
import '../features/account/sync/folder_sync_controller.dart';
import '../features/backup/automatic_backups.dart';
import '../features/notifications/background_updates.dart';
import '../features/recents/media_update_service.dart';
import '../features/settings/settings_keys.dart' show AppSettingKeys;
import '../features/sources/source_health.dart';
import '../sources/manga_source.dart' show sourceByIdProvider;
import 'bootstrap.dart';

/// The overnight Up next downloads (iOS `QueueDownloads.taskID`, a BGProcessingTask; Info.plist lists it).
const queueDownloadsTask = 'app.yorin.ios.queueDownloads';

/// The jobs every build adds next to the library update (each checks for itself whether it is due).
final List<BackgroundJob> appBackgroundJobs = [
  (container) => container.read(automaticBackupsProvider.notifier).backUpIfDue(),
  _sourceHealthJob,
  (container) => container.read(folderSyncControllerProvider.notifier).backgroundRefresh(),
  // Tracker progress that could not be sent earlier (Android's `DelayedTrackingUpdateWorker`).
  (container) => container.read(trackingManagerProvider.notifier).retryPendingUpdates(),
  // New episodes for the media library, at most every few hours, when the feature is on.
  (container) => container.read(mediaUpdateServiceProvider).refreshIfDue(MediaUpdateTrigger.background),
];

/// When the background health check last ran (Unix seconds), so it runs once a day.
const _healthLastRun = DoubleKey('source_health_background_last', SettingKind.double, 0, synced: false);

/// The daily source health check (iOS `SourceHealthMonitor` on the refresh task): the library's sources, one page of
/// popular titles each, when Settings › Browse › Source health checks is on.
Future<void> _sourceHealthJob(ProviderContainer container) async {
  final store = await container.read(settingsStoreProvider.future);
  if (!store.get(AppSettingKeys.sourceHealthChecks)) return;
  final now = DateTime.now().millisecondsSinceEpoch / 1000;
  if (now - store.get(_healthLastRun) < 20 * 3600) return;
  final ids = {for (final item in container.read(mangaRepositoryProvider).library()) item.manga.source};
  final sources = [for (final id in ids) ?container.read(sourceByIdProvider(id))];
  if (sources.isEmpty) return;
  await container.read(sourceHealthProvider.notifier).checkAll(sources);
  await store.set(_healthLastRun, now);
}

/// Queues the Up next chapters and waits while they download (the processing task allows several minutes).
Future<void> _runQueueDownloads(ProviderContainer container, {Duration limit = const Duration(minutes: 20)}) async {
  final queued = await container.read(downloadAutomationProvider).runQueueDownloads(force: true);
  if (queued.isEmpty) return;
  final manager = container.read(chapterDownloadManagerProvider);
  final deadline = DateTime.now().add(limit);
  while (DateTime.now().isBefore(deadline) && !manager.snapshot.isEmpty && !manager.snapshot.pausedAll) {
    await Future<void>.delayed(const Duration(seconds: 2));
  }
}

/// The plain build's background entry point.
@pragma('vm:entry-point')
void yorinAppBackgroundDispatcher() => runBackgroundDispatcher();

/// Runs each background task in its own container: [extraOverrides] adds a build's own overrides (the Friends
/// features).
void runBackgroundDispatcher({List<Override> Function()? extraOverrides}) {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  Workmanager().executeTask((task, inputData) async {
    // An iOS update from the native app that has not opened yet: its settings and accounts are imported on the
    // first foreground launch, so nothing runs (or syncs) on defaults before that.
    if (await iosImportPending()) return true;
    final result = await bootstrap(background: true);
    if (result.newerSchema != null) return true;
    final container = ProviderContainer(overrides: [...result.overrides, ...?extraOverrides?.call()]);
    try {
      if (task == trackRetryTask) {
        // false asks WorkManager for another try with its backoff; true ends the job (sent, or given up).
        return await container.read(trackingManagerProvider.notifier).retryPendingUpdates();
      } else if (task == queueDownloadsTask) {
        await _runQueueDownloads(container);
      } else {
        await runBackgroundWork(container, task: task, jobs: appBackgroundJobs);
      }
      return true;
    } catch (error) {
      debugPrint('background task $task failed: $error');
      return false;
    } finally {
      container.dispose();
    }
  });
}

/// Schedules the overnight Up next run (iOS `QueueDownloads.schedule`): at the earliest in an hour, on a network, on
/// the charger when the setting says so. iOS asks for a processing task; Android runs a daily WorkManager job through
/// the same Dart dispatcher. Cancelled when the queue downloads are off.
Future<void> scheduleQueueDownloads({required bool enabled, required bool onlyWhileCharging}) async {
  final android = defaultTargetPlatform == TargetPlatform.android;
  if (kIsWeb || (defaultTargetPlatform != TargetPlatform.iOS && !android)) return;
  try {
    await Workmanager().cancelByUniqueName(queueDownloadsTask);
    if (!enabled) return;
    final constraints = Constraints(networkType: NetworkType.connected, requiresCharging: onlyWhileCharging);
    if (android) {
      await Workmanager().registerPeriodicTask(
        queueDownloadsTask,
        queueDownloadsTask,
        frequency: const Duration(hours: 24),
        initialDelay: const Duration(hours: 1),
        constraints: constraints,
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } else {
      await Workmanager().registerProcessingTask(
        queueDownloadsTask,
        queueDownloadsTask,
        initialDelay: const Duration(hours: 1),
        constraints: constraints,
      );
    }
  } catch (error) {
    debugPrint('queue downloads not scheduled: $error');
  }
}

/// Registers [dispatcher] with the system scheduler; call once in `main()`.
Future<void> initializeBackgroundWork(void Function() dispatcher) async {
  try {
    await Workmanager().initialize(dispatcher);
  } catch (error) {
    debugPrint('background work unavailable: $error');
  }
}
