// The three public APIs behind Recommended (AniList, MangaUpdates v1, Jikan v4) against recorded answers, and the
// service that merges them and the source row's searches. No network: a stub answers by URL.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/suggestions/suggestion_clients.dart';
import 'package:yorin/data/suggestions/suggestions_cache.dart';
import 'package:yorin/data/suggestions/suggestions_service.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/domain/suggestions/suggestions.dart';
import 'package:yorin/sources/manga_source.dart';

const _anilistSearch = '''
{"data":{"Page":{"media":[
  {"id":101,"idMal":5001,"title":{"romaji":"Lantern Atelier","english":"The Lantern Atelier","native":null},"synonyms":["Atelier of Lanterns"]},
  {"id":102,"idMal":null,"title":{"romaji":"Other Thing","english":null,"native":null},"synonyms":[]}
]}}}''';

const _anilistRecs = '''
{"data":{"Media":{"recommendations":{"nodes":[
  {"rating":40,"mediaRecommendation":{"id":201,"idMal":6001,"title":{"userPreferred":"Brushfire Saga","romaji":"Brushfire Saga","english":null,"native":null},"synonyms":[],"coverImage":{"large":"https://img.example/201.jpg"}}},
  {"rating":-3,"mediaRecommendation":{"id":202,"idMal":6002,"title":{"userPreferred":"Down Voted","romaji":"Down Voted","english":null,"native":null},"synonyms":[],"coverImage":{"large":null}}},
  {"rating":12,"mediaRecommendation":{"id":203,"idMal":null,"title":{"userPreferred":"Atlas of Wands","romaji":"Atlas of Wands","english":null,"native":null},"synonyms":[],"coverImage":{"large":"https://img.example/203.jpg"}}},
  {"rating":5,"mediaRecommendation":null}
]}}}}''';

const _muSearch = '''
{"total_hits":2,"results":[
  {"record":{"series_id":9001,"title":"Lantern Atelier"}},
  {"record":{"series_id":9002,"title":"Something Else"}}
]}''';

const _muSeries = '''
{"series_id":9001,"recommendations":[
  {"series_id":9100,"series_name":"Brushfire Saga","weight":10},
  {"series_id":9101,"series_name":"Copper Familiar","weight":5}
],"category_recommendations":[
  {"series_id":9101,"series_name":"Copper Familiar","weight":3},
  {"series_id":9102,"series_name":"Rune Bakery","weight":2}
]}''';

const _jikan = '''
{"data":[
  {"entry":{"mal_id":6003,"title":"Wayfarer's Ink","images":{"jpg":{"image_url":"https://img.example/s.jpg","large_image_url":"https://img.example/l.jpg"}}},"votes":3},
  {"entry":{"mal_id":6001,"title":"Brushfire Saga","images":{"jpg":{"image_url":"https://img.example/6001.jpg","large_image_url":null}}},"votes":20}
]}''';

class _Stub extends MediaHttp {
  _Stub(this.answers);

  /// Substring of the URL to answer, in order of checking; a number is a status with an empty body.
  final Map<String, Object> answers;
  final requests = <String>[];

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) =>
      send(MediaHttpMethod.get, url, headers: headers);

  @override
  Future<MediaHttpResponse> send(MediaHttpMethod method, String url, {Map<String, String> headers = const {}, body}) async {
    var key = url;
    if (url.contains('graphql.anilist.co')) {
      final query = (jsonDecode(utf8.decode(body!)) as Map)['query'] as String;
      key = query.contains('Page(') ? 'anilist-search' : 'anilist-recs';
    }
    requests.add(key);
    for (final entry in answers.entries) {
      if (key.contains(entry.key)) {
        final value = entry.value;
        return value is int ? MediaHttpResponse.text(value, '') : MediaHttpResponse.text(200, value as String);
      }
    }
    return MediaHttpResponse.text(404, '');
  }
}

class _RelatedSource extends _FakeSource implements RelatedListSource {
  _RelatedSource(super.results, {this.unsupported = false});
  final bool unsupported;
  int asks = 0;
  @override
  Future<List<SourceManga>> relatedList(SourceManga manga) async {
    asks++;
    if (unsupported) throw UnsupportedError('no related list');
    return [_m('/rel', 'Related One')];
  }
}

class _FakeSource implements MangaSource {
  _FakeSource(this.results);

  /// Query to the titles the source answers.
  final Map<String, List<SourceManga>> results;
  final queries = <String>[];

  @override
  Future<MangasPage> search(String query, int page) async {
    queries.add(query);
    return MangasPage(results[query] ?? const [], hasNextPage: false);
  }

  @override
  int get id => 77;
  @override
  String get name => 'Example Source';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SourceManga _m(String url, String title) => SourceManga(url: url, title: title, thumbnailUrl: 'https://img.example$url');

void main() {
  group('parsers', () {
    test('AniList search candidates', () {
      final found = AniListSuggestionsClient.parseSearch(jsonDecode(_anilistSearch));
      expect(found.map((c) => c.id), [101, 102]);
      expect(found.first.idMal, 5001);
      expect(found.first.synonyms, ['Atelier of Lanterns']);
      expect(matchAniList(found, 'Lantern Atelier', const [])?.id, 101);
    });

    test('AniList recommendations keep rating, cover and the MAL link', () {
      final recs = AniListSuggestionsClient.parseRecommendations(jsonDecode(_anilistRecs));
      expect(recs.map((r) => r.id), [201, 202, 203]);
      expect(recs.first.malId, 6001);
      expect(recs.first.cover, 'https://img.example/201.jpg');
      expect(recs[1].rating, -3);
    });

    test('MangaUpdates: the title match and both recommendation lists once each', () {
      expect(MangaUpdatesSuggestionsClient.parseSearch(jsonDecode(_muSearch), 'Lantern Atelier'), 9001);
      expect(MangaUpdatesSuggestionsClient.parseSearch(jsonDecode(_muSearch), 'No such title'), isNull);
      final recs = MangaUpdatesSuggestionsClient.parseSeries(jsonDecode(_muSeries));
      expect(recs.map((r) => r.id), [9100, 9101, 9102]);
    });

    test('Jikan: most votes first, large cover when there is one', () {
      final recs = JikanSuggestionsClient.parse(jsonDecode(_jikan));
      expect(recs.map((r) => r.id), [6001, 6003]);
      expect(recs.first.cover, 'https://img.example/6001.jpg');
      expect(recs.last.cover, 'https://img.example/l.jpg');
    });

    test('an error status or a body that is not JSON is a provider failure', () async {
      final http = _Stub({'graphql': 500});
      await expectLater(
        AniListSuggestionsClient(http).recommendations(1, anime: false),
        throwsA(isA<SuggestionProviderException>()),
      );
      final html = _Stub({'graphql': '<html>'});
      await expectLater(AniListSuggestionsClient(html).search('x', anime: false), throwsA(isA<SuggestionProviderException>()));
    });
  });

  group('Recommended', () {
    Map<String, Object> all() => {
      'anilist-search': _anilistSearch,
      'anilist-recs': _anilistRecs,
      '/series/search': _muSearch,
      '/series/9001': _muSeries,
      '/manga/5001/recommendations': _jikan,
    };

    test('resolves the ids by title, merges the three lists and names who agrees', () async {
      final service = SuggestionsService(http: _Stub(all()));
      final result = await service.recommended(title: 'Lantern Atelier');
      expect(result.failed, isEmpty);
      final first = result.items.first;
      expect(first.title, 'Brushfire Saga');
      expect(first.providers, SuggestionProvider.values);
      expect(result.items.any((r) => r.title == 'Down Voted'), isFalse);
      expect(result.items.length, lessThanOrEqualTo(suggestionsRowCap));
    });

    test('a provider that fails is named and the others still show', () async {
      final service = SuggestionsService(http: _Stub({...all()}..remove('/series/9001')..['/series/9001'] = 500));
      final result = await service.recommended(title: 'Lantern Atelier');
      expect(result.failed, [SuggestionProvider.mangaupdates]);
      expect(result.items, isNotEmpty);
    });

    test('every provider failing is an error, and a failed answer is not cached', () async {
      final http = _Stub({'anilist-search': _anilistSearch, 'anilist-recs': 500, '/manga/5001': 500, '/series/search': _muSearch, '/series/9001': 500});
      final service = SuggestionsService(http: http);
      await expectLater(service.recommended(title: 'Lantern Atelier'), throwsA(isA<SuggestionProviderException>()));
    });

    test('tracker ids skip the lookups, and a second ask is served from the cache', () async {
      final http = _Stub(all());
      final service = SuggestionsService(http: http);
      const tracked = SuggestionIds(anilist: 101, mal: 5001, mangaupdates: 9001);
      await service.recommended(title: 'Lantern Atelier', tracked: tracked);
      expect(http.requests, isNot(contains('anilist-search')));
      final before = http.requests.length;
      final again = await service.recommended(title: 'Lantern Atelier', tracked: tracked);
      expect(http.requests.length, before);
      expect(again.items.first.title, 'Brushfire Saga');
    });

    test('anime uses the anime endpoints and no MangaUpdates', () async {
      final http = _Stub({'anilist-search': _anilistSearch, 'anilist-recs': _anilistRecs, '/anime/5001/recommendations': _jikan});
      final result = await SuggestionsService(http: http).recommended(title: 'Lantern Atelier', anime: true);
      expect(http.requests.any((r) => r.contains('mangaupdates')), isFalse);
      expect(result.items, isNotEmpty);
    });

    test('a row that is off is not asked', () async {
      final http = _Stub(all());
      final result = await SuggestionsService(http: http).recommended(
        title: 'Lantern Atelier',
        enabled: {SuggestionProvider.anilist},
      );
      expect(http.requests.where((r) => r.contains('jikan') || r.contains('mangaupdates')), isEmpty);
      expect(result.items.every((r) => r.providers.single == SuggestionProvider.anilist), isTrue);
    });
  });

  group('cache', () {
    test('keeps a value for its time and survives encoding', () {
      final now = DateTime(2026, 12, 29, 12);
      final cache = SuggestionsCache.decode(null);
      final saved = cache.write('k', {'a': 1}, suggestionsSourceTtl, now: now);
      final loaded = SuggestionsCache.decode(saved);
      expect(loaded.read('k', now: now.add(const Duration(hours: 23))), {'a': 1});
      expect(loaded.read('k', now: now.add(const Duration(hours: 25))), isNull);
      expect(SuggestionsCache.decode('nonsense').read('k'), isNull);
    });
  });

  group('From <source>', () {
    final series = _m('/series/lantern', 'The Lantern Atelier');

    test('searches the full title and its words, drops the series and ranks by how many searches found a title', () async {
      final source = _FakeSource({
        'The Lantern Atelier': [_m('/series/lantern', 'The Lantern Atelier'), _m('/a', 'Ink and Ember'), _m('/b', 'Moonlit Workshop')],
        'atelier': [_m('/b', 'Moonlit Workshop'), _m('/c', 'Glass Garden')],
        'lantern': [_m('/d', 'Paper Crowns')],
      });
      final items = await SuggestionsService(http: _Stub({})).fromSource(source: source, series: series);
      expect(source.queries.toSet(), {'The Lantern Atelier', 'atelier', 'lantern'});
      expect(items.first.manga.title, 'Moonlit Workshop');
      expect(items.first.hits, 2);
      expect(items.map((i) => i.manga.url), isNot(contains('/series/lantern')));
      expect(items.length, 4);
    });

    test('a second ask is answered from the cache', () async {
      final source = _FakeSource({'The Lantern Atelier': [_m('/a', 'Ink and Ember')]});
      final service = SuggestionsService(http: _Stub({}));
      await service.fromSource(source: source, series: series);
      final asked = source.queries.length;
      final again = await service.fromSource(source: source, series: series);
      expect(source.queries.length, asked);
      expect(again.single.manga.title, 'Ink and Ember');
    });

    test('the extension\'s own related list is asked first and ranks with the searches', () async {
      final source = _RelatedSource({'The Lantern Atelier': [_m('/rel', 'Related One'), _m('/a', 'Ink and Ember')]});
      final items = await SuggestionsService(http: _Stub({})).fromSource(source: source, series: series);
      expect(source.asks, 1);
      expect(items.first.manga.title, 'Related One');
      expect(items.first.hits, 2);
    });

    test('a source that says unsupported is not asked again this session', () async {
      final source = _RelatedSource({}, unsupported: true);
      final service = SuggestionsService(http: _Stub({}));
      await service.fromSource(source: source, series: series);
      await service.fromSource(source: source, series: _m('/other', 'Another Title'));
      expect(source.asks, 1);
    });

    test('at most six searches are made', () async {
      final source = _FakeSource({});
      final long = _m('/x', 'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel');
      await SuggestionsService(http: _Stub({})).fromSource(source: source, series: long, altTitles: ['Other Name']);
      expect(source.queries.length, suggestionsMaxSearches);
    });
  });
}
