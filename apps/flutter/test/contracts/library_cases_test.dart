// contracts/fixtures/library/cases.json: the pinned-title and media-category-section rules every app runs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/library_pins.dart';

void main() {
  final cases = jsonDecode(File('../../contracts/fixtures/library/cases.json').readAsStringSync()) as Map;
  List<Map<String, dynamic>> list(String key) => [for (final c in cases[key] as List) (c as Map).cast()];

  group('pinnedFirst', () {
    for (final c in list('pinnedFirst')) {
      test(c['name'] as String, () {
        final items = [
          for (final i in c['items'] as List) (id: (i as Map)['id'] as String, pinnedAt: i['pinnedAt'] as int),
        ];
        final result = LibraryPins.pinnedFirst(items, (i) => i.pinnedAt);
        expect([for (final i in result) i.id], c['expect']);
      });
    }
  });

  test('section', () {
    for (final pair in cases['section'] as List) {
      final [raw, expected] = pair as List;
      expect(MediaCategorySection.stored(MediaCategorySection.parse(raw as String?)), expected, reason: '$raw');
    }
  });

  group('categoriesIn', () {
    for (final c in list('categoriesIn')) {
      test(c['name'] as String, () {
        final categories = [
          for (final x in c['categories'] as List) (name: (x as Map)['name'] as String, section: x['section'] as String?),
        ];
        final expected = (c['expect'] as Map).cast<String, List>();
        for (final library in MediaCategorySection.values) {
          final shown = MediaCategorySection.categoriesIn(categories, library, (x) => x.section);
          expect([for (final x in shown) x.name], expected[library.name], reason: library.name);
        }
      });
    }
  });

  group('restorePinnedAt', () {
    for (final c in list('restorePinnedAt')) {
      test(c['name'] as String, () {
        expect(LibraryPins.restored(local: c['local'] as int?, backup: c['backup'] as int), c['expect']);
      });
    }
  });

  group('restoreSection', () {
    for (final c in list('restoreSection')) {
      test(c['name'] as String, () {
        final section = MediaCategorySection.restored(
          local: c['local'] as String?,
          isNew: c['isNew'] as bool,
          backup: c['backup'] as String?,
        );
        expect(MediaCategorySection.stored(section), c['expect']);
      });
    }
  });

  group('syncPinnedAt', () {
    for (final c in list('syncPinnedAt')) {
      test(c['name'] as String, () {
        final pin = LibraryPins.synced(
          local: c['local'] as int?,
          favorite: c['favorite'] as bool,
          data: (c['data'] as Map).cast<String, Object?>(),
        );
        expect(pin, c['expect']);
      });
    }
  });

  group('syncSection', () {
    for (final c in list('syncSection')) {
      test(c['name'] as String, () {
        final section = MediaCategorySection.synced(
          local: c['local'] as String?,
          data: (c['data'] as Map).cast<String, Object?>(),
        );
        expect(MediaCategorySection.stored(section), c['expect']);
      });
    }
  });

  group('rowFields', () {
    for (final c in list('rowFields')) {
      test(c['name'] as String, () {
        final expected = (c['expect'] as Map).cast<String, Object?>();
        if (expected.containsKey('pinned_at')) {
          expect(
            {'pinned_at': LibraryPins.rowField(pinnedAt: c['pinnedAt'] as int, favorite: c['favorite'] as bool)},
            expected,
          );
        } else {
          final section = MediaCategorySection.parse(c['section'] as String?);
          expect({'section': section?.name ?? ''}, expected);
        }
      });
    }
  });
}
