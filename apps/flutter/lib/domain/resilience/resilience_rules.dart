/// The pure source-resilience rules of `contracts/fixtures/sources/resilience` (README.md): classify an answer,
/// decide whether a WebView solved a check, and pick the state of a list. No Flutter, no I/O.
library;

/// The numbers every platform shares (`timings.json`).
abstract final class ResilienceTimings {
  static const hiddenAttemptSeconds = 10;
  static const dismissCooldownSeconds = 300;
  static const defaultRetryAfterSeconds = 30;
  static const minRetryAfterSeconds = 1;
  static const maxRetryAfterSeconds = 300;
  static const downloadRetriesAfterPause = 1;
  static const bodySniffBytes = 16384;
}

enum OutcomeKind { ok, challenge, blocked, rateLimited, httpError }

/// What an answer means. [retryAfterSeconds] is set for [OutcomeKind.rateLimited], [status] for
/// [OutcomeKind.httpError].
class ResponseOutcome {
  const ResponseOutcome(this.kind, {this.retryAfterSeconds, this.status});
  final OutcomeKind kind;
  final int? retryAfterSeconds;
  final int? status;

  @override
  bool operator ==(Object other) =>
      other is ResponseOutcome &&
      other.kind == kind &&
      other.retryAfterSeconds == retryAfterSeconds &&
      other.status == status;

  @override
  int get hashCode => Object.hash(kind, retryAfterSeconds, status);

  @override
  String toString() => 'ResponseOutcome($kind, retryAfter: $retryAfterSeconds, status: $status)';
}

const _checkMarks = ['just a moment', 'cf-chl', 'challenge-platform', 'turnstile'];
const _blockMarks = [
  'sorry, you have been blocked',
  'you are unable to access',
  'cf-error-details',
  'error code: 1020',
  'access denied | ',
];
const _challengeStatuses = {403, 429, 503};

String? _header(Map<String, String> headers, String name) {
  for (final MapEntry(:key, :value) in headers.entries) {
    if (key.toLowerCase() == name) return value.trim();
  }
  return null;
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
final _httpDate = RegExp(r'^[A-Za-z]{3}, (\d{2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$');

/// `Retry-After` as seconds: digits, or an HTTP-date relative to [now]; anything else 30; clamped to 1...300.
int retryAfterSeconds(String? value, DateTime now) {
  var seconds = ResilienceTimings.defaultRetryAfterSeconds;
  final v = value?.trim();
  if (v != null) {
    if (RegExp(r'^\d+$').hasMatch(v)) {
      seconds = int.tryParse(v) ?? ResilienceTimings.maxRetryAfterSeconds;
    } else if (_httpDate.firstMatch(v) case final m?) {
      final month = _months.indexOf(m.group(2)!.toLowerCase());
      if (month >= 0) {
        final at = DateTime.utc(
          int.parse(m.group(3)!),
          month + 1,
          int.parse(m.group(1)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
          int.parse(m.group(6)!),
        );
        seconds = (at.difference(now.toUtc()).inMilliseconds / 1000).ceil();
      }
    }
  }
  return seconds.clamp(ResilienceTimings.minRetryAfterSeconds, ResilienceTimings.maxRetryAfterSeconds);
}

/// `classify(response)`: [body] is the start of the body as text (only the first `bodySniffBytes` count).
ResponseOutcome classify({
  required int status,
  required Map<String, String> headers,
  required String body,
  required DateTime now,
}) {
  if (status >= 100 && status < 400) return const ResponseOutcome(OutcomeKind.ok);
  // Cloudflare's origin errors (520 to 527): the site is down. Their pages carry `cf-error-details` like a refusal.
  if (status >= 520 && status <= 527) return ResponseOutcome(OutcomeKind.httpError, status: status);
  final head = (body.length > ResilienceTimings.bodySniffBytes ? body.substring(0, ResilienceTimings.bodySniffBytes) : body)
      .toLowerCase();
  final checkMark = _checkMarks.any(head.contains);
  final blockPage = !checkMark && _blockMarks.any(head.contains);
  final mitigated = _header(headers, 'cf-mitigated')?.toLowerCase() == 'challenge';
  if (_challengeStatuses.contains(status) && mitigated) return const ResponseOutcome(OutcomeKind.challenge);
  if (blockPage) return const ResponseOutcome(OutcomeKind.blocked);
  if (_challengeStatuses.contains(status) && checkMark) return const ResponseOutcome(OutcomeKind.challenge);
  if ((status == 403 || status == 503) &&
      (_header(headers, 'server')?.toLowerCase().contains('cloudflare') ?? false) &&
      (_header(headers, 'content-type')?.toLowerCase().contains('text/html') ?? false)) {
    return const ResponseOutcome(OutcomeKind.challenge);
  }
  final retryAfter = _header(headers, 'retry-after');
  if (status == 429 || (status == 503 && retryAfter != null)) {
    return ResponseOutcome(OutcomeKind.rateLimited, retryAfterSeconds: retryAfterSeconds(retryAfter, now));
  }
  return ResponseOutcome(OutcomeKind.httpError, status: status);
}

/// A cookie as the WebView holds it, for [challengeSolved]. [expires] is Unix seconds; null for a session cookie.
class ClearanceCookie {
  const ClearanceCookie({required this.name, required this.value, required this.domain, this.expires});
  final String name;
  final String value;
  final String domain;
  final num? expires;
}

/// Whether some `cf_clearance` is new (differs from [before]), unexpired and covers [url]'s host.
bool challengeSolved(Iterable<ClearanceCookie> cookies, Uri url, {String? before, required num now}) {
  final host = url.host.toLowerCase();
  return cookies.any((c) {
    if (c.name != 'cf_clearance' || c.value.isEmpty || c.value == before) return false;
    if (c.expires != null && c.expires! <= now) return false;
    var domain = c.domain.toLowerCase();
    if (domain.startsWith('.')) domain = domain.substring(1);
    return host == domain || host.endsWith('.$domain');
  });
}

enum ListStateKind { results, emptyFirstPage, empty, endOfList }

enum ListAction { retry, openInWebView }

class ListState {
  const ListState(this.kind, this.actions, {this.hintKey});
  final ListStateKind kind;
  final List<ListAction> actions;

  /// A text key (`source.empty.checkInWebView`), when the state shows a hint.
  final String? hintKey;
}

/// What to show for browse, search and latest when the load did not throw.
ListState listState({required int page, required int itemCount, required bool hasSite}) {
  if (itemCount > 0) return const ListState(ListStateKind.results, []);
  if (page > 1) return const ListState(ListStateKind.endOfList, []);
  return hasSite
      ? const ListState(
          ListStateKind.emptyFirstPage,
          [ListAction.retry, ListAction.openInWebView],
          hintKey: 'source.empty.checkInWebView',
        )
      : const ListState(ListStateKind.empty, [ListAction.retry]);
}
