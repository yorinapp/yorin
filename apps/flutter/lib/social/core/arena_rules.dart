/// XP, levels, seasons, tiers, quests, challenges, rivalry, achievements, bets and races (iOS `ArenaRules.swift`,
/// `ArenaQuests.swift`, `ArenaCompetition.swift`, `ArenaBets.swift`, `ArenaRaces.swift`). Pure, so every app reaches
/// the same numbers. Text comes from [L10n], passed in.
library;

import 'dart:math' as math;

import '../../l10n/app_localizations.dart';
import 'friends_models.dart';
import 'league_math.dart';
import 'league_zone.dart';

abstract final class ArenaXP {
  /// XP is violet on every app.
  static const colorHex = 0x8B5CF6;
  static const perChapter = 10;

  /// Minutes count up to this many per chapter, so leaving the reader open earns nothing.
  static const minutesCapPerChapter = 30;
  static const perChallengeWin = 250;
  static const perQuest = 50;

  /// `10 × chapters + min(minutes, 30 × chapters)`, minutes = floor(seconds / 60).
  static int reads(int chapters, int seconds) {
    final c = math.max(chapters, 0);
    final minutes = math.max(seconds, 0) ~/ 60;
    return perChapter * c + math.min(minutes, minutesCapPerChapter * c);
  }

  /// Reads XP over days: the minutes cap applies per day.
  static int readsOfDays(Iterable<DailyRow> days) => days.fold(0, (sum, row) => sum + reads(row.chapters, row.seconds));

  static int total({required int readsXP, required int challengeWins, required int quests}) =>
      readsXP + perChallengeWin * challengeWins + perQuest * quests;
}

/// A level from lifetime XP: level L needs `50 × L × (L + 1)` XP in total.
class ArenaLevel {
  ArenaLevel(int xp)
      : xp = math.max(xp, 0),
        level = levelForXP(math.max(xp, 0));

  final int xp;
  final int level;

  static int threshold(int level) => 50 * level * (level + 1);

  static int levelForXP(int xp) {
    var level = ((math.sqrt(1 + 4 * math.max(xp, 0) / 50) - 1) / 2).floor();
    while (threshold(level + 1) <= xp) {
      level++;
    }
    while (level > 0 && threshold(level) > xp) {
      level--;
    }
    return level;
  }

  static String nameOf(L10n l10n, int level) {
    if (level < 5) return l10n.socialLevelNovice;
    if (level < 10) return l10n.socialLevelPageTurner;
    if (level < 15) return l10n.socialLevelChapterChaser;
    if (level < 20) return l10n.socialLevelBingeApprentice;
    if (level < 25) return l10n.socialLevelMangaKnight;
    if (level < 30) return l10n.socialLevelArcConqueror;
    if (level < 40) return l10n.socialLevelVolumeLord;
    if (level < 50) return l10n.socialLevelOtakuSage;
    return l10n.socialLevelLegendary;
  }

  String name(L10n l10n) => nameOf(l10n, level);
  int get floor => threshold(level);
  int get next => threshold(level + 1);

  /// 0…1 of the way from this level to the next.
  double get progress => (xp - floor) / math.max(next - floor, 1);

  int get toNext => next - xp;

  @override
  bool operator ==(Object other) => other is ArenaLevel && other.xp == xp;

  @override
  int get hashCode => xp.hashCode;
}

/// A season's rank badge, from that season's XP.
enum ArenaTier {
  bronze(0, 0xCD7F32),
  silver(500, 0xC0C7D0),
  gold(1500, 0xF5C542),
  platinum(3000, 0x5ED3C9),
  diamond(5000, 0x6AA8FF),
  legend(8000, 0x9B5CFF);

  const ArenaTier(this.threshold, this.hex);
  final int threshold;
  final int hex;

  /// "Bronze" … "Legend".
  String label(L10n l10n) => switch (this) {
        bronze => l10n.socialTierBronze,
        silver => l10n.socialTierSilver,
        gold => l10n.socialTierGold,
        platinum => l10n.socialTierPlatinum,
        diamond => l10n.socialTierDiamond,
        legend => l10n.socialTierLegend,
      };

  static ArenaTier forXP(int xp) => values.lastWhere((t) => xp >= t.threshold, orElse: () => bronze);

  ArenaTier? get next => index + 1 < values.length ? values[index + 1] : null;

  /// 0…1 of the way to the next tier; 1 at Legend.
  static double progress(int xp) {
    final tier = forXP(xp);
    final next = tier.next;
    if (next == null) return 1;
    return (xp - tier.threshold) / (next.threshold - tier.threshold);
  }
}

/// Seasons are calendar months in the Arena's time zone, numbered from November 2026.
class ArenaSeason {
  const ArenaSeason({required this.number, required this.interval, required this.year, required this.month});

  final int number;
  final TimeRange interval;

  /// The season's calendar month in the Arena's time zone.
  final int year;
  final int month;

  static const firstYear = 2026;
  static const firstMonth = 11;

  /// "November 2026".
  String monthName(L10n l10n) => l10n.socialMonthYear('m$month', '$year');

  /// "Season 1 — November 2026".
  String name(L10n l10n) => l10n.socialSeasonName(number, monthName(l10n));
  String shortName(L10n l10n) => l10n.socialSeasonShort(number);

  static int numberOf(int year, int month) => (year - firstYear) * 12 + (month - firstMonth) + 1;

  static ArenaSeason containing(DateTime date, LeagueZone zone) {
    final local = zone.date(date);
    return ArenaSeason(
      number: numberOf(local.year, local.month),
      interval: LeagueCalendar.monthRange(local, zone),
      year: local.year,
      month: local.month,
    );
  }

  /// Finished seasons from Season 1 up to the one before [now]'s, oldest first.
  static List<ArenaSeason> past(DateTime now, LeagueZone zone) {
    final result = <ArenaSeason>[];
    var season = containing(zone.startOf(const LocalDate(firstYear, firstMonth, 1)), zone);
    while (!season.interval.end.isAfter(now) && result.length < 240) {
      result.add(season);
      season = containing(season.interval.end, zone);
    }
    return result;
  }

  /// Whether a challenge ending at [end] counts for this season.
  bool owns(DateTime end) => interval.contains(end);

  @override
  bool operator ==(Object other) => other is ArenaSeason && other.number == number;

  @override
  int get hashCode => number.hashCode;
}

/// The daily quest pool, in the contract's order (the index is the pool index).
enum ArenaQuest {
  read3('📖', 3),
  minutes20('⏳', 20),
  twoSeries('🎨', 2),
  beforeNine('🌅', 1),
  afterTen('🌙', 1),
  streak('🔥', 1),
  outRead('⚔️', 1),
  read5('📚', 5),
  newSeries('🧭', 1),
  minutes45('⏱️', 45);

  const ArenaQuest(this.emoji, this.target);
  final String emoji;
  final int target;

  /// "Read 3 chapters".
  String title(L10n l10n) => switch (this) {
        read3 => l10n.socialQuestRead3,
        minutes20 => l10n.socialQuestMinutes20,
        twoSeries => l10n.socialQuestTwoSeries,
        beforeNine => l10n.socialQuestBeforeNine,
        afterTen => l10n.socialQuestAfterTen,
        streak => l10n.socialQuestStreak,
        outRead => l10n.socialQuestOutRead,
        read5 => l10n.socialQuestRead5,
        newSeries => l10n.socialQuestNewSeries,
        minutes45 => l10n.socialQuestMinutes45,
      };

  /// "3 chapters", for the compact quest chips.
  String shortTitle(L10n l10n) => switch (this) {
        read3 => l10n.socialQuestRead3Short,
        minutes20 => l10n.socialQuestMinutes20Short,
        twoSeries => l10n.socialQuestTwoSeriesShort,
        beforeNine => l10n.socialQuestBeforeNineShort,
        afterTen => l10n.socialQuestAfterTenShort,
        streak => l10n.socialQuestStreakShort,
        outRead => l10n.socialQuestOutReadShort,
        read5 => l10n.socialQuestRead5Short,
        newSeries => l10n.socialQuestNewSeriesShort,
        minutes45 => l10n.socialQuestMinutes45Short,
      };

  int get raw => index;

  /// Quests `league_daily` alone can decide.
  bool get fromDailyRows => switch (this) {
        read3 || read5 || minutes20 || minutes45 || streak || outRead => true,
        _ => false,
      };
}

/// What one player did on one day, as much as the quests need.
class QuestDayStats {
  QuestDayStats({this.chapters = 0, this.seconds = 0, this.series = 0, Map<int, int>? hours, this.newSeries = false, this.othersBest = 0})
      : hours = hours ?? {};

  int chapters;
  int seconds;

  /// Distinct series that day.
  int series;

  /// Chapters per hour of the day (Arena time zone).
  final Map<int, int> hours;

  /// Read a series that day which they hadn't read earlier in the same week.
  bool newSeries;

  /// The most chapters any other player read that day.
  int othersBest;
}

/// A quest's state for one player on one day.
class QuestProgress {
  const QuestProgress(this.quest, this.value);

  final ArenaQuest quest;
  final int value;

  int get target => quest.target;
  bool get done => value >= target;
  double get fraction => math.min(value / math.max(target, 1), 1);

  /// "2/3", "12/20 min", "Done".
  String label(L10n l10n) {
    if (done) return l10n.commonDone;
    return switch (quest) {
      ArenaQuest.minutes20 || ArenaQuest.minutes45 => l10n.socialQuestMinutesProgress(value, target),
      ArenaQuest.read3 || ArenaQuest.read5 || ArenaQuest.twoSeries => '$value/$target',
      _ => '0/1',
    };
  }

  @override
  bool operator ==(Object other) => other is QuestProgress && other.quest == quest && other.value == value;

  @override
  int get hashCode => Object.hash(quest, value);
}

abstract final class ArenaQuests {
  /// Day 0 of the quest rotation.
  static const epochDay = '2026-11-11';
  static const perDay = 3;

  static int dayIndex(String dayKey) {
    final day = LocalDate.parse(dayKey);
    final epoch = LocalDate.parse(epochDay)!;
    return day == null ? 0 : day.daysSince(epoch);
  }

  /// Quest i = POOL[(D × 7 + i × 5) mod count], moving on to the next index on a duplicate.
  static List<ArenaQuest> questsOf(int dayIndex) {
    const pool = ArenaQuest.values;
    final chosen = <ArenaQuest>[];
    for (var slot = 0; slot < perDay; slot++) {
      var index = ((dayIndex * 7 + slot * 5) % pool.length + pool.length) % pool.length;
      while (chosen.contains(pool[index])) {
        index = (index + 1) % pool.length;
      }
      chosen.add(pool[index]);
    }
    return chosen;
  }

  static List<ArenaQuest> on(String dayKey) => questsOf(dayIndex(dayKey));

  static QuestProgress progress(ArenaQuest quest, QuestDayStats stats) {
    final minutes = math.max(stats.seconds, 0) ~/ 60;
    final value = switch (quest) {
      ArenaQuest.read3 || ArenaQuest.read5 => stats.chapters,
      ArenaQuest.minutes20 || ArenaQuest.minutes45 => minutes,
      ArenaQuest.twoSeries => stats.series,
      ArenaQuest.beforeNine => stats.hours.entries.any((e) => e.key < 9 && e.value > 0) ? 1 : 0,
      ArenaQuest.afterTen => stats.hours.entries.any((e) => e.key >= 22 && e.value > 0) ? 1 : 0,
      ArenaQuest.streak => stats.chapters > 0 ? 1 : 0,
      ArenaQuest.outRead => stats.chapters > 0 && stats.chapters > stats.othersBest ? 1 : 0,
      ArenaQuest.newSeries => stats.newSeries && stats.chapters > 0 ? 1 : 0,
    };
    return QuestProgress(quest, math.max(value, 0));
  }

  static List<ArenaQuest> completed(List<ArenaQuest> quests, QuestDayStats stats) =>
      quests.where((q) => progress(q, stats).done).toList();

  static void _othersBest(Map<String, QuestDayStats> stats, List<String> members) {
    for (final member in members) {
      var best = 0;
      for (final MapEntry(:key, :value) in stats.entries) {
        if (key != member && value.chapters > best) best = value.chapters;
      }
      stats[member]?.othersBest = best;
    }
  }

  /// Every player's stats for one day from `league_daily` alone.
  static Map<String, QuestDayStats> dailyStats(String day, List<String> members, List<DailyRow> daily) {
    final stats = {for (final m in members) m: QuestDayStats()};
    for (final row in daily) {
      if (row.day != day) continue;
      final s = stats[row.userId];
      if (s == null) continue;
      s.chapters += row.chapters;
      s.seconds += row.seconds;
    }
    _othersBest(stats, members);
    return stats;
  }

  /// Every player's full stats for a day from that day's board and hours, plus the week's series counts.
  static Map<String, QuestDayStats> fullStats({
    required List<String> members,
    required List<BoardEntry> dayBoard,
    required List<HourRow> dayHours,
    List<BoardEntry>? weekBefore,
    List<BoardEntry>? weekThrough,
  }) {
    final stats = {for (final m in members) m: QuestDayStats()};
    for (final entry in dayBoard) {
      final s = stats[entry.userId];
      if (s == null) continue;
      s
        ..chapters = entry.chapters
        ..seconds = entry.seconds
        ..series = entry.series;
    }
    for (final row in dayHours) {
      final s = stats[row.userId];
      if (s == null) continue;
      s.hours[row.hour] = (s.hours[row.hour] ?? 0) + row.chapters;
    }
    Map<String, int> seriesOf(List<BoardEntry>? board) {
      final result = <String, int>{};
      for (final e in board ?? const <BoardEntry>[]) {
        result[e.userId] = math.max(result[e.userId] ?? 0, e.series);
      }
      return result;
    }

    final before = seriesOf(weekBefore);
    final through = seriesOf(weekThrough);
    for (final member in members) {
      stats[member]?.newSeries = (through[member] ?? 0) > (before[member] ?? 0);
    }
    _othersBest(stats, members);
    return stats;
  }
}

abstract final class ArenaChallenges {
  /// The winners of a finished challenge: the highest score above 0; ties share the win.
  static Set<String> winners(List<ChallengeScore> scores) {
    if (scores.isEmpty) return {};
    final top = scores.map((s) => s.score).reduce(math.max);
    if (top <= 0) return {};
    return {for (final s in scores) if (s.score == top) s.userId};
  }

  static int _byEnd(Challenge a, Challenge b) {
    final order = a.endsAt.compareTo(b.endsAt);
    return order != 0 ? order : a.id.compareTo(b.id);
  }

  /// Running now, the soonest to end first.
  static List<Challenge> active(List<Challenge> challenges, DateTime now) =>
      challenges.where((c) => c.status(now) == ChallengeStatus.active).toList()..sort(_byEnd);

  /// The next one to start.
  static Challenge? upcoming(List<Challenge> challenges, DateTime now) {
    final list = challenges.where((c) => c.status(now) == ChallengeStatus.upcoming).toList()
      ..sort((a, b) {
        final order = a.startsAt.compareTo(b.startsAt);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    return list.firstOrNull;
  }

  /// Finished, most recent first.
  static List<Challenge> ended(List<Challenge> challenges, DateTime now) =>
      challenges.where((c) => c.status(now) == ChallengeStatus.ended).toList()..sort((a, b) => _byEnd(b, a));

  /// Every player's trophies: the finished challenges they won, most recent first.
  static Map<String, List<Challenge>> trophies(List<Challenge> challenges, Map<int, List<ChallengeScore>> results, DateTime now) {
    final trophies = <String, List<Challenge>>{};
    for (final challenge in ended(challenges, now)) {
      for (final winner in winners(results[challenge.id] ?? const [])) {
        (trophies[winner] ??= []).add(challenge);
      }
    }
    return trophies;
  }

  /// The longest run of finished challenges won back to back by [player], counting only those ending after joining.
  static int longestWinRun(String player, List<Challenge> challenges, Map<int, List<ChallengeScore>> results, DateTime? joined, DateTime now) {
    final finished = ended(challenges, now).reversed.where((c) => joined == null || c.endsAt.isAfter(joined));
    var best = 0;
    var run = 0;
    for (final challenge in finished) {
      if (winners(results[challenge.id] ?? const []).contains(player)) {
        run++;
        best = math.max(best, run);
      } else {
        run = 0;
      }
    }
    return best;
  }

  /// "2d 4h", "3h 12m", "45m", "<1m".
  static String countdown(L10n l10n, Duration left) {
    final total = math.max(left.inSeconds, 0);
    final days = total ~/ 86400;
    final hours = total % 86400 ~/ 3600;
    final minutes = total % 3600 ~/ 60;
    if (days > 0) return '${l10n.socialDurationDays(days)} ${l10n.socialDurationHours(hours)}';
    if (hours > 0) return '${l10n.socialDurationHours(hours)} ${l10n.socialDurationMinutes(minutes)}';
    return minutes > 0 ? l10n.socialDurationMinutes(minutes) : l10n.socialDurationUnderAMinute;
  }
}

/// You against your rival.
class Rivalry {
  const Rivalry({
    required this.me,
    required this.rival,
    required this.mine,
    required this.theirs,
    required this.share,
    required this.won,
    required this.lost,
    required this.tied,
    required this.leadChanges,
    this.streakHolder,
    required this.streakDays,
  });

  final String me;
  final String rival;
  final LeagueScore mine;
  final LeagueScore theirs;

  /// Your share of today's chapters, 0…1 (0.5 when both are at 0).
  final double share;
  final int won;
  final int lost;
  final int tied;
  final int leadChanges;
  final String? streakHolder;
  final int streakDays;

  /// Positive when you're ahead today (chapters).
  int get gap => mine.chapters - theirs.chapters;

  String? get leader {
    if (mine.beats(theirs)) return me;
    return theirs.beats(mine) ? rival : null;
  }
}

/// Days won, lost and tied against a rival.
class DayRecord {
  DayRecord({this.won = 0, this.lost = 0, this.tied = 0});
  int won;
  int lost;
  int tied;
}

abstract final class ArenaRivalry {
  /// The player right above you in [ranking] (best first), or right below when you're 1st.
  static String? rival(String me, List<String> ranking) {
    final index = ranking.indexOf(me);
    if (index < 0) return ranking.where((id) => id != me).firstOrNull;
    if (index > 0) return ranking[index - 1];
    return ranking.length > 1 ? ranking[1] : null;
  }

  static double share(int mine, int theirs) {
    final total = math.max(mine, 0) + math.max(theirs, 0);
    return total == 0 ? 0.5 : math.max(mine, 0) / total;
  }

  static Map<String, LeagueScore> _scores(String player, List<DailyRow> daily) {
    final result = <String, LeagueScore>{};
    for (final row in daily) {
      if (row.userId != player) continue;
      result[row.day] = (result[row.day] ?? const LeagueScore()) + LeagueScore(chapters: row.chapters, seconds: row.seconds);
    }
    return result;
  }

  /// Days won, lost and tied over [days]; days neither player read are skipped.
  static DayRecord record(String me, String rival, List<DailyRow> daily, List<String> days) {
    final mine = _scores(me, daily);
    final theirs = _scores(rival, daily);
    final result = DayRecord();
    for (final day in days) {
      final left = mine[day] ?? const LeagueScore();
      final right = theirs[day] ?? const LeagueScore();
      if (left == const LeagueScore() && right == const LeagueScore()) continue;
      if (left.beats(right)) {
        result.won++;
      } else if (right.beats(left)) {
        result.lost++;
      } else {
        result.tied++;
      }
    }
    return result;
  }

  /// How often the lead passed between the two over [days], comparing running totals; a tie keeps the leader.
  static int leadChanges(String me, String rival, List<DailyRow> daily, List<String> days) {
    final mine = _scores(me, daily);
    final theirs = _scores(rival, daily);
    var left = const LeagueScore();
    var right = const LeagueScore();
    String? leader;
    var changes = 0;
    for (final day in days) {
      left = left + (mine[day] ?? const LeagueScore());
      right = right + (theirs[day] ?? const LeagueScore());
      final now = left.beats(right) ? me : (right.beats(left) ? rival : null);
      if (now != null && now != leader) {
        if (leader != null) changes++;
        leader = now;
      }
    }
    return changes;
  }

  /// Who won the latest of [days] and how many days in a row; a tie ends the run.
  static ({String? holder, int days}) winStreak(String me, String rival, List<DailyRow> daily, List<String> days) {
    final mine = _scores(me, daily);
    final theirs = _scores(rival, daily);
    String? holder;
    var count = 0;
    for (final day in days.reversed) {
      final left = mine[day] ?? const LeagueScore();
      final right = theirs[day] ?? const LeagueScore();
      final winner = left.beats(right) ? me : (right.beats(left) ? rival : null);
      if (winner == null || (holder != null && winner != holder)) break;
      holder = winner;
      count++;
    }
    return (holder: holder, days: count);
  }
}

/// Lifetime badges.
enum ArenaAchievement {
  firstChapter('book.fill', 0x34C759, 1),
  bookworm('books.vertical.fill', 0x30B0C7, 100),
  libraryCard('creditcard.fill', 0x5E5CE6, 500),
  archivist('archivebox.fill', 0xA2845E, 1000),
  weekWarrior('flame.fill', 0xFF9F0A, 7),
  unstoppable('bolt.heart.fill', 0xFF375F, 30),
  nightOwl('moon.stars.fill', 0x5856D6, 50),
  earlyBird('sunrise.fill', 0xFFB340, 50),
  genreHopper('theatermasks.fill', 0xBF5AF2, 10),
  collector('square.stack.3d.up.fill', 0x0A84FF, 25),
  marathoner('figure.run', 0x32D74B, 10),
  champion('trophy.fill', 0xF5C542, 1),
  dynasty('crown.fill', 0xFFD60A, 3),
  perfectionist('star.circle.fill', 0xFF6482, 7),
  tasteMaker('gift.fill', 0x64D2FF, 3);

  const ArenaAchievement(this.symbol, this.hex, this.target);
  final String symbol;
  final int hex;
  final int target;

  String label(L10n l10n) => switch (this) {
        firstChapter => l10n.socialAchievementFirstChapter,
        bookworm => l10n.socialAchievementBookworm,
        libraryCard => l10n.socialAchievementLibraryCard,
        archivist => l10n.socialAchievementArchivist,
        weekWarrior => l10n.socialAchievementWeekWarrior,
        unstoppable => l10n.socialAchievementUnstoppable,
        nightOwl => l10n.socialAchievementNightOwl,
        earlyBird => l10n.socialAchievementEarlyBird,
        genreHopper => l10n.socialAchievementGenreHopper,
        collector => l10n.socialAchievementCollector,
        marathoner => l10n.socialAchievementMarathoner,
        champion => l10n.socialAchievementChampion,
        dynasty => l10n.socialAchievementDynasty,
        perfectionist => l10n.socialAchievementPerfectionist,
        tasteMaker => l10n.socialAchievementTasteMaker,
      };

  String rule(L10n l10n) => switch (this) {
        firstChapter => l10n.socialAchievementFirstChapterRule,
        bookworm => l10n.socialAchievementBookwormRule,
        libraryCard => l10n.socialAchievementLibraryCardRule,
        archivist => l10n.socialAchievementArchivistRule,
        weekWarrior => l10n.socialAchievementWeekWarriorRule,
        unstoppable => l10n.socialAchievementUnstoppableRule,
        nightOwl => l10n.socialAchievementNightOwlRule,
        earlyBird => l10n.socialAchievementEarlyBirdRule,
        genreHopper => l10n.socialAchievementGenreHopperRule,
        collector => l10n.socialAchievementCollectorRule,
        marathoner => l10n.socialAchievementMarathonerRule,
        champion => l10n.socialAchievementChampionRule,
        dynasty => l10n.socialAchievementDynastyRule,
        perfectionist => l10n.socialAchievementPerfectionistRule,
        tasteMaker => l10n.socialAchievementTasteMakerRule,
      };
}

/// The lifetime numbers achievements look at.
class AchievementStats {
  const AchievementStats({
    this.chapters = 0,
    this.seconds = 0,
    this.longestStreak = 0,
    this.nightChapters = 0,
    this.earlyChapters = 0,
    this.genres = 0,
    this.series = 0,
    this.challengeWins = 0,
    this.longestWinRun = 0,
    this.perfectDays = 0,
    this.suggestionsAccepted = 0,
  });

  final int chapters;
  final int seconds;
  final int longestStreak;
  final int nightChapters;
  final int earlyChapters;
  final int genres;
  final int series;
  final int challengeWins;
  final int longestWinRun;
  final int perfectDays;
  final int suggestionsAccepted;

  int value(ArenaAchievement a) => switch (a) {
        ArenaAchievement.firstChapter || ArenaAchievement.bookworm || ArenaAchievement.libraryCard || ArenaAchievement.archivist => chapters,
        ArenaAchievement.weekWarrior || ArenaAchievement.unstoppable => longestStreak,
        ArenaAchievement.nightOwl => nightChapters,
        ArenaAchievement.earlyBird => earlyChapters,
        ArenaAchievement.genreHopper => genres,
        ArenaAchievement.collector => series,
        ArenaAchievement.marathoner => seconds ~/ 3600,
        ArenaAchievement.champion => challengeWins,
        ArenaAchievement.dynasty => longestWinRun,
        ArenaAchievement.perfectionist => perfectDays,
        ArenaAchievement.tasteMaker => suggestionsAccepted,
      };

  List<AchievementProgress> get all => [for (final a in ArenaAchievement.values) AchievementProgress(a, value(a))];
}

class AchievementProgress {
  const AchievementProgress(this.achievement, this.value);

  final ArenaAchievement achievement;
  final int value;

  bool get unlocked => value >= achievement.target;
  double get fraction => math.min(value / achievement.target, 1);
}

/// Weekly bets: who may bet when, and what a bet is worth once its challenge ends.
abstract final class ArenaBets {
  static const minStake = 10;
  static const maxStake = 100;
  static const stakeStep = 10;
  static const defaultStake = 50;
  static const maxWeekLength = Duration(days: 7);

  static List<int> get stakes => [for (var s = minStake; s <= maxStake; s += stakeStep) s];

  static bool isWeekly(Challenge c) => c.endsAt.difference(c.startsAt) <= maxWeekLength;

  /// Betting closes at the challenge's halfway point.
  static DateTime closesAt(Challenge c) => c.startsAt.add(c.endsAt.difference(c.startsAt) ~/ 2);

  static bool isOpen(Challenge c, DateTime now) => isWeekly(c) && !now.isBefore(c.startsAt) && now.isBefore(closesAt(c));

  /// +stake for a winner, −stake otherwise; null while the challenge is still running.
  static int? result(Bet bet, Challenge challenge, List<ChallengeScore> scores, DateTime now) {
    if (challenge.status(now) != ChallengeStatus.ended) return null;
    return ArenaChallenges.winners(scores).contains(bet.userId) ? bet.stake : -bet.stake;
  }

  /// A player's settled bets, the most recently ended challenge first.
  static List<SettledBet> settled(String player, List<Bet> bets, List<Challenge> challenges, Map<int, List<ChallengeScore>> results, DateTime now) {
    final byId = <int, Challenge>{};
    for (final c in challenges) {
      byId.putIfAbsent(c.id, () => c);
    }
    final list = <SettledBet>[];
    for (final bet in bets) {
      if (bet.userId != player) continue;
      final challenge = byId[bet.challengeId];
      if (challenge == null) continue;
      final xp = result(bet, challenge, results[bet.challengeId] ?? const [], now);
      if (xp != null) list.add(SettledBet(bet, challenge, xp));
    }
    list.sort((a, b) {
      final order = b.challenge.endsAt.compareTo(a.challenge.endsAt);
      return order != 0 ? order : b.challenge.id.compareTo(a.challenge.id);
    });
    return list;
  }

  /// Σ settled bets per player, optionally only challenges ending in [season].
  static Map<String, int> xp(List<Bet> bets, List<Challenge> challenges, Map<int, List<ChallengeScore>> results, DateTime now, {ArenaSeason? season}) {
    final totals = <String, int>{};
    for (final player in bets.map((b) => b.userId).toSet()) {
      final settledBets = settled(player, bets, challenges, results, now).where((s) => season == null || season.owns(s.challenge.endsAt));
      if (settledBets.isNotEmpty) totals[player] = settledBets.fold(0, (sum, s) => sum + s.xp);
    }
    return totals;
  }

  static String line(L10n l10n, Bet bet, Challenge challenge, String me, String name) =>
      bet.userId == me ? l10n.socialBetMine(bet.stake, challenge.title) : l10n.socialBetOther(name, bet.stake);

  static String resultLine(L10n l10n, int xp) => xp >= 0 ? l10n.socialBetWon(xp) : l10n.socialBetLost(-xp);
}

class SettledBet {
  const SettledBet(this.bet, this.challenge, this.xp);
  final Bet bet;
  final Challenge challenge;
  final int xp;
}

/// You and another player in the same series.
class SeriesRace {
  const SeriesRace({
    required this.seriesKey,
    required this.title,
    this.coverUrl,
    required this.rival,
    required this.mine,
    required this.theirs,
    required this.myLastRead,
    required this.theirLastRead,
  });

  final String seriesKey;
  final String title;
  final String? coverUrl;
  final String rival;
  final double mine;
  final double theirs;
  final DateTime myLastRead;
  final DateTime theirLastRead;

  String get id => '$seriesKey|$rival';
  double get gap => (mine - theirs).abs();
  bool get youLead => mine > theirs;
  bool get tied => mine == theirs;
  DateTime get lastActivity => myLastRead.isAfter(theirLastRead) ? myLastRead : theirLastRead;

  String headline(L10n l10n, String rivalName) {
    if (tied) return l10n.socialRaceTied(title, ArenaFormat.number(mine));
    final g = ArenaFormat.chapters(l10n, gap);
    return youLead ? l10n.socialRaceYouAhead(g, title) : l10n.socialRaceRivalAhead(rivalName, g, title);
  }

  String badge(L10n l10n, String rivalName) =>
      tied ? l10n.socialRaceBadgeTied : l10n.socialRaceBadgeAhead(youLead ? l10n.socialYou : rivalName, ArenaFormat.number(gap));
}

abstract final class ArenaRaces {
  static const shown = 5;

  /// Races between [me] and each other player, most recent activity first.
  static List<SeriesRace> build(List<RaceRow> rows, String me) {
    final bySeries = <String, List<RaceRow>>{};
    for (final row in rows) {
      (bySeries[row.seriesKey] ??= []).add(row);
    }
    final races = <SeriesRace>[];
    for (final MapEntry(key: key, value: series) in bySeries.entries) {
      final mine = series.where((r) => r.userId == me).firstOrNull;
      final myNumber = mine?.chapterNumber;
      if (mine == null || myNumber == null || myNumber < 0) continue;
      for (final other in series) {
        final number = other.chapterNumber;
        if (other.userId == me || number == null || number < 0) continue;
        races.add(SeriesRace(
          seriesKey: key,
          title: mine.seriesTitle,
          coverUrl: mine.coverUrl ?? other.coverUrl,
          rival: other.userId,
          mine: myNumber,
          theirs: number,
          myLastRead: mine.lastReadAt,
          theirLastRead: other.lastReadAt,
        ));
      }
    }
    races.sort((a, b) {
      final order = b.lastActivity.compareTo(a.lastActivity);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    return races;
  }
}
