/// The Arena's time zone and calendar (iOS `TimeZone` + `LeagueCalendar.calendar`: Gregorian, weeks from Monday).
/// Dart has no IANA database, so zones come from [LeagueZone.resolver]: by default a table of common zones with
/// their DST rules; the Friends build may plug the `timezone` package in (see the build report). No Flutter imports.
library;

/// A wall-clock date (no time, no zone).
class LocalDate implements Comparable<LocalDate> {
  const LocalDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  /// Normalised through `DateTime.utc`, so `LocalDate(2026, 1, 32)` is 1 February.
  factory LocalDate.normalized(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    return LocalDate(d.year, d.month, d.day);
  }

  LocalDate addDays(int days) => LocalDate.normalized(year, month, day + days);

  /// ISO weekday: 1 Monday … 7 Sunday.
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// Whole days from [other] to this.
  int daysSince(LocalDate other) =>
      DateTime.utc(year, month, day).difference(DateTime.utc(other.year, other.month, other.day)).inDays;

  /// `yyyy-MM-dd`.
  String get key =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  static LocalDate? parse(String key) {
    final parts = key.split('-').map(int.tryParse).toList();
    if (parts.length != 3 || parts.any((p) => p == null)) return null;
    return LocalDate(parts[0]!, parts[1]!, parts[2]!);
  }

  @override
  int compareTo(LocalDate other) => key.compareTo(other.key);

  @override
  bool operator ==(Object other) => other is LocalDate && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => key;
}

/// `[start, end)` in absolute time (Foundation `DateInterval`).
class TimeRange {
  const TimeRange(this.start, this.end);

  final DateTime start;
  final DateTime end;

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  Duration get duration => end.difference(start);

  @override
  bool operator ==(Object other) => other is TimeRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// A daylight saving rule: the transition instants of a year, in UTC.
typedef DstRule = ({DateTime start, DateTime end})? Function(int year);

/// An IANA time zone, as far as the Arena needs it: the UTC offset at any instant.
class LeagueZone {
  const LeagueZone(this.id, this._standard, [this._rule]);

  final String id;
  final Duration _standard;
  final DstRule? _rule;

  static const utc = LeagueZone('UTC', Duration.zero);

  /// Turns an identifier into a zone; replace it to use a full time zone database.
  static LeagueZone? Function(String id) resolver = knownZone;

  /// The zone for [id]; unknown identifiers read as UTC, as iOS `TimeZone(identifier:) ?? UTC`.
  static LeagueZone named(String id) => resolver(id) ?? utc;

  /// The offset from UTC at [instant].
  Duration offsetAt(DateTime instant) {
    final rule = _rule;
    if (rule == null) return _standard;
    final utc = instant.toUtc();
    final window = rule(utc.year);
    if (window == null) return _standard;
    final inside = window.start.isBefore(window.end)
        ? !utc.isBefore(window.start) && utc.isBefore(window.end)
        : !utc.isBefore(window.start) || utc.isBefore(window.end);
    return inside ? _standard + const Duration(hours: 1) : _standard;
  }

  /// The wall clock at [instant] (a UTC `DateTime` holding local fields).
  DateTime wall(DateTime instant) => instant.toUtc().add(offsetAt(instant));

  LocalDate date(DateTime instant) {
    final w = wall(instant);
    return LocalDate(w.year, w.month, w.day);
  }

  int hour(DateTime instant) => wall(instant).hour;

  /// The instant a wall-clock time happens (the earlier one across a DST overlap).
  DateTime instant(int year, int month, int day, [int hour = 0, int minute = 0]) {
    final naive = DateTime.utc(year, month, day, hour, minute);
    var guess = naive.subtract(offsetAt(naive));
    guess = naive.subtract(offsetAt(guess));
    final check = naive.subtract(offsetAt(guess));
    return check.isBefore(guess) ? check : guess;
  }

  /// Local midnight starting [date].
  DateTime startOf(LocalDate date) => instant(date.year, date.month, date.day);

  DateTime startOfDay(DateTime instant) => startOf(date(instant));

  @override
  bool operator ==(Object other) => other is LeagueZone && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'LeagueZone($id)';
}

/// The last [weekday] (1 Monday … 7 Sunday) of a month.
DateTime _lastWeekday(int year, int month, int weekday) {
  var day = DateTime.utc(year, month + 1, 0);
  while (day.weekday != weekday) {
    day = day.subtract(const Duration(days: 1));
  }
  return day;
}

/// The [n]th [weekday] of a month.
DateTime _nthWeekday(int year, int month, int weekday, int n) {
  var day = DateTime.utc(year, month, 1);
  while (day.weekday != weekday) {
    day = day.add(const Duration(days: 1));
  }
  return day.add(Duration(days: 7 * (n - 1)));
}

/// EU: last Sunday of March to last Sunday of October, 01:00 UTC.
({DateTime start, DateTime end}) _eu(int year) => (
      start: _lastWeekday(year, 3, DateTime.sunday).add(const Duration(hours: 1)),
      end: _lastWeekday(year, 10, DateTime.sunday).add(const Duration(hours: 1)),
    );

/// US and Canada: second Sunday of March to first Sunday of November, 02:00 local.
DstRule _us(int standardHours) => (year) => (
      start: _nthWeekday(year, 3, DateTime.sunday, 2).add(Duration(hours: 2 - standardHours)),
      end: _nthWeekday(year, 11, DateTime.sunday, 1).add(Duration(hours: 1 - standardHours)),
    );

/// South-east Australia: first Sunday of October to first Sunday of April, 02:00 standard (16:00 UTC the day before).
({DateTime start, DateTime end}) _au(int year) => (
      start: _nthWeekday(year, 10, DateTime.sunday, 1).subtract(const Duration(hours: 8)),
      end: _nthWeekday(year, 4, DateTime.sunday, 1).subtract(const Duration(hours: 8)),
    );

/// New Zealand: last Sunday of September to first Sunday of April, 02:00 standard.
({DateTime start, DateTime end}) _nz(int year) => (
      start: _lastWeekday(year, 9, DateTime.sunday).subtract(const Duration(hours: 10)),
      end: _nthWeekday(year, 4, DateTime.sunday, 1).subtract(const Duration(hours: 10)),
    );

Duration _h(num hours) => Duration(minutes: (hours * 60).round());

const _euZones = {
  'Europe/London': 0, 'Europe/Dublin': 0, 'Europe/Lisbon': 0, 'Atlantic/Canary': 0, 'Atlantic/Madeira': 0,
  'Europe/Belgrade': 1, 'Europe/Berlin': 1, 'Europe/Paris': 1, 'Europe/Madrid': 1, 'Europe/Rome': 1,
  'Europe/Amsterdam': 1, 'Europe/Brussels': 1, 'Europe/Vienna': 1, 'Europe/Zurich': 1, 'Europe/Stockholm': 1,
  'Europe/Oslo': 1, 'Europe/Copenhagen': 1, 'Europe/Prague': 1, 'Europe/Warsaw': 1, 'Europe/Budapest': 1,
  'Europe/Zagreb': 1, 'Europe/Ljubljana': 1, 'Europe/Sarajevo': 1, 'Europe/Podgorica': 1, 'Europe/Skopje': 1,
  'Europe/Bratislava': 1, 'Europe/Luxembourg': 1, 'Europe/Monaco': 1, 'Europe/Malta': 1, 'Europe/Tirane': 1,
  'Europe/Andorra': 1, 'Europe/Gibraltar': 1, 'Europe/San_Marino': 1, 'Europe/Vatican': 1, 'Europe/Vaduz': 1,
  'Europe/Athens': 2, 'Europe/Helsinki': 2, 'Europe/Kiev': 2, 'Europe/Kyiv': 2, 'Europe/Riga': 2,
  'Europe/Vilnius': 2, 'Europe/Tallinn': 2, 'Europe/Sofia': 2, 'Europe/Bucharest': 2, 'Europe/Chisinau': 2,
  'Asia/Nicosia': 2,
};

const _fixedZones = {
  'UTC': 0, 'Etc/UTC': 0, 'GMT': 0, 'Etc/GMT': 0, 'Africa/Abidjan': 0, 'Atlantic/Reykjavik': 0,
  'Africa/Lagos': 1, 'Africa/Algiers': 1, 'Africa/Tunis': 1, 'Africa/Johannesburg': 2, 'Africa/Cairo': 2,
  'Europe/Kaliningrad': 2, 'Europe/Moscow': 3, 'Europe/Istanbul': 3, 'Europe/Minsk': 3, 'Asia/Riyadh': 3,
  'Asia/Baghdad': 3, 'Africa/Nairobi': 3, 'Asia/Qatar': 3, 'Asia/Dubai': 4, 'Asia/Baku': 4, 'Asia/Tbilisi': 4,
  'Asia/Yerevan': 4, 'Europe/Samara': 4, 'Asia/Kabul': 4.5, 'Asia/Tehran': 3.5, 'Asia/Karachi': 5,
  'Asia/Tashkent': 5, 'Asia/Yekaterinburg': 5, 'Asia/Kolkata': 5.5, 'Asia/Calcutta': 5.5, 'Asia/Colombo': 5.5,
  'Asia/Kathmandu': 5.75, 'Asia/Dhaka': 6, 'Asia/Almaty': 5, 'Asia/Omsk': 6, 'Asia/Yangon': 6.5,
  'Asia/Bangkok': 7, 'Asia/Jakarta': 7, 'Asia/Ho_Chi_Minh': 7, 'Asia/Novosibirsk': 7, 'Asia/Krasnoyarsk': 7,
  'Asia/Shanghai': 8, 'Asia/Hong_Kong': 8, 'Asia/Taipei': 8, 'Asia/Singapore': 8, 'Asia/Kuala_Lumpur': 8,
  'Asia/Manila': 8, 'Australia/Perth': 8, 'Asia/Irkutsk': 8, 'Asia/Tokyo': 9, 'Asia/Seoul': 9,
  'Asia/Yakutsk': 9, 'Australia/Darwin': 9.5, 'Australia/Brisbane': 10, 'Asia/Vladivostok': 10,
  'Pacific/Guam': 10, 'Asia/Magadan': 11, 'Pacific/Noumea': 11, 'Asia/Kamchatka': 12, 'Pacific/Fiji': 12,
  'America/Sao_Paulo': -3, 'America/Argentina/Buenos_Aires': -3, 'America/Buenos_Aires': -3,
  'America/Montevideo': -3, 'America/Bogota': -5, 'America/Lima': -5, 'America/Caracas': -4,
  'America/La_Paz': -4, 'America/Puerto_Rico': -4, 'America/Panama': -5, 'America/Cancun': -5,
  'America/Mexico_City': -6, 'America/Guatemala': -6, 'America/Costa_Rica': -6, 'America/Regina': -6,
  'America/Phoenix': -7, 'Pacific/Honolulu': -10, 'Pacific/Tahiti': -10, 'Pacific/Pago_Pago': -11,
};

const _usZones = {
  'America/St_Johns': -3.5, 'America/Halifax': -4, 'America/New_York': -5, 'America/Toronto': -5,
  'America/Detroit': -5, 'America/Montreal': -5, 'America/Chicago': -6, 'America/Winnipeg': -6,
  'America/Denver': -7, 'America/Edmonton': -7, 'America/Boise': -7, 'America/Los_Angeles': -8,
  'America/Vancouver': -8, 'America/Tijuana': -8, 'America/Anchorage': -9, 'America/Havana': -5,
};

/// The built-in table: common zones and their DST rules.
LeagueZone? knownZone(String id) {
  if (_fixedZones[id] case final num hours) return LeagueZone(id, _h(hours));
  if (_euZones[id] case final int hours) return LeagueZone(id, _h(hours), _eu);
  if (_usZones[id] case final num hours) return LeagueZone(id, _h(hours), _us(hours.floor()));
  switch (id) {
    case 'Australia/Sydney' || 'Australia/Melbourne' || 'Australia/Canberra' || 'Australia/Hobart':
      return LeagueZone(id, _h(10), _au);
    case 'Australia/Adelaide':
      return LeagueZone(id, _h(9.5), _au);
    case 'Pacific/Auckland':
      return LeagueZone(id, _h(12), _nz);
  }
  return null;
}
