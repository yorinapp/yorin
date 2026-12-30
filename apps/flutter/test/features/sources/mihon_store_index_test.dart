import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/mihon_store_index.dart';
import 'package:yorin/features/sources/repository_siblings.dart';
import 'package:yorin/features/sources/source_links.dart';

/// `contracts/fixtures/extension-host/repo-index-v2.json` and its `index-v2/` files: Mihon's protobuf store index
/// (`index.pb`) decodes to the same store and extensions Android's `ExtensionIndex` reads (MangaCore
/// `MihonStoreIndexTests`).
void main() {
  const folder = '../../contracts/fixtures/extension-host';
  final spec = jsonDecode(File('$folder/repo-index-v2.json').readAsStringSync()) as Map<String, Object?>;
  List<int> file(String name) => File('$folder/index-v2/$name').readAsBytesSync();

  Map<String, Object?> json(MihonStoreExtension e) => {
    'name': e.name,
    'pkg': e.packageName,
    'apkUrl': e.apkUrl,
    'iconUrl': e.iconUrl,
    'libVersion': double.tryParse(e.extensionLib),
    'versionCode': e.versionCode,
    'versionName': e.versionName,
    'lang': e.language,
    'contentWarning': e.contentWarningName,
    'sources': [
      for (final s in e.sources) {'id': s.id.toString(), 'name': s.name, 'lang': s.language, 'baseUrl': s.homeUrl},
    ],
  };

  group('index', () {
    for (final item in (spec['index']! as List).cast<Map<String, Object?>>()) {
      test(item['name']! as String, () {
        final data = file(item['file']! as String);
        final expect_ = item['expect']! as Map<String, Object?>;
        if ((item['file']! as String).endsWith('.gz') || expect_['kind'] == 'error') {
          // A gzipped JSON store index is read as JSON, not protobuf; a truncated one is refused.
          expect(() => MihonStoreIndex.decode(data), throwsFormatException);
          return;
        }
        final store = MihonStoreIndex.decode(data);
        final want = expect_['store']! as Map<String, Object?>;
        expect(store.name, want['name']);
        expect(store.badgeLabel, want['badgeLabel']);
        expect(store.signingKey, want['signingKey']);
        expect(store.website, want['website']);
        expect(store.discord, want['discord']);
        expect(store.extensionListUrl, want['extensionListUrl']);
        final extensions = expect_['extensions'];
        if (extensions == null) {
          expect(store.extensions, isNull);
        } else {
          expect([for (final e in store.extensions!) json(e)], extensions);
        }
      });
    }
  });

  group('separate list', () {
    for (final item in (spec['extensions']! as List).cast<Map<String, Object?>>()) {
      test(item['name']! as String, () {
        final got = MihonStoreIndex.decodeList(file(item['file']! as String));
        expect([for (final e in got) json(e)], item['expect']);
      });
    }
  });

  test('a protobuf store is told by its first bytes', () {
    expect(MihonStoreIndex.looksLikeStore(file('index.pb')), isTrue);
    expect(MihonStoreIndex.looksLikeStore(file('store-remote.pb')), isTrue);
    expect(MihonStoreIndex.looksLikeStore(utf8.encode('[{}]')), isFalse);
    expect(MihonStoreIndex.looksLikeStore(utf8.encode('<html>')), isFalse);
  });

  test('GitHub pages and raw folders also try index.pb, last', () {
    final page = RepositorySiblings.candidatesForGitHubPage(Uri.parse('https://github.com/example/extensions'));
    expect(page.map((c) => c.kind).toList(), [
      SourceLinkKind.mangaRepo,
      SourceLinkKind.aidokuList,
      SourceLinkKind.mediaRepo,
      SourceLinkKind.novelRepo,
      SourceLinkKind.unsupported,
    ]);
    expect(page.last.urls.map((u) => u.toString()).toList(), [
      'https://raw.githubusercontent.com/example/extensions/HEAD/index.pb',
      'https://raw.githubusercontent.com/example/extensions/repo/index.pb',
    ]);
    final raw = RepositorySiblings.candidatesForGitHubPage(Uri.parse('https://raw.githubusercontent.com/example/ext/repo'));
    expect(raw.last.urls.single.toString(), 'https://raw.githubusercontent.com/example/ext/repo/index.pb');
    expect(raw.first.urls.single.toString(), 'https://raw.githubusercontent.com/example/ext/repo/index.json');
    expect(RepositorySiblings.candidatesForGitHubPage(Uri.parse('https://raw.githubusercontent.com/example/ext')), isEmpty);
    expect(
      RepositorySiblings.candidatesForGitHubPage(Uri.parse('https://raw.githubusercontent.com/example/ext/repo/index.min.json')),
      isEmpty,
    );
  });
}
