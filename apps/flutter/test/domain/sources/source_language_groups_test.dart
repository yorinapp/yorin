import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/sources/source_language_groups.dart';

void main() {
  final fixture = jsonDecode(File('../../contracts/fixtures/sources/language-groups.json').readAsStringSync()) as Map<String, Object?>;
  List<Map<String, Object?>> maps(Object? value) => (value! as List).cast<Map<String, Object?>>();
  LanguageSource source(Map<String, Object?> s) => LanguageSource(
        id: s['id']! as String,
        name: s['name']! as String,
        lang: s['lang']! as String,
        repository: s['repository'] as String? ?? '',
        package: s['package'] as String?,
      );

  test('language names match the fixture', () {
    expect(SourceLanguageGroups.languageNames, fixture['languageNames']);
  });

  test('strip', () {
    for (final [name as String, lang as String, expected as String] in (fixture['strip']! as List).cast<List<Object?>>()) {
      expect(SourceLanguageGroups.strippedName(name, lang), expected, reason: '$name ($lang)');
    }
  });

  group('group', () {
    for (final c in maps(fixture['group'])) {
      test(c['name']! as String, () {
        final groups = SourceLanguageGroups.group([for (final s in maps(c['sources'])) source(s)]);
        expect([for (final g in groups) {'id': g.id, 'name': g.name, 'ids': [for (final s in g.sources) s.id]}], c['expect']);
      });
    }
  });

  group('choose', () {
    for (final c in maps(fixture['choose'])) {
      test(c['name']! as String, () {
        final sources = [for (final s in maps(c['sources'])) source(s)];
        final languages = (c['languages']! as List).cast<String>();
        final visible = SourceLanguageGroups.ordered(
          [for (final s in sources) if (SourceLanguageGroups.isVisible(s.lang, languages, showEvery: c['showEvery']! as bool)) s],
          languages,
          (s) => s.lang,
        );
        final opens = SourceLanguageGroups.opens(visible, (s) => s.lang, lastUsed: c['lastUsed'] as String?);
        expect({
          'visible': [for (final s in visible) SourceLanguageGroups.code(s.lang)],
          'opens': opens == null ? null : SourceLanguageGroups.code(opens.lang),
          'rowDetail': switch (visible.length) {
            0 => null,
            1 => {'language': SourceLanguageGroups.code(visible.first.lang)},
            final n => {'languages': n},
          },
          'hidden': sources.length - visible.length,
        }, c['expect']);
      });
    }
  });

  test('pickDetail', () {
    for (final [codes, expected] in (fixture['pickDetail']! as List).cast<List<Object?>>()) {
      final list = (codes! as List).cast<String>();
      expect(list.length <= SourceLanguageGroups.namedLanguages ? {'names': list} : {'languages': list.length}, expected);
    }
  });
}
