import 'resilience_rules.dart';

enum GatePhase { idle, hidden, visible, cooldown }

enum GateAction { send, wait, fail, startHidden, showSheet, none, retry, failQueued }

/// The gate's answer to one event. [ids] for [GateAction.retry] and [GateAction.failQueued]; [cooldownUntil] for the
/// latter. A [GateAction.fail] is always `challengeDismissed`.
class GateAnswer {
  const GateAnswer(this.action, {this.ids = const [], this.cooldownUntil});
  final GateAction action;
  final List<String> ids;
  final double? cooldownUntil;
}

/// One host's challenge gate (`README.md` section 3): one check at a time, others queue, a 5-minute cooldown fails
/// fast after a dismissed or unsolved check. Time is passed in as seconds so the rules stay testable.
class ChallengeGate {
  GatePhase _phase = GatePhase.idle;
  double _startedAt = 0;
  double _until = 0;
  List<String> _queue = [];

  GatePhase get phase => _phase;

  void _expire(double t) {
    if (_phase == GatePhase.cooldown && t >= _until) {
      _phase = GatePhase.idle;
      _queue = [];
    }
  }

  GateAnswer _cool(double t) {
    final ids = _queue;
    _phase = GatePhase.cooldown;
    _until = t + ResilienceTimings.dismissCooldownSeconds;
    _queue = [];
    return GateAnswer(GateAction.failQueued, ids: ids, cooldownUntil: _until);
  }

  /// A plain request wants to go out.
  GateAnswer request(String id, double t) {
    _expire(t);
    switch (_phase) {
      case GatePhase.idle:
        return const GateAnswer(GateAction.send);
      case GatePhase.cooldown:
        return const GateAnswer(GateAction.fail);
      case GatePhase.hidden || GatePhase.visible:
        _queue.add(id);
        return const GateAnswer(GateAction.wait);
    }
  }

  /// An answer classified as a challenge; [retried] when it came after a clearance was already granted.
  GateAnswer challenge(String id, double t, {bool retried = false}) {
    _expire(t);
    if (_phase == GatePhase.cooldown) return const GateAnswer(GateAction.fail);
    _queue.add(id);
    if (retried) return _cool(t);
    if (_phase == GatePhase.idle) {
      _phase = GatePhase.hidden;
      _startedAt = t;
      return const GateAnswer(GateAction.startHidden);
    }
    return const GateAnswer(GateAction.wait);
  }

  GateAnswer tick(double t) {
    _expire(t);
    if (_phase == GatePhase.hidden && t - _startedAt >= ResilienceTimings.hiddenAttemptSeconds) {
      _phase = GatePhase.visible;
      return const GateAnswer(GateAction.showSheet);
    }
    return const GateAnswer(GateAction.none);
  }

  /// `challengeSolved` became true, from any WebView.
  GateAnswer cleared(double t) {
    _expire(t);
    final ids = _queue;
    _phase = GatePhase.idle;
    _queue = [];
    return GateAnswer(GateAction.retry, ids: ids);
  }

  /// The user closed the sheet, or it ended still on a check.
  GateAnswer dismissed(double t) {
    _expire(t);
    return _phase == GatePhase.visible ? _cool(t) : const GateAnswer(GateAction.none);
  }
}

/// A gate per host.
class ChallengeGates {
  final _gates = <String, ChallengeGate>{};
  ChallengeGate of(String host) => _gates.putIfAbsent(host.toLowerCase(), ChallengeGate.new);
}
