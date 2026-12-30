import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/image_header.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/sources/demo/demo_images.dart';
import 'package:yorin/sources/demo/demo_source.dart';

/// A demo source whose pages point at http URLs, so the loader's fetcher is used.
class _HttpSource extends DemoSource {
  @override
  Map<String, String> get headers => const {'Referer': 'https://example.test/'};

  @override
  Future<String> imageUrl(ReaderPage page) async => 'https://example.test/${page.index}.bmp';
}

void main() {
  test('pages are fetched once with the source headers and sized from the header', () async {
    final calls = <String, Map<String, String>>{};
    final loader = PageLoader(
      source: _HttpSource(),
      fetch: (url, headers) async {
        calls[url] = headers;
        return encodeBmp(10, 30, (x, y) => 0);
      },
    );
    const page = ReaderPage(index: 1, url: 'p1');
    final results = await Future.wait([loader.load(page), loader.load(page)]);
    expect(calls.keys, ['https://example.test/1.bmp']);
    expect(calls.values.single['Referer'], 'https://example.test/');
    expect(results.first.size, const ImageSize(10, 30));
    expect(loader.sizeOf(page), const ImageSize(10, 30));
    expect(loader.peek(page), isNotNull);
    await loader.load(page);
    expect(calls, hasLength(1));
  });

  test('prefetch loads the next pages and swallows failures', () async {
    var fetched = 0;
    final loader = PageLoader(
      source: _HttpSource(),
      fetch: (url, headers) async {
        fetched++;
        if (url.endsWith('/3.bmp')) throw Exception('404');
        return encodeBmp(2, 2, (x, y) => 0);
      },
    );
    final pages = [for (var i = 0; i < 6; i++) ReaderPage(index: i, url: 'p$i')];
    loader.prefetch(pages, 1, count: 3);
    await pumpEventQueue();
    expect(fetched, 3);
    expect(loader.peek(pages[1]), isNotNull);
    expect(loader.peek(pages[3]), isNull);
    expect(loader.peek(pages[4]), isNull);
    // A failed page can be asked for again.
    await expectLater(loader.load(pages[3]), throwsException);
    expect(fetched, 4);
  });

  test('data: URIs are decoded without the fetcher', () async {
    final loader = PageLoader(source: DemoSource(), fetch: (url, headers) => throw StateError('no network'));
    final demo = DemoSource();
    final pages = await demo.pages(const SourceChapter(url: '/manga/0/chapter/1', name: 'Chapter 1'));
    final loaded = await loader.load(pages.first);
    expect(loaded.size, const ImageSize(160, 240));
  });

  test('the cache evicts the least recently used pages past its budget', () {
    final cache = PageBytesCache(maxBytes: 250);
    LoadedPage page(int size) => LoadedPage(Uint8List(size), null);
    cache.put('a', page(100));
    cache.put('b', page(100));
    expect(cache.get('a'), isNotNull); // a is now the most recent
    cache.put('c', page(100));
    expect(cache.get('b'), isNull);
    expect(cache.get('a'), isNotNull);
    expect(cache.totalBytes, 200);
    // One page bigger than the budget still stays, alone.
    cache.put('huge', page(400));
    expect(cache.length, 1);
    expect(cache.get('huge'), isNotNull);
  });

  test('a slow page is shared by every caller while it loads', () async {
    final gate = Completer<Uint8List>();
    var fetched = 0;
    final loader = PageLoader(source: _HttpSource(), fetch: (url, headers) {
      fetched++;
      return gate.future;
    });
    const page = ReaderPage(index: 0, url: 'p0');
    final a = loader.load(page);
    final b = loader.load(page);
    gate.complete(encodeBmp(1, 1, (x, y) => 0));
    await Future.wait([a, b]);
    expect(fetched, 1);
  });
}
