// Parity captures of the Browse tab, as `design-reference/ios/browse-*.png` (Manga, Traditional: Pepper&Carrot in
// one row for its three languages), plus the options menu, a source
// row's long-press menu and the Show in Sources sheet. Writes to `design-reference/flutter-ios/`.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/browse/sources_screen.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/sources/manga_source.dart';

import '../parity_harness.dart';

class _Source implements MangaSource {
  _Source(this.id, this.name, this.lang);
  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => true;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> popular(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> latest(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

final browseOverrides = [
  sourceFamiliesProvider.overrideWithValue([
    Provider<List<MangaSource>>(
      (ref) => [_Source(1, 'Pepper&Carrot', 'fr'), _Source(2, 'Pepper&Carrot', 'en'), _Source(3, 'Pepper&Carrot', 'es')],
    ),
  ]),
  languageOrderProvider.overrideWithValue(const ['en', 'fr', 'es']),
  pinnedSourcesProvider.overrideWithValue(const {'2'}),
  lastUsedSourceProvider.overrideWithValue(1),
  sourceHealthStatusProvider(2).overrideWithValue(SourceHealthStatus.healthy),
];

void main() {
  setUpAll(loadParityFonts);

  parityCapture('browse', tab: ParityTab.browse, overrides: browseOverrides, (context) => const SourcesScreen());

  parityCapture(
    'browse-options-menu',
    tab: ParityTab.browse,
    overrides: browseOverrides,
    (context) => const SourcesScreen(),
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Browse options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  parityCapture(
    'browse-row-menu',
    tab: ParityTab.browse,
    overrides: browseOverrides,
    (context) => const SourcesScreen(),
    prepare: (tester) async {
      await tester.longPress(find.text('Pepper&Carrot').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  parityCapture(
    'browse-show-in-sources',
    tab: ParityTab.browse,
    overrides: browseOverrides,
    (context) => const SourcesScreen(),
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('View options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  parityCapture(
    'browse-add',
    tab: ParityTab.browse,
    overrides: browseOverrides,
    (context) => const SourcesScreen(),
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Add'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  // A mode with nothing installed and no repositories: the first-run card.
  parityCapture(
    'browse-empty',
    tab: ParityTab.browse,
    overrides: [
      sourceFamiliesProvider.overrideWithValue(const []),
    ],
    (context) => const SourcesScreen(),
  );
}

// Keeps the cupertino import used when the captures above change.
// ignore: unused_element
const _unused = CupertinoIcons.add;
