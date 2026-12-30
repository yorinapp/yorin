// The older layouts of a backup's repos still read (contracts/fixtures/backup/repo_layout_cases.json): field 4 shim
// repos are manga repos (`lift`), and a novel repo restored from field 6 becomes kind `ireader` once its fetched index
// is an IReader index (`novelIndex`).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_merge.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/novel/novel_js_context.dart';
import 'package:yorin/sources/novel/novel_repo.dart';
import 'package:yorin/sources/novel/novel_source_manager.dart';
import 'package:yorin/sources/novel/novel_storage.dart';
import 'package:yorin/sources/novel/novel_transport.dart';

import 'fixture_support.dart';

class _Engines extends Fake implements JsEngines {}

class _Scripts extends Fake implements NovelScripts {}

class _Storage extends Fake implements NovelPluginStorage {}

class _Body implements NovelHttpTransport {
  _Body(this.body);
  final String body;

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async =>
      NovelHttpResponse(status: 200, url: request.url, body: utf8.encode(body));
}

void main() {
  final root = jsonDecode(File('${fixtureDir.path}/repo_layout_cases.json').readAsStringSync()) as Map<String, dynamic>;
  List<Map<String, dynamic>> rows(Object? value) => (value as List).cast<Map<String, dynamic>>();

  group('lift', () {
    for (final c in rows(root['lift'])) {
      test(c['name'], () {
        final extras = c['extras'] as Map<String, dynamic>;
        final expected = c['expect'] as Map<String, dynamic>;
        final lifted = liftMangaRepos(
          [
            for (final r in rows(extras['mangaRepos']))
              BackupMangaSourceRepo(url: r['url'] as String, name: r['name'] as String, kind: r['kind'] as String),
          ],
          [
            for (final r in rows(extras['mediaSourceRepos']))
              BackupMediaSourceRepo(url: r['url'] as String, name: r['name'] as String, kind: r['kind'] as String),
          ],
        );
        expect([for (final r in lifted.mangaRepos) (r.url, r.name, r.kind)], [
          for (final r in rows(expected['mangaRepos'])) (r['url'], r['name'], r['kind']),
        ]);
        expect([for (final r in lifted.mediaSourceRepos) (r.url, r.kind)], [
          for (final r in rows(expected['mediaSourceRepos'])) (r['url'], r['kind']),
        ]);
      });
    }
  });

  group('novelIndex', () {
    for (final c in rows(root['novelIndex'])) {
      test(c['name'], () async {
        const url = 'https://example.org/repo/index.min.json';
        final store = InMemoryNovelRepoStore();
        await store.saveNovelSourceRepo(const NovelSourceRepoRecord(url: url, name: 'Restored', addedAt: 1));
        final manager = NovelSourceManager(
          store: store,
          plugins: NovelPluginStore(Directory.systemTemp.createTempSync('repo-layout')),
          engines: _Engines(),
          scripts: _Scripts(),
          transport: _Body(c['body'] as String),
          storage: _Storage(),
        );
        final result = await manager.allIndexes();
        expect(result.failures, isEmpty);
        expect((await store.novelSourceRepos()).single.kind, c['expect']);
      });
    }
  });
}
