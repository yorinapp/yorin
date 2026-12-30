import 'resilience_rules.dart';

enum RequestKind { browse, download }

enum PauseAction { send, waitUntil, fail, done, retryAt }

class PauseAnswer {
  const PauseAnswer(this.action, {this.at, this.pausedUntil, this.seconds});
  final PauseAction action;

  /// [PauseAction.waitUntil] and [PauseAction.retryAt]: when, in the caller's seconds.
  final double? at;

  /// [PauseAction.fail]: the end of the pause and the whole seconds left (the "Try again in N s" text).
  final double? pausedUntil;
  final int? seconds;
}

/// One host's rate-limit pause (`README.md` section 4).
class RatePause {
  double? _until;

  double? get pausedUntil => _until;

  PauseAnswer _fail(double t) =>
      PauseAnswer(PauseAction.fail, pausedUntil: _until, seconds: (_until! - t).ceil());

  PauseAnswer request(RequestKind kind, double t) {
    final until = _until;
    if (until == null || t >= until) return const PauseAnswer(PauseAction.send);
    return kind == RequestKind.download ? PauseAnswer(PauseAction.waitUntil, at: until) : _fail(t);
  }

  /// [outcome] is the classified answer (its body does not matter here); [attempt] counts from 1.
  PauseAnswer response(RequestKind kind, int attempt, ResponseOutcome outcome, double t) {
    if (outcome.kind != OutcomeKind.rateLimited) return const PauseAnswer(PauseAction.done);
    final until = t + outcome.retryAfterSeconds!;
    _until = _until == null || until > _until! ? until : _until;
    if (kind == RequestKind.download && attempt <= ResilienceTimings.downloadRetriesAfterPause) {
      return PauseAnswer(PauseAction.retryAt, at: _until);
    }
    return _fail(t);
  }
}

class RatePauses {
  final _pauses = <String, RatePause>{};
  RatePause of(String host) => _pauses.putIfAbsent(host.toLowerCase(), RatePause.new);
}
