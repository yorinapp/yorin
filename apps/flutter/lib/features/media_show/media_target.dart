/// What a media title page opens, and the formatting helpers its screens share (ports of `Media/MediaTarget.swift`,
/// `MediaCountdown` and `MediaTimeText`).
library;

import '../../data/db/media_records.dart';
import '../../l10n/l10n.dart';

/// One title in one source: what `MediaDetailScreen` needs to open (route `extra`).
class MediaTarget {
  const MediaTarget({
    required this.sourceId,
    required this.url,
    required this.title,
    this.coverUrl,
    this.kind = MediaKind.anime,
    this.anilistId,
  });

  final int sourceId;
  final String url;
  final String title;
  final String? coverUrl;
  final MediaKind kind;

  /// Set when the page opens from the AniList catalog without a source (the info page's Watch flow).
  final int? anilistId;

  @override
  bool operator ==(Object other) =>
      other is MediaTarget && other.sourceId == sourceId && other.url == url && other.kind == kind;

  @override
  int get hashCode => Object.hash(sourceId, url, kind);
}

abstract final class MediaTimeText {
  /// "5", "5.5".
  static String number(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : value.toString();

  /// "E5", "S2 E5", "Special".
  static String episodeLabel({required double number, double? season}) {
    final n = MediaTimeText.number(number);
    if (season != null && season > 0) return 'S${MediaTimeText.number(season)} E$n';
    return 'E$n';
  }

  /// "1h 25m", "45m".
  static String hoursAndMinutes(int minutes, [L10n? l10n]) {
    final t = l10n ?? currentL10n();
    if (minutes < 60) return t.mediaDurationMinutes(minutes);
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? t.mediaDurationHours(h) : t.mediaDurationHoursMinutes(h, '$m');
  }

  /// "12:34", "1:02:03".
  static String clock(int milliseconds) {
    final total = milliseconds ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }
}

abstract final class MediaCountdown {
  static String text({required int episode, required DateTime airingAt, DateTime? now, L10n? l10n}) =>
      (l10n ?? currentL10n()).mediaCountdownEpisode(episode, left(airingAt.difference(now ?? DateTime.now()).inSeconds, l10n));

  /// "12m", "1h 05m" for a remaining time in milliseconds.
  static String leftText(int ms, [L10n? l10n]) {
    final t = l10n ?? currentL10n();
    final minutes = (ms / 60000).ceil();
    if (minutes >= 60) return t.mediaDurationHoursMinutes(minutes ~/ 60, (minutes % 60).toString().padLeft(2, '0'));
    return t.mediaDurationMinutes(minutes < 1 ? 1 : minutes);
  }

  static String left(int seconds, [L10n? l10n]) {
    final t = l10n ?? currentL10n();
    if (seconds <= 0) return t.mediaCountdownAiringNow;
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (days > 0) return hours > 0 ? t.mediaCountdownInDaysHours(days, hours) : t.mediaCountdownInDays(days);
    if (hours > 0) return minutes > 0 ? t.mediaCountdownInHoursMinutes(hours, minutes) : t.mediaCountdownInHours(hours);
    return t.mediaCountdownInMinutes(minutes < 1 ? 1 : minutes);
  }
}
