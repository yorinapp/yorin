import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/sources/hosted/hosted_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

/// Sources step 4 (docs/sources-everywhere.md): what the Android host's `hosted.*` calls answer and how the Add sheet
/// and the catalog read it. Example addresses only.
class _Host implements ExtensionHost {
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add((method, args));
    return switch (method) {
      'hosted.repo' => {
          'result': {
            'name': 'example-repo',
            'entries': [
              {'id': '7', 'pkg': 'shosetsu:7', 'name': 'Example Lua Novels', 'lang': 'en', 'version': '1.2.0', 'installed': true, 'installedVersion': '1.0.0'},
              {'id': '8', 'pkg': 'shosetsu:8', 'name': 'Another', 'lang': 'fr', 'version': '0.1.0', 'installed': false},
            ],
          },
        },
      'hosted.install' => {
          'result': {
            'pkgName': 'shosetsu:8',
            'name': 'Another',
            'versionName': '0.1.0',
            'versionCode': 1,
            'loaded': true,
            'sources': [
              {'id': '5311770000000000002', 'name': 'Another', 'lang': 'fr', 'pkgName': 'shosetsu:8', 'novel': true},
            ],
          },
        },
      _ => throw const ExtensionHostException('unsupported', 'not available here'),
    };
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

void main() {
  test('a repository line is its format and address', () {
    final repo = HostedRepoRef.parse('shosetsu|https://repo.example.test/index.json')!;
    expect(repo.format, 'shosetsu');
    expect(repo.url, 'https://repo.example.test/index.json');
    expect(repo.line, 'shosetsu|https://repo.example.test/index.json');
    expect(HostedRepoRef.parse('https://repo.example.test'), isNull);
    expect(HostedRepoRef.parse('mihon|https://repo.example.test'), isNull);
  });

  test('the host is asked for what each format needs', () {
    expect(const HostedOffer(format: 'kotatsu', url: 'https://x.example.test/p.jar').arguments, {'format': 'kotatsu', 'url': 'https://x.example.test/p.jar'});
    expect(const HostedOffer(format: 'ireader', url: 'https://x.example.test/a.apk').arguments, {'format': 'ireader', 'apkUrl': 'https://x.example.test/a.apk'});
    expect(
      const HostedOffer(format: 'shosetsu', repoUrl: 'https://x.example.test/index.json', id: '7').arguments,
      {'format': 'shosetsu', 'repoUrl': 'https://x.example.test/index.json', 'id': '7'},
    );
  });

  test('a repository lists its entries and which are installed', () async {
    final host = _Host();
    final listing = await HostedSources(host, onChanged: () {}).repository('shosetsu', 'https://repo.example.test/index.json');
    expect(listing.name, 'example-repo');
    expect(listing.entries.map((e) => e.pkg), ['shosetsu:7', 'shosetsu:8']);
    expect(listing.entries.first.hasUpdate, isTrue);
    expect(listing.entries.last.hasUpdate, isFalse);
    expect(host.calls.single.$1, 'hosted.repo');
  });

  test('install answers the loaded extension and reloads the sources', () async {
    var reloaded = 0;
    final extension = await HostedSources(_Host(), onChanged: () => reloaded++)
        .install(const HostedOffer(format: 'shosetsu', repoUrl: 'https://repo.example.test/index.json', id: '8'));
    expect(extension.pkgName, 'shosetsu:8');
    expect(extension.sources.single.novel, isTrue);
    expect(reloaded, 1);
  });

  test('a host without the calls says unsupported', () async {
    final host = _UnsupportedHost();
    await expectLater(
      HostedSources(host, onChanged: () {}).repository('shosetsu', 'https://repo.example.test/index.json'),
      throwsA(isA<ExtensionHostException>().having((e) => e.isUnsupported, 'unsupported', isTrue)),
    );
  });

  test('catalog entries are Novels offers of the hosted runtime', () {
    const entry = HostedRepoEntry(id: '7', pkg: 'shosetsu:7', name: 'Example Lua Novels', lang: 'en', version: '1.2.0', installed: false);
    final item = hostedCatalogEntry(entry, const HostedRepoRef('shosetsu', 'https://repo.example.test/index.json'), installed: false);
    expect(item.runtime, CatalogRuntime.hosted);
    expect(item.tabs, {SourcesTab.novels});
    expect(item.hosted!.id, '7');
    expect(item.hosted!.repoUrl, 'https://repo.example.test/index.json');
  });
}

class _UnsupportedHost implements ExtensionHost {
  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async =>
      throw const ExtensionHostException('unsupported', 'Not supported on iPhone yet');

  @override
  Stream<HostEvent> events() => const Stream.empty();
}
