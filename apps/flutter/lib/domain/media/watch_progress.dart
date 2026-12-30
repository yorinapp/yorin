/// When to save playback progress, when an episode counts as watched, where to resume, and what plays next (port
/// of `MediaCore/WatchProgressPolicy.swift`).
library;

import 'media_text.dart';

abstract final class WatchProgressPolicy {
  static const defaultWatchedThreshold = 0.90;

  /// An ending that starts at or after this fraction of the runtime marks the episode watched once reached.
  static const endingCountsFrom = 0.7;

  /// Saved positions at or below this are not offered for resume.
  static const resumeFloorMs = 30000;

  /// Jump guard. Rejects a negative position, a position past the end (+5 s slack, when the duration is known),
  /// and a forward jump larger than `elapsed × 4 + 10 s` that was not a user seek. Backward moves are accepted.
  static bool shouldPersist({
    required int positionMs,
    required int lastGoodMs,
    required int elapsedMs,
    required int durationMs,
    required bool userSeeked,
  }) {
    if (positionMs < 0) return false;
    if (durationMs > 0 && positionMs > durationMs + 5000) return false;
    if (!userSeeked && positionMs - lastGoodMs > (elapsedMs < 0 ? 0 : elapsedMs) * 4 + 10000) return false;
    return true;
  }

  /// Watched at `threshold` of the runtime, or once the ending starts if that ending begins at ≥ 70 %.
  static bool isWatched({
    required int positionMs,
    required int durationMs,
    int? endingStartMs,
    double threshold = defaultWatchedThreshold,
  }) {
    if (durationMs <= 0) return false;
    if (endingStartMs != null &&
        endingStartMs.toDouble() >= durationMs * endingCountsFrom &&
        positionMs >= endingStartMs) {
      return true;
    }
    return positionMs.toDouble() >= durationMs * threshold;
  }

  /// The position to resume from: the saved one when it is past 30 s and the episode is not watched, else 0.
  static int resumePosition({
    required int savedMs,
    required int durationMs,
    int? endingStartMs,
    double threshold = defaultWatchedThreshold,
  }) {
    if (savedMs <= resumeFloorMs) return 0;
    final watched = isWatched(
      positionMs: savedMs,
      durationMs: durationMs,
      endingStartMs: endingStartMs,
      threshold: threshold,
    );
    return watched ? 0 : savedMs;
  }
}

/// An episode as far as "what plays next" is concerned.
class EpisodeCandidate {
  const EpisodeCandidate({
    required this.id,
    required this.number,
    this.playable = true,
    this.filler = false,
    this.season = -1,
  });

  final String id;
  final double number;
  final bool playable;
  final bool filler;

  /// 1, 2, 3… regular seasons, 0 Specials, -1 none (absolute numbering).
  final int season;

  @override
  bool operator ==(Object other) =>
      other is EpisodeCandidate &&
      other.id == id &&
      other.number == number &&
      other.playable == playable &&
      other.filler == filler &&
      other.season == season;

  @override
  int get hashCode => Object.hash(id, number, playable, filler, season);
}

abstract final class NextEpisodeRule {
  /// The next playable episode after `currentId`: the following one in the same season, then the first of the
  /// next season (seasons ascending, episodes without a season after them, ties keep list order). Specials (season
  /// 0) only follow specials, and nothing else follows them. With `skipFiller`, filler is passed over unless only
  /// filler remains, in which case the first playable one is returned rather than stopping.
  static EpisodeCandidate? next(String currentId, List<EpisodeCandidate> episodes, {required bool skipFiller}) {
    final order = _watchingOrder(currentId, episodes);
    if (order == null) return null;
    final following = order.ordered.sublist(order.index + 1).where((e) => e.playable).toList();
    if (skipFiller) {
      for (final e in following) {
        if (!e.filler) return e;
      }
    }
    return following.isEmpty ? null : following.first;
  }

  /// The episode before `currentId` in the same watching order (specials only among specials).
  static EpisodeCandidate? previous(String currentId, List<EpisodeCandidate> episodes) {
    final order = _watchingOrder(currentId, episodes);
    if (order == null || order.index == 0) return null;
    return order.ordered[order.index - 1];
  }

  static ({List<EpisodeCandidate> ordered, int index})? _watchingOrder(
    String currentId,
    List<EpisodeCandidate> episodes,
  ) {
    EpisodeCandidate? current;
    for (final e in episodes) {
      if (e.id == currentId) {
        current = e;
        break;
      }
    }
    if (current == null) return null;
    final specials = current.season == 0;
    int rank(int season) => season < 0 ? mediaIntMax : season;
    final ordered = stableSorted(episodes.where((e) => (e.season == 0) == specials), (a, b) {
      if (a.season != b.season) return rank(a.season).compareTo(rank(b.season));
      return a.number.compareTo(b.number);
    });
    final index = ordered.indexWhere((e) => e.id == currentId);
    if (index < 0) return null;
    return (ordered: ordered, index: index);
  }
}
