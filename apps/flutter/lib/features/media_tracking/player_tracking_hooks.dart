/// The tracking side of one player session (port of `TV/TVScrobbleHooks.swift` plus the player's `onWatched` and
/// first-play calls): play, pause and close become Trakt / Simkl scrobbles ([ScrobblePolicy]), and a watched episode
/// stops its scrobble first (so Trakt records the play itself) and then runs the list update with its toast and
/// Undo. Work runs in order, and outlives the player closing.
///
/// The player (features/player) creates one per session with [mediaTrackingPlayerHooksProvider] and calls
/// [started] when playback begins, [playback] on play / pause / close and [watched] when the app's watched
/// threshold is crossed.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import 'media_tracking_manager.dart';
import 'media_tracking_providers.dart';
import 'scrobble_policy.dart';

enum PlaybackEvent { play, pause, close }

/// The episode a player session is on.
class TrackedEpisode {
  const TrackedEpisode({required this.id, required this.number, this.season});

  final int id;

  /// The source's episode number (a movie's is ignored).
  final double number;

  /// The season, null when the source gives none.
  final int? season;
}

class MediaTrackingPlayerHooks {
  MediaTrackingPlayerHooks({
    required this.tracking,
    required this.mediaId,
    required this.incognito,
    Millis Function()? now,
  }) : _now = now ?? nowMillis;

  final MediaTrackingManager tracking;
  final int mediaId;
  final bool incognito;
  final Millis Function() _now;

  final ScrobblePolicy _policy = ScrobblePolicy();
  final Map<int, TrackedEpisode> _episodes = {};
  double _lastProgress = 0;
  Future<void> _queue = Future.value();

  /// Playback of the title began: asks "Track on AniList?" when nothing is linked yet.
  void started() => _enqueue(() => tracking.playbackStarted(mediaId, incognito: incognito));

  void playback(PlaybackEvent event, TrackedEpisode episode, {required int positionMs, required int durationMs}) {
    _episodes[episode.id] = episode;
    final progress = ScrobblePolicy.percent(positionMs: positionMs, durationMs: durationMs);
    _lastProgress = progress;
    final now = _now();
    _send(switch (event) {
      PlaybackEvent.play => _policy.onPlay(episode.id, progress: progress, now: now),
      PlaybackEvent.pause => _policy.onPause(episode.id, progress: progress, now: now),
      PlaybackEvent.close => _policy.onClose(progress: progress, now: now),
    });
  }

  /// The episode crossed the watched threshold.
  void watched(TrackedEpisode episode) {
    _episodes[episode.id] = episode;
    _send(_policy.onWatched(episode.id, progress: _lastProgress, now: _now()));
    _enqueue(
      () => tracking.episodeWatched(
        mediaId,
        sourceNumber: episode.number,
        season: episode.season,
        incognito: incognito,
      ),
    );
  }

  /// Resolves when everything queued has been sent (tests, and the app closing a player).
  Future<void> flush() => _queue;

  void _send(List<ScrobbleSend> sends) {
    for (final send in sends) {
      final episode = _episodes[send.episodeId];
      if (episode == null) continue;
      _enqueue(
        () => tracking.scrobble(
          mediaId,
          sourceNumber: episode.number,
          season: episode.season,
          action: send.action,
          progress: send.progress,
          incognito: incognito,
        ),
      );
    }
  }

  void _enqueue(Future<void> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object _) {});
  }
}

/// One session's hooks, once the manager is ready. The player reads it with `ref.read(...future)` when it opens.
final mediaTrackingPlayerHooksProvider =
    FutureProvider.autoDispose.family<MediaTrackingPlayerHooks, ({int mediaId, bool incognito})>((ref, args) async {
  final manager = await ref.watch(mediaTrackingProvider.future);
  return MediaTrackingPlayerHooks(tracking: manager, mediaId: args.mediaId, incognito: args.incognito);
});
