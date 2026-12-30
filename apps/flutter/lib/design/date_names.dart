/// Month and weekday names from the app's strings ([L10n]), without `intl`'s date data: these work in any widget
/// tree and in code with no `BuildContext`, where a `DateFormat` would need `initializeDateFormatting` first.
library;

import '../l10n/l10n.dart';

/// The month's full name, 1 is January.
String monthName(L10n l10n, int month) => switch (month) {
      1 => l10n.coreMonthJanuary,
      2 => l10n.coreMonthFebruary,
      3 => l10n.coreMonthMarch,
      4 => l10n.coreMonthApril,
      5 => l10n.coreMonthMay,
      6 => l10n.coreMonthJune,
      7 => l10n.coreMonthJuly,
      8 => l10n.coreMonthAugust,
      9 => l10n.coreMonthSeptember,
      10 => l10n.coreMonthOctober,
      11 => l10n.coreMonthNovember,
      _ => l10n.coreMonthDecember,
    };

/// The month's short name, 1 is Jan.
String monthShortName(L10n l10n, int month) => switch (month) {
      1 => l10n.coreMonthShortJan,
      2 => l10n.coreMonthShortFeb,
      3 => l10n.coreMonthShortMar,
      4 => l10n.coreMonthShortApr,
      5 => l10n.coreMonthShortMay,
      6 => l10n.coreMonthShortJun,
      7 => l10n.coreMonthShortJul,
      8 => l10n.coreMonthShortAug,
      9 => l10n.coreMonthShortSep,
      10 => l10n.coreMonthShortOct,
      11 => l10n.coreMonthShortNov,
      _ => l10n.coreMonthShortDec,
    };

/// The weekday's short name, as [DateTime.weekday] numbers them (1 is Monday, 7 is Sunday).
String weekdayShortName(L10n l10n, int weekday) => switch (weekday) {
      1 => l10n.coreWeekdayShortMon,
      2 => l10n.coreWeekdayShortTue,
      3 => l10n.coreWeekdayShortWed,
      4 => l10n.coreWeekdayShortThu,
      5 => l10n.coreWeekdayShortFri,
      6 => l10n.coreWeekdayShortSat,
      _ => l10n.coreWeekdayShortSun,
    };

/// "December 2026".
String monthYear(L10n l10n, DateTime date) => l10n.coreMonthYear(monthName(l10n, date.month), date.year);

/// "Dec 17, 2026".
String abbreviatedDateText(L10n l10n, DateTime date) =>
    l10n.coreDateAbbreviated(monthShortName(l10n, date.month), date.day, date.year);
