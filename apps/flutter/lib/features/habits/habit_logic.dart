/// Chapters finished per day, the goal and its streak, the reading clock, catch-up and the series' reading stats
/// (iOS `ReadingHabits.swift`, `SeriesReadingStats.swift`, `HabitStatsCards.swift`'s `HeatmapGrid`).
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';

/// Local days as text ("2026-11-14"), as `reading_days` stores them.
abstract final class ReadingDay {
  static String key(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static DateTime? date(String key) {
    final parts = key.split('-').map(int.tryParse).toList();
    if (parts.length != 3 || parts.any((p) => p == null)) return null;
    return DateTime(parts[0]!, parts[1]!, parts[2]!);
  }

  /// `start ..< end` of the day holding [date], in milliseconds.
  static (Millis, Millis) range(DateTime date) {
    final start = HabitDates.startOfDay(date);
    return (start.millisecondsSinceEpoch, HabitDates.addDays(start, 1).millisecondsSinceEpoch);
  }
}

/// Consecutive days with reading, ending today, or yesterday when nothing is read yet today (the streak is still
/// alive until the day ends). [readDays] are starts of days (iOS `ReadingActivity.streak`).
int readingStreak(Set<DateTime> readDays, DateTime today) {
  var day = today;
  if (!readDays.contains(day)) {
    final yesterday = HabitDates.addDays(day, -1);
    if (!readDays.contains(yesterday)) return 0;
    day = yesterday;
  }
  var count = 0;
  while (readDays.contains(day)) {
    count++;
    day = HabitDates.addDays(day, -1);
  }
  return count;
}

/// Chapters finished per day and what the "today" pill says (iOS `HabitSummary`).
class HabitSummary {
  HabitSummary({required List<Millis> finishTimes, required DateTime now, int? goal})
      : goal = goal == null ? null : (goal < 1 ? 1 : goal) {
    for (final time in finishTimes) {
      final day = HabitDates.startOfDay(HabitDates.fromMillis(time));
      perDay[day] = (perDay[day] ?? 0) + 1;
    }
    final day = HabitDates.startOfDay(now);
    today = perDay[day] ?? 0;
    final g = this.goal;
    if (g != null) {
      final met = {for (final e in perDay.entries) if (e.value >= g) e.key};
      goalStreak = readingStreak(met, day);
    }
  }

  factory HabitSummary.empty() => HabitSummary(finishTimes: const [], now: DateTime.now());

  /// Chapters finished per local day (keys are starts of days).
  final Map<DateTime, int> perDay = {};
  late final int today;

  /// Null while the daily goal is off.
  final int? goal;
  int goalStreak = 0;

  bool get goalMet => goal != null && today >= goal!;

  int? get remaining => goal == null ? null : (goal! - today < 0 ? 0 : goal! - today);

  /// 0 to 1 towards the goal.
  double get progress => goal == null ? 0 : (today / goal!).clamp(0, 1).toDouble();

  /// The reader's note when a chapter is finished: "Chapter 7 today · 3 left to goal".
  static String toastText({required int today, int? goal}) {
    final l10n = currentL10n();
    final count = l10n.habitsToastChapterToday(today);
    if (goal == null) return count;
    if (today < goal) return l10n.habitsToastLeftToGoal(count, goal - today);
    return today == goal ? l10n.habitsToastGoalReached(count) : count;
  }

  /// The spoken answer to "How many chapters did I read today".
  static String spokenAnswer({required int today, int? goal, required int streak}) {
    final l10n = currentL10n();
    var answer = today == 0 ? l10n.habitsSpokenNoneToday : l10n.habitsSpokenReadToday(today);
    if (goal != null) {
      if (today >= goal) {
        answer += ' ${streak > 1 ? l10n.habitsSpokenGoalReachedStreak(goal, streak) : l10n.habitsSpokenGoalReached(goal)}';
      } else {
        answer += ' ${l10n.habitsSpokenMoreForGoal(goal - today, goal)}';
      }
    }
    return answer;
  }
}

/// Active reading time in the reader. Time counts between page turns, at most [idleLimit] after the last one, and
/// not while paused. Time is kept per local day, split at midnight, until taken for saving (iOS `ReadingClock`).
class ReadingClock {
  static const idleLimit = Duration(seconds: 120);

  DateTime? _lastActivity;
  final Map<String, Millis> _pending = {};

  DateTime? get lastActivity => _lastActivity;
  Map<String, Millis> get pending => Map.unmodifiable(_pending);

  /// A page turn: counts the time since the last one.
  void activity(DateTime now) {
    _accrue(now);
    _lastActivity = now;
  }

  /// The app went away or the reader closed: counts up to now and stops.
  void pause(DateTime now) {
    _accrue(now);
    _lastActivity = null;
  }

  /// The reader is back in front: counting starts again from now.
  void resume(DateTime now) => _lastActivity = now;

  /// The time counted so far, cleared.
  Map<String, Millis> takePending() {
    final taken = Map<String, Millis>.of(_pending);
    _pending.clear();
    return taken;
  }

  void _accrue(DateTime now) {
    final last = _lastActivity;
    if (last == null || !now.isAfter(last)) return;
    var start = last;
    final cap = last.add(idleLimit);
    final end = now.isBefore(cap) ? now : cap;
    while (start.isBefore(end)) {
      final midnight = DateTime(start.year, start.month, start.day + 1);
      final stop = end.isBefore(midnight) ? end : midnight;
      final key = ReadingDay.key(start);
      _pending[key] = (_pending[key] ?? 0) + stop.difference(start).inMilliseconds;
      start = stop;
    }
  }
}

/// "You stopped at Ch. 84 · 23 new since": a series not opened for [days] or more that has unread chapters.
abstract final class CatchUp {
  static const days = 30;
  static const hiddenKey = 'habits_catch_up_hidden';

  static bool isDueAt({required Millis lastRead, required int unread, required DateTime now}) {
    if (unread <= 0 || lastRead <= 0) return false;
    final cutoff = DateTime(now.year, now.month, now.day - days, now.hour, now.minute, now.second);
    return !HabitDates.fromMillis(lastRead).isAfter(cutoff);
  }

  static bool isDue(SeriesLastRead series, {required DateTime now, required Map<String, Millis> hidden}) {
    if (hidden['${series.id}'] == series.lastRead) return false;
    return isDueAt(lastRead: series.lastRead, unread: series.unread, now: now);
  }

  static String text(SeriesLastRead series) {
    final l10n = currentL10n();
    final fresh = l10n.habitsCatchUpNewSince(series.unread);
    if (series.chapterNumber < 0) return l10n.habitsCatchUpStoppedAt(series.chapterName, fresh);
    return l10n.habitsCatchUpStoppedAtChapter(chapterNumberText(series.chapterNumber), fresh);
  }
}

/// Weeks of days for the heatmap: columns of seven days, oldest first, the last holding today, each starting on
/// Monday (iOS uses the calendar's first weekday). Days after today are left out.
abstract final class HeatmapGrid {
  static List<List<DateTime>> weeks({required int count, required DateTime today}) {
    final day = HabitDates.startOfDay(today);
    final offset = (day.weekday - DateTime.monday + 7) % 7;
    final thisWeek = HabitDates.addDays(day, -offset);
    return [
      for (var back = count - 1; back >= 0; back--)
        [
          for (var i = 0; i < 7; i++)
            if (!HabitDates.addDays(thisWeek, -7 * back + i).isAfter(day)) HabitDates.addDays(thisWeek, -7 * back + i),
        ],
    ];
  }

  /// 0 for nothing read, then 1 to 4 by how many chapters.
  static int level(int chapters) => switch (chapters) {
        < 1 => 0,
        1 => 1,
        2 || 3 => 2,
        4 || 5 || 6 => 3,
        _ => 4,
      };
}

/// One series' reading stats for its details page (iOS `SeriesReadingStats`).
class SeriesReadingStats {
  SeriesReadingStats({required SeriesReadingRecord record, required this.unread}) {
    timeRead = record.timeRead / 1000;
    chaptersFinished = record.finishTimes.length;
    started = record.firstRead == null ? null : HabitDates.fromMillis(record.firstRead!);
    lastRead = record.lastRead == null ? null : HabitDates.fromMillis(record.lastRead!);
    readingDays = {for (final t in record.finishTimes) HabitDates.startOfDay(HabitDates.fromMillis(t))}.length;
    final s = started, l = lastRead;
    if (s != null && l != null) {
      chaptersPerDay = SeriesReadingStats.perDay(finished: chaptersFinished, from: s, to: l);
    }
    daysToFinish = SeriesReadingStats.finishDays(unread: unread, perDay: chaptersPerDay);
  }

  /// Active reading time, in seconds.
  late final double timeRead;
  late final int chaptersFinished;
  late final DateTime? started;
  late final DateTime? lastRead;
  late final int readingDays;
  double? chaptersPerDay;
  final int unread;
  int? daysToFinish;

  bool get hasHistory => lastRead != null;

  /// Chapters a day over the local days from [from] to [to], both counted.
  static double? perDay({required int finished, required DateTime from, required DateTime to}) {
    if (finished <= 0) return null;
    final a = from.isBefore(to) ? from : to;
    final b = from.isBefore(to) ? to : from;
    final days = HabitDates.daysBetween(a, b) + 1;
    return finished / (days < 1 ? 1 : days);
  }

  /// Whole days to read [unread] chapters at [perDay], rounded up.
  static int? finishDays({required int unread, double? perDay}) {
    if (unread <= 0) return 0;
    if (perDay == null || perDay <= 0) return null;
    return (unread / perDay).ceil();
  }

  /// "2.5", "1", "0.3": one decimal, none when whole.
  static String rateText(double perDay) {
    final rounded = (perDay * 10).round() / 10;
    return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toStringAsFixed(1);
  }

  /// "At your pace you'll finish in 12 days", or why there is no estimate.
  String get paceText => switch (daysToFinish) {
        0 => currentL10n().habitsPaceCaughtUp,
        final int d => currentL10n().habitsPaceFinishIn(d),
        null => currentL10n().habitsPaceNoEstimate,
      };

  /// The details page's one line: "3h 20m read · 2.5 chapters a day".
  String get summary {
    final l10n = currentL10n();
    final parts = [l10n.habitsSummaryRead(seriesDurationText(timeRead.toInt()))];
    final rate = chaptersPerDay;
    if (rate != null) {
      final text = rateText(rate);
      parts.add(text == '1' ? l10n.habitsOneChapterADay : l10n.habitsChaptersADay(text));
    }
    return parts.join(' · ');
  }
}
