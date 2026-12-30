import '../js/js_http.dart';

/// One rate-limit rule: [permits] requests per [period], at least [interval] apart, for the URLs [matches] accepts.
/// Mirrors `OkHttpClient.Builder.rateLimit` from keiyoushi `core` and MangaKit's `RateLimitRule`.
class RateLimitRule {
  RateLimitRule({
    required this.permits,
    this.period = const Duration(seconds: 1),
    this.interval = Duration.zero,
    bool Function(Uri url)? matches,
  })  : assert(permits > 0, 'A rate limit needs at least one permit'),
        matches = matches ?? _always;

  /// A rule for requests to [host] or any of its subdomains.
  factory RateLimitRule.host(
    String host, {
    required int permits,
    Duration period = const Duration(seconds: 1),
    Duration interval = Duration.zero,
  }) =>
      RateLimitRule(
        permits: permits,
        period: period,
        interval: interval,
        matches: (url) => url.host == host || url.host.endsWith('.$host'),
      );

  final int permits;
  final Duration period;
  final Duration interval;
  final bool Function(Uri url) matches;

  static bool _always(Uri _) => true;
}

/// Applies a client's rules: the first rule whose matcher accepts the URL, the others are skipped. Each request
/// reserves the earliest slot that keeps both limits and waits until then, so waiting requests are served in order
/// (the [JsRateLimiter] window the JS host uses too).
class RateLimiter {
  RateLimiter(this.rules, {DateTime Function()? now})
      : _windows = [
          for (final rule in rules)
            JsRateLimiter(permits: rule.permits, period: rule.period, interval: rule.interval, now: now),
        ];

  final List<RateLimitRule> rules;
  final List<JsRateLimiter> _windows;

  /// Waits until [url] may be requested; returns at once when no rule matches.
  Future<void> acquire(Uri url) async {
    for (var i = 0; i < rules.length; i++) {
      if (rules[i].matches(url)) return _windows[i].acquire();
    }
  }
}
