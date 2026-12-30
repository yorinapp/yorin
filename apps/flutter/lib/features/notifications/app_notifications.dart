/// The smaller notifications: source health alerts (iOS `SourceHealthMonitor`), episode reminders (iOS
/// `ScheduleModel` reminders) and finished or failed downloads.
library;

import 'dart:io' show Platform;

import '../../app/services/deep_links.dart';
import 'notification_backend.dart';
import '../../l10n/l10n.dart';

class SourceHealthNotifier {
  SourceHealthNotifier(this.backend);
  final NotificationBackend backend;

  /// "Source X stopped working" for [sourceId]; opens Source Health.
  Future<void> post({required int sourceId, required String title, required String body}) => backend.show(
        AppNotification(
          identifier: 'source-health-$sourceId',
          title: title,
          body: body,
          channel: NotificationChannel.sourceHealth,
          thread: 'source-health',
          link: AppLink.sourceHealth,
        ),
      );
}

enum ReminderOutcome { on, off, notificationsOff }

class EpisodeReminders {
  EpisodeReminders(this.backend, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final NotificationBackend backend;
  final DateTime Function() _clock;

  static String identifier(String key) => 'episode-reminder-$key';

  /// Schedules "Episode N is out" for [airingAt], asking for permission first like iOS. Never schedules in the past:
  /// the delay is at least one second.
  Future<ReminderOutcome> turnOn({
    required String key,
    required String title,
    required num episode,
    required DateTime airingAt,
  }) async {
    switch (await backend.permission()) {
      case NotificationPermission.denied:
        return ReminderOutcome.notificationsOff;
      case NotificationPermission.notDetermined:
        if (!await backend.requestPermission()) return ReminderOutcome.notificationsOff;
      case NotificationPermission.granted:
        break;
    }
    final earliest = _clock().add(const Duration(seconds: 1));
    await backend.schedule(
      AppNotification(
        identifier: identifier(key),
        title: currentL10n().settingsNotifyEpisodeOut(_number(episode)),
        body: title,
        channel: NotificationChannel.reminders,
        thread: 'episode-reminders',
        sound: true,
      ),
      at: airingAt.isAfter(earliest) ? airingAt : earliest,
    );
    return ReminderOutcome.on;
  }

  Future<ReminderOutcome> turnOff(String key) async {
    await backend.cancel(identifier(key));
    return ReminderOutcome.off;
  }

  static String _number(num n) => n == n.roundToDouble() ? n.round().toString() : n.toString();
}

class DownloadNotifier {
  DownloadNotifier(this.backend);
  final NotificationBackend backend;

  /// "3 chapters downloaded" for [title]; tapping opens the manga when its id is known.
  Future<void> finished({required String title, required int chapters, int? mangaId}) => backend.show(
        AppNotification(
          identifier: 'download-done-${mangaId ?? title}',
          title: title,
          body: currentL10n().settingsNotifyChaptersDownloaded(chapters),
          channel: NotificationChannel.downloads,
          thread: 'downloads',
          link: mangaId == null ? null : AppLink.manga(mangaId),
        ),
      );

  Future<void> failed({required String title, required String reason, int? mangaId}) => backend.show(
        AppNotification(
          identifier: 'download-failed-${mangaId ?? title}',
          title: currentL10n().settingsNotifyDownloadFailed(title),
          body: reason,
          channel: NotificationChannel.downloads,
          thread: 'downloads',
          link: mangaId == null ? null : AppLink.manga(mangaId),
        ),
      );
}

/// Progress and result of a backup or a restore (native `BackupNotifier`: its progress and complete channels).
class BackupNotifier {
  BackupNotifier(this.backend);
  final NotificationBackend backend;

  String _id(bool restore) => restore ? 'restore-progress' : 'backup-progress';

  Future<void> started({required bool restore}) => _safe(
    () => backend.show(
      AppNotification(
        identifier: _id(restore),
        title: restore ? currentL10n().notifyBackupRestoring : currentL10n().notifyBackupCreating,
        body: '',
        channel: NotificationChannel.backupProgress,
        ongoing: true,
        autoCancel: false,
        progress: (done: 0, total: 0),
      ),
    ),
  );

  Future<void> finished({required bool restore, required bool ok}) async {
    await _safe(() => backend.cancel(_id(restore)));
    final l10n = currentL10n();
    await _safe(
      () => backend.show(
        AppNotification(
          identifier: restore ? 'restore-complete' : 'backup-complete',
          title: ok ? (restore ? l10n.notifyBackupRestored : l10n.notifyBackupCreated) : (restore ? l10n.notifyRestoreFailed : l10n.notifyBackupFailed),
          body: '',
          channel: NotificationChannel.backupComplete,
        ),
      ),
    );
  }

  Future<void> _safe(Future<void> Function() body) async {
    // Android only: native iOS has no backup or library progress notifications.
    if (!Platform.isAndroid) return;
    try {
      await body();
    } catch (_) {
      // A refused notification must not fail the backup.
    }
  }
}

/// The library update's progress notification and its error notice (native `LibraryUpdateNotifier`).
class LibraryProgressNotifier {
  LibraryProgressNotifier(this.backend);
  final NotificationBackend backend;
  static const _progressId = 'library-progress';

  Future<void> progress(int done, int total) => _safe(
    () => backend.show(
      AppNotification(
        identifier: _progressId,
        title: currentL10n().notifyUpdatingLibrary('$done/$total'),
        body: '',
        channel: NotificationChannel.libraryProgress,
        ongoing: true,
        autoCancel: false,
        progress: (done: done, total: total),
      ),
    ),
  );

  Future<void> finished({required int failures}) async {
    await _safe(() => backend.cancel(_progressId));
    if (failures <= 0) return;
    await _safe(
      () => backend.show(
        AppNotification(
          identifier: 'library-errors',
          title: currentL10n().notifyLibraryErrors(failures),
          body: '',
          channel: NotificationChannel.libraryErrors,
          // Native `UpdateErrorNotifier`: a tap and View open the Update errors page, Retry all updates them again.
          link: AppLink.updateErrors,
          buttons: [
            NotificationButton(NotificationActions.view, currentL10n().updateErrorsView),
            NotificationButton(NotificationActions.retryUpdateErrors, currentL10n().updateErrorsRetryAll),
          ],
        ),
      ),
    );
  }

  Future<void> _safe(Future<void> Function() body) async {
    // Android only: native iOS has no backup or library progress notifications.
    if (!Platform.isAndroid) return;
    try {
      await body();
    } catch (_) {
      // Ignored: progress is a courtesy.
    }
  }
}
