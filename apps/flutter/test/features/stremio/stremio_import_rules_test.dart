import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/stremio/import/stremio_import_rules.dart';

Map<String, Object?> _fixture(String name) =>
    jsonDecode(File('../../contracts/fixtures/stremio-import/$name').readAsStringSync()) as Map<String, Object?>;

void main() {
  group('watched bitfield (contracts/fixtures/stremio-import/watched-bitfield.json)', () {
    final cases = (_fixture('watched-bitfield.json')['cases'] as List).cast<Map<String, Object?>>();
    for (final c in cases) {
      test(c['name'] as String, () {
        final videos = [
          for (final v in (c['videos'] as List).cast<Map<String, Object?>>())
            ImportVideo(id: v['id'] as String, season: v['season'] as int?, episode: v['episode'] as int?, released: v['released'] as String?),
        ];
        if (c.containsKey('expectSorted')) {
          expect([for (final v in StremioImportRules.sortVideos(videos)) v.id], c['expectSorted']);
        }
        final decoded = StremioImportRules.decodeWatched(c['watched'] as String, videos);
        final expected = c['expectWatched'];
        if (expected == null) {
          expect(decoded, isNull);
        } else {
          expect(decoded, (expected as List).cast<String>());
        }
      });
    }
  });

  test('watchedCount counts the set bits', () {
    expect(StremioImportRules.watchedCount('tt9000001:1:3:3:eJxjBwAACAAI'), 3);
    expect(StremioImportRules.watchedCount('garbage'), isNull);
  });
}
