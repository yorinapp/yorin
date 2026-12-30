import '../../data/db/records.dart';
import '../../l10n/l10n.dart';

/// One history row for the reading card: when a chapter was last read and the time spent (iOS `ReadingLogEntry`).
class ReadingLogEntry {
  const ReadingLogEntry({required this.lastRead, required this.timeRead});
  final Millis lastRead;
  final Millis timeRead;
}

/// The reading card's numbers (iOS `ReadingActivity`): chapters and time read over the last seven days, chapters per
/// day for the bar chart, and the streak of consecutive days with at least one chapter read. Days follow the local
/// time zone.
class ReadingActivity {
  const ReadingActivity({
    this.days = const [],
    this.chapters = 0,
    this.timeRead = 0,
    this.streak = 0,
    this.readToday = false,
    this.hasHistory = false,
  });

  factory ReadingActivity.from(List<ReadingLogEntry> entries, {DateTime? now}) {
    final today = _startOfDay(now ?? DateTime.now());
    final start = DateTime(today.year, today.month, today.day - 6);
    final perDay = <DateTime, int>{};
    var chapters = 0;
    var timeRead = 0;
    // The log is newest first, so neighbours mostly share a day: the last day's bounds are reused rather than
    // building two DateTimes per entry (a large history has tens of thousands of rows).
    DateTime? day;
    var dayStart = 0, dayEnd = 0;
    for (final entry in entries) {
      if (entry.lastRead <= 0) continue;
      if (day == null || entry.lastRead < dayStart || entry.lastRead >= dayEnd) {
        day = _startOfDay(DateTime.fromMillisecondsSinceEpoch(entry.lastRead));
        dayStart = day.millisecondsSinceEpoch;
        dayEnd = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
      }
      perDay[day] = (perDay[day] ?? 0) + 1;
      if (!day.isBefore(start) && !day.isAfter(today)) {
        chapters++;
        timeRead += entry.timeRead < 0 ? 0 : entry.timeRead;
      }
    }
    return ReadingActivity(
      days: [
        for (var i = 0; i < 7; i++)
          () {
            final d = DateTime(start.year, start.month, start.day + i);
            return ReadingDay(date: d, chapters: perDay[d] ?? 0);
          }(),
      ],
      chapters: chapters,
      timeRead: timeRead,
      streak: streakOf(perDay.keys.toSet(), today),
      readToday: perDay.containsKey(today),
      hasHistory: perDay.isNotEmpty,
    );
  }

  /// The last seven days, oldest first, today last.
  final List<ReadingDay> days;
  final int chapters;
  final Millis timeRead;
  final int streak;
  final bool readToday;

  /// Whether anything was ever read; without it the card has nothing to say.
  final bool hasHistory;

  /// Consecutive days with reading, ending today, or yesterday when nothing is read yet today (the streak is still
  /// alive until the day ends). [readDays] are starts of days.
  static int streakOf(Set<DateTime> readDays, DateTime today) {
    var day = today;
    if (!readDays.contains(day)) {
      final yesterday = DateTime(day.year, day.month, day.day - 1);
      if (!readDays.contains(yesterday)) return 0;
      day = yesterday;
    }
    var count = 0;
    while (readDays.contains(day)) {
      count++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  /// The tallest bar, at least one, so an empty week draws flat bars.
  int get maxPerDay {
    var max = 1;
    for (final d in days) {
      if (d.chapters > max) max = d.chapters;
    }
    return max;
  }

  static DateTime _startOfDay(DateTime t) => DateTime(t.year, t.month, t.day);
}

class ReadingDay {
  const ReadingDay({required this.date, required this.chapters});
  final DateTime date;
  final int chapters;
}

/// "1d 2h", "1h 5m", "12m", "0m": a duration as the stats pages show it (iOS `StatsView.duration`: days, hours and
/// minutes, abbreviated, at most two units, zero units left out).
String formatReadDuration(Millis millis, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  if (millis < 60000) return s.recentsDurationMinutes(0);
  final minutes = millis ~/ 60000;
  final parts = [
    (minutes ~/ 1440, s.recentsDurationDays),
    ((minutes ~/ 60) % 24, s.recentsDurationHours),
    (minutes % 60, s.recentsDurationMinutes),
  ];
  final shown = [for (final (n, unit) in parts) if (n > 0) unit(n)];
  return shown.take(2).join(' ');
}
