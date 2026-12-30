/// Library stats shared on a profile, a player's activity days and the shared cover thumbnails' paths (iOS
/// `ArenaLibraryStats.swift`, `FriendsCovers.swift`). Text comes from [L10n], passed in.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../l10n/app_localizations.dart';
import 'friends_json.dart';
import 'friends_models.dart';
import 'league_math.dart';
import 'league_zone.dart';

class NamedCount {
  const NamedCount(this.name, this.count);
  final String name;
  final int count;

  Json toJson() => {'name': name, 'count': count};
}

/// The `profile_stats.stats` JSON: every key always written; reading tolerates missing keys.
class LibraryStatsPayload {
  const LibraryStatsPayload({
    this.libraryCount = 0,
    this.completedCount = 0,
    this.startedCount = 0,
    this.localCount = 0,
    this.chaptersTotal = 0,
    this.chaptersRead = 0,
    this.chaptersDownloaded = 0,
    this.readSeconds = 0,
    this.trackedCount = 0,
    this.meanScore,
    this.trackersUsed = 0,
    this.topGenres = const [],
    this.topSources = const [],
    this.app = '',
    this.appVersion = '',
    this.timezone = '',
  });

  final int libraryCount;
  final int completedCount;
  final int startedCount;
  final int localCount;
  final int chaptersTotal;
  final int chaptersRead;
  final int chaptersDownloaded;
  final int readSeconds;
  final int trackedCount;

  /// 0…10, one decimal; null when nothing is scored.
  final double? meanScore;
  final int trackersUsed;
  final List<NamedCount> topGenres;
  final List<NamedCount> topSources;
  final String app;
  final String appVersion;

  /// The device's IANA time zone.
  final String timezone;

  static const topCount = 5;

  Json toJson() => {
        'library_count': libraryCount,
        'completed_count': completedCount,
        'started_count': startedCount,
        'local_count': localCount,
        'chapters_total': chaptersTotal,
        'chapters_read': chaptersRead,
        'chapters_downloaded': chaptersDownloaded,
        'read_seconds': readSeconds,
        'tracked_count': trackedCount,
        'mean_score': meanScore,
        'trackers_used': trackersUsed,
        'top_genres': [for (final g in topGenres) g.toJson()],
        'top_sources': [for (final s in topSources) s.toJson()],
        'app': app,
        'app_version': appVersion,
        'timezone': timezone,
      };

  static LibraryStatsPayload fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    int i(String key) => J.integer(json[key]) ?? 0;
    List<NamedCount> named(String key) => J.rows(json[key], (row) {
          final name = J.string(row['name']);
          return name == null ? null : NamedCount(name, J.integer(row['count']) ?? 0);
        });
    return LibraryStatsPayload(
      libraryCount: i('library_count'),
      completedCount: i('completed_count'),
      startedCount: i('started_count'),
      localCount: i('local_count'),
      chaptersTotal: i('chapters_total'),
      chaptersRead: i('chapters_read'),
      chaptersDownloaded: i('chapters_downloaded'),
      readSeconds: i('read_seconds'),
      trackedCount: i('tracked_count'),
      meanScore: J.number(json['mean_score']),
      trackersUsed: i('trackers_used'),
      topGenres: named('top_genres'),
      topSources: named('top_sources'),
      app: J.string(json['app']) ?? '',
      appVersion: J.string(json['app_version']) ?? '',
      timezone: J.string(json['timezone']) ?? '',
    );
  }

  /// The largest counts first, ties by name, at most five.
  static List<NamedCount> top(Map<String, int> counts) {
    final list = [for (final e in counts.entries) NamedCount(e.key, e.value)]
      ..sort((a, b) => a.count != b.count ? b.count.compareTo(a.count) : a.name.compareTo(b.name));
    return list.take(topCount).toList();
  }
}

/// A `profile_stats` row.
class ProfileStatsRow {
  const ProfileStatsRow({required this.userId, required this.stats, this.updatedAt});
  final String userId;
  final LibraryStatsPayload stats;
  final DateTime? updatedAt;

  static ProfileStatsRow? fromJson(Json json) {
    final id = J.string(json['user_id']);
    if (id == null) return null;
    return ProfileStatsRow(userId: id, stats: LibraryStatsPayload.fromJson(json['stats']), updatedAt: J.date(json['updated_at']));
  }
}

/// One day of a player's activity in the Arena time zone.
class ActivityDay {
  ActivityDay(this.id, this.date, this.rows);

  /// `yyyy-MM-dd` in the Arena time zone.
  final String id;
  final DateTime date;
  final List<FeedRow> rows;

  int get chapters => rows.length;
  int get seconds => rows.fold(0, (s, r) => s + (r.durationS ?? 0));

  static List<ActivityDay> group(List<FeedRow> rows, LeagueZone zone) {
    final days = <ActivityDay>[];
    for (final row in [...rows]..sort((a, b) => b.readAt.compareTo(a.readAt))) {
      final key = LeagueCalendar.dayKey(row.readAt, zone);
      if (days.isNotEmpty && days.last.id == key) {
        days.last.rows.add(row);
      } else {
        days.add(ActivityDay(key, row.readAt, [row]));
      }
    }
    return days;
  }

  /// "Today", "Yesterday", else "Tuesday, 10 Nov".
  String label(L10n l10n, DateTime now, LeagueZone zone) {
    final today = zone.date(now);
    if (id == today.key) return l10n.socialDayToday;
    if (id == today.addDays(-1).key) return l10n.socialDayYesterday;
    final local = zone.date(date);
    return l10n.socialDayDate('d${local.weekday}', local.day, 'm${local.month}');
  }

  /// "Today · 12 chapters · 48 min".
  String header(L10n l10n, DateTime now, LeagueZone zone) =>
      '${label(l10n, now, zone)} · ${LeagueFormat.chapters(l10n, chapters)} · ${minutes(l10n, seconds)}';

  /// "48 min", "1 h 12 min".
  static String minutes(L10n l10n, int seconds) {
    final m = math.max(seconds, 0) ~/ 60;
    return m >= 60 ? l10n.socialHoursMinutes(m ~/ 60, m % 60) : l10n.socialMinutes(m);
  }
}

/// Paths, URLs and display order of the `covers` bucket.
abstract final class FriendsCoverPath {
  static const bucket = 'covers';
  static const maxWidth = 300;
  static const quality = 70;

  static bool isValidKey(String key) => RegExp(r'^[0-9a-f]{32}$').hasMatch(key);

  static String objectPath(String key) => '$bucket/$key.jpg';

  static String publicUrl(String base, String key, {String? version}) {
    final url = '$base/storage/v1/object/public/${objectPath(key)}';
    return version == null ? url : '$url?v=$version';
  }

  /// First 8 hex characters of the SHA-256 of the JPEG.
  static String version(List<int> jpeg) => FriendsHash.hex(jpeg).substring(0, 8);

  static bool isStorageUrl(String url) => url.contains('/storage/v1/object/public/$bucket/');

  /// What to try, in order: the shared thumbnail, then the original URL. Empty means the placeholder.
  static List<String> candidates({String? key, String? coverUrl, String? base}) {
    final urls = <String>[];
    if (coverUrl != null && isStorageUrl(coverUrl)) {
      urls.add(coverUrl);
    } else if (key != null && isValidKey(key) && base != null) {
      urls.add(publicUrl(base, key));
    }
    if (coverUrl != null && coverUrl.isNotEmpty && !urls.contains(coverUrl)) urls.add(coverUrl);
    return urls;
  }

  /// The title's initials for the placeholder.
  static String initials(String title) => title
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
      .join();

  /// A stable hue (0…1) for the placeholder gradient.
  static double hue(String title) {
    final hex = FriendsHash.hex(utf8.encode(title));
    final value = int.parse(hex.substring(0, 4), radix: 16);
    return (value % 360) / 360;
  }

}

/// What this device uploaded: per series key, the cover it was made from and its public URL.
class CoverUploadState {
  CoverUploadState([Map<String, ({String fingerprint, String url})>? entries]) : entries = entries ?? {};

  final Map<String, ({String fingerprint, String url})> entries;

  bool needsUpload(String key, String fingerprint) => entries[key]?.fingerprint != fingerprint;

  String? url(String key) => entries[key]?.url;

  Json toJson() => {
        'entries': {
          for (final e in entries.entries) e.key: {'fingerprint': e.value.fingerprint, 'url': e.value.url},
        },
      };

  static CoverUploadState fromJson(Object? value) {
    final json = J.object(J.object(value)?['entries']) ?? const {};
    return CoverUploadState({
      for (final e in json.entries)
        if (J.object(e.value) case final Json v)
          if (J.string(v['fingerprint']) case final String f)
            if (J.string(v['url']) case final String u) e.key: (fingerprint: f, url: u),
    });
  }
}

/// A series whose cover may need publishing: its key, the cover the app shows and its headers.
class CoverCandidate {
  const CoverCandidate({required this.key, required this.localUrl, this.headers = const {}});
  final String key;
  final String localUrl;
  final Map<String, String> headers;
}
