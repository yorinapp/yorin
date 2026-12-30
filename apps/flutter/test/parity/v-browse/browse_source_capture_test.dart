// Parity capture of a source's page, as `design-reference/ios/browse-source-*.png` (Pepper&Carrot in French, the
// first episodes, without their covers: no network in a test), and its menu. Writes to
// `design-reference/flutter-ios/`.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/source_listing_screen.dart';
import 'package:yorin/sources/manga_source.dart';

import '../parity_harness.dart';

const _titles = [
  'The Potion Contest',
  'The Witches of Chaosah',
  'The Magic Contest',
  'The Festivities',
  'Potion of Flight',
  "The Dragon's Tooth",
  'The Knighting of Shichimi',
  "Pepper's Birthday Party",
  'The Tears of the Phoenix',
  'The Lost Earth',
  'The Wish',
  'The Mean Witch',
];

class _Source implements MangaSource {
  @override
  int get id => 1;
  @override
  String get name => 'Pepper&Carrot';
  @override
  String get lang => 'fr';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => true;
  @override
  Map<String, String> get headers => const {};
  static final _page = MangasPage([for (final t in _titles) SourceManga(url: '/$t', title: t)], hasNextPage: false);
  @override
  Future<MangasPage> search(String query, int page) async => _page;
  @override
  Future<MangasPage> popular(int page) async => _page;
  @override
  Future<MangasPage> latest(int page) async => _page;
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

final _overrides = [
  sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => [_Source()])]),
];

void main() {
  setUpAll(loadParityFonts);

  parityCapture('browse-source', tab: ParityTab.browse, pushed: true, overrides: _overrides, (context) => const SourceListingScreen(sourceId: 1));

  parityCapture(
    'browse-source-menu',
    tab: ParityTab.browse,
    pushed: true,
    overrides: _overrides,
    (context) => const SourceListingScreen(sourceId: 1),
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}
