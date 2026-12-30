import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/novel_ids.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/novel/novel_repo.dart';
import 'package:yorin/sources/novel/novel_site.dart';

import 'novel_test_support.dart';

void main() {
  final repo = Uri.parse('https://plugins.example.test/v3/plugins.min.json');

  test('parses plugins.json, skipping duplicates and entries without a url', () {
    final index = NovelRepoParser.parse(
      utf8.encode(jsonEncode([
        {'id': 'a', 'name': 'A', 'site': 'https://a.test', 'lang': 'English', 'version': '1.0.2', 'url': 'plugins/a.js', 'iconUrl': 'icons/a.png'},
        {'id': 'a', 'name': 'A again', 'url': 'plugins/a2.js'},
        {'id': 'b', 'name': 'B'},
      ])),
      repo,
    );
    expect(index.entries.length, 1);
    final entry = index.entries.single;
    expect(entry.scriptUrl.toString(), 'https://plugins.example.test/v3/plugins/a.js');
    expect(entry.iconUrl.toString(), 'https://plugins.example.test/v3/icons/a.png');
    expect(entry.id, NovelIds.lnreaderSourceId('a'));
  });

  test('a non-array index is a repository error', () {
    expect(
      () => NovelRepoParser.parse(utf8.encode('{}'), repo),
      throwsA(isA<NovelRuntimeException>().having((e) => e.failure, 'failure', NovelFailure.repository)),
    );
  });

  test('versions compare leniently', () {
    expect(NovelVersion('1.0.10').compareTo(NovelVersion('1.0.9')), greaterThan(0));
    expect(NovelVersion('v2.0').compareTo(NovelVersion('2.0.0')), 0);
    expect(NovelVersion('2.0.0-beta').compareTo(NovelVersion('2.0.0')), lessThan(0));
  });

  test('the plugin store installs, scans, detects changes and lists updates', () {
    final dir = Directory.systemTemp.createTempSync('novel-plugins');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = NovelPluginStore(dir);
    final entry = NovelRepoEntry(
      repository: repo,
      pluginId: 'example',
      name: 'Example',
      version: '1.0.0',
      scriptUrl: Uri.parse('https://plugins.example.test/example.js'),
    );
    final record = store.install(entry, utf8.encode(pluginSource('plugin.js')));
    expect(store.scan().valid.single.pluginId, 'example');
    expect(store.script(record), pluginSource('plugin.js'));

    final newer = NovelRepoIndex(repository: repo, name: 'r', entries: [
      NovelRepoEntry(repository: repo, pluginId: 'example', name: 'Example', version: '1.1.0', scriptUrl: entry.scriptUrl),
    ]);
    expect(NovelPluginStore.updates(store.installed(), [newer]).single.available.version, '1.1.0');

    File('${dir.path}/${record.id}/plugin.js').writeAsStringSync('// changed');
    expect(store.scan().corrupt.single.pluginId, 'example');
    store.remove(record);
    expect(store.scan().valid, isEmpty);
  });

  test('effective site replaces placeholders', () {
    expect(NovelEffectiveSite.site(declared: 'https://novels.example.org'), 'https://novels.example.org');
    expect(
      NovelEffectiveSite.site(declared: 'https://example.invalid', known: ['https://real.org/novel/1']),
      'https://real.org',
    );
    expect(NovelEffectiveSite.site(declared: 'https://example.invalid', usedHosts: ['cdn.real.org']), 'https://cdn.real.org');
  });

  test('check errors follow check-cases.json', () {
    final fixture = jsonDecode(File('$novelFixtures/cloudflare/check-cases.json').readAsStringSync()) as Map;
    final address = Uri.parse(fixture['url'] as String);
    for (final c in (fixture['cases'] as List).cast<Map<String, Object?>>()) {
      final error = novelCheckError(
        status: c['status']! as int,
        headers: (c['headers']! as Map).cast<String, String>(),
        body: utf8.encode(c['body']! as String),
        address: address,
      );
      final kind = switch (error?.failure) {
        NovelFailure.challenge => 'challenge',
        NovelFailure.blocked => 'blocked',
        _ => 'none',
      };
      expect(kind, c['expected'], reason: '${c['name']}');
    }
  });

  test('search order: results by arrival, then loading, checks, failures, empty', () {
    final order = novelSearchOrder([
      (id: 1, standing: NovelSearchStanding.empty),
      (id: 2, standing: NovelSearchStanding.results),
      (id: 3, standing: NovelSearchStanding.loading),
      (id: 4, standing: NovelSearchStanding.results),
      (id: 5, standing: NovelSearchStanding.needsCheck),
    ], [4, 2]);
    expect(order, [4, 2, 3, 5, 1]);
  });

  test('resolve progress text', () {
    expect(NovelResolveProgress.fromJson({'phase': 'waiting', 'remainingSeconds': 12})!.text, 'Waiting for the download link — 12s');
    expect(NovelResolveProgress.fromJson({'nope': 1}), isNull);
  });
}
