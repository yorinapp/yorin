import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/repositories/stats_repository.dart';
import 'package:yorin/features/habits/habit_dates.dart';
import 'package:yorin/features/habits/habit_logic.dart';
import 'package:yorin/features/habits/personal_store.dart';
import 'package:yorin/features/habits/reading_insights.dart';
import 'package:yorin/features/habits/reading_plan.dart';
import 'package:yorin/features/habits/recap_models.dart';

ReadingSessionEntry entry(DateTime at, {int time = 60000, int id = 1, String? genre}) => ReadingSessionEntry(
      lastRead: at.millisecondsSinceEpoch,
      timeRead: time,
      mangaId: id,
      title: 'Series $id',
      genre: genre,
    );

void main() {
  group('ReadingPlan', () {
    test('dailyCount clamps and drops', () {
      expect(ReadingPlan.dailyCount(null), isNull);
      expect(ReadingPlan.dailyCount(0), isNull);
      expect(ReadingPlan.dailyCount(5), 5);
      expect(ReadingPlan.dailyCount(99), 20);
    });

    test('planProgress counts distinct chapters, caps by left and skips empty series', () {
      final p = ReadingPlan.planProgress(
        queue: const [
          PlanQueueEntry(series: 'a', dailyCount: 4, left: 10),
          PlanQueueEntry(series: 'b', dailyCount: 3, left: 1),
          PlanQueueEntry(series: 'c', dailyCount: 2, left: 0),
          PlanQueueEntry(series: 'd', dailyCount: null, left: 5),
        ],
        finishedToday: const [
          PlanFinished(series: 'a', chapter: '1'),
          PlanFinished(series: 'a', chapter: '1'),
          PlanFinished(series: 'a', chapter: '2'),
        ],
      );
      expect(p.skipped, ['c']);
      expect(p.rows.map((r) => (r.series, r.done, r.target)), [('a', 2, 4), ('b', 0, 1)]);
      expect(p.done, 2);
      expect(p.target, 5);
      expect(p.met, isFalse);
    });

    test('streak counts back from today or yesterday', () {
      final now = DateTime(2026, 11, 14, 12);
      final s = ReadingPlan.streak(now: now, metDays: ['2026-11-13', '2026-11-12', '2026-11-10', '2026-11-09', '2026-11-08']);
      expect(s.current, 2);
      expect(s.longest, 3);
      expect(ReadingPlan.streak(now: now, metDays: ['2026-11-11']).current, 0);
    });

    test('lock state and pin rules', () {
      expect(ReadingPlan.lockState(now: 10, lockOn: true, goalMet: true, unlockedUntil: null, inChapter: false), PlanLockState.locked);
      expect(ReadingPlan.lockState(now: 10, lockOn: true, goalMet: true, unlockedUntil: 20, inChapter: false), PlanLockState.unlocked);
      expect(ReadingPlan.lockState(now: 10, lockOn: true, goalMet: true, unlockedUntil: null, inChapter: true), PlanLockState.open);
      expect(ReadingPlan.pinValid('1234'), isTrue);
      expect(ReadingPlan.pinValid('123'), isFalse);
      expect(ReadingPlan.pinValid('12a4'), isFalse);
      expect(ReadingPlan.pinReset(requestedAt: 0, now: 1000).ready, isFalse);
      expect(ReadingPlan.pinReset(requestedAt: 0, now: ReadingPlan.dayMillis).ready, isTrue);
    });
  });

  group('HabitSummary', () {
    test('counts today and the goal streak', () {
      final now = DateTime(2026, 11, 14, 20);
      int at(int day, [int hour = 9]) => DateTime(2026, 11, day, hour).millisecondsSinceEpoch;
      final s = HabitSummary(finishTimes: [at(14), at(14, 10), at(13), at(13, 11), at(12)], now: now, goal: 2);
      expect(s.today, 2);
      expect(s.goalMet, isTrue);
      expect(s.goalStreak, 2);
      expect(HabitSummary.toastText(today: 3, goal: 5), 'Chapter 3 today · 2 left to goal');
    });
  });

  group('ReadingClock', () {
    test('caps idle time and splits at midnight', () {
      final clock = ReadingClock()..resume(DateTime(2026, 11, 14, 23, 59));
      clock.activity(DateTime(2026, 11, 15, 0, 1));
      final pending = clock.takePending();
      expect(pending['2026-11-14'], 60000);
      expect(pending['2026-11-15'], 60000);
      clock.activity(DateTime(2026, 11, 15, 0, 10));
      expect(clock.takePending()['2026-11-15'], 120000);
    });
  });

  group('CatchUp and heatmap', () {
    test('dates and levels', () {
      expect(HeatmapGrid.level(0), 0);
      expect(HeatmapGrid.level(3), 2);
      expect(HeatmapGrid.level(9), 4);
      final weeks = HeatmapGrid.weeks(count: 3, today: DateTime(2026, 11, 12));
      expect(weeks.length, 3);
      expect(weeks.last.last, DateTime(2026, 11, 12));
      expect(CatchUp.isDueAt(lastRead: DateTime(2026, 10, 1).millisecondsSinceEpoch, unread: 3, now: DateTime(2026, 11, 14)), isTrue);
      expect(CatchUp.isDueAt(lastRead: DateTime(2026, 11, 10).millisecondsSinceEpoch, unread: 3, now: DateTime(2026, 11, 14)), isFalse);
    });

    test('text helpers', () {
      expect(durationText(30000), '0m');
      expect(durationText(3600000 * 3 + 20 * 60000), '3h 20m');
      expect(seriesDurationText(10), 'Under a minute');
      expect(chapterNumberText(84.5), '84.5');
      expect(chapterNumberText(84), '84');
      expect(SeriesReadingStats.finishDays(unread: 10, perDay: 2.5), 4);
      expect(SeriesReadingStats.rateText(2.54), '2.5');
    });
  });

  group('ReadingInsights', () {
    test('sessions join close chapters and genres rank by time', () {
      final t = DateTime(2026, 11, 10, 21);
      final entries = [
        entry(t, time: 600000, genre: 'Action, Drama'),
        entry(t.add(const Duration(minutes: 12)), time: 600000, genre: 'action'),
        entry(t.add(const Duration(hours: 5)), time: 300000, id: 2, genre: 'Drama'),
      ];
      final sessions = ReadingInsights.sessionsOf(entries);
      expect(sessions.length, 2);
      expect(ReadingInsights.longest(sessions)!.chapters, 2);
      final (genres, byTime) = ReadingInsights.genresOf(entries);
      expect(byTime, isTrue);
      expect(genres.first.name, 'Action');
      final insights = ReadingInsights.from(entries, now: DateTime(2026, 11, 14));
      expect(insights.chapterCount, 3);
      expect(insights.weeks.length, ReadingInsights.weeksShown);
      expect(insights.busiestHour!.value, 21);
    });
  });

  group('Recaps', () {
    test('periods and keys', () {
      final week = RecapPeriod(RecapKind.week, containing: DateTime(2026, 11, 12));
      expect(week.start, DateTime(2026, 11, 9));
      expect(week.key, 'week-2026-W46');
      expect(RecapPeriod.fromKey(week.key), week);
      final month = RecapPeriod(RecapKind.month, containing: DateTime(2026, 11, 12));
      expect(month.key, 'month-2026-11');
      expect(RecapPeriod.fromKey('month-2026-11'), month);
      expect(week.previous().start, DateTime(2026, 11, 2));
      expect(week.title(now: DateTime(2026, 11, 12)), 'Nov 9 – 15');
      expect(week.relativeTitle(now: DateTime(2026, 11, 12)), 'This week');
      expect(week.previous().relativeTitle(now: DateTime(2026, 11, 12)), 'Last week');
    });

    test('a recap totals, compares and picks headlines', () {
      final entries = <ReadingSessionEntry>[
        for (var i = 0; i < 6; i++) entry(DateTime(2026, 11, 10, 1, i), id: 1, genre: 'Action'),
        entry(DateTime(2026, 11, 3, 12), id: 2),
      ];
      final library = RecapLibrary(entries: entries, series: const {});
      final period = RecapPeriod(RecapKind.week, containing: DateTime(2026, 11, 10));
      final recap = library.recap(period, now: DateTime(2026, 11, 20));
      expect(recap.totals.chapters, 6);
      expect(recap.previous.chapters, 1);
      expect(recap.isInProgress, isFalse);
      expect(recap.afterMidnight, 6);
      expect(recap.headlines.any((h) => h.kind == 'nightOwl'), isTrue);
      expect(recap.days.length, 7);
      expect(library.periods(RecapKind.week).length, 2);
    });

    test('reminder offers last week once', () {
      final now = DateTime(2026, 11, 18);
      final read = [DateTime(2026, 11, 10)];
      final period = RecapReminder.ready(readDates: read, now: now, seen: {})!;
      expect(period.key, 'week-2026-W46');
      expect(RecapReminder.ready(readDates: read, now: now, seen: {period.key}), isNull);
    });
  });

  group('PersonalStore logic', () {
    test('queue moves, removes and finds the next series', () {
      expect(BingeQueueLogic.adding('a', ['a', 'b']), ['a', 'b']);
      expect(BingeQueueLogic.moving(['a', 'b', 'c'], 0, 2), ['b', 'c', 'a']);
      expect(BingeQueueLogic.next('a', ['a', 'b', 'c'], hasChaptersLeft: (k) => k == 'c'), 'c');
      expect(BingeQueueLogic.next('c', ['a', 'b', 'c'], hasChaptersLeft: (k) => k == 'a'), 'a');
      expect(BingeQueueLogic.next('a', ['a'], hasChaptersLeft: (_) => true), isNull);
    });

    test('series keys round-trip and lists encode', () {
      final key = SeriesKey.of(123, 'https://x/y');
      expect(key.source, 123);
      expect(key.url, 'https://x/y');
      final list = TopList.create(name: 'Top', series: [key]);
      final back = TopList.fromJson(list.toJson());
      expect(back.series.single, key);
      expect(newUuid().length, 36);
      expect(const PersonalRating(score: 5, note: 'x').isEmpty, isFalse);
      expect(const PersonalRating(note: '  ').isEmpty, isTrue);
    });
  });

  test('date helpers', () {
    expect(HabitDates.iosWeekday(DateTime(2026, 11, 15)), 1);
    expect(HabitDates.weekdayName(2), 'Monday');
    expect(HabitDates.time(DateTime(2026, 1, 1, 21, 5)), '9:05 PM');
    expect(countText(1, 'chapter'), '1 chapter');
    expect(countText(0, 'series', 'series'), '0 series');
  });
}
