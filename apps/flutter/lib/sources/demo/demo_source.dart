/// An offline manga source for development and tests: titles, chapters and pages drawn locally (demo_images.dart),
/// so Browse, details and the reader work without network. Off by default in every build (the native app has no demo
/// source, so first run shows the empty Browse state): turn it on with `--dart-define=YORIN_DEMO_SOURCE=true`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/manga.dart';
import '../manga_source.dart';
import 'demo_images.dart';

/// Only with `--dart-define=YORIN_DEMO_SOURCE=true` (demos); never in release builds.
const demoSourceEnabled =
    bool.fromEnvironment('YORIN_DEMO_SOURCE') && !bool.fromEnvironment('dart.vm.product');

/// The demo source, for `sourceFamiliesProvider`; empty unless [demoSourceEnabled]. Tests override it.
final demoSourcesProvider = Provider<List<MangaSource>>(
  (ref) => demoSourceEnabled ? [DemoSource()] : const [],
);

class DemoSource implements MangaSource {
  DemoSource({this.titleCount = 30, this.pageSize = 12, this.delay = Duration.zero});

  /// In the debug-seed range the iOS app uses (7_770_xxx); 0 is the local source on every platform.
  static const sourceId = 7770100;

  /// The title whose pages are tall strips, to exercise the long-strip reader.
  static const longStripIndex = 2;

  final int titleCount;
  final int pageSize;

  /// Simulated latency; zero in tests so nothing waits on a timer.
  final Duration delay;

  final _covers = <int, String>{};
  final _pages = <String, String>{};

  static const _words = [
    'Moon', 'Lantern', 'River', 'Night', 'Paper', 'Crane', 'Ember', 'Garden', 'Signal', 'Harbor', //
    'Echo', 'Silver', 'Tide', 'Comet', 'Willow', 'Atlas',
  ];
  static const _genres = ['Action', 'Adventure', 'Comedy', 'Drama', 'Fantasy', 'Romance', 'Slice of Life', 'Sci-Fi'];
  // Noon UTC, so the date reads the same in every time zone the app shows it in.
  static final _base = DateTime.utc(2026, 11, 30, 12);

  @override
  int get id => sourceId;
  @override
  String get name => 'Demo';
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.demo;
  @override
  bool get supportsLatest => true;
  @override
  Map<String, String> get headers => const {};

  String titleOf(int index) => '${_words[index % _words.length]} ${_words[(index * 7 + 3) % _words.length]}'
      '${index >= _words.length ? ' ${index ~/ _words.length + 1}' : ''}';

  int chapterCountOf(int index) => 3 + index % 5;

  int pageCountOf(int index, int chapter) => 6 + (index + chapter) % 3;

  SourceManga _listing(int index) => SourceManga(
        url: '/manga/$index',
        title: titleOf(index),
        thumbnailUrl: _covers.putIfAbsent(index, () => bmpDataUri(demoCover(index))),
      );

  Future<T> _answer<T>(T Function() value) =>
      delay == Duration.zero ? Future.sync(value) : Future.delayed(delay, value);

  MangasPage _page(List<int> indices, int page) {
    final start = (page - 1) * pageSize;
    final slice = indices.skip(start).take(pageSize).map(_listing).toList();
    return MangasPage(slice, hasNextPage: start + pageSize < indices.length);
  }

  @override
  Future<MangasPage> popular(int page) =>
      _answer(() => _page([for (var i = 0; i < titleCount; i++) i], page));

  @override
  Future<MangasPage> latest(int page) =>
      _answer(() => _page([for (var i = titleCount - 1; i >= 0; i--) i], page));

  @override
  Future<MangasPage> search(String query, int page) => _answer(() {
        final needle = query.trim().toLowerCase();
        return _page([
          for (var i = 0; i < titleCount; i++)
            if (titleOf(i).toLowerCase().contains(needle)) i,
        ], page);
      });

  int _index(String mangaUrl) => int.parse(mangaUrl.split('/').last);

  @override
  Future<SourceManga> details(SourceManga manga) => _answer(() {
        final index = _index(manga.url);
        return _listing(index).merge(SourceManga(
          url: manga.url,
          title: titleOf(index),
          author: 'Demo Author ${index % 4 + 1}',
          artist: index.isEven ? 'Demo Artist' : null,
          description: '${titleOf(index)} is an offline demo title drawn on the device, so Browse, details and the '
              'reader can be tried without a network connection. Every page shows its number in large digits. '
              '${index == longStripIndex ? 'Its pages are tall strips, to try the long-strip reader. ' : ''}'
              'This text is long enough to need the More button under the description.',
          genres: [for (var g = 0; g < 3; g++) _genres[(index + g * 3) % _genres.length]],
          status: MangaStatus.values[1 + index % 2],
        ));
      });

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => _answer(() {
        final index = _index(manga.url);
        final count = chapterCountOf(index);
        // Newest first, as sources list them.
        return [
          for (var c = count; c >= 1; c--)
            SourceChapter(
              url: '${manga.url}/chapter/$c',
              name: 'Chapter $c',
              chapterNumber: c.toDouble(),
              dateUpload: _base.subtract(Duration(days: (count - c) * 7)).millisecondsSinceEpoch,
              scanlator: c.isEven ? 'Demo Scans' : null,
            ),
        ];
      });

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => _answer(() {
        final parts = chapter.url.split('/');
        final index = int.parse(parts[2]);
        final number = int.parse(parts.last);
        return [
          for (var p = 0; p < pageCountOf(index, number); p++)
            ReaderPage(index: p, url: 'demo-page:$index:$number:$p'),
        ];
      });

  @override
  Future<String> imageUrl(ReaderPage page) => _answer(() {
        if (page.imageUrl case final url?) return url;
        return _pages.putIfAbsent(page.url, () {
          final [_, index, chapter, number] = page.url.split(':').map(int.tryParse).toList();
          final tall = index == longStripIndex;
          return bmpDataUri(demoPage(index! * 31 + chapter!, number! + 1, height: tall ? 560 : 240));
        });
      });
}
