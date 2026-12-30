import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/image_header.dart';
import 'package:yorin/sources/demo/demo_images.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

void main() {
  final demo = DemoSource();

  test('the demo source never takes the local source id', () {
    expect(demo.id, isNot(0));
    expect(demo.kind, SourceKind.demo);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Off by default, like the native app (first run shows the empty Browse state).
    expect(demoSourceEnabled, isFalse);
    expect(container.read(demoSourcesProvider), isEmpty);
  });

  test('popular pages through every title, latest in reverse, search filters', () async {
    final first = await demo.popular(1);
    expect(first.mangas, hasLength(demo.pageSize));
    expect(first.hasNextPage, isTrue);
    final last = await demo.popular(3);
    expect(last.hasNextPage, isFalse);
    expect(last.mangas.last.title, demo.titleOf(demo.titleCount - 1));
    expect((await demo.latest(1)).mangas.first.title, demo.titleOf(demo.titleCount - 1));
    final found = await demo.search(demo.titleOf(4).toUpperCase(), 1);
    expect(found.mangas.map((m) => m.title), contains(demo.titleOf(4)));
    expect((await demo.search('no such title', 1)).mangas, isEmpty);
  });

  test('details, newest-first chapters, and pages with drawn images', () async {
    final manga = (await demo.popular(1)).mangas[1];
    final details = await demo.details(manga);
    expect(details.initialized, isTrue);
    expect(details.genres, hasLength(3));
    expect(details.description, isNotEmpty);
    final chapters = await demo.chapters(details);
    expect(chapters.first.chapterNumber, greaterThan(chapters.last.chapterNumber));
    expect(chapters, hasLength(demo.chapterCountOf(1)));
    final pages = await demo.pages(chapters.last);
    expect(pages, hasLength(demo.pageCountOf(1, 1)));
    final url = await demo.imageUrl(pages.first);
    expect(url, startsWith('data:image/bmp;base64,'));
    final size = readImageSize(UriData.parse(url).contentAsBytes());
    expect(size, const ImageSize(160, 240));
  });

  test('the long-strip title has pages tall enough for the long strip', () async {
    final manga = (await demo.popular(1)).mangas[DemoSource.longStripIndex];
    final chapter = (await demo.chapters(manga)).last;
    final url = await demo.imageUrl((await demo.pages(chapter)).first);
    final size = readImageSize(UriData.parse(url).contentAsBytes())!;
    expect(size.aspect, greaterThanOrEqualTo(2.5));
  });

  test('BMP encoding stores rows bottom-up in BGR with padded rows', () {
    final bmp = encodeBmp(3, 2, (x, y) => y == 0 ? 0xFF0000 : 0x0000FF);
    expect(utf8.decode(bmp.sublist(0, 2)), 'BM');
    // Row size 3*3 = 9, padded to 12; the bottom row (y = 1, blue) is stored first.
    expect(bmp.length, 54 + 12 * 2);
    expect(bmp.sublist(54, 57), [0xFF, 0, 0]);
    expect(bmp.sublist(66, 69), [0, 0, 0xFF]);
  });

  test('hue colours stay in range', () {
    for (var h = 0.0; h < 720; h += 15) {
      final c = hueColor(h);
      expect(c, inInclusiveRange(0, 0xFFFFFF));
    }
  });
}
