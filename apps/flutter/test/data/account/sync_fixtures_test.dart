import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_json.dart';
import 'package:yorin/data/account/cloud_row.dart';
import 'package:yorin/data/account/setup/setup_key.dart';
import 'package:yorin/data/account/setup/setup_row.dart';

Map<String, Object?> _fixture(String name) =>
    jsonDecode(File('../../contracts/fixtures/sync/$name').readAsStringSync()) as Map<String, Object?>;

void main() {
  group('merge-cases.json', () {
    for (final raw in _fixture('merge-cases.json')['cases']! as List) {
      final c = raw as JsonMap;
      test(c['name'] as String, () {
        final table = CloudTable.fromName(c['table'] as String)!;
        final local = c['local'] == null ? null : CloudRow.fromJson(table, c['local'] as JsonMap);
        final incoming = CloudRow.fromJson(table, c['incoming'] as JsonMap)!;
        expect(CloudMerge.incomingWins(local, incoming), c['expect'] == 'incoming');
      });
    }
  });

  group('novel-merge-cases.json', () {
    for (final raw in _fixture('novel-merge-cases.json')['cases']! as List) {
      final c = raw as JsonMap;
      if (c['expect'] is! String || c['incoming'] is! Map) continue;
      test(c['name'] as String, () {
        final table = CloudTable.fromName(c['table'] as String)!;
        final local = c['local'] == null ? null : CloudRow.fromJson(table, c['local'] as JsonMap);
        final incoming = CloudRow.fromJson(table, c['incoming'] as JsonMap)!;
        expect(CloudMerge.incomingWins(local, incoming), c['expect'] == 'incoming');
      });
    }
  });

  group('setup-merge-cases.json', () {
    for (final raw in _fixture('setup-merge-cases.json')['cases']! as List) {
      final c = raw as JsonMap;
      test(c['name'] as String, () {
        final local = c['local'] == null ? null : SetupRow.fromJson(c['local'] as JsonMap);
        final incoming = SetupRow.fromJson(c['incoming'] as JsonMap)!;
        final outcome = SetupMerge.resolve(local, incoming, firstSync: c['first_sync'] == true);
        if (c['restamp'] == true) {
          expect(outcome, SetupMergeOutcome.keepAndRestamp);
        } else {
          expect(outcome == SetupMergeOutcome.takeIncoming, c['expect'] == 'incoming');
        }
      });
    }
  });

  group('setup-keys.json', () {
    final fixture = _fixture('setup-keys.json');
    for (final raw in fixture['normalize']! as List) {
      final c = raw as JsonMap;
      test('normalize: ${c['name']}', () => expect(SetupUrl.normalize(c['input'] as String), c['expect']));
    }
    for (final raw in fixture['keys']! as List) {
      final c = raw as JsonMap;
      test('key: ${c['name']}', () {
        final parsed = SetupKey.parse(c['key'] as String);
        expect(parsed, isA<SetupKeyParsed>());
        expect((parsed as SetupKeyParsed).key.string, c['key']);
      });
    }
    for (final raw in fixture['invalid']! as List) {
      final c = raw as JsonMap;
      test('invalid: ${c['name']}', () => expect(SetupKey.parse(c['key'] as String), isA<SetupKeyInvalid>()));
    }
    for (final raw in fixture['unknown']! as List) {
      final c = raw as JsonMap;
      test('unknown: ${c['name']}', () => expect(SetupKey.parse(c['key'] as String), isA<SetupKeyUnknown>()));
    }
  });

  group('CloudTime', () {
    test('round-trips with milliseconds', () {
      const text = '2026-12-01T10:00:00.123Z';
      final ms = CloudTime.parse(text)!;
      expect(CloudTime.format(ms), text);
      expect(ms, DateTime.utc(2026, 12, 1, 10, 0, 0, 123).millisecondsSinceEpoch);
    });
    test('rejects garbage', () => expect(CloudTime.parse('yesterday'), isNull));
  });
}
