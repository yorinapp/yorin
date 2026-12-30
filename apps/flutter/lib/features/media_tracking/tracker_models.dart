/// The media trackers and the shapes shared by every tracker client (port of `AnimeTrackModels.swift`,
/// `TrackerID` and `TrackerMedia`). No Flutter imports.
library;

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import '../../l10n/l10n.dart';

/// The media trackers, with the ids stored in `media_track.tracker_id` and backups (J2K's / Android's).
enum MediaTracker {
  myAnimeList(1, 'MyAnimeList', 'MAL', 0xFF2E52A2),
  aniList(2, 'AniList', 'AL', 0xFF121923),
  kitsu(3, 'Kitsu', 'KT', 0xFF332532),
  simkl(101, 'Simkl', 'SK', 0xFF1C1C1E),
  trakt(7701, 'Trakt', 'TR', 0xFFED1C24);

  const MediaTracker(this.id, this.title, this.shortName, this.logoColor);

  final int id;
  final String title;

  /// The chip's short name.
  final String shortName;

  /// The tile behind the logo (ARGB).
  final int logoColor;

  /// The trackers with anime lists, in the order chips and badges use.
  static const animeTrackers = [aniList, myAnimeList, kitsu];

  /// The Movies & TV trackers.
  static const tvTrackers = [trakt, simkl];

  static MediaTracker? fromId(int id) {
    for (final tracker in values) {
      if (tracker.id == id) return tracker;
    }
    return null;
  }

  bool get isTv => this == trakt || this == simkl;

  /// The poster dot's letter.
  String get initial => title.substring(0, 1);

  /// The logo tile's text ("TR" for Trakt, else the first letter).
  String get logoInitials => this == trakt ? 'TR' : initial;

  /// The provider key in `media_external_id`.
  String get externalIdKey => switch (this) {
        aniList => 'anilist',
        myAnimeList => 'mal',
        kitsu => 'kitsu',
        trakt => 'trakt',
        simkl => 'simkl',
      };
}

/// Anime list statuses, one set for every tracker, stored as is in `media_track.status` (Watching 1, Completed 2,
/// On hold 3, Dropped 4, Plan to watch 5, Rewatching 6, as Android).
enum AnimeStatus {
  watching(1),
  completed(2),
  onHold(3),
  dropped(4),
  planToWatch(5),
  rewatching(6);

  const AnimeStatus(this.value);
  final int value;

  static const ordered = [watching, planToWatch, completed, rewatching, onHold, dropped];

  static AnimeStatus fromStored(int stored) =>
      values.firstWhere((s) => s.value == stored, orElse: () => watching);

  String title(MediaTracker tracker, [L10n? l10n]) => switch (this) {
        watching => (l10n ?? currentL10n()).mediaStatusWatching,
        completed => (l10n ?? currentL10n()).mediaStatusCompleted,
        onHold => tracker == MediaTracker.aniList ? (l10n ?? currentL10n()).mediaStatusPaused : (l10n ?? currentL10n()).mediaStatusOnHold,
        dropped => (l10n ?? currentL10n()).mediaStatusDropped,
        planToWatch => (l10n ?? currentL10n()).mediaStatusPlanToWatch,
        rewatching => (l10n ?? currentL10n()).mediaStatusRewatching,
      };

  String get aniListName => switch (this) {
        watching => 'CURRENT',
        completed => 'COMPLETED',
        onHold => 'PAUSED',
        dropped => 'DROPPED',
        planToWatch => 'PLANNING',
        rewatching => 'REPEATING',
      };

  static AnimeStatus fromAniList(String name) =>
      values.firstWhere((s) => s.aniListName == name, orElse: () => watching);

  /// MAL has no rewatching status: it is watching with `is_rewatching` set.
  String get malName => switch (this) {
        watching || rewatching => 'watching',
        completed => 'completed',
        onHold => 'on_hold',
        dropped => 'dropped',
        planToWatch => 'plan_to_watch',
      };

  static AnimeStatus fromMal(String name, {required bool rewatching}) {
    if (rewatching) return AnimeStatus.rewatching;
    return values.firstWhere((s) => s.malName == name && s != AnimeStatus.rewatching, orElse: () => watching);
  }

  /// Kitsu has no rewatching status either: it is current with `reconsuming` set.
  String get kitsuName => switch (this) {
        watching || rewatching => 'current',
        completed => 'completed',
        onHold => 'on_hold',
        dropped => 'dropped',
        planToWatch => 'planned',
      };

  static AnimeStatus fromKitsu(String name, {required bool reconsuming}) {
    if (reconsuming && name == 'current') return AnimeStatus.rewatching;
    return values.firstWhere((s) => s.kitsuName == name && s != AnimeStatus.rewatching, orElse: () => watching);
  }

  /// The media library category (by name) an imported entry goes in.
  String get libraryCategory => switch (this) {
        watching || rewatching => 'Watching',
        completed => 'Completed',
        onHold => 'On hold',
        dropped => 'Dropped',
        planToWatch => 'Plan to watch',
      };
}

/// A search result from a tracker (`TrackerMedia`).
class TrackerMedia {
  const TrackerMedia({
    required this.tracker,
    required this.id,
    required this.title,
    this.cover,
    this.format,
    this.status,
    this.chapters,
    this.summary,
    required this.url,
    this.year,
    this.altTitles = const [],
    this.malId,
  });

  final MediaTracker tracker;
  final int id;
  final String title;
  final String? cover;
  final String? format;
  final String? status;

  /// The episode count.
  final int? chapters;
  final String? summary;
  final String url;
  final int? year;
  final List<String> altTitles;

  /// The MyAnimeList id an AniList result maps to, for binding both from one pick.
  final int? malId;

  TrackerMedia copyWith({String? title, String? cover}) => TrackerMedia(
        tracker: tracker,
        id: id,
        title: title ?? this.title,
        cover: cover ?? this.cover,
        format: format,
        status: status,
        chapters: chapters,
        summary: summary,
        url: url,
        year: year,
        altTitles: altTitles,
        malId: malId,
      );
}

/// What a tracker has for one title on the user's list (`RemoteAnimeEntry`).
class RemoteEntry {
  RemoteEntry({
    required this.tracker,
    required this.remoteId,
    required this.animeId,
    this.libraryId,
    this.title = '',
    this.progress = 0,
    this.totalEpisodes = 0,
    this.status = AnimeStatus.watching,
    this.score = 0,
    this.startDate = 0,
    this.finishDate = 0,
    this.updatedAt = 0,
    this.isPrivate = false,
    this.url = '',
    this.airing,
    this.malId,
    this.altTitles = const [],
    this.cover,
    this.year,
    this.statusDerived = false,
  });

  final MediaTracker tracker;

  /// What `media_track.remote_id` holds: the AniList / MAL id, or Kitsu's library entry id.
  final int remoteId;

  /// The title's id on the tracker (the same as [remoteId] except on Kitsu).
  final int animeId;
  final int? libraryId;
  final String title;
  final int progress;
  final int totalEpisodes;
  final AnimeStatus status;

  /// 0-10 as `media_track.score` stores it; 0 is no score, -1 unknown.
  final double score;
  final Millis startDate;
  final Millis finishDate;

  /// When the tracker last changed it, 0 when unknown.
  final Millis updatedAt;
  final bool isPrivate;
  final String url;

  /// Whether the show is still airing; null when unknown.
  bool? airing;
  final int? malId;
  final List<String> altTitles;
  final String? cover;
  final int? year;

  /// Trakt's status is worked out from history: a local On hold, Dropped or Rewatching is kept.
  final bool statusDerived;

  RemoteEntry withTitle(String title) => RemoteEntry(
        tracker: tracker,
        remoteId: remoteId,
        animeId: animeId,
        libraryId: libraryId,
        title: title,
        progress: progress,
        totalEpisodes: totalEpisodes,
        status: status,
        score: score,
        startDate: startDate,
        finishDate: finishDate,
        updatedAt: updatedAt,
        isPrivate: isPrivate,
        url: url,
        airing: airing,
        malId: malId,
        altTitles: altTitles,
        cover: cover,
        year: year,
        statusDerived: statusDerived,
      );

  /// The local row for it.
  MediaTrackRecord record(int mediaId) =>
      applyTo(MediaTrackRecord(mediaId: mediaId, trackerId: tracker.id, remoteId: remoteId, title: title));

  /// The tracker's state copied onto a local row, keeping its id and media.
  MediaTrackRecord applyTo(MediaTrackRecord track) {
    final keepsStatus = statusDerived && keepsLocalStatus(track.animeStatus);
    // A rewatch counts again here; the history on Trakt still has every play.
    final keepsProgress = keepsStatus && track.animeStatus == AnimeStatus.rewatching;
    return track.edit(
      remoteId: remoteId,
      libraryId: libraryId ?? track.libraryId,
      title: title.isNotEmpty ? title : track.title,
      lastEpisodeSeen: keepsProgress ? null : progress.toDouble(),
      totalEpisodes: totalEpisodes > 0 ? totalEpisodes : null,
      status: keepsStatus ? null : status.value,
      // Scores and dates a tracker doesn't report come back as -1 (unknown): the local value stays.
      score: score >= 0 ? score : null,
      startDate: startDate >= 0 ? startDate : null,
      finishDate: finishDate >= 0 ? finishDate : null,
      isPrivate: isPrivate,
      remoteUrl: url.isNotEmpty ? url : null,
    );
  }

  /// A derived status (Trakt) never overrides a local On hold, Dropped or Rewatching.
  static bool keepsLocalStatus(AnimeStatus local) =>
      local == AnimeStatus.onHold || local == AnimeStatus.dropped || local == AnimeStatus.rewatching;
}

/// Editing and reading a `media_track` row, which the data layer keeps immutable and without `copyWith`.
extension MediaTrackEdit on MediaTrackRecord {
  MediaTrackRecord edit({
    int? remoteId,
    Object? libraryId = _keep,
    String? title,
    double? lastEpisodeSeen,
    int? totalEpisodes,
    int? status,
    double? score,
    String? remoteUrl,
    Millis? startDate,
    Millis? finishDate,
    bool? isPrivate,
  }) =>
      MediaTrackRecord(
        id: id,
        mediaId: mediaId,
        trackerId: trackerId,
        remoteId: remoteId ?? this.remoteId,
        libraryId: identical(libraryId, _keep) ? this.libraryId : libraryId as int?,
        title: title ?? this.title,
        lastEpisodeSeen: lastEpisodeSeen ?? this.lastEpisodeSeen,
        totalEpisodes: totalEpisodes ?? this.totalEpisodes,
        status: status ?? this.status,
        score: score ?? this.score,
        remoteUrl: remoteUrl ?? this.remoteUrl,
        startDate: startDate ?? this.startDate,
        finishDate: finishDate ?? this.finishDate,
        isPrivate: isPrivate ?? this.isPrivate,
      );

  MediaTracker? get tracker => MediaTracker.fromId(trackerId);
  AnimeStatus get animeStatus => AnimeStatus.fromStored(status);
  int get progress => lastEpisodeSeen.toInt();

  /// The title's id on Kitsu, from its URL (Kitsu rows keep the library entry in `remote_id`).
  int? get kitsuAnimeId => int.tryParse(remoteUrl.split('/').last);

  /// Whether the user-visible state differs (progress, status, score, dates).
  bool differs(MediaTrackRecord other) =>
      lastEpisodeSeen != other.lastEpisodeSeen ||
      status != other.status ||
      (score - other.score).abs() > 0.001 ||
      startDate != other.startDate ||
      finishDate != other.finishDate;
}

const Object _keep = Object();

/// "Update trackers after watching".
enum MediaTrackUpdateMode {
  always('Always'),
  ask('Ask'),
  never('Never');

  const MediaTrackUpdateMode(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        always => currentL10n().mediaUpdateAlways,
        ask => currentL10n().mediaUpdateAsk,
        never => currentL10n().mediaUpdateNever,
      };

  static MediaTrackUpdateMode fromName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => always);
}

/// What happens when a tracker is further along than the episodes watched here (the manga option, shared).
enum TrackerReadSyncMode { ask, always, never }

/// How a chip shows a linked entry's last sync.
sealed class MediaTrackSyncState {
  const MediaTrackSyncState();
}

class SyncedState extends MediaTrackSyncState {
  const SyncedState();
}

class SyncingState extends MediaTrackSyncState {
  const SyncingState();
}

/// Waiting in the retry queue (offline, rate limited, server trouble).
class QueuedState extends MediaTrackSyncState {
  const QueuedState();
}

/// Needs the user: a rejected change, or the login expired.
class FailedState extends MediaTrackSyncState {
  const FailedState(this.message, {this.needsLogin = false});
  final String message;
  final bool needsLogin;
}

/// Errors a tracker call can end in (`TrackerError`).
sealed class TrackerError implements Exception {
  const TrackerError();

  String get message;

  @override
  String toString() => message;
}

class NotLoggedInError extends TrackerError {
  const NotLoggedInError();
  @override
  String get message => currentL10n().mediaLogInFirst;
}

class TrackerApiError extends TrackerError {
  const TrackerApiError(this.message);
  @override
  final String message;
}

/// The tracker rejected the saved login; the user has to log in again.
class LoginExpiredError extends TrackerError {
  const LoginExpiredError(this.tracker);
  final MediaTracker tracker;
  @override
  String get message => currentL10n().mediaLoginExpired(tracker.title);
}

/// HTTP 429; [retryAfter] is the server's wait in seconds when it sent one.
class RateLimitedError extends TrackerError {
  const RateLimitedError(this.tracker, {this.retryAfter});
  final MediaTracker tracker;
  final double? retryAfter;
  @override
  String get message => currentL10n().mediaTrackerBusy(tracker.title);
}

/// No connection, a timeout or a broken response: retried later.
class TrackerNetworkError extends TrackerError {
  const TrackerNetworkError(this.message);
  @override
  final String message;
}
