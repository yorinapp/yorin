// `contracts/fixtures/anime-match`, `anime-detect` and `anilist-seasons` (iOS `AnimeMatchTests.swift`,
// `AnimeDetectTests.swift`, `AnimeSeasonsTests.swift`).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

import 'fixtures.dart';

AnimeIdentity _identity(Object? value) {
  final o = jObject(value) ?? const {};
  return AnimeIdentity(
    anilistId: jInt(o['anilistId']) ?? 0,
    malId: jInt(o['malId']),
    romaji: jString(o['romaji']),
    english: jString(o['english']),
    native: jString(o['native']),
    synonyms: jArray(o['synonyms']).whereType<String>().toList(),
    year: jInt(o['year']),
    format: jString(o['format']),
    episodes: jInt(o['episodes']),
  );
}

AnimeCandidate _candidate(Object? value) {
  final o = jObject(value) ?? const {};
  return AnimeCandidate(
    url: jString(o['url']) ?? '',
    title: jString(o['title']) ?? '',
    englishTitle: jString(o['englishTitle']),
    year: jString(o['year']),
    type: jString(o['type']),
    episodes: jInt(o['episodes']),
  );
}

DetectTitle _title(Object? value) {
  final o = jObject(value) ?? const {};
  return DetectTitle(
    imdbId: jString(o['imdbId']) ?? '',
    isMovie: jString(o['type']) == 'movie',
    name: jString(o['name']) ?? '',
    year: jInt(o['year']),
    genres: jArray(o['genres']).whereType<String>().toList(),
    country: jString(o['country']),
  );
}

/// The three detection steps as the app runs them, the case's answers standing in for the network.
Detection _runDetect(Map<String, dynamic> item, List<String> asks) {
  final title = _title(item['meta']);
  final early = AnimeDetect.beforeLookup(title);
  if (early != null) return early;
  asks.add('anizip');
  final LookupAnswer<Map<String, Object?>> aniZip;
  final rawZip = item['anizip'];
  if (rawZip == 'failed') {
    aniZip = const LookupFailed();
  } else if (jObject(rawZip) case final answer? when jInt(answer['status']) == 200) {
    aniZip = LookupFound(jObject(answer['body']) ?? const {});
  } else {
    aniZip = const LookupNotFound();
  }
  final decided = AnimeDetect.afterAniZip(title, aniZip);
  if (decided != null) return decided;
  asks.add('anilist');
  final LookupAnswer<List<DetectCandidate>> aniList = item['anilist'] == 'failed'
      ? const LookupFailed()
      : LookupFound([
          for (final media in jObjects(item['anilist'])) ?AnimeDetect.candidate(media),
        ]);
  return AnimeDetect.afterAniList(title, aniZipFailed: aniZip is LookupFailed, answer: aniList);
}

void main() {
  group('AnimeMatch', () {
    final cases = jArray(fixtureJson('anime-match/cases.json')['cases']);
    final answers = jObject(fixtureJson('anime-match/answers.json')['cases'])!;

    test('every case has an answer', () {
      expect(cases, isNotEmpty);
      expect(cases.length, answers.length);
    });

    for (final value in cases) {
      final item = jObject(value)!;
      final name = jString(item['name']) ?? '';
      test('matches the answer key: $name', () async {
        final answer = jObject(answers[name])!;
        final identity = _identity(item['identity']);
        final candidates = jArray(item['candidates']).map(_candidate).toList();
        final malIds = jObject(item['malIds']) ?? const {};

        final ranked = [for (final r in AnimeMatch.rank(identity, candidates)) '${r.candidate.url}:${r.score}'];
        final wantRanked = [for (final pair in jArray(answer['ranked'])) '${(pair as List)[0]}:${pair[1]}'];
        expect(ranked, wantRanked, reason: '$name ranked');

        final asked = <String>[];
        final pick = await AnimeMatch.pick(identity, candidates, (candidate) async {
          asked.add(candidate.url);
          return jInt(malIds[candidate.url]);
        });
        expect(asked, jArray(answer['malAsked']).whereType<String>().toList(), reason: '$name malAsked');
        final want = jObject(answer['pick']);
        expect(
          pick,
          want == null
              ? isNull
              : AnimeMatchResult(
                  url: jString(want['url']) ?? '',
                  score: jInt(want['score']) ?? -1,
                  verified: jBool(want['verified']),
                ),
          reason: '$name pick',
        );
      });
    }

    test('queries match the answer key', () {
      final queries = jArray(fixtureJson('anime-match/cases.json')['queries']);
      final want = jObject(fixtureJson('anime-match/answers.json')['queries'])!;
      expect(queries, isNotEmpty);
      expect(queries.length, want.length);
      for (final value in queries) {
        final item = jObject(value)!;
        final name = jString(item['name']) ?? '';
        final got = _identity(item['identity']).queries(max: jInt(item['max']) ?? 3);
        expect(got, jArray(want[name]).whereType<String>().toList(), reason: name);
      }
    });

    test('AniList failing falls back to a labelled source search', () {
      const identity = AnimeIdentity(anilistId: 1, romaji: 'Cowboy Bebop');
      expect(AnimeMatchBasis.from(identity), const AnimeMatchFromAniList(identity));
      expect(AnimeMatchBasis.from(identity).fallbackLabel('TestMedia'), isNull);
      expect(
        AnimeMatchBasis.from(null, failed: true).fallbackLabel('TestMedia'),
        'AniList unavailable — showing TestMedia search',
      );
      expect(
        AnimeMatchBasis.from(null).fallbackLabel('TestMedia'),
        "AniList doesn't know this title — showing TestMedia search",
      );
    });

    test('confidence labels', () {
      expect(const AnimeMatchResult(url: '/a', score: 80, verified: true).confidenceLabel, 'Verified by MAL id');
      expect(const AnimeMatchResult(url: '/a', score: 92, verified: false).confidenceLabel, '92% title match');
    });
  });

  group('AnimeDetect', () {
    final fixture = fixtureJson('anime-detect/cases.json');

    test('every case matches the fixture', () {
      final cases = jObjects(fixture['cases']);
      expect(cases.length, greaterThanOrEqualTo(10));
      for (final item in cases) {
        final name = jString(item['name']) ?? '';
        final expect_ = jObject(item['expect']) ?? const {};
        final asks = <String>[];
        final got = _runDetect(item, asks);
        expect(asks, jArray(expect_['asks']).whereType<String>().toList(), reason: name);
        switch (got) {
          case DetectedAnime(:final animeIds):
            expect(jString(expect_['result']), 'anime', reason: name);
            expect(animeIds.anilistId, jInt(expect_['anilistId']), reason: name);
            expect(animeIds.malId, jInt(expect_['malId']), reason: name);
            expect(animeIds.kitsuId, jInt(expect_['kitsuId']), reason: name);
            expect(animeIds.via.name, jString(expect_['via']), reason: name);
            expect(animeIds.score, jInt(expect_['score']), reason: name);
          case DetectedNotAnime():
            expect(jString(expect_['result']), 'notAnime', reason: name);
          case DetectedUnknown():
            expect(jString(expect_['result']), 'unknown', reason: name);
        }
      }
    });

    test('years', () {
      for (final item in jObjects(fixture['years'])) {
        expect(AnimeDetect.year(jString(item['raw'])), jInt(item['year']), reason: '$item');
      }
    });

    test('cache lifetimes', () {
      expect(const DetectedNotAnime().cacheDays, 1);
      expect(const DetectedUnknown().cacheDays, isNull);
      const ids = AnimeIds(anilistId: 1, via: DetectVia.anilist, score: 100);
      expect(const DetectedAnime(ids).cacheDays, 30);
      expect(AnimeIds.fromJson(ids.toJson()), ids);
    });
  });

  group('AnimeSeasons', () {
    final cases = fixtureJson('anilist-seasons/cases.json');

    /// The fixture's rounds, replayed: each round's asked ids must be what the walk's frontier wanted.
    AnimeFranchiseGraph graph(String fixture, {int? checkRounds}) {
      final root = fixtureJson('anilist-seasons/$fixture');
      final current = jInt(root['current'])!;
      final graph = AnimeFranchiseGraph();
      final responses = jArray(root['responses']);
      for (var index = 0; index < responses.length; index++) {
        final response = responses[index];
        if (checkRounds != null) {
          final page = jObject(jObject(jObject(response)?['data'])?['Page']);
          final asked = [for (final m in jArray(page?['media'])) jInt(jObject(m)?['id'])].whereType<int>().toList()
            ..sort();
          expect(graph.frontier(current), asked, reason: '$fixture round ${index + 1}');
        }
        expect(graph.merge(jsonEncode(response)), isTrue);
      }
      if (checkRounds != null) {
        expect(responses.length, checkRounds);
        expect(graph.frontier(current), isEmpty, reason: '$fixture walk finished');
      }
      return graph;
    }

    List<String> pairs(Object? value) => [
      for (final pair in jArray(value)) '${jInt((pair as List).first)}:${jString(pair.last)}',
    ];

    test('walks franchises', () {
      final walks = jObjects(cases['walks']);
      expect(walks.length, greaterThanOrEqualTo(7));
      for (final walk in walks) {
        final fixture = jString(walk['fixture'])!;
        final current = jInt(walk['current'])!;
        final list = AnimeSeasons.build(graph(fixture, checkRounds: jInt(walk['rounds'])), current);
        final reason = '$fixture $current';
        expect([for (final s in list.seasons) '${s.id}:${s.label}'], pairs(walk['seasons']), reason: reason);
        expect([for (final s in list.extras) '${s.id}:${s.label}'], pairs(walk['extras']), reason: reason);
        expect(list.headerText(current), jString(walk['header']), reason: reason);
        expect(list.isShown(current), isTrue, reason: reason);
      }
    });

    test('caps the walk', () {
      final g = graph('aot.json');
      final near = g.walk(16498, maxHops: 2);
      expect(near.keys.toSet(), {16498, 20811, 20958, 99147});
      expect(near[99147], 2);
      expect(g.walk(99147)[16498], -2);
    });

    test('keeps titles and counts', () {
      final list = AnimeSeasons.build(graph('jjk.json'), 113415);
      final second = list.season(145064)!;
      expect(second.title, 'Jujutsu Kaisen 2nd Season');
      expect(second.englishTitle, 'JUJUTSU KAISEN Season 2');
      expect(second.episodes, 23);
      expect(second.searchTitles.first, 'Jujutsu Kaisen 2nd Season');
      expect(list.priorEpisodes(145064), 24);
      expect(list.priorEpisodes(113415), 0);
      expect(list.priorEpisodes(131573), isNull);
      expect(list.key, 113415);
      expect(list.headerText(131573), isNull);
    });

    test('the row needs two seasons', () {
      final list = AnimeSeasons.build(graph('mob.json'), 101338);
      final single = AnimeSeasonList(seasons: list.seasons.take(1).toList(), extras: const []);
      expect(single.isShown(21507), isFalse);
      expect(list.isShown(999), isFalse);
    });

    test('parses title numbers', () {
      for (final item in jObjects(cases['titles'])) {
        final parsed = AnimeSeasons.parse(jString(item['title']));
        expect(parsed.season, jInt(item['season']), reason: '$item');
        expect(parsed.part, jInt(item['part']), reason: '$item');
      }
    });

    test('renumbers continuous seasons', () {
      for (final item in jObjects(cases['renumbering'])) {
        final offset = AnimeSeasons.episodeOffset(
          numbers: jArray(item['numbers']).map(jDouble).whereType<double>().toList(),
          count: jInt(item['count']),
          prior: jInt(item['prior']),
        );
        expect(offset, jInt(item['offset']), reason: '$item');
      }
    });

    test('the list round-trips through JSON', () {
      final list = AnimeSeasons.build(graph('kny.json'), 101922);
      final decoded = AnimeSeasonList.fromJson(jsonDecode(jsonEncode(list.toJson())) as Map<String, Object?>);
      expect(decoded, list);
    });

    test('rejects errors', () {
      final g = AnimeFranchiseGraph();
      expect(g.merge('{"errors":[{"message":"Too Many Requests"}],"data":null}'), isFalse);
      expect(g.frontier(5), [5]);
      expect(AnimeSeasons.build(g, 5).all, isEmpty);
    });
  });
}
