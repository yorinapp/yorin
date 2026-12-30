// An all-anime CloudStream extension files its results under Anime whatever type its catalog declares (iOS
// `UnifiedSearchSourcesTests`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/search/search_logic.dart';

void main() {
  test('all-anime extensions file under Anime, mixed ones follow the catalog type', () {
    expect(SearchSection.forCatalogType('series', extensionTypes: ['Anime', 'OVA']), SearchSection.anime);
    expect(SearchSection.forCatalogType('movie', extensionTypes: ['AnimeMovie']), SearchSection.anime);
    expect(SearchSection.forCatalogType('series', extensionTypes: ['Anime', 'TvSeries']), SearchSection.shows);
    expect(SearchSection.forCatalogType('movie', extensionTypes: ['Movie']), SearchSection.movies);
    expect(SearchSection.forCatalogType('series'), SearchSection.shows);
    expect(SearchSection.forCatalogType('other', extensionTypes: ['Anime']), isNull);
  });
}
