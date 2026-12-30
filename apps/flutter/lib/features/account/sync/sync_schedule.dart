/// Folder sync's schedule (iOS `App/Sync/SyncSchedule.swift`): how often it runs on its own. The folder sync engine
/// itself (iOS `MangaSync` and `MangaData/Sync`) is reached through [FolderSyncEngine]; it is not ported yet.
library;

import '../../../l10n/l10n.dart';

/// How often folder sync runs on its own. "Sync now" always works.
enum SyncFrequency {
  /// On launch and coming back, after each chapter, while reading and on leaving.
  automatic,

  /// At most once a day, checked on launch, coming back, leaving and background wake-ups.
  daily,

  /// Only "Sync now".
  manual;

  String get title => switch (this) {
        automatic => currentL10n().accountSyncAutomatic,
        daily => currentL10n().accountSyncDaily,
        manual => currentL10n().accountSyncManual,
      };

  String get explanation => switch (this) {
        automatic => currentL10n().accountSyncAutomaticDetail,
        daily => currentL10n().accountSyncDailyDetail,
        manual => currentL10n().accountSyncManualDetail,
      };

  /// The setting before this one was a switch: off becomes manual, on (or never set) automatic.
  static SyncFrequency stored(String? raw, {bool? legacyAutomatic}) {
    for (final f in values) {
      if (f.name == raw) return f;
    }
    return legacyAutomatic == false ? manual : automatic;
  }
}

/// What asks for an automatic sync.
enum SyncTrigger { foreground, background, backgroundRefresh, chapterFinished, readingPosition }

/// When automatic syncs may run, by frequency.
abstract final class SyncSchedule {
  static const dailyInterval = Duration(hours: 24);

  static bool shouldSync({
    required SyncFrequency frequency,
    required SyncTrigger trigger,
    DateTime? lastSync,
    required DateTime now,
  }) => switch (frequency) {
    SyncFrequency.manual => false,
    SyncFrequency.automatic => true,
    SyncFrequency.daily => switch (trigger) {
      SyncTrigger.foreground || SyncTrigger.background || SyncTrigger.backgroundRefresh =>
        isDailyDue(lastSync: lastSync, now: now),
      // Reading never triggers a daily sync; its changes go with the next one.
      SyncTrigger.chapterFinished || SyncTrigger.readingPosition => false,
    },
  };

  static bool isDailyDue({DateTime? lastSync, required DateTime now}) =>
      lastSync == null || now.difference(lastSync) >= dailyInterval;

  /// When the next daily sync is due; null when it is due now or the frequency is not daily.
  static DateTime? nextAutomaticSync({required SyncFrequency frequency, DateTime? lastSync, required DateTime now}) {
    if (frequency != SyncFrequency.daily || lastSync == null || isDailyDue(lastSync: lastSync, now: now)) return null;
    return lastSync.add(dailyInterval);
  }
}

/// Folder sync (a shared folder holding a `.tachibk`-style sync file, iOS `SyncController`): the integrator provides
/// the engine once it is ported.
abstract interface class FolderSyncEngine {
  /// Merges this device with the folder's sync file; returns a short summary for the settings row.
  Future<String> sync();
}
