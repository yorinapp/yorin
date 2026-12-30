import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/manga_grid_cell.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/search/media/media_search_hits.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_widgets.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';
import 'package:yorin/sources/manga_source.dart';

void main() {
  testWidgets('unified results never dim library manga (iOS UnifiedSearchPoster dimmed: false)', (tester) async {
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [sourceFamiliesProvider.overrideWithValue(const [])],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          home: const Center(
            child: SizedBox(
              width: 112,
              child: SearchPoster(
                hit: SearchHit(id: 'm', title: 'Owned', key: 'manga|owned', mangaSourceId: 1, inLibrary: true),
              ),
            ),
          ),
        ),
      ),
    ));
    final cell = tester.widget<MangaGridCell>(find.byType(MangaGridCell));
    expect(cell.dimmed, isFalse);
    expect(cell.inLibrary, isTrue);
  });

  group('popular rows', () {
    test('catalog posters fall back to the release info when there is no year (TVDiscoverModel.caption)', () {
      const series = StremioMetaPreview(id: 'tt1', type: 'series', name: 'Show', releaseInfo: 'Soon', imdbRating: 8.12);
      expect(MediaSearchHits.stremio(series, anime: false, detectedAnime: false, posterCaption: true).subtitle,
          'Soon · ★ 8.1');
      const dated = StremioMetaPreview(id: 'tt2', type: 'series', name: 'Show', releaseInfo: '2019–');
      expect(MediaSearchHits.stremio(dated, anime: true, detectedAnime: true, posterCaption: true).subtitle,
          'Anime · 2019');
      // Search results keep their own caption.
      expect(MediaSearchHits.stremio(series, anime: false).subtitle, '★ 8.1');
    });

    test('Popular anime posters keep the AniList title while English titles are on (CatalogPoster)', () {
      const media = CatalogMedia(id: 1, romaji: 'Sousou no Frieren', english: "Frieren: Beyond Journey's End");
      expect(MediaSearchHits.anilist(media, english: true, posterCaption: true, romajiTitle: true).title,
          'Sousou no Frieren');
      expect(MediaSearchHits.anilist(media, english: true).title, "Frieren: Beyond Journey's End");
    });
  });
}
