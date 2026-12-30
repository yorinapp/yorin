import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/novel/novel_settings.dart';
import 'package:yorin/sources/novel/novel_storage.dart';

import 'novel_test_support.dart';

void main() {
  final engines = FlutterJsEngines();
  final expected = exampleJson('expected-settings.json');
  final describe = expected['describe']! as Map<String, Object?>;

  group('saved settings reach the plugin', () {
    for (final c in (expected['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () async {
        final storage = FileNovelPluginStorage.memory();
        for (final MapEntry(:key, :value) in ((c['storage'] as Map?) ?? const {}).entries) {
          storage.set('$key', '$value', plugin: 'example-settings');
        }
        final plugin = loadExample(engines, expected['plugin']! as String, pluginId: 'example-settings', storage: storage);
        addTearDown(plugin.dispose);
        final reply = await plugin.invokeRaw(c['method']! as String, jsonEncode(c['args'] ?? const []));
        expect(jsonDecode(reply), c['expected']);
      });
    }
  });

  test('setting definitions, values and the saved format', () {
    final definitions = NovelSettingDefinition.definitions(describe['pluginSettings']);
    expect(definitions.map((d) => d.key), ['baseUrl', 'searchPath', 'showDrafts']);
    expect(definitions.last.kind, NovelSettingKind.toggle);
    final storage = FileNovelPluginStorage.memory();
    final store = NovelPluginSettingsStore('example-settings', storage);
    expect(store.value(definitions.first), 'https://novels.example');
    store.save('https://mirror.example', 'baseUrl', now: DateTime.utc(2026, 12, 8));
    expect(store.value(definitions.first), 'https://mirror.example');
    final saved = jsonDecode(storage.get('baseUrl', plugin: 'example-settings')!) as Map;
    expect(saved['value'], 'https://mirror.example');
    expect(saved['created'], startsWith('2026-12-08T00:00:00'));
    store.reset(definitions);
    expect(store.saved('baseUrl'), isNull);
  });

  test('filter definitions and the changed values', () {
    final filters = (exampleJson('expected.json')['describe']! as Map)['filters'];
    final definitions = NovelFilterDefinition.definitions(filters);
    expect(definitions.map((d) => d.key), ['author', 'completedOnly', 'genre', 'tags']);
    final changed = NovelFilterDefinition.changed({
      'genre': 'fantasy',
      'completedOnly': false,
      'author': '',
      'tags': {'include': ['magic'], 'exclude': <String>[]},
    }, definitions);
    expect(changed.keys, unorderedEquals(['genre', 'tags']));
    expect(changed['genre']!.toJson(), {'type': 'Picker', 'value': 'fantasy'});
  });

  test('storage keeps plugins apart and deletes on an empty value', () {
    final storage = FileNovelPluginStorage.memory()
      ..set('k', '"a"', plugin: 'one')
      ..set('k', '"b"', plugin: 'two');
    expect(storage.get('k', plugin: 'one'), '"a"');
    storage.set('k', '', plugin: 'one');
    expect(storage.keys(plugin: 'one'), isEmpty);
    storage.clear(plugin: 'two');
    expect(storage.get('k', plugin: 'two'), isNull);
  });
}
