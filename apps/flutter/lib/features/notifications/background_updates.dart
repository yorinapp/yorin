/// What a background wake-up does, ported from iOS `AppDelegate` BGTask handlers: update the library when it is due,
/// then run the other periodic jobs (backup, source health, Arena alerts) that the app registered. The operating
/// system's scheduler is `plugins/workmanager_scheduler.dart`; this file is plain Dart.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../recents/library_update/library_updater.dart';
import '../recents/library_update/update_scheduling.dart';

/// A job that rides on the refresh task and checks for itself whether it is due (iOS: automatic backup, source health
/// check, Arena alerts). [container] is the background isolate's own.
typedef BackgroundJob = Future<void> Function(ProviderContainer container);

/// Jobs the app adds next to the library update; override in the background container's factory.
final backgroundJobsProvider = Provider<List<BackgroundJob>>((ref) => const []);

/// Library update plus [jobs]. Returns whether a library update ran. Failures of one job do not stop the others.
Future<bool> runBackgroundWork(
  ProviderContainer container, {
  required String task,
  List<BackgroundJob> jobs = const [],
  Duration limit = const Duration(minutes: 9),
}) async {
  var updated = false;
  final store = await container.read(settingsStoreProvider.future);
  final run = () async {
    final report = await container.read(libraryUpdaterProvider).runIfDue(
          intervalHours: store.get(SettingKeys.libraryUpdateInterval),
          last: store.get(SettingKeys.lastLibraryUpdate),
        );
    updated = report != null;
    // The processing task is only for the library; the refresh task also carries the small jobs.
    if (task != LibraryUpdateTasks.processing) {
      for (final job in [...container.read(backgroundJobsProvider), ...jobs]) {
        try {
          await job(container);
        } catch (_) {}
      }
    }
  }();
  try {
    await run.timeout(limit);
  } on TimeoutException {
    container.read(libraryUpdaterProvider).cancel();
  }
  return updated;
}
