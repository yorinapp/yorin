// contracts/fixtures/episode-remap/cases.json: which stored row each episode of a title's new source takes over
// (iOS MediaMoveTests, Android MediaSyncTest and desktop tests/episode_remap.rs run the same cases).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';

void main() {
  final fixture = jsonDecode(File('../../contracts/fixtures/episode-remap/cases.json').readAsStringSync()) as Map;
  final cases = [for (final c in fixture['cases'] as List) (c as Map).cast<String, dynamic>()];

  test('the fixture has its cases', () => expect(cases.length, greaterThanOrEqualTo(10)));

  for (final c in cases) {
    test(c['name'] as String, () {
      final stored = [
        for (final s in (c['stored'] as List).cast<Map>())
          MediaEpisodeRecord(
            id: s['id'] as int,
            mediaId: 1,
            url: '/a/${s['id']}',
            name: 'Old',
            episodeNumber: (s['number'] as num).toDouble(),
            seasonNumber: (s['season'] as num).toDouble(),
            seen: s['seen'] as bool,
            positionMs: s['positionMs'] as int,
          ),
      ];
      final incoming = [
        for (final e in (c['incoming'] as List).cast<Map>())
          MediaEpisodeRecord(
            mediaId: 1,
            url: e['url'] as String,
            name: 'New',
            episodeNumber: (e['number'] as num).toDouble(),
            seasonNumber: (e['season'] as num).toDouble(),
          ),
      ];
      final plan = MediaEpisodeRemap.plan(stored, incoming);
      final pairs = [
        for (final e in incoming) plan.updates.where((u) => u.url == e.url).firstOrNull?.id,
      ];
      expect(pairs, c['pairs']);
      expect(plan.deletes, c['deletes']);
    });
  }
}
