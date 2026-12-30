import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/novel/novel_js_context.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/novel/novel_repo.dart';
import 'package:yorin/sources/novel/novel_source_manager.dart';
import 'package:yorin/sources/novel/novel_storage.dart';
import 'package:yorin/sources/novel/novel_transport.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/mihon/mihon_novels.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

/// contracts/fixtures/sources/tsundoku: what the host says about a Tsundoku source and how it reaches the Novels
/// screens (the plugin the manager lists and the reader's chapter text).
class _Host implements ExtensionHost {
  final calls = <String>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add(method);
    switch (method) {
      case 'popular' || 'latest' || 'search':
        return {
          'result': {
            'mangas': [
              {'url': '/novel/example-gate', 'title': 'The Example Gate', 'thumbnailUrl': 'https://novels.example.test/c.jpg'},
            ],
            'hasNextPage': false,
          },
        };
      case 'update':
        return {
          'result': {
            'manga': {'url': '/novel/example-gate', 'title': 'The Example Gate', 'author': 'A. Writer', 'status': 2, 'genres': ['Fantasy', 'Road']},
            'chapters': [
              {'url': '/novel/example-gate/2', 'name': 'Chapter 2', 'dateUpload': 1700000000000},
              {'url': '/novel/example-gate/1', 'name': 'Chapter 1', 'dateUpload': 0},
            ],
          },
        };
      case 'pages':
        return {
          'result': [
            {'index': 0, 'url': 'https://novels.example.test/novel/example-gate/2.txt'},
          ],
        };
      default:
        final fixture = File('../../contracts/fixtures/sources/tsundoku/pages/chapter-2.txt');
        return {'result': {'text': fixture.readAsStringSync()}};
    }
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

class _Fake extends Fake implements JsEngines {}

class _Scripts extends Fake implements NovelScripts {}

class _Transport extends Fake implements NovelHttpTransport {}

class _Storage extends Fake implements NovelPluginStorage {}

class _Repos extends Fake implements NovelRepoStore {}

MihonSourceInfo get _info =>
    MihonSourceInfo.fromJson({'id': '4718291300457123401', 'name': 'Example Novels', 'lang': 'en', 'novel': true});

void main() {
  test('the host\'s novel flag reads from a source listing', () {
    final info = MihonSourceInfo.fromJson({'id': '4718291300457123401', 'name': 'Example Novels', 'lang': 'en', 'novel': true});
    expect(info.novel, isTrue);
    expect(MihonSourceInfo.fromJson({'id': '4718291300457123402', 'name': 'Example Comics', 'lang': 'en'}).novel, isFalse);
  });

  test('plain text is one paragraph per blank-line block; HTML stays', () {
    final cases = (jsonDecode(File('../../contracts/fixtures/sources/tsundoku/cases.json').readAsStringSync()) as Map)['pageCases']! as List;
    final plain = cases.cast<Map>().firstWhere((c) => (c['chapter'] as String).endsWith('/2'));
    final html = MihonNovels.html(File('../../contracts/fixtures/sources/tsundoku/pages/chapter-2.txt').readAsStringSync());
    final expected = [for (final b in (plain['expect'] as Map)['blocks'] as List) '<p>${(b as Map)['text']}</p>'];
    expect(html.split('\n'), expected);
    expect(MihonNovels.html('<h2>Chapter 1</h2><p>Text</p>'), '<h2>Chapter 1</h2><p>Text</p>');
    expect(MihonNovels.html('  Text with <b> inside the first line'), '<p>Text with &lt;b&gt; inside the first line</p>');
    expect(MihonNovels.isHtml('1. <not html> — a number comes first'), isTrue);
  });

  test('the plugin answers the Novels calls from the host', () async {
    final host = _Host();
    final plugin = MihonNovelPlugin(_info, host);
    expect(plugin.sourceId, 4718291300457123401);
    final popular = await plugin.popularNovels(1);
    expect(popular.single.path, '/novel/example-gate');
    expect(popular.single.name, 'The Example Gate');
    expect((await plugin.searchNovels('gate', 1)).length, 1);
    final novel = await plugin.parseNovel('/novel/example-gate');
    expect(novel.author, 'A. Writer');
    expect(novel.status, 'Completed');
    expect(novel.genres, 'Fantasy, Road');
    // Newest first from the source, oldest first as a novel.
    expect(novel.chapters!.map((c) => c.path), ['/novel/example-gate/1', '/novel/example-gate/2']);
    expect(novel.chapters!.last.releaseTime, startsWith('2023-11-14'));
    final html = await plugin.parseChapter('/novel/example-gate/2');
    expect(html, contains('<p>Plain text chapter, first line.</p>'));
    expect(html, contains('<p>Second paragraph after a blank line.</p>'));
    expect(await plugin.resolveUrl('/novel/example-gate'), isNotEmpty);
    await expectLater(plugin.call('nothing', const []), throwsA(isA<NovelRuntimeException>()));
  });

  test('the novel source manager lists them with the plugins and opens them by id', () async {
    final manager = NovelSourceManager(
      store: _Repos(),
      plugins: NovelPluginStore(Directory.systemTemp.createTempSync('novels-none')),
      engines: _Fake(),
      scripts: _Scripts(),
      transport: _Transport(),
      storage: _Storage(),
    );
    expect(manager.installed().valid, isEmpty);
    final changed = manager.changes.first;
    final plugin = MihonNovelPlugin(_info, _Host());
    manager.setExternal([(record: MihonNovelPlugin.record(_info), plugin: plugin)]);
    await changed;
    final listed = manager.installed().valid.single;
    expect(listed.name, 'Example Novels');
    expect(listed.id, 4718291300457123401);
    expect(listed.isExternal, isTrue);
    expect(manager.plugin(listed.id), same(plugin));
    manager.setExternal(const []);
    expect(manager.installed().valid, isEmpty);
    expect(() => manager.plugin(listed.id), throwsA(isA<NovelRuntimeException>()));
  });
}
