/// Library update notifications, ported from iOS `UpdateNotifier.post`: a summary, and a notification per series when
/// there are few enough to read them all, grouped per manga, with the cover attached.
library;

import '../../app/services/deep_links.dart';
import '../recents/library_update/update_notifications.dart' as text;
import '../recents/library_update/update_notifications.dart' show UpdateNotifier, UpdatedSeries, UpdateNotificationText;
import '../../l10n/l10n.dart';
import 'cover_loader.dart';
import 'notification_backend.dart';

/// The app link of an update notification's [text.UpdateLink] (the recents module's own payload form).
AppLink appLinkOf(text.UpdateLink link) => switch (link) {
      text.UpdatesLink() => AppLink.updates,
      text.MangaLink(:final mangaId) => AppLink.manga(mangaId),
      text.ReaderLink(:final mangaId, :final chapterId) => AppLink.reader(mangaId: mangaId, chapterId: chapterId),
    };

class LocalUpdateNotifier implements UpdateNotifier {
  LocalUpdateNotifier({required this.backend, required this.loadCover});

  final NotificationBackend backend;
  final CoverLoader loadCover;

  @override
  Future<void> post(List<UpdatedSeries> updated) async {
    final plan = UpdateNotificationText.plan(updated);
    final summary = plan.summary;
    if (summary != null) {
      await _show(AppNotification(
        identifier: 'library-update',
        title: summary.title,
        body: summary.body,
        channel: NotificationChannel.libraryUpdates,
        thread: 'library-update',
        link: AppLink.updates,
      ));
    }
    for (final series in plan.series) {
      final url = series.coverUrl;
      final cover = url == null ? null : await loadCover(url, referer: series.referer);
      await _show(AppNotification(
        identifier: 'library-update-${series.mangaId}-${series.chapters.isEmpty ? 0 : series.chapters.first.id}',
        title: series.title,
        body: UpdateNotificationText.body(series),
        channel: NotificationChannel.libraryUpdates,
        // Grouped per manga in Notification Center.
        thread: 'manga-${series.mangaId}',
        link: appLinkOf(UpdateNotificationText.link(series)),
        attachmentPath: cover,
        // Native `LibraryUpdateNotifier`: View chapters, Mark as read, Download (Android shows them).
        data: {'manga': series.mangaId, 'chapters': [for (final c in series.chapters) c.id]},
        buttons: [
          NotificationButton(NotificationActions.view, currentL10n().notifyActionViewChapters),
          NotificationButton(NotificationActions.markRead, currentL10n().notifyActionMarkRead),
          NotificationButton(NotificationActions.download, currentL10n().notifyActionDownload),
        ],
      ));
    }
  }

  @override
  Future<bool> requestPermission() async {
    // Tests and screenshot launches never see the system prompt (iOS `-skip-notification-prompt`): the backend
    // reports the permission it has.
    if (await backend.permission() == NotificationPermission.granted) return true;
    return backend.requestPermission();
  }

  Future<void> _show(AppNotification notification) async {
    try {
      await backend.show(notification);
    } catch (_) {
      // A refused notification must not fail the update (iOS `try?`).
    }
  }
}
