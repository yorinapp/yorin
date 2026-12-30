/// A year's reading (iOS `YearReview`): chapters finished, active reading time, top series, the longest run of days
/// with reading and the busiest day. Worked out from the finished chapters and the reading time per day; years
/// before reading time was measured fall back to the history's.
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import 'habit_dates.dart';
import 'habit_logic.dart';
import 'recap_models.dart';

class YearSeries {
  const YearSeries({required this.mangaId, required this.title, required this.chapters});
  final int mangaId;
  final String title;
  final int chapters;
}

class YearReview {
  YearReview({
    required this.year,
    this.chapters = 0,
    this.time = 0,
    this.seriesCount = 0,
    this.topSeries = const [],
    this.longestStreak = 0,
    this.activeDays = 0,
    this.busiestDay,
  });

  factory YearReview.from({
    required int year,
    required List<ChapterFinish> finishes,
    required Map<String, Millis> times,
    required Millis historyTime,
  }) {
    final prefix = '${year.toString().padLeft(4, '0')}-';
    final inYear = [for (final f in finishes) if (HabitDates.fromMillis(f.finishedAt).year == year) f];
    final measured = times.entries.where((e) => e.key.startsWith(prefix)).fold<int>(0, (a, e) => a + e.value);
    final perSeries = <int, List<ChapterFinish>>{};
    for (final f in inYear) {
      perSeries.putIfAbsent(f.mangaId, () => []).add(f);
    }
    final ranked = [
      for (final e in perSeries.entries) YearSeries(mangaId: e.key, title: e.value.first.mangaTitle, chapters: e.value.length),
    ]..sort((a, b) => a.chapters != b.chapters ? b.chapters.compareTo(a.chapters) : a.title.compareTo(b.title));
    final perDay = <DateTime, int>{};
    for (final f in inYear) {
      final day = HabitDates.startOfDay(HabitDates.fromMillis(f.finishedAt));
      perDay[day] = (perDay[day] ?? 0) + 1;
    }
    final days = [
      for (final d in daysOf(year)) RecapDay(date: d, chapters: perDay[d] ?? 0, time: times[ReadingDay.key(d)] ?? 0),
    ];
    RecapDay? busiest;
    for (final d in days) {
      if (d.chapters > 0 && (busiest == null || d.chapters > busiest.chapters)) busiest = d;
    }
    return YearReview(
      year: year,
      chapters: inYear.length,
      time: measured > 0 ? measured : historyTime,
      seriesCount: perSeries.length,
      topSeries: ranked.take(5).toList(),
      longestStreak: Recap.longestStreakOf(days),
      activeDays: perDay.length,
      busiestDay: busiest,
    );
  }

  final int year;
  final int chapters;
  final Millis time;
  final int seriesCount;

  /// Most chapters first; at most five.
  final List<YearSeries> topSeries;
  final int longestStreak;
  final int activeDays;
  final RecapDay? busiestDay;

  bool get isEmpty => chapters == 0;

  /// Local midnights of the year, first to last.
  static List<DateTime> daysOf(int year) {
    final end = DateTime(year + 1);
    final days = <DateTime>[];
    for (var d = DateTime(year); d.isBefore(end); d = HabitDates.addDays(d, 1)) {
      days.add(d);
    }
    return days;
  }
}
