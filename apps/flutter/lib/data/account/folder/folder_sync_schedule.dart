/// The background interval of folder sync (iOS wakes the once-a-day folder sync from the shared refresh task): the
/// daily frequency asks the system scheduler for a 24-hour wake-up, every other frequency asks for none.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The wake-up interval of the once-a-day folder sync, in hours.
const folderSyncDailyHours = 24;

/// The hours folder sync wants between background wake-ups: [folderSyncDailyHours] when a folder is set up and the
/// frequency is "once a day", else 0.
int folderSyncRefreshHours({required bool configured, required bool daily}) => configured && daily ? folderSyncDailyHours : 0;

/// What folder sync asks of the background schedule; 0 (or null) when it needs none. The app overrides it with the
/// controller's state:
/// `folderSyncRefreshHoursProvider.overrideWith((ref) { final s = ref.watch(folderSyncControllerProvider);
/// return folderSyncRefreshHours(configured: s.isConfigured, daily: s.frequency == SyncFrequency.daily); })`.
final folderSyncRefreshHoursProvider = Provider<int>((ref) => 0);
