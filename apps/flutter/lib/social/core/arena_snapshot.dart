/// The Arena worked out once per load: players, levels, tiers, rivalry, challenges, quests, recaps, Genre Wars and
/// player stats (iOS `ArenaSnapshot.swift`, `ArenaPlayerStats.swift`, `ArenaRecap.swift`, `LeagueSnapshot.swift`).
/// Text comes from [L10n], passed in.
library;

import 'dart:math' as math;

import '../../l10n/app_localizations.dart';
import 'arena_rules.dart';
import 'friends_json.dart';
import 'friends_models.dart';
import 'league_math.dart';
import 'league_zone.dart';

/// Everything one Arena load fetched.
class ArenaInputs {
  ArenaInputs({
    required this.league,
    required this.me,
    required this.now,
    this.members = const [],
    this.challenges = const [],
    this.challengeResults = const {},
    this.today = const [],
    this.week = const [],
    this.weekBeforeToday,
    this.month = const [],
    this.allTime = const [],
    this.daily = const [],
    this.todayHours = const [],
    this.monthHours = const [],
    this.allHours = const [],
    this.feed = const [],
    this.pastSeasons = const {},
    this.questLedger = const {},
    this.ownToday = const [],
    this.bets = const [],
    this.races = const [],
    this.recapBoards = const {},
  });

  final FriendsLeague league;
  final String me;
  final DateTime now;
  List<MemberRow> members;
  List<Challenge> challenges;
  Map<int, List<ChallengeScore>> challengeResults;
  List<BoardEntry> today;
  List<BoardEntry> week;
  List<BoardEntry>? weekBeforeToday;
  List<BoardEntry> month;
  List<BoardEntry> allTime;
  List<DailyRow> daily;
  List<HourRow> todayHours;
  List<HourRow> monthHours;
  List<HourRow> allHours;
  List<FeedRow> feed;

  /// Finished seasons' XP per player.
  Map<int, Map<String, int>> pastSeasons;

  /// Finished days' completed quests: day → player → pool indices.
  Map<String, Map<String, List<int>>> questLedger;

  /// Quests this device already saw completed today.
  List<int> ownToday;
  List<Bet> bets;
  List<RaceRow> races;
  Map<int, RecapBoards> recapBoards;

  LeagueZone get zone => league.zone;
}

/// One player as the Arena shows them.
class ArenaPlayer {
  const ArenaPlayer({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.title,
    this.joinedAt,
    required this.level,
    required this.seasonXP,
    required this.today,
    required this.streak,
    required this.trophies,
    required this.questsDone,
    required this.perfectDays,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final String? title;
  final DateTime? joinedAt;
  final ArenaLevel level;
  final int seasonXP;
  final LeagueScore today;
  final int streak;

  /// Challenges won, most recent first.
  final List<Challenge> trophies;
  final int questsDone;
  final int perfectDays;

  ArenaTier get tier => ArenaTier.forXP(seasonXP);
}

/// A challenge with everyone's score, best first.
class ChallengeStanding {
  const ChallengeStanding({required this.challenge, required this.scores, required this.leaders});

  final Challenge challenge;
  final List<ChallengeScore> scores;

  /// Winners when finished, leaders while running.
  final Set<String> leaders;
}

/// A finished season for one player.
class PastSeason {
  const PastSeason({required this.season, required this.xp, required this.place});

  final ArenaSeason season;
  final int xp;
  final int place;

  ArenaTier get tier => ArenaTier.forXP(xp);
}

/// Everything a player's profile shows.
class PlayerStats {
  const PlayerStats({
    this.chapters = 0,
    this.series = 0,
    this.allSeconds = 0,
    this.seasonSeconds = 0,
    this.weekSeconds = 0,
    this.currentStreak = 0,
    this.longestStreak = 0,
    this.bestDay = 0,
    this.hours = const [],
    this.genres = const [],
    this.topSeries = const [],
  });

  final int chapters;
  final int series;
  final int allSeconds;
  final int seasonSeconds;
  final int weekSeconds;
  final int currentStreak;
  final int longestStreak;
  final int bestDay;

  /// Chapters per hour of the day, 24 values.
  final List<int> hours;
  final List<GenreCount> genres;
  final List<TopSeries> topSeries;

  double? get minutesPerChapter => chapters > 0 && allSeconds > 0 ? allSeconds / 60 / chapters : null;

  int? get favouriteHour {
    if (hours.isEmpty) return null;
    final top = hours.reduce(math.max);
    return top > 0 ? hours.indexOf(top) : null;
  }
}

class GenreCount {
  const GenreCount(this.genre, this.chapters);
  final String genre;
  final int chapters;
}

class PlayerCount {
  const PlayerCount(this.player, this.chapters);
  final String player;
  final int chapters;
}

/// A genre's state: owned by one player, contested on a tie for the most, unclaimed when nobody read it.
sealed class TerritoryStatus {
  const TerritoryStatus();
}

class Owned extends TerritoryStatus {
  const Owned(this.owner);
  final String owner;

  @override
  bool operator ==(Object other) => other is Owned && other.owner == owner;

  @override
  int get hashCode => owner.hashCode;
}

class Contested extends TerritoryStatus {
  const Contested();

  @override
  bool operator ==(Object other) => other is Contested;

  @override
  int get hashCode => 1;
}

class Unclaimed extends TerritoryStatus {
  const Unclaimed();

  @override
  bool operator ==(Object other) => other is Unclaimed;

  @override
  int get hashCode => 2;
}

class GenreTerritory {
  const GenreTerritory({required this.genre, required this.counts, this.live = false});

  final String genre;

  /// Every player's chapters in it, most first.
  final List<PlayerCount> counts;

  /// A genre challenge is running for it.
  final bool live;

  int get total => counts.fold(0, (sum, c) => sum + c.chapters);

  TerritoryStatus get status {
    final top = counts.firstOrNull?.chapters ?? 0;
    if (top <= 0) return const Unclaimed();
    return counts.where((c) => c.chapters == top).length == 1 ? Owned(counts.first.player) : const Contested();
  }

  String? get owner => switch (status) { Owned(:final owner) => owner, _ => null };
}

class SharedGenre {
  const SharedGenre(this.genre, this.mine, this.theirs);
  final String genre;
  final int mine;
  final int theirs;
}

abstract final class GenreWars {
  static const maxTerritories = 12;

  static List<GenreTerritory> territories(List<BoardEntry> board, List<String> genres,
      {Set<String> live = const {}, int limit = maxTerritories}) {
    final ordered = [
      ...genres.where((g) => live.contains(g.toLowerCase())),
      ...genres.where((g) => !live.contains(g.toLowerCase())),
    ];
    return [
      for (final genre in ordered.take(limit))
        GenreTerritory(
          genre: genre,
          counts: [for (final e in board) PlayerCount(e.userId, e.genres[genre] ?? 0)]
            ..sort((a, b) => a.chapters != b.chapters ? b.chapters.compareTo(a.chapters) : a.player.compareTo(b.player)),
          live: live.contains(genre.toLowerCase()),
        ),
    ];
  }

  static List<GenreCount> genresOf(String player, List<BoardEntry> board, {int limit = 12}) {
    final genres = board.where((e) => e.userId == player).firstOrNull?.genres ?? const {};
    final list = genres.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => a.value != b.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return [for (final e in list.take(limit)) GenreCount(e.key, e.value)];
  }

  static Map<String, int> owned(List<GenreTerritory> territories) {
    final result = <String, int>{};
    for (final t in territories) {
      final owner = t.owner;
      if (owner != null) result[owner] = (result[owner] ?? 0) + 1;
    }
    return result;
  }

  static List<SharedGenre> shared(String me, String rival, List<BoardEntry> board, {int limit = 6}) {
    final mine = board.where((e) => e.userId == me).firstOrNull?.genres ?? const {};
    final theirs = board.where((e) => e.userId == rival).firstOrNull?.genres ?? const {};
    final list = [
      for (final g in mine.keys)
        if ((mine[g] ?? 0) > 0 && (theirs[g] ?? 0) > 0) SharedGenre(g, mine[g]!, theirs[g]!),
    ]..sort((a, b) {
        final left = a.mine + a.theirs;
        final right = b.mine + b.theirs;
        return left != right ? right.compareTo(left) : a.genre.compareTo(b.genre);
      });
    return list.take(limit).toList();
  }
}

/// A finished week's boards, fetched once: the week itself and the 7 days before it.
class RecapBoards {
  const RecapBoards({required this.week, required this.before});

  final List<BoardEntry> week;
  final List<BoardEntry> before;

  Json toJson() => {
        'week': [for (final e in week) e.toJson()],
        'before': [for (final e in before) e.toJson()],
      };

  static RecapBoards? fromJson(Object? value) {
    final json = J.object(value);
    if (json == null) return null;
    return RecapBoards(week: J.rows(json['week'], BoardEntry.fromJson), before: J.rows(json['before'], BoardEntry.fromJson));
  }
}

class RecapPlayer {
  const RecapPlayer({
    required this.id,
    required this.name,
    this.avatarUrl,
    required this.chapters,
    required this.minutes,
    required this.xp,
    this.bestDay,
    this.topSeries,
    this.bet,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final int chapters;
  final int minutes;
  final int xp;
  final ({String day, int chapters})? bestDay;
  final TopSeries? topSeries;
  final int? bet;
}

class RecapGenreChange {
  const RecapGenreChange(this.genre, this.before, this.after);
  final String genre;
  final TerritoryStatus before;
  final TerritoryStatus after;
}

/// "Week 46 recap".
class WeekRecap {
  const WeekRecap({
    required this.challenge,
    required this.week,
    required this.me,
    required this.players,
    this.winner,
    required this.scores,
    required this.challengeWinners,
    required this.genreChanges,
    required this.leadChanges,
    required this.firstDay,
    required this.lastDay,
  });

  final Challenge challenge;
  final int week;
  final String me;
  final List<RecapPlayer> players;
  final String? winner;
  final List<ChallengeScore> scores;
  final Set<String> challengeWinners;
  final List<RecapGenreChange> genreChanges;
  final int leadChanges;

  /// The week's first and last day in the Arena's time zone.
  final LocalDate firstDay;
  final LocalDate lastDay;

  int get id => challenge.id;
  String title(L10n l10n) => l10n.socialRecapTitle(week);

  /// "9–15 Nov" / "30 Nov – 6 Dec".
  String dateRange(L10n l10n) => firstDay.month == lastDay.month
      ? l10n.socialRecapRangeSameMonth(firstDay.day, lastDay.day, 'm${lastDay.month}')
      : l10n.socialRecapRange(firstDay.day, 'm${firstDay.month}', lastDay.day, 'm${lastDay.month}');

  RecapPlayer? player(String id) => players.where((p) => p.id == id).firstOrNull;

  String name(L10n l10n, String id) => id == me ? l10n.socialYou : player(id)?.name ?? l10n.socialSomeone;

  String headline(L10n l10n) => winner == null ? l10n.socialRecapTiedWeek : l10n.socialRecapWonWeek(name(l10n, winner!));

  String text(L10n l10n, RecapGenreChange change) => switch (change.after) {
        Owned(:final owner) =>
          owner == me ? l10n.socialRecapGenreYouTook(change.genre) : l10n.socialRecapGenreTook(change.genre, name(l10n, owner)),
        Contested() => l10n.socialRecapGenreContested(change.genre),
        Unclaimed() => l10n.socialRecapGenreUnclaimed(change.genre),
      };

  /// "Tue · 14 chapters".
  static String bestDayText(L10n l10n, ({String day, int chapters}) best) {
    final date = LocalDate.parse(best.day);
    final weekday = date == null ? best.day : l10n.socialWeekdayShort('d${date.weekday}');
    return '$weekday · ${LeagueFormat.chapters(l10n, best.chapters)}';
  }
}

class RecapContext {
  const RecapContext({
    required this.me,
    this.rival,
    required this.zone,
    required this.now,
    required this.daily,
    required this.results,
    required this.bets,
    this.names = const {},
    this.avatars = const {},
  });

  final String me;
  final String? rival;
  final LeagueZone zone;
  final DateTime now;
  final List<DailyRow> daily;
  final Map<int, List<ChallengeScore>> results;
  final List<Bet> bets;
  final Map<String, String> names;
  final Map<String, String> avatars;
}

abstract final class ArenaRecaps {
  static const maxGenreChanges = 5;
  static const freshFor = Duration(days: 7);

  /// Finished weeks (ended challenges of ≤ 7 days), most recent first.
  static List<Challenge> weeks(List<Challenge> challenges, DateTime now) =>
      ArenaChallenges.ended(challenges, now).where(ArenaBets.isWeekly).toList();

  /// ISO-8601 week number of [date] in [zone].
  static int weekNumber(DateTime date, LeagueZone zone) {
    final local = zone.date(date);
    final thursday = local.addDays(4 - local.weekday);
    final firstDay = LocalDate(thursday.year, 1, 1);
    return thursday.daysSince(firstDay) ~/ 7 + 1;
  }

  /// The challenge's first and last day in [zone].
  static ({LocalDate first, LocalDate last}) weekDays(Challenge challenge, LeagueZone zone) =>
      (first: zone.date(challenge.startsAt), last: zone.date(challenge.endsAt.subtract(const Duration(seconds: 1))));

  static int _byScore(ChallengeScore a, ChallengeScore b) =>
      a.score != b.score ? b.score.compareTo(a.score) : a.userId.compareTo(b.userId);

  static WeekRecap make(Challenge challenge, RecapBoards boards, RecapContext context) {
    final zone = context.zone;
    final end = challenge.endsAt.isAfter(challenge.startsAt) ? challenge.endsAt : challenge.startsAt;
    final window = TimeRange(challenge.startsAt, end);
    final days = LeagueCalendar.dayKeys(window, window.end, zone).toSet();
    final scores = [...context.results[challenge.id] ?? const <ChallengeScore>[]]..sort(_byScore);
    final entries = <String, BoardEntry>{};
    for (final e in boards.week) {
      entries.putIfAbsent(e.userId, () => e);
    }
    LeagueScore score(RecapPlayer p) => LeagueScore(chapters: p.chapters, seconds: entries[p.id]?.seconds ?? 0);
    final winners = ArenaChallenges.winners(scores);
    final ids = {...boards.week.map((e) => e.userId), ...scores.map((s) => s.userId)}.toList()..sort();
    final players = [
      for (final id in ids) _player(id, challenge, entries[id], scores, winners, days, context),
    ]..sort((a, b) {
        final left = score(a);
        final right = score(b);
        if (left.beats(right)) return -1;
        if (right.beats(left)) return 1;
        return compareNames(a.name, b.name);
      });
    String? winner;
    final first = players.firstOrNull;
    if (first != null &&
        (players.length < 2 || score(first).beats(score(players[1]))) &&
        (first.chapters > 0 || (entries[first.id]?.seconds ?? 0) > 0)) {
      winner = first.id;
    }
    final rival = context.rival;
    return WeekRecap(
      challenge: challenge,
      week: weekNumber(challenge.startsAt, zone),
      me: context.me,
      players: players,
      winner: winner,
      scores: scores,
      challengeWinners: winners,
      genreChanges: genreChanges(boards.before, boards.week),
      leadChanges: rival == null ? 0 : ArenaRivalry.leadChanges(context.me, rival, context.daily, days.toList()..sort()),
      firstDay: weekDays(challenge, zone).first,
      lastDay: weekDays(challenge, zone).last,
    );
  }

  static RecapPlayer _player(String id, Challenge challenge, BoardEntry? entry, List<ChallengeScore> scores, Set<String> winners,
      Set<String> days, RecapContext context) {
    final rows = context.daily.where((r) => r.userId == id && days.contains(r.day)).toList();
    final bet = context.bets.where((b) => b.userId == id && b.challengeId == challenge.id).firstOrNull;
    final betXP = bet == null ? null : ArenaBets.result(bet, challenge, scores, context.now);
    DailyRow? best;
    for (final row in rows.where((r) => r.chapters > 0)) {
      if (best == null || row.chapters > best.chapters || (row.chapters == best.chapters && row.day.compareTo(best.day) < 0)) {
        best = row;
      }
    }
    return RecapPlayer(
      id: id,
      name: entry?.displayName ?? context.names[id] ?? 'Player',
      avatarUrl: entry?.avatarUrl ?? context.avatars[id],
      chapters: entry?.chapters ?? 0,
      minutes: (entry?.seconds ?? 0) ~/ 60,
      xp: ArenaXP.readsOfDays(rows) + (winners.contains(id) ? ArenaXP.perChallengeWin : 0) + (betXP ?? 0),
      bestDay: best == null ? null : (day: best.day, chapters: best.chapters),
      topSeries: entry?.topSeries.firstOrNull,
      bet: betXP,
    );
  }

  /// Genres whose owner state differs between the two boards, by name, at most 5.
  static List<RecapGenreChange> genreChanges(List<BoardEntry> before, List<BoardEntry> after) {
    final genres = {
      for (final e in [...before, ...after])
        for (final g in e.genres.entries)
          if (g.value > 0) g.key,
    }.toList();
    final old = {for (final t in GenreWars.territories(before, genres, limit: genres.length)) t.genre: t.status};
    final changes = [
      for (final t in GenreWars.territories(after, genres, limit: genres.length))
        if ((old[t.genre] ?? const Unclaimed()) != t.status) RecapGenreChange(t.genre, old[t.genre] ?? const Unclaimed(), t.status),
    ]..sort((a, b) => compareNames(a.genre, b.genre));
    return changes.take(maxGenreChanges).toList();
  }
}

/// Cumulative XP at the end of a day.
class XPPoint {
  const XPPoint(this.day, this.xp);
  final DateTime day;
  final int xp;
}

/// The Arena worked out once per load.
class ArenaSnapshot {
  ArenaSnapshot._({
    required this.inputs,
    required this.season,
    required this.todayKey,
    required this.players,
    required this.ranking,
    required this.todayPlaces,
    this.rivalry,
    required this.active,
    this.upcoming,
    required this.past,
    required this.quests,
    required this.achievements,
    required this.pastSeasons,
    required this.recaps,
    required this.races,
  });

  final ArenaInputs inputs;
  final ArenaSeason season;
  final String todayKey;
  final Map<String, ArenaPlayer> players;

  /// Best first: season XP, then name.
  final List<String> ranking;
  final Map<String, int> todayPlaces;
  final Rivalry? rivalry;
  final List<ChallengeStanding> active;
  final Challenge? upcoming;
  final List<ChallengeStanding> past;
  final List<QuestProgress> quests;
  final List<AchievementProgress> achievements;
  final List<PastSeason> pastSeasons;
  final List<WeekRecap> recaps;
  final List<SeriesRace> races;

  String get me => inputs.me;
  DateTime get now => inputs.now;
  FriendsLeague get league => inputs.league;
  LeagueZone get zone => league.zone;

  ArenaPlayer? player(String id) => players[id];
  ArenaPlayer? get mine => players[me];
  ArenaPlayer? get rival => rivalry == null ? null : players[rivalry!.rival];

  /// Today's place, for the toolbar badge.
  int? get todayPlace => players.length > 1 ? todayPlaces[me] : null;

  bool get perfectToday => quests.isNotEmpty && quests.every((q) => q.done);

  /// The latest recap while it is fresh.
  WeekRecap? get freshRecap {
    final first = recaps.firstOrNull;
    if (first == null) return null;
    return now.difference(first.challenge.endsAt) < ArenaRecaps.freshFor ? first : null;
  }

  WeekRecap? recap(int id) => recaps.where((r) => r.id == id).firstOrNull;

  /// "You lead by 2 today 🔥" and friends.
  String tugHeadline(L10n l10n) {
    final rivalry = this.rivalry;
    final rival = this.rival;
    if (rivalry == null || rival == null) return l10n.socialTugWaiting;
    final gap = rivalry.gap.abs();
    if (rivalry.leader == me) return rivalry.gap > 0 ? l10n.socialTugYouLeadBy(gap) : l10n.socialTugYouLeadOnTime;
    if (rivalry.leader != null) {
      return rivalry.gap < 0 ? l10n.socialTugRivalAheadBy(rival.name, gap) : l10n.socialTugRivalLeadsOnTime(rival.name);
    }
    return l10n.socialTugTied;
  }

  /// "Kai leads", "You lead", "Tied at the top", "No score yet".
  String leaderText(L10n l10n, ChallengeStanding standing, {bool finished = false}) {
    final leaders = standing.leaders.toList()..sort();
    switch (leaders.length) {
      case 0:
        return finished ? l10n.socialChallengeNobodyWon : l10n.socialChallengeNoScore;
      case 1:
        final id = leaders[0];
        if (id == me) return finished ? l10n.socialChallengeYouWon : l10n.socialChallengeYouLead;
        final name = players[id]?.name ?? l10n.socialSomeone;
        return finished ? l10n.socialChallengeWon(name) : l10n.socialChallengeLeads(name);
      default:
        return finished ? l10n.socialChallengeSharedWin : l10n.socialChallengeTiedTop;
    }
  }

  /// Running genre challenges, by lowercased genre.
  Map<String, Challenge> get activeGenres => {
        for (final s in active)
          if (s.challenge.metric == ChallengeMetric.genre && s.challenge.genre != null) s.challenge.genre!.toLowerCase(): s.challenge,
      };

  /// The Arena's genres, all time, most read first.
  List<String> get arenaGenres => LeagueTitles.topGenres(inputs.allTime, 40);

  PlayerStats stats(String id) {
    final all = inputs.allTime.where((e) => e.userId == id).firstOrNull;
    final days = inputs.daily.where((r) => r.userId == id && r.chapters > 0).toList();
    final hours = List.filled(24, 0);
    for (final row in inputs.allHours) {
      if (row.userId == id && row.hour >= 0 && row.hour < 24) hours[row.hour] += row.chapters;
    }
    return PlayerStats(
      chapters: all?.chapters ?? 0,
      series: all?.series ?? 0,
      allSeconds: all?.seconds ?? 0,
      seasonSeconds: inputs.month.where((e) => e.userId == id).firstOrNull?.seconds ?? 0,
      weekSeconds: inputs.week.where((e) => e.userId == id).firstOrNull?.seconds ?? 0,
      currentStreak: players[id]?.streak ?? 0,
      longestStreak: LeagueMath.longestStreak(days.map((r) => r.day).toSet()),
      bestDay: LeagueMath.bestDays(days)[id] ?? 0,
      hours: hours,
      genres: GenreWars.genresOf(id, inputs.allTime),
      topSeries: all?.topSeries ?? const [],
    );
  }

  List<AchievementProgress> achievementsOf(String id) =>
      id == me ? achievements : achievementStats(inputs, id, players[id]).all;

  List<PastSeason> pastSeasonsOf(String id) => id == me ? pastSeasons : pastSeasonsFor(inputs, id);

  /// The player's day record against everyone else, over finished days since both joined.
  List<({String rival, DayRecord record})> records(String id) {
    final todayStart = zone.startOfDay(now);
    return [
      for (final rival in ranking.where((r) => r != id))
        () {
          final since = _latest([players[id]?.joinedAt, players[rival]?.joinedAt, league.createdAt]) ?? todayStart;
          final days = LeagueCalendar.dayKeys(TimeRange(since.isBefore(todayStart) ? since : todayStart, todayStart), todayStart, zone);
          return (rival: rival, record: ArenaRivalry.record(id, rival, inputs.daily, days));
        }(),
    ];
  }

  /// A player's XP at the end of each day since they joined; the last point is their lifetime XP.
  List<XPPoint> xpTimeline(String id) {
    final player = players[id];
    if (player == null) return const [];
    final todayStart = zone.startOfDay(now);
    final rows = inputs.daily.where((r) => r.userId == id).toList();
    final candidates = [player.joinedAt, for (final r in rows) LeagueCalendar.date(r.day, zone)].whereType<DateTime>();
    final first = candidates.isEmpty ? todayStart : candidates.reduce((a, b) => a.isBefore(b) ? a : b);
    final keys = LeagueCalendar.dayKeys(
      TimeRange(first.isBefore(todayStart) ? first : todayStart, todayStart.add(const Duration(days: 2))),
      now,
      zone,
    );
    final reads = <String, int>{};
    for (final r in rows) {
      reads[r.day] = (reads[r.day] ?? 0) + ArenaXP.reads(r.chapters, r.seconds);
    }
    final quests = <String, int>{
      for (final e in inputs.questLedger.entries)
        if (e.key.compareTo(todayKey) < 0 && e.value[id] != null) e.key: e.value[id]!.length,
    };
    quests[todayKey] = math.max(player.questsDone - quests.values.fold(0, (a, b) => a + b), 0);
    final wins = <String, int>{};
    for (final c in player.trophies) {
      final key = LeagueCalendar.dayKey(c.endsAt, zone);
      wins[key] = (wins[key] ?? 0) + 1;
    }
    final bets = <String, int>{};
    for (final s in settledBets(id)) {
      final key = LeagueCalendar.dayKey(s.challenge.endsAt, zone);
      bets[key] = (bets[key] ?? 0) + s.xp;
    }
    var total = 0;
    return [
      for (final key in keys)
        if (LeagueCalendar.date(key, zone) case final DateTime day)
          () {
            total += (reads[key] ?? 0) +
                ArenaXP.perQuest * (quests[key] ?? 0) +
                ArenaXP.perChallengeWin * (wins[key] ?? 0) +
                (bets[key] ?? 0);
            return XPPoint(day, math.max(total, 0));
          }(),
    ];
  }

  List<SettledBet> settledBets(String id) => ArenaBets.settled(id, inputs.bets, inputs.challenges, inputs.challengeResults, now);

  // MARK: Building

  static DateTime? _latest(List<DateTime?> dates) {
    final list = dates.whereType<DateTime>();
    return list.isEmpty ? null : list.reduce((a, b) => a.isAfter(b) ? a : b);
  }

  static ArenaSnapshot make(ArenaInputs inputs) {
    final zone = inputs.zone;
    final now = inputs.now;
    final todayKey = LeagueCalendar.dayKey(now, zone);
    final season = ArenaSeason.containing(now, zone);
    final joined = <String, DateTime>{};
    for (final m in inputs.members) {
      final known = joined[m.userId];
      if (known == null || m.joinedAt.isBefore(known)) joined[m.userId] = m.joinedAt;
    }
    final ids = {
      ...inputs.allTime.map((e) => e.userId),
      ...inputs.members.map((m) => m.userId),
      ...inputs.today.map((e) => e.userId),
    }.toList()
      ..sort();

    final todaysQuests = ArenaQuests.on(todayKey);
    final todayStats = ArenaQuests.fullStats(
      members: ids,
      dayBoard: inputs.today,
      dayHours: inputs.todayHours,
      weekBefore: inputs.weekBeforeToday ?? const [],
      weekThrough: inputs.week,
    );
    final players = _players(inputs, ids, joined, todaysQuests, todayStats, season, todayKey);
    final ranking = rankingOf(ids, players);
    final rivalry = _rivalry(inputs, players, ranking, joined);

    ChallengeStanding standing(Challenge challenge) {
      final scores = [...inputs.challengeResults[challenge.id] ?? const <ChallengeScore>[]]..sort(ArenaRecaps._byScore);
      return ChallengeStanding(challenge: challenge, scores: scores, leaders: ArenaChallenges.winners(scores));
    }

    final recapContext = RecapContext(
      me: inputs.me,
      rival: rivalry?.rival,
      zone: zone,
      now: now,
      daily: inputs.daily,
      results: inputs.challengeResults,
      bets: inputs.bets,
      names: {for (final p in players.values) p.id: p.name},
      avatars: {for (final p in players.values) if (p.avatarUrl != null) p.id: p.avatarUrl!},
    );
    return ArenaSnapshot._(
      inputs: inputs,
      season: season,
      todayKey: todayKey,
      players: players,
      ranking: ranking,
      todayPlaces: LeagueMath.places({for (final p in players.values) p.id: p.today}),
      rivalry: rivalry,
      active: ArenaChallenges.active(inputs.challenges, now).map(standing).toList(),
      upcoming: ArenaChallenges.upcoming(inputs.challenges, now),
      past: ArenaChallenges.ended(inputs.challenges, now).map(standing).toList(),
      quests: todayProgress(inputs, inputs.me, todaysQuests, todayStats),
      achievements: achievementStats(inputs, inputs.me, players[inputs.me]).all,
      pastSeasons: pastSeasonsFor(inputs, inputs.me),
      recaps: [
        for (final c in ArenaRecaps.weeks(inputs.challenges, now))
          if (inputs.recapBoards[c.id] case final RecapBoards boards) ArenaRecaps.make(c, boards, recapContext),
      ],
      races: ArenaRaces.build(inputs.races, inputs.me),
    );
  }

  static Map<String, ArenaPlayer> _players(ArenaInputs inputs, List<String> ids, Map<String, DateTime> joined,
      List<ArenaQuest> todaysQuests, Map<String, QuestDayStats> todayStats, ArenaSeason season, String todayKey) {
    Map<String, BoardEntry> index(List<BoardEntry> list) {
      final map = <String, BoardEntry>{};
      for (final e in list) {
        map.putIfAbsent(e.userId, () => e);
      }
      return map;
    }

    final allTime = index(inputs.allTime);
    final month = index(inputs.month);
    final today = index(inputs.today);
    final zone = inputs.zone;
    final streaks = LeagueMath.streaks(ids, inputs.daily, inputs.now, zone);
    final trophies = ArenaChallenges.trophies(inputs.challenges, inputs.challengeResults, inputs.now);
    final betXP = ArenaBets.xp(inputs.bets, inputs.challenges, inputs.challengeResults, inputs.now);
    final seasonBetXP = ArenaBets.xp(inputs.bets, inputs.challenges, inputs.challengeResults, inputs.now, season: season);
    final players = <String, ArenaPlayer>{};
    for (final id in ids) {
      final entry = allTime[id] ?? today[id] ?? month[id];
      final questDays = <String, int>{
        for (final e in inputs.questLedger.entries)
          if (e.key.compareTo(todayKey) < 0 && (e.value[id]?.length ?? 0) > 0) e.key: e.value[id]!.length,
      };
      final doneToday = todayProgress(inputs, id, todaysQuests, todayStats).where((q) => q.done).length;
      final quests = questDays.values.fold(0, (a, b) => a + b) + doneToday;
      final perfect = questDays.values.where((c) => c >= ArenaQuests.perDay).length + (doneToday >= ArenaQuests.perDay ? 1 : 0);
      final wins = trophies[id] ?? const <Challenge>[];
      final days = inputs.daily.where((r) => r.userId == id).toList();
      final lifetime = ArenaXP.total(readsXP: ArenaXP.readsOfDays(days), challengeWins: wins.length, quests: quests) + (betXP[id] ?? 0);
      final seasonWins = wins.where((c) => season.owns(c.endsAt)).length;
      final seasonDays = LeagueMath.rows(days, season.interval, zone);
      final seasonXP = math.max(
        ArenaXP.readsOfDays(seasonDays) + ArenaXP.perChallengeWin * seasonWins + (seasonBetXP[id] ?? 0),
        0,
      );
      players[id] = ArenaPlayer(
        id: id,
        name: entry?.displayName ?? 'Player',
        avatarUrl: entry?.avatarUrl,
        title: entry?.title,
        joinedAt: joined[id],
        level: ArenaLevel(lifetime),
        seasonXP: seasonXP,
        today: LeagueScore(chapters: today[id]?.chapters ?? 0, seconds: today[id]?.seconds ?? 0),
        streak: streaks[id] ?? 0,
        trophies: wins,
        questsDone: quests,
        perfectDays: perfect,
      );
    }
    return players;
  }

  /// Season XP, then name (then ID, so the order is stable).
  static List<String> rankingOf(List<String> ids, Map<String, ArenaPlayer> players) => [...ids]..sort((lhs, rhs) {
        final left = players[lhs];
        final right = players[rhs];
        if (left?.seasonXP != right?.seasonXP) return (right?.seasonXP ?? 0).compareTo(left?.seasonXP ?? 0);
        final order = compareNames(left?.name ?? '', right?.name ?? '');
        return order != 0 ? order : lhs.compareTo(rhs);
      });

  /// A player's quests today; for you, unioned with what this device already saw completed.
  static List<QuestProgress> todayProgress(
      ArenaInputs inputs, String player, List<ArenaQuest> quests, Map<String, QuestDayStats> stats) {
    return [
      for (final quest in quests)
        () {
          final live = ArenaQuests.progress(quest, stats[player] ?? QuestDayStats());
          if (player != inputs.me || live.done || !inputs.ownToday.contains(quest.raw)) return live;
          return QuestProgress(quest, quest.target);
        }(),
    ];
  }

  static Rivalry? _rivalry(ArenaInputs inputs, Map<String, ArenaPlayer> players, List<String> ranking, Map<String, DateTime> joined) {
    final zone = inputs.zone;
    final me = inputs.me;
    final rival = ArenaRivalry.rival(me, ranking);
    final mine = players[me]?.today;
    final theirs = rival == null ? null : players[rival]?.today;
    if (rival == null || mine == null || theirs == null) return null;
    final todayStart = zone.startOfDay(inputs.now);
    final since = _latest([joined[me], joined[rival], inputs.league.createdAt]) ?? todayStart;
    final finished = LeagueCalendar.dayKeys(TimeRange(since.isBefore(todayStart) ? since : todayStart, todayStart), todayStart, zone);
    final week = LeagueCalendar.interval(LeaguePeriod.week, inputs.now, zone);
    final weekDays = LeagueCalendar.dayKeys(week, inputs.now, zone);
    final record = ArenaRivalry.record(me, rival, inputs.daily, finished);
    final streak = ArenaRivalry.winStreak(me, rival, inputs.daily, finished);
    return Rivalry(
      me: me,
      rival: rival,
      mine: mine,
      theirs: theirs,
      share: ArenaRivalry.share(mine.chapters, theirs.chapters),
      won: record.won,
      lost: record.lost,
      tied: record.tied,
      leadChanges: ArenaRivalry.leadChanges(me, rival, inputs.daily, weekDays),
      streakHolder: streak.holder,
      streakDays: streak.days,
    );
  }

  static AchievementStats achievementStats(ArenaInputs inputs, String id, ArenaPlayer? player) {
    final entry = inputs.allTime.where((e) => e.userId == id).firstOrNull;
    final days = {for (final r in inputs.daily) if (r.userId == id && r.chapters > 0) r.day};
    final hours = inputs.allHours.where((h) => h.userId == id);
    return AchievementStats(
      chapters: entry?.chapters ?? 0,
      seconds: entry?.seconds ?? 0,
      longestStreak: LeagueMath.longestStreak(days),
      nightChapters: hours.where((h) => h.hour >= 0 && h.hour <= 4).fold(0, (s, h) => s + h.chapters),
      earlyChapters: hours.where((h) => h.hour >= 5 && h.hour <= 8).fold(0, (s, h) => s + h.chapters),
      genres: entry?.genres.values.where((v) => v > 0).length ?? 0,
      series: entry?.series ?? 0,
      challengeWins: player?.trophies.length ?? 0,
      longestWinRun: ArenaChallenges.longestWinRun(id, inputs.challenges, inputs.challengeResults, player?.joinedAt, inputs.now),
      perfectDays: player?.perfectDays ?? 0,
    );
  }

  static List<PastSeason> pastSeasonsFor(ArenaInputs inputs, String id) => [
        for (final season in ArenaSeason.past(inputs.now, inputs.zone).reversed)
          if (inputs.pastSeasons[season.number] case final Map<String, int> xp)
            if (xp[id] case final int mine)
              PastSeason(season: season, xp: mine, place: 1 + xp.values.where((v) => v > mine).length),
      ];

  /// Season XP per player for a finished season (per-day minute cap, challenges ending in it, settled bets).
  static Map<String, int> seasonXP(ArenaSeason season, List<DailyRow> daily, LeagueZone zone, List<Challenge> challenges,
      Map<int, List<ChallengeScore>> results,
      {List<Bet> bets = const [], DateTime? now}) {
    final xp = <String, int>{};
    for (final row in LeagueMath.rows(daily, season.interval, zone)) {
      xp[row.userId] = (xp[row.userId] ?? 0) + ArenaXP.reads(row.chapters, row.seconds);
    }
    for (final challenge in challenges.where((c) => season.owns(c.endsAt))) {
      for (final winner in ArenaChallenges.winners(results[challenge.id] ?? const [])) {
        xp[winner] = (xp[winner] ?? 0) + ArenaXP.perChallengeWin;
      }
    }
    final betTotals = ArenaBets.xp(bets, challenges, results, now ?? DateTime.utc(9999), season: season);
    for (final MapEntry(:key, :value) in betTotals.entries) {
      xp[key] = (xp[key] ?? 0) + value;
    }
    return {for (final e in xp.entries) e.key: math.max(e.value, 0)};
  }
}

/// One period's board with the fun layer (titles, medals, streaks).
class LeagueSnapshot {
  const LeagueSnapshot({
    required this.league,
    required this.me,
    required this.period,
    required this.now,
    required this.board,
    required this.monthBoard,
    required this.daily,
    required this.feed,
    required this.titles,
    required this.cabinet,
    required this.streaks,
    required this.places,
    this.standing,
    this.seasonXP = const {},
  });

  final FriendsLeague league;
  final String me;
  final LeaguePeriod period;
  final DateTime now;
  final List<BoardEntry> board;
  final List<BoardEntry> monthBoard;
  final List<DailyRow> daily;
  final List<FeedRow> feed;
  final List<LeagueTitle> titles;
  final Map<String, Map<MedalPeriod, MedalCounts>> cabinet;
  final Map<String, int> streaks;
  final Map<String, int> places;
  final Standing? standing;
  final Map<String, int> seasonXP;

  LeagueZone get zone => league.zone;

  static LeagueSnapshot make({
    required FriendsLeague league,
    required String me,
    required LeaguePeriod period,
    required List<BoardEntry> board,
    required List<BoardEntry> monthBoard,
    required List<DailyRow> daily,
    required List<HourRow> monthHours,
    required List<FeedRow> feed,
    required DateTime now,
    Map<String, int> seasonXP = const {},
  }) {
    final zone = league.zone;
    final members = {...board.map((e) => e.userId), ...monthBoard.map((e) => e.userId)}.toList()..sort();
    final streaks = LeagueMath.streaks(members, daily, now, zone);
    final month = LeagueCalendar.interval(LeaguePeriod.month, now, zone);
    final bySeason = period == LeaguePeriod.season;
    final ranked = bySeason ? LeagueMath.rankedByXp(board, seasonXP) : LeagueMath.ranked(board);
    final rankedIds = ranked.map((e) => e.userId).toSet();
    final places = bySeason
        ? LeagueMath.places({
            for (final e in seasonXP.entries)
              if (rankedIds.contains(e.key)) e.key: LeagueScore(chapters: e.value),
          })
        : LeagueMath.places({for (final e in ranked) e.userId: LeagueScore(chapters: e.chapters, seconds: e.seconds)});
    return LeagueSnapshot(
      league: league,
      me: me,
      period: period,
      now: now,
      board: ranked,
      monthBoard: LeagueMath.ranked(monthBoard),
      daily: daily,
      feed: feed,
      titles: LeagueTitles.titles(
        monthBoard: monthBoard,
        monthDaily: LeagueMath.rows(daily, month, zone),
        monthHours: monthHours,
        streaks: streaks,
      ),
      cabinet: LeagueMath.cabinet(members: members, daily: daily, created: league.createdAt, now: now, zone: zone),
      streaks: streaks,
      places: places,
      standing: bySeason ? null : LeagueMath.standing(me, ranked),
      seasonXP: seasonXP,
    );
  }

  /// The period's board out of a loaded Arena: no extra request.
  static LeagueSnapshot fromArena(ArenaSnapshot arena, LeaguePeriod period) {
    final inputs = arena.inputs;
    final board = switch (period) {
      LeaguePeriod.today => inputs.today,
      LeaguePeriod.week => inputs.week,
      LeaguePeriod.month || LeaguePeriod.season => inputs.month,
      LeaguePeriod.allTime => inputs.allTime,
    };
    return make(
      league: inputs.league,
      me: inputs.me,
      period: period,
      board: board,
      monthBoard: inputs.month,
      daily: inputs.daily,
      monthHours: inputs.monthHours,
      feed: inputs.feed,
      now: inputs.now,
      seasonXP: {for (final p in arena.players.values) p.id: p.seasonXP},
    );
  }

  int score(BoardEntry entry) => period == LeaguePeriod.season ? seasonXP[entry.userId] ?? 0 : entry.chapters;

  String scoreText(L10n l10n, BoardEntry entry) =>
      period == LeaguePeriod.season ? l10n.socialXP(score(entry)) : LeagueFormat.chapters(l10n, entry.chapters);

  TimeRange get interval => LeagueCalendar.interval(period, now, zone);

  BoardEntry? get mine => board.where((e) => e.userId == me).firstOrNull;

  List<BoardEntry> get rivals => board.where((e) => e.userId != me).toList();

  BoardEntry? member(String id) =>
      board.where((e) => e.userId == id).firstOrNull ?? monthBoard.where((e) => e.userId == id).firstOrNull;

  List<DailyRow> get periodDaily => LeagueMath.rows(daily, interval, zone);

  List<DailyRow> get monthDaily => LeagueMath.rows(daily, LeagueCalendar.interval(LeaguePeriod.month, now, zone), zone);

  List<LeagueTitle> titlesHeldBy(String id) => titles.where((t) => t.holder == id).toList();

  Map<MedalPeriod, MedalCounts> medalsOf(String id) => cabinet[id] ?? const {};

  MedalCounts totalMedals(String id) {
    final total = MedalCounts();
    for (final counts in medalsOf(id).values) {
      total
        ..gold += counts.gold
        ..silver += counts.silver
        ..bronze += counts.bronze;
    }
    return total;
  }

  List<String> get memberIds => {...board.map((e) => e.userId), ...monthBoard.map((e) => e.userId)}.toList()..sort();
}
