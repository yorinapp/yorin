import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/resilience/challenge_gate.dart';
import 'package:yorin/domain/resilience/rate_pause.dart';
import 'package:yorin/domain/resilience/resilience_rules.dart';

const _dir = '../../contracts/fixtures/sources/resilience';

Map<String, Object?> _load(String name) => jsonDecode(File('$_dir/$name').readAsStringSync()) as Map<String, Object?>;

List<Map<String, Object?>> _cases(Map<String, Object?> file) => (file['cases']! as List).cast<Map<String, Object?>>();

Map<String, String> _headers(Object? raw) => {
      for (final e in ((raw as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    };

void main() {
  test('timings match timings.json', () {
    final t = _load('timings.json');
    expect(ResilienceTimings.hiddenAttemptSeconds, t['hiddenAttemptSeconds']);
    expect(ResilienceTimings.dismissCooldownSeconds, t['dismissCooldownSeconds']);
    expect(ResilienceTimings.defaultRetryAfterSeconds, t['defaultRetryAfterSeconds']);
    expect(ResilienceTimings.minRetryAfterSeconds, t['minRetryAfterSeconds']);
    expect(ResilienceTimings.maxRetryAfterSeconds, t['maxRetryAfterSeconds']);
    expect(ResilienceTimings.downloadRetriesAfterPause, t['downloadRetriesAfterPause']);
    expect(ResilienceTimings.bodySniffBytes, t['bodySniffBytes']);
  });

  group('classify', () {
    final file = _load('classify-cases.json');
    final now = DateTime.parse(file['now']! as String);
    for (final c in _cases(file)) {
      test('${c['name']}', () {
        final outcome = classify(
          status: c['status']! as int,
          headers: _headers(c['headers']),
          body: c['body']! as String,
          now: now,
        );
        final expected = c['expected']! as Map<String, Object?>;
        expect(outcome.kind.name, expected['kind']);
        expect(outcome.retryAfterSeconds, expected['retryAfterSeconds']);
        expect(outcome.status, expected['status']);
      });
    }
  });

  group('challengeSolved', () {
    final file = _load('solved-cases.json');
    for (final c in _cases(file)) {
      test('${c['name']}', () {
        final cookies = [
          for (final k in (c['cookies']! as List).cast<Map<String, Object?>>())
            ClearanceCookie(
              name: k['name']! as String,
              value: k['value']! as String,
              domain: k['domain']! as String,
              expires: k['expires'] as num?,
            ),
        ];
        expect(
          challengeSolved(cookies, Uri.parse(c['url']! as String), before: c['before'] as String?, now: file['now']! as num),
          c['expected'],
        );
      });
    }
  });

  group('gate', () {
    for (final c in _cases(_load('gate-cases.json'))) {
      test('${c['name']}', () {
        final gates = ChallengeGates();
        for (final e in (c['events']! as List).cast<Map<String, Object?>>()) {
          final gate = gates.of(e['host']! as String);
          final t = (e['t']! as num).toDouble();
          final id = e['id'] as String? ?? '';
          final answer = switch (e['op']) {
            'request' => gate.request(id, t),
            'challenge' => gate.challenge(id, t, retried: e['retried'] == true),
            'tick' => gate.tick(t),
            'cleared' => gate.cleared(t),
            'dismissed' || 'unsolved' => gate.dismissed(t),
            final op => throw StateError('op $op'),
          };
          final expected = e['expected']! as Map<String, Object?>;
          final where = '${c['name']} @$t';
          expect(answer.action.name, expected['action'] == 'fail' ? 'fail' : expected['action'], reason: where);
          if (expected.containsKey('ids')) expect(answer.ids, expected['ids'], reason: where);
          if (expected.containsKey('cooldownUntil')) expect(answer.cooldownUntil, expected['cooldownUntil'], reason: where);
        }
      });
    }
  });

  group('rate limit pause', () {
    for (final c in _cases(_load('rate-limit-cases.json'))) {
      test('${c['name']}', () {
        final pauses = RatePauses();
        for (final e in (c['events']! as List).cast<Map<String, Object?>>()) {
          final pause = pauses.of(e['host']! as String);
          final t = (e['t']! as num).toDouble();
          final kind = e['kind'] == 'download' ? RequestKind.download : RequestKind.browse;
          final answer = e['op'] == 'request'
              ? pause.request(kind, t)
              : pause.response(
                  kind,
                  e['attempt']! as int,
                  classify(status: e['status']! as int, headers: _headers(e['headers']), body: '', now: DateTime.utc(1970)),
                  t,
                );
          final expected = e['expected']! as Map<String, Object?>;
          final where = '${c['name']} @$t';
          expect(answer.action.name, expected['action'], reason: where);
          if (expected.containsKey('at')) expect(answer.at, expected['at'], reason: where);
          if (expected.containsKey('until')) expect(answer.at, expected['until'], reason: where);
          if (expected.containsKey('pausedUntil')) expect(answer.pausedUntil, expected['pausedUntil'], reason: where);
          if (expected.containsKey('message')) {
            expect(answer.seconds, (expected['message']! as Map)['seconds'], reason: where);
          }
        }
      });
    }
  });

  group('listState', () {
    for (final c in _cases(_load('empty-cases.json'))) {
      test('${c['name']}', () {
        final state = listState(page: c['page']! as int, itemCount: c['itemCount']! as int, hasSite: c['hasSite']! as bool);
        final expected = c['expected']! as Map<String, Object?>;
        expect(state.kind.name, expected['state']);
        expect(state.actions.map((a) => a.name).toList(), expected['actions']);
        expect(state.hintKey, expected['hint']);
      });
    }
  });
}
