import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/personal_score_sync.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/features/habits/personal_store.dart' show SeriesKey;

void main() {
  final whole = MangaScoreScale.of(TrackerId.myAnimeList, AniListScoreFormat.point10)!;
  final stars = MangaScoreScale.of(TrackerId.aniList, AniListScoreFormat.point5)!;

  test('scales convert both ways; trackers without scores have none', () {
    expect(whole.trackerScore(7), 7);
    expect(whole.trackerScore(null), 0);
    expect(whole.personalScore(0), isNull);
    expect(stars.trackerScore(8), 70); // 4 stars, the nearest to 80
    expect(stars.personalScore(70), 7);
    expect(MangaScoreScale.of(TrackerId.shikimori, AniListScoreFormat.point10), isNull);
  });

  test('the conflict rule, as iOS ScoreSyncLogic', () {
    ScoreSyncDecision d({int? personal, int? local, double tracker = 0, ScoreSyncSeen? seen}) =>
        ScoreSyncLogic.decide(personal: personal, localChangedAt: local, trackerScore: tracker, seen: seen, scale: whole);
    expect(d(personal: 7, tracker: 7), isA<ScoreInSync>());
    expect(d(tracker: 6), const ScoreTakeTracker(6));
    expect(d(personal: 5, tracker: 8, seen: const ScoreSyncSeen(score: 5, at: 10)), const ScoreTakeTracker(8));
    expect(d(personal: 5, local: 20, tracker: 8, seen: const ScoreSyncSeen(score: 5, at: 10)), isA<ScorePushLocal>());
    expect(d(personal: 5, tracker: 8), isA<ScoreKeep>());
    expect(d(personal: 5, tracker: 0, seen: const ScoreSyncSeen(score: 5, at: 10)), isA<ScoreKeep>());
  });

  test('the ledger round-trips as JSON', () {
    final ledger = ScoreSyncLedger(localChanged: {'1\n/a': 5}, seen: {'1\n/a\n2': const ScoreSyncSeen(score: 70, at: 9)});
    final back = ScoreSyncLedger.decode(ledger.encode());
    expect(back.localChanged, {'1\n/a': 5});
    expect(back.seen['1\n/a\n2']!.score, 70);
    expect(ScoreSyncLedger.decode('nonsense').seen, isEmpty);
  });

  test('a changed personal score goes to each linked, logged-in tracker in its scale', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await ScoreSyncStore.open();
    final manga = MangaRecord(id: 1, source: 3, url: '/a', title: 'A');
    final sent = <TrackRecord>[];
    final sync = PersonalScoreSync(
      store: store,
      isLoggedIn: (t) => t == TrackerId.myAnimeList || t == TrackerId.aniList,
      scale: (t) => MangaScoreScale.of(t, AniListScoreFormat.point100),
      update: (t) async {
        sent.add(t);
        return t;
      },
      personalScore: (_) => 8,
      setPersonalScore: (_, _) async {},
      tracksOf: (_) => [
        TrackRecord(mangaId: 1, syncId: TrackerId.myAnimeList.id, mediaId: 5, title: 'A', score: 3),
        TrackRecord(mangaId: 1, syncId: TrackerId.aniList.id, mediaId: 6, title: 'A', score: 80),
        TrackRecord(mangaId: 1, syncId: TrackerId.kitsu.id, mediaId: 7, title: 'A'),
      ],
      mangaById: (_) => manga,
      now: () => 100,
    );
    expect(await sync.personalScoreChanged(manga), isTrue);
    expect([for (final t in sent) (t.syncId, t.score)], [(TrackerId.myAnimeList.id, 8.0)]);
    expect(store.localChanged(SeriesKey.manga(manga)), 100);
  });
}
