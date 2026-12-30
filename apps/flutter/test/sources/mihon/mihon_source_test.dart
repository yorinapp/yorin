import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/mihon/mihon_cover_routing.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/mihon/mihon_source.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

/// The plugin's channel answered by a scripted host: each call is recorded with its decoded arguments.
class ScriptedChannel {
  ScriptedChannel(this.answers, {this.delay = Duration.zero}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final args = (call.arguments as Map).cast<String, Object?>();
      final method = args['method']! as String;
      calls.add((method, (jsonDecode(args['json']! as String) as Map).cast<String, Object?>()));
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      final answer = answers[method];
      if (answer == null) return jsonEncode({'error': {'code': 'unknownMethod', 'message': method}});
      return jsonEncode(answer);
    });
  }

  static const channel = MethodChannel('yorin/extensions');
  final Map<String, Object?> answers;
  final Duration delay;
  final calls = <(String, Map<String, Object?>)>[];

  void dispose() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sourceId = '6628183722287643656';
  final info = MihonSourceInfo.fromJson({
    'id': sourceId,
    'name': 'Example Source',
    'lang': 'en',
    'supportsLatest': true,
    'pkgName': 'eu.kanade.tachiyomi.extension.en.example',
    'baseUrl': 'https://example.org',
    'family': 'manga',
    'headers': {'Referer': 'https://example.org/'},
  });

  late ScriptedChannel channel;
  late MihonSource source;

  setUp(() {
    MihonSource.resetHostCapabilities();
    channel = ScriptedChannel({
      'popular': {
        'result': {
          'mangas': [
            {
              'url': '/m/1',
              'title': 'One',
              'thumbnailUrl': 'https://example.org/1.jpg',
              'status': 1,
              'genre': 'Action, Drama',
              'updateStrategy': 'ALWAYS_UPDATE',
              'initialized': false,
              'memo': {'slug': 'one'},
            },
          ],
          'hasNextPage': true,
        },
      },
      'update': {
        'result': {
          'manga': {
            'url': '/m/1',
            'title': 'One',
            'author': 'Someone',
            'description': 'About one.',
            'status': 2,
            'initialized': true,
          },
          'chapters': [
            {'url': '/c/2', 'name': 'Chapter 2', 'dateUpload': 1700000000000, 'chapterNumber': 2.0, 'memo': {'k': 2}},
            {'url': '/c/1', 'name': 'Chapter 1', 'dateUpload': 0, 'chapterNumber': 1.0, 'scanlator': 'Team'},
          ],
        },
      },
      'pages': {
        'result': [
          {'index': 0, 'url': '', 'imageUrl': 'https://img.example.org/0.jpg'},
          {'index': 1, 'url': '/p/1', 'imageUrl': null},
        ],
      },
      'image': {
        'result': {'imageUrl': 'https://img.example.org/0.jpg', 'contentType': 'image/jpeg', 'path': '/cache/a b.jpg'},
      },
    });
    source = MihonSource(info, MethodChannelExtensionHost());
  });

  tearDown(() => channel.dispose());

  test('a source keeps its 63-bit id, name and headers', () {
    expect(source.id.toString(), sourceId);
    expect(source.kind, SourceKind.mihon);
    expect(source.supportsLatest, isTrue);
    expect(source.headers, {'Referer': 'https://example.org/'});
  });

  test('popular sends the source id as a string and maps the page', () async {
    final page = await source.popular(2);
    expect(channel.calls.single.$1, 'popular');
    expect(channel.calls.single.$2, {'source': sourceId, 'page': 2});
    expect(page.hasNextPage, isTrue);
    final manga = page.mangas.single;
    expect(manga.url, '/m/1');
    expect(manga.thumbnailUrl, 'https://example.org/1.jpg');
    expect(manga.status, MangaStatus.ongoing);
    expect(manga.genres, ['Action', 'Drama']);
  });

  test('details sends the manga in host form with its memo and merges the answer', () async {
    final listed = (await source.popular(1)).mangas.single;
    final details = await source.details(listed);
    final (method, args) = channel.calls.last;
    expect(method, 'update');
    expect(args['source'], sourceId);
    expect(args['manga'], {
      'url': '/m/1',
      'title': 'One',
      'genre': 'Action, Drama',
      'status': 1,
      'thumbnailUrl': 'https://example.org/1.jpg',
      'initialized': false,
      'memo': {'slug': 'one'},
    });
    expect(args['fetchDetails'], isTrue);
    expect(args['fetchChapters'], isTrue);
    expect(args['chapters'], isEmpty);
    expect(details.author, 'Someone');
    expect(details.status, MangaStatus.completed);
    expect(details.thumbnailUrl, 'https://example.org/1.jpg');
    expect(details.initialized, isTrue);
  });

  test('opening a title is one host update, details and chapters sharing it', () async {
    channel.dispose();
    channel = ScriptedChannel(channel.answers, delay: const Duration(milliseconds: 30));
    final manga = const SourceManga(url: '/m/1', title: 'One');
    final results = await Future.wait<Object?>([source.details(manga), source.chapters(manga)]);
    expect(channel.calls.where((c) => c.$1 == 'update'), hasLength(1));
    expect(channel.calls.where((c) => c.$1 == 'details' || c.$1 == 'chapters'), isEmpty);
    expect((results[0]! as SourceManga).author, 'Someone');
    expect((results[1]! as List<SourceChapter>).map((c) => c.name), ['Chapter 2', 'Chapter 1']);
    // Once it has answered, the next open asks again.
    await source.chapters(manga);
    expect(channel.calls.where((c) => c.$1 == 'update'), hasLength(2));
  });

  test('update sends the stored chapters with their memos, and can skip the details', () async {
    await source.chapters(const SourceManga(url: '/m/1', title: 'One'));
    final update = await source.update(
      const SourceManga(url: '/m/1', title: 'One'),
      existing: const [SourceChapter(url: '/c/2', name: 'Chapter 2', chapterNumber: 2)],
      fetchDetails: false,
    );
    final args = channel.calls.last.$2;
    expect(args['fetchDetails'], isFalse);
    expect(args['fetchChapters'], isTrue);
    expect(args['chapters'], [
      {'url': '/c/2', 'name': 'Chapter 2', 'dateUpload': 0, 'chapterNumber': 2.0, 'memo': {'k': 2}},
    ]);
    expect(update.chapters, hasLength(2));
  });

  test('a host without update gets details then chapters, one after the other', () async {
    channel.dispose();
    channel = ScriptedChannel({
      'details': {'result': {'url': '/m/1', 'title': 'One', 'author': 'Old host'}},
      'chapters': {
        'result': [
          {'url': '/c/1', 'name': 'Chapter 1'},
        ],
      },
    }, delay: const Duration(milliseconds: 20));
    final manga = const SourceManga(url: '/m/1', title: 'One');
    final results = await Future.wait<Object?>([source.details(manga), source.chapters(manga)]);
    expect((results[0]! as SourceManga).author, 'Old host');
    expect((results[1]! as List<SourceChapter>).single.name, 'Chapter 1');
    expect(channel.calls.map((c) => c.$1), ['update', 'details', 'chapters']);
    // The host is remembered as old: the next title skips the failed attempt.
    await source.details(const SourceManga(url: '/m/2', title: 'Two'));
    expect(channel.calls.map((c) => c.$1).where((m) => m == 'update'), hasLength(1));
  });

  test('chapters and pages round-trip, the chapter memo going back to the host', () async {
    final manga = const SourceManga(url: '/m/1', title: 'One');
    final chapters = await source.chapters(manga);
    expect(chapters.map((c) => c.name), ['Chapter 2', 'Chapter 1']);
    expect(chapters.first.dateUpload, 1700000000000);
    expect(chapters.last.scanlator, 'Team');

    final pages = await source.pages(chapters.first);
    expect(channel.calls.last.$2['chapter'], {
      'url': '/c/2',
      'name': 'Chapter 2',
      'dateUpload': 1700000000000,
      'chapterNumber': 2.0,
      'memo': {'k': 2},
    });
    expect(pages.map((p) => p.imageUrl), ['https://img.example.org/0.jpg', null]);
    expect(pages.last.url, '/p/1');
  });

  test('a page image is the file the host downloaded, as a file URI', () async {
    final url = await source.imageUrl(const ReaderPage(index: 1, url: '/p/1'));
    expect(channel.calls.single.$2['page'], {'index': 1, 'url': '/p/1'});
    expect(url, Uri.file('/cache/a b.jpg').toString());
    expect(Uri.parse(url).toFilePath(), '/cache/a b.jpg');
  });

  group("the iOS runtime's host answers the image bytes, not a file", () {
    final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3];

    test('a page image is its data as a data: URI the page loader decodes', () async {
      channel.answers['image'] = {
        'result': {'imageUrl': '/data/abc/1.jpg', 'contentType': 'image/jpeg; charset=binary', 'data': base64Encode(jpeg)},
      };
      final url = await source.imageUrl(const ReaderPage(index: 1, url: '/p/1', imageUrl: '/data/abc/1.jpg'));
      expect(channel.calls.single.$2['page'], {'index': 1, 'url': '/p/1', 'imageUrl': '/data/abc/1.jpg'});
      expect(url, startsWith('data:image/jpeg;base64,'));
      expect(UriData.parse(url).contentAsBytes(), jpeg);
    });

    test('without a content type the data still loads', () async {
      channel.answers['image'] = {
        'result': {'imageUrl': 'https://cdn.example.org/1.jpg', 'data': base64Encode(jpeg)},
      };
      final url = await source.imageUrl(const ReaderPage(index: 0, url: ''));
      expect(UriData.parse(url).contentAsBytes(), jpeg);
      expect(url, isNot(contains('cdn.example.org')), reason: "never the CDN address without the source's client");
    });

    test('a host with neither file nor data gives the address, relative ones against the site', () async {
      channel.answers['image'] = {
        'result': {'imageUrl': '/data/abc/1.jpg'},
      };
      expect(await source.imageUrl(const ReaderPage(index: 0, url: '')), 'https://example.org/data/abc/1.jpg');
    });

    test('a cover comes through the host as bytes (native fetchCover)', () async {
      channel.answers['cover'] = {
        'result': {'imageUrl': 'https://example.org/c.jpg', 'contentType': 'image/jpeg', 'data': base64Encode(jpeg)},
      };
      expect(await source.coverBytes('https://example.org/c.jpg'), jpeg);
      expect(channel.calls.single.$1, 'cover');
      expect(channel.calls.single.$2, {'source': sourceId, 'url': 'https://example.org/c.jpg'});
    });

    test('without listed headers the source sends its site as Referer (native AppModel.referer)', () {
      final ios = MihonSource(MihonSourceInfo.fromJson({'id': sourceId, 'name': 'x', 'lang': 'en', 'baseUrl': 'https://example.org'}),
          MethodChannelExtensionHost());
      expect(ios.headers, {'Referer': 'https://example.org/'});
      expect(source.headers, {'Referer': 'https://example.org/'}, reason: "Android's listed headers stay");
    });
  });

  group('covers route through the host by Referer (native LocalCoverRouting)', () {
    test('only covers asked for with an installed source site as Referer are routed', () {
      final routing = MihonCoverRouting()..set([source]);
      expect(routing.sourceFor(source.headers), same(source));
      expect(routing.sourceFor({'Referer': 'https://other.org/'}), isNull);
      expect(routing.sourceFor(const {}), isNull);
      routing.set(const []);
      expect(routing.sourceFor(source.headers), isNull);
    });

    test("a cover the host can't fetch falls back to the plain request with the headers", () async {
      channel.answers['cover'] = {
        'error': {'code': 'http', 'message': 'HTTP 403'},
      };
      Map<String, String>? sent;
      final image = MihonCoverImage('https://example.org/c.jpg', source: source, headers: source.headers,
          plain: (url, headers) async {
        sent = headers;
        return Uint8List.fromList([9]);
      });
      expect(await image.loadBytes(), [9]);
      expect(sent, {'Referer': 'https://example.org/'});
      expect(image, MihonCoverImage('https://example.org/c.jpg', source: MihonSource(info, MethodChannelExtensionHost())),
          reason: 'keyed by source id and address, so a rebuilt source list keeps the cached image');
    });
  });

  test('a host error surfaces as ExtensionHostException', () async {
    channel.answers['latest'] = {
      'error': {'code': 'http', 'message': 'HTTP 503'},
    };
    await expectLater(
      source.latest(1),
      throwsA(isA<ExtensionHostException>().having((e) => e.code, 'code', 'http')),
    );
  });

  test('every source id in contracts/fixtures/extension-host/source-ids.json survives the mapping', () {
    final file = File('../../contracts/fixtures/extension-host/source-ids.json');
    final cases = (jsonDecode(file.readAsStringSync()) as Map)['cases'] as List;
    expect(cases, isNotEmpty);
    for (final c in cases.cast<Map>()) {
      final id = c['id'] as String;
      expect(MihonSourceInfo.fromJson({'id': id, 'name': 'x', 'lang': 'en'}).hostId, id, reason: c['name'] as String);
    }
  });
}
