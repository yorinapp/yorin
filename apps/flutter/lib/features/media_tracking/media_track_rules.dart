/// The anime tracking rules, pure for tests: which number a tracker gets, what watching an episode changes, the
/// catch-up range, the two-way merge and score propagation (port of `MediaTrackRules.swift`). No Flutter imports.
library;

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import '../../domain/media/episode_mapper.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// Unwatched local episodes up to the furthest tracker's progress.
class CatchUp {
  const CatchUp({required this.progress, required this.episodeIds});
  final int progress;
  final List<int> episodeIds;
}

sealed class MergeResult {
  const MergeResult();
}

/// Both sides agree.
class MergeSame extends MergeResult {
  const MergeSame();
}

/// The tracker changed later: take its copy.
class MergeTakeRemote extends MergeResult {
  const MergeTakeRemote(this.track);
  final MediaTrackRecord track;
}

/// The local copy changed later: send it.
class MergePushLocal extends MergeResult {
  const MergePushLocal();
}

abstract final class MediaTrackRules {
  // MARK: Episode numbers

  /// The entry-relative number a tracker gets for an episode the source numbers [sourceNumber], or null for a special
  /// (ani.zip says so, or a fractional, zero or out-of-entry number), which is never sent.
  static int? trackerEpisode({required double sourceNumber, EpisodeMapper? mapper, int entryCount = 0}) {
    if (sourceNumber < 1 || sourceNumber.roundToDouble() != sourceNumber) return null;
    final number = sourceNumber.toInt();
    if (mapper != null && mapper.mappings.isNotEmpty) return mapper.resolveSourceNumber(number);
    if (entryCount > 0 && number > entryCount) return null;
    return number;
  }

  // MARK: Watching

  /// The entry after watching tracker episode [episode], or null when nothing changes. Only ever forward
  /// (max(remote, episode)), except that a new run after Completed starts Rewatching at that episode.
  /// - First episode, or watching from Planning / Paused / Dropped: Watching, with a start date if unset.
  /// - The last episode of a show that finished airing: Completed, with a finish date if unset.
  static MediaTrackRecord? afterWatching(
    MediaTrackRecord track, {
    required int episode,
    bool? airing,
    required Millis now,
  }) {
    if (episode < 1 || track.tracker == null) return null;
    final status = track.animeStatus;
    final total = track.totalEpisodes;
    if (status == AnimeStatus.completed) {
      // Rewatching the last episode again changes nothing; anything earlier starts a new run.
      if (total != 0 && episode >= total) return null;
      return track.edit(status: AnimeStatus.rewatching.value, lastEpisodeSeen: episode.toDouble());
    }
    final restarts = status == AnimeStatus.planToWatch || status == AnimeStatus.onHold || status == AnimeStatus.dropped;
    if (!(episode > track.lastEpisodeSeen || restarts)) return null;
    var updated = track.edit(
      lastEpisodeSeen: episode > track.lastEpisodeSeen ? episode.toDouble() : track.lastEpisodeSeen,
    );
    if (status != AnimeStatus.rewatching) {
      updated = updated.edit(
        status: AnimeStatus.watching.value,
        startDate: updated.startDate <= 0 ? now : null,
      );
    }
    if (total > 0 && updated.progress >= total && airing != true) {
      updated = updated.edit(
        status: AnimeStatus.completed.value,
        finishDate: updated.finishDate <= 0 ? now : null,
      );
    }
    return updated.differs(track) ? updated : null;
  }

  // MARK: Catching up

  /// Unwatched local episodes up to the furthest tracker's progress, or null when nothing is behind.
  static CatchUp? catchUp({
    required List<MediaEpisodeRecord> episodes,
    required int remoteProgress,
    EpisodeMapper? mapper,
    int entryCount = 0,
  }) {
    if (remoteProgress <= 0) return null;
    final ids = <int>[];
    for (final episode in episodes) {
      final id = episode.id;
      if (episode.seen || id == null) continue;
      final number = trackerEpisode(sourceNumber: episode.episodeNumber, mapper: mapper, entryCount: entryCount);
      if (number == null || number > remoteProgress) continue;
      ids.add(id);
    }
    return ids.isEmpty ? null : CatchUp(progress: remoteProgress, episodeIds: ids);
  }

  /// "AniList says you're at E7. Mark 1–7 watched?"
  static String catchUpMessage(MediaTracker tracker, int progress) {
    final range = progress == 1 ? '1' : '1–$progress';
    return currentL10n().mediaCatchUpAsk(tracker.title, progress, range);
  }

  // MARK: Two-way merge

  /// The newer side wins. A tracker that gives no time (Kitsu sometimes, MAL on old entries) counts as newer only
  /// when nothing changed here since the last sync.
  static MergeResult merge({
    required MediaTrackRecord local,
    required Millis localUpdatedAt,
    required Millis lastSyncedAt,
    required RemoteEntry remote,
  }) {
    final taken = remote.applyTo(local);
    if (!taken.differs(local)) {
      return taken.totalEpisodes != local.totalEpisodes || taken.title != local.title
          ? MergeTakeRemote(taken)
          : const MergeSame();
    }
    final remoteTime = remote.updatedAt > 0 ? remote.updatedAt : lastSyncedAt + 1;
    final localChanged = localUpdatedAt > lastSyncedAt;
    if (!localChanged || remoteTime >= localUpdatedAt) return MergeTakeRemote(taken);
    return const MergePushLocal();
  }

  // MARK: Scores

  /// A stored 0-10 score in [TrackerScoreScale]'s units for that tracker (AniList's raw 0-100), and back.
  static double scaleUnits(double score, MediaTracker tracker) => tracker == MediaTracker.aniList ? score * 10 : score;

  static double storedUnits(double score, MediaTracker tracker) => tracker == MediaTracker.aniList ? score / 10 : score;

  /// The entries to update so every tracker shows the most recently changed score, each snapped to its own scale
  /// (stored 0-10). A tracker without a score never clears the others'.
  static List<MediaTrackRecord> scorePushes(
    List<MediaTrackRecord> tracks, {
    required Map<int, Millis> updatedAt,
    required TrackerScoreScale? Function(MediaTracker) scale,
  }) {
    final scored = [
      for (final t in tracks)
        if (t.score > 0 && t.tracker != null && scale(t.tracker!) != null) t,
    ];
    if (scored.isEmpty) return const [];
    var source = scored.first;
    for (final t in scored.skip(1)) {
      if ((updatedAt[t.trackerId] ?? 0) > (updatedAt[source.trackerId] ?? 0)) source = t;
    }
    final sourceTracker = source.tracker!;
    final personal = scale(sourceTracker)!.personalScore(scaleUnits(source.score, sourceTracker));
    if (personal == null) return const [];
    final out = <MediaTrackRecord>[];
    for (final track in tracks) {
      final tracker = track.tracker;
      if (track.trackerId == source.trackerId || tracker == null) continue;
      final trackScale = scale(tracker);
      if (trackScale == null || trackScale.matches(personal, scaleUnits(track.score, tracker))) continue;
      out.add(track.edit(score: storedUnits(trackScale.trackerScore(personal), tracker)));
    }
    return out;
  }

  // MARK: Toasts

  /// "AniList updated · Episode 5", merged for several trackers.
  static String updatedMessage(List<MediaTracker> trackers, {required int episode, required bool completed}) {
    final names = [for (final t in trackers) t.title];
    final who = names.length <= 2 ? names.join(' & ') : currentL10n().mediaTrackerCountNames(names.length);
    return completed
        ? currentL10n().mediaTrackersUpdatedEpisodeCompleted(who, episode)
        : currentL10n().mediaTrackersUpdatedEpisode(who, episode);
  }

  /// The score shown on a chip, in the tracker's own words ("★8").
  static String? scoreLabel(double score, MediaTracker tracker, AniListScoreFormat aniListFormat) {
    if (score <= 0) return null;
    return switch (tracker) {
      MediaTracker.aniList => '★${aniListFormat.display(score * 10)}',
      MediaTracker.kitsu => '★${KitsuScores.format(score)}',
      _ => '★${score.toInt()}',
    };
  }
}

/// AniList score formats and J2K's conversions between list position and the stored 0-100 score.
enum AniListScoreFormat {
  point100('POINT_100'),
  point10('POINT_10'),
  point10Decimal('POINT_10_DECIMAL'),
  point5('POINT_5'),
  point3('POINT_3');

  const AniListScoreFormat(this.apiName);
  final String apiName;

  static AniListScoreFormat fromApi(String? name) =>
      values.firstWhere((f) => f.apiName == name, orElse: () => point10);

  List<String> get choices => switch (this) {
        point10 => [for (var i = 0; i <= 10; i++) '$i'],
        point100 => [for (var i = 0; i <= 100; i++) '$i'],
        point5 => [for (var i = 0; i <= 5; i++) '$i ★'],
        point3 => ['-', '😦', '😐', '😊'],
        point10Decimal => [for (var i = 0; i <= 100; i++) '${i / 10}'],
      };

  double scoreAt(int index) => switch (this) {
        point10 => index * 10.0,
        point100 || point10Decimal => index.toDouble(),
        point5 => index == 0 ? 0 : index * 20 - 10.0,
        point3 => index == 0 ? 0 : index * 25 + 10.0,
      };

  int indexOf(double score) {
    final count = choices.length;
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < count; i++) {
      final distance = (scoreAt(i) - score).abs();
      if (distance < bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  String display(double score) => switch (this) {
        point5 => score == 0 ? '0 ★' : '${((score + 10) / 20).toInt()} ★',
        point3 => score == 0 ? '0' : (score <= 35 ? '😦' : (score <= 60 ? '😐' : '😊')),
        point10 => score == 0 ? '0' : '${(score / 10).toInt()}',
        point10Decimal => '${score / 10}',
        point100 => '${score.toInt()}',
      };
}

/// Kitsu's scores: 0, then 1 to 10 in halves (`ratingTwenty` / 2).
abstract final class KitsuScores {
  static String format(double score) => score.roundToDouble() == score ? '${score.toInt()}' : '$score';

  static final choices = ['0', for (var i = 2; i <= 20; i++) format(i / 2)];

  static double score(int index) => index > 0 ? (index + 1) / 2 : 0;

  static int index(double score) {
    if (score <= 0) return 0;
    return (((score * 2).round()) - 1).clamp(1, choices.length - 1);
  }
}

/// A tracker's score scale, as its entries store the score: MyAnimeList (and Trakt, Simkl) 0-10 whole numbers,
/// Kitsu 0-10 in halves, AniList the raw 0-100 snapped to the user's score format. 0 is "no score" everywhere.
sealed class TrackerScoreScale {
  const TrackerScoreScale();

  static TrackerScoreScale? of(MediaTracker tracker, AniListScoreFormat aniListFormat) => switch (tracker) {
        MediaTracker.myAnimeList || MediaTracker.trakt || MediaTracker.simkl => const WholeScale(),
        MediaTracker.kitsu => const WholeScale(),
        MediaTracker.aniList => AniListScale(aniListFormat),
      };

  /// A personal 1-10 score in the tracker's stored units; no score is 0.
  double trackerScore(int? personal);

  /// A stored tracker score as a personal 1-10 score, or null when the tracker has none.
  int? personalScore(double trackerScore);

  bool matches(int? personal, double trackerScore) => (this.trackerScore(personal) - trackerScore).abs() < 0.001;
}

class WholeScale extends TrackerScoreScale {
  const WholeScale();

  @override
  double trackerScore(int? personal) => personal == null ? 0 : personal.clamp(1, 10).toDouble();

  @override
  int? personalScore(double trackerScore) => trackerScore > 0 ? trackerScore.round().clamp(1, 10) : null;
}

class AniListScale extends TrackerScoreScale {
  const AniListScale(this.format);
  final AniListScoreFormat format;

  @override
  double trackerScore(int? personal) {
    if (personal == null) return 0;
    final target = personal.clamp(1, 10) * 10.0;
    double? best;
    for (var i = 1; i < format.choices.length; i++) {
      final candidate = format.scoreAt(i);
      if (best == null || (candidate - target).abs() < (best - target).abs()) best = candidate;
    }
    return best ?? target;
  }

  @override
  int? personalScore(double trackerScore) => trackerScore > 0 ? (trackerScore / 10).round().clamp(1, 10) : null;
}

/// Changes that couldn't reach a tracker, retried with backoff while the app runs. The local `media_track` row holds
/// what to send, so an item only names the entry.
class RetryItem {
  RetryItem({required this.mediaId, required this.trackerId, required this.attempts, required this.nextAttemptAt});

  factory RetryItem.fromJson(Map<String, Object?> json) => RetryItem(
        mediaId: (json['mediaID'] as num).toInt(),
        trackerId: (json['trackerID'] as num).toInt(),
        attempts: (json['attempts'] as num).toInt(),
        nextAttemptAt: (json['nextAttemptAt'] as num).toInt(),
      );

  final int mediaId;
  final int trackerId;
  int attempts;
  Millis nextAttemptAt;

  Map<String, Object?> toJson() =>
      {'mediaID': mediaId, 'trackerID': trackerId, 'attempts': attempts, 'nextAttemptAt': nextAttemptAt};
}

class MediaTrackRetryQueue {
  MediaTrackRetryQueue([List<RetryItem>? items]) : items = items ?? [];

  factory MediaTrackRetryQueue.fromJson(Object? json) => MediaTrackRetryQueue([
        if (json is List)
          for (final item in json)
            if (item is Map<String, Object?>) RetryItem.fromJson(item),
      ]);

  static const baseDelay = 30000;
  static const maxDelay = 6 * 3600000;

  final List<RetryItem> items;

  /// 30 s, doubling per attempt, at most 6 hours.
  static Millis delay(int afterAttempts) {
    final exponent = (afterAttempts - 1).clamp(0, 20);
    final value = baseDelay << exponent;
    return value < maxDelay ? value : maxDelay;
  }

  bool contains(int mediaId, int trackerId) => items.any((i) => i.mediaId == mediaId && i.trackerId == trackerId);

  /// Adds the entry, or counts another failed attempt and pushes its next try back.
  void failed(int mediaId, int trackerId, {required Millis now}) {
    final index = items.indexWhere((i) => i.mediaId == mediaId && i.trackerId == trackerId);
    if (index >= 0) {
      items[index].attempts += 1;
      items[index].nextAttemptAt = now + delay(items[index].attempts);
    } else {
      items.add(RetryItem(mediaId: mediaId, trackerId: trackerId, attempts: 1, nextAttemptAt: now + delay(1)));
    }
  }

  void remove(int mediaId, int trackerId) =>
      items.removeWhere((i) => i.mediaId == mediaId && i.trackerId == trackerId);

  /// Items whose time has come, oldest first.
  List<RetryItem> due(Millis now) =>
      [for (final i in items) if (i.nextAttemptAt <= now) i]..sort((a, b) => a.nextAttemptAt.compareTo(b.nextAttemptAt));

  Millis? get nextAttempt =>
      items.isEmpty ? null : items.map((i) => i.nextAttemptAt).reduce((a, b) => a < b ? a : b);

  List<Object?> toJson() => [for (final i in items) i.toJson()];
}

/// How a failed push is handled.
sealed class MediaTrackFailure {
  const MediaTrackFailure(this.message);
  final String message;

  /// Maps an error thrown by a tracker call.
  factory MediaTrackFailure.of(Object error) {
    final message = error is TrackerError ? error.message : error.toString();
    switch (error) {
      case NotLoggedInError():
      case LoginExpiredError():
        return LoginFailure(message);
      case RateLimitedError():
      case TrackerNetworkError():
        return TransientFailure(message);
      case TrackerApiError(:final message):
        final lowered = message.toLowerCase();
        const transient = ['offline', 'timed out', "couldn't look up", 'http 5', 'no http response', 'connection'];
        return transient.any(lowered.contains) ? TransientFailure(message) : RejectedFailure(message);
      default:
        return TransientFailure(message);
    }
  }
}

/// Offline, timed out, rate limited, server trouble: queued and retried.
class TransientFailure extends MediaTrackFailure {
  const TransientFailure(super.message);
}

/// The login is gone: failed until the user logs in again.
class LoginFailure extends MediaTrackFailure {
  const LoginFailure(super.message);
}

/// The tracker refused the change: failed until the user retries.
class RejectedFailure extends MediaTrackFailure {
  const RejectedFailure(super.message);
}
