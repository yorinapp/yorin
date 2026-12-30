import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/account_models.dart';
import 'package:yorin/data/account/continue_on.dart';
import 'package:yorin/features/account/account_state.dart';
import 'package:yorin/features/account/continue_on/continue_on_widgets.dart';
import 'package:yorin/features/account/friends/recommendations.dart';
import 'package:yorin/features/account/sync/sync_schedule.dart';
import 'package:yorin/features/account/widgets/account_widgets.dart';

AccountRecommendation _rec(String id, String kind, {bool seen = false, int day = 1}) => AccountRecommendation(
  id: id,
  sender: 'u1',
  recipient: 'me',
  kind: kind,
  item: const SharedTitle(title: 'T', itemKey: 'manga:1:/t'),
  note: '',
  seen: seen,
  createdAt: DateTime.utc(2026, 12, day),
);

void main() {
  group('RecommendationList', () {
    test('counts, groups and orders newest first', () {
      final list = RecommendationList([
        _rec('a', 'anime', day: 1),
        _rec('b', 'manga', day: 3),
        _rec('c', 'movie', seen: true, day: 2),
        _rec('d', 'novel', day: 4),
      ], dismissed: {'d'});
      expect(list.counts[RecommendationFilter.all], 3);
      expect(list.counts[RecommendationFilter.books], isNull);
      expect(list.fresh.map((r) => r.id), ['b', 'a']);
      expect(list.earlier.map((r) => r.id), ['c']);
      expect(list.filters, [
        RecommendationFilter.all,
        RecommendationFilter.anime,
        RecommendationFilter.manga,
        RecommendationFilter.moviesTV,
      ]);
    });

    test('filters by type', () {
      final list = RecommendationList([_rec('a', 'anime'), _rec('b', 'tv')], filter: RecommendationFilter.moviesTV);
      expect(list.fresh.map((r) => r.id), ['b']);
    });
  });

  group('SyncSchedule', () {
    final now = DateTime(2026, 12, 15, 12);
    test('manual never syncs, automatic always', () {
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.manual, trigger: SyncTrigger.foreground, now: now), isFalse);
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.automatic, trigger: SyncTrigger.readingPosition, now: now), isTrue);
    });
    test('daily waits 24 hours and ignores reading', () {
      final recent = now.subtract(const Duration(hours: 3));
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.daily, trigger: SyncTrigger.foreground, lastSync: recent, now: now), isFalse);
      expect(SyncSchedule.shouldSync(frequency: SyncFrequency.daily, trigger: SyncTrigger.chapterFinished, now: now), isFalse);
      expect(SyncSchedule.nextAutomaticSync(frequency: SyncFrequency.daily, lastSync: recent, now: now), recent.add(const Duration(hours: 24)));
    });
    test('the old switch maps to a frequency', () {
      expect(SyncFrequency.stored(null, legacyAutomatic: false), SyncFrequency.manual);
      expect(SyncFrequency.stored('daily'), SyncFrequency.daily);
    });
  });

  group('text', () {
    test('ago', () {
      final now = DateTime(2026, 12, 15, 12);
      expect(accountAgo(now.subtract(const Duration(seconds: 10)), now: now), 'just now');
      expect(accountAgo(now.subtract(const Duration(minutes: 2)), now: now), '2 min ago');
      expect(accountAgo(now.subtract(const Duration(hours: 3)), now: now), '3 hr ago');
    });

    test('card detail and action', () {
      const media = NowPlayingRecord(
        deviceId: 'b',
        deviceName: 'TV',
        kind: NowPlayingKind.media,
        itemKey: 'media:1:/x',
        unitKey: 'ep:1:4',
        unitLabel: 'S1 E4',
        position: 1421000,
        length: 1450000,
        state: NowPlayingState.paused,
        at: 0,
      );
      expect(ContinueOnCardView.detail(media, 1421000), 'S1 E4 · 23:41 of 24:10');
      expect(ContinueOnCardView.action(media, 1421000), 'Watch here from 23:41');
      expect(HandoffTarget.forRecord(media), isNull);
    });

    test('Friends row detail and badge', () {
      const state = AccountState();
      expect(state.badgeCount, 0);
    });
  });
}
