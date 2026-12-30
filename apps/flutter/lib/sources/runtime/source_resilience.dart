import 'dart:async';
import 'dart:convert';

import '../../domain/resilience/challenge_gate.dart';
import '../../domain/resilience/rate_pause.dart';
import '../../domain/resilience/resilience_rules.dart';
import '../../domain/resilience/resilient_call.dart';
import '../../l10n/l10n.dart';
import 'browser_state.dart';
import 'challenge.dart';
import 'http_models.dart';
import 'cookie_store.dart';

export '../../domain/resilience/rate_pause.dart' show RequestKind;
export '../../domain/resilience/resilient_call.dart';

/// The site asked the app to slow down ([seconds] left of the host's pause).
class SourceRateLimitedException implements Exception {
  const SourceRateLimitedException(this.url, this.seconds);
  final Uri url;
  final int seconds;

  @override
  String toString() => currentL10n().coreSourceRateLimited(seconds);
}

/// The site refuses the app's network; no check can be passed.
class SourceBlockedException implements Exception {
  const SourceBlockedException(this.url);
  final Uri url;

  @override
  String toString() => currentL10n().coreSourceBlocked;
}

/// A site check was closed or did not pass, and the host is in its 5 minute cooldown. It is an
/// [HttpChallengeException], so the screens' "Open in WebView" button works unchanged.
class ChallengeDismissedException extends HttpChallengeException {
  const ChallengeDismissedException(super.url);

  @override
  String toString() =>
      currentL10n().coreSourceChallengeDismissed(url.host.isEmpty ? currentL10n().coreTheSite : url.host);
}

/// A hidden WebView that loads [url] with [userAgent] and waits for a new `cf_clearance`, up to [timeout]. When it
/// gets one, it has already copied the WebView's cookies and its real User-Agent to the sources.
abstract interface class HiddenChallengeSolver {
  Future<bool> attempt(Uri url, {required String userAgent, required Duration timeout});
}

/// The shared rules for source HTTP: [classify], the per-host [ChallengeGate] and [RatePause] (all in
/// `lib/domain/resilience`, run against `contracts/fixtures/sources/resilience`), and the async work around them.
class SourceResilience implements ResilientCaller {
  SourceResilience({this.hidden, this.sheet, this.cookies, this.userAgents, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        _epoch = (clock ?? DateTime.now)();

  /// What the app uses; the app attaches the WebView solvers at start.
  static final shared = SourceResilience();

  HiddenChallengeSolver? hidden;
  ChallengeSolver? sheet;
  CookieStore? cookies;
  WebViewUserAgents? userAgents;

  final DateTime Function() _clock;
  final DateTime _epoch;
  final _gates = ChallengeGates();
  final _pauses = RatePauses();
  final _waiters = <String, Completer<void>>{};
  var _nextId = 0;

  double get _now => _clock().difference(_epoch).inMicroseconds / 1e6;

  String _newId(String host) => '$host#${_nextId++}';

  /// Waits for the host to be free to send: fails fast in a pause or a cooldown, waits out another request's check.
  Future<void> beforeRequest(Uri url, RequestKind kind) async {
    final host = url.host;
    final pause = _pauses.of(host).request(kind, _now);
    switch (pause.action) {
      case PauseAction.fail:
        throw SourceRateLimitedException(url, pause.seconds!);
      case PauseAction.waitUntil:
        await Future<void>.delayed(Duration(milliseconds: ((pause.at! - _now) * 1000).ceil().clamp(0, 600000)));
      default:
        break;
    }
    final id = _newId(host);
    final answer = _gates.of(host).request(id, _now);
    switch (answer.action) {
      case GateAction.fail:
        throw ChallengeDismissedException(url);
      case GateAction.wait:
        await _waiter(id).future;
      default:
        break;
    }
  }

  Completer<void> _waiter(String id) => _waiters.putIfAbsent(id, Completer<void>.new);

  void _release(GateAnswer answer, Uri url) {
    switch (answer.action) {
      case GateAction.retry:
        for (final id in answer.ids) {
          _waiters.remove(id)?.complete();
        }
      case GateAction.failQueued:
        for (final id in answer.ids) {
          final waiter = _waiters.remove(id);
          if (waiter != null && !waiter.isCompleted) {
            waiter.future.ignore();
            waiter.completeError(ChallengeDismissedException(url));
          }
        }
      default:
        break;
    }
  }

  /// A check answered. Returns once the host is cleared (retry the request once, with [retried] true if it meets the
  /// check again); throws [ChallengeDismissedException] when the user closed the sheet, the check did not pass, or
  /// the host is in its cooldown.
  Future<void> handleChallenge(
    Uri url, {
    required String userAgent,
    bool retried = false,
    ChallengeSolver? sheet,
    CookieStore? cookies,
    WebViewUserAgents? userAgents,
  }) async {
    final host = url.host;
    final gate = _gates.of(host);
    final id = _newId(host);
    final waiter = _waiter(id);
    final answer = gate.challenge(id, _now, retried: retried);
    switch (answer.action) {
      case GateAction.fail:
        _waiters.remove(id);
        throw ChallengeDismissedException(url);
      case GateAction.startHidden:
        unawaited(_solve(
          url,
          userAgent,
          sheet ?? this.sheet,
          cookies ?? this.cookies,
          userAgents ?? this.userAgents,
        ));
      default:
        _release(answer, url);
    }
    await waiter.future;
  }

  Future<void> _solve(Uri url, String userAgent, ChallengeSolver? sheet, CookieStore? cookies, WebViewUserAgents? agents) async {
    final gate = _gates.of(url.host);
    final started = _now;
    var solved = false;
    try {
      final hidden = this.hidden;
      if (hidden != null) {
        solved = await hidden.attempt(
          url,
          userAgent: userAgent,
          timeout: const Duration(seconds: ResilienceTimings.hiddenAttemptSeconds),
        );
      }
    } on Object {
      solved = false;
    }
    if (solved) {
      _release(gate.cleared(_now), url);
      return;
    }
    // The hidden attempt ran its 10 s (or there is none): the sheet shows now, if the gate says so.
    final tick = gate.tick(started + ResilienceTimings.hiddenAttemptSeconds);
    if (tick.action != GateAction.showSheet) return;
    var passed = false;
    try {
      if (sheet != null && cookies != null) {
        passed = await sheet.solve(url, userAgent: userAgent, cookies: cookies, userAgents: agents);
      }
    } on Object {
      passed = false;
    }
    _release(passed ? gate.cleared(_now) : gate.dismissed(_now), url);
  }

  /// The user passed the check in a WebView of their own (Open in WebView): the host is clear.
  void markCleared(String host) {
    final answer = _gates.of(host).cleared(_now);
    _release(answer, Uri(scheme: 'https', host: host));
  }

  /// The pause rule for an answer; throws [SourceRateLimitedException] unless a download may retry (returns the
  /// seconds to wait before it does).
  Duration? _afterResponse(Uri url, RequestKind kind, int attempt, ResponseOutcome outcome, {required bool throwOnFailure}) {
    final answer = _pauses.of(url.host).response(kind, attempt, outcome, _now);
    switch (answer.action) {
      case PauseAction.retryAt:
        return Duration(milliseconds: ((answer.at! - _now) * 1000).ceil().clamp(0, 600000));
      case PauseAction.fail:
        if (throwOnFailure) throw SourceRateLimitedException(url, answer.seconds!);
        return null;
      default:
        return null;
    }
  }

  /// Classifies [view] (the body is read as text from its first bytes).
  ResponseOutcome outcomeOf(ResponseView view) => classify(
        status: view.status,
        headers: view.headers,
        body: utf8.decode(
          view.body.length > ResilienceTimings.bodySniffBytes ? view.body.sublist(0, ResilienceTimings.bodySniffBytes) : view.body,
          allowMalformed: true,
        ),
        now: _clock().toUtc(),
      );

  /// Records an answer the HTTP client handled itself ([SourceHttpClient]): the pause for a rate limit. Returns how
  /// long a download waits before its one retry, or null.
  Duration? afterResponse(Uri url, RequestKind kind, int attempt, ResponseOutcome outcome, {bool throwOnFailure = true}) =>
      _afterResponse(url, kind, attempt, outcome, throwOnFailure: throwOnFailure);

  @override
  Future<R> call<R>(
    Uri url,
    RequestKind kind,
    Future<R> Function(String? browserUserAgent) send,
    ResponseView Function(R response) view, {
    String userAgent = '',
    bool throwOnFailure = true,
  }) async {
    var attempt = 1;
    var retriedChallenge = false;
    String? browserUserAgent;
    while (true) {
      await beforeRequest(url, kind);
      final response = await send(browserUserAgent);
      final outcome = outcomeOf(view(response));
      switch (outcome.kind) {
        case OutcomeKind.ok || OutcomeKind.httpError:
          return response;
        case OutcomeKind.blocked:
          if (throwOnFailure) throw SourceBlockedException(url);
          return response;
        case OutcomeKind.rateLimited:
          final wait = _afterResponse(url, kind, attempt, outcome, throwOnFailure: throwOnFailure);
          if (wait == null) return response;
          await Future<void>.delayed(wait);
          attempt++;
        case OutcomeKind.challenge:
          if (sheet == null && hidden == null) return response;
          await handleChallenge(url, userAgent: userAgent, retried: retriedChallenge);
          retriedChallenge = true;
          browserUserAgent = userAgents?.userAgent(url.host);
      }
    }
  }
}
