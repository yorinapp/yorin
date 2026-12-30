/// Formatting the settings pages share: J2K's date patterns (`formattedDate(_:pattern:)`), relative times
/// ("1 minute ago") and sizes.
library;

import '../../l10n/l10n.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The date patterns of General › Date format; empty is the system's medium style.
const dateFormats = ['', 'MM/dd/yy', 'dd/MM/yy', 'yyyy-MM-dd', 'dd MMM yyyy', 'MMM dd, yyyy'];

String _two(int v) => v.toString().padLeft(2, '0');

/// [date] in [pattern], one of [dateFormats]; an empty pattern is "Dec 15, 2026" (iOS `.abbreviated`).
String formattedDate(DateTime date, String pattern) {
  if (pattern.isEmpty) return '${_months[date.month - 1]} ${date.day}, ${date.year}';
  final tokens = RegExp('yyyy|yy|MMM|MM|dd');
  return pattern.replaceAllMapped(tokens, (m) {
    switch (m[0]) {
      case 'yyyy':
        return date.year.toString().padLeft(4, '0');
      case 'yy':
        return _two(date.year % 100);
      case 'MMM':
        return _months[date.month - 1];
      case 'MM':
        return _two(date.month);
      default:
        return _two(date.day);
    }
  });
}

/// `date.formatted(date: .abbreviated, time: .shortened)`: "Dec 15, 2026 at 3:04 PM", or "at 15:04" with
/// [use24Hour] (the system's 24-hour setting, `MediaQuery.alwaysUse24HourFormatOf`). [l10n] defaults to
/// [currentL10n].
String formattedDateTime(DateTime date, {bool use24Hour = false, L10n? l10n}) {
  final String time;
  if (use24Hour) {
    time = '${_two(date.hour)}:${_two(date.minute)}';
  } else {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    time = '$hour:${_two(date.minute)} ${date.hour < 12 ? 'AM' : 'PM'}';
  }
  return (l10n ?? currentL10n()).settingsDateAtTime(formattedDate(date, ''), time);
}

/// A relative time as SwiftUI's `.relative(presentation: .named)`: "1 minute ago", "in 12 hours", "yesterday".
/// [l10n] defaults to [currentL10n].
String relativeTime(DateTime date, {DateTime? now, L10n? l10n}) {
  final s = l10n ?? currentL10n();
  final delta = date.difference(now ?? DateTime.now());
  final seconds = delta.inSeconds.abs();
  final past = delta.isNegative;
  if (seconds < 45) {
    return s.settingsRelativeNow;
  } else if (seconds < 3600) {
    final n = (seconds / 60).round().clamp(1, 59);
    return past ? s.settingsRelativeMinutesAgo(n) : s.settingsRelativeInMinutes(n);
  } else if (seconds < 86400) {
    final n = (seconds / 3600).round().clamp(1, 23);
    return past ? s.settingsRelativeHoursAgo(n) : s.settingsRelativeInHours(n);
  } else if (seconds < 86400 * 1.5) {
    return past ? s.settingsRelativeYesterday : s.settingsRelativeTomorrow;
  } else if (seconds < 86400 * 7) {
    final n = (seconds / 86400).round();
    return past ? s.settingsRelativeDaysAgo(n) : s.settingsRelativeInDays(n);
  } else if (seconds < 86400 * 30) {
    final n = (seconds / (86400 * 7)).round();
    return past ? s.settingsRelativeWeeksAgo(n) : s.settingsRelativeInWeeks(n);
  } else if (seconds < 86400 * 365) {
    final n = (seconds / (86400 * 30)).round();
    return past ? s.settingsRelativeMonthsAgo(n) : s.settingsRelativeInMonths(n);
  } else {
    final n = (seconds / (86400 * 365)).round();
    return past ? s.settingsRelativeYearsAgo(n) : s.settingsRelativeInYears(n);
  }
}

/// "12.4 MB" (`ByteCountFormatter` style, 1000-based as iOS does). [l10n] defaults to [currentL10n].
String formattedSize(int bytes, {L10n? l10n}) {
  if (bytes < 1000) return (l10n ?? currentL10n()).settingsSizeBytes(bytes);
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1000;
  var i = 0;
  while (value >= 1000 && i < units.length - 1) {
    value /= 1000;
    i++;
  }
  final text = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} ${units[i]}';
}

/// The Library settings' interval choices (hours; 0 is manual) and their titles (`LibrarySettingsView`).
const libraryUpdateIntervals = [0, 6, 12, 24, 48, 72, 168];

/// [l10n] defaults to [currentL10n].
String libraryIntervalTitle(int hours, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return switch (hours) {
    0 => s.settingsIntervalManual,
    168 => s.settingsIntervalWeekly,
    24 => s.settingsIntervalDaily,
    48 => s.settingsIntervalEveryDays(2),
    72 => s.settingsIntervalEveryDays(3),
    _ => s.settingsIntervalEveryHours(hours),
  };
}
