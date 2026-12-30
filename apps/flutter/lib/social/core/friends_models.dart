/// The Friends League's data, shaped as the Supabase tables and RPCs return it (iOS `FriendsModels.swift`,
/// `ArenaModels.swift`, `SocialModels.swift`). No Flutter imports.
library;

import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;

import '../../l10n/app_localizations.dart';
import 'friends_json.dart';
import 'league_zone.dart';

/// Where the league's Supabase project lives. Only the Friends build has one: `--dart-define=FRIENDS_SUPABASE_URL=…
/// --dart-define=FRIENDS_SUPABASE_KEY=…` (or `--dart-define-from-file`), never committed.
@immutable
class FriendsConfig {
  const FriendsConfig({required this.baseUrl, required this.key});

  final Uri baseUrl;
  final String key;

  static const _urlDefine = String.fromEnvironment('FRIENDS_SUPABASE_URL');
  static const _keyDefine = String.fromEnvironment('FRIENDS_SUPABASE_KEY');

  static FriendsConfig? fromEnvironment() => parse(_urlDefine, _keyDefine);

  /// The config, or null while the URL or key is empty. A bare host gets `https://`; trailing slashes go.
  static FriendsConfig? parse(String rawUrl, String rawKey) {
    // `https:/$()/host` straight from an xcconfig reads as Xcode expands it.
    final url = rawUrl.replaceAll(r'$()', '').trim();
    final key = rawKey.trim();
    if (url.isEmpty || key.isEmpty || url.startsWith(r'$(')) return null;
    var text = url.contains('://') ? url : 'https://$url';
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return null;
    return FriendsConfig(baseUrl: uri, key: key);
  }

  /// The base URL as text, without a trailing slash.
  String get base => baseUrl.toString();

  @override
  bool operator ==(Object other) => other is FriendsConfig && other.baseUrl == baseUrl && other.key == key;

  @override
  int get hashCode => Object.hash(baseUrl, key);
}

/// The signed-in player: tokens from Supabase's anonymous sign-in.
@immutable
class FriendsSession {
  const FriendsSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String userId;

  Json toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'userID': userId,
      };

  static FriendsSession? fromJson(Object? json) {
    final map = J.object(json);
    if (map == null) return null;
    final access = J.string(map['accessToken']);
    final refresh = J.string(map['refreshToken']);
    final user = J.string(map['userID']);
    final expires = J.integer(map['expiresAt']);
    if (access == null || refresh == null || user == null || expires == null) return null;
    return FriendsSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true),
      userId: user,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FriendsSession &&
      other.accessToken == accessToken &&
      other.refreshToken == refreshToken &&
      other.expiresAt == expiresAt &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(accessToken, refreshToken, expiresAt, userId);
}

@immutable
class FriendsProfile {
  const FriendsProfile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    required this.app,
    this.title,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String app;
  final String? title;

  /// The value of `app` for this build (iOS writes `shiori-ios`; the Flutter app is its successor).
  static const appName = 'yorin-flutter';

  static FriendsProfile? fromJson(Json json) {
    final id = J.string(json['id']);
    final name = J.string(json['display_name']);
    if (id == null || name == null) return null;
    return FriendsProfile(
      id: id,
      displayName: name,
      avatarUrl: J.string(json['avatar_url']),
      app: J.string(json['app']) ?? '',
      title: J.string(json['title']),
    );
  }

  FriendsProfile copyWith({String? displayName, String? avatarUrl, String? app, String? title, bool clearTitle = false}) =>
      FriendsProfile(
        id: id,
        displayName: displayName ?? this.displayName,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        app: app ?? this.app,
        title: clearTitle ? null : title ?? this.title,
      );

  /// A display name as the database accepts it (1…24 characters after trimming), or null.
  static String? validName(String name) {
    final trimmed = name.trim();
    final length = trimmed.runes.length;
    return length >= 1 && length <= 24 ? trimmed : null;
  }

  @override
  bool operator ==(Object other) =>
      other is FriendsProfile &&
      other.id == id &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl &&
      other.app == app &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, displayName, avatarUrl, app, title);
}

/// The Arena's constants.
abstract final class Arena {
  /// The one built-in league everybody joins on registration.
  static const leagueId = '0a12e000-0000-4000-8000-000000000001';

  /// Used only until the league row (which carries the real zone) has loaded.
  static const fallbackZone = 'Europe/Belgrade';
}

@immutable
class FriendsLeague {
  const FriendsLeague({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.timezone,
    this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String inviteCode;
  final String timezone;

  /// Null for the built-in Arena.
  final String? createdBy;
  final DateTime createdAt;

  LeagueZone get zone => LeagueZone.named(timezone);

  static FriendsLeague? fromJson(Json json) {
    final id = J.string(json['id']);
    final created = J.date(json['created_at']);
    if (id == null || created == null) return null;
    return FriendsLeague(
      id: id,
      name: J.string(json['name']) ?? 'Arena',
      inviteCode: J.string(json['invite_code']) ?? '',
      timezone: J.string(json['timezone']) ?? 'UTC',
      createdBy: J.string(json['created_by']),
      createdAt: created,
    );
  }

  @override
  bool operator ==(Object other) => other is FriendsLeague && other.id == id && other.timezone == timezone;

  @override
  int get hashCode => Object.hash(id, timezone);
}

/// A series in a player's top five for a period.
@immutable
class TopSeries {
  const TopSeries({required this.key, required this.title, this.cover, this.chapters = 0, this.seconds = 0});

  final String key;
  final String title;
  final String? cover;
  final int chapters;
  final int seconds;

  static TopSeries? fromJson(Json json) {
    final key = J.string(json['key']);
    if (key == null) return null;
    return TopSeries(
      key: key,
      title: J.string(json['title']) ?? '',
      cover: J.string(json['cover']),
      chapters: J.integer(json['chapters']) ?? 0,
      seconds: J.integer(json['seconds']) ?? 0,
    );
  }

  Json toJson() => {'key': key, 'title': title, 'cover': cover, 'chapters': chapters, 'seconds': seconds};

  @override
  bool operator ==(Object other) =>
      other is TopSeries &&
      other.key == key &&
      other.title == title &&
      other.cover == cover &&
      other.chapters == chapters &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(key, title, cover, chapters, seconds);
}

/// One player's totals for a period (`league_board`).
@immutable
class BoardEntry {
  const BoardEntry({
    required this.userId,
    required this.displayName,
    this.avatarUrl,
    this.title,
    this.app,
    this.chapters = 0,
    this.seconds = 0,
    this.series = 0,
    this.genres = const {},
    this.topSeries = const [],
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;
  final String? title;
  final String? app;
  final int chapters;
  final int seconds;
  final int series;
  final Map<String, int> genres;
  final List<TopSeries> topSeries;

  static BoardEntry? fromJson(Json json) {
    final id = J.string(json['user_id']);
    if (id == null) return null;
    return BoardEntry(
      userId: id,
      displayName: J.string(json['display_name']) ?? 'Player',
      avatarUrl: J.string(json['avatar_url']),
      title: J.string(json['title']),
      app: J.string(json['app']),
      chapters: J.integer(json['chapters']) ?? 0,
      seconds: J.integer(json['seconds']) ?? 0,
      series: J.integer(json['series']) ?? 0,
      genres: J.counts(json['genres']),
      topSeries: J.rows(json['top_series'], TopSeries.fromJson),
    );
  }

  Json toJson() => {
        'user_id': userId,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'title': title,
        'app': app,
        'chapters': chapters,
        'seconds': seconds,
        'series': series,
        'genres': genres,
        'top_series': [for (final s in topSeries) s.toJson()],
      };

  @override
  bool operator ==(Object other) =>
      other is BoardEntry &&
      other.userId == userId &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl &&
      other.title == title &&
      other.chapters == chapters &&
      other.seconds == seconds &&
      other.series == series &&
      mapEquals(other.genres, genres) &&
      listEquals(other.topSeries, topSeries);

  @override
  int get hashCode => Object.hash(userId, displayName, chapters, seconds, series);
}

/// One player's reading on one day of the league's time zone (`league_daily`).
@immutable
class DailyRow {
  const DailyRow({required this.userId, required this.day, this.chapters = 0, this.seconds = 0});

  final String userId;

  /// `yyyy-MM-dd` in the league's time zone.
  final String day;
  final int chapters;
  final int seconds;

  static DailyRow? fromJson(Json json) {
    final id = J.string(json['user_id']);
    final day = J.string(json['day']);
    if (id == null || day == null) return null;
    return DailyRow(
      userId: id,
      day: day.length > 10 ? day.substring(0, 10) : day,
      chapters: J.integer(json['chapters']) ?? 0,
      seconds: J.integer(json['seconds']) ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DailyRow &&
      other.userId == userId &&
      other.day == day &&
      other.chapters == chapters &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(userId, day, chapters, seconds);
}

/// Chapters a player read in one hour of the day (`league_hours`).
@immutable
class HourRow {
  const HourRow({required this.userId, required this.hour, this.chapters = 0});

  final String userId;
  final int hour;
  final int chapters;

  static HourRow? fromJson(Json json) {
    final id = J.string(json['user_id']);
    final hour = J.integer(json['hour']);
    if (id == null || hour == null) return null;
    return HourRow(userId: id, hour: hour, chapters: J.integer(json['chapters']) ?? 0);
  }

  @override
  bool operator ==(Object other) =>
      other is HourRow && other.userId == userId && other.hour == hour && other.chapters == chapters;

  @override
  int get hashCode => Object.hash(userId, hour, chapters);
}

/// A recent read, for the activity feed (`league_feed`, `player_feed`).
@immutable
class FeedRow {
  const FeedRow({
    required this.userId,
    required this.readAt,
    required this.seriesTitle,
    this.coverUrl,
    this.chapterName,
    this.chapterNumber,
    this.sourceName,
    this.seriesKey,
    this.durationS,
    this.clientId,
  });

  final String userId;
  final DateTime readAt;
  final String seriesTitle;
  final String? coverUrl;
  final String? chapterName;
  final double? chapterNumber;
  final String? sourceName;

  /// Since v4; older servers leave it out.
  final String? seriesKey;

  /// Only `player_feed` (v5) returns it.
  final int? durationS;

  /// Since v6 (reactions and comments are keyed by it).
  final String? clientId;

  /// Null on servers before v6, which don't send `client_id`.
  ReadRef? get ref => clientId == null ? null : ReadRef(owner: userId, clientId: clientId!);

  static FeedRow? fromJson(Json json) {
    final id = J.string(json['user_id']);
    final at = J.date(json['read_at']);
    if (id == null || at == null) return null;
    return FeedRow(
      userId: id,
      readAt: at,
      seriesTitle: J.string(json['series_title']) ?? '',
      coverUrl: J.string(json['cover_url']),
      chapterName: J.string(json['chapter_name']),
      chapterNumber: J.number(json['chapter_number']),
      sourceName: J.string(json['source_name']),
      seriesKey: J.string(json['series_key']),
      durationS: J.integer(json['duration_s']),
      clientId: J.string(json['client_id']),
    );
  }

  /// "Ch. 40", else the chapter's name.
  String chapterText(L10n l10n) {
    final number = chapterNumber;
    if (number != null && number >= 0) return l10n.socialChapterShort(formatNumber(number));
    return chapterName ?? '';
  }

  @override
  bool operator ==(Object other) =>
      other is FeedRow &&
      other.userId == userId &&
      other.readAt == readAt &&
      other.seriesTitle == seriesTitle &&
      other.chapterName == chapterName &&
      other.chapterNumber == chapterNumber &&
      other.clientId == clientId;

  @override
  int get hashCode => Object.hash(userId, readAt, seriesTitle, chapterName, chapterNumber, clientId);
}

/// One uploaded chapter read (`reads`).
@immutable
class ReadRow {
  const ReadRow({
    required this.clientId,
    required this.readAt,
    required this.seriesKey,
    required this.seriesTitle,
    this.coverUrl,
    this.sourceName,
    this.chapterName,
    this.chapterNumber,
    this.genres = const [],
    this.durationS = 0,
  });

  final String clientId;
  final DateTime readAt;
  final String seriesKey;
  final String seriesTitle;
  final String? coverUrl;
  final String? sourceName;
  final String? chapterName;
  final double? chapterNumber;
  final List<String> genres;
  final int durationS;

  ReadRow withCover(String? cover) => ReadRow(
        clientId: clientId,
        readAt: readAt,
        seriesKey: seriesKey,
        seriesTitle: seriesTitle,
        coverUrl: cover,
        sourceName: sourceName,
        chapterName: chapterName,
        chapterNumber: chapterNumber,
        genres: genres,
        durationS: durationS,
      );

  /// The upload object (the client adds `user_id`).
  Json toJson() => {
        'client_id': clientId,
        'read_at': FriendsJson.formatDate(readAt),
        'series_key': seriesKey,
        'series_title': seriesTitle,
        'cover_url': coverUrl,
        'source_name': sourceName,
        'chapter_name': chapterName,
        'chapter_number': chapterNumber,
        'genres': genres,
        'duration_s': durationS,
      };

  @override
  bool operator ==(Object other) =>
      other is ReadRow &&
      other.clientId == clientId &&
      other.readAt == readAt &&
      other.seriesKey == seriesKey &&
      other.seriesTitle == seriesTitle &&
      other.coverUrl == coverUrl &&
      other.sourceName == sourceName &&
      other.chapterName == chapterName &&
      other.chapterNumber == chapterNumber &&
      listEquals(other.genres, genres) &&
      other.durationS == durationS;

  @override
  int get hashCode => Object.hash(clientId, readAt, seriesKey, coverUrl, durationS);
}

/// A player's membership (`league_members`): when they joined, which is when they started at 0.
@immutable
class MemberRow {
  const MemberRow({required this.userId, required this.joinedAt});

  final String userId;
  final DateTime joinedAt;

  static MemberRow? fromJson(Json json) {
    final id = J.string(json['user_id']);
    final joined = J.date(json['joined_at']);
    if (id == null || joined == null) return null;
    return MemberRow(userId: id, joinedAt: joined);
  }

  @override
  bool operator ==(Object other) => other is MemberRow && other.userId == userId && other.joinedAt == joinedAt;

  @override
  int get hashCode => Object.hash(userId, joinedAt);
}

enum ChallengeMetric {
  chapters('chapters'),
  minutes('minutes'),
  series('series'),
  genre('genre'),
  night('night'),
  early('early'),
  weekend('weekend'),
  bestDay('best_day'),
  streak('streak'),
  unknown('unknown');

  const ChallengeMetric(this.raw);
  final String raw;

  static ChallengeMetric parse(String? raw) => values.firstWhere((m) => m.raw == raw, orElse: () => unknown);

  /// What one point of the score is, for "12 chapters" and friends.
  String unit(double value) {
    final one = value == 1;
    return switch (this) {
      minutes => 'min',
      series => 'series',
      streak => one ? 'day' : 'days',
      _ => one ? 'chapter' : 'chapters',
    };
  }

  /// The SF Symbol name on iOS (the UI maps it).
  String get symbol => switch (this) {
        chapters || unknown => 'book.fill',
        minutes => 'timer',
        series => 'square.stack.3d.up.fill',
        genre => 'theatermasks.fill',
        night => 'moon.stars.fill',
        early => 'sunrise.fill',
        weekend => 'calendar',
        bestDay => 'flame.fill',
        streak => 'bolt.fill',
      };
}

enum ChallengeStatus { upcoming, active, ended }

/// A scheduled challenge (`challenges`).
@immutable
class Challenge {
  const Challenge({
    required this.id,
    required this.title,
    this.emoji = '🏆',
    this.description = '',
    this.metric = ChallengeMetric.chapters,
    this.genre,
    required this.startsAt,
    required this.endsAt,
  });

  final int id;
  final String title;
  final String emoji;
  final String description;
  final ChallengeMetric metric;
  final String? genre;
  final DateTime startsAt;
  final DateTime endsAt;

  static Challenge? fromJson(Json json) {
    final id = J.integer(json['id']);
    final starts = J.date(json['starts_at']);
    final ends = J.date(json['ends_at']);
    if (id == null || starts == null || ends == null) return null;
    return Challenge(
      id: id,
      title: J.string(json['title']) ?? 'Challenge',
      emoji: J.string(json['emoji']) ?? '🏆',
      description: J.string(json['description']) ?? '',
      metric: ChallengeMetric.parse(J.string(json['metric'])),
      genre: J.string(json['genre']),
      startsAt: starts,
      endsAt: ends,
    );
  }

  /// Active: starts_at ≤ now < ends_at.
  ChallengeStatus status(DateTime now) {
    if (now.isBefore(startsAt)) return ChallengeStatus.upcoming;
    return now.isBefore(endsAt) ? ChallengeStatus.active : ChallengeStatus.ended;
  }

  /// "12 chapters", "34.5 min".
  String format(double score) => '${formatNumber(score)} ${metric.unit(score)}';

  @override
  bool operator ==(Object other) => other is Challenge && other.id == id && other.endsAt == endsAt;

  @override
  int get hashCode => Object.hash(id, endsAt);
}

/// One player's score in a challenge (`challenge_board`). Higher wins.
@immutable
class ChallengeScore {
  const ChallengeScore({required this.userId, required this.score});

  final String userId;
  final double score;

  /// Postgres `numeric` arrives as a number, or as a string from some PostgREST setups.
  static ChallengeScore? fromJson(Json json) {
    final id = J.string(json['user_id']);
    if (id == null) return null;
    return ChallengeScore(userId: id, score: J.number(json['score']) ?? 0);
  }

  Json toJson() => {'user_id': userId, 'score': score};

  @override
  bool operator ==(Object other) => other is ChallengeScore && other.userId == userId && other.score == score;

  @override
  int get hashCode => Object.hash(userId, score);
}

// v6: reactions, comments, races and bets.

/// A read as reactions and comments address it: its owner and client ID.
@immutable
class ReadRef {
  const ReadRef({required this.owner, required this.clientId});

  final String owner;
  final String clientId;

  String get id => '$owner|$clientId';

  @override
  bool operator ==(Object other) => other is ReadRef && other.owner == owner && other.clientId == clientId;

  @override
  int get hashCode => Object.hash(owner, clientId);
}

/// The five reactions, in display order.
const feedEmoji = ['🔥', '😂', '😭', '😍', '👀'];

/// The read an alert row is about (PostgREST embeds it from the `reads` foreign key).
@immutable
class EmbeddedRead {
  const EmbeddedRead({required this.seriesTitle, this.chapterNumber, this.chapterName});

  final String seriesTitle;
  final double? chapterNumber;
  final String? chapterName;

  static EmbeddedRead? fromJson(Object? value) {
    final json = J.object(value);
    if (json == null) return null;
    return EmbeddedRead(
      seriesTitle: J.string(json['series_title']) ?? '',
      chapterNumber: J.number(json['chapter_number']),
      chapterName: J.string(json['chapter_name']),
    );
  }

  /// "One Piece Ch. 40", else the chapter's name, else just the title.
  String label(L10n l10n) {
    final number = chapterNumber;
    if (number != null && number >= 0) return '$seriesTitle ${l10n.socialChapterShort(formatNumber(number))}';
    final name = chapterName;
    if (name != null && name.isNotEmpty) return '$seriesTitle · $name';
    return seriesTitle;
  }
}

/// One player's reaction to a read (`feed_reactions`).
@immutable
class FeedReaction {
  const FeedReaction({
    required this.ownerId,
    required this.clientId,
    required this.reactorId,
    required this.emoji,
    required this.createdAt,
    this.read,
    this.createdAtText,
  });

  final String ownerId;
  final String clientId;
  final String reactorId;
  final String emoji;
  final DateTime createdAt;
  final EmbeddedRead? read;

  /// `created_at` exactly as the server wrote it (alerts only).
  final String? createdAtText;

  ReadRef get ref => ReadRef(owner: ownerId, clientId: clientId);

  static FeedReaction? fromJson(Json json) {
    final owner = J.string(json['owner_id']);
    final client = J.string(json['client_id']);
    final reactor = J.string(json['reactor_id']);
    final emoji = J.string(json['emoji']);
    final at = J.date(json['created_at']);
    if (owner == null || client == null || reactor == null || emoji == null || at == null) return null;
    return FeedReaction(
      ownerId: owner,
      clientId: client,
      reactorId: reactor,
      emoji: emoji,
      createdAt: at,
      read: EmbeddedRead.fromJson(json['reads']),
      createdAtText: J.string(json['created_at']),
    );
  }
}

/// A comment on a read (`feed_comments`).
@immutable
class FeedComment {
  const FeedComment({
    required this.id,
    required this.ownerId,
    required this.clientId,
    required this.authorId,
    required this.body,
    required this.createdAt,
    this.read,
    this.createdAtText,
  });

  final String id;
  final String ownerId;
  final String clientId;
  final String authorId;
  final String body;
  final DateTime createdAt;
  final EmbeddedRead? read;
  final String? createdAtText;

  ReadRef get ref => ReadRef(owner: ownerId, clientId: clientId);

  static const maxLength = 200;

  /// Trimmed, 1–200 characters, else null.
  static String? validBody(String text) {
    final trimmed = text.trim();
    final length = trimmed.runes.length;
    return length >= 1 && length <= maxLength ? trimmed : null;
  }

  static FeedComment? fromJson(Json json) {
    final id = J.string(json['id']) ?? J.integer(json['id'])?.toString();
    final owner = J.string(json['owner_id']);
    final client = J.string(json['client_id']);
    final author = J.string(json['author_id']);
    final at = J.date(json['created_at']);
    if (id == null || owner == null || client == null || author == null || at == null) return null;
    return FeedComment(
      id: id,
      ownerId: owner,
      clientId: client,
      authorId: author,
      body: J.string(json['body']) ?? '',
      createdAt: at,
      read: EmbeddedRead.fromJson(json['reads']),
      createdAtText: J.string(json['created_at']),
    );
  }
}

/// One player's latest read in a series that two or more players read (`arena_races`).
@immutable
class RaceRow {
  const RaceRow({
    required this.seriesKey,
    required this.userId,
    required this.seriesTitle,
    this.coverUrl,
    this.chapterNumber,
    this.chapterName,
    required this.lastReadAt,
    this.chapters = 0,
  });

  final String seriesKey;
  final String userId;
  final String seriesTitle;
  final String? coverUrl;
  final double? chapterNumber;
  final String? chapterName;
  final DateTime lastReadAt;
  final int chapters;

  static RaceRow? fromJson(Json json) {
    final key = J.string(json['series_key']);
    final user = J.string(json['user_id']);
    final last = J.date(json['last_read_at']);
    if (key == null || user == null || last == null) return null;
    return RaceRow(
      seriesKey: key,
      userId: user,
      seriesTitle: J.string(json['series_title']) ?? '',
      coverUrl: J.string(json['cover_url']),
      chapterNumber: J.number(json['chapter_number']),
      chapterName: J.string(json['chapter_name']),
      lastReadAt: last,
      chapters: J.integer(json['chapters']) ?? 0,
    );
  }
}

/// A stake on winning a weekly challenge (`bets`).
@immutable
class Bet {
  const Bet({required this.userId, required this.challengeId, required this.stake, required this.createdAt});

  final String userId;
  final int challengeId;
  final int stake;
  final DateTime createdAt;

  static Bet? fromJson(Json json) {
    final user = J.string(json['user_id']);
    final challenge = J.integer(json['challenge_id']);
    final stake = J.integer(json['stake']);
    final at = J.date(json['created_at']);
    if (user == null || challenge == null || stake == null || at == null) return null;
    return Bet(userId: user, challengeId: challenge, stake: stake, createdAt: at);
  }

  @override
  bool operator ==(Object other) =>
      other is Bet && other.userId == userId && other.challengeId == challengeId && other.stake == stake;

  @override
  int get hashCode => Object.hash(userId, challengeId, stake);
}

/// Number formatting shared by the v6 copy.
abstract final class ArenaFormat {
  /// "40", "40.5".
  static String number(double value) => formatNumber(value);

  /// "1 chapter", "3 chapters", "2.5 chapters".
  static String chapters(L10n l10n, double value) => l10n.socialChapterCountDecimal(value, number(value));
}

/// One of my reads as the server has it.
@immutable
class ServerRead {
  const ServerRead({required this.clientId, this.readAt});

  final String clientId;
  final DateTime? readAt;

  static ServerRead? fromJson(Json json) {
    final id = J.string(json['client_id']);
    if (id == null) return null;
    return ServerRead(clientId: id, readAt: J.date(json['read_at']));
  }
}
