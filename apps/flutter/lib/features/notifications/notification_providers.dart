/// Providers of the notification layer and the overrides that switch the real implementations on.
library;

import '../update_errors/update_errors_store.dart' show updateErrorsProvider;
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../app/services/external_link_center.dart';
import '../recents/library_update/update_notifications.dart';
import 'app_notifications.dart';
import 'cover_loader.dart';
import 'local_update_notifier.dart';
import 'media_update_notifier.dart';
import 'notification_backend.dart';
import 'notification_payload.dart';
import '../recents/library_update/library_updater.dart' show libraryUpdaterProvider;
import '../../data/settings/setting_keys.dart' show SettingKeys;
import '../../l10n/l10n.dart';
import '../../data/db/providers.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/settings/settings_providers.dart';

/// The platform backend; the app overrides it with `LocalNotificationsBackend` (plugins/).
final notificationBackendProvider = Provider<NotificationBackend>((ref) => const NoopNotificationBackend());

/// Library update notifications on the backend; the app overrides `updateNotifierProvider` with it.
final localUpdateNotifierProvider = Provider<UpdateNotifier>(
  (ref) => LocalUpdateNotifier(backend: ref.watch(notificationBackendProvider), loadCover: ref.watch(coverLoaderProvider)),
);

final mediaUpdateNotifierProvider = Provider<MediaUpdateNotifier>(
  (ref) => MediaUpdateNotifier(backend: ref.watch(notificationBackendProvider)),
);

final sourceHealthNotifierProvider = Provider<SourceHealthNotifier>(
  (ref) => SourceHealthNotifier(ref.watch(notificationBackendProvider)),
);

final episodeRemindersProvider = Provider<EpisodeReminders>(
  (ref) => EpisodeReminders(ref.watch(notificationBackendProvider)),
);

final backupNotifierProvider = Provider<BackupNotifier>((ref) => BackupNotifier(ref.watch(notificationBackendProvider)));

final libraryProgressNotifierProvider = Provider<LibraryProgressNotifier>(
  (ref) => LibraryProgressNotifier(ref.watch(notificationBackendProvider)),
);

/// Android: the library update's progress notification while a run is in flight, and a notice when titles failed.
/// Watch once at startup.
final libraryProgressNotificationProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final updater = ref.watch(libraryUpdaterProvider);
  final notifier = ref.watch(libraryProgressNotifierProvider);
  var running = false;
  var lastShown = DateTime.fromMillisecondsSinceEpoch(0);
  void onProgress() {
    final p = updater.progress.value;
    if (p == null) {
      if (running) {
        running = false;
        unawaited(notifier.finished(failures: updater.failures.length));
      }
      return;
    }
    running = true;
    // A few times a second is plenty for the system.
    final now = DateTime.now();
    if (p.done > 0 && p.done < p.total && now.difference(lastShown) < const Duration(milliseconds: 700)) return;
    lastShown = now;
    unawaited(notifier.progress(p.done, p.total));
  }

  updater.progress.addListener(onProgress);
  ref.onDispose(() => updater.progress.removeListener(onProgress));
});

final downloadNotifierProvider = Provider<DownloadNotifier>(
  (ref) => DownloadNotifier(ref.watch(notificationBackendProvider)),
);

/// Starts the backend and routes taps (and the launching tap) to the deep link center. Watch it once at startup.
final notificationTapsProvider = FutureProvider<void>((ref) async {
  final backend = ref.watch(notificationBackendProvider);
  void open(String? payload) => openNotificationPayload(ref, NotificationPayload.linkText(payload));
  final launch = await backend.initialize(onTap: open, onAction: (id, payload) => _onNotificationAction(ref, id, payload));
  if (launch != null) open(launch);
});

/// What the app adds to its root `ProviderScope.overrides` to turn notifications on: the plugin backend and the
/// notifier the library updater uses.
List<Override> notificationOverrides(NotificationBackend backend) => [
      notificationBackendProvider.overrideWithValue(backend),
      updateNotifierProvider.overrideWith((ref) => ref.watch(localUpdateNotifierProvider)),
    ];

/// A notification button (Android): View opens the series as a tap does; Mark as read and Download act on the chapters
/// the notification carries; Disable incognito turns incognito off.
Future<void> _onNotificationAction(Ref ref, String id, String? payload) async {
  final data = NotificationPayload.dataOf(payload);
  final chapterIds = [for (final c in (data['chapters'] as List? ?? const [])) (c as num).toInt()];
  switch (id) {
    case NotificationActions.view:
      openNotificationPayload(ref, NotificationPayload.linkText(payload));
    case NotificationActions.retryUpdateErrors:
      await ref.read(updateErrorsProvider.notifier).retryAll();
    case NotificationActions.markRead:
      ref.read(chapterRepositoryProvider).setRead(chapterIds, true);
    case NotificationActions.download:
      final mangaId = (data['manga'] as num?)?.toInt();
      final manga = mangaId == null ? null : ref.read(mangaRepositoryProvider).byId(mangaId);
      if (manga == null) return;
      final chapters = ref.read(chapterRepositoryProvider);
      final records = [for (final c in chapterIds) ?chapters.byId(c)];
      ref.read(chapterDownloadManagerProvider).enqueue(records, manga, downloadSourceName(ref, manga.source));
    case NotificationActions.disableIncognito:
      final store = await ref.read(settingsStoreProvider.future);
      await store.set(SettingKeys.incognitoMode, false);
  }
}

/// Android: a quiet ongoing notification while incognito mode is on, with a button to turn it off (native
/// `Notifications.CHANNEL_INCOGNITO_MODE`, `ID_INCOGNITO_MODE`). Watch once at startup.
final incognitoNotificationProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final backend = ref.watch(notificationBackendProvider);
  Future<void> apply(bool on) async {
    try {
      if (on) {
        final l10n = currentL10n();
        await backend.show(AppNotification(
          identifier: 'incognito-mode',
          title: l10n.notifyIncognitoTitle,
          body: l10n.notifyActionDisableIncognito,
          channel: NotificationChannel.incognito,
          ongoing: true,
          autoCancel: false,
          buttons: [NotificationButton(NotificationActions.disableIncognito, l10n.notifyActionDisableIncognito)],
        ));
      } else {
        await backend.cancel('incognito-mode');
      }
    } catch (_) {
      // No permission or no backend: the mode itself is unaffected.
    }
  }

  ref.listen<bool>(boolSettingProvider(SettingKeys.incognitoMode), (_, on) => unawaited(apply(on)), fireImmediately: true);
});
