/// What the platform notification layer does, as the app sees it. The pure parts (texts, plans, payloads) live in the
/// other files of this folder; `plugins/local_notifications_backend.dart` implements this on flutter_local_notifications
/// (UNUserNotificationCenter on iOS and macOS, NotificationManager on Android, libnotify on Linux, toasts on Windows).
library;

import 'package:flutter/foundation.dart';

import '../../app/services/deep_links.dart';
import '../../l10n/l10n.dart';

/// The notification channels (Android) / categories; iOS shows one list, so the grouping there is [thread].
///
/// Where the native Android app had a channel for the same thing, the id is its id (`Notifications.kt`), so what the
/// user set for it in the system settings (muted, sound, importance) survives the in-place update.
enum NotificationChannel {
  libraryUpdates('new_chapters_channel'),
  mediaUpdates('media_updates'),
  sourceHealth('source_health_channel'),
  reminders('episode_reminders'),
  downloads('downloads'),
  social('friends_arena_channel'),
  // The native Android app's own channels, with its ids, so the user's mute and sound choices survive the update
  // (`Notifications.kt`). `downloaderProgress` is the foreground service's (DownloadBridge.kt).
  downloaderProgress('downloader_progress_channel'),
  downloaderError('downloader_error_channel'),
  libraryProgress('library_progress_channel'),
  libraryErrors('library_errors_channel'),
  backupProgress('backup_restore_progress_channel'),
  backupComplete('backup_restore_complete_channel_v2'),
  incognito('incognito_mode_channel'),
  extensionUpdates('ext_apk_update_channel');

  const NotificationChannel(this.id);
  final String id;

  /// The channel's name in the system's notification settings, in [l10n]'s language.
  String titleIn(L10n l10n) => switch (this) {
    libraryUpdates => l10n.settingsNotifyChannelLibrary,
    mediaUpdates => l10n.settingsNotifyChannelEpisodes,
    sourceHealth => l10n.settingsSourceHealth,
    reminders => l10n.settingsNotifyChannelReminders,
    downloads => l10n.settingsSectionDownloads,
    social => l10n.settingsFriends,
    downloaderProgress => l10n.notifyChannelDownloaderProgress,
    downloaderError => l10n.notifyChannelDownloaderError,
    libraryProgress => l10n.notifyChannelLibraryProgress,
    libraryErrors => l10n.notifyChannelLibraryErrors,
    backupProgress => l10n.notifyChannelBackupProgress,
    backupComplete => l10n.notifyChannelBackupComplete,
    incognito => l10n.notifyChannelIncognito,
    extensionUpdates => l10n.notifyChannelExtensions,
  };

  /// The channel's description in the system's notification settings, in [l10n]'s language.
  String descriptionIn(L10n l10n) => switch (this) {
    libraryUpdates => l10n.settingsNotifyChannelLibraryInfo,
    mediaUpdates => l10n.settingsNotifyChannelEpisodesInfo,
    sourceHealth => l10n.settingsNotifyChannelHealthInfo,
    reminders => l10n.settingsNotifyChannelRemindersInfo,
    downloads => l10n.settingsNotifyChannelDownloadsInfo,
    social => l10n.settingsNotifyChannelFriendsInfo,
    downloaderProgress => l10n.notifyChannelDownloaderProgressInfo,
    downloaderError => l10n.notifyChannelDownloaderErrorInfo,
    libraryProgress => l10n.notifyChannelLibraryProgressInfo,
    libraryErrors => l10n.notifyChannelLibraryErrorsInfo,
    backupProgress => l10n.notifyChannelBackupProgressInfo,
    backupComplete => l10n.notifyChannelBackupCompleteInfo,
    incognito => l10n.notifyChannelIncognitoInfo,
    extensionUpdates => l10n.notifyChannelExtensionsInfo,
  };

  /// Android importance: progress and the incognito reminder stay quiet, as native (`IMPORTANCE_LOW`/`MIN`).
  bool get quiet => switch (this) {
    downloaderProgress || libraryProgress || backupProgress || incognito => true,
    _ => false,
  };

  /// [titleIn] in the device's language, read when the channel is made.
  String get title => titleIn(currentL10n());

  /// [descriptionIn] in the device's language.
  String get description => descriptionIn(currentL10n());
}

/// The native Android app's channels and channel groups this app has no use for (`Notifications.kt`, including the
/// ids it already deleted itself); removed at start so the system settings list only this app's channels.
const legacyAndroidChannels = [
  'common_channel',
  'library_skipped_channel',
  'library_channel',
  'downloader_complete_channel',
  'downloader_channel',
  'backup_restore_complete_channel',
  'app_apk_update_channel',
  'updates_ext_channel',
  'crash_logs_channel',
];
const legacyAndroidChannelGroups = ['group_backup_restore', 'group_downloader', 'group_library', 'group_apk_updates'];

/// The ids of the notification buttons.
abstract final class NotificationActions {
  static const view = 'view';
  static const retryUpdateErrors = 'retry_update_errors';
  static const markRead = 'mark_read';
  static const download = 'download';
  static const disableIncognito = 'disable_incognito';
  static const share = 'share';
  static const delete = 'delete';
}

/// A button on a notification (Android; iOS has none, as native iOS). [id] comes back in the action callback.
@immutable
class NotificationButton {
  const NotificationButton(this.id, this.title);
  final String id;
  final String title;
}

/// One notification: iOS `UNMutableNotificationContent` plus its request identifier.
@immutable
class AppNotification {
  const AppNotification({
    required this.identifier,
    required this.title,
    required this.body,
    required this.channel,
    this.thread,
    this.link,
    this.attachmentPath,
    this.sound = false,
    this.data = const {},
    this.buttons = const [],
    this.progress,
    this.ongoing = false,
    this.autoCancel = true,
  });

  /// iOS `UNNotificationRequest.identifier`: posting the same one again replaces the notification.
  final String identifier;
  final String title;
  final String body;
  final NotificationChannel channel;

  /// iOS `threadIdentifier`: notifications with the same thread group together (Android `groupKey`).
  final String? thread;

  /// Where tapping it goes; carried under [AppLink.userInfoKey].
  final AppLink? link;

  /// A cover image file shown with the notification (iOS attachment, Android big picture).
  final String? attachmentPath;
  final bool sound;

  /// What the buttons act on, in the payload (`{'manga': id, 'chapters': [ids]}` for a new-chapters notification).
  final Map<String, Object?> data;

  /// Buttons under the notification (Android).
  final List<NotificationButton> buttons;

  /// A progress bar, `done` of `total` (Android); null for none, `total` 0 for an indeterminate one.
  final ({int done, int total})? progress;

  /// Stays until the work ends (Android).
  final bool ongoing;
  final bool autoCancel;
}

enum NotificationPermission { granted, denied, notDetermined }

abstract interface class NotificationBackend {
  /// Starts listening for taps. [onTap] gets the tapped notification's payload text (see `notification_payload.dart`).
  /// Returns the payload of the notification that launched the app, when it was started by a tap.
  ///
  /// [onAction] gets a button's id and the payload of its notification.
  Future<String?> initialize({required void Function(String? payload) onTap, void Function(String actionId, String? payload)? onAction});

  Future<NotificationPermission> permission();

  /// Asks for permission to notify (iOS `requestAuthorization([.alert, .badge, .sound])`); true when granted.
  Future<bool> requestPermission();

  Future<void> show(AppNotification notification);

  /// Shows [notification] at [at] (iOS `UNTimeIntervalNotificationTrigger`); a second call with the same identifier
  /// replaces the first.
  Future<void> schedule(AppNotification notification, {required DateTime at});

  /// Removes a pending or shown notification.
  Future<void> cancel(String identifier);
}

/// The default: posts nothing, until the platform backend overrides `notificationBackendProvider`.
class NoopNotificationBackend implements NotificationBackend {
  const NoopNotificationBackend();
  @override
  Future<String?> initialize({required void Function(String? payload) onTap, void Function(String actionId, String? payload)? onAction}) async => null;
  @override
  Future<NotificationPermission> permission() async => NotificationPermission.denied;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> show(AppNotification notification) async {}
  @override
  Future<void> schedule(AppNotification notification, {required DateTime at}) async {}
  @override
  Future<void> cancel(String identifier) async {}
}
