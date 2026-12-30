/// Weekly and monthly reading recaps (iOS `Recap.swift`, `RecapPeriod.swift`, `RecapHeadlines.swift`,
/// `RecapReminder.swift`): worked out from the reading history. History keeps one entry per chapter (its last read
/// and total time read), so a chapter counts in the period it was last read in.
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'reading_insights.dart';

enum RecapKind {
  week,
  month;

  String get noun => name;
}

/// The stretch of time a recap covers: an ISO week (Monday to Sunday) or a calendar month in local time. [end] is
/// the start of the next period, so a period is `start ..< end`.
class RecapPeriod {
  RecapPeriod._(this.kind, this.start, this.end, this.key);

  /// The week or month containing [date].
  factory RecapPeriod(RecapKind kind, {required DateTime containing}) {
    switch (kind) {
      case RecapKind.week:
        final start = ReadingInsights.weekStart(containing);
        final end = HabitDates.addDays(start, 7);
        final (year, week) = _isoWeek(start);
        return RecapPeriod._(kind, start, end, 'week-${year.toString().padLeft(4, '0')}-W${week.toString().padLeft(2, '0')}');
      case RecapKind.month:
        final start = DateTime(containing.year, containing.month);
        final end = DateTime(containing.year, containing.month + 1);
        return RecapPeriod._(kind, start, end, 'month-${start.year.toString().padLeft(4, '0')}-${start.month.toString().padLeft(2, '0')}');
    }
  }

  /// The period named by [key] ("week-2026-W46", "month-2026-11"), or null.
  static RecapPeriod? fromKey(String key) {
    final m = RegExp(r'^month-(\d{4})-(\d{2})$').firstMatch(key);
    if (m != null) return RecapPeriod(RecapKind.month, containing: DateTime(int.parse(m[1]!), int.parse(m[2]!)));
    final w = RegExp(r'^week-(\d{4})-W(\d{2})$').firstMatch(key);
    if (w != null) {
      // The Thursday of ISO week 1 is in January 4th's week.
      final jan4 = DateTime(int.parse(w[1]!), 1, 4);
      final firstMonday = ReadingInsights.weekStart(jan4);
      return RecapPeriod(RecapKind.week, containing: HabitDates.addDays(firstMonday, 7 * (int.parse(w[2]!) - 1)));
    }
    return null;
  }

  final RecapKind kind;
  final DateTime start;
  final DateTime end;

  /// Stable across launches and time zones: "week-2026-W46", "month-2026-11".
  final String key;

  /// ISO 8601 week number and week-based year of the week starting on [monday].
  static (int, int) _isoWeek(DateTime monday) {
    final thursday = HabitDates.addDays(monday, 3);
    final jan1 = DateTime(thursday.year);
    final week = HabitDates.daysBetween(jan1, thursday) ~/ 7 + 1;
    return (thursday.year, week);
  }

  @override
  bool operator ==(Object other) => other is RecapPeriod && other.key == key;

  @override
  int get hashCode => key.hashCode;

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  RecapPeriod previous() => RecapPeriod(
        kind,
        containing: kind == RecapKind.week ? HabitDates.addDays(start, -7) : DateTime(start.year, start.month - 1),
      );

  RecapPeriod next() => RecapPeriod(kind, containing: end);

  bool hasEnded(DateTime now) => !now.isBefore(end);

  /// Local midnights from the first day to the last.
  List<DateTime> days() {
    final result = <DateTime>[];
    var day = start;
    while (day.isBefore(end)) {
      result.add(day);
      day = HabitDates.addDays(day, 1);
    }
    return result;
  }

  /// "Nov 3 – 9", "Dec 29 – Jan 4", or "November" (with the year when it isn't [now]'s).
  String title({DateTime? now}) {
    final at = now ?? DateTime.now();
    switch (kind) {
      case RecapKind.month:
        final name = HabitDates.monthLong(start.month);
        return start.year != at.year ? currentL10n().habitsRecapMonthYear(name, '${start.year}') : name;
      case RecapKind.week:
        final last = HabitDates.addDays(end, -1);
        final sameMonth = start.month == last.month;
        final first = HabitDates.monthDay(start);
        var second = sameMonth ? '${last.day}' : HabitDates.monthDay(last);
        if (last.year != at.year) second = currentL10n().habitsRecapDayYear(second, '${last.year}');
        return currentL10n().habitsRecapWeekRange(first, second);
    }
  }

  /// "This week", "Last month", or the title.
  String relativeTitle({DateTime? now}) {
    final at = now ?? DateTime.now();
    final current = RecapPeriod(kind, containing: at);
    if (current == this) return currentL10n().habitsRecapThis(kind.noun);
    if (current.previous() == this) return currentL10n().habitsRecapLast(kind.noun);
    return title(now: at);
  }
}

/// Chapters, time and series read in one period.
class RecapTotals {
  const RecapTotals({this.chapters = 0, this.time = 0, this.series = 0});
  final int chapters;
  final Millis time;
  final int series;

  bool get isEmpty => chapters == 0;
}

class RecapDay {
  RecapDay({required this.date, this.chapters = 0, this.time = 0});
  final DateTime date;
  int chapters;
  Millis time;
}

/// Parts of the day, by the hour a chapter was read.
enum TimeOfDayPart {
  morning,
  afternoon,
  evening,
  night;

  String get title => switch (this) {
        morning => currentL10n().habitsPartMorning,
        afternoon => currentL10n().habitsPartAfternoon,
        evening => currentL10n().habitsPartEvening,
        night => currentL10n().habitsPartNight,
      };

  static TimeOfDayPart ofHour(int hour) {
    if (hour >= 5 && hour < 12) return morning;
    if (hour >= 12 && hour < 17) return afternoon;
    if (hour >= 17 && hour < 22) return evening;
    return night;
  }
}

class RecapSlot {
  const RecapSlot({required this.part, required this.chapters});
  final TimeOfDayPart part;
  final int chapters;
}

/// A series caught up on during a recap.
class RecapFinished {
  const RecapFinished({required this.mangaId, required this.title, required this.completed});
  final int mangaId;
  final String title;

  /// The series is over (completed or publishing finished), not just caught up.
  final bool completed;
}

/// A line that sums up something notable about a recap: "Your biggest week since March". [icon] names the glyph in
/// [RecapGlyphs].
class RecapHeadline {
  const RecapHeadline({required this.kind, required this.text, required this.icon});
  final String kind;
  final String text;
  final String icon;
}

class Recap {
  Recap(this.period);

  final RecapPeriod period;
  RecapTotals totals = const RecapTotals();
  RecapTotals previous = const RecapTotals();

  /// Most chapters first; at most five.
  List<InsightSeries> topSeries = const [];

  /// Series first read this period, most chapters first.
  List<InsightSeries> newSeries = const [];
  List<RecapFinished> finished = const [];
  List<InsightGenre> genres = const [];
  bool genresByTime = false;

  /// Every day of the period, first to last.
  List<RecapDay> days = const [];
  int longestStreak = 0;
  List<RecapSlot> slots = const [];

  /// Chapters read between midnight and 5 AM.
  int afterMidnight = 0;

  /// Chapters read between 5 and 9 AM.
  int beforeNine = 0;

  /// Chapters read on Saturdays and Sundays.
  int weekend = 0;
  bool isInProgress = false;

  /// The series this recap mentions, for covers and links.
  Map<int, MangaRecord> manga = {};

  /// Most notable first; the first is the recap's headline.
  List<RecapHeadline> headlines = const [];

  bool get isEmpty => totals.isEmpty;

  /// The day with the most chapters; the earlier on a tie.
  RecapDay? get busiestDay {
    RecapDay? best;
    for (final d in days) {
      if (d.chapters <= 0) continue;
      if (best == null || d.chapters > best.chapters) best = d;
    }
    return best;
  }

  RecapSlot? get busiestSlot {
    RecapSlot? best;
    for (final s in slots) {
      if (s.chapters <= 0) continue;
      if (best == null || s.chapters > best.chapters) best = s;
    }
    return best;
  }

  /// The change from the previous period as a fraction (0.25 is 25% more); null when the previous had none.
  static double? change(int current, int previous) => previous > 0 ? (current - previous) / previous : null;

  double? get chaptersChange => change(totals.chapters, previous.chapters);

  /// Under a minute either side is noise from history without reading time.
  double? get timeChange => totals.time >= 60000 ? change(totals.time, previous.time) : null;

  double? get seriesChange => change(totals.series, previous.series);

  /// A change as a badge shows it: a period still in progress isn't marked down for not being over yet, so only a
  /// rise shows until it ends.
  double? badge(double? change) => change == null || (isInProgress && change <= 0) ? null : change;

  /// The longest run of consecutive days with reading among [days].
  static int longestStreakOf(List<RecapDay> days) {
    var best = 0, run = 0;
    for (final d in days) {
      run = d.chapters > 0 ? run + 1 : 0;
      if (run > best) best = run;
    }
    return best;
  }
}

/// The whole reading history, indexed for recaps: totals of every week and month with reading, and each series'
/// first and last read.
class RecapLibrary {
  RecapLibrary({required List<ReadingSessionEntry> entries, required this.series})
      : entries = ([for (final e in entries) if (e.lastRead > 0) e]..sort((a, b) => a.lastRead.compareTo(b.lastRead))) {
    final seriesPer = <RecapKind, Map<DateTime, Set<int>>>{};
    // The week and month starts of each day read on: a long history has thousands of entries on far fewer days, and
    // working a period out (ISO week, its key) for every entry was most of the indexing time.
    final startsOfDay = <int, List<DateTime>>{};
    for (final entry in this.entries) {
      firstRead[entry.mangaId] = firstRead.containsKey(entry.mangaId) && firstRead[entry.mangaId]! < entry.lastRead
          ? firstRead[entry.mangaId]!
          : entry.lastRead;
      if ((lastRead[entry.mangaId] ?? 0) < entry.lastRead) lastRead[entry.mangaId] = entry.lastRead;
      final date = HabitDates.fromMillis(entry.lastRead);
      final starts = startsOfDay[date.year * 10000 + date.month * 100 + date.day] ??= [
        for (final kind in RecapKind.values) RecapPeriod(kind, containing: date).start,
      ];
      for (final kind in RecapKind.values) {
        final start = starts[kind.index];
        final map = _totals.putIfAbsent(kind, () => {});
        final t = map[start] ?? const RecapTotals();
        map[start] = RecapTotals(
          chapters: t.chapters + 1,
          time: t.time + (entry.timeRead < 0 ? 0 : entry.timeRead),
          series: t.series,
        );
        seriesPer.putIfAbsent(kind, () => {}).putIfAbsent(start, () => {}).add(entry.mangaId);
      }
    }
    for (final MapEntry(key: kind, value: periods) in seriesPer.entries) {
      for (final MapEntry(key: start, value: ids) in periods.entries) {
        final t = _totals[kind]![start]!;
        _totals[kind]![start] = RecapTotals(chapters: t.chapters, time: t.time, series: ids.length);
      }
    }
  }

  final List<ReadingSessionEntry> entries;
  final Map<int, RecapSeriesInfo> series;
  final Map<int, Millis> firstRead = {};
  final Map<int, Millis> lastRead = {};
  final Map<RecapKind, Map<DateTime, RecapTotals>> _totals = {};

  bool get isEmpty => entries.isEmpty;

  /// The periods of [kind] with reading, newest first.
  List<RecapPeriod> periods(RecapKind kind) {
    final starts = (_totals[kind]?.keys.toList() ?? [])..sort((a, b) => b.compareTo(a));
    return [for (final s in starts) RecapPeriod(kind, containing: s)];
  }

  RecapTotals totalsFor(RecapPeriod period) => _totals[period.kind]?[period.start] ?? const RecapTotals();

  /// The recap of [period], as of [now] (an unfinished period is "in progress").
  Recap recap(RecapPeriod period, {required DateTime now}) {
    final inPeriod = [for (final e in entries) if (period.contains(HabitDates.fromMillis(e.lastRead))) e];
    final recap = Recap(period)
      ..isInProgress = !period.hasEnded(now)
      ..totals = totalsFor(period)
      ..previous = totalsFor(period.previous())
      ..topSeries = ReadingInsights.topSeriesOf(inPeriod);
    final started = {
      for (final e in firstRead.entries)
        if (period.contains(HabitDates.fromMillis(e.value))) e.key,
    };
    recap.newSeries = ReadingInsights.topSeriesOf([for (final e in inPeriod) if (started.contains(e.mangaId)) e], limit: 1 << 30);
    recap.finished = _finished(period);
    final (genres, byTime) = ReadingInsights.genresOf(inPeriod, limit: 5);
    recap.genres = genres;
    recap.genresByTime = byTime;
    recap.days = _days(period, inPeriod);
    recap.longestStreak = Recap.longestStreakOf(recap.days);
    final slots = List.filled(TimeOfDayPart.values.length, 0);
    for (final e in inPeriod) {
      final date = HabitDates.fromMillis(e.lastRead);
      slots[TimeOfDayPart.ofHour(date.hour).index]++;
      if (date.hour < 5) {
        recap.afterMidnight++;
      } else if (date.hour < 9) {
        recap.beforeNine++;
      }
      // Saturday and Sunday, whatever the region calls the weekend.
      if (date.weekday == DateTime.saturday || date.weekday == DateTime.sunday) recap.weekend++;
    }
    recap.slots = [for (final p in TimeOfDayPart.values) RecapSlot(part: p, chapters: slots[p.index])];
    final mentioned = {
      for (final s in recap.topSeries) s.mangaId,
      for (final s in recap.newSeries) s.mangaId,
      for (final f in recap.finished) f.mangaId,
    };
    for (final id in mentioned) {
      final m = series[id]?.manga;
      if (m != null) recap.manga[id] = m;
    }
    recap.headlines = RecapHeadlines.make(recap, earlier: _earlier(period), now: now);
    return recap;
  }

  /// Series caught up on whose last chapter read falls in the period.
  List<RecapFinished> _finished(RecapPeriod period) {
    final result = <RecapFinished>[];
    for (final MapEntry(key: id, value: last) in lastRead.entries) {
      if (!period.contains(HabitDates.fromMillis(last))) continue;
      final info = series[id];
      if (info == null || !info.isCaughtUp) continue;
      // J2K's statuses: 2 completed, 4 publishing finished.
      result.add(RecapFinished(mangaId: id, title: info.manga.title, completed: info.manga.status == 2 || info.manga.status == 4));
    }
    return result..sort((a, b) => compareNatural(a.title, b.title));
  }

  List<RecapDay> _days(RecapPeriod period, List<ReadingSessionEntry> inPeriod) {
    final perDay = <DateTime, RecapDay>{};
    for (final e in inPeriod) {
      final day = HabitDates.startOfDay(HabitDates.fromMillis(e.lastRead));
      final t = perDay.putIfAbsent(day, () => RecapDay(date: day));
      t.chapters += 1;
      t.time += e.timeRead < 0 ? 0 : e.timeRead;
    }
    return [for (final d in period.days()) perDay[d] ?? RecapDay(date: d)];
  }

  /// Earlier periods of the same kind with reading, newest first.
  List<(RecapPeriod, RecapTotals)> _earlier(RecapPeriod period) => [
        for (final p in periods(period.kind))
          if (p.start.isBefore(period.start)) (p, totalsFor(p)),
      ];
}

/// Picks a recap's headlines by simple rules, most notable first, at most [limit]. Each rule needs enough reading to
/// mean something ([minimumChapters]), so a single chapter is never a "night owl".
abstract final class RecapHeadlines {
  static const limit = 3;
  static const minimumChapters = 5;

  /// A share of chapters this large (night, morning, weekend) makes a headline.
  static const habitShare = 0.4;
  static const weekendShare = 0.7;

  /// A change from the previous period this large, either way, makes a headline.
  static const bigChange = 0.5;

  static List<RecapHeadline> make(Recap recap, {required List<(RecapPeriod, RecapTotals)> earlier, required DateTime now}) {
    if (recap.isEmpty) return const [];
    final rules = <RecapHeadline?>[
      record(recap, earlier: earlier, now: now),
      nightOwl(recap),
      earlyBird(recap),
      hooked(recap),
      streak(recap),
      finisher(recap),
      explorer(recap),
      weekend(recap),
      change(recap),
    ];
    final picked = rules.whereType<RecapHeadline>().take(limit).toList();
    return picked.isEmpty ? [summary(recap)] : picked;
  }

  /// The most chapters in a while: "Your biggest week since March", or "yet" when no earlier period had as many.
  static RecapHeadline? record(Recap recap, {required List<(RecapPeriod, RecapTotals)> earlier, required DateTime now}) {
    final noun = recap.period.kind.noun;
    if (recap.totals.chapters < minimumChapters || earlier.length < 3) return null;
    (RecapPeriod, RecapTotals)? bigger;
    for (final e in earlier) {
      if (e.$2.chapters >= recap.totals.chapters) {
        bigger = e;
        break;
      }
    }
    if (bigger == null) {
      return RecapHeadline(kind: 'record', text: currentL10n().habitsHeadlineBiggestYet(noun), icon: 'trophy');
    }
    final isWeek = recap.period.kind == RecapKind.week;
    final back = isWeek
        ? HabitDates.daysBetween(bigger.$1.start, recap.period.start) ~/ 7
        : (recap.period.start.year - bigger.$1.start.year) * 12 + recap.period.start.month - bigger.$1.start.month;
    if (back < (isWeek ? 4 : 3)) return null;
    final monthName = HabitDates.monthLong(bigger.$1.start.month);
    final month = bigger.$1.start.year != now.year ? currentL10n().habitsRecapMonthYear(monthName, '${bigger.$1.start.year}') : monthName;
    return RecapHeadline(kind: 'record', text: currentL10n().habitsHeadlineBiggestSince(noun, month), icon: 'trend');
  }

  static RecapHeadline? nightOwl(Recap r) {
    final s = _share(r.afterMidnight, r, habitShare);
    return s == null ? null : RecapHeadline(kind: 'nightOwl', text: currentL10n().habitsHeadlineNightOwl(s), icon: 'night');
  }

  static RecapHeadline? earlyBird(Recap r) {
    final s = _share(r.beforeNine, r, habitShare);
    return s == null ? null : RecapHeadline(kind: 'earlyBird', text: currentL10n().habitsHeadlineEarlyBird(s), icon: 'sunrise');
  }

  /// One series took at least half the reading, and at least ten chapters.
  static RecapHeadline? hooked(Recap r) {
    if (r.topSeries.isEmpty) return null;
    final top = r.topSeries.first;
    if (top.chapters < 10 || top.chapters / r.totals.chapters < 0.5) return null;
    return RecapHeadline(kind: 'hooked', text: currentL10n().habitsHeadlineHooked(top.title, top.chapters), icon: 'hooked');
  }

  /// Every day of a finished week, or a run of at least four days (seven in a month).
  static RecapHeadline? streak(Recap r) {
    final days = r.longestStreak;
    if (r.period.kind == RecapKind.week && days == 7) {
      return RecapHeadline(kind: 'streak', text: currentL10n().habitsHeadlineSevenForSeven, icon: 'flame');
    }
    if (days < (r.period.kind == RecapKind.week ? 4 : 7)) return null;
    return RecapHeadline(kind: 'streak', text: currentL10n().habitsHeadlineDaysInARow(days), icon: 'flame');
  }

  static RecapHeadline? finisher(Recap r) {
    if (r.finished.isEmpty) return null;
    final first = r.finished.first;
    if (r.finished.length > 1) {
      return RecapHeadline(kind: 'finisher', text: currentL10n().habitsHeadlineCaughtUpCount(r.finished.length), icon: 'seal');
    }
    return RecapHeadline(
      kind: 'finisher',
      text: first.completed ? currentL10n().habitsHeadlineFinished(first.title) : currentL10n().habitsHeadlineAllCaughtUpOn(first.title),
      icon: 'seal',
    );
  }

  static RecapHeadline? explorer(Recap r) {
    if (r.newSeries.length < 3) return null;
    return RecapHeadline(kind: 'explorer', text: currentL10n().habitsHeadlineExplorer(r.newSeries.length), icon: 'explorer');
  }

  /// Most reading on Saturday and Sunday; weeks only, as a month's weekends are a smaller share.
  static RecapHeadline? weekend(Recap r) {
    if (r.period.kind != RecapKind.week) return null;
    final s = _share(r.weekend, r, weekendShare);
    return s == null ? null : RecapHeadline(kind: 'weekend', text: currentL10n().habitsHeadlineWeekend(s), icon: 'weekend');
  }

  /// A big swing from the previous period. A period still in progress only reports going up.
  static RecapHeadline? change(Recap r) {
    final change = r.chaptersChange;
    if (change == null || !(r.totals.chapters >= minimumChapters || r.previous.chapters >= minimumChapters)) return null;
    final percent = (change.abs() * 100).round();
    final noun = r.period.kind.noun;
    if (change >= bigChange) return RecapHeadline(kind: 'change', text: currentL10n().habitsHeadlineUp(noun, percent), icon: 'up');
    if (change <= -bigChange && !r.isInProgress) {
      return RecapHeadline(kind: 'change', text: currentL10n().habitsHeadlineQuieter(noun, percent), icon: 'leaf');
    }
    return null;
  }

  static RecapHeadline summary(Recap r) => RecapHeadline(
        kind: 'summary',
        text: currentL10n().habitsHeadlineSummary(currentL10n().habitsChapterCount(r.totals.chapters), currentL10n().habitsSeriesCount(r.totals.series)),
        icon: 'book',
      );

  static int? _share(int count, Recap r, double atLeast) {
    if (r.totals.chapters < minimumChapters) return null;
    final share = count / r.totals.chapters;
    return share >= atLeast ? (share * 100).round() : null;
  }
}

/// When Recents offers a recap: once a week or month with reading has ended, until the recap is opened or the card
/// dismissed, remembered per period. Last month comes first in the week after it ends; otherwise last week.
abstract final class RecapReminder {
  static const seenKey = 'recaps_seen_periods';

  /// How long after a month ends its card may still appear.
  static const monthWindowDays = 7;

  /// Remembered periods kept; older ones can't come back as candidates anyway.
  static const seenLimit = 24;

  static RecapPeriod? ready({required List<DateTime> readDates, required DateTime now, required Set<String> seen}) {
    final candidates = <RecapPeriod>[];
    final month = RecapPeriod(RecapKind.month, containing: now).previous();
    if (now.isBefore(HabitDates.addDays(month.end, monthWindowDays))) candidates.add(month);
    candidates.add(RecapPeriod(RecapKind.week, containing: now).previous());
    for (final period in candidates) {
      if (!seen.contains(period.key) && readDates.any(period.contains)) return period;
    }
    return null;
  }

  /// [seen] with [period] added, trimmed to the newest [seenLimit].
  static List<String> marked(List<String> seen, RecapPeriod period) {
    if (seen.contains(period.key)) return seen;
    final all = [...seen, period.key];
    return all.length > seenLimit ? all.sublist(all.length - seenLimit) : all;
  }
}
