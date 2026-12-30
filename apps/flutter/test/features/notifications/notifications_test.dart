import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/deep_links.dart';
import 'package:yorin/features/notifications/app_notifications.dart';
import 'package:yorin/features/notifications/local_update_notifier.dart';
import 'package:yorin/features/notifications/media_update_notifier.dart';
import 'package:yorin/features/notifications/notification_backend.dart';
import 'package:yorin/features/notifications/notification_payload.dart';
import 'package:yorin/features/recents/library_update/update_notifications.dart';

class FakeBackend implements NotificationBackend {
  FakeBackend({this.state = NotificationPermission.granted, this.grants = true});
  NotificationPermission state;
  bool grants;
  final shown = <AppNotification>[];
  final scheduled = <(AppNotification, DateTime)>[];
  final cancelled = <String>[];
  @override
  Future<String?> initialize({required void Function(String? payload) onTap, void Function(String actionId, String? payload)? onAction}) async => null;
  @override
  Future<NotificationPermission> permission() async => state;
  @override
  Future<bool> requestPermission() async => grants;
  @override
  Future<void> show(AppNotification n) async => shown.add(n);
  @override
  Future<void> schedule(AppNotification n, {required DateTime at}) async => scheduled.add((n, at));
  @override
  Future<void> cancel(String identifier) async => cancelled.add(identifier);
}

UpdatedSeries series(int id, String title, List<int> chapterIds) => UpdatedSeries(
      mangaId: id,
      title: title,
      coverUrl: 'https://x/c.jpg',
      chapters: [for (final c in chapterIds) UpdatedChapter(id: c, name: 'Ch $c', number: c.toDouble())],
    );

void main() {
  test('payload round-trips the iOS userInfo shape', () {
    final payload = NotificationPayload.encode(AppLink.reader(mangaId: 3, chapterId: 9));
    expect(payload, contains('"appLink":"reader/3/9"'));
    expect(NotificationPayload.linkText(payload), 'reader/3/9');
    expect(NotificationPayload.linkText('manga/4'), 'manga/4');
    expect(NotificationPayload.linkText(null), isNull);
    expect(NotificationPayload.encode(null), isNull);
  });

  test('numeric ids are stable and positive', () {
    expect(NotificationPayload.numericId('library-update'), NotificationPayload.numericId('library-update'));
    expect(NotificationPayload.numericId('a'), isNot(NotificationPayload.numericId('b')));
    expect(NotificationPayload.numericId('x' * 50), greaterThanOrEqualTo(0));
  });

  test('update notifier posts a summary and one per series with links', () async {
    final backend = FakeBackend();
    final notifier = LocalUpdateNotifier(backend: backend, loadCover: (url, {referer}) async => '/tmp/cover.jpg');
    await notifier.post([series(1, 'One', [10]), series(2, 'Two', [20, 21])]);
    expect(backend.shown.map((n) => n.identifier), ['library-update', 'library-update-1-10', 'library-update-2-20']);
    expect(backend.shown[0].link, AppLink.updates);
    expect(backend.shown[1].link, AppLink.reader(mangaId: 1, chapterId: 10));
    expect(backend.shown[2].link, AppLink.manga(2));
    expect(backend.shown[1].thread, 'manga-1');
    expect(backend.shown[1].attachmentPath, '/tmp/cover.jpg');
    expect(backend.shown[1].body, 'Chapter 10');
  });

  test('more than five series get only the summary', () async {
    final backend = FakeBackend();
    final notifier = LocalUpdateNotifier(backend: backend, loadCover: (url, {referer}) async => null);
    await notifier.post([for (var i = 1; i <= 6; i++) series(i, 'S$i', [i])]);
    expect(backend.shown.length, 1);
  });

  test('media updates: text and notifications', () async {
    UpdatedMedia media(int id, String t, int n) => UpdatedMedia(
          mediaId: id,
          title: t,
          episodes: [for (var i = n; i > 0; i--) UpdatedEpisode(id: id * 100 + i, name: 'e$i', number: i.toDouble())],
        );
    expect(MediaUpdateNotificationText.body(media(1, 'A', 3)), 'E3 · and 2 more');
    expect(MediaUpdateNotificationText.summary([media(1, 'A', 1)])!.title, '1 new episode');
    expect(MediaUpdateNotificationText.summary(const []), isNull);
    final backend = FakeBackend();
    await MediaUpdateNotifier(backend: backend).post([media(1, 'A', 2), media(2, 'B', 1)]);
    expect(backend.shown.first.title, '3 new episodes');
    expect(backend.shown.first.body, 'A (2), B (1)');
    expect(backend.shown.map((n) => n.identifier), ['media-update', 'media-update-1-102', 'media-update-2-201']);
  });

  test('episode reminders respect permission and never schedule in the past', () async {
    final now = DateTime(2026, 1, 1, 12);
    final denied = FakeBackend(state: NotificationPermission.denied);
    expect(
      await EpisodeReminders(denied, clock: () => now).turnOn(key: 'k', title: 'T', episode: 5, airingAt: now),
      ReminderOutcome.notificationsOff,
    );
    final backend = FakeBackend(state: NotificationPermission.notDetermined);
    final reminders = EpisodeReminders(backend, clock: () => now);
    expect(await reminders.turnOn(key: 'k', title: 'T', episode: 5, airingAt: now.subtract(const Duration(hours: 1))),
        ReminderOutcome.on);
    expect(backend.scheduled.single.$1.title, 'Episode 5 is out');
    expect(backend.scheduled.single.$2, now.add(const Duration(seconds: 1)));
    expect(await reminders.turnOff('k'), ReminderOutcome.off);
    expect(backend.cancelled, ['episode-reminder-k']);
    final refused = FakeBackend(state: NotificationPermission.notDetermined, grants: false);
    expect(await EpisodeReminders(refused).turnOn(key: 'k', title: 'T', episode: 1, airingAt: now),
        ReminderOutcome.notificationsOff);
  });

  test('download notifications', () async {
    final backend = FakeBackend();
    await DownloadNotifier(backend).finished(title: 'One', chapters: 1, mangaId: 7);
    await DownloadNotifier(backend).failed(title: 'One', reason: 'No space');
    expect(backend.shown[0].body, '1 chapter downloaded');
    expect(backend.shown[0].link, AppLink.manga(7));
    expect(backend.shown[1].link, isNull);
  });
}
