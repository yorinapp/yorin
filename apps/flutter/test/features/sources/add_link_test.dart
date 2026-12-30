import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/add_link_detection.dart';
import 'package:yorin/features/sources/add_source_sheet.dart' show RepoPreview, RepoSibling, parseAidokuList;
import 'package:yorin/features/sources/repository_siblings.dart';
import 'package:yorin/features/sources/source_links.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/features/sources/sources_logic.dart';
import 'package:yorin/sources/media/media_repo.dart';

Uri url(String text) => Uri.parse(text);

void main() {
  // SourcePickState.toggle plays the selection haptic.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AddLinkDetector folder probe', () {
    const mana = '{"repositoryName":"Demo","sources":[{"id":"demo","name":"Demo"}]}';
    const suwatte = '{"listName":"Demo","runners":[{"id":"demo","name":"Demo"}]}';
    AddLinkDetector detector(Map<String, String> files) =>
        AddLinkDetector(fetchText: (u) async => files[u.toString()], looksLikeIndex: (_) async => false);

    test('a Mana folder link reads its sources.json, with or without a slash', () async {
      final d = detector({'https://example-sources.github.io/demo-mana/main/sources.json': mana});
      for (final link in ['https://example-sources.github.io/demo-mana/main', 'https://example-sources.github.io/demo-mana/main/']) {
        final found = await d.detect(link);
        expect(found.format, 'mana');
        expect(found.target.toString(), 'https://example-sources.github.io/demo-mana/main/sources.json');
      }
    });

    test('a Suwatte folder link reads its runners.json', () async {
      final d = detector({'https://example-sources.github.io/demo-suwatte/main/runners.json': suwatte});
      expect((await d.detect('https://example-sources.github.io/demo-suwatte/main')).format, 'suwatte');
    });

    test('an HTML page with no index stays unknown, and a wrong shape is refused', () async {
      final d = detector({
        'https://example-sources.github.io/demo-docs/main': '<html></html>',
        'https://example-sources.github.io/demo-docs/main/sources.json': '[{"pkg":"a","apk":"b"}]',
      });
      final found = await d.detect('https://example-sources.github.io/demo-docs/main');
      expect(found.format, isNull);
      expect(found.kind, SourceLinkKind.unknown);
    });
  });

  // MangaCoreTests/RepositorySiblingsTests.swift.
  group('RepositorySiblings', () {
    test('a file link offers the other index files in its folder', () {
      final siblings = RepositorySiblings.siblingsOf(url('https://example.org/extensions/index.json'));
      expect(siblings.map((s) => s.kind), [SourceLinkKind.aidokuList, SourceLinkKind.mediaRepo, SourceLinkKind.novelRepo]);
      expect(siblings[0].urls, [url('https://example.org/extensions/index.min.json')]);
      expect(siblings[2].urls.map((u) => u.pathSegments.last), ['plugins.json', 'plugins.min.json']);
    });

    test("the link's own kind is left out whichever name it uses", () {
      expect(
        RepositorySiblings.siblingsOf(url('https://example.org/p/plugins.min.json')).map((s) => s.kind),
        [SourceLinkKind.mangaRepo, SourceLinkKind.aidokuList, SourceLinkKind.mediaRepo],
      );
      expect(
        RepositorySiblings.siblingsOf(url('https://example.org/media.JSON')).map((s) => s.kind),
        [SourceLinkKind.mangaRepo, SourceLinkKind.aidokuList, SourceLinkKind.novelRepo],
      );
    });

    test('other files have no siblings', () {
      expect(RepositorySiblings.siblingsOf(url('https://example.org/manifest.json')), isEmpty);
      expect(RepositorySiblings.siblingsOf(url('https://example.org/')), isEmpty);
    });

    test('raw GitHub links keep their branch folder', () {
      final siblings = RepositorySiblings.siblingsOf(url('https://raw.githubusercontent.com/example/repo/main/sub/index.min.json'));
      expect(siblings.first.urls, [url('https://raw.githubusercontent.com/example/repo/main/sub/index.json')]);
    });

    test('a GitHub page tries the default branch, then repo', () {
      final all = RepositorySiblings.candidatesForGitHubPage(url('https://github.com/example/extensions'));
      expect(all.map((c) => c.kind), [
        SourceLinkKind.mangaRepo,
        SourceLinkKind.aidokuList,
        SourceLinkKind.mediaRepo,
        SourceLinkKind.novelRepo,
        SourceLinkKind.unsupported,
      ]);
      expect(all[0].urls, [
        url('https://raw.githubusercontent.com/example/extensions/HEAD/index.json'),
        url('https://raw.githubusercontent.com/example/extensions/repo/index.json'),
      ]);
      expect(all[3].urls, hasLength(4));
    });

    test('a GitHub tree link uses its branch and folder', () {
      final all = RepositorySiblings.candidatesForGitHubPage(url('https://github.com/example/extensions.git/tree/dev/lists/'));
      expect(all[1].urls, [url('https://raw.githubusercontent.com/example/extensions/dev/lists/index.min.json')]);
      expect(RepositorySiblings.githubRepo(url('https://github.com/example/extensions/tree/dev/lists'))?.path, 'lists');
    });

    test('not a repository page is not one', () {
      expect(RepositorySiblings.candidatesForGitHubPage(url('https://example.org/example/extensions')), isEmpty);
      expect(RepositorySiblings.candidatesForGitHubPage(url('https://github.com/example')), isEmpty);
      expect(RepositorySiblings.candidatesForGitHubPage(url('https://github.com/settings/profile')), isEmpty);
      expect(RepositorySiblings.candidatesForGitHubPage(url('https://github.com/example/r/issues/4')), isEmpty);
    });

    test('a blob link becomes its raw file', () {
      expect(
        RepositorySiblings.rawUrlForGitHubBlob(url('https://github.com/example/r/blob/main/a/index.json')),
        url('https://raw.githubusercontent.com/example/r/main/a/index.json'),
      );
      expect(RepositorySiblings.rawUrlForGitHubBlob(url('https://github.com/example/r')), isNull);
    });
  });

  group('addresses', () {
    test('MediaRepoInput.normalize adds https and refuses what is not an address', () {
      expect(normalizeRepoAddress('  example.org/index.json '), url('https://example.org/index.json'));
      expect(normalizeRepoAddress('http://example.org/a'), url('http://example.org/a'));
      expect(normalizeRepoAddress('ftp://example.org/a'), isNull);
      expect(normalizeRepoAddress('not a link'), isNull);
      expect(normalizeRepoAddress('localhost/a'), isNull);
      expect(normalizeRepoAddress(''), isNull);
    });

    test('AppModel.repositoryLabel', () {
      expect(repositoryLabel(url('https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json')), 'extensions');
      expect(repositoryLabel(url('https://someone.github.io/repo/index.json')), 'someone');
      expect(repositoryLabel(url('https://www.example.org/index.json')), 'example.org');
    });

    test('RepositoryLinkCheck messages', () {
      expect(RepositoryLinkCheck.message(ApkFamily.aniyomi), startsWith('This is an Aniyomi anime extension repository.'));
      expect(RepositoryLinkCheck.message(ApkFamily.mihon), contains('they run through a Suwayomi server'));
      expect(
        RepositoryLinkCheck.message(null, field: RepositoryField.plugins),
        "This link isn't a repository Yorin can use. Paste a Nuvio manifest.json, a SkyStream repo.json or a bundle of repositories.",
      );
    });
  });

  group('AddLinkDetector', () {
    AddLinkDetector detector(Map<String, String> answers, {Set<String> indexes = const {}}) => AddLinkDetector(
          fetchText: (u) async => answers[u.toString()],
          looksLikeIndex: (u) async => indexes.contains(u.toString()),
        );

    test('a link without a scheme is read over https', () async {
      final found = await detector({'https://example.org/index.json': '[{"pkg":"en.a","file":"a.js"}]'}).detect('example.org/index.json');
      expect(found.kind, SourceLinkKind.mangaRepo);
      expect(found.target, url('https://example.org/index.json'));
      expect(found.siblings.map((s) => s.kind), [SourceLinkKind.aidokuList, SourceLinkKind.mediaRepo, SourceLinkKind.novelRepo]);
    });

    test('a GitHub file link is read from its raw file', () async {
      final found = await detector({'https://raw.githubusercontent.com/o/r/main/media.json': '[{"kind":"media"}]'})
          .detect('https://github.com/o/r/blob/main/media.json');
      expect(found.kind, SourceLinkKind.mediaRepo);
      expect(found.target, url('https://raw.githubusercontent.com/o/r/main/media.json'));
    });

    test('a GitHub repository page finds its index files', () async {
      final found = await detector(const {}, indexes: {
        'https://raw.githubusercontent.com/o/r/repo/index.min.json',
        'https://raw.githubusercontent.com/o/r/HEAD/plugins.json',
      }).detect('https://github.com/o/r');
      expect(found.kind, SourceLinkKind.aidokuList);
      expect(found.target, url('https://raw.githubusercontent.com/o/r/repo/index.min.json'));
      expect(found.siblings, [SiblingCandidate(SourceLinkKind.novelRepo, [url('https://raw.githubusercontent.com/o/r/HEAD/plugins.json')])]);
    });

    test('a bare server root asks the Jellyfin info page', () async {
      final found = await detector({
        'https://media.example.org/System/Info/Public': '{"ProductName":"Jellyfin Server","ServerName":"Home","Id":"1","Version":"10"}',
      }).detect('https://media.example.org');
      expect(found.kind, SourceLinkKind.jellyfinServer);
    });

    test('text that is no address', () async {
      final found = await detector(const {}).detect('hello world');
      expect(found.isAddress, isFalse);
      final stremio = await detector(const {}).detect('stremio://torrentio.strem.fun/manifest.json');
      expect(stremio.isAddress, isTrue);
      expect(stremio.kind, SourceLinkKind.stremioAddon);
    });

    test('an add-repo link is unwrapped', () async {
      final found = await detector({'https://example.org/index.min.json': '{"index_v2":[]}'})
          .detect('tachiyomi://add-repo?url=https://example.org/index.min.json');
      expect(found.kind, SourceLinkKind.unsupported);
    });
  });

  group('the sheet', () {
    test('an Aidoku list is read as MangaKit reads it', () {
      final list = parseAidokuList(
        '{"name":"Aidoku Community","sources":[{"id":"en.a","name":"A","version":3,"iconURL":"icons/a.png","downloadURL":"a.aix","languages":["en"],"contentRating":2},'
        '{"id":"multi.b","name":"B","version":1,"downloadURL":"b.aix","languages":["en","fr"]}]}',
        url('https://example.org/list/index.min.json'),
        runnable: false,
      );
      expect(list.name, 'Aidoku Community');
      expect(list.items.map((e) => e.lang), ['en', 'all']);
      expect(list.items.first.iconUrl, 'https://example.org/list/icons/a.png');
      expect(list.items.first.nsfw, isTrue);
      expect(list.items.every((e) => !e.runnable), isTrue);
      expect(
        () => parseAidokuList('[{"id":"a","file":"a.js"}]', url('https://example.org/index.min.json'), runnable: true),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('old versions of Aidoku'))),
      );
    });

    test('format labels and sibling lines', () {
      expect(RepoPreview.formatLabel(SourceLinkKind.mediaRepo), 'Anime and movie repo');
      expect(RepoPreview.formatLabel(SourceLinkKind.aidokuList), 'Aidoku list');
      expect(RepoSibling(SourceLinkKind.mediaRepo, url('https://x.org/media.json'), 12).message, 'This repository also has 12 anime and movie sources');
      expect(RepoSibling(SourceLinkKind.mangaRepo, url('https://x.org/index.json'), 1).message, 'This repository also has 1 manga source');
    });

    test('a media entry is Anime unless it is only films and series', () {
      MediaRepoEntry entry(List<String> types) => MediaRepoEntry(
            repository: url('https://x.org/media.json'),
            format: MediaRepoFormat.zangetsu,
            scriptId: 's',
            name: 'S',
            types: types,
            scriptUrl: url('https://x.org/s.js'),
          );
      expect(mediaCatalogEntry(entry(['anime']), installed: false).tabs, {SourcesTab.anime});
      expect(mediaCatalogEntry(entry(['movie', 'tv']), installed: false).tabs, {SourcesTab.moviesTV});
      expect(mediaCatalogEntry(entry(['anime', 'movie']), installed: false).unverified, isTrue);
    });
  });

  group('pages', () {
    CatalogEntry entry(String id, Set<SourcesTab> tabs, {bool update = false}) => CatalogEntry(
          id: id,
          runtime: CatalogRuntime.js,
          pkg: id,
          name: id,
          lang: 'en',
          versionName: '1.4.3',
          repository: 'r',
          tabs: tabs,
          installed: update,
          hasUpdate: update,
        );

    test('a repository page lists its kinds in chip order', () {
      expect(
        SourcesLogic.kinds([
          entry('a', {SourcesTab.anime}),
          entry('b', {SourcesTab.manga}),
          entry('c', {SourcesTab.anime, SourcesTab.moviesTV}),
        ]),
        [(SourcesTab.manga, 1), (SourcesTab.anime, 2), (SourcesTab.moviesTV, 1)],
      );
    });

    test('an update says which version it brings, in each runtime form', () {
      // iOS: a JS package's versions as the index has them; the default detail (media, novels, Mihon) has "v".
      final js = CatalogEntry(
        id: 'js:a', runtime: CatalogRuntime.js, pkg: 'a', name: 'a', lang: 'en', versionName: '1.4.3', repository: 'r',
        tabs: const {SourcesTab.manga}, installed: true, hasUpdate: true, detail: 'English · 1.4.3',
      );
      expect(SourcesLogic.versionLine(js, installedVersion: '1.4.2'), 'English · 1.4.2 → 1.4.3');
      expect(SourcesLogic.versionLine(entry('a', {SourcesTab.manga}, update: true), installedVersion: 'v1.4.2'), 'English · v1.4.2 → v1.4.3');
      expect(SourcesLogic.versionLine(entry('a', {SourcesTab.manga})), 'English');
    });
  });
}
