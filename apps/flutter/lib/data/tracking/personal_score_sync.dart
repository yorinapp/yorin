/// "Sync my score with trackers" for manga (iOS `Tracking/PersonalScoreSync.swift` and `PersonalScoreSync+Manga.swift`):
/// the personal 1–10 score on the series page goes to every linked, logged-in tracker in that tracker's scale, and a
/// score changed on a tracker comes back after a refresh, by the same conflict rule as iOS.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/habits/personal_store.dart' show SeriesKey;
import '../db/records.dart';
import 'tracker_id.dart';

/// A tracker's score scale, as its entries store `TrackRecord.score` (iOS `TrackerScoreScale`): MyAnimeList 0–10
/// whole numbers, Kitsu 0–10 in halves, MangaUpdates 1.0–10.0, AniList the raw 0–100 snapped to the user's format.
/// 0 is "no score" everywhere.
sealed class MangaScoreScale {
  const MangaScoreScale();

  /// Null for trackers without score support here.
  static MangaScoreScale? of(TrackerId tracker, AniListScoreFormat aniListFormat) => switch (tracker) {
    TrackerId.myAnimeList || TrackerId.kitsu || TrackerId.mangaUpdates => const _WholeScale(),
    TrackerId.aniList => _AniListScale(aniListFormat),
    _ => null,
  };

  /// A personal 1–10 score in the tracker's stored units; no score is 0.
  double trackerScore(int? personal);

  /// A stored tracker score as a personal 1–10 score, or null when the tracker has none.
  int? personalScore(double trackerScore);

  /// Whether the tracker already holds the personal score, as close as its scale allows.
  bool matches(int? personal, double trackerScore) =>
      (this.trackerScore(personal) - trackerScore).abs() < ScoreSyncLogic.tolerance;
}

class _WholeScale extends MangaScoreScale {
  const _WholeScale();

  @override
  double trackerScore(int? personal) => personal == null ? 0 : personal.clamp(1, 10).toDouble();

  @override
  int? personalScore(double trackerScore) => trackerScore > 0 ? trackerScore.round().clamp(1, 10) : null;
}

class _AniListScale extends MangaScoreScale {
  const _AniListScale(this.format);
  final AniListScoreFormat format;

  /// The nearest score the format can show, never "no score" (POINT_3 has nothing near 10).
  @override
  double trackerScore(int? personal) {
    if (personal == null) return 0;
    final target = personal.clamp(1, 10) * 10.0;
    double? best;
    for (var i = 1; i < format.choices.length; i++) {
      final candidate = format.scoreForIndex(i);
      if (best == null || (candidate - target).abs() < (best - target).abs()) best = candidate;
    }
    return best ?? target;
  }

  @override
  int? personalScore(double trackerScore) => trackerScore > 0 ? (trackerScore / 10).round().clamp(1, 10) : null;
}

/// A tracker's score when the two were last in step.
class ScoreSyncSeen {
  const ScoreSyncSeen({required this.score, required this.at});
  final double score;
  final int at;
}

/// What the score sync last knew (iOS `ScoreSyncLedger`): when the personal score last changed, by series, and each
/// tracker's score when the two were last in step, by `seenKey`. Stored as the same JSON as iOS.
class ScoreSyncLedger {
  ScoreSyncLedger({Map<String, int>? localChanged, Map<String, ScoreSyncSeen>? seen})
    : localChanged = localChanged ?? {},
      seen = seen ?? {};

  final Map<String, int> localChanged;
  final Map<String, ScoreSyncSeen> seen;

  static String seenKey(SeriesKey series, int tracker) => '${series.rawValue}\n$tracker';

  String encode() => jsonEncode({
    'localChanged': localChanged,
    'seen': {for (final e in seen.entries) e.key: {'score': e.value.score, 'at': e.value.at}},
  });

  static ScoreSyncLedger decode(String? text) {
    if (text == null || text.isEmpty) return ScoreSyncLedger();
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      final local = (json['localChanged'] as Map?) ?? const {};
      final seen = (json['seen'] as Map?) ?? const {};
      return ScoreSyncLedger(
        localChanged: {for (final e in local.entries) e.key as String: (e.value as num).toInt()},
        seen: {
          for (final e in seen.entries)
            if (e.value case final Map<Object?, Object?> v)
              e.key as String: ScoreSyncSeen(score: (v['score'] as num).toDouble(), at: (v['at'] as num).toInt()),
        },
      );
    } catch (_) {
      return ScoreSyncLedger();
    }
  }
}

/// What to do with one tracker entry's score during the two-way sync.
sealed class ScoreSyncDecision {
  const ScoreSyncDecision();
}

/// Same score on both sides.
class ScoreInSync extends ScoreSyncDecision {
  const ScoreInSync();
}

/// Leave both as they are (no known change on either side).
class ScoreKeep extends ScoreSyncDecision {
  const ScoreKeep();
}

/// Take the tracker's score as the personal score.
class ScoreTakeTracker extends ScoreSyncDecision {
  const ScoreTakeTracker(this.score);
  final int score;
  @override
  bool operator ==(Object other) => other is ScoreTakeTracker && other.score == score;
  @override
  int get hashCode => score;
}

/// The personal score changed since the last sync and the tracker hasn't got it: send it.
class ScorePushLocal extends ScoreSyncDecision {
  const ScorePushLocal();
}

/// The conflict rule (iOS `ScoreSyncLogic`). Pure, for tests.
abstract final class ScoreSyncLogic {
  static const tolerance = 0.001;

  /// With no personal score, the tracker's is taken. A tracker score that changed since the last sync wins unless the
  /// personal score also changed since then; the tracker gives no time for its change, only that it came after the
  /// last sync, so a personal change made after that sync counts as the newer one and is sent instead. A tracker that
  /// dropped its score never clears the personal one. Personal scores from before the sync existed (no change time,
  /// nothing seen) are left alone rather than sent unasked.
  static ScoreSyncDecision decide({
    required int? personal,
    required int? localChangedAt,
    required double trackerScore,
    required ScoreSyncSeen? seen,
    required MangaScoreScale scale,
  }) {
    if (scale.matches(personal, trackerScore)) return const ScoreInSync();
    final remote = scale.personalScore(trackerScore);
    if (personal == null) return remote == null ? const ScoreInSync() : ScoreTakeTracker(remote);
    final trackerChanged = seen != null && (seen.score - trackerScore).abs() >= tolerance;
    final localChangedSinceSync = localChangedAt != null && (seen == null || localChangedAt > seen.at);
    if (trackerChanged && !localChangedSinceSync && remote != null) return ScoreTakeTracker(remote);
    return localChangedSinceSync ? const ScorePushLocal() : const ScoreKeep();
  }
}

/// The switch and the ledger (iOS `ScoreSyncStore`): plain preferences, as the Tracking page's switch and the media
/// tracking manager read them.
class ScoreSyncStore {
  ScoreSyncStore(this._prefs) : ledger = ScoreSyncLedger.decode(_prefs.getString(ledgerKey));

  static const enabledKey = 'tracker_sync_personal_score';
  static const ledgerKey = 'tracker_personal_score_ledger';

  final SharedPreferences _prefs;
  final ScoreSyncLedger ledger;

  static Future<ScoreSyncStore> open() async => ScoreSyncStore(await SharedPreferences.getInstance());

  /// On unless turned off. Only acts with a tracker logged in.
  bool get enabled {
    final value = _prefs.get(enabledKey);
    return value is bool ? value : true;
  }

  int? localChanged(SeriesKey series) => ledger.localChanged[series.rawValue];

  ScoreSyncSeen? seen(SeriesKey series, int tracker) => ledger.seen[ScoreSyncLedger.seenKey(series, tracker)];

  Future<void> markLocalChange(SeriesKey series, int at) {
    ledger.localChanged[series.rawValue] = at;
    return _save();
  }

  Future<void> markSeen(SeriesKey series, int tracker, double score, int at) {
    ledger.seen[ScoreSyncLedger.seenKey(series, tracker)] = ScoreSyncSeen(score: score, at: at);
    return _save();
  }

  Future<void> _save() => _prefs.setString(ledgerKey, ledger.encode());
}

/// The two directions (iOS `TrackingManager.personalScoreChanged` and `syncPersonalScores`), over small hooks so the
/// rule can be tested without trackers.
class PersonalScoreSync {
  PersonalScoreSync({
    required this.store,
    required this.isLoggedIn,
    required this.scale,
    required this.update,
    required this.personalScore,
    required this.setPersonalScore,
    required this.tracksOf,
    required this.mangaById,
    int Function()? now,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final ScoreSyncStore store;
  final bool Function(TrackerId tracker) isLoggedIn;
  final MangaScoreScale? Function(TrackerId tracker) scale;
  final Future<TrackRecord> Function(TrackRecord track) update;
  final int? Function(SeriesKey series) personalScore;
  final Future<void> Function(SeriesKey series, int score) setPersonalScore;
  final List<TrackRecord> Function(int mangaId) tracksOf;
  final MangaRecord? Function(int mangaId) mangaById;
  final int Function() _now;

  /// Outgoing: the user set or cleared the personal score on the series page. Sends it to every logged-in tracker the
  /// series is linked to, in each one's scale. Returns whether a tracker changed.
  Future<bool> personalScoreChanged(MangaRecord manga) async {
    final key = SeriesKey.manga(manga);
    await store.markLocalChange(key, _now());
    final id = manga.id;
    if (!store.enabled || id == null || !TrackerId.mangaTrackers.any(isLoggedIn)) return false;
    return _push(personalScore(key), key, tracksOf(id));
  }

  /// Incoming: after a refresh pulled these entries, applies the conflict rule per series. Returns whether anything
  /// changed.
  Future<bool> syncPersonalScores(List<TrackRecord> tracks) async {
    if (!store.enabled) return false;
    final byManga = <int, List<TrackRecord>>{};
    for (final t in tracks) {
      (byManga[t.mangaId] ??= []).add(t);
    }
    var changed = false;
    for (final entry in byManga.entries) {
      final manga = mangaById(entry.key);
      if (manga == null) continue;
      if (await _sync(SeriesKey.manga(manga), entry.value)) changed = true;
    }
    return changed;
  }

  Future<bool> _sync(SeriesKey key, List<TrackRecord> tracks) async {
    final now = _now();
    var toPush = <TrackRecord>[];
    int? took;
    var changed = false;
    for (final track in tracks) {
      final tracker = TrackerId.fromId(track.syncId);
      if (tracker == null || !isLoggedIn(tracker)) continue;
      final trackerScale = scale(tracker);
      if (trackerScale == null) continue;
      final decision = ScoreSyncLogic.decide(
        personal: personalScore(key),
        localChangedAt: store.localChanged(key),
        trackerScore: track.score,
        seen: store.seen(key, track.syncId),
        scale: trackerScale,
      );
      switch (decision) {
        case ScoreInSync() || ScoreKeep():
          await store.markSeen(key, track.syncId, track.score, now);
        case ScoreTakeTracker(:final score):
          await setPersonalScore(key, score);
          await store.markLocalChange(key, now);
          await store.markSeen(key, track.syncId, track.score, now);
          took = track.syncId;
          changed = true;
        case ScorePushLocal():
          toPush.add(track);
      }
    }
    // A score taken from one tracker goes on to the others, so they all agree.
    if (took != null) toPush = [for (final t in tracks) if (t.syncId != took) t];
    if (toPush.isNotEmpty && await _push(personalScore(key), key, toPush)) changed = true;
    return changed;
  }

  /// Sends [score] to each entry's tracker unless it already has it, through the normal entry update. A failure
  /// leaves the ledger as it was, so the next sync sends it again.
  Future<bool> _push(int? score, SeriesKey series, List<TrackRecord> tracks) async {
    var changed = false;
    for (final track in tracks) {
      final tracker = TrackerId.fromId(track.syncId);
      if (tracker == null || !isLoggedIn(tracker)) continue;
      final trackerScale = scale(tracker);
      if (trackerScale == null) continue;
      final target = trackerScale.trackerScore(score);
      if ((track.score - target).abs() < ScoreSyncLogic.tolerance) {
        await store.markSeen(series, track.syncId, target, _now());
        continue;
      }
      try {
        await update(track.copyWith(score: target));
        await store.markSeen(series, track.syncId, target, _now());
        changed = true;
      } catch (_) {
        // Kept for the next sync; errors can echo request details, so nothing is logged.
      }
    }
    return changed;
  }
}
