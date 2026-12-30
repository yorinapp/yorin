import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import '../../recents/library_update/update_scheduling.dart';
import '../background_updates.dart';

/// The background entry point; `main.dart` passes it to [WorkmanagerLibraryUpdateScheduler.initialize]. Each wake-up
/// builds its own container (a background isolate shares nothing with the UI) through [createContainer].
@pragma('vm:entry-point')
void yorinBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final factory = backgroundContainerFactory;
    if (factory == null) return true;
    final container = await factory();
    try {
      await runBackgroundWork(container, task: task);
      return true;
    } catch (_) {
      return false;
    } finally {
      container.dispose();
    }
  });
}

/// Builds the container a background wake-up runs in: the same overrides as the app (database, sources, the
/// notification backend), without any UI. Set it in `main()` before `initialize`, and again in the dispatcher's isolate
/// through a top-level function the dispatcher can reach (it runs `main` of a fresh isolate: put the assignment in a
/// top-level initialiser the dispatcher calls first).
Future<ProviderContainer> Function()? backgroundContainerFactory;

/// [LibraryUpdateScheduler] on Workmanager: Android WorkManager periodic work (15 minutes at the least), iOS
/// BGAppRefreshTask and BGProcessingTask, with the ids of the iOS app (`LibraryUpdateTasks`). Those ids must be in
/// Info.plist `BGTaskSchedulerPermittedIdentifiers`.
class WorkmanagerLibraryUpdateScheduler implements LibraryUpdateScheduler {
  WorkmanagerLibraryUpdateScheduler([Workmanager? workmanager]) : _workmanager = workmanager ?? Workmanager();
  final Workmanager _workmanager;

  static Future<void> initialize() =>
      Workmanager().initialize(yorinBackgroundDispatcher);

  @override
  Future<void> schedule({required int? refreshHours, required int processingHours}) async {
    await cancel();
    if (refreshHours == null || refreshHours <= 0) return;
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    final network = Constraints(networkType: NetworkType.connected);
    await _workmanager.registerPeriodicTask(
      LibraryUpdateTasks.refresh,
      LibraryUpdateTasks.refresh,
      frequency: Duration(hours: refreshHours),
      initialDelay: Duration(hours: refreshHours),
      constraints: network,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
    );
    if (processingHours > 0 && isIos) {
      // iOS grants a longer run while idle, usually overnight on the charger.
      await _workmanager.registerProcessingTask(
        LibraryUpdateTasks.processing,
        LibraryUpdateTasks.processing,
        initialDelay: Duration(hours: processingHours),
        constraints: network,
      );
    }
  }

  @override
  Future<void> cancel() async {
    await _workmanager.cancelByUniqueName(LibraryUpdateTasks.refresh);
    await _workmanager.cancelByUniqueName(LibraryUpdateTasks.processing);
  }
}
