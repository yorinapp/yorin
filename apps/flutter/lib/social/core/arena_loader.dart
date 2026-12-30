/// Fetches one Arena load: boards, daily rows, hours, challenges and their boards, and the quest days and seasons the
/// ledger doesn't hold yet (iOS `ArenaLoader.swift`). Results that can't change any more go into the ledger.
/// No Flutter imports.
library;

import 'arena_memory.dart';
import 'arena_rules.dart';
import 'arena_snapshot.dart';
import 'friends_client.dart';
import 'friends_json.dart' show inParallel;
import 'friends_models.dart';
import 'league_math.dart';
import 'league_zone.dart';

class ArenaLoader {
  const ArenaLoader(this.service);

  final FriendsService service;

  /// Days evaluated with per-day boards and hours; older unrecorded days use daily rows only.
  static const fullQuestDays = 7;

  /// A finished day or challenge is final this long after it ended.
  static const settleTime = Duration(hours: 3);

  Future<ArenaInputs> load(FriendsLeague league, String me, DateTime now, ArenaLedger ledger) async {
    final zone = league.zone;
    final id = league.id;
    final today = LeagueCalendar.interval(LeaguePeriod.today, now, zone);
    final week = LeagueCalendar.interval(LeaguePeriod.week, now, zone);
    final month = LeagueCalendar.interval(LeaguePeriod.month, now, zone);
    final allTime = LeagueCalendar.interval(LeaguePeriod.allTime, now, zone);
    final historyStart = league.createdAt.isBefore(month.start) ? league.createdAt : month.start;
    final todaysQuests = ArenaQuests.on(LeagueCalendar.dayKey(now, zone));
    final needsWeekBefore = todaysQuests.contains(ArenaQuest.newSeries) && week.start.isBefore(today.start);

    final members = inParallel(service.members(id));
    final challenges = inParallel(service.challenges());
    final todayBoard = inParallel(service.board(id, today.start, today.end));
    final weekBoard = inParallel(service.board(id, week.start, today.end));
    final weekBefore = needsWeekBefore ? inParallel(service.board(id, week.start, today.start)) : Future.value(<BoardEntry>[]);
    final monthBoard = inParallel(service.board(id, month.start, month.end));
    final allBoard = inParallel(service.board(id, allTime.start, allTime.end));
    final daily = inParallel(service.daily(id, historyStart, today.end));
    final todayHours = inParallel(service.hours(id, today.start, today.end));
    final monthHours = inParallel(service.hours(id, month.start, month.end));
    final allHours = inParallel(service.hours(id, allTime.start, allTime.end));
    final feed = inParallel(service.feed(id, 30));
    final bets = _optional(service.bets());
    final races = _optional(service.races());

    final inputs = ArenaInputs(
      league: league,
      me: me,
      now: now,
      members: await members,
      challenges: await challenges,
      today: await todayBoard,
      week: await weekBoard,
      weekBeforeToday: await weekBefore,
      month: await monthBoard,
      allTime: await allBoard,
      daily: await daily,
      todayHours: await todayHours,
      monthHours: await monthHours,
      allHours: await allHours,
      feed: await feed,
      bets: await bets,
      races: await races,
    );
    if (ledger.seen.questDay == LeagueCalendar.dayKey(now, zone)) inputs.ownToday = ledger.seen.quests;
    await _loadChallenges(inputs, ledger);
    await _loadQuestDays(inputs, ledger);
    _loadSeasons(inputs, ledger);
    return inputs;
  }

  /// v6 rows; a server without them (or a failure) just means none.
  static Future<List<T>> _optional<T>(Future<List<T>> future) async {
    try {
      return await future;
    } on Object {
      return <T>[];
    }
  }

  Future<void> _loadChallenges(ArenaInputs inputs, ArenaLedger ledger) async {
    final now = inputs.now;
    final results = <int, List<ChallengeScore>>{};
    final missing = <Challenge>[];
    for (final c in inputs.challenges.where((c) => c.status(now) != ChallengeStatus.upcoming)) {
      final cached = ledger.challengeResults[c.id];
      if (c.status(now) == ChallengeStatus.ended && cached != null) {
        results[c.id] = cached;
      } else {
        missing.add(c);
      }
    }
    final fetched = await Future.wait([for (final c in missing) service.challengeBoard(c.id)]);
    for (final (i, c) in missing.indexed) {
      results[c.id] = fetched[i];
      if (!c.endsAt.add(settleTime).isAfter(now)) ledger.challengeResults[c.id] = fetched[i];
    }
    inputs.challengeResults = results;
  }

  Future<void> _loadQuestDays(ArenaInputs inputs, ArenaLedger ledger) async {
    final zone = inputs.zone;
    final now = inputs.now;
    final todayStart = zone.startOfDay(now);
    final joins = inputs.members.map((m) => m.joinedAt);
    final firstJoin = joins.isEmpty ? inputs.league.createdAt : joins.reduce((a, b) => a.isBefore(b) ? a : b);
    final members = {...inputs.members.map((m) => m.userId), ...inputs.allTime.map((e) => e.userId)}.toList()..sort();
    final days = LeagueCalendar.dayKeys(TimeRange(firstJoin.isBefore(todayStart) ? firstJoin : todayStart, todayStart), todayStart, zone);
    final fullFrom = zone.startOf(zone.date(todayStart).addDays(-fullQuestDays));
    final merged = <String, Map<String, List<int>>>{...ledger.quests};
    for (final day in days) {
      if (ledger.quests.containsKey(day)) continue;
      final local = LocalDate.parse(day);
      if (local == null) continue;
      final start = zone.startOf(local);
      final end = zone.startOf(local.addDays(1));
      final quests = ArenaQuests.on(day);
      final stats = start.isBefore(fullFrom)
          ? ArenaQuests.dailyStats(day, members, inputs.daily)
          : await _fullStats(inputs.league.id, TimeRange(start, end), quests, members, zone);
      final done = <String, List<int>>{};
      for (final member in members) {
        final completed = ArenaQuests.completed(quests, stats[member] ?? QuestDayStats()).map((q) => q.raw).toSet();
        if (member == inputs.me && ledger.seen.questDay == day) {
          completed.addAll(ledger.seen.quests.where((raw) => quests.any((q) => q.raw == raw)));
        }
        if (completed.isNotEmpty) done[member] = completed.toList()..sort();
      }
      merged[day] = done;
      if (!end.add(settleTime).isAfter(now)) ledger.quests[day] = done;
    }
    inputs.questLedger = merged;
  }

  Future<Map<String, QuestDayStats>> _fullStats(
      String league, TimeRange day, List<ArenaQuest> quests, List<String> members, LeagueZone zone) async {
    final week = LeagueCalendar.interval(LeaguePeriod.week, day.start, zone);
    final needsHours = quests.contains(ArenaQuest.beforeNine) || quests.contains(ArenaQuest.afterTen);
    final needsWeek = quests.contains(ArenaQuest.newSeries);
    final board = inParallel(service.board(league, day.start, day.end));
    final hours = needsHours ? inParallel(service.hours(league, day.start, day.end)) : Future.value(<HourRow>[]);
    final before = needsWeek && week.start.isBefore(day.start) ? inParallel(service.board(league, week.start, day.start)) : Future.value(<BoardEntry>[]);
    final through = needsWeek ? inParallel(service.board(league, week.start, day.end)) : Future.value(<BoardEntry>[]);
    return ArenaQuests.fullStats(
      members: members,
      dayBoard: await board,
      dayHours: await hours,
      weekBefore: await before,
      weekThrough: await through,
    );
  }

  void _loadSeasons(ArenaInputs inputs, ArenaLedger ledger) {
    final zone = inputs.zone;
    final seasons = <int, Map<String, int>>{...ledger.seasons};
    for (final season in ArenaSeason.past(inputs.now, zone)) {
      if (seasons.containsKey(season.number)) continue;
      final xp = ArenaSnapshot.seasonXP(season, inputs.daily, zone, inputs.challenges, inputs.challengeResults,
          bets: inputs.bets, now: inputs.now);
      for (final m in inputs.members) {
        xp.putIfAbsent(m.userId, () => 0);
      }
      seasons[season.number] = xp;
      if (!season.interval.end.add(const Duration(days: 1)).isAfter(inputs.now)) ledger.seasons[season.number] = xp;
    }
    inputs.pastSeasons = seasons;
  }

  /// Boards of finished weeks since the first player joined: settled weeks come from [cached], the rest are fetched
  /// (and cached once settled). A failed fetch leaves that week out until the next load.
  Future<void> loadRecapBoards(ArenaInputs inputs, Map<int, RecapBoards> cached) async {
    final joins = inputs.members.map((m) => m.joinedAt);
    final firstJoin = joins.isEmpty ? inputs.league.createdAt : joins.reduce((a, b) => a.isBefore(b) ? a : b);
    final weeks = ArenaRecaps.weeks(inputs.challenges, inputs.now).where((w) => w.endsAt.isAfter(firstJoin));
    final boards = <int, RecapBoards>{};
    for (final week in weeks) {
      final known = cached[week.id];
      if (known != null) {
        boards[week.id] = known;
        continue;
      }
      try {
        final board = inParallel(service.board(inputs.league.id, week.startsAt, week.endsAt));
        final previous = inParallel(service.board(inputs.league.id, week.startsAt.subtract(ArenaBets.maxWeekLength), week.startsAt));
        final loaded = RecapBoards(week: await board, before: await previous);
        boards[week.id] = loaded;
        if (!week.endsAt.add(settleTime).isAfter(inputs.now)) cached[week.id] = loaded;
      } on Object {
        continue;
      }
    }
    inputs.recapBoards = boards;
  }
}
