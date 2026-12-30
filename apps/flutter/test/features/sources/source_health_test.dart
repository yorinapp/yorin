import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/source_health.dart';

SourceOutcome ok(DateTime at) => SourceOutcome(date: at, operation: SourceOperation.browse);
SourceOutcome fail(DateTime at, [SourceErrorKind kind = SourceErrorKind.network]) =>
    SourceOutcome(date: at, operation: SourceOperation.libraryUpdate, error: kind, message: 'x');

SourceHealthRecord record(List<SourceOutcome> outcomes) =>
    outcomes.fold(const SourceHealthRecord(), (r, o) => r.appended(o));

void main() {
  final now = DateTime(2026, 12, 15, 12);

  test('no outcomes is unknown, successes healthy', () {
    expect(SourceHealthLogic.status(null), SourceHealthStatus.unknown);
    expect(SourceHealthLogic.status(record([ok(now), ok(now)])), SourceHealthStatus.healthy);
  });

  test('one failure is degraded, two in a row failing, over a week dead', () {
    expect(SourceHealthLogic.status(record([ok(now), fail(now)]), now: now), SourceHealthStatus.degraded);
    expect(SourceHealthLogic.status(record([fail(now), fail(now)]), now: now), SourceHealthStatus.failing);
    final old = now.subtract(const Duration(days: 8));
    expect(SourceHealthLogic.status(record([fail(old), fail(now)]), now: now), SourceHealthStatus.dead);
  });

  test('a failed health check that a later real request outdates no longer counts', () {
    SourceOutcome check(DateTime at) =>
        SourceOutcome(date: at, operation: SourceOperation.healthCheck, error: SourceErrorKind.http(404), message: 'x');
    final later = now.add(const Duration(minutes: 1));
    // At the same moment the real success wins (iOS `<=`).
    expect(SourceHealthLogic.status(record([ok(now), check(now)]), now: now), SourceHealthStatus.healthy);
    expect(SourceHealthLogic.status(record([check(now), ok(later)]), now: now), SourceHealthStatus.healthy);
    // Only the checks the success is later than: a check after it still counts, and a real failure always does.
    expect(SourceHealthLogic.status(record([ok(now), check(later)]), now: now), SourceHealthStatus.degraded);
    expect(SourceHealthLogic.status(record([check(now), ok(later), fail(later)]), now: now), SourceHealthStatus.degraded);
    expect(SourceHealthLogic.status(record([check(now), check(now)]), now: now), SourceHealthStatus.failing);
  });

  test('a Cloudflare check on the last request needs the user', () {
    expect(
      SourceHealthLogic.status(record([ok(now), fail(now, SourceErrorKind.cloudflare)]), now: now),
      SourceHealthStatus.needsCloudflare,
    );
  });

  test('a third of recent requests failing is degraded even after a success', () {
    // As iOS frequentFailuresAreDegradedEvenAfterASuccess: 2 of the last 6 failed (a third of the window).
    final list = [ok(now), fail(now), ok(now), fail(now), ok(now), ok(now)];
    expect(SourceHealthLogic.status(record(list), now: now), SourceHealthStatus.degraded);
  });

  test('a record keeps the last 20 outcomes and notes the first failure since the last success', () {
    final r = record([for (var i = 0; i < 25; i++) ok(now), fail(now), fail(now.add(const Duration(hours: 1)))]);
    expect(r.outcomes.length, SourceHealthRecord.keptOutcomes);
    expect(r.failureStreak, 2);
    expect(r.failingSince, now);
    expect(SourceHealthLogic.errorSummary(r), 'Network error · Library update');
  });

  test('the record round-trips through JSON', () {
    final r = record([ok(now), fail(now, SourceErrorKind.http(503))]);
    final back = SourceHealthRecord.fromJson(r.toJson());
    expect(back.outcomes.last.error, SourceErrorKind.http(503));
    expect(back.lastSuccess, r.lastSuccess);
    expect(SourceHealthLogic.errorSummary(back), 'HTTP 503 · Library update');
  });

  test('error classification', () {
    expect(SourceErrorKind.classify(StateError('Cloudflare check')), SourceErrorKind.cloudflare);
    expect(SourceErrorKind.classify(Exception('connection refused')), SourceErrorKind.network);
    expect(SourceErrorKind.classify(Exception('boom')), SourceErrorKind.other);
  });

  test('the health sentence and the page summary', () {
    expect(SourceHealthLine.of(status: SourceHealthStatus.healthy).text, 'Working');
    expect(SourceHealthLine.of(status: SourceHealthStatus.healthy, hasUpdate: true).text, 'Update ready');
    final bad = SourceHealthLine.of(status: SourceHealthStatus.failing, reason: 'HTTP 503 · Browsing');
    expect(bad.text, 'Not loading · HTTP 503 · Browsing');
    expect(bad.action, HealthAction.retry);
    expect(SourceHealthLine.of(status: SourceHealthStatus.unknown), same(SourceHealthLine.none));
    expect(SourceHealthLogic.summary(installed: 0, problems: 0), 'Nothing installed yet');
    expect(SourceHealthLogic.summary(installed: 23, problems: 1), '23 installed · all working but 1');
    expect(SourceHealthLogic.summary(installed: 23, problems: 3), '23 installed · 3 need a look');
  });
}
