import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/novel/novel_plugin.dart';

import 'novel_test_support.dart';

void _expectDescribe(NovelPlugin plugin, Map<String, Object?> describe) {
  final d = plugin.description;
  expect(d.id, describe['id']);
  expect(d.name, describe['name']);
  expect(d.version, describe['version']);
  expect(d.site, describe['site']);
  expect(d.hasPages, describe['hasPages']);
  expect(jsonEncode(d.filters), jsonEncode(describe['filters']));
  expect(jsonEncode(d.pluginSettings), jsonEncode(describe['pluginSettings']));
  expect(d.bookFiles, describe['bookFiles'] ?? false);
  expect(d.resolveBookFile, describe['resolveBookFile'] ?? false);
}

Future<void> _replay(NovelPlugin plugin, List<Map<String, Object?>> calls) async {
  for (final call in calls) {
    final reply = await plugin.invokeRaw(call['method']! as String, jsonEncode(call['args'] ?? const []));
    expect(jsonDecode(reply), call['expected'], reason: '${call['name']}: $reply');
  }
}

void main() {
  final engines = FlutterJsEngines();

  for (final (pluginFile, expectedFile) in [('plugin.js', 'expected.json'), ('plugin-paged.js', 'expected-paged.json')]) {
    test('replays $pluginFile', () async {
      final expected = exampleJson(expectedFile);
      final plugin = loadExample(engines, pluginFile);
      addTearDown(plugin.dispose);
      _expectDescribe(plugin, expected['describe']! as Map<String, Object?>);
      final calls = (expected['calls']! as List).cast<Map<String, Object?>>();
      expect(calls, isNotEmpty);
      await _replay(plugin, calls);
    });
  }

  test('typed calls', () async {
    final plugin = loadExample(engines, 'plugin.js');
    addTearDown(plugin.dispose);
    final popular = await plugin.popularNovels(1);
    expect(popular.map((n) => n.path), ['novel/silver-moon', 'novel/short-tale', 'novel/iron-garden']);
    final novel = await plugin.parseNovel('novel/short-tale');
    expect(novel.name, 'A Short Tale');
    expect(novel.chapters, isNotEmpty);
    expect(
      plugin.parseNovel('novel/blocked'),
      throwsA(isA<NovelRuntimeException>()
          .having((e) => e.failure, 'failure', NovelFailure.challenge)
          .having((e) => e.url, 'url', 'https://novels.example/novel/blocked')),
    );
    expect(
      plugin.parseNovel('novel/refused'),
      throwsA(isA<NovelRuntimeException>().having((e) => e.failure, 'failure', NovelFailure.blocked)),
    );
  });

  test('replays the book files plugin', () async {
    final expected = exampleJson('expected-bookfiles.json');
    final plugin = loadExample(engines, expected['plugin']! as String);
    addTearDown(plugin.dispose);
    _expectDescribe(plugin, expected['describe']! as Map<String, Object?>);
    await _replay(plugin, (expected['calls']! as List).cast<Map<String, Object?>>());
    final typed = await plugin.bookFiles('novel/short-tale');
    expect(typed.length, 10);
    expect(typed[0].format, 'epub');
    expect(typed[4].formatLabel, 'MOBI');
    expect(typed[5].format, isNull);
    expect(typed[5].formatLabel, 'EPUB');
    expect(typed[8].formatLabel, 'CBZ');
    expect(typed[0].size, 48213);
    expect(typed[0].headers?['x-token'], 't-123');
    expect(typed[1].displayName, 'short-tale.pdf');
    expect(typed[3].displayName, 'short-tale-print.pdf');
    expect(await plugin.bookFiles('novel/no-files'), isEmpty);
  });

  test('replays the resolve plugin, including sequences', () async {
    final expected = exampleJson('expected-resolve.json');
    NovelPlugin load() => loadExample(
          engines,
          expected['plugin']! as String,
          pluginId: 'example-resolve',
          transport: FixtureNovelTransport(file: expected['http']! as String),
        );
    final first = load();
    addTearDown(first.dispose);
    _expectDescribe(first, expected['describe']! as Map<String, Object?>);
    for (final call in (expected['calls']! as List).cast<Map<String, Object?>>()) {
      final plugin = load();
      addTearDown(plugin.dispose);
      await _replay(plugin, [call]);
    }
    for (final sequence in ((expected['sequences'] as List?) ?? const []).cast<Map<String, Object?>>()) {
      final plugin = load();
      addTearDown(plugin.dispose);
      await _replay(plugin, (sequence['steps']! as List).cast<Map<String, Object?>>());
    }
    final resolved = await first.resolveBookFile(
      const NovelBookFile(url: 'https://example.test/book/123', format: 'epub'),
      'novel/short-tale',
    );
    expect(resolved.url, 'https://example.test/get?id=123&token=q7Lm2x');
  });

  test('a missing module fails the load clearly', () {
    expect(
      () => loadExample(engines, 'plugin-missing-module.js'),
      throwsA(isA<NovelRuntimeException>().having((e) => e.failure, 'failure', NovelFailure.missingModule)),
    );
  });
}
