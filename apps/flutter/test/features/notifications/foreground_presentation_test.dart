import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/notifications/notification_backend.dart';
import 'package:yorin/features/notifications/plugins/local_notifications_backend.dart';

/// iOS `DeepLinks.willPresent`: social alerts are silent while the app is open; everything else shows.
void main() {
  AppNotification note(NotificationChannel channel) =>
      AppNotification(identifier: 'x', title: 't', body: 'b', channel: channel);

  test('only social alerts are silenced in the app', () {
    for (final channel in NotificationChannel.values) {
      expect(LocalNotificationsBackend.foregroundSilenced(note(channel)), channel == NotificationChannel.social,
          reason: channel.name);
    }
  });
}
