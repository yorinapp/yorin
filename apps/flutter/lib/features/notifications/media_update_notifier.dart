/// New-episode notifications, ported from iOS `MediaUpdateNotifier`: a summary, plus one per title when there are few
/// enough to read them all.
library;

import '../media_show/media_target.dart' show MediaTimeText;
import '../recents/library_update/update_notifications.dart' show UpdateNotificationText;
import 'notification_backend.dart';
import '../../l10n/l10n.dart';

class UpdatedEpisode {
  const UpdatedEpisode({required this.id, required this.name, required this.number});
  final int id;
  final String name;

  /// Below 0 when the name has no recognisable number.
  final double number;
}

/// A show or anime that got new episodes in an update.
class UpdatedMedia {
  const UpdatedMedia({required this.mediaId, required this.title, required this.episodes});
  final int mediaId;
  final String title;

  /// Newest first.
  final List<UpdatedEpisode> episodes;

  UpdatedMedia withTitle(String title) => UpdatedMedia(mediaId: mediaId, title: title, episodes: episodes);
}

abstract final class MediaUpdateNotificationText {
  /// "E13", "E12.5", or the name when the episode has no number.
  static String episodeLabel(UpdatedEpisode episode) =>
      episode.number < 0 ? episode.name : MediaTimeText.episodeLabel(number: episode.number);

  /// "E13", or "E13 · and 1 more" for the newest of several.
  static String body(UpdatedMedia media, [L10n? l10n]) {
    if (media.episodes.isEmpty) return '';
    final more = media.episodes.length - 1;
    final newest = episodeLabel(media.episodes.first);
    return more > 0 ? (l10n ?? currentL10n()).settingsNotifyEpisodeAndMore(newest, more) : newest;
  }

  /// "3 new episodes" with up to five titles, null when nothing is new.
  static ({String title, String body})? summary(List<UpdatedMedia> updated, [L10n? l10n]) {
    final withEpisodes = [for (final m in updated) if (m.episodes.isNotEmpty) m];
    if (withEpisodes.isEmpty) return null;
    final s = l10n ?? currentL10n();
    final total = withEpisodes.fold(0, (sum, m) => sum + m.episodes.length);
    final title = s.settingsNotifyNewEpisodes(total);
    final names = withEpisodes.take(5).map((m) => '${m.title} (${m.episodes.length})').join(', ');
    final more = withEpisodes.length - 5;
    return (title: title, body: more > 0 ? s.settingsNotifyNamesAndMore(names, more) : names);
  }
}

class MediaUpdateNotifier {
  MediaUpdateNotifier({required this.backend, this.displayTitle});

  final NotificationBackend backend;

  /// Maps a title to the one the user reads it by (iOS `TitleAliases.display`).
  final String Function(String title)? displayTitle;

  Future<void> post(List<UpdatedMedia> updated) async {
    final media = [
      for (final m in updated)
        if (m.episodes.isNotEmpty) displayTitle == null ? m : m.withTitle(displayTitle!(m.title)),
    ];
    final summary = MediaUpdateNotificationText.summary(media);
    if (summary == null) return;
    await backend.show(AppNotification(
      identifier: 'media-update',
      title: summary.title,
      body: summary.body,
      channel: NotificationChannel.mediaUpdates,
      thread: 'media-update',
    ));
    if (media.length > UpdateNotificationText.perSeriesLimit) return;
    for (final m in media) {
      await backend.show(AppNotification(
        identifier: 'media-update-${m.mediaId}-${m.episodes.first.id}',
        title: m.title,
        body: MediaUpdateNotificationText.body(m),
        channel: NotificationChannel.mediaUpdates,
        thread: 'media-update-${m.mediaId}',
      ));
    }
  }
}
