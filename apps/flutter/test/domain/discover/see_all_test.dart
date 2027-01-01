// contracts/fixtures/discover/see-all-cases.json: See all's filters, requests and paging (every app runs the same
// cases).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/discover/see_all.dart';
import 'package:yorin/features/media_show/catalog/anilist_queries.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';

void main() {
  final fixture = jsonDecode(File('../../contracts/fixtures/discover/see-all-cases.json').readAsStringSync()) as Map;
  List<Map<String, dynamic>> cases(String key) =>
      [for (final c in fixture[key] as List) (c as Map).cast<String, dynamic>()];

  test('genres', () {
    expect([
      for (final g in SeeAllGenre.all)
        {'id': g.id, 'label': g.label, 'trakt': g.trakt, 'tmdbMovie': g.tmdbMovie, 'tmdbTv': g.tmdbTv, 'cinemeta': g.cinemeta},
    ], fixture['genres']);
  });

  for (final c in cases('yearMenu')) {
    test('yearMenu: ${c['name']}', () {
      final out = c['out'] as Map;
      final years = SeeAllYears.years(c['currentYear'] as int);
      expect(SeeAllYears.decades(c['currentYear'] as int), out['decades']);
      expect(years.first, out['firstYear']);
      expect(years.last, out['lastYear']);
      expect(years.length, (out['firstYear'] as int) - (out['lastYear'] as int) + 1);
    });
  }

  for (final c in cases('capabilities')) {
    test('capabilities: ${c['name']}', () {
      final row = c['row'] as Map;
      final got = SeeAllCapabilities.of(row['source'] as String, row['list'] as String?);
      expect({
        'sorts': got.sorts,
        'kinds': got.kinds,
        'year': got.year,
        'decade': got.decade,
        'genre': got.genre,
        'exclusive': got.exclusive,
        'pageSize': got.pageSize,
      }, c['out']);
    });
  }

  for (final c in cases('requests')) {
    test('request: ${c['name']}', () {
      final i = (c['in'] as Map).cast<String, dynamic>();
      final genre = SeeAllGenre.byId(i['genre'] as String?);
      final url = switch (i['source']) {
        'trakt' => seeAllTraktUrl(
            sort: i['sort'] as String,
            kind: i['kind'] as String,
            page: i['page'] as int,
            year: i['year'] as int?,
            decade: i['decade'] as int?,
            genre: genre,
          ),
        'tmdb' => seeAllTmdbUpcomingUrl(today: i['today'] as String, page: i['page'] as int, genre: genre),
        _ => seeAllCinemetaUrl(
            sort: i['sort'] as String,
            kind: i['kind'] as String,
            loaded: i['loaded'] as int,
            year: i['year'] as int?,
            genre: genre,
          ),
      };
      expect(url, c['out']);
    });
  }

  for (final c in cases('anilistDecade')) {
    test('anilistDecade: ${c['name']}', () {
      final decade = (c['in'] as Map)['decade'] as int;
      final range = anilistDecadeRange(decade);
      expect({'startDate_greater': range.greater, 'startDate_lesser': range.lesser}, c['out']);
      // The request AniList gets carries the same range.
      final body = jsonDecode(AniListQueries.browse(CatalogQuery(decade: decade), page: 1, perPage: 30)) as Map;
      expect(body['variables'], containsPair('startDate_greater', range.greater));
      expect(body['variables'], containsPair('startDate_lesser', range.lesser));
    });
  }

  for (final c in cases('paging')) {
    test('paging: ${c['name']}', () {
      final i = c['in'] as Map;
      final more = seeAllHasMore(
        pageSize: i['pageSize'] as int,
        got: i['got'] as int,
        page: i['page'] as int,
        totalPages: i['totalPages'] as int?,
      );
      expect(more, (c['out'] as Map)['more']);
    });
  }

  test('items that come back twice are dropped', () {
    expect(seeAllFresh(['a', 'b'], ['b', 'c', 'c'], (e) => e), ['c']);
  });
}
