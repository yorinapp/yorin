import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/runtime/aix/method_channel_aix_runtime.dart';
import 'package:yorin_aix/yorin_aix.dart';

const _channel = MethodChannel('yorin/aix');

/// Answers `yorin/aix` calls with [answer] and records them as `(method, args)`.
List<(String, Map<String, Object?>)> _mockHost(Object? Function(String method, Map<String, Object?> args) answer) {
  final calls = <(String, Map<String, Object?>)>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
    expect(call.method, 'call');
    final arguments = (call.arguments as Map).cast<String, Object?>();
    final method = arguments['method']! as String;
    final args = (jsonDecode(arguments['json']! as String) as Map).cast<String, Object?>();
    calls.add((method, args));
    final result = answer(method, args);
    if (result is _Error) return jsonEncode({'error': {'code': result.code, 'message': result.message}});
    return jsonEncode({'result': result});
  });
  return calls;
}

class _Error {
  const _Error(this.code, this.message);
  final String code;
  final String message;
}

const _installedJson = {
  'id': 'en.example',
  'appId': 1234567890123,
  'name': 'Example',
  'lang': 'en',
  'languages': ['en'],
  'version': 4,
  'iconUrl': 'file:///icons/en.example.png',
  'nsfw': false,
  'baseUrl': 'https://example.org',
  'supportsLatest': true,
  'list': 'https://lists.example/index.min.json',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const runtime = MethodChannelAixRuntime();

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));

  test('fetchList reads the entries with their resolved addresses and keeps the raw entry for install', () async {
    final calls = _mockHost((method, args) => {
          'url': 'https://lists.example/index.min.json',
          'name': 'Community',
          'sources': [
            {
              'id': 'en.example',
              'name': 'Example',
              'version': 4,
              'downloadURL': 'sources/en.example-v4.aix',
              'iconURL': 'icons/en.example.png',
              'languages': ['en'],
              'contentRating': 2,
              'packageUrl': 'https://lists.example/sources/en.example-v4.aix',
              'iconUrl': 'https://lists.example/icons/en.example.png',
              'lang': 'en',
              'nsfw': true,
            },
            {'name': 'no id'},
          ],
        });
    final entries = await runtime.fetchList(Uri.parse('https://lists.example/index.min.json'));
    expect(calls.single.$1, 'fetchList');
    expect(calls.single.$2['url'], 'https://lists.example/index.min.json');
    expect(entries, hasLength(1));
    final entry = entries.single;
    expect(entry.info.id, 'en.example');
    expect(entry.info.lang, 'en');
    expect(entry.info.nsfw, isTrue);
    expect(entry.info.iconUrl, 'https://lists.example/icons/en.example.png');
    expect(entry.packageUrl.toString(), 'https://lists.example/sources/en.example-v4.aix');
    expect(entry.listName, 'Community');
    expect(entry.json['downloadURL'], 'sources/en.example-v4.aix');
    expect(entry.json.containsKey('packageUrl'), isFalse);
  });

  test('install with onProgress sends a progressId and reports the host progress calls', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = _mockHost((method, args) => method == 'install' ? _installedJson : null);
    final seen = <double>[];
    final entry = AixJson.entry(
      {'id': 'en.example', 'name': 'Example', 'version': 4, 'downloadURL': 'en.example.aix', 'languages': ['en']},
      listUrl: Uri.parse('https://lists.example/index.min.json'),
    )!;
    // The host's progress call arrives while the install is answered.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      final arguments = (call.arguments as Map).cast<String, Object?>();
      final args = (jsonDecode(arguments['json']! as String) as Map).cast<String, Object?>();
      calls.add((arguments['method']! as String, args));
      for (final fraction in [0.25, 1.0]) {
        await messenger.handlePlatformMessage(
          _channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall('progress', {'id': args['progressId'], 'fraction': fraction})),
          (_) {},
        );
      }
      return jsonEncode({'result': _installedJson});
    });
    await runtime.install(entry, onProgress: seen.add);
    expect(calls.single.$2['progressId'], isA<String>());
    expect(seen, [0.25, 1.0]);
  });

  test('install sends the list entry and its list; installed and uninstall', () async {
    final calls = _mockHost((method, args) => switch (method) {
          'install' => _installedJson,
          'installed' => {
              'installed': [_installedJson],
              'broken': [
                {'id': 'en.broken', 'reason': 'Bad module'},
              ],
            },
          _ => null,
        });
    final entry = AixJson.entry(
      {'id': 'en.example', 'name': 'Example', 'version': 4, 'downloadURL': 'en.example.aix', 'languages': ['en']},
      listUrl: Uri.parse('https://lists.example/index.min.json'),
    )!;
    final installed = await runtime.install(entry);
    expect(calls[0].$1, 'install');
    expect(calls[0].$2['list'], 'https://lists.example/index.min.json');
    expect((calls[0].$2['entry']! as Map)['downloadURL'], 'en.example.aix');
    expect(installed.single.appId, 1234567890123);
    expect(installed.single.supportsLatest, isTrue);

    final state = await runtime.installed();
    expect(state.sources.single.listUrl, 'https://lists.example/index.min.json');
    expect(state.broken.single, (id: 'en.broken', reason: 'Bad module'));

    final sources = await runtime.loadInstalled();
    expect(sources.single.id, 1234567890123);
    expect(sources.single.kind, SourceKind.aidoku);
    expect((sources.single as WebsiteSource).baseUrl, 'https://example.org');

    await runtime.uninstall('en.example');
    expect(calls.last.$1, 'uninstall');
    expect(calls.last.$2, {'id': 'en.example'});
  });

  group('AixMangaSource', () {
    final source = AixMangaSource(AixJson.info(_installedJson), const AixChannel());

    test('listings, search with filters, details, chapters and pages', () async {
      final calls = _mockHost((method, args) => switch (method) {
            'popular' || 'latest' || 'search' => {
                'mangas': [
                  {'url': 'm/1', 'title': 'One', 'thumbnailUrl': 'https://img/1.jpg', 'genres': ['Action'], 'status': 1},
                ],
                'hasNextPage': true,
              },
            'filters' => [
                {'type': 'Select', 'name': 'Sort', 'values': ['A', 'B'], 'state': 0},
              ],
            'details' => {'url': 'other', 'title': 'One', 'description': 'About', 'status': 2, 'initialized': true},
            'chapters' => [
                {'url': 'm/1\tc/1', 'name': 'Chapter 1', 'dateUpload': 1700000000000, 'chapterNumber': 1.0},
              ],
            'pages' => [
                {'index': 0, 'url': '', 'imageUrl': 'https://img/p1.jpg'},
              ],
            'image' => {'path': '/tmp/page.img'},
            'imageRequest' => {'url': 'https://img/p1.jpg', 'headers': {'Referer': 'https://example.org/'}},
            _ => null,
          });
      final popular = await source.popular(2);
      expect(calls.last.$1, 'popular');
      expect(calls.last.$2, {'source': 1234567890123, 'page': 2});
      expect(popular.hasNextPage, isTrue);
      expect(popular.mangas.single.genres, ['Action']);
      expect(popular.mangas.single.status, MangaStatus.ongoing);

      final filters = await source.filters();
      (filters.single! as Map)['state'] = 1;
      await source.searchWithFilters('q', 1, filters);
      expect(calls.last.$1, 'search');
      expect(calls.last.$2['query'], 'q');
      expect(((calls.last.$2['filters']! as List).single as Map)['state'], 1);

      const manga = SourceManga(url: 'm/1', title: 'One');
      final details = await source.details(manga);
      expect(details.url, 'm/1');
      expect(details.description, 'About');
      expect(details.status, MangaStatus.completed);
      expect((calls.last.$2['manga']! as Map)['url'], 'm/1');

      final chapters = await source.chapters(manga);
      expect(chapters.single.url, 'm/1\tc/1');
      expect(chapters.single.dateUpload, 1700000000000);

      final pages = await source.pages(chapters.single);
      expect((calls.last.$2['chapter']! as Map)['url'], 'm/1\tc/1');
      expect(pages.single.imageUrl, 'https://img/p1.jpg');

      expect(await source.imageUrl(pages.single), Uri.file('/tmp/page.img').toString());
      final request = await source.imageRequest(pages.single);
      expect(request.headers['Referer'], 'https://example.org/');
    });

    test('an error answer throws its code and message', () async {
      _mockHost((method, args) => const _Error('http', 'HTTP 503 from example.org'));
      await expectLater(
        source.popular(1),
        throwsA(isA<AixHostException>()
            .having((e) => e.code, 'code', 'http')
            .having((e) => e.message, 'message', 'HTTP 503 from example.org')),
      );
    });
  });

  test('without the plugin the channel reports it as unsupported', () async {
    await expectLater(
      const AixChannel(channel: MethodChannel('yorin/aix-missing')).result('installed'),
      throwsA(isA<AixHostException>().having((e) => e.isUnsupported, 'isUnsupported', isTrue)),
    );
  });
}
