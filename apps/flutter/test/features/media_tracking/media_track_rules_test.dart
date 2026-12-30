import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/features/media_tracking/media_track_rules.dart';
import 'package:yorin/features/media_tracking/scrobble_policy.dart';
import 'package:yorin/features/media_tracking/tracker_models.dart';
import 'package:yorin/features/media_tracking/tracker_scope.dart';

MediaTrackRecord track({
  MediaTracker tracker = MediaTracker.aniList,
  int progress = 0,
  int total = 12,
  AnimeStatus status = AnimeStatus.watching,
  double score = 0,
  int start = 0,
  int finish = 0,
}) =>
    MediaTrackRecord(
      mediaId: 1,
      trackerId: tracker.id,
      remoteId: 100,
      totalEpisodes: total,
      lastEpisodeSeen: progress.toDouble(),
      status: status.value,
      score: score,
      startDate: start,
      finishDate: finish,
    );

void main() {
  group('trackerEpisode', () {
    test('rejects specials and out-of-entry numbers', () {
      expect(MediaTrackRules.trackerEpisode(sourceNumber: 0), isNull);
      expect(MediaTrackRules.trackerEpisode(sourceNumber: 1.5), isNull);
      expect(MediaTrackRules.trackerEpisode(sourceNumber: 13, entryCount: 12), isNull);
      expect(MediaTrackRules.trackerEpisode(sourceNumber: 5, entryCount: 12), 5);
      expect(MediaTrackRules.trackerEpisode(sourceNumber: 5), 5);
    });
  });

  group('afterWatching', () {
    test('the first episode starts Watching with a start date', () {
      final updated = MediaTrackRules.afterWatching(
        track(status: AnimeStatus.planToWatch),
        episode: 1,
        now: 1000,
      )!;
      expect(updated.animeStatus, AnimeStatus.watching);
      expect(updated.progress, 1);
      expect(updated.startDate, 1000);
    });

    test('only moves forward', () {
      expect(MediaTrackRules.afterWatching(track(progress: 5), episode: 3, now: 1), isNull);
      expect(MediaTrackRules.afterWatching(track(progress: 5), episode: 6, now: 1)!.progress, 6);
    });

    test('the last episode of a finished show completes it', () {
      final updated = MediaTrackRules.afterWatching(track(progress: 11, start: 5), episode: 12, airing: false, now: 9)!;
      expect(updated.animeStatus, AnimeStatus.completed);
      expect(updated.finishDate, 9);
      final airing = MediaTrackRules.afterWatching(track(progress: 11, start: 5), episode: 12, airing: true, now: 9)!;
      expect(airing.animeStatus, AnimeStatus.watching);
    });

    test('a new run after Completed starts Rewatching, the last episode again changes nothing', () {
      final done = track(progress: 12, status: AnimeStatus.completed);
      expect(MediaTrackRules.afterWatching(done, episode: 12, now: 1), isNull);
      final again = MediaTrackRules.afterWatching(done, episode: 1, now: 1)!;
      expect(again.animeStatus, AnimeStatus.rewatching);
      expect(again.progress, 1);
    });
  });

  group('catchUp', () {
    test('lists unwatched episodes up to the tracker progress', () {
      final episodes = [
        for (var i = 1; i <= 5; i++)
          MediaEpisodeRecord(id: i, mediaId: 1, url: '/$i', name: '$i', episodeNumber: i.toDouble(), seen: i == 1),
      ];
      final result = MediaTrackRules.catchUp(episodes: episodes, remoteProgress: 3)!;
      expect(result.episodeIds, [2, 3]);
      expect(MediaTrackRules.catchUp(episodes: episodes, remoteProgress: 1), isNull);
      expect(MediaTrackRules.catchUpMessage(MediaTracker.aniList, 7), "AniList says you're at E7. Mark 1–7 watched?");
    });
  });

  group('merge', () {
    RemoteEntry remote({int progress = 5, int updatedAt = 0}) => RemoteEntry(
          tracker: MediaTracker.aniList,
          remoteId: 100,
          animeId: 100,
          title: '',
          progress: progress,
          totalEpisodes: 12,
          status: AnimeStatus.watching,
          updatedAt: updatedAt,
        );

    test('takes the tracker when nothing changed here', () {
      final result = MediaTrackRules.merge(
        local: track(progress: 3),
        localUpdatedAt: 0,
        lastSyncedAt: 100,
        remote: remote(),
      );
      expect(result, isA<MergeTakeRemote>());
      expect((result as MergeTakeRemote).track.progress, 5);
    });

    test('pushes the local copy when it changed later', () {
      final result = MediaTrackRules.merge(
        local: track(progress: 3),
        localUpdatedAt: 500,
        lastSyncedAt: 100,
        remote: remote(updatedAt: 200),
      );
      expect(result, isA<MergePushLocal>());
    });

    test('agreeing sides are the same', () {
      final result = MediaTrackRules.merge(
        local: track(progress: 5),
        localUpdatedAt: 0,
        lastSyncedAt: 0,
        remote: remote(),
      );
      expect(result, isA<MergeSame>());
    });
  });

  group('scores', () {
    test('the most recent score reaches the other trackers in their scale', () {
      final al = track(score: 8);
      final mal = track(tracker: MediaTracker.myAnimeList, score: 0);
      final pushes = MediaTrackRules.scorePushes(
        [al, mal],
        updatedAt: {MediaTracker.aniList.id: 10, MediaTracker.myAnimeList.id: 20},
        scale: (t) => TrackerScoreScale.of(t, AniListScoreFormat.point10),
      );
      // As in iOS (MediaTrackRules.scorePushes): the newer but scoreless MyAnimeList entry never counts as the
      // source, so it never clears AniList's score; AniList's 8 is pushed to it instead.
      expect(pushes.single.trackerId, MediaTracker.myAnimeList.id,
          reason: 'a tracker without a score never counts as the source');
      expect(pushes.single.score, 8);
      final withMal = track(tracker: MediaTracker.myAnimeList, score: 6);
      final pushed = MediaTrackRules.scorePushes(
        [al, withMal],
        updatedAt: {MediaTracker.aniList.id: 20, MediaTracker.myAnimeList.id: 10},
        scale: (t) => TrackerScoreScale.of(t, AniListScoreFormat.point10),
      );
      expect(pushed.single.trackerId, MediaTracker.myAnimeList.id);
      expect(pushed.single.score, 8);
    });

    test('score formats', () {
      expect(AniListScoreFormat.point10.indexOf(70), 7);
      expect(AniListScoreFormat.point10.display(70), '7');
      expect(KitsuScores.index(7.5), 14);
      expect(KitsuScores.score(14), 7.5);
      expect(MediaTrackRules.scoreLabel(8, MediaTracker.aniList, AniListScoreFormat.point10), '★8');
    });
  });

  group('retry queue', () {
    test('doubles from 30 s up to 6 hours', () {
      expect(MediaTrackRetryQueue.delay(1), 30000);
      expect(MediaTrackRetryQueue.delay(2), 60000);
      expect(MediaTrackRetryQueue.delay(30), 6 * 3600000);
    });

    test('counts attempts and lists what is due', () {
      final queue = MediaTrackRetryQueue();
      queue.failed(1, 2, now: 0);
      queue.failed(1, 2, now: 100);
      expect(queue.items.single.attempts, 2);
      expect(queue.due(100), isEmpty);
      expect(queue.due(100 + 60000).length, 1);
      queue.remove(1, 2);
      expect(queue.nextAttempt, isNull);
    });
  });

  group('failures', () {
    test('map to retry, login or rejected', () {
      expect(MediaTrackFailure.of(const NotLoggedInError()), isA<LoginFailure>());
      expect(MediaTrackFailure.of(const TrackerNetworkError('offline')), isA<TransientFailure>());
      expect(MediaTrackFailure.of(const RateLimitedError(MediaTracker.kitsu)), isA<TransientFailure>());
      expect(MediaTrackFailure.of(const TrackerApiError('AniList returned HTTP 503. http 5')), isA<TransientFailure>());
      expect(MediaTrackFailure.of(const TrackerApiError('Invalid score')), isA<RejectedFailure>());
    });
  });

  group('TV rules', () {
    test('season codes', () {
      expect(TvEpisodeCode.encode(season: 2, episode: 5), 2005);
      expect(TvEpisodeCode.label(2005), 'S2E5');
      expect(TvEpisodeCode.of(MediaKind.tv, number: 5, season: 2), 2005);
      expect(TvEpisodeCode.of(MediaKind.tv, number: 5, season: 0), isNull);
      expect(TvEpisodeCode.of(MediaKind.tv, number: 5.5), isNull);
      expect(TvEpisodeCode.of(MediaKind.movie, number: 1), 1);
      expect(TvEpisodeCode.of(MediaKind.anime, number: 1), isNull);
    });

    test('history diff adds forward and removes only back to the previous', () {
      final aired = [1001, 1002, 1003, 2001];
      final forward = TvTrackRules.historyDiff(aired: aired, watched: {1001}, previous: 1001, target: 1003);
      expect(forward.add, [1002, 1003]);
      expect(forward.remove, isEmpty);
      final back = TvTrackRules.historyDiff(aired: aired, watched: {1001, 1002, 1003, 2001}, previous: 1003, target: 1001);
      expect(back.add, isEmpty);
      expect(back.remove, [1002, 1003]);
      final rewatch = TvTrackRules.historyDiff(aired: aired, watched: {1001, 1002}, previous: null, target: 1001);
      expect(rewatch.isEmpty, isTrue);
    });

    test('Trakt status is derived from history', () {
      AnimeStatus? status(int watched, {bool ended = false, bool listed = false, MediaKind kind = MediaKind.tv}) =>
          TvTrackRules.traktStatus(kind: kind, watchedCount: watched, airedCount: 3, ended: ended, onWatchlist: listed);
      expect(status(0), isNull);
      expect(status(0, listed: true), AnimeStatus.planToWatch);
      expect(status(2), AnimeStatus.watching);
      expect(status(3, ended: true), AnimeStatus.completed);
      expect(status(1, kind: MediaKind.movie), AnimeStatus.completed);
    });

    test('stepping and grouping', () {
      expect(TvTrackRules.stepped(1001, -1), 0);
      expect(TvTrackRules.stepped(2001, -1), 2001);
      expect(TvTrackRules.stepped(2005, 1), 2006);
      final groups = TvTrackRules.bySeason([2002, 1001, 2001]);
      expect(groups.map((g) => g.season), [1, 2]);
      expect(groups.last.episodes, [1, 2]);
    });

    test('a movie toggle and rewatch', () {
      final movie = track(tracker: MediaTracker.trakt, total: 1, status: AnimeStatus.planToWatch);
      final watched = TvTrackRules.movieWatched(movie, now: 50)!;
      expect(watched.animeStatus, AnimeStatus.completed);
      expect(watched.finishDate, 50);
      expect(TvTrackRules.isMovieRewatch(watched), isTrue);
      expect(TvTrackRules.movieWatched(watched, now: 60), isNull);
      final undone = TvTrackRules.movieToggled(watched, watched: false, now: 70);
      expect(undone.animeStatus, AnimeStatus.planToWatch);
      expect(undone.lastEpisodeSeen, 0);
    });

    test('scope and wording', () {
      expect(TrackerScope.trackers(MediaKind.anime), MediaTracker.animeTrackers);
      expect(TrackerScope.allows(MediaTracker.trakt, MediaKind.movie), isTrue);
      expect(TrackerScope.allows(MediaTracker.aniList, MediaKind.movie), isFalse);
      expect(TrackerScope.tracksWithLine(MediaKind.tv), 'Tracks with Trakt & Simkl');
      expect(TvTrackRules.updatedMessage([MediaTracker.trakt], MediaKind.tv, 1005), 'Trakt updated · S1E5');
      expect(TvTrackRules.askMessage([MediaTracker.simkl], MediaKind.tv, 2001), 'Update Simkl to S2E1?');
      expect(TvTrackRules.catchUpMessage(MediaTracker.trakt, MediaKind.movie, 1), 'Trakt has it as watched');
    });
  });

  group('ScrobblePolicy', () {
    test('play starts, pause only after a start, watched stops at 80 or more', () {
      final policy = ScrobblePolicy();
      expect(policy.onPause(1, progress: 1, now: 0), isEmpty);
      expect(policy.onPlay(1, progress: 0, now: 0), [const ScrobbleSend(ScrobbleAction.start, 0, 1)]);
      expect(policy.onPause(1, progress: 10, now: 10000), [const ScrobbleSend(ScrobbleAction.pause, 10, 1)]);
      final watched = policy.onWatched(1, progress: 50, now: 20000);
      expect(watched.single.action, ScrobbleAction.stop);
      expect(watched.single.progress, 80);
      expect(policy.onClose(progress: 90, now: 30000), isEmpty);
      expect(policy.onPlay(1, progress: 90, now: 40000), isEmpty);
    });

    test('closing early stops below 80, switching episodes stops the previous one', () {
      final close = ScrobblePolicy()..onPlay(1, progress: 0, now: 0);
      expect(close.onClose(progress: 95, now: 10000).single.progress, 79);
      final switching = ScrobblePolicy()..onPlay(1, progress: 30, now: 0);
      final out = switching.onPlay(2, progress: 0, now: 20000);
      expect(out.first, const ScrobbleSend(ScrobbleAction.stop, 30, 1));
      expect(out.last.action, ScrobbleAction.start);
      expect(out.last.episodeId, 2);
    });

    test('repeat starts inside the gap are dropped', () {
      final policy = ScrobblePolicy();
      policy.onPlay(1, progress: 0, now: 0);
      expect(policy.onPlay(1, progress: 1, now: 1000), isEmpty);
      expect(ScrobblePolicy.percent(positionMs: 50, durationMs: 200), 25);
      expect(ScrobblePolicy.percent(positionMs: 50, durationMs: 0), 0);
    });
  });
}
