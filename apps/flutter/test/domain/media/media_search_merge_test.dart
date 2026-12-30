import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media_search_merge.dart';

void main() {
  CatalogResult<String, String> r(String section, String id, {bool anime = false}) =>
      CatalogResult(section: section, item: id, id: id, isAnime: anime);

  test('splits by section, moves detected anime and drops repeats', () {
    final out = MediaSearchMerge.split([
      r('movies', 'tt1'),
      r('shows', 'tt2', anime: true),
      r('movies', 'tt1'),
      r('anime', 'tt3'),
    ], anime: 'anime');
    expect(out['movies'], ['tt1']);
    expect(out['anime'], ['tt2', 'tt3']);
    expect(out.containsKey('shows'), isFalse);
  });

  test('anime row orders catalog, add-ons, sources', () {
    expect(MediaSearchMerge.animeRow(catalog: ['a'], addons: ['b'], sources: ['c']), ['a', 'b', 'c']);
  });

  test('captions', () {
    expect(MediaSearchMerge.catalogCaption(anime: true, year: 2021, rating: 8.14), 'Anime · 2021 · ★ 8.1');
    expect(MediaSearchMerge.catalogCaption(anime: true, labelAnime: false), isNull);
    expect(MediaSearchMerge.catalogCaption(anime: false, rating: 0), isNull);
    expect(MediaSearchMerge.sourceCaption(type: 'TV', year: '2023', sourceName: 'X'), 'TV · 2023 · on X');
  });
}
