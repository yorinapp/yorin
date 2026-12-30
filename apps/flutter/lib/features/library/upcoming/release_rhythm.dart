/// How often a series gets chapters, inferred from its chapters' dates, and the week ahead built from it (port of
/// iOS `ReleaseRhythm.swift` and `UpcomingLogic` in `ReleaseRhythmViews.swift`). Weekdays use Calendar's numbering,
/// as on iOS: 1 is Sunday.
library;

import '../../../data/db/records.dart';
import '../../../data/db/repositories/manga_repository.dart';
import '../../../l10n/l10n.dart';

sealed class ReleaseRhythm {
  const ReleaseRhythm();

  /// The details page's line, or null when there is nothing to say.
  String? get summary => summaryIn(currentL10n());

  /// [summary] in [l10n]'s language.
  String? summaryIn(L10n l10n) => switch (this) {
        WeeklyRhythm(:final weekday) => l10n.libraryRhythmWeekly(_weekdayKey(weekday)),
        EveryNDaysRhythm(:final days) => switch (days) {
            1 => l10n.libraryRhythmDaily,
            14 => l10n.libraryRhythmFortnightly,
            >= 28 && <= 31 => l10n.libraryRhythmMonthly,
            _ => l10n.libraryRhythmEveryNDays(days),
          },
        IrregularRhythm(:final averageDays) =>
          averageDays >= 1.5 ? l10n.libraryRhythmIrregularAbout(averageDays.round()) : l10n.libraryRhythmIrregular,
        HiatusRhythm(:final sinceDays) => l10n.libraryRhythmHiatus(sinceDays),
        UnknownRhythm() => null,
      };

  /// The SF Symbol iOS shows beside [summary].
  String get systemImage => switch (this) {
        WeeklyRhythm() || EveryNDaysRhythm() => 'calendar.badge.clock',
        IrregularRhythm() => 'waveform.path.ecg',
        HiatusRhythm() => 'pause.circle',
        UnknownRhythm() => 'questionmark.circle',
      };

  static String weekdayName(int weekday, {L10n? l10n}) => (l10n ?? currentL10n()).libraryWeekday(_weekdayKey(weekday));

  /// The ICU select key for [weekday] (1 is Sunday).
  static String _weekdayKey(int weekday) {
    const keys = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'];
    return keys[((weekday - 1) % 7 + 7) % 7];
  }
}

/// Every week on [weekday].
class WeeklyRhythm extends ReleaseRhythm {
  const WeeklyRhythm(this.weekday, this.confidence);
  final int weekday;
  final double confidence;

  @override
  bool operator ==(Object other) => other is WeeklyRhythm && other.weekday == weekday && other.confidence == confidence;
  @override
  int get hashCode => Object.hash(weekday, confidence);
}

/// Every [days] days, not tied to a weekday.
class EveryNDaysRhythm extends ReleaseRhythm {
  const EveryNDaysRhythm(this.days, this.confidence);
  final int days;
  final double confidence;

  @override
  bool operator ==(Object other) => other is EveryNDaysRhythm && other.days == days && other.confidence == confidence;
  @override
  int get hashCode => Object.hash(days, confidence);
}

/// No steady pattern; [averageDays] apart on average.
class IrregularRhythm extends ReleaseRhythm {
  const IrregularRhythm(this.averageDays);
  final double averageDays;

  @override
  bool operator ==(Object other) => other is IrregularRhythm && other.averageDays == averageDays;
  @override
  int get hashCode => averageDays.hashCode;
}

/// No release for over three times the usual interval.
class HiatusRhythm extends ReleaseRhythm {
  const HiatusRhythm(this.usualDays, this.sinceDays);
  final double usualDays;
  final int sinceDays;

  @override
  bool operator ==(Object other) => other is HiatusRhythm && other.usualDays == usualDays && other.sinceDays == sinceDays;
  @override
  int get hashCode => Object.hash(usualDays, sinceDays);
}

/// Too few releases to tell.
class UnknownRhythm extends ReleaseRhythm {
  const UnknownRhythm();

  @override
  bool operator ==(Object other) => other is UnknownRhythm;
  @override
  int get hashCode => 0;
}

/// A series likely to release on [day] (the start of that day).
class ExpectedRelease {
  const ExpectedRelease({required this.mangaId, required this.day, required this.confidence});
  final int mangaId;
  final DateTime day;
  final double confidence;
}

abstract final class ReleaseRhythmLogic {
  /// Fewer distinct release days than this tell nothing.
  static const minimumReleases = 4;

  /// Only the latest releases count: a series' pace changes over the years.
  static const window = 12;

  /// Calendar's weekday (1 is Sunday) of [date].
  static int weekdayOf(DateTime date) => date.weekday % 7 + 1;

  static DateTime startOfDay(DateTime date) => DateTime(date.year, date.month, date.day);

  static DateTime addDays(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);

  /// Whole days from [from] to [to] (both starts of days), rounded across daylight-saving changes.
  static int daysBetween(DateTime from, DateTime to) => (to.difference(from).inMinutes / 1440).round();

  static DateTime date(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

  /// When each chapter came out: its upload date, else when it was found.
  static List<int> releaseDates(List<ChapterRecord> chapters) =>
      [for (final c in chapters) c.dateUpload > 0 ? c.dateUpload : c.dateFetch].where((d) => d > 0).toList();

  static ReleaseRhythm infer(List<ChapterRecord> chapters, {required int now}) =>
      inferDates(releaseDates(chapters), now: now);

  static ReleaseRhythm inferDates(List<int> dates, {required int now}) {
    // Chapters out on the same day are one release (several at once are common).
    final all = {for (final d in dates) startOfDay(date(d))}.toList()..sort();
    final days = all.length > window ? all.sublist(all.length - window) : all;
    if (days.length < minimumReleases) return const UnknownRhythm();
    final last = days.last;
    final intervals = [
      for (var i = 1; i < days.length; i++)
        _max1((days[i].difference(days[i - 1]).inSeconds / 86400).roundToDouble()),
    ];
    final usual = _median(intervals);
    final since = date(now).difference(last).inSeconds ~/ 86400;
    if (since > 3 * (usual < 1 ? 1 : usual) && since > 7) return HiatusRhythm(usual, since);
    final tolerance = _max1(usual * 0.25);
    final steady = intervals.where((i) => (i - usual).abs() <= tolerance).length / intervals.length;
    if (steady < 0.6) return IrregularRhythm(intervals.reduce((a, b) => a + b) / intervals.length);
    if (usual >= 6 && usual <= 8) {
      final weekdays = [for (final d in days) weekdayOf(d)];
      final counts = <int, int>{};
      for (final w in weekdays) {
        counts[w] = (counts[w] ?? 0) + 1;
      }
      final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
      final share = top.value / weekdays.length;
      if (share >= 0.6) return WeeklyRhythm(top.key, steady < share ? steady : share);
    }
    return EveryNDaysRhythm(usual.toInt(), steady);
  }

  static double _max1(double value) => value < 1 ? 1 : value;

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isEven ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle];
  }

  /// The days in `[today, today + days)` a series with [rhythm] is likely to release on. [lastRelease] is its latest.
  static List<ExpectedRelease> expected({
    required int mangaId,
    required ReleaseRhythm rhythm,
    required int lastRelease,
    required int now,
    int days = 7,
  }) {
    final today = startOfDay(date(now));
    final range = [for (var i = 0; i < days; i++) addDays(today, i)];
    final end = addDays(today, days);
    final lastDay = startOfDay(date(lastRelease));
    switch (rhythm) {
      case WeeklyRhythm(:final weekday, :final confidence):
        return [
          for (final d in range)
            if (weekdayOf(d) == weekday && d.isAfter(lastDay)) ExpectedRelease(mangaId: mangaId, day: d, confidence: confidence),
        ];
      case EveryNDaysRhythm(days: final interval, :final confidence):
        return [
          for (final d in _stepping(lastDay, interval, today, end)) ExpectedRelease(mangaId: mangaId, day: d, confidence: confidence),
        ];
      case IrregularRhythm(:final averageDays):
        // A rough guess: the average gap after the last release, once.
        final interval = averageDays.round() < 1 ? 1 : averageDays.round();
        return [
          for (final d in _stepping(lastDay, interval, today, end).take(1))
            ExpectedRelease(mangaId: mangaId, day: d, confidence: 0.3),
        ];
      case HiatusRhythm() || UnknownRhythm():
        return const [];
    }
  }

  /// `start + n × interval` days that fall in `[today, end)`: a missed release keeps the series on its schedule.
  static List<DateTime> _stepping(DateTime start, int interval, DateTime today, DateTime end) {
    if (interval <= 0) return const [];
    var next = addDays(start, interval);
    if (next.isBefore(today)) {
      final overdue = daysBetween(next, today);
      final steps = (overdue + interval - 1) ~/ interval;
      next = addDays(next, steps * interval);
    }
    final result = <DateTime>[];
    while (next.isBefore(end)) {
      result.add(next);
      next = addDays(next, interval);
    }
    return result;
  }

  static String confidenceTitle(double confidence, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    return confidence >= 0.8
        ? s.libraryConfidenceVeryLikely
        : confidence >= 0.6
            ? s.libraryConfidenceLikely
            : s.libraryConfidenceMaybe;
  }
}

/// One day of the upcoming calendar.
class UpcomingDay {
  UpcomingDay(this.date, [List<UpcomingEntry>? entries]) : entries = entries ?? [];
  final DateTime date;
  final List<UpcomingEntry> entries;
}

class UpcomingEntry {
  const UpcomingEntry({required this.item, required this.rhythm, required this.confidence});
  final LibraryManga item;
  final ReleaseRhythm rhythm;
  final double confidence;
}

abstract final class UpcomingLogic {
  /// Completed, finished or cancelled at the source: nothing more is coming.
  static bool isFinished(MangaRecord manga) => const {2, 4, 5}.contains(manga.status);

  /// Today and the next `count - 1` days, each with the series likely to release then, most likely first.
  static List<UpcomingDay> days(
    List<LibraryManga> items,
    Map<int, List<ChapterRecord>> chapters, {
    required int now,
    int count = 7,
  }) {
    final today = ReleaseRhythmLogic.startOfDay(ReleaseRhythmLogic.date(now));
    final days = [for (var i = 0; i < count; i++) UpcomingDay(ReleaseRhythmLogic.addDays(today, i))];
    for (final item in items) {
      if (isFinished(item.manga)) continue;
      final dates = ReleaseRhythmLogic.releaseDates(chapters[item.id] ?? const []);
      if (dates.isEmpty) continue;
      final last = dates.reduce((a, b) => a > b ? a : b);
      final rhythm = ReleaseRhythmLogic.inferDates(dates, now: now);
      for (final guess in ReleaseRhythmLogic.expected(mangaId: item.id, rhythm: rhythm, lastRelease: last, now: now, days: count)) {
        for (final day in days) {
          if (day.date == guess.day) {
            day.entries.add(UpcomingEntry(item: item, rhythm: rhythm, confidence: guess.confidence));
            break;
          }
        }
      }
    }
    for (final day in days) {
      day.entries.sort((a, b) => a.confidence != b.confidence
          ? b.confidence.compareTo(a.confidence)
          : a.item.manga.title.toLowerCase().compareTo(b.item.manga.title.toLowerCase()));
    }
    return days;
  }
}
