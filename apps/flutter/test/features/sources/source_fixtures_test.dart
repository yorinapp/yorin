import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/source_grouping.dart';
import 'package:yorin/features/sources/source_links.dart';

Map<String, Object?> _fixture(String name) {
  // Tests run from apps/flutter; the shared fixtures are two levels up.
  final file = File('../../contracts/fixtures/sources/$name');
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  group('detectLink (contracts/fixtures/sources/detect-cases.json)', () {
    final cases = (_fixture('detect-cases.json')['cases']! as List).cast<Map<String, Object?>>();
    for (final c in cases) {
      test(c['name']! as String, () {
        final kind = SourceLinks.detectLink(c['url']! as String, fetched: c['fetched'] as String?);
        expect(kind.name, c['expect']);
      });
    }
  });

  group('groupAvailable (contracts/fixtures/sources/group-cases.json)', () {
    final cases = (_fixture('group-cases.json')['cases']! as List).cast<Map<String, Object?>>();
    for (final c in cases) {
      test(c['name']! as String, () {
        final sources = [
          for (final s in (c['sources']! as List).cast<Map<String, Object?>>())
            AvailableSource(
              id: s['id']! as String,
              name: s['name']! as String,
              lang: s['lang']! as String,
              popular: (s['popular'] as bool?) ?? false,
              runnable: (s['runnable'] as bool?) ?? true,
              installed: (s['installed'] as bool?) ?? false,
              updated: (s['updated'] as num?)?.toInt() ?? 0,
            ),
        ];
        final order = SourceOrder.values.firstWhere((o) => o.name == (c['order'] ?? 'popular'));
        final groups = SourceGrouping.groupAvailable(sources, languages: (c['languages']! as List).cast<String>(), order: order);
        final expected = c['expect']! as Map<String, Object?>;
        expect(groups.leftOut, expected['leftOut']);
        expect(groups.total, expected['total']);
        final sections = (expected['sections']! as List).cast<Map<String, Object?>>();
        expect(groups.sections.length, sections.length);
        for (var i = 0; i < sections.length; i++) {
          final got = groups.sections[i];
          final want = sections[i];
          expect(got.lang, want['lang']);
          expect(got.open, want['open']);
          expect(got.count, want['count']);
          expect(got.ids, (want['ids']! as List).cast<String>());
          expect(got.visible, want['visible']);
          expect(got.more, want['more']);
          expect(got.ticked, (want['ticked']! as List).cast<String>());
        }
      });
    }
  });

  group('add-repo links', () {
    test('Tachiyomi and Yorin add-repo links give the repository address', () {
      expect(SourceLinks.repositoryUrlFrom('tachiyomi://add-repo?url=https%3A%2F%2Fexample.org%2Findex.min.json'), 'https://example.org/index.min.json');
      expect(SourceLinks.repositoryUrlFrom('yorin://add-repo?url=https://example.org/index.json'), 'https://example.org/index.json');
      expect(SourceLinks.repositoryUrlFrom('https://example.org/index.json'), 'https://example.org/index.json');
      expect(SourceLinks.repositoryUrlFrom('tachiyomi://add-repo'), isNull);
      expect(SourceLinks.repositoryUrlFrom('not a link'), isNull);
    });
  });
}
