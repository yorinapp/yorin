import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/novel_ids.dart';

import 'novel_fixtures.dart';

void main() {
  final fixture = fixtureJson('ids.json') as Map<String, dynamic>;

  test('source ids follow ids.json', () {
    final cases = fixture['sourceIds'] as List;
    expect(cases, isNotEmpty);
    for (final c in cases.cast<Map<String, dynamic>>()) {
      final want = int.parse(c['sourceId'] as String);
      final inputs = c['inputs'] as Map<String, dynamic>;
      final got = switch (c['kind']) {
        'lnreader' => NovelIds.lnreaderSourceId(inputs['pluginId'] as String),
        'local' => NovelIds.localSourceId,
        'gutenberg' => NovelIds.gutenbergSourceId,
        'tracker' => NovelIds.trackerSourceId,
        'opds' => NovelIds.opdsSourceId(inputs['serverURL'] as String, user: (inputs['user'] as String?) ?? ''),
        _ => NovelIds.sourceId(c['key'] as String),
      };
      expect(got, want, reason: c['name'] as String);
      expect(NovelIds.sourceId(c['key'] as String), want, reason: c['name'] as String);
    }
  });

  test('local book urls hash the whole file', () {
    for (final c in (fixture['localBookUrls'] as List).cast<Map<String, dynamic>>()) {
      final Uint8List bytes = c.containsKey('file') ? fixtureBytes(c['file'] as String) : utf8Bytes(c['bytesUtf8'] as String);
      expect(NovelIds.localBookUrl(bytes), c['url'], reason: c['name'] as String);
    }
  });

  test('item and unit keys, split on the first two colons only', () {
    for (final c in (fixture['itemKeys'] as List).cast<Map<String, dynamic>>()) {
      final id = int.parse(c['sourceId'] as String);
      expect(NovelIds.itemKey(id, c['url'] as String), c['itemKey']);
      final parsed = NovelIds.parseItemKey(c['itemKey'] as String)!;
      expect(parsed.sourceId, id);
      expect(parsed.url, c['url']);
    }
    for (final c in (fixture['unitKeys'] as List).cast<Map<String, dynamic>>()) {
      expect(NovelIds.unitKey(c['chapterUrl'] as String), c['unitKey']);
    }
    expect(NovelIds.parseItemKey('chapter:1:x'), isNull);
    expect(NovelIds.parseItemKey('novel:abc:x'), isNull);
    expect(NovelIds.parseItemKey('novel:1'), isNull);
  });
}
