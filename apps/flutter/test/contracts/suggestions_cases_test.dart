// contracts/fixtures/suggestions/cases.json: the series page's Suggestions rules (iOS SuggestionsTests, Android
// SuggestionsTest and desktop tests/suggestions.rs run the same cases).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/suggestions/suggestions.dart';

void main() {
  final fixture = (jsonDecode(
    File('../../contracts/fixtures/suggestions/cases.json').readAsStringSync(),
  ) as Map).cast<String, dynamic>();
  List<Map<String, dynamic>> cases(String section) => [
    for (final c in fixture[section] as List)
      (c as Map).cast<String, dynamic>(),
  ];
  List<String> strings(Object? v) => [
    for (final s in (v as List?) ?? const []) s as String,
  ];

  test('constants match the fixture', () {
    final limits = (fixture['limits'] as Map).cast<String, dynamic>();
    expect(limits['maxSearches'], suggestionsMaxSearches);
    expect(limits['maxConcurrent'], suggestionsMaxConcurrent);
    expect(limits['rowCap'], suggestionsRowCap);
    expect(limits['fullCap'], suggestionsFullCap);
    expect(limits['fullPages'], suggestionsFullPages);
    expect(
      (limits['anilistThreshold'] as num).toDouble(),
      suggestionsAniListThreshold,
    );
    expect(limits['agreeBonus'], suggestionsAgreeBonus);
    expect(limits['rankWeightTop'], suggestionsRankWeightTop);
    expect(strings(fixture['stopwords']), suggestionsStopwords);
  });

  for (final section in [
    'keywords',
    'sourceMerge',
    'anilistMatch',
    'recommendations',
    'cacheKeys',
    'cacheFreshness',
  ]) {
    test('$section has cases', () => expect(cases(section), isNotEmpty));
  }

  group('keywords', () {
    for (final c in cases('keywords')) {
      test(c['name'] as String, () {
        expect(
          suggestionKeywords(c['title'] as String, strings(c['altTitles'])),
          strings(c['expect']),
        );
      });
    }
  });

  SuggestionSourceEntry entry(Object? v) {
    final m = (v as Map).cast<String, dynamic>();
    return SuggestionSourceEntry(
      url: m['url'] as String,
      title: m['title'] as String,
    );
  }

  group('sourceMerge', () {
    for (final c in cases('sourceMerge')) {
      test(c['name'] as String, () {
        final got = mergeSourceResults(entry(c['self']), [
          for (final s in c['searches'] as List)
            [for (final e in s as List) entry(e)],
        ], strings(c['library']).toSet(), cap: c['cap'] == 'full' ? suggestionsFullCap : suggestionsRowCap);
        expect([
          for (final r in got)
            {
              'url': r.url,
              'title': r.title,
              'hits': r.hits,
              'inLibrary': r.inLibrary,
            },
        ], c['expect']);
      });
    }
  });

  group('anilistMatch', () {
    for (final c in cases('anilistMatch')) {
      test(c['name'] as String, () {
        final candidates = [
          for (final v in (c['candidates'] as List).cast<Map>())
            AniListCandidate(
              id: v['id'] as int,
              idMal: v['idMal'] as int?,
              romaji: v['romaji'] as String?,
              english: v['english'] as String?,
              native: v['native'] as String?,
              synonyms: strings(v['synonyms']),
            ),
        ];
        final got = matchAniList(
          candidates,
          c['title'] as String,
          strings(c['synonyms']),
        );
        final want = c['expect'] as Map?;
        if (want == null) {
          expect(got, isNull);
        } else {
          expect(got, isNotNull);
          expect(got!.id, want['id']);
          expect(got.idMal, want['idMal']);
          expect(got.score, closeTo((want['score'] as num).toDouble(), 0.001));
        }
      });
    }
  });

  group('recommendations', () {
    for (final c in cases('recommendations')) {
      test(c['name'] as String, () {
        final lists = (c['providers'] as Map).cast<String, dynamic>();
        final providers = {
          for (final p in SuggestionProvider.values)
            if (lists[p.name] != null)
              p: [
                for (final v in (lists[p.name] as List).cast<Map>())
                  SuggestionRecommendation(
                    id: v['id'] as int,
                    malId: v['malId'] as int?,
                    title: v['title'] as String,
                    altTitles: strings(v['altTitles']),
                    cover: v['cover'] as String?,
                    rating: v['rating'] as int?,
                  ),
              ],
        };
        final got = [
          for (final m in mergeRecommendations(providers, cap: c['cap'] == 'full' ? suggestionsFullCap : suggestionsRowCap))
            {
              'title': m.title,
              'anilistId': m.ids[SuggestionProvider.anilist],
              'mangaupdatesId': m.ids[SuggestionProvider.mangaupdates],
              'malId': m.malId,
              'cover': m.cover,
              'providers': [for (final p in m.providers) p.name],
              'score': m.score,
            },
        ];
        expect(got, c['expect']);
      });
    }
  });

  test('cache keys and freshness', () {
    for (final c in cases('cacheKeys')) {
      final got = c['row'] == 'recommended'
          ? recommendedCacheKey(
              c['kind'] as String,
              anilistId: c['anilistId'] as int?,
              malId: c['malId'] as int?,
              mangaupdatesId: c['mangaupdatesId'] as int?,
            )
          : sourceCacheKey(c['sourceId'] as String, c['url'] as String);
      expect(got, c['expect'], reason: c['name'] as String);
    }
    for (final c in cases('cacheFreshness')) {
      final ttl = suggestionsTtl(
        SuggestionRow.values.byName(c['row'] as String),
        empty: c['empty'] as bool,
      );
      final want = (c['expect'] as Map).cast<String, dynamic>();
      expect(ttl, want['ttlSeconds'], reason: c['name'] as String);
      expect(
        suggestionsCacheFresh(c['storedAt'] as int, c['now'] as int, ttl),
        want['fresh'],
        reason: c['name'] as String,
      );
    }
  });
}
