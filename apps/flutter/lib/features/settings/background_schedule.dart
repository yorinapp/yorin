/// The background refresh interval (iOS `AutomaticBackups.reschedule`, `BackgroundRefresh`): the shortest of the
/// library update, automatic backup, source health, folder sync and Friends (Arena) intervals, handed to the system scheduler.
/// Every place that changes one of them calls [BackgroundSchedule.reschedule], so none drops another's interval.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/account/folder/folder_sync_schedule.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../backup/automatic_backups.dart' show AutomaticBackupKeys;
import '../recents/library_update/update_scheduling.dart';
import 'settings_keys.dart';

/// How often the Friends build wants a background refresh for its Arena, or null (plain build, Arena off). The app
/// overrides it with `socialFeaturesProvider`'s `backgroundRefreshHours()`:
/// `arenaRefreshHoursProvider.overrideWith((ref) => ref.watch(socialFeaturesProvider)?.backgroundRefreshHours())`.
final arenaRefreshHoursProvider = Provider<int?>((ref) => null);

/// Schedules the background refresh. Intervals not given are read from the settings.
class BackgroundSchedule {
  BackgroundSchedule(this.ref);
  final Ref ref;

  Future<void> reschedule({int? intervalHours, int? backupHours, bool? healthChecks}) async {
    final store = await ref.read(settingsStoreProvider.future);
    await scheduleBackgroundUpdate(
      ref.read(libraryUpdateSchedulerProvider),
      intervalHours: intervalHours ?? store.get(SettingKeys.libraryUpdateInterval),
      backupHours: backupHours ?? store.get(AutomaticBackupKeys.interval),
      healthHours: (healthChecks ?? store.get(AppSettingKeys.sourceHealthChecks)) ? 24 : 0,
      arenaHours: ref.read(arenaRefreshHoursProvider),
      folderHours: ref.read(folderSyncRefreshHoursProvider),
    );
  }
}

final backgroundScheduleProvider = Provider((ref) => BackgroundSchedule(ref));
