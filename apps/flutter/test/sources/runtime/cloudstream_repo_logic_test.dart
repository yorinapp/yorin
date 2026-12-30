import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/servers/yorin_server_hub.dart' show CloudStreamRepoPreview;
import 'package:yorin/features/stremio/ui/stremio_addon_browse.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';
import 'package:yorin/sources/runtime/http_models.dart';
import 'package:yorin/sources/runtime/yorin_server/cloudstream_repo_logic.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';

/// Ports of iOS `CloudStreamRepoLogicTests` and `YorinServerClientTests.removingARepoSendsDeleteWithItsEncodedUrl`.
void main() {
  YorinServerExtension ext(String name, String? version, {String? installed}) =>
      YorinServerExtension(internalName: name, name: name, version: version, installedVersion: installed);

  test('repo links compare without scheme, case or slash', () {
    expect(CloudStreamRepoLogic.key('HTTPS://Example.com/repo.json/'), CloudStreamRepoLogic.key('example.com/repo.json'));
    expect(CloudStreamRepoLogic.key('cloudstreamrepo://example.com/r'), CloudStreamRepoLogic.key('https://example.com/r'));
  });

  test('a repo routes to the server that lists it, this iPhone first', () {
    const remote = CloudStreamHost(serverId: 1, isOnThisIPhone: false, isConnected: true, repoUrls: ['https://a/r']);
    const phone = CloudStreamHost(serverId: 2, isOnThisIPhone: true, isConnected: true, repoUrls: ['https://a/r/']);
    const other = CloudStreamHost(serverId: 3, isOnThisIPhone: false, isConnected: true, repoUrls: ['https://b/r']);
    expect(CloudStreamRepoLogic.serverHosting('https://a/r', [remote, phone, other]), 2);
    expect(CloudStreamRepoLogic.serverHosting('https://b/r', [remote, phone, other]), 3);
    expect(CloudStreamRepoLogic.serverHosting('https://c/r', [remote, phone, other]), isNull);
  });

  test('a connected server wins over a paused one', () {
    const paused = CloudStreamHost(serverId: 1, isOnThisIPhone: true, isConnected: false, repoUrls: ['https://a/r']);
    const live = CloudStreamHost(serverId: 2, isOnThisIPhone: false, isConnected: true, repoUrls: ['https://a/r']);
    expect(CloudStreamRepoLogic.serverHosting('https://a/r', [paused, live]), 2);
  });

  test('row actions follow install and update state', () {
    expect(CloudStreamRepoLogic.actions(ext('a', '3')), [CloudStreamAction.install]);
    expect(CloudStreamRepoLogic.actions(ext('a', '3', installed: '3')), [CloudStreamAction.remove]);
    expect(CloudStreamRepoLogic.actions(ext('a', '10', installed: '9')), [CloudStreamAction.update, CloudStreamAction.remove]);
    expect(CloudStreamRepoLogic.actions(ext('a', '2', installed: '9')), [CloudStreamAction.remove]);
    // Not plain numbers: compared as numbers within the text, as `.numeric` does.
    expect(CloudStreamRepoLogic.hasUpdate(ext('a', '1.10', installed: '1.9')), isTrue);
  });

  test('version line and progress words', () {
    expect(CloudStreamRepoLogic.versionLine(ext('a', '5', installed: '4')), 'Update to v5 · installed v4');
    expect(CloudStreamRepoLogic.versionLine(ext('a', '5')), 'v5');
    expect(CloudStreamRepoLogic.versionLine(ext('a', '5', installed: '5')), 'Installed · v5');
    expect(const CloudStreamWorking(CloudStreamAction.install).workingText, 'Installing…');
    expect(const CloudStreamWorking(CloudStreamAction.remove).workingText, 'Removing…');
    expect(const CloudStreamIdle().workingText, isNull);
    expect(const CloudStreamFailed('no').workingText, isNull);
  });

  test('updates first, then installed, then the rest', () {
    final list = [ext('c', '1'), ext('b', '1', installed: '1'), ext('a', '2', installed: '1')];
    expect(CloudStreamRepoLogic.ordered(list).map((e) => e.name), ['a', 'b', 'c']);
  });

  test('paused engine words', () {
    expect(
      CloudStreamRepoLogic.stateLine(isOnThisIPhone: true, isConnected: false, isChecking: true),
      'Starting extensions on this iPhone…',
    );
    expect(CloudStreamRepoLogic.stateLine(isOnThisIPhone: true, isConnected: true, isChecking: false), isNull);
    expect(CloudStreamRepoLogic.stateLine(isOnThisIPhone: false, isConnected: false, isChecking: false), "The server isn't answering.");
  });

  test('grouping keeps order, puts the lead first and leaves plain items out', () {
    final items = [('a', 'R1'), ('b', 'R2'), ('c', 'R1'), ('lead', 'R1'), ('z', '')];
    final result = CloudStreamRepoLogic.grouped(items, group: (i) => i.$2.isEmpty ? null : i.$2, isLead: (i) => i.$1 == 'lead');
    expect(result.plain.map((i) => i.$1), ['z']);
    expect(result.groups.map((g) => g.name), ['R1', 'R2']);
    expect(result.groups.first.items.map((i) => i.$1), ['lead', 'a', 'c']);
  });

  test('the repository cache survives a save and a load', () {
    const repo = YorinServerRepo(url: 'https://a/r', name: 'R', extensions: [
      YorinServerExtension(
        internalName: 'x',
        name: 'X',
        version: '2',
        installedVersion: '1',
        iconUrl: 'https://i',
        language: 'en',
        tvTypes: ['Anime'],
      ),
    ]);
    final text = CloudStreamRepoLogic.encodeCache({7: [repo]});
    expect(CloudStreamRepoLogic.decodeCache(text), {7: [repo]});
    expect(CloudStreamRepoLogic.decodeCache('nope'), isEmpty);
    expect(CloudStreamRepoLogic.decodeCache(null), isEmpty);
  });

  test('a notice says what finished', () {
    expect(const CloudStreamNotice(id: 1, name: 'AllMovieLand', action: CloudStreamAction.install).text,
        'AllMovieLand installed. Find it in Browse.');
    expect(const CloudStreamNotice(id: 1, name: 'A', action: CloudStreamAction.update).text, 'A updated.');
    expect(const CloudStreamNotice(id: 1, name: 'A', action: CloudStreamAction.remove).text, 'A removed.');
  });

  group('the client', () {
    final urls = ServerUrls(baseUrl: 'http://10.0.0.5:4610', token: 'WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE');

    test('removing a repo sends DELETE with its encoded url', () async {
      final http = _Http('{"removed":true}');
      await YorinServerClient(http: http).removeRepo(urls, 'https://example.org/a b/repo.json?x=1');
      final request = http.sent.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, endsWith('/repos'));
      expect(request.url.query, 'url=https%3A%2F%2Fexample.org%2Fa%20b%2Frepo.json%3Fx%3D1');
    });

    test('extensions read their icon, language and types', () async {
      const body = '[{"url":"https://r","name":"R","extensions":['
          '{"internalName":"A","name":"A","iconUrl":"https://i/a.png","language":"fr","types":["Movie"]},'
          '{"internalName":"B","name":"B","icon":"https://i/b.png","tvTypes":["Anime"]}]}]';
      final repos = await YorinServerClient(http: _Http(body)).repos(urls);
      final a = repos.single.extensions.first;
      final b = repos.single.extensions.last;
      expect(a.iconUrl, 'https://i/a.png');
      expect(a.language, 'fr');
      expect(a.tvTypes, ['Movie']);
      expect(b.iconUrl, 'https://i/b.png');
      expect(b.tvTypes, ['Anime']);
    });
  });

  test('a pasted repository is previewed with its name, description and extensions', () {
    final preview = CloudStreamRepoPreview.parse(
      'https://example.org/repo.json',
      '{"name":"Mega","description":"Lots","pluginLists":["https://example.org/p.json"]}',
      ['[{"name":"A"},{"internalName":"B"},{"name":"C"},{"name":"D"},{"name":"E"},{"name":"F"}]'],
    )!;
    expect(preview.name, 'Mega');
    expect(preview.description, 'Lots');
    expect(preview.extensions, ['A', 'B', 'C', 'D', 'E', 'F']);
    expect(preview.namesLine, 'A, B, C, D and 2 more');
    final bare = CloudStreamRepoPreview.parse('https://host.example/r.json', '{"name":""}', const [])!;
    expect(bare.name, 'host.example');
    expect(bare.description, isNull);
    expect(CloudStreamRepoPreview.parse('https://x', 'not json', const []), isNull);
  });

  group('add-on browse (iOS StremioAddonBrowseView)', () {
    const manifest = StremioManifest(
      id: 'x',
      name: 'X',
      version: '1',
      catalogs: [
        StremioCatalog(type: 'movie', id: 'top', name: 'Top'),
        StremioCatalog(
          type: 'series',
          id: 'genre',
          name: 'By genre',
          extra: [StremioExtra(name: 'genre', isRequired: true, options: ['Drama', 'Comedy'])],
        ),
        StremioCatalog(type: 'movie', id: 'search', name: 'Search', extra: [StremioExtra(name: 'search', isRequired: true)]),
      ],
    );

    test('a shelf per catalog that needs nothing typed; a required genre takes its first option', () {
      final shelves = StremioAddonBrowse.shelves(manifest);
      expect(shelves.map((s) => s.catalog.id), ['top', 'genre']);
      expect(shelves.last.extras, [(name: 'genre', value: 'Drama')]);
      expect(StremioAddonBrowse.searchCatalogs(manifest).map((c) => c.id), ['search']);
    });

    test('search results keep each title once', () {
      const a = StremioMetaPreview(id: 'tt1', type: 'movie', name: 'A');
      const b = StremioMetaPreview(id: 'tt2', type: 'movie', name: 'B');
      const a2 = StremioMetaPreview(id: 'tt1', type: 'series', name: 'A show');
      expect(StremioAddonBrowse.merge([[a, b], [a, a2]]).map((m) => m.name), ['A', 'B', 'A show']);
    });
  });
}

class _Http implements YorinServerHttp {
  _Http(this.body);
  final String body;
  final sent = <SourceHttpRequest>[];

  @override
  Future<Answer> send(SourceHttpRequest request) async {
    sent.add(request);
    return Answer(200, body);
  }
}
