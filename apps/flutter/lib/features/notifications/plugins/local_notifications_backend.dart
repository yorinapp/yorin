import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../data/importer/ios_import_bootstrap.dart' show MethodChannelIosLegacySource;
import '../notification_backend.dart';
import '../notification_payload.dart';
import '../../../l10n/l10n.dart';

/// [NotificationBackend] on flutter_local_notifications: UNUserNotificationCenter on iOS and macOS (thread identifier,
/// attachments, banners while the app is open as iOS `willPresent`), Android channels with group keys and a big
/// picture, notifications on Linux and Windows.
class LocalNotificationsBackend implements NotificationBackend {
  LocalNotificationsBackend([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  @override
  Future<String?> initialize({required void Function(String? payload) onTap, void Function(String actionId, String? payload)? onAction}) async {
    const darwin = DarwinInitializationSettings(
      // Asked for later, in the onboarding and update settings, like iOS.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxInitializationSettings(defaultActionName: currentL10n().settingsNotifyOpen),
      ),
      onDidReceiveNotificationResponse: (response) {
        final action = response.actionId;
        if (action != null && action.isNotEmpty && onAction != null) {
          onAction(action, response.payload);
        } else {
          onTap(response.payload);
        }
      },
    );
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final channel in NotificationChannel.values) {
      await android?.createNotificationChannel(AndroidNotificationChannel(
        channel.id,
        channel.title,
        description: channel.description,
        importance: channel.quiet ? Importance.low : Importance.defaultImportance,
      ));
    }
    if (android != null) {
      for (final id in legacyAndroidChannels) {
        await android.deleteNotificationChannel(channelId: id);
      }
      for (final id in legacyAndroidChannelGroups) {
        await android.deleteNotificationChannelGroup(groupId: id);
      }
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp == true ? launch?.notificationResponse?.payload : null;
  }

  @override
  Future<NotificationPermission> permission() async {
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      final options = await ios.checkPermissions();
      if (options?.isEnabled == true) return NotificationPermission.granted;
      // checkPermissions cannot tell "denied" from "not asked"; ask once and let the system answer.
      return NotificationPermission.notDetermined;
    }
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) {
      final options = await mac.checkPermissions();
      return options?.isEnabled == true ? NotificationPermission.granted : NotificationPermission.notDetermined;
    }
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      final enabled = await android.areNotificationsEnabled();
      return enabled == true ? NotificationPermission.granted : NotificationPermission.notDetermined;
    }
    return NotificationPermission.granted;
  }

  @override
  Future<bool> requestPermission() async {
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) return await mac.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    return true;
  }

  @override
  Future<void> show(AppNotification n) =>
      _plugin.show(
        id: NotificationPayload.numericId(n.identifier),
        title: n.title,
        body: n.body,
        notificationDetails: _details(n),
        payload: NotificationPayload.encode(n.link, data: n.data),
      );

  @override
  Future<void> schedule(AppNotification n, {required DateTime at}) => _plugin.zonedSchedule(
        id: NotificationPayload.numericId(n.identifier),
        title: n.title,
        body: n.body,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, at.millisecondsSinceEpoch),
        notificationDetails: _details(n),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: NotificationPayload.encode(n.link, data: n.data),
      );

  @override
  Future<void> cancel(String identifier) async {
    await _plugin.cancel(id: NotificationPayload.numericId(identifier));
    // The native iOS app scheduled the same notifications under the string identifier (an episode reminder set
    // before the update): remove that one too, or a reminder turned off here would still fire.
    if (Platform.isIOS) {
      try {
        await const MethodChannelIosLegacySource().removeNotifications([identifier]);
      } catch (_) {
        // No Runner channel (tests): nothing native to remove.
      }
    }
  }

  /// Whether [n] shows nothing while the app is open (iOS `Social.features.silencesNotification`).
  static bool foregroundSilenced(AppNotification n) => n.channel == NotificationChannel.social;

  NotificationDetails _details(AppNotification n) {
    final picture = n.attachmentPath;
    // iOS `willPresent`: social alerts (the Arena's) only matter when the app is closed, the social screens show the
    // same news, so they stay silent while it is open; everything else shows as banner, list and sound.
    final present = !foregroundSilenced(n);
    final darwin = DarwinNotificationDetails(
      threadIdentifier: n.thread,
      presentAlert: present,
      presentBanner: present,
      presentList: present,
      presentSound: present,
      presentBadge: false,
      attachments: picture == null ? null : [DarwinNotificationAttachment(picture, identifier: 'cover')],
    );
    return NotificationDetails(
      android: AndroidNotificationDetails(
        n.channel.id,
        n.channel.title,
        channelDescription: n.channel.description,
        groupKey: n.thread,
        playSound: n.sound,
        importance: n.channel.quiet ? Importance.low : Importance.defaultImportance,
        priority: n.channel.quiet ? Priority.low : Priority.defaultPriority,
        ongoing: n.ongoing,
        autoCancel: n.autoCancel,
        onlyAlertOnce: n.progress != null || n.ongoing,
        showProgress: n.progress != null,
        maxProgress: n.progress?.total ?? 0,
        progress: n.progress?.done ?? 0,
        indeterminate: n.progress != null && n.progress!.total == 0,
        actions: [
          for (final b in n.buttons) AndroidNotificationAction(b.id, b.title, showsUserInterface: true, cancelNotification: false),
        ],
        styleInformation: picture == null
            ? BigTextStyleInformation(n.body)
            : BigPictureStyleInformation(FilePathAndroidBitmap(picture), contentTitle: n.title, summaryText: n.body),
      ),
      iOS: darwin,
      macOS: darwin,
    );
  }
}
