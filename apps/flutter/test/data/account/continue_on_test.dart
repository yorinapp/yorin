import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_json.dart';
import 'package:yorin/data/account/continue_on.dart';

NowPlayingRecord _record(JsonMap json) => NowPlayingRecord.fromData(
  deviceId: json['deviceId'] as String,
  deviceName: json['deviceName'] as String? ?? '',
  data: json,
)!;

void main() {
  final fixture = (jsonDecode(File('../../contracts/fixtures/logic-cases.json').readAsStringSync()) as JsonMap)['continueOn']
      as JsonMap;

  group('continueOn.pick (logic-cases.json)', () {
    for (final raw in fixture['pick']! as List) {
      final c = raw as JsonMap;
      test(c['name'] as String, () {
        final cards = ContinueOn.pick(
          [for (final r in c['records']! as List) _record(r as JsonMap)],
          thisDeviceId: c['thisDevice'] as String,
          nowMs: c['now'] as int,
          localProgress: [
            for (final p in (c['localProgress']! as List).cast<JsonMap>())
              ContinueOnLocalProgress(
                itemKey: p['itemKey'] as String,
                unitKey: p['unitKey'] as String,
                position: p['position'] as int,
                updatedAt: p['updatedAt'] as int,
              ),
          ],
          dismissed: {
            for (final d in (c['dismissed']! as List).cast<JsonMap>())
              ContinueOnDismissal(deviceId: d['deviceId'] as String, at: d['at'] as int),
          },
        );
        final expected = (c['expect']! as List).cast<JsonMap>();
        expect(cards.length, expected.length);
        for (var i = 0; i < expected.length; i++) {
          final want = expected[i];
          final got = cards[i].record;
          expect(got.deviceId, want['deviceId']);
          if (want['state'] != null) expect(got.state.name, want['state']);
          if (want['unitKey'] != null) expect(got.unitKey, want['unitKey']);
          // Like iOS ContinueOnFixtureTests: the card's position at `now` (a playing video's clock runs on).
          if (want['position'] != null) expect(cards[i].positionAt(c['now'] as int), want['position']);
        }
      });
    }
  });

  group('continueOn.estimate (logic-cases.json)', () {
    for (final raw in fixture['estimate']! as List) {
      final c = raw as JsonMap;
      test(c['name'] as String, () {
        expect(ContinueOn.estimatedPosition(_record(c['record'] as JsonMap), c['now'] as int), c['expect']);
      });
    }
  });
}
