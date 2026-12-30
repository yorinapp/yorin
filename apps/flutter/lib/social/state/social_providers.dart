/// The Friends build's services as providers: the League client, its storage and the platform pieces, plus the
/// per-device switches (Arena alerts, the Library home's Arena and Cards).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../features/notifications/notification_backend.dart';
import '../../features/notifications/notification_providers.dart';
import '../../l10n/l10n.dart';
import '../core/arena_memory.dart';
import '../core/friends_client.dart';
import '../core/friends_models.dart';
import '../platform/social_platform.dart';

/// The League project from `--dart-define-from-file` (`FRIENDS_SUPABASE_URL`, `FRIENDS_SUPABASE_KEY`); null when
/// this build has none, and the Arena says it isn't configured.
final friendsConfigProvider = Provider<FriendsConfig?>((ref) => FriendsConfig.fromEnvironment());

final friendsTransportProvider = Provider<FriendsTransport>((ref) => DioFriendsTransport());

final friendsSessionStorageProvider = Provider<FriendsSessionStorage>((ref) => SecureSessionStorage());

final socialClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The League client, or null when the build isn't configured.
final friendsServiceProvider = Provider<FriendsService?>((ref) {
  final config = ref.watch(friendsConfigProvider);
  if (config == null) return null;
  return FriendsClient(
    config: config,
    transport: ref.watch(friendsTransportProvider),
    storage: ref.watch(friendsSessionStorageProvider),
    now: ref.watch(socialClockProvider),
  );
});

final socialFilesProvider = Provider<SocialFiles>((ref) => IoSocialFiles());

final socialImageLoaderProvider = Provider<SocialImageLoader>((ref) => DioImageLoader());

/// JPEG encoding; `main_friends.dart` overrides it with `ImagePackageCodec` once package `image` is in.
final socialImageCodecProvider = Provider<SocialImageCodec>((ref) => const NoImageCodec());

/// The photo picker; `main_friends.dart` overrides it with `PluginImagePicker` once `image_picker` is in.
final socialImagePickerProvider = Provider<SocialImagePicker>((ref) => const NoImagePicker());

/// Arena alerts and the Library home switches: this device only, all on by default (iOS `ArenaAlertSettings`,
/// `LibraryHomeSettings`).
abstract final class SocialKeys {
  static const alertsOvertake = SettingKey<bool>('arena_alerts_overtake', SettingKind.bool, true, synced: false);
  static const alertsSocial = SettingKey<bool>('arena_alerts_social', SettingKind.bool, true, synced: false);
  static const showsArena = SettingKey<bool>('library_show_arena', SettingKind.bool, true, synced: false);
  static const showsCardsButton = SettingKey<bool>('library_show_cards_button', SettingKind.bool, true, synced: false);
  static const showsCardsSection = SettingKey<bool>('library_show_cards_section', SettingKind.bool, true, synced: false);

  /// The Arena board's period (`friends_period`).
  static const period = SettingKey<String>('friends_period', SettingKind.string, 'today', synced: false);

  /// When the library stats were last published, as milliseconds (`friends_stats_published_at`).
  static const statsPublishedAt = SettingKey<int>('friends_stats_published_at', SettingKind.int, 0, synced: false);
}

/// Posts Arena alerts as local notifications that stay quiet while the app is open (iOS `ArenaNotifier`).
class ArenaNotifier {
  ArenaNotifier(this.backend, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final NotificationBackend backend;
  final DateTime Function() _now;

  /// The prefix of every Arena notification's identifier.
  static const idPrefix = 'arena-';

  static bool isArenaAlert(String identifier) => identifier.startsWith(idPrefix);

  Future<void> post(List<String> messages, {required String kind}) async {
    final stamp = _now().millisecondsSinceEpoch ~/ 1000;
    for (final (index, message) in messages.indexed) {
      try {
        await backend.show(AppNotification(
          identifier: '$idPrefix$kind-$stamp-$index',
          title: currentL10n().socialArenaTitle,
          body: message,
          channel: NotificationChannel.social,
          thread: '${idPrefix}alerts',
          sound: true,
        ));
      } catch (_) {
        // A notification that can't be shown is skipped; the Arena shows the same news.
      }
    }
  }
}

final arenaNotifierProvider = Provider<ArenaNotifier>((ref) => ArenaNotifier(ref.watch(notificationBackendProvider)));
