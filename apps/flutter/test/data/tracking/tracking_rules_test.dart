import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/data/tracking/tracker_models.dart';
import 'package:yorin/data/tracking/tracker_refresh.dart';

TrackRecord track({
  int sync = 2,
  int status = 5,
  double read = 0,
  int total = 10,
  int start = 0,
  int finish = 0,
  int manga = 1,
}) =>
    TrackRecord(
      mangaId: manga,
      syncId: sync,
      mediaId: 100,
      title: 'T',
      status: status,
      lastChapterRead: read,
      totalChapters: total,
      startDate: start,
      finishDate: finish,
    );

ChapterRecord chapter(int id, double number, {bool read = false, int manga = 1}) =>
    ChapterRecord(id: id, mangaId: manga, url: '/$id', name: 'c$id', chapterNumber: number, read: read);

void main() {
  group('TrackRules.progressed', () {
    test('never lowers progress', () {
      expect(TrackRules.progressed(track(read: 3, status: 1), 3), isNull);
      expect(TrackRules.progressed(track(read: 3, status: 1), 2), isNull);
    });

    test('planning becomes reading and gets a start date', () {
      final updated = TrackRules.progressed(track(), 3, now: 1000)!;
      expect(updated.status, TrackerId.aniList.readingStatus);
      expect(updated.lastChapterRead, 3);
      expect(updated.startDate, 1000);
      expect(updated.finishDate, 0);
    });

    test('paused becomes reading, a kept start date stays', () {
      final updated = TrackRules.progressed(track(status: 3, read: 1, start: 50), 2, now: 1000)!;
      expect(updated.status, 1);
      expect(updated.startDate, 50);
    });

    test('the last chapter completes it', () {
      final updated = TrackRules.progressed(track(status: 1, read: 9), 10, now: 2000)!;
      expect(updated.status, TrackerId.aniList.completedStatus);
      expect(updated.finishDate, 2000);
    });

    test('rounds the chapter down, as J2K', () {
      expect(TrackRules.progressed(track(status: 1), 4.5, now: 1)!.lastChapterRead, 4);
    });

    test('uses each tracker its own statuses', () {
      final mu = TrackRules.progressed(track(sync: TrackerId.mangaUpdates.id, status: 1, total: 0), 2, now: 1)!;
      expect(mu.status, 0, reason: 'wish list 1 is MangaUpdates planning and becomes the reading list 0');
      final mal = TrackRules.progressed(track(sync: TrackerId.myAnimeList.id, status: 6), 2, now: 1)!;
      expect(mal.status, 1);
      final hikka = TrackRules.progressed(track(sync: TrackerId.hikka.id, status: 4), 2, now: 1)!;
      expect(hikka.status, 0);
    });
  });

  group('highestMarkedRead and readBehind', () {
    test('highest chapter per manga, unnumbered skipped', () {
      final highest = TrackRules.highestMarkedRead([
        chapter(1, 3),
        chapter(2, 7),
        chapter(3, -1),
        chapter(4, 2, manga: 2),
      ]);
      expect(highest, {1: 7, 2: 2});
    });

    test('unread chapters up to the furthest tracker', () {
      final chapters = [chapter(1, 1, read: true), chapter(2, 2), chapter(3, 3), chapter(4, 4)];
      final behind = TrackRules.readBehind(chapters, [track(read: 3), track(sync: 1, read: 2)])!;
      expect(behind.progress, 3);
      expect(behind.chapterIds, [2, 3]);
    });

    test('nothing when read here is already ahead', () {
      expect(TrackRules.readBehind([chapter(1, 1, read: true)], [track(read: 1)]), isNull);
      expect(TrackRules.readBehind([chapter(1, 1)], [track(read: 0)]), isNull);
    });
  });

  group('TrackMerge', () {
    test('the tracker wins, empty fields keep the local value', () {
      final local = track(status: 1, read: 2, start: 10).copyWith(id: 9, trackingUrl: 'u');
      final remote = TrackRecord(
        mangaId: 0,
        syncId: 2,
        mediaId: 100,
        title: '',
        status: 2,
        lastChapterRead: 5,
        score: 80,
      );
      final result = TrackMerge.merge(local: local, remote: remote);
      expect(result.push, isNull);
      expect(result.merged.id, 9);
      expect(result.merged.mangaId, 1);
      expect(result.merged.title, 'T');
      expect(result.merged.trackingUrl, 'u');
      expect(result.merged.status, 2);
      expect(result.merged.lastChapterRead, 5);
      expect(result.merged.startDate, 10);
      expect(result.merged.totalChapters, 10);
    });

    test('local progress the tracker has not seen is kept and sent', () {
      final local = track(status: 1, read: 6);
      final remote = track(status: 1, read: 4).copyWith(title: 'T');
      final result = TrackMerge.merge(local: local, remote: remote);
      expect(result.push, isNotNull);
      expect(result.push!.lastChapterRead, 6);
      expect(result.merged.lastChapterRead, 6);
    });

    test('changes compares every field', () {
      final a = track(status: 1, read: 1);
      expect(TrackMerge.merge(local: a, remote: a).changes(a), isFalse);
      expect(TrackMerge.merge(local: a, remote: a.copyWith(score: 3)).changes(a), isTrue);
    });
  });

  group('TrackerReadDecision', () {
    final chapters = [chapter(1, 1), chapter(2, 2)];
    final tracks = [track(read: 2)];

    test('never does nothing', () {
      expect(
        TrackerReadDecision.decide(mode: TrackerReadSyncMode.never, chapters: chapters, tracks: tracks, interactive: true),
        isA<ReadNothing>(),
      );
    });

    test('always marks, also in a library update', () {
      final d = TrackerReadDecision.decide(mode: TrackerReadSyncMode.always, chapters: chapters, tracks: tracks, interactive: false);
      expect(d, isA<ReadMark>());
      expect((d as ReadMark).chapterIds, [1, 2]);
    });

    test('ask only asks when interactive and past the dismissed progress', () {
      expect(
        TrackerReadDecision.decide(mode: TrackerReadSyncMode.ask, chapters: chapters, tracks: tracks, interactive: false),
        isA<ReadNothing>(),
      );
      expect(
        TrackerReadDecision.decide(mode: TrackerReadSyncMode.ask, chapters: chapters, tracks: tracks, dismissedProgress: 2, interactive: true),
        isA<ReadNothing>(),
      );
      final ask = TrackerReadDecision.decide(mode: TrackerReadSyncMode.ask, chapters: chapters, tracks: tracks, dismissedProgress: 1, interactive: true);
      expect(ask, isA<ReadAsk>());
      expect((ask as ReadAsk).count, 2);
    });

    test('the leader is the tracker furthest along', () {
      expect(TrackerReadDecision.leader([track(sync: 2, read: 1), track(sync: 1, read: 5)]), TrackerId.myAnimeList);
    });
  });

  group('TrackSyncResult.message', () {
    test('synced and failed', () {
      expect(TrackSyncResult.message(const []), isNull);
      expect(
        TrackSyncResult.message(const [TrackSyncResult(tracker: TrackerId.aniList, chapter: 144)]),
        'Synced to AniList · ch 144',
      );
      expect(
        TrackSyncResult.message(const [
          TrackSyncResult(tracker: TrackerId.aniList, chapter: 1, error: 'x'),
          TrackSyncResult(tracker: TrackerId.kitsu, chapter: 1),
        ]),
        "Couldn't sync to AniList",
      );
      expect(chapterLabel(12.5), '12.5');
    });
  });

  group('scores', () {
    test('AniList formats convert both ways', () {
      expect(AniListScoreFormat.point10.choices.length, 11);
      expect(AniListScoreFormat.point10.scoreForIndex(7), 70);
      expect(AniListScoreFormat.point10.indexForScore(70), 7);
      expect(AniListScoreFormat.point5.scoreForIndex(3), 50);
      expect(AniListScoreFormat.point5.indexForScore(50), 3);
      expect(AniListScoreFormat.point3.indexForScore(85), 3);
      expect(AniListScoreFormat.point100.display(87), '87');
      expect(AniListScoreFormat.point5.display(90), '5 ★');
      expect(AniListScoreFormat.point3.display(20), '😦');
      expect(AniListScoreFormat.point10Decimal.display(75), '7.5');
      expect(AniListScoreFormat.fromApi('POINT_5'), AniListScoreFormat.point5);
      expect(AniListScoreFormat.fromApi('nope'), AniListScoreFormat.point10);
    });

    test('Kitsu halves', () {
      expect(KitsuScores.choices.first, '0');
      expect(KitsuScores.choices[1], '1');
      expect(KitsuScores.choices[2], '1.5');
      expect(KitsuScores.choices.last, '10');
      expect(KitsuScores.scoreForIndex(2), 1.5);
      expect(KitsuScores.indexForScore(1.5), 2);
      expect(KitsuScores.indexForScore(0), 0);
    });

    test('MangaUpdates tenths', () {
      expect(MangaUpdatesScores.choices.first, '-');
      expect(MangaUpdatesScores.choices[1], '1.0');
      expect(MangaUpdatesScores.choices.last, '10.0');
      expect(MangaUpdatesScores.scoreForIndex(11), 2.0);
      expect(MangaUpdatesScores.indexForScore(2.0), 11);
      expect(MangaUpdatesScores.indexForScore(0), 0);
    });
  });

  group('TrackerId', () {
    test('stored ids never change', () {
      expect({for (final t in TrackerId.values) t.id: t.title}, {
        1: 'MyAnimeList',
        2: 'AniList',
        3: 'Kitsu',
        4: 'Shikimori',
        5: 'Bangumi',
        6: 'Komga',
        7: 'MangaUpdates',
        8: 'Kavita',
        9: 'Suwayomi',
        10: 'Hikka',
        11: 'MangaBaka',
        12: 'Comick',
        101: 'Simkl',
        7701: 'Trakt',
        7702: 'Hardcover',
        7710: 'Novel Updates',
        7711: 'NovelList',
      });
      expect(TrackerId.fromId(7), TrackerId.mangaUpdates);
      expect(TrackerId.fromId(99), isNull);
    });

    test('manga trackers leave out Movies & TV, books and the novel sites', () {
      expect(TrackerId.mangaTrackers, isNot(contains(TrackerId.trakt)));
      expect(TrackerId.mangaTrackers, isNot(contains(TrackerId.novelUpdates)));
      expect(TrackerId.mangaTrackers, isNot(contains(TrackerId.novelList)));
      expect(TrackerId.mangaTrackers, isNot(contains(TrackerId.hardcover)));
      expect(TrackerId.mangaTrackers.length, 12);
    });

    test('every tracker has its reading status in its list', () {
      for (final t in TrackerId.values) {
        expect(t.statuses.map((s) => s.value), contains(t.readingStatus), reason: t.title);
        expect(t.statuses.map((s) => s.value), contains(t.completedStatus), reason: t.title);
      }
    });

    test('OAuth trackers have a callback host the link parser knows', () {
      for (final t in TrackerId.values.where((t) => t.loginKind == TrackerLoginKind.oauth && t.isAvailable)) {
        expect(t.callbackHost, isNotNull, reason: t.title);
      }
    });
  });

  group('helpers', () {
    test('HTML entities and dates', () {
      expect(htmlDecoded('Tom &amp; Jerry &quot;x&quot; &#039;y&#039;'), 'Tom & Jerry "x" \'y\'');
      expect(isoDayFromMillis(0), '');
      expect(isoDayFromMillis(millisFromIsoDay('2024-03-09')), '2024-03-09');
      expect(millisFromIsoDay(null), 0);
      expect(millisFromIsoDay('2024-03-09T00:00:00.000Z'), millisFromIsoDay('2024-03-09'));
    });
  });

  group('TrackerRequestLimiter', () {
    test('holds the third request until one finishes', () async {
      final limiter = TrackerRequestLimiter(spacing: Duration.zero);
      await limiter.acquire(1);
      await limiter.acquire(1);
      var third = false;
      final waiting = limiter.acquire(1).then((_) => third = true);
      await Future<void>.delayed(Duration.zero);
      expect(third, isFalse);
      limiter.release(1);
      await waiting;
      expect(third, isTrue);
      // Another tracker has its own slots.
      await limiter.acquire(2);
    });
  });

  group('TrackRefresher', () {
    test('merges, saves and pushes local progress', () async {
      final saved = <TrackRecord>[];
      final pushed = <TrackRecord>[];
      final refresher = TrackRefresher(
        limiter: TrackerRequestLimiter(spacing: Duration.zero),
        isAvailable: (_) => true,
        fetch: (t) async => t.copyWith(lastChapterRead: 1, status: 1),
        push: (t) async => pushed.add(t),
        save: (t) async => saved.add(t),
      );
      final report = await refresher.refresh([track(status: 1, read: 4)]);
      expect(report.changed, 1);
      expect(report.pushed, [TrackerId.aniList]);
      expect(saved.single.lastChapterRead, 4);
      expect(pushed.single.lastChapterRead, 4);
    });

    test('a rejected login is reported and the rest of that tracker is skipped', () async {
      var calls = 0;
      final refresher = TrackRefresher(
        limiter: TrackerRequestLimiter(spacing: Duration.zero, maxConcurrent: 1),
        isAvailable: (_) => true,
        fetch: (t) async {
          calls++;
          throw TrackerException.loginExpired(TrackerId.aniList);
        },
        push: (_) async {},
        save: (_) async {},
      );
      final report = await refresher.refresh([track(manga: 1), track(manga: 2)]);
      expect(report.expired, {TrackerId.aniList});
      expect(calls, 1);
      expect(report.tracks.length, 2);
    });

    test('three failures in a row stop a tracker', () async {
      var calls = 0;
      final refresher = TrackRefresher(
        limiter: TrackerRequestLimiter(spacing: Duration.zero, maxConcurrent: 1),
        isAvailable: (_) => true,
        fetch: (t) async {
          calls++;
          throw const TrackerException.api('down');
        },
        push: (_) async {},
        save: (_) async {},
      );
      final report = await refresher.refresh([for (var i = 1; i <= 6; i++) track(manga: i)]);
      expect(calls, TrackRefresher.failureLimit);
      expect(report.failed, {TrackerId.aniList});
    });
  });
}
