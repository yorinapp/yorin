/// The stats page's reading insights, worked out from the reading history (iOS `ReadingInsights.swift`): favourite
/// genres, when you read (hour of day, day of week), the longest binge, chapters per week, the most-read series and
/// the average session. History keeps one entry per chapter (its last read and the total time spent on it), so a
/// session is a run of chapters with gaps under [bingeGap].
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import 'habit_dates.dart';

class InsightGenre {
  InsightGenre({required this.name, this.chapters = 0, this.time = 0});
  final String name;
  int chapters;
  Millis time;
}

class InsightBucket {
  const InsightBucket({required this.value, required this.chapters});

  /// Hour 0...23, or an iOS weekday 1...7 (Sunday is 1).
  final int value;
  final int chapters;
}

class InsightWeek {
  const InsightWeek({required this.start, required this.chapters});
  final DateTime start;
  final int chapters;
}

class InsightSeries {
  InsightSeries({required this.mangaId, required this.title, this.chapters = 0, this.time = 0});
  final int mangaId;
  final String title;
  int chapters;
  Millis time;
}

class InsightSession {
  const InsightSession({required this.start, required this.end, required this.chapters});
  final DateTime start;
  final DateTime end;
  final int chapters;

  /// Seconds.
  double get duration => end.difference(start).inMilliseconds / 1000;
}

class ReadingInsights {
  ReadingInsights({
    this.genres = const [],
    this.genresByTime = false,
    this.hours = const [],
    this.weekdays = const [],
    this.weeks = const [],
    this.topSeries = const [],
    this.longestBinge,
    this.averageSession,
    this.sessionCount = 0,
    this.chapterCount = 0,
  });

  factory ReadingInsights.from(List<ReadingSessionEntry> all, {required DateTime now}) {
    final entries = [for (final e in all) if (e.lastRead > 0) e];
    if (entries.isEmpty) return ReadingInsights();
    final (genres, byTime) = ReadingInsights.genresOf(entries);
    final sessions = ReadingInsights.sessionsOf(entries);
    final timed = sessions.where((s) => s.duration > 0).toList();
    return ReadingInsights(
      chapterCount: entries.length,
      genres: genres,
      genresByTime: byTime,
      hours: hoursOf(entries),
      weekdays: weekdaysOf(entries),
      weeks: weeksOf(entries, now: now),
      topSeries: topSeriesOf(entries),
      sessionCount: sessions.length,
      longestBinge: longest(sessions),
      averageSession: timed.isEmpty ? null : timed.map((s) => s.duration).reduce((a, b) => a + b) / timed.length,
    );
  }

  /// Chapters closer together than this belong to one session.
  static const bingeGap = Duration(minutes: 30);
  static const weeksShown = 12;

  /// Most read first; at most six.
  final List<InsightGenre> genres;

  /// Whether [genres] is ranked by time read, or by chapters when no time was recorded.
  final bool genresByTime;

  /// 24 buckets, midnight first.
  final List<InsightBucket> hours;

  /// 7 buckets, starting on Monday.
  final List<InsightBucket> weekdays;

  /// The last [weeksShown] weeks, oldest first, this week last.
  final List<InsightWeek> weeks;

  /// Most chapters first; at most five.
  final List<InsightSeries> topSeries;
  final InsightSession? longestBinge;

  /// Seconds: the mean length of sessions that lasted any time at all.
  final double? averageSession;
  final int sessionCount;
  final int chapterCount;

  bool get isEmpty => chapterCount == 0;

  /// Genres by time read, or by chapters when no entry has a time. Names match ignoring case; ties go to more
  /// chapters, then the name.
  static (List<InsightGenre>, bool) genresOf(List<ReadingSessionEntry> entries, {int limit = 6}) {
    final totals = <String, InsightGenre>{};
    for (final entry in entries) {
      final names = {
        for (final n in (entry.genre ?? '').split(',').map((s) => s.trim()))
          if (n.isNotEmpty) n,
      };
      for (final name in names) {
        final genre = totals.putIfAbsent(name.toLowerCase(), () => InsightGenre(name: name));
        genre.chapters += 1;
        genre.time += entry.timeRead < 0 ? 0 : entry.timeRead;
      }
    }
    final byTime = totals.values.any((g) => g.time > 0);
    final ranked = totals.values.toList()
      ..sort((a, b) {
        if (byTime && a.time != b.time) return b.time.compareTo(a.time);
        if (a.chapters != b.chapters) return b.chapters.compareTo(a.chapters);
        return compareNatural(a.name, b.name);
      });
    return (ranked.take(limit).toList(), byTime);
  }

  /// Chapters finished in each hour of the day.
  static List<InsightBucket> hoursOf(List<ReadingSessionEntry> entries) {
    final counts = List.filled(24, 0);
    for (final e in entries) {
      counts[HabitDates.fromMillis(e.lastRead).hour]++;
    }
    return [for (var h = 0; h < 24; h++) InsightBucket(value: h, chapters: counts[h])];
  }

  /// Chapters finished on each day of the week, from Monday (values are iOS weekdays, Sunday 1).
  static List<InsightBucket> weekdaysOf(List<ReadingSessionEntry> entries) {
    final counts = List.filled(8, 0);
    for (final e in entries) {
      counts[HabitDates.iosWeekday(HabitDates.fromMillis(e.lastRead))]++;
    }
    return [
      for (var i = 0; i < 7; i++)
        () {
          final weekday = (1 + i) % 7 + 1; // Monday (2), ..., Sunday (1)
          return InsightBucket(value: weekday, chapters: counts[weekday]);
        }(),
    ];
  }

  /// The Monday starting the week of [d].
  static DateTime weekStart(DateTime d) {
    final day = HabitDates.startOfDay(d);
    return HabitDates.addDays(day, -(day.weekday - DateTime.monday));
  }

  /// Chapters per week for the last [weeksShown] weeks, empty weeks included.
  static List<InsightWeek> weeksOf(List<ReadingSessionEntry> entries, {required DateTime now}) {
    final thisWeek = weekStart(now);
    final counts = <DateTime, int>{};
    for (final e in entries) {
      final start = weekStart(HabitDates.fromMillis(e.lastRead));
      counts[start] = (counts[start] ?? 0) + 1;
    }
    return [
      for (var back = weeksShown - 1; back >= 0; back--)
        InsightWeek(start: HabitDates.addDays(thisWeek, -7 * back), chapters: counts[HabitDates.addDays(thisWeek, -7 * back)] ?? 0),
    ];
  }

  static List<InsightSeries> topSeriesOf(List<ReadingSessionEntry> entries, {int limit = 5}) {
    final totals = <int, InsightSeries>{};
    for (final e in entries) {
      final s = totals.putIfAbsent(e.mangaId, () => InsightSeries(mangaId: e.mangaId, title: e.title));
      s.chapters += 1;
      s.time += e.timeRead < 0 ? 0 : e.timeRead;
    }
    final ranked = totals.values.toList()
      ..sort((a, b) {
        if (a.chapters != b.chapters) return b.chapters.compareTo(a.chapters);
        if (a.time != b.time) return b.time.compareTo(a.time);
        return compareNatural(a.title, b.title);
      });
    return ranked.take(limit).toList();
  }

  /// Runs of chapters, each starting when its reading started (last read less the time read), joined while the gap
  /// after the previous one ends is under [gap]. Oldest first.
  static List<InsightSession> sessionsOf(List<ReadingSessionEntry> entries, {Duration gap = bingeGap}) {
    final spans = [
      for (final e in entries)
        (
          start: HabitDates.fromMillis(e.lastRead - (e.timeRead < 0 ? 0 : e.timeRead)),
          end: HabitDates.fromMillis(e.lastRead),
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final sessions = <InsightSession>[];
    for (final span in spans) {
      if (sessions.isNotEmpty && span.start.difference(sessions.last.end) < gap) {
        final open = sessions.last;
        sessions[sessions.length - 1] = InsightSession(
          start: open.start,
          end: span.end.isAfter(open.end) ? span.end : open.end,
          chapters: open.chapters + 1,
        );
      } else {
        sessions.add(InsightSession(start: span.start, end: span.end, chapters: 1));
      }
    }
    return sessions;
  }

  /// The session with the most chapters; the longer one on a tie, then the latest.
  static InsightSession? longest(List<InsightSession> sessions) {
    InsightSession? best;
    for (final s in sessions) {
      if (best == null) {
        best = s;
        continue;
      }
      final less = best.chapters != s.chapters
          ? best.chapters < s.chapters
          : best.duration != s.duration
              ? best.duration < s.duration
              : best.start.isBefore(s.start);
      if (less) best = s;
    }
    return best;
  }

  InsightBucket? get busiestHour {
    InsightBucket? best;
    for (final b in hours) {
      if (b.chapters <= 0) continue;
      // The earlier hour on a tie.
      if (best == null || b.chapters > best.chapters) best = b;
    }
    return best;
  }

  InsightBucket? get busiestWeekday {
    InsightBucket? best;
    for (final b in weekdays) {
      if (b.chapters <= 0) continue;
      if (best == null || b.chapters > best.chapters) best = b;
    }
    return best;
  }

  /// The last four weeks' total against the four before, as a fraction (0.25 is 25% more); null without reading in
  /// the earlier four.
  double? get weeklyTrend {
    if (weeks.length < 8) return null;
    final recent = weeks.sublist(weeks.length - 4).fold<int>(0, (a, w) => a + w.chapters);
    final before = weeks.sublist(weeks.length - 8, weeks.length - 4).fold<int>(0, (a, w) => a + w.chapters);
    if (before <= 0) return null;
    return (recent - before) / before;
  }
}

/// A natural, case-insensitive comparison, as `localizedStandardCompare` (digits compare as numbers).
int compareNatural(String a, String b) {
  final x = RegExp(r'\d+|\D+').allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final y = RegExp(r'\d+|\D+').allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final nx = int.tryParse(x[i]), ny = int.tryParse(y[i]);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}
