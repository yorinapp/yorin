import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/novel_details.dart';

import 'novel_fixtures.dart';

Map<String, dynamic> json(String name) => fixtureJson('details/$name') as Map<String, dynamic>;

List<Map<String, dynamic>> list(Object? v) => (v as List? ?? const []).cast<Map<String, dynamic>>();

String canon(NovelCatalogDetails? d) => jsonEncode(d?.toJson());

void main() {
  test('match cases', () {
    final cases = json('match-cases.json');
    expect(cases['threshold'], NovelDetailsMatch.threshold);
    for (final item in list(cases['cases'])) {
      final name = item['name'] as String;
      final given = item['query'] as Map<String, dynamic>;
      final query = NovelDetailsQuery(
        title: given['title'] as String,
        author: given['author'] as String?,
        year: (given['year'] as num?)?.toInt(),
      );
      final candidates = [for (final c in list(item['candidates'])) NovelCatalogDetails.fromJson(c)];
      final scores = (item['scores'] as List).cast<int>();
      expect(scores.length, candidates.length, reason: name);
      for (var i = 0; i < candidates.length; i++) {
        expect(NovelDetailsMatch.score(query, candidates[i]), scores[i], reason: '$name: score of ${candidates[i].id}');
      }
      expect(NovelDetailsMatch.best(query, candidates)?.details.id, item['match'], reason: name);
    }
  });

  test('link cases', () {
    final cases = json('link-cases.json');
    expect(cases['provider'], NovelDetailsLink.provider);
    for (final item in list(cases['links'])) {
      final name = item['name'] as String;
      final state = NovelDetailsLink.parse(item['existing'] as String?);
      final candidate = NovelDetailsLink.parse(item['candidate'] as String?);
      final found = candidate is DetailsLinked ? candidate.link : null;
      final DetailsLinkState? next = switch (item['action']) {
        'auto' => found == null ? null : NovelDetailsLink.afterAuto(state, found),
        'manual' => found == null ? null : NovelDetailsLink.afterManual(found),
        'unlink' => NovelDetailsLink.afterUnlink,
        _ => null,
      };
      expect(next == null ? null : NovelDetailsLink.format(next), item['written'], reason: name);
    }
  });

  test('cache cases', () {
    final cases = json('cache-cases.json');
    expect(cases['ttlDays'], NovelDetailsCache.ttlDays);
    expect(cases['noMatchTtlDays'], NovelDetailsCache.noMatchTtlDays);
    const now = 1800000000000;
    for (final item in list(cases['cases'])) {
      final link = NovelDetailsLink.parse(item['link'] as String?);
      NovelDetailsCacheEntry? entry;
      final stored = item['entry'];
      if (stored is Map<String, dynamic>) {
        NovelCatalogDetails? details;
        final key = stored['details'] as String?;
        if (key != null) {
          final at = key.indexOf(':');
          details = NovelCatalogDetails(catalog: DetailsCatalog.fromRaw(key.substring(0, at))!, id: key.substring(at + 1), title: 'x');
        }
        final hours = (stored['ageHours'] as num?)?.toDouble() ?? 0;
        entry = NovelDetailsCacheEntry(fetchedAt: now - (hours * 3600000).toInt(), details: details);
      }
      expect(NovelDetailsCache.freshness(entry, link, now).name, item['expected'], reason: item['name'] as String);
    }
  });

  test('recorded responses parse', () {
    for (final item in list(json('parse-cases.json')['cases'])) {
      final name = item['name'] as String;
      final response = fixtureJson('details/responses/${item['response']}');
      final expected = item['expected'];
      String many(List<NovelCatalogDetails> l) => jsonEncode([for (final d in l) d.toJson()]);
      String wantMany() => jsonEncode([for (final d in list(expected)) NovelCatalogDetails.fromJson(d).toJson()]);
      String? wantOne() => expected == null ? 'null' : canon(NovelCatalogDetails.fromJson(expected as Map<String, dynamic>));
      switch (item['parser']) {
        case 'openLibrarySearch':
          expect(many(NovelDetailsParser.openLibrary(response)), wantMany(), reason: name);
        case 'googleBooksSearch':
          expect(many(NovelDetailsParser.googleBooks(response)), wantMany(), reason: name);
        case 'anilistSearch':
          expect(many(NovelDetailsParser.aniList(response)), wantMany(), reason: name);
        case 'googleBooksVolume':
          expect(canon(NovelDetailsParser.googleVolumeDetails(response)), wantOne(), reason: name);
        case 'anilistMedia':
          expect(canon(NovelDetailsParser.aniListSingle(response)), wantOne(), reason: name);
        case 'openLibraryWork':
          expect(NovelDetailsParser.openLibraryWork(response), expected, reason: name);
        default:
          fail('unknown parser in $name');
      }
    }
  });

  test('text and series cases', () {
    final cases = json('parse-cases.json');
    expect(list(cases['text']), isNotEmpty);
    for (final item in list(cases['text'])) {
      expect(NovelDetailsParser.cleanText(item['in'] as String), item['out'], reason: '$item');
    }
    expect(list(cases['series']), isNotEmpty);
    for (final item in list(cases['series'])) {
      final got = NovelDetailsParser.seriesFromTitle(item['title'] as String);
      final want = item['series'] == null ? null : DetailsSeries.fromJson(item['series'] as Map<String, dynamic>);
      expect(got, want, reason: '$item');
    }
  });

  test('fill cases', () {
    final cases = json('fill-cases.json');
    expect(cases['shortDescription'], NovelDetailsPage.shortDescription);
    expect(cases['maxGenres'], NovelDetailsPage.maxGenres);
    for (final item in list(cases['cases'])) {
      final name = item['name'] as String;
      final entry = item['entry'] as Map<String, dynamic>;
      final fields = NovelEntryFields(
        description: entry['description'] as String?,
        genres: ((entry['genres'] as List?) ?? const []).cast<String>(),
        coverUrl: entry['coverUrl'] as String?,
      );
      final given = item['details'];
      final details = given is Map<String, dynamic> ? NovelCatalogDetails.fromJson(given) : null;
      final got = NovelDetailsPage.merge(fields, details);
      final want = item['expected'] as Map<String, dynamic>;
      expect(got.description, want['description'], reason: '$name: description');
      expect(got.descriptionFrom?.name, want['descriptionFrom'], reason: '$name: descriptionFrom');
      expect(got.genres, want['genres'], reason: '$name: genres');
      expect(got.genresFrom?.name, want['genresFrom'], reason: '$name: genresFrom');
      expect(got.coverUrl, want['coverUrl'], reason: '$name: coverUrl');
      expect(got.coverFrom?.name, want['coverFrom'], reason: '$name: coverFrom');
      expect(got.coverFallback, want['coverFallback'], reason: '$name: coverFallback');
      expect([for (final r in got.rows) [r.label, r.value]], [for (final r in list(want['rows'])) [r['label'], r['value']]], reason: '$name: rows');
      final stars = want['stars'] as Map<String, dynamic>?;
      expect(got.stars?.full, stars?['full'], reason: '$name: stars');
      expect(got.stars?.half, stars?['half'], reason: '$name: half star');
      expect(got.source, want['source'], reason: '$name: source');
      expect(got.sourceUrl, want['sourceUrl'], reason: '$name: sourceUrl');
    }
  });

  test('cover cases', () {
    final cases = json('cover-cases.json');
    expect(list(cases['cases']).length, greaterThanOrEqualTo(24));
    for (final item in list(cases['cases'])) {
      final shown = NovelCoverPick.pick(
        CoverMode.values.byName(item['mode'] as String),
        entry: CoverEntryState.values.byName(item['entry'] as String),
        catalog: CoverCatalogState.values.byName(item['catalog'] as String),
      );
      expect(shown.name, item['shown'], reason: item['name'] as String);
    }
    final queue = cases['queue'] as Map<String, dynamic>;
    expect(queue['maxInFlight'], NovelCoverPick.maxInFlight);
    expect(queue['ttlDays'], NovelDetailsCache.ttlDays);
  });

  test('cover entries stay for the TTL', () {
    const day = NovelDetailsCache.dayMs;
    const hit = NovelCoverEntry(fetchedAt: 0, cover: 'https://c.example/1.jpg');
    const miss = NovelCoverEntry(fetchedAt: 0);
    expect(NovelDetailsCache.coverFresh(hit, 29 * day) && NovelDetailsCache.coverFresh(miss, 29 * day), isTrue);
    expect(NovelDetailsCache.coverFresh(hit, 31 * day), isFalse);
  });

  test('urls are generic and encoded', () {
    expect(
      NovelDetailsRequests.openLibrarySearch(title: 'The Lantern Year: A Novel', author: 'Ada Example & Bo Example', limit: 10),
      'https://openlibrary.org/search.json?title=The%20Lantern%20Year&author=Ada%20Example&limit=10&fields=${NovelDetailsRequests.openLibraryFields}',
    );
    expect(NovelDetailsRequests.openLibraryById('OL100W'), contains('q=key%3A%2Fworks%2FOL100W'));
    expect(NovelDetailsRequests.openLibraryWork('OL100W'), 'https://openlibrary.org/works/OL100W.json');
    expect(
      NovelDetailsRequests.googleBooksSearch(title: 'Moon Letters', limit: 10),
      startsWith('https://www.googleapis.com/books/v1/volumes?q=intitle%3A%22Moon%20Letters%22&maxResults=10'),
    );
    expect(NovelDetailsRequests.googleBooksVolume('gb2'), 'https://www.googleapis.com/books/v1/volumes/gb2');
    expect(NovelDetailsRequests.aniListSearch, contains('format: NOVEL'));
    expect(NovelDetailsRequests.aniListSearch, contains('isAdult: false'));
  });

  test('details JSON round trips', () {
    final d = NovelCatalogDetails(catalog: DetailsCatalog.aniList, id: '5', title: 'T')
      ..altTitles = ['A']
      ..authors = ['Ann']
      ..year = 2020
      ..rating = 4.5
      ..series = const DetailsSeries(name: 'S', position: 2);
    expect(canon(NovelCatalogDetails.fromJson(d.toJson())), canon(d));
    final entry = NovelDetailsCacheEntry.fromJson(jsonDecode(jsonEncode(NovelDetailsCacheEntry(fetchedAt: 3, details: d).toJson())) as Map<String, dynamic>);
    expect(entry.fetchedAt, 3);
    expect(entry.details!.id, '5');
    expect(NovelDetailsCacheEntry.fromJson({'fetchedAt': 1, 'details': null}).details, isNull);
  });

  test('lookup queue runs two at a time and keeps misses', () async {
    var running = 0;
    var most = 0;
    final order = <String>[];
    final queue = LookupQueue<String?>(
      run: (key) async {
        running++;
        most = running > most ? running : most;
        order.add(key);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        running--;
        return key == 'b' ? null : 'cover-$key';
      },
      done: (_, _) {},
    );
    for (final key in ['a', 'b', 'c', 'd', 'e', 'a']) {
      queue.ask(key);
    }
    expect(queue.inFlight, 2);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(most, 2);
    expect(order, ['a', 'b', 'c', 'd', 'e']);
    expect(queue.inFlight, 0);
    expect(queue.value('c'), 'cover-c');
    expect(queue.has('b'), isTrue);
    expect(queue.value('b'), isNull);
    queue.ask('b');
    expect(queue.inFlight, 0);
  });

  test('lookup queue retries a failure only when asked again', () async {
    var calls = 0;
    final queue = LookupQueue<String?>(
      run: (_) async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return null;
      },
      done: (_, _) {},
    );
    queue.ask('a');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(queue.has('a'), isFalse);
    expect(calls, 1);
    queue.ask('a');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 2);
    expect(queue.has('a'), isTrue);
    queue.ask('a');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 2);
  });
}
