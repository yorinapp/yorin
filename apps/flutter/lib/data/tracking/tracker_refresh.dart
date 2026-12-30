/// Two-way sync's reading half, ported from iOS `TrackerRefresh.swift`: pulls each linked entry from its tracker and
/// merges it into the local one, with a limiter that keeps a whole-library refresh inside AniList's 90 requests a
/// minute and does not hammer the others.
library;

import 'dart:async';

import '../db/records.dart';
import 'tracker_id.dart';
import 'tracker_models.dart';

/// Caps how many requests run at once per tracker and spaces out their starts.
class TrackerRequestLimiter {
  TrackerRequestLimiter({this.maxConcurrent = 2, this.spacing = const Duration(milliseconds: 700)});

  final int maxConcurrent;
  final Duration spacing;
  final Map<int, int> _running = {};
  final Map<int, List<Completer<void>>> _waiting = {};
  final Map<int, DateTime> _nextStart = {};

  /// Waits for a free slot for [key] (a tracker id), then for its turn to start.
  Future<void> acquire(int key) async {
    if ((_running[key] ?? 0) < maxConcurrent) {
      _running[key] = (_running[key] ?? 0) + 1;
    } else {
      final turn = Completer<void>();
      (_waiting[key] ??= []).add(turn);
      // `release` hands its slot straight to the first waiter.
      await turn.future;
    }
    if (spacing == Duration.zero) return;
    final now = DateTime.now();
    final previous = _nextStart[key];
    final start = previous != null && previous.isAfter(now) ? previous : now;
    _nextStart[key] = start.add(spacing);
    if (start.isAfter(now)) await Future<void>.delayed(start.difference(now));
  }

  void release(int key) {
    final queue = _waiting[key];
    if (queue != null && queue.isNotEmpty) {
      queue.removeAt(0).complete();
    } else {
      _running[key] = ((_running[key] ?? 1) - 1).clamp(0, maxConcurrent);
    }
  }
}

class RefreshReport {
  /// Every entry as stored after the refresh, changed or not.
  final List<TrackRecord> tracks = [];

  /// Entries whose local copy changed.
  int changed = 0;

  /// Trackers sent local progress they were behind on.
  final List<TrackerId> pushed = [];

  /// Trackers whose login was rejected during the refresh.
  final Set<TrackerId> expired = {};

  /// Trackers that failed for another reason.
  final Set<TrackerId> failed = {};
}

/// Pulls tracker entries and merges them into the local ones. The network, the tracker calls and the database are
/// passed in, so tests run it against fakes.
class TrackRefresher {
  TrackRefresher({
    required this.limiter,
    required this.isAvailable,
    required this.fetch,
    required this.push,
    required this.save,
  });

  /// After this many failures in a row a tracker is skipped for the rest of the run, so a tracker that is down does
  /// not cost a timeout per manga.
  static const failureLimit = 3;

  final TrackerRequestLimiter limiter;
  final bool Function(TrackerId tracker) isAvailable;
  final Future<TrackRecord?> Function(TrackRecord track) fetch;
  final Future<void> Function(TrackRecord track) push;
  final Future<void> Function(TrackRecord track) save;
  final Map<TrackerId, int> _failures = {};

  Future<RefreshReport> refresh(List<TrackRecord> tracks) async {
    final outcomes = await Future.wait([for (final t in tracks) _refreshOne(t)]);
    final report = RefreshReport();
    for (final o in outcomes) {
      report.tracks.add(o.track);
      if (o.updated) {
        report.changed++;
        if (o.pushed && o.tracker != null) report.pushed.add(o.tracker!);
      }
      if (o.expired && o.tracker != null) report.expired.add(o.tracker!);
      if (o.failed && o.tracker != null) report.failed.add(o.tracker!);
    }
    return report;
  }

  Future<_Outcome> _refreshOne(TrackRecord local) async {
    final tracker = TrackerId.fromId(local.syncId);
    if (tracker == null || !tracker.isAvailable) return _Outcome(local);
    await limiter.acquire(tracker.id);
    try {
      return await _refreshAcquired(local, tracker);
    } finally {
      limiter.release(tracker.id);
    }
  }

  Future<_Outcome> _refreshAcquired(TrackRecord local, TrackerId tracker) async {
    // Checked after waiting for the slot: an earlier request may have found the login expired.
    if (!isAvailable(tracker) || (_failures[tracker] ?? 0) >= failureLimit) return _Outcome(local);
    try {
      final remote = await fetch(local);
      // Not on the tracker's list any more: keep the local copy, send nothing.
      if (remote == null) return _Outcome(local);
      _failures[tracker] = 0;
      final result = TrackMerge.merge(local: local, remote: remote);
      if (!result.changes(local)) return _Outcome(local);
      await save(result.merged);
      final pushing = result.push;
      if (pushing != null) {
        try {
          await push(pushing);
        } on Object catch (error) {
          // Kept locally with its progress, so the next refresh tries again.
          return _classify(error, result.merged, tracker) ?? _Outcome(result.merged, updated: true);
        }
      }
      return _Outcome(result.merged, tracker: tracker, updated: true, pushed: pushing != null);
    } on Object catch (error) {
      return _classify(error, local, tracker) ?? _Outcome(local);
    }
  }

  /// Sorts a failure; null when it is not one worth reporting (logged out meanwhile).
  _Outcome? _classify(Object error, TrackRecord track, TrackerId tracker) {
    if (error is TrackerException) {
      if (error.kind == TrackerErrorKind.loginExpired) {
        _failures[tracker] = failureLimit;
        return _Outcome(track, tracker: tracker, expired: true);
      }
      if (error.kind == TrackerErrorKind.notLoggedIn) return null;
    }
    _failures[tracker] = (_failures[tracker] ?? 0) + 1;
    return _Outcome(track, tracker: tracker, failed: true);
  }
}

class _Outcome {
  _Outcome(this.track, {this.tracker, this.updated = false, this.pushed = false, this.expired = false, this.failed = false});
  final TrackRecord track;
  final TrackerId? tracker;
  final bool updated;
  final bool pushed;
  final bool expired;
  final bool failed;
}
