/// Ranking, medals, streaks, periods and titles (iOS `LeagueMath.swift`, `LeaguePeriods.swift`, `LeagueTitles.swift`).
/// Pure functions of the RPC results, so every app reaches the same answers. Text comes from [L10n], passed in.
library;

import '../../l10n/app_localizations.dart';
import 'friends_json.dart';
import 'friends_models.dart';
import 'league_zone.dart';

/// A player's score for one period: what ranking and medals compare.
class LeagueScore {
  const LeagueScore({this.chapters = 0, this.seconds = 0});

  final int chapters;
  final int seconds;

  /// Better: more chapters, then more time.
  bool beats(LeagueScore other) => chapters != other.chapters ? chapters > other.chapters : seconds > other.seconds;

  LeagueScore operator +(LeagueScore other) =>
      LeagueScore(chapters: chapters + other.chapters, seconds: seconds + other.seconds);

  @override
  bool operator ==(Object other) => other is LeagueScore && other.chapters == chapters && other.seconds == seconds;

  @override
  int get hashCode => Object.hash(chapters, seconds);
}

enum Medal {
  gold(1, '🥇', 'Gold'),
  silver(2, '🥈', 'Silver'),
  bronze(3, '🥉', 'Bronze');

  const Medal(this.place, this.emoji, this.label);
  final int place;
  final String emoji;
  final String label;

  static Medal? forPlace(int place) => switch (place) { 1 => gold, 2 => silver, 3 => bronze, _ => null };
}

class MedalCounts {
  MedalCounts({this.gold = 0, this.silver = 0, this.bronze = 0});

  int gold;
  int silver;
  int bronze;

  int get total => gold + silver + bronze;

  int operator [](Medal medal) => switch (medal) { Medal.gold => gold, Medal.silver => silver, Medal.bronze => bronze };

  void add(Medal medal) {
    switch (medal) {
      case Medal.gold:
        gold++;
      case Medal.silver:
        silver++;
      case Medal.bronze:
        bronze++;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MedalCounts && other.gold == gold && other.silver == silver && other.bronze == bronze;

  @override
  int get hashCode => Object.hash(gold, silver, bronze);
}

/// The board's time ranges, cut in the league's time zone. The season is the calendar month, ranked by season XP.
enum LeaguePeriod {
  today('today'),
  week('week'),
  month('month'),
  season('season'),
  allTime('allTime');

  const LeaguePeriod(this.raw);
  final String raw;

  /// The segment's label: "Today", "Week", "Month", "Season", "All".
  String title(L10n l10n) => switch (this) {
        today => l10n.socialPeriodToday,
        week => l10n.socialPeriodWeek,
        month => l10n.socialPeriodMonth,
        season => l10n.socialPeriodSeason,
        allTime => l10n.socialPeriodAll,
      };

  /// "this week" and friends, for section trailers.
  String phrase(L10n l10n) => switch (this) {
        today => l10n.socialPeriodPhraseToday,
        week => l10n.socialPeriodPhraseWeek,
        month => l10n.socialPeriodPhraseMonth,
        season => l10n.socialPeriodPhraseSeason,
        allTime => l10n.socialPeriodPhraseAll,
      };

  static LeaguePeriod? parse(String? raw) => values.where((p) => p.raw == raw).firstOrNull;
}

/// Medals are handed out per completed day, week and month.
enum MedalPeriod {
  day('Daily'),
  week('Weekly'),
  month('Monthly');

  const MedalPeriod(this.title);
  final String title;
}

abstract final class LeagueCalendar {
  /// All time starts here (UTC).
  static final allTimeStart = DateTime.fromMillisecondsSinceEpoch(946684800000, isUtc: true);

  /// The local day of [date], from local midnight to the next.
  static TimeRange dayRange(LocalDate date, LeagueZone zone) => TimeRange(zone.startOf(date), zone.startOf(date.addDays(1)));

  /// Monday to Monday around [date].
  static TimeRange weekRange(LocalDate date, LeagueZone zone) {
    final monday = date.addDays(-(date.weekday - 1));
    return TimeRange(zone.startOf(monday), zone.startOf(monday.addDays(7)));
  }

  /// The 1st to the 1st around [date].
  static TimeRange monthRange(LocalDate date, LeagueZone zone) => TimeRange(
        zone.startOf(LocalDate(date.year, date.month, 1)),
        zone.startOf(LocalDate.normalized(date.year, date.month + 1, 1)),
      );

  /// `[from, to)` of [period] around [now]. Days are local midnight to midnight, weeks Monday to Monday, months
  /// 1st to 1st.
  static TimeRange interval(LeaguePeriod period, DateTime now, LeagueZone zone) {
    final today = zone.date(now);
    return switch (period) {
      LeaguePeriod.today => dayRange(today, zone),
      LeaguePeriod.week => weekRange(today, zone),
      LeaguePeriod.month || LeaguePeriod.season => monthRange(today, zone),
      LeaguePeriod.allTime => TimeRange(allTimeStart, now.add(const Duration(days: 1))),
    };
  }

  static TimeRange medalInterval(MedalPeriod period, DateTime containing, LeagueZone zone) {
    final date = zone.date(containing);
    return switch (period) {
      MedalPeriod.day => dayRange(date, zone),
      MedalPeriod.week => weekRange(date, zone),
      MedalPeriod.month => monthRange(date, zone),
    };
  }

  /// Every completed [period] since the league was created (the one it was created in included), oldest first.
  static List<TimeRange> completed(MedalPeriod period, DateTime created, DateTime now, LeagueZone zone) {
    final result = <TimeRange>[];
    var current = medalInterval(period, created, zone);
    while (!current.end.isAfter(now) && result.length < 5000) {
      result.add(current);
      current = medalInterval(period, current.end, zone);
    }
    return result;
  }

  /// `yyyy-MM-dd` of [date] in [zone], as `league_daily` returns days.
  static String dayKey(DateTime date, LeagueZone zone) => zone.date(date).key;

  /// The local midnight starting the day [key] in [zone].
  static DateTime? date(String key, LeagueZone zone) {
    final local = LocalDate.parse(key);
    return local == null ? null : zone.startOf(local);
  }

  /// The day keys from [interval]'s start up to [last] (exclusive of the end), for charts.
  static List<String> dayKeys(TimeRange interval, DateTime last, LeagueZone zone) {
    final keys = <String>[];
    var day = zone.date(interval.start);
    final end = interval.end.isBefore(last) ? interval.end : last;
    while (zone.startOf(day).isBefore(end) && keys.length < 400) {
      keys.add(day.key);
      day = day.addDays(1);
    }
    return keys;
  }
}

/// Ranking, medals and streaks.
abstract final class LeagueMath {
  static int _byBoard(BoardEntry lhs, BoardEntry rhs) {
    if (lhs.chapters != rhs.chapters) return rhs.chapters.compareTo(lhs.chapters);
    if (lhs.seconds != rhs.seconds) return rhs.seconds.compareTo(lhs.seconds);
    final order = compareNames(lhs.displayName, rhs.displayName);
    return order != 0 ? order : lhs.userId.compareTo(rhs.userId);
  }

  /// Chapters desc, then seconds desc, then display name.
  static List<BoardEntry> ranked(List<BoardEntry> entries) => [...entries]..sort(_byBoard);

  /// By XP (season board), then the usual order.
  static List<BoardEntry> rankedByXp(List<BoardEntry> entries, Map<String, int> xp) {
    final order = {for (final (i, e) in ranked(entries).indexed) e.userId: i};
    return [...entries]..sort((lhs, rhs) {
        final left = xp[lhs.userId] ?? 0;
        final right = xp[rhs.userId] ?? 0;
        return left != right ? right.compareTo(left) : (order[lhs.userId] ?? 0).compareTo(order[rhs.userId] ?? 0);
      });
  }

  /// Places with shared ties (1, 1, 3): one more than the number of players strictly ahead.
  static Map<String, int> places(Map<String, LeagueScore> scores) => {
        for (final MapEntry(:key, :value) in scores.entries)
          key: 1 + scores.values.where((other) => other.beats(value)).length,
      };

  /// The medals of one completed period: gold for 1st, silver for 2nd, bronze for 3rd when there are at least
  /// three members. Nothing when nobody read a chapter.
  static Map<String, Medal> medals(Map<String, LeagueScore> scores) {
    if (!scores.values.any((s) => s.chapters > 0)) return {};
    final result = <String, Medal>{};
    for (final MapEntry(:key, :value) in places(scores).entries) {
      final medal = Medal.forPlace(value);
      if (medal == null) continue;
      if (medal == Medal.bronze && scores.length < 3) continue;
      result[key] = medal;
    }
    return result;
  }

  /// Every member's medal counts per period type, over completed periods since the league was created.
  static Map<String, Map<MedalPeriod, MedalCounts>> cabinet({
    required List<String> members,
    required List<DailyRow> daily,
    required DateTime created,
    required DateTime now,
    required LeagueZone zone,
  }) {
    final cabinet = {
      for (final m in members) m: {for (final p in MedalPeriod.values) p: MedalCounts()},
    };
    final dated = [
      for (final row in daily)
        if (LeagueCalendar.date(row.day, zone) case final DateTime date) (row, date),
    ];
    final memberSet = members.toSet();
    for (final period in MedalPeriod.values) {
      for (final interval in LeagueCalendar.completed(period, created, now, zone)) {
        final scores = {for (final m in members) m: const LeagueScore()};
        for (final (row, date) in dated) {
          if (memberSet.contains(row.userId) && interval.contains(date)) {
            scores[row.userId] = scores[row.userId]! + LeagueScore(chapters: row.chapters, seconds: row.seconds);
          }
        }
        for (final MapEntry(:key, :value) in medals(scores).entries) {
          cabinet[key]?[period]?.add(value);
        }
      }
    }
    return cabinet;
  }

  /// Consecutive days with a chapter, ending today or yesterday (league time zone).
  static int streak(Set<String> days, DateTime now, LeagueZone zone) {
    var day = zone.date(now);
    if (!days.contains(day.key)) {
      final yesterday = day.addDays(-1);
      if (!days.contains(yesterday.key)) return 0;
      day = yesterday;
    }
    var count = 0;
    while (days.contains(day.key)) {
      count++;
      day = day.addDays(-1);
    }
    return count;
  }

  /// Every member's current streak.
  static Map<String, int> streaks(List<String> members, List<DailyRow> daily, DateTime now, LeagueZone zone) {
    final days = <String, Set<String>>{};
    for (final row in daily) {
      if (row.chapters > 0) (days[row.userId] ??= {}).add(row.day);
    }
    return {for (final m in members) m: streak(days[m] ?? const {}, now, zone)};
  }

  /// The longest run of consecutive days with a chapter, ever.
  static int longestStreak(Set<String> days) {
    final dates = [for (final d in days) ?LocalDate.parse(d)]..sort();
    var best = 0;
    var run = 0;
    LocalDate? previous;
    for (final date in dates) {
      run = previous != null && previous.addDays(1) == date ? run + 1 : 1;
      if (run > best) best = run;
      previous = date;
    }
    return best;
  }

  /// Rows whose day falls in [interval].
  static List<DailyRow> rows(List<DailyRow> daily, TimeRange interval, LeagueZone zone) => [
        for (final row in daily)
          if (LeagueCalendar.date(row.day, zone) case final DateTime date)
            if (interval.contains(date)) row,
      ];

  /// Most chapters each member read in one day among [daily].
  static Map<String, int> bestDays(List<DailyRow> daily) {
    final best = <String, int>{};
    for (final row in daily) {
      final current = best[row.userId] ?? 0;
      best[row.userId] = row.chapters > current ? row.chapters : current;
    }
    return best;
  }

  /// The one member with the highest value at or above [minimum]; nobody on a tie.
  static String? uniqueMax<T extends num>(Map<String, T> values, T minimum) {
    final eligible = {for (final e in values.entries) if (e.value >= minimum) e.key: e.value};
    if (eligible.isEmpty) return null;
    final top = eligible.values.reduce((a, b) => a > b ? a : b);
    final leaders = eligible.entries.where((e) => e.value == top).toList();
    return leaders.length == 1 ? leaders.first.key : null;
  }

  /// The one member with the lowest value; nobody on a tie.
  static String? uniqueMin<T extends num>(Map<String, T> values) {
    if (values.isEmpty) return null;
    final bottom = values.values.reduce((a, b) => a < b ? a : b);
    final leaders = values.entries.where((e) => e.value == bottom).toList();
    return leaders.length == 1 ? leaders.first.key : null;
  }

  /// "Leading by 3 chapters" / "Behind by 2 chapters" for the live period.
  static Standing? standing(String me, List<BoardEntry> entries) {
    final list = ranked(entries);
    final index = list.indexWhere((e) => e.userId == me);
    if (index < 0 || list.length < 2) return null;
    final mine = list[index];
    final scores = {for (final e in list) e.userId: LeagueScore(chapters: e.chapters, seconds: e.seconds)};
    final place = places(scores)[me] ?? index + 1;
    if (place == 1) {
      final others = list.where((e) => e.userId != me).toList();
      final runnerUp = others.firstOrNull;
      final tied = others.any((e) => scores[e.userId] == scores[me]);
      return Standing(
        place: 1,
        gap: mine.chapters - (runnerUp?.chapters ?? 0),
        rival: runnerUp?.displayName,
        tied: tied,
        total: list.length,
      );
    }
    final leader = list.first;
    return Standing(place: place, gap: leader.chapters - mine.chapters, rival: leader.displayName, tied: false, total: list.length);
  }
}

class Standing {
  const Standing({required this.place, required this.gap, this.rival, required this.tied, required this.total});

  final int place;

  /// Chapters ahead of 2nd (when 1st) or behind 1st.
  final int gap;

  /// The runner-up (when 1st) or the leader.
  final String? rival;
  final bool tied;
  final int total;

  String headline(L10n l10n) {
    if (tied) return l10n.socialStandingTied;
    if (place == 1) return gap > 0 ? l10n.socialStandingLeadingBy(gap) : l10n.socialStandingLeadingOnTime;
    return gap > 0 ? l10n.socialStandingBehindBy(gap) : l10n.socialStandingBehindOnTime;
  }
}

/// Numbers as the league shows them.
abstract final class LeagueFormat {
  /// "45s", "12m", "3h 20m", "2d 4h" (DateComponentsFormatter, abbreviated, two units).
  static String duration(L10n l10n, int seconds) {
    if (seconds < 60) return seconds > 0 ? l10n.socialDurationSeconds(seconds) : l10n.socialDurationMinutes(0);
    final days = seconds ~/ 86400;
    final hours = seconds % 86400 ~/ 3600;
    final minutes = seconds % 3600 ~/ 60;
    final parts = <String>[
      if (days > 0) l10n.socialDurationDays(days),
      if (hours > 0) l10n.socialDurationHours(hours),
      if (minutes > 0) l10n.socialDurationMinutes(minutes),
    ];
    return parts.take(2).join(' ');
  }

  static String chapters(L10n l10n, int count) => l10n.socialChapterCount(count);
}

enum LeagueTitleKind {
  champion('👑', 'League Champion'),
  streak('🔥', 'Streak Master'),
  bingeLord('📚', 'Binge Lord'),
  nightOwl('🦉', 'Night Owl'),
  earlyBird('🌅', 'Early Bird'),
  marathoner('⏱️', 'Marathoner'),
  speedReader('⚡', 'Speed Reader'),
  explorer('🧭', 'Explorer'),
  genreKing('🎭', 'Genre King');

  const LeagueTitleKind(this.emoji, this.label);
  final String emoji;

  /// The English name, stored in a profile's `title` (shared with every app), so not translated.
  final String label;

  /// The name as this device shows it.
  String title(L10n l10n) => switch (this) {
        champion => l10n.socialTitleChampion,
        streak => l10n.socialTitleStreak,
        bingeLord => l10n.socialTitleBingeLord,
        nightOwl => l10n.socialTitleNightOwl,
        earlyBird => l10n.socialTitleEarlyBird,
        marathoner => l10n.socialTitleMarathoner,
        speedReader => l10n.socialTitleSpeedReader,
        explorer => l10n.socialTitleExplorer,
        genreKing => l10n.socialTitleGenreKing,
      };

  String rule(L10n l10n) => switch (this) {
        champion => l10n.socialTitleChampionRule,
        streak => l10n.socialTitleStreakRule,
        bingeLord => l10n.socialTitleBingeLordRule,
        nightOwl => l10n.socialTitleNightOwlRule,
        earlyBird => l10n.socialTitleEarlyBirdRule,
        marathoner => l10n.socialTitleMarathonerRule,
        speedReader => l10n.socialTitleSpeedReaderRule,
        explorer => l10n.socialTitleExplorerRule,
        genreKing => l10n.socialTitleGenreKingRule,
      };
}

/// A title for this month and who holds it (nobody on a tie or when no one qualifies).
class LeagueTitle {
  const LeagueTitle({required this.kind, this.genre, this.holder, this.value});

  final LeagueTitleKind kind;
  final String? genre;
  final String? holder;

  /// The holder's number: days (streak), seconds (marathoner, speed reader per chapter), series or chapters.
  final int? value;

  /// The holder's number as shown ("12 chapters", "4 days").
  String? detail(L10n l10n) {
    final n = value;
    if (n == null) return null;
    return switch (kind) {
      LeagueTitleKind.champion => null,
      LeagueTitleKind.streak => l10n.socialTitleDetailDays(n),
      LeagueTitleKind.bingeLord => l10n.socialTitleDetailInADay(n),
      LeagueTitleKind.nightOwl => l10n.socialTitleDetailAtNight(n),
      LeagueTitleKind.earlyBird => l10n.socialTitleDetailEarly(n),
      LeagueTitleKind.marathoner => LeagueFormat.duration(l10n, n),
      LeagueTitleKind.speedReader => l10n.socialTitleDetailPace(LeagueFormat.duration(l10n, n)),
      LeagueTitleKind.explorer => l10n.socialTitleDetailSeries(n),
      LeagueTitleKind.genreKing => LeagueFormat.chapters(l10n, n),
    };
  }

  String get id => kind.name + (genre == null ? '' : ':$genre');

  String get name => genre == null ? kind.label : '${kind.label} · $genre';

  /// [name] as this device shows it (the genre is the source's).
  String displayName(L10n l10n) => genre == null ? kind.title(l10n) : '${kind.title(l10n)} · $genre';

  /// As stored in a profile's `title` and shown under names: "🎭 Genre King · Action".
  String get label => '${kind.emoji} $name';
}

/// The current month's titles.
abstract final class LeagueTitles {
  static const speedReaderMinimum = 20;
  static const genreKingMinimum = 5;

  static List<LeagueTitle> titles({
    required List<BoardEntry> monthBoard,
    required List<DailyRow> monthDaily,
    required List<HourRow> monthHours,
    required Map<String, int> streaks,
  }) {
    final readers = monthBoard.where((e) => e.chapters > 0).toList();
    final active = readers.map((e) => e.userId).toSet();
    Map<String, T> onlyActive<T>(Map<String, T> values) => {
          for (final e in values.entries)
            if (active.contains(e.key)) e.key: e.value,
        };
    final titles = <LeagueTitle>[LeagueTitle(kind: LeagueTitleKind.champion, holder: champion(readers))];

    final streakHolder = LeagueMath.uniqueMax(onlyActive(streaks), 3);
    titles.add(LeagueTitle(
      kind: LeagueTitleKind.streak,
      holder: streakHolder,
      value: streakHolder == null ? null : streaks[streakHolder],
    ));
    titles.add(_maxTitle(LeagueTitleKind.bingeLord, onlyActive(LeagueMath.bestDays(monthDaily))));
    titles.add(_maxTitle(LeagueTitleKind.nightOwl, onlyActive(hourCounts(monthHours, 0, 4))));
    titles.add(_maxTitle(LeagueTitleKind.earlyBird, onlyActive(hourCounts(monthHours, 5, 8))));

    final time = {for (final e in readers) e.userId: e.seconds};
    final marathoner = LeagueMath.uniqueMax(time, 1);
    titles.add(LeagueTitle(
      kind: LeagueTitleKind.marathoner,
      holder: marathoner,
      value: marathoner == null ? null : time[marathoner]!,
    ));

    final paces = {
      for (final e in readers)
        if (e.chapters >= speedReaderMinimum && e.seconds > 0) e.userId: e.seconds / e.chapters,
    };
    final speedy = LeagueMath.uniqueMin(paces);
    titles.add(LeagueTitle(
      kind: LeagueTitleKind.speedReader,
      holder: speedy,
      value: speedy == null ? null : paces[speedy]!.toInt(),
    ));

    final series = {for (final e in readers) e.userId: e.series};
    titles.add(_maxTitle(LeagueTitleKind.explorer, series));

    for (final genre in topGenres(monthBoard, 3)) {
      final counts = {for (final e in readers) e.userId: e.genres[genre] ?? 0};
      final holder = LeagueMath.uniqueMax(counts, genreKingMinimum);
      titles.add(LeagueTitle(
        kind: LeagueTitleKind.genreKing,
        genre: genre,
        holder: holder,
        value: holder == null ? null : counts[holder]!,
      ));
    }
    return titles;
  }

  /// 1st on the board with at least a chapter, unless tied with 2nd.
  static String? champion(List<BoardEntry> readers) {
    final list = LeagueMath.ranked(readers);
    if (list.isEmpty) return null;
    if (list.length > 1) {
      final first = LeagueScore(chapters: list[0].chapters, seconds: list[0].seconds);
      if (!first.beats(LeagueScore(chapters: list[1].chapters, seconds: list[1].seconds))) return null;
    }
    return list.first.userId;
  }

  /// The league's genres with the most chapters (all members together), ties by name.
  static List<String> topGenres(List<BoardEntry> board, int limit) {
    final totals = <String, int>{};
    for (final entry in board) {
      for (final MapEntry(:key, :value) in entry.genres.entries) {
        totals[key] = (totals[key] ?? 0) + value;
      }
    }
    final list = totals.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => a.value != b.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return list.take(limit).map((e) => e.key).toList();
  }

  static Map<String, int> hourCounts(List<HourRow> hours, int from, int to) {
    final counts = <String, int>{};
    for (final row in hours) {
      if (row.hour >= from && row.hour <= to) counts[row.userId] = (counts[row.userId] ?? 0) + row.chapters;
    }
    return counts;
  }

  static LeagueTitle _maxTitle(LeagueTitleKind kind, Map<String, int> values) {
    final holder = LeagueMath.uniqueMax(values, 1);
    return LeagueTitle(kind: kind, holder: holder, value: holder == null ? null : values[holder]!);
  }
}
