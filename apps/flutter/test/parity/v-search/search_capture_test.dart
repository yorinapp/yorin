// Parity captures of the Search tab, as `design-reference/ios/search-*.png` (Manga mode, three sources, no recent
// searches), plus the states the references do not show: recent searches, the Anime scope with history chips and
// the global search results page. Writes to `design-reference/flutter-ios/`.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/search/global_search_screen.dart';
import 'package:yorin/features/search/search_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/search/media/media_search_hits.dart';
import 'package:yorin/features/search/media_search_service.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/search/search_screen.dart';
import 'package:yorin/features/search/search_widgets.dart' show ModeChip;
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/sources/manga_source.dart';

import 'harness.dart';
import '../v-library/library_fixtures.dart' show fixedMode;

class _Source implements MangaSource {
  _Source(this.id, this.name);
  @override
  final int id;
  @override
  final String name;
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> search(String query, int page) async => MangasPage(
        id == 3 ? const [] : [for (var i = 1; i <= 6; i++) SourceManga(url: '/$id/$i', title: '$query $i')],
        hasNextPage: false,
      );
  @override
  Future<MangasPage> popular(int page) => throw UnimplementedError();
  @override
  Future<MangasPage> latest(int page) => throw UnimplementedError();
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

/// AniList's trending row of design-reference/ios-sim/search-anime-light (covers left out: no network in a test).
class _PopularAnime extends NoMediaSearchService {
  const _PopularAnime();
  @override
  Future<List<PopularRow>> popular(Set<SearchSection> sections) async => [
        PopularRow(
          title: 'Popular anime',
          showAllLocation: '/',
          hits: [
            for (final (i, (title, format, score)) in const [
              ('Tsuihou Sareta Cheat Fuyo Majutsushi wa Kimama na Seikatsu', 'TV', 73),
              ('Tempal: Item no Chikara', 'ONA', 80),
              ('Kyouran Reijou Nia Liston', 'TV', 74),
              ('One Piece', 'TV', 88),
            ].indexed)
              MediaSearchHits.anilist(
                CatalogMedia(id: i + 1, romaji: title, format: format, averageScore: score, seasonYear: 2026, episodes: 12),
                english: false,
                posterCaption: true,
              ),
          ],
        ),
      ];
}

final _overrides = [
  databaseProvider.overrideWithValue(YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir))),
  sourceFamiliesProvider.overrideWithValue([
    Provider<List<MangaSource>>((ref) => [_Source(1, 'MangaDex'), _Source(2, 'Comick'), _Source(3, 'Demo')]),
  ]),
];

void main() {
  setUpAll(loadParityFonts);

  parityCapture('search', tab: ParityTab.search, overrides: _overrides, (context) => const SearchScreen());

  // design-reference/ios-sim/search-moviestv-light: the wide "Movies & TV" chip pushes the title 12 points past it.
  parityCapture('search-moviestv', tab: ParityTab.search, overrides: [..._overrides, fixedMode(LibraryMode.moviesTV)],
      (context) => const SearchScreen());

  testWidgets('the title starts after a wide mode chip', (tester) async {
    await tester.pumpWidget(parityApp(
      dark: false,
      tab: ParityTab.search,
      overrides: [..._overrides, fixedMode(LibraryMode.moviesTV)],
      child: const SearchScreen(),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final chip = tester.getRect(find.byType(ModeChip));
    final title = tester.getRect(find.descendant(of: find.byType(SearchScreen), matching: find.text('Search')).first);
    expect(title.left, greaterThanOrEqualTo(chip.right + 12 - 0.01));
  });

  Future<void> seedHistory(WidgetTester tester) async {
    final container = ProviderScope.containerOf(tester.element(find.byType(SearchScreen)));
    final history = container.read(searchPreferencesProvider.notifier);
    for (final q in ['frieren', 'one piece', 'dandadan', 'blue lock']) {
      await history.recordSearch(q);
    }
  }

  // The manga scope with recent searches under the sources card.
  parityCapture('search-history', tab: ParityTab.search, overrides: _overrides, (context) => const SearchScreen(), prepare: seedHistory);

  // The Anime scope: recent searches as chips.
  parityCapture('search-anime', tab: ParityTab.search, overrides: _overrides, (context) => const SearchScreen(),
      prepare: (tester) async {
    await seedHistory(tester);
    await tester.tap(find.text('Anime'));
    await tester.pump();
  });

  // The Anime scope with no recent searches: the Popular anime row (design-reference/ios-sim/search-anime-light).
  parityCapture('search-anime-popular', tab: ParityTab.search,
      overrides: [..._overrides, mediaSearchServiceProvider.overrideWithValue(const _PopularAnime())],
      (context) => const SearchScreen(), prepare: (tester) async {
    await tester.tap(find.text('Anime'));
    await tester.pump();
  });

  // The field active: the recent searches replace the page.
  parityCapture('search-suggestions', tab: ParityTab.search, overrides: _overrides, (context) => const SearchScreen(),
      prepare: (tester) async {
    await seedHistory(tester);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
  });

  // Typing with no matching history: the field moves into the bar (design-reference/ios-sim/search-typed-dark).
  parityCapture('search-typed', tab: ParityTab.search, overrides: _overrides, (context) => const SearchScreen(),
      prepare: (tester) async {
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
    await tester.enterText(find.byType(CupertinoTextField), 'moon');
    await tester.pump(const Duration(milliseconds: 400));
  });

  // The global search results page.
  parityCapture('search-global', tab: ParityTab.search, pushed: true, overrides: _overrides,
      (context) => const GlobalSearchScreen(initialQuery: 'frieren'));
}
