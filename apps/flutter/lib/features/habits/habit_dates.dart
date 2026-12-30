/// Date and number text for the habits screens, in the app's language (lib/l10n) (iOS uses the system locale's
/// formatters; Dart has none without `intl`, so the few shapes the screens need are here).
library;

import '../../data/downloads/chapter_download_logic.dart' show formattedSize;
import '../../l10n/l10n.dart';

List<String> _monthsShort(L10n l) => [
      l.habitsMonthShortJanuary, l.habitsMonthShortFebruary, l.habitsMonthShortMarch, l.habitsMonthShortApril, //
      l.habitsMonthShortMay, l.habitsMonthShortJune, l.habitsMonthShortJuly, l.habitsMonthShortAugust, //
      l.habitsMonthShortSeptember, l.habitsMonthShortOctober, l.habitsMonthShortNovember, l.habitsMonthShortDecember,
    ];
List<String> _monthsLong(L10n l) => [
      l.habitsMonthJanuary, l.habitsMonthFebruary, l.habitsMonthMarch, l.habitsMonthApril, l.habitsMonthMay, //
      l.habitsMonthJune, l.habitsMonthJuly, l.habitsMonthAugust, l.habitsMonthSeptember, l.habitsMonthOctober, //
      l.habitsMonthNovember, l.habitsMonthDecember,
    ];
List<String> _weekdaysLong(L10n l) => [
      l.habitsWeekdayMonday, l.habitsWeekdayTuesday, l.habitsWeekdayWednesday, l.habitsWeekdayThursday, //
      l.habitsWeekdayFriday, l.habitsWeekdaySaturday, l.habitsWeekdaySunday,
    ];
List<String> _weekdaysShort(L10n l) => [
      l.habitsWeekdayShortMonday, l.habitsWeekdayShortTuesday, l.habitsWeekdayShortWednesday, //
      l.habitsWeekdayShortThursday, l.habitsWeekdayShortFriday, l.habitsWeekdayShortSaturday, l.habitsWeekdayShortSunday,
    ];

abstract final class HabitDates {
  static DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The day [days] after [d]'s, at local midnight (a day is one calendar step, not 24 hours).
  static DateTime addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

  static DateTime fromMillis(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

  static int toMillis(DateTime d) => d.millisecondsSinceEpoch;

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// Whole local days from [a] to [b] (both read as dates).
  static int daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  /// 1 Sunday ... 7 Saturday, as iOS `Calendar.component(.weekday)`.
  static int iosWeekday(DateTime d) => d.weekday % 7 + 1;

  static String monthShort(int month) => _monthsShort(currentL10n())[month - 1];
  static String monthLong(int month) => _monthsLong(currentL10n())[month - 1];

  /// "Monday" for an iOS weekday (1 Sunday ... 7 Saturday).
  static String weekdayName(int iosWeekday) => _weekdaysLong(currentL10n())[(iosWeekday + 5) % 7];
  static String weekdayShort(int iosWeekday) => _weekdaysShort(currentL10n())[(iosWeekday + 5) % 7];

  /// "Nov 3".
  static String monthDay(DateTime d) => currentL10n().habitsDateMonthDay(monthShort(d.month), d.day);

  /// "Mon, Nov 3" (iOS `.weekday(.wide).month(.abbreviated).day()` reads "Monday, Nov 3" on a wide title).
  static String weekdayMonthDay(DateTime d) {
    final l10n = currentL10n();
    return l10n.habitsDateWeekdayMonthDay(_weekdaysLong(l10n)[d.weekday - 1], monthShort(d.month), d.day);
  }

  /// "Monday 3".
  static String weekdayDay(DateTime d) {
    final l10n = currentL10n();
    return l10n.habitsDateWeekdayDay(_weekdaysLong(l10n)[d.weekday - 1], d.day);
  }

  /// "November 2026".
  static String monthYear(DateTime d) => currentL10n().habitsDateMonthYear(monthLong(d.month), '${d.year}');

  /// "9:41 PM".
  static String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return currentL10n().habitsTimeOfDay(h, d.minute.toString().padLeft(2, '0'), d.hour < 12 ? 'am' : 'pm');
  }

  /// "9 PM" for an hour 0...23.
  static String hour(int hour) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return currentL10n().habitsHourOfDay(h, hour < 12 ? 'am' : 'pm');
  }
}

/// "1 chapter", "3 chapters"; [plural] for words that don't add an s ("series").
String countText(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : (plural ?? '${singular}s')}';

/// "3h 20m", "45m", "0m" (iOS `StatsView.duration`: days, hours and minutes, at most two units; under a minute is
/// "0m").
String durationText(int millis) {
  if (millis < 60000) return currentL10n().habitsDurationMinutes(0);
  var minutes = millis ~/ 60000;
  final days = minutes ~/ 1440;
  minutes -= days * 1440;
  final hours = minutes ~/ 60;
  minutes -= hours * 60;
  final l10n = currentL10n();
  final parts = <String>[
    if (days > 0) l10n.habitsDurationDays(days),
    if (hours > 0) l10n.habitsDurationHours(hours),
    if (minutes > 0) l10n.habitsDurationMinutes(minutes),
  ];
  return parts.take(2).join(' ');
}

/// "3h 20m", "45m", "Under a minute" (iOS `SeriesReadingStats.durationText`).
String seriesDurationText(int seconds) {
  final minutes = seconds ~/ 60;
  final l10n = currentL10n();
  if (minutes <= 0) return l10n.habitsUnderAMinute;
  final hours = minutes ~/ 60;
  if (hours == 0) return l10n.habitsDurationMinutes(minutes);
  return minutes % 60 == 0
      ? l10n.habitsDurationHours(hours)
      : '${l10n.habitsDurationHours(hours)} ${l10n.habitsDurationMinutes(minutes % 60)}';
}

/// "84", "84.5".
String chapterNumberText(double number) => number == number.roundToDouble() ? number.toInt().toString() : '$number';

/// A file size as the downloads screens write it (iOS `formattedSize`: "Zero KB", "1.2 MB").
String sizeText(int bytes) => formattedSize(bytes);
