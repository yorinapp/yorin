import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/rate_limit.dart';
import 'package:yorin/sources/runtime/source_ids.dart';

void main() {
  test('host rules match the host and its subdomains only', () {
    final rule = RateLimitRule.host('example.org', permits: 1);
    expect(rule.matches(Uri.parse('https://example.org/')), isTrue);
    expect(rule.matches(Uri.parse('https://img.example.org/')), isTrue);
    expect(rule.matches(Uri.parse('https://notexample.org/')), isFalse);
  });

  test('requests past the permits wait for the period', () async {
    final limiter = RateLimiter([RateLimitRule(permits: 2, period: const Duration(milliseconds: 200))]);
    final url = Uri.parse('https://example.org/');
    final watch = Stopwatch()..start();
    await limiter.acquire(url);
    await limiter.acquire(url);
    expect(watch.elapsedMilliseconds, lessThan(150));
    await limiter.acquire(url);
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(150));
  });

  test('unmatched URLs are not limited', () async {
    final limiter = RateLimiter([RateLimitRule.host('a.org', permits: 1, period: const Duration(seconds: 5))]);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 5; i++) {
      await limiter.acquire(Uri.parse('https://b.org/'));
    }
    expect(watch.elapsedMilliseconds, lessThan(500));
  });

  test('md5 source ids are positive 63-bit numbers', () {
    expect(md5SourceId('suwayomi/http://192.168.1.20:4567/sample-user'), 1205204917553230240);
  });
}
