/// Which trackers follow which kind of title, the Movies & TV progress codes and their rules (port of
/// `TV/TVTrackRules.swift`). No Flutter imports.
library;

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import 'media_track_rules.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// One rule for every screen and sync path: anime on AniList, MyAnimeList and Kitsu; shows and movies on Trakt and
/// Simkl. A stored link of the wrong kind (from an older build) is ignored, never deleted.
abstract final class TrackerScope {
  static List<MediaTracker> trackers(MediaKind kind) => switch (kind) {
        MediaKind.anime => MediaTracker.animeTrackers,
        MediaKind.tv || MediaKind.movie => MediaTracker.tvTrackers,
        MediaKind.other => const [],
      };

  static bool allows(MediaTracker tracker, MediaKind kind) => trackers(kind).contains(tracker);

  static bool allowsId(int trackerId, MediaKind kind) {
    final tracker = MediaTracker.fromId(trackerId);
    return tracker != null && allows(tracker, kind);
  }

  /// The links a title of [kind] uses, in the scope's order.
  static List<MediaTrackRecord> scoped(List<MediaTrackRecord> tracks, MediaKind kind) {
    final order = trackers(kind);
    int rank(MediaTrackRecord t) {
      final index = order.indexWhere((o) => o.id == t.trackerId);
      return index < 0 ? 0 : index;
    }

    final list = [for (final t in tracks) if (allowsId(t.trackerId, kind)) t];
    list.sort((a, b) => rank(a).compareTo(rank(b)));
    return list;
  }

  /// "Tracks with Trakt & Simkl" for the tracking sheet.
  static String tracksWithLine(MediaKind kind) {
    final names = [for (final t in trackers(kind)) t.title];
    if (names.isEmpty) return '';
    final list = names.length <= 1
        ? names.last
        : currentL10n().mediaNamesAnd(names.sublist(0, names.length - 1).join(', '), names.last);
    return currentL10n().mediaTracksWith(list);
  }

  /// "Log in to Trakt / Simkl to track this title".
  static String logInLine(MediaKind kind) =>
      currentL10n().mediaLogInToTrack(trackers(kind).map((t) => t.title).join(' / '));
}

/// How Movies & TV progress fits `media_track.last_episode_seen` / `total_episodes`, shared with Android: TV is
/// `season x 1000 + episode` ("S2E5" is 2005), with the final episode's code as the total once the show ended
/// (else 0); a movie has one episode (1 once watched, total 1).
abstract final class TvEpisodeCode {
  static const seasonFactor = 1000;

  static int encode({required int season, required int episode}) =>
      (season < 1 ? 1 : season) * seasonFactor + episode;

  static int season(int code) => code ~/ seasonFactor;

  static int episode(int code) => code % seasonFactor;

  /// "S1E5", null for nothing watched.
  static String? label(int code) => code <= 0 ? null : 'S${season(code)}E${episode(code)}';

  /// The tracker progress of a stored episode: a season code for TV (season 0 and half episodes are specials and
  /// never sent; an unknown season counts as season 1), 1 for a movie, null for anime (its own rules apply).
  static int? of(MediaKind kind, {required double number, int? season}) {
    switch (kind) {
      case MediaKind.movie:
        return 1;
      case MediaKind.tv:
        if (number < 1 || number.roundToDouble() != number || season == 0) return null;
        return encode(season: (season ?? 1) < 1 ? 1 : (season ?? 1), episode: number.toInt());
      case MediaKind.anime:
      case MediaKind.other:
        return null;
    }
  }

  /// [of] for a stored episode row (`season_number` is -1 when unknown).
  static int? ofEpisode(MediaKind kind, MediaEpisodeRecord episode) =>
      of(kind, number: episode.episodeNumber, season: episode.seasonNumber < 0 ? null : episode.seasonNumber.toInt());
}

class HistoryDiff {
  const HistoryDiff({required this.add, required this.remove});
  final List<int> add;
  final List<int> remove;
  bool get isEmpty => add.isEmpty && remove.isEmpty;
}

/// The Movies & TV additions to `MediaTrackRules`, pure for tests.
abstract final class TvTrackRules {
  /// A watched movie that was already completed: it adds a play rather than changing the entry.
  static bool isMovieRewatch(MediaTrackRecord track) =>
      track.animeStatus == AnimeStatus.completed && track.lastEpisodeSeen >= 1;

  /// A movie's entry once watched: Completed, one of one, with the dates; null for a rewatch.
  static MediaTrackRecord? movieWatched(MediaTrackRecord track, {required Millis now}) {
    if (isMovieRewatch(track) || track.tracker == null) return null;
    return track.edit(
      status: AnimeStatus.completed.value,
      lastEpisodeSeen: 1,
      totalEpisodes: 1,
      startDate: track.startDate <= 0 ? now : null,
      finishDate: now,
    );
  }

  /// The sheet's Watched / Not watched for a movie.
  static MediaTrackRecord movieToggled(MediaTrackRecord track, {required bool watched, required Millis now}) {
    if (watched) {
      return track.edit(
        totalEpisodes: 1,
        lastEpisodeSeen: 1,
        status: AnimeStatus.completed.value,
        startDate: track.startDate <= 0 ? now : null,
        finishDate: track.finishDate <= 0 ? now : null,
      );
    }
    final status = track.animeStatus;
    return track.edit(
      totalEpisodes: 1,
      lastEpisodeSeen: 0,
      status: status == AnimeStatus.completed || status == AnimeStatus.rewatching
          ? AnimeStatus.planToWatch.value
          : null,
      finishDate: 0,
    );
  }

  /// The sheet's stepper for TV: one episode back or forward within the code's season (down to E1, or to nothing
  /// watched in season 1).
  static int stepped(int code, int delta) {
    final season = TvEpisodeCode.season(code) < 1 ? 1 : TvEpisodeCode.season(code);
    final floor = season == 1 ? 0 : 1;
    final next = TvEpisodeCode.episode(code) + delta;
    final episode = next < floor ? floor : next;
    return episode == 0 ? 0 : TvEpisodeCode.encode(season: season, episode: episode);
  }

  /// The episodes a history sync adds and removes when progress moves from [previous] to [target] (codes), given the
  /// aired episodes and which of them the tracker already has as watched. Forward adds every aired, unwatched
  /// episode up to the target; backward removes only those after the target up to [previous], so plays made
  /// elsewhere are never wiped. [previous] null (Rewatching) never removes.
  static HistoryDiff historyDiff({
    required List<int> aired,
    required Set<int> watched,
    int? previous,
    required int target,
  }) {
    final add = [for (final c in aired) if (c <= target && !watched.contains(c)) c]..sort();
    var remove = <int>[];
    if (previous != null && previous > target) {
      remove = [for (final c in aired) if (c > target && c <= previous && watched.contains(c)) c]..sort();
    }
    return HistoryDiff(add: add, remove: remove);
  }

  /// Season codes grouped as season to episode numbers, the shape Trakt and Simkl take.
  static List<({int season, List<int> episodes})> bySeason(List<int> codes) {
    final grouped = <int, List<int>>{};
    for (final code in codes) {
      grouped.putIfAbsent(TvEpisodeCode.season(code), () => []).add(TvEpisodeCode.episode(code));
    }
    final seasons = grouped.keys.toList()..sort();
    return [for (final s in seasons) (season: s, episodes: grouped[s]!..sort())];
  }

  /// Trakt keeps no list status: worked out from history, the watchlist and whether the show ended.
  static AnimeStatus? traktStatus({
    required MediaKind kind,
    required int watchedCount,
    required int airedCount,
    required bool ended,
    required bool onWatchlist,
  }) {
    if (kind == MediaKind.movie && watchedCount > 0) return AnimeStatus.completed;
    if (watchedCount > 0 && ended && watchedCount >= airedCount) return AnimeStatus.completed;
    if (watchedCount > 0) return AnimeStatus.watching;
    return onWatchlist ? AnimeStatus.planToWatch : null;
  }

  /// Unwatched local episodes up to a TV tracker's code (or the movie's one episode).
  static CatchUp? catchUp({
    required List<MediaEpisodeRecord> episodes,
    required MediaKind kind,
    required int remoteProgress,
  }) {
    if (remoteProgress <= 0) return null;
    final ids = <int>[];
    for (final episode in episodes) {
      final id = episode.id;
      if (episode.seen || id == null) continue;
      final code = TvEpisodeCode.ofEpisode(kind, episode);
      if (code == null || code > remoteProgress) continue;
      ids.add(id);
    }
    return ids.isEmpty ? null : CatchUp(progress: remoteProgress, episodeIds: ids);
  }

  // MARK: Wording

  /// "S1E5" for a show, "Watched" for a movie.
  static String progressLabel(MediaKind kind, int progress) =>
      kind == MediaKind.movie ? currentL10n().mediaWatched : TvEpisodeCode.label(progress) ?? currentL10n().mediaNotStarted;

  static String names(List<MediaTracker> trackers) {
    final names = [for (final t in trackers) t.title];
    return names.length <= 2 ? names.join(' & ') : currentL10n().mediaTrackerCountNames(names.length);
  }

  /// "Trakt updated · S1E5".
  static String updatedMessage(List<MediaTracker> trackers, MediaKind kind, int progress) =>
      currentL10n().mediaTrackersUpdated(names(trackers), progressLabel(kind, progress));

  /// "Trakt updated · Watched again".
  static String watchedAgainMessage(List<MediaTracker> trackers) =>
      currentL10n().mediaTrackersUpdated(names(trackers), currentL10n().mediaWatchedAgain);

  /// "Update Simkl to S2E1?".
  static String askMessage(List<MediaTracker> trackers, MediaKind kind, int progress) =>
      currentL10n().mediaUpdateTrackersTo(trackers.map((t) => t.title).join(' & '), progressLabel(kind, progress));

  /// "Trakt is at S2E3" (catch-up); a movie: "Trakt has it as watched".
  static String catchUpMessage(MediaTracker tracker, MediaKind kind, int progress) => kind == MediaKind.movie
      ? currentL10n().mediaTrackerHasWatched(tracker.title)
      : currentL10n().mediaTrackerIsAt(tracker.title, TvEpisodeCode.label(progress) ?? 'S1E1');
}
