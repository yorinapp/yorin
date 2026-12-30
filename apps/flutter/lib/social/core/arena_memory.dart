/// What this device remembers about the Arena between launches: the ledger (finished quest days, final challenge
/// boards, past seasons, celebrations seen), the v6 social cache (recap boards, who was ahead, the alert cursor) and
/// the checks that turn a new snapshot into celebrations and alerts (iOS `ArenaLedger.swift`, `ArenaOvertake.swift`,
/// `SocialAlertState.swift`, `ArenaAlerts.swift`). Celebrations keep data and the widget words them; notification texts
/// are made with [currentL10n].
library;

import 'dart:convert';

import '../../l10n/l10n.dart';
import 'arena_rules.dart';
import 'arena_snapshot.dart';
import 'friends_client.dart' show AlertStamp;
import 'friends_json.dart';
import 'friends_models.dart';

/// Small JSON files, one per name (the ledgers, caches and upload states). The app keeps them in Application
/// Support/FriendsLeague; tests keep them in memory.
abstract interface class SocialFiles {
  Future<String?> read(String name);
  Future<void> write(String name, String contents);
  Future<void> delete(String name);
}

class MemorySocialFiles implements SocialFiles {
  final files = <String, String>{};

  @override
  Future<String?> read(String name) async => files[name];

  @override
  Future<void> write(String name, String contents) async => files[name] = contents;

  @override
  Future<void> delete(String name) async => files.remove(name);
}

Future<Json> readJson(SocialFiles files, String name) async {
  final text = await files.read(name);
  return J.object(text == null ? null : FriendsJson.decode(text)) ?? <String, Object?>{};
}

Future<void> writeJson(SocialFiles files, String name, Object? value) => files.write(name, jsonEncode(value));

/// The last state celebrated, so each event gets its confetti once.
class LedgerSeen {
  LedgerSeen({
    this.primed = false,
    this.level = 0,
    Map<int, int>? tiers,
    Set<int>? wins,
    this.questDay,
    this.quests = const [],
    this.perfectDay,
    this.leadDay,
    this.leading = false,
  })  : tiers = tiers ?? {},
        wins = wins ?? {};

  /// False until the first load after installing (or resetting), which only records.
  bool primed;
  int level;

  /// Season number → tier reached.
  final Map<int, int> tiers;
  final Set<int> wins;
  String? questDay;
  List<int> quests;
  String? perfectDay;
  String? leadDay;
  bool leading;

  LedgerSeen copy() => LedgerSeen(
        primed: primed,
        level: level,
        tiers: {...tiers},
        wins: {...wins},
        questDay: questDay,
        quests: [...quests],
        perfectDay: perfectDay,
        leadDay: leadDay,
        leading: leading,
      );

  Json toJson() => {
        'primed': primed,
        'level': level,
        'tiers': {for (final e in tiers.entries) '${e.key}': e.value},
        'wins': wins.toList()..sort(),
        'questDay': questDay,
        'quests': quests,
        'perfectDay': perfectDay,
        'leadDay': leadDay,
        'leading': leading,
      };

  static LedgerSeen fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return LedgerSeen(
      primed: J.boolean(json['primed']) ?? false,
      level: J.integer(json['level']) ?? 0,
      tiers: {
        for (final e in (J.object(json['tiers']) ?? const {}).entries)
          if (int.tryParse(e.key) case final int k)
            if (J.integer(e.value) case final int v) k: v,
      },
      wins: {for (final w in J.array(json['wins']) ?? const []) ?J.integer(w)},
      questDay: J.string(json['questDay']),
      quests: [for (final q in J.array(json['quests']) ?? const []) ?J.integer(q)],
      perfectDay: J.string(json['perfectDay']),
      leadDay: J.string(json['leadDay']),
      leading: J.boolean(json['leading']) ?? false,
    );
  }
}

/// The ledger: finished days' quests, final challenge boards, finished seasons' XP and what was celebrated.
class ArenaLedger {
  ArenaLedger({
    Map<String, Map<String, List<int>>>? quests,
    Map<int, List<ChallengeScore>>? challengeResults,
    Map<int, Map<String, int>>? seasons,
    LedgerSeen? seen,
  })  : quests = quests ?? {},
        challengeResults = challengeResults ?? {},
        seasons = seasons ?? {},
        seen = seen ?? LedgerSeen();

  final Map<String, Map<String, List<int>>> quests;
  final Map<int, List<ChallengeScore>> challengeResults;
  final Map<int, Map<String, int>> seasons;
  LedgerSeen seen;

  Json toJson() => {
        'quests': {
          for (final d in quests.entries) d.key: {for (final p in d.value.entries) p.key: p.value},
        },
        'challengeResults': {
          for (final c in challengeResults.entries) '${c.key}': [for (final s in c.value) s.toJson()],
        },
        'seasons': {for (final s in seasons.entries) '${s.key}': s.value},
        'seen': seen.toJson(),
      };

  static ArenaLedger fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return ArenaLedger(
      quests: {
        for (final d in (J.object(json['quests']) ?? const {}).entries)
          d.key: {
            for (final p in (J.object(d.value) ?? const {}).entries)
              p.key: [for (final q in J.array(p.value) ?? const []) ?J.integer(q)],
          },
      },
      challengeResults: {
        for (final c in (J.object(json['challengeResults']) ?? const {}).entries)
          if (int.tryParse(c.key) case final int id) id: J.rows(c.value, ChallengeScore.fromJson),
      },
      seasons: {
        for (final s in (J.object(json['seasons']) ?? const {}).entries)
          if (int.tryParse(s.key) case final int n) n: J.counts(s.value),
      },
      seen: LedgerSeen.fromJson(json['seen']),
    );
  }
}

sealed class CelebrationKind {
  const CelebrationKind();
}

class LevelUp extends CelebrationKind {
  const LevelUp(this.level);
  final int level;
}

class TierUp extends CelebrationKind {
  const TierUp(this.tier);
  final ArenaTier tier;
}

class QuestDone extends CelebrationKind {
  const QuestDone(this.quest);
  final ArenaQuest quest;
}

class PerfectDay extends CelebrationKind {
  const PerfectDay();
}

class ChallengeWon extends CelebrationKind {
  const ChallengeWon(this.challenge);
  final int challenge;
}

class TookLead extends CelebrationKind {
  const TookLead();
}

/// A moment worth confetti.
class ArenaCelebration {
  ArenaCelebration({required this.kind, required this.emoji, this.subject, this.season}) : id = _next++;

  static int _next = 0;
  final int id;
  final CelebrationKind kind;
  final String emoji;

  /// The won challenge ("🏆 Weekend binge") or the rival's name (null: "your rival").
  final String? subject;

  /// The season number a tier was reached in.
  final int? season;

  String title(L10n l10n) => switch (kind) {
        LevelUp(:final level) => l10n.socialCelebrationLevel(level),
        TierUp(:final tier) => l10n.socialCelebrationTier(tier.label(l10n)),
        ChallengeWon() => l10n.socialCelebrationChallengeWon,
        QuestDone() => l10n.socialCelebrationQuest(ArenaXP.perQuest),
        PerfectDay() => l10n.socialCelebrationPerfectDay,
        TookLead() => l10n.socialCelebrationTookLead,
      };

  String message(L10n l10n) => switch (kind) {
        LevelUp(:final level) => l10n.socialCelebrationLevelMessage(ArenaLevel.nameOf(l10n, level)),
        TierUp() => l10n.socialCelebrationTierMessage(l10n.socialSeasonShort(season ?? 0)),
        ChallengeWon() => l10n.socialCelebrationChallengeWonMessage(subject ?? ''),
        QuestDone(:final quest) => quest.title(l10n),
        PerfectDay() => l10n.socialCelebrationPerfectDayMessage,
        TookLead() => l10n.socialCelebrationTookLeadMessage(subject ?? l10n.socialYourRival),
      };
}

abstract final class ArenaCelebrations {
  /// The celebrations [snapshot] earns compared with [seen], and the updated memory. The first load only records.
  static (List<ArenaCelebration>, LedgerSeen) detect(ArenaSnapshot snapshot, LedgerSeen seen) {
    final me = snapshot.player(snapshot.me);
    if (me == null) return (const [], seen);
    final next = seen.copy();
    final found = <ArenaCelebration>[];

    if (me.level.level > seen.level) {
      found.add(ArenaCelebration(
        kind: LevelUp(me.level.level),
        emoji: '⬆️',
      ));
    }
    next.level = seen.level > me.level.level ? seen.level : me.level.level;

    final season = snapshot.season.number;
    final knownTier = seen.tiers[season] ?? 0;
    if (me.tier.index > knownTier) {
      found.add(ArenaCelebration(
        kind: TierUp(me.tier),
        emoji: '🛡️',
        season: snapshot.season.number,
      ));
    }
    next.tiers[season] = knownTier > me.tier.index ? knownTier : me.tier.index;

    for (final challenge in me.trophies) {
      if (seen.wins.contains(challenge.id)) continue;
      found.add(ArenaCelebration(
        kind: ChallengeWon(challenge.id),
        emoji: '🏆',
        subject: '${challenge.emoji} ${challenge.title}',
      ));
    }
    next.wins.addAll(me.trophies.map((c) => c.id));

    final today = snapshot.todayKey;
    final known = seen.questDay == today ? seen.quests.toSet() : <int>{};
    for (final progress in snapshot.quests) {
      if (progress.done && !known.contains(progress.quest.raw)) {
        found.add(ArenaCelebration(
          kind: QuestDone(progress.quest),
          emoji: progress.quest.emoji,
        ));
      }
    }
    next.questDay = today;
    next.quests = ({...known, ...snapshot.quests.where((q) => q.done).map((q) => q.quest.raw)}.toList()..sort());
    if (snapshot.perfectToday && seen.perfectDay != today) {
      found.add(ArenaCelebration(kind: const PerfectDay(), emoji: '🌟'));
      next.perfectDay = today;
    }

    final rivalry = snapshot.rivalry;
    final leading = rivalry != null && rivalry.leader == snapshot.me && rivalry.mine.chapters > 0;
    final wasLeading = seen.leadDay == today && seen.leading;
    next.leadDay = today;
    next.leading = leading;
    if (leading && !wasLeading) {
      found.add(ArenaCelebration(kind: const TookLead(), emoji: '🔥', subject: snapshot.player(rivalry.rival)?.name));
    }
    final primed = seen.primed;
    next.primed = true;
    return (primed ? found : const [], next);
  }
}

/// Who was ahead of you at the last check, per metric and period.
class OvertakeState {
  OvertakeState({
    this.primed = false,
    this.day,
    Map<String, bool>? today,
    Map<int, Map<String, bool>>? challenges,
    this.season,
    Map<String, bool>? seasonAhead,
  })  : today = today ?? {},
        challenges = challenges ?? {},
        seasonAhead = seasonAhead ?? {};

  bool primed;
  String? day;
  Map<String, bool> today;
  final Map<int, Map<String, bool>> challenges;
  int? season;
  Map<String, bool> seasonAhead;

  Json toJson() => {
        'primed': primed,
        'day': day,
        'today': today,
        'challenges': {for (final e in challenges.entries) '${e.key}': e.value},
        'season': season,
        'seasonAhead': seasonAhead,
      };

  static Map<String, bool> _bools(Object? value) => {
        for (final e in (J.object(value) ?? const {}).entries)
          if (J.boolean(e.value) case final bool b) e.key: b,
      };

  static OvertakeState fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return OvertakeState(
      primed: J.boolean(json['primed']) ?? false,
      day: J.string(json['day']),
      today: _bools(json['today']),
      challenges: {
        for (final e in (J.object(json['challenges']) ?? const {}).entries)
          if (int.tryParse(e.key) case final int id) id: _bools(e.value),
      },
      season: J.integer(json['season']),
      seasonAhead: _bools(json['seasonAhead']),
    );
  }
}

/// A friend passing you.
class OvertakeEvent {
  const OvertakeEvent({required this.player, required this.message});
  final String player;
  final String message;
}

abstract final class ArenaOvertake {
  /// The friends who passed you since the last check, and the state to remember.
  static (List<OvertakeEvent>, OvertakeState) detect(ArenaSnapshot snapshot, OvertakeState state) {
    final l10n = currentL10n();
    final me = snapshot.me;
    final names = {for (final p in snapshot.players.values) p.id: p.name};
    final next = OvertakeState(primed: true, day: snapshot.todayKey, season: snapshot.season.number);
    final others = names.keys.where((id) => id != me).toList()..sort();
    String name(String id) => names[id] ?? l10n.socialSomeone;

    final todayChapters = {for (final p in snapshot.players.values) p.id: p.today.chapters};
    final mine = todayChapters[me] ?? 0;
    final today = _passes(others, todayChapters.map((k, v) => MapEntry(k, v.toDouble())), mine.toDouble(),
        state.day == snapshot.todayKey ? state.today : const {});
    next.today = today.ahead;
    final events = [
      for (final other in today.passers)
        OvertakeEvent(player: other, message: l10n.socialOvertakeToday(name(other), todayChapters[other] ?? 0, mine)),
    ];

    for (final standing in snapshot.active) {
      final challenge = standing.challenge;
      final scores = <String, double>{};
      for (final s in standing.scores) {
        final known = scores[s.userId];
        if (known == null || s.score > known) scores[s.userId] = s.score;
      }
      final myScore = scores[me] ?? 0;
      final result = _passes(others, scores, myScore, state.challenges[challenge.id] ?? const {});
      next.challenges[challenge.id] = result.ahead;
      for (final other in result.passers) {
        events.add(OvertakeEvent(
          player: other,
          message: l10n.socialOvertakeChallenge(
              name(other), challenge.title, ArenaFormat.number(scores[other] ?? 0), ArenaFormat.number(myScore), challenge.emoji),
        ));
      }
    }

    final seasonXP = {for (final p in snapshot.players.values) p.id: p.seasonXP};
    final myXP = seasonXP[me] ?? 0;
    final season = _passes(others, seasonXP.map((k, v) => MapEntry(k, v.toDouble())), myXP.toDouble(),
        state.season == snapshot.season.number ? state.seasonAhead : const {});
    next.seasonAhead = season.ahead;
    for (final other in season.passers) {
      events.add(OvertakeEvent(
        player: other,
        message: l10n.socialOvertakeSeason(name(other), snapshot.season.number, seasonXP[other] ?? 0, myXP),
      ));
    }
    return (state.primed ? events : const [], next);
  }

  static ({Map<String, bool> ahead, List<String> passers}) _passes(
      List<String> others, Map<String, double> values, double mine, Map<String, bool> previous) {
    final ahead = <String, bool>{};
    final passers = <String>[];
    for (final other in others) {
      final now = (values[other] ?? 0) > mine;
      ahead[other] = now;
      if (now && previous[other] != true) passers.add(other);
    }
    return (ahead: ahead, passers: passers);
  }

  /// At most one overtake notification per check: the first message, "(+2 more)".
  static List<String> capped(List<String> messages) {
    if (messages.isEmpty) return const [];
    return messages.length == 1 ? [messages.first] : [currentL10n().socialAlertMore(messages.first, messages.length - 1)];
  }
}

/// What the social alerts remember between checks: the cursor and the keys already announced.
class SocialAlertState {
  SocialAlertState({this.cursor, List<String>? seen}) : seen = seen ?? [];

  static const seenLimit = 300;

  /// Null until the first check, which sets it to "now" and announces nothing.
  String? cursor;

  /// Newest last, at most [seenLimit].
  List<String> seen;

  static String reactionKey(FeedReaction r) => 'r|${r.ownerId}|${r.clientId}|${r.reactorId}|${r.emoji}';
  static String commentKey(FeedComment c) => 'c|${c.id}';

  void remember(List<String> keys) {
    final fresh = keys.where((k) => !seen.contains(k));
    final all = [...seen, ...fresh];
    seen = all.length > seenLimit ? all.sublist(all.length - seenLimit) : all;
  }

  Json toJson() => {'cursor': cursor, 'seen': seen};

  static SocialAlertState? fromJson(Object? value) {
    final json = J.object(value);
    if (json == null) return null;
    return SocialAlertState(cursor: J.string(json['cursor']), seen: J.strings(json['seen']));
  }
}

/// Reactions and comments on your reads as notification texts.
abstract final class SocialAlerts {
  static const commentPreview = 80;

  /// Drops rows already announced, groups the rest into at most one message per type and moves the cursor.
  static (List<String>, SocialAlertState) check(
      List<FeedReaction> reactions, List<FeedComment> comments, SocialAlertState state, Map<String, String> names) {
    final next = SocialAlertState(cursor: state.cursor, seen: [...state.seen]);
    final keys = state.seen.toSet();
    final freshReactions = [for (final r in reactions) if (keys.add(SocialAlertState.reactionKey(r))) r];
    final freshComments = [for (final c in comments) if (keys.add(SocialAlertState.commentKey(c))) c];
    final cursor = state.cursor;
    if (cursor != null) {
      next.cursor = AlertStamp.newest(cursor, [...reactions.map((r) => r.createdAtText), ...comments.map((c) => c.createdAtText)]);
    }
    next.remember([...freshReactions.map(SocialAlertState.reactionKey), ...freshComments.map(SocialAlertState.commentKey)]);
    return (messages(freshReactions, freshComments, names), next);
  }

  static List<String> messages(List<FeedReaction> reactions, List<FeedComment> comments, Map<String, String> names) {
    final l10n = currentL10n();
    final result = <String>[];
    if (reactions.length == 1) {
      final r = reactions.first;
      result.add(l10n.socialAlertReacted(names[r.reactorId] ?? l10n.socialSomeone, r.emoji, r.read?.label(l10n) ?? l10n.socialAlertYourRead));
    } else if (reactions.isNotEmpty) {
      result.add(l10n.socialAlertReactedMany(
          people([for (final r in reactions) (r.reactorId, r.createdAt)], names), reads([for (final r in reactions) (r.ref, r.read)])));
    }
    if (comments.length == 1) {
      final c = comments.first;
      final body = c.body.runes.length > commentPreview ? '${String.fromCharCodes(c.body.runes.take(commentPreview))}…' : c.body;
      result.add(l10n.socialAlertCommented(names[c.authorId] ?? l10n.socialSomeone, c.read?.label(l10n) ?? l10n.socialAlertYourRead, body));
    } else if (comments.isNotEmpty) {
      result.add(l10n.socialAlertCommentedMany(
          people([for (final c in comments) (c.authorId, c.createdAt)], names), reads([for (final c in comments) (c.ref, c.read)])));
    }
    return result;
  }

  /// "Riku", "Riku and Anna", "Riku and 3 others": distinct people, newest first.
  static String people(List<(String, DateTime)> ids, Map<String, String> names) {
    final sorted = [...ids]..sort((a, b) => b.$2.compareTo(a.$2));
    final order = <String>[];
    for (final (id, _) in sorted) {
      if (!order.contains(id)) order.add(id);
    }
    final l10n = currentL10n();
    final shown = order.map((id) => names[id] ?? l10n.socialSomeone).toList();
    return switch (shown.length) {
      0 => l10n.socialSomeone,
      1 => shown[0],
      2 => l10n.socialAlertTwoPeople(shown[0], shown[1]),
      _ => l10n.socialAlertManyPeople(shown[0], shown.length - 1),
    };
  }

  /// The read's label for one read, else "5 of your reads".
  static String reads(List<(ReadRef, EmbeddedRead?)> rows) {
    final refs = <ReadRef>[];
    for (final (ref, _) in rows) {
      if (!refs.contains(ref)) refs.add(ref);
    }
    final l10n = currentL10n();
    if (refs.length <= 1) return rows.firstOrNull?.$2?.label(l10n) ?? l10n.socialAlertYourRead;
    return l10n.socialAlertYourReads(refs.length);
  }
}

/// The v6 cache, separate from the ledger so an older ledger keeps decoding.
class ArenaSocialCache {
  ArenaSocialCache({Map<int, RecapBoards>? recapBoards, OvertakeState? overtake, this.alerts})
      : recapBoards = recapBoards ?? {},
        overtake = overtake ?? OvertakeState();

  final Map<int, RecapBoards> recapBoards;
  OvertakeState overtake;
  SocialAlertState? alerts;

  Json toJson() => {
        'recapBoards': {for (final e in recapBoards.entries) '${e.key}': e.value.toJson()},
        'overtake': overtake.toJson(),
        'alerts': alerts?.toJson(),
      };

  static ArenaSocialCache fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return ArenaSocialCache(
      recapBoards: {
        for (final e in (J.object(json['recapBoards']) ?? const {}).entries)
          if (int.tryParse(e.key) case final int id)
            if (RecapBoards.fromJson(e.value) case final RecapBoards boards) id: boards,
      },
      overtake: OvertakeState.fromJson(json['overtake']),
      alerts: SocialAlertState.fromJson(json['alerts']),
    );
  }
}
