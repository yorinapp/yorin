/// Loads the two Suggestions rows (docs/suggestions.md). Plain Dart: the sources and clients come in as arguments, so
/// the tests run it against stubs.
library;

import 'dart:async';

import '../../domain/manga.dart';
import '../../domain/media/media_http.dart';
import '../../domain/suggestions/suggestions.dart';
import '../../sources/manga_source.dart';
import 'suggestion_clients.dart';
import 'suggestions_cache.dart';

/// The ids the series is already known by on the three sites (its trackers).
class SuggestionIds {
  const SuggestionIds({this.anilist, this.mal, this.mangaupdates});
  final int? anilist;
  final int? mal;
  final int? mangaupdates;
}

/// The Recommended row's answer: the merged cards, and the providers that did not answer.
class RecommendedResult {
  const RecommendedResult(this.items, [this.failed = const []]);
  final List<MergedRecommendation> items;
  final List<SuggestionProvider> failed;
}

/// One card of the From <source> row: the source's own entry and how many searches found it.
class SourceSuggestionItem {
  const SourceSuggestionItem({required this.manga, required this.hits});
  final SourceManga manga;
  final int hits;
}

class SuggestionsService {
  SuggestionsService({
    required MediaHttp http,
    SuggestionsCache? cache,
    this.persist,
    DateTime Function()? clock,
  })  : _anilist = AniListSuggestionsClient(http),
        _mangaupdates = MangaUpdatesSuggestionsClient(http),
        _jikan = JikanSuggestionsClient(http),
        _cache = cache ?? SuggestionsCache.decode(null),
        _clock = clock ?? DateTime.now;

  final AniListSuggestionsClient _anilist;
  final MangaUpdatesSuggestionsClient _mangaupdates;
  final JikanSuggestionsClient _jikan;
  final SuggestionsCache _cache;
  final DateTime Function() _clock;

  /// Called with the cache text after each write, to keep it in the settings store.
  final Future<void> Function(String encoded)? persist;

  /// Sources that said "unsupported" for a related list this session (kept for the day a source offers one).
  final Set<int> unsupportedRelated = {};

  void _save(String key, Object? value, int ttl) {
    final text = _cache.write(key, value, ttl, now: _clock());
    final persist = this.persist;
    if (persist != null) unawaited(persist(text));
  }

  /// The Recommended row. [anime] switches AniList to ANIME and Jikan to anime; MangaUpdates is manga only.
  /// Throws when every provider that was asked failed.
  Future<RecommendedResult> recommended({
    required String title,
    List<String> altTitles = const [],
    SuggestionIds tracked = const SuggestionIds(),
    bool anime = false,
    Set<SuggestionProvider> enabled = const {
      SuggestionProvider.anilist,
      SuggestionProvider.mangaupdates,
      SuggestionProvider.myanimelist,
    },
  }) async {
    final kind = anime ? 'anime' : 'manga';
    final failed = <SuggestionProvider>{};
    final asked = <SuggestionProvider>{};

    // Resolve the ids: trackers first, else one cached or fresh lookup per site.
    final idsKey = 'suggestions:ids:$kind:${normaliseSuggestionTitle(title)}';
    var anilistId = tracked.anilist;
    var malId = tracked.mal;
    var muId = tracked.mangaupdates;
    if (anilistId == null || malId == null || (muId == null && !anime)) {
      final saved = _cache.read(idsKey, now: _clock());
      if (saved is Map) {
        anilistId ??= saved['al'] as int?;
        malId ??= saved['mal'] as int?;
        muId ??= saved['mu'] as int?;
      }
    }
    final needsLookup = (anilistId == null && enabled.contains(SuggestionProvider.anilist)) ||
        (malId == null && enabled.contains(SuggestionProvider.myanimelist)) ||
        (muId == null && !anime && enabled.contains(SuggestionProvider.mangaupdates));
    if (needsLookup) {
      final lookups = <Future<void>>[];
      if (anilistId == null || malId == null) {
        lookups.add(() async {
          try {
            final match = matchAniList(await _anilist.search(title, anime: anime), title, altTitles);
            if (match != null) {
              anilistId ??= match.id;
              malId ??= match.idMal;
            }
          } catch (_) {
            if (enabled.contains(SuggestionProvider.anilist)) failed.add(SuggestionProvider.anilist);
          }
        }());
      }
      if (muId == null && !anime && enabled.contains(SuggestionProvider.mangaupdates)) {
        lookups.add(() async {
          try {
            muId = await _mangaupdates.search(title);
          } catch (_) {
            failed.add(SuggestionProvider.mangaupdates);
          }
        }());
      }
      await Future.wait(lookups);
      if (failed.isEmpty && (anilistId != null || malId != null || muId != null)) {
        _save(idsKey, {'al': anilistId, 'mal': malId, 'mu': muId}, suggestionsRecommendedTtl);
      }
    }

    final cacheKey = recommendedCacheKey(kind, anilistId: anilistId, malId: malId, mangaupdatesId: muId);
    if (failed.isEmpty && cacheKey != null) {
      final saved = _cache.read(cacheKey, now: _clock());
      if (saved != null) return RecommendedResult(_decodeMerged(saved));
    }

    final lists = <SuggestionProvider, List<SuggestionRecommendation>>{};
    Future<void> run(SuggestionProvider provider, int? id, Future<List<SuggestionRecommendation>> Function(int id) load) async {
      if (!enabled.contains(provider) || failed.contains(provider)) return;
      if (id == null) return;
      asked.add(provider);
      try {
        lists[provider] = await load(id);
      } catch (_) {
        failed.add(provider);
      }
    }

    await Future.wait([
      run(SuggestionProvider.anilist, anilistId, (id) => _anilist.recommendations(id, anime: anime)),
      run(SuggestionProvider.mangaupdates, anime ? null : muId, _mangaupdates.recommendations),
      run(SuggestionProvider.myanimelist, malId, (id) => _jikan.recommendations(id, anime: anime)),
    ]);
    if (asked.isNotEmpty && lists.isEmpty) {
      throw const SuggestionProviderException(SuggestionProvider.anilist, 'every provider failed');
    }
    final items = mergeRecommendations(lists);
    final result = RecommendedResult(items, [for (final p in SuggestionProvider.values) if (failed.contains(p)) p]);
    if (cacheKey != null && failed.isEmpty) {
      _save(cacheKey, [for (final m in items) _encodeMerged(m)], suggestionsTtl(SuggestionRow.recommended, empty: items.isEmpty));
    }
    return result;
  }

  static Map<String, Object?> _encodeMerged(MergedRecommendation m) => {
    'title': m.title,
    'cover': m.cover,
    'ids': {for (final e in m.ids.entries) e.key.name: e.value},
    'mal': m.malId,
    'score': m.score,
  };

  static List<MergedRecommendation> _decodeMerged(Object saved) {
    if (saved is! List) return const [];
    final out = <MergedRecommendation>[];
    for (final item in saved) {
      if (item is! Map || item['title'] is! String || item['ids'] is! Map) continue;
      final ids = <SuggestionProvider, int>{};
      for (final p in SuggestionProvider.values) {
        final id = (item['ids'] as Map)[p.name];
        if (id is int) ids[p] = id;
      }
      out.add(
        MergedRecommendation(
          title: item['title'] as String,
          cover: item['cover'] as String?,
          ids: ids,
          malId: item['mal'] as int?,
          providers: [for (final p in SuggestionProvider.values) if (ids.containsKey(p)) p],
          score: (item['score'] as int?) ?? 0,
        ),
      );
    }
    return out;
  }

  /// The From <source> row: keyword searches in the series' own source, at most [suggestionsMaxConcurrent] at a
  /// time, merged and ranked. Throws when every search failed.
  Future<List<SourceSuggestionItem>> fromSource({
    required MangaSource source,
    required SourceManga series,
    List<String> altTitles = const [],
  }) async {
    final cacheKey = sourceCacheKey('${source.id}', series.url);
    final saved = _cache.read(cacheKey, now: _clock());
    if (saved is List) {
      return [
        for (final item in saved)
          if (item is Map && item['manga'] is Map)
            SourceSuggestionItem(
              manga: SourceManga.fromJson(Map<String, Object?>.from(item['manga'] as Map)),
              hits: (item['hits'] as int?) ?? 1,
            ),
      ];
    }
    // The extension's own related list comes first, when it has one.
    final related = <SourceManga>[];
    if (source is RelatedListSource && !unsupportedRelated.contains(source.id)) {
      try {
        related.addAll(await source.relatedList(series));
      } on UnsupportedError {
        unsupportedRelated.add(source.id);
      } catch (_) {
        // A failing related call is not a failing row: the searches still run.
      }
    }
    final queries = suggestionKeywords(series.title, altTitles);
    final results = List<List<SourceManga>?>.filled(queries.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < queries.length) {
        final index = next++;
        try {
          results[index] = await _search(source, queries[index]);
        } catch (_) {
          results[index] = null;
        }
      }
    }

    await Future.wait([for (var i = 0; i < suggestionsMaxConcurrent; i++) worker()]);
    if (queries.isNotEmpty && results.every((r) => r == null)) {
      throw StateError('every search failed');
    }
    final entries = [if (related.isNotEmpty) related, for (final r in results) r ?? const <SourceManga>[]];
    final byUrl = <String, SourceManga>{};
    for (final list in entries) {
      for (final m in list) {
        byUrl.putIfAbsent(m.url, () => m);
      }
    }
    final merged = mergeSourceResults(
      SuggestionSourceEntry(url: series.url, title: series.title),
      [for (final list in entries) [for (final m in list) SuggestionSourceEntry(url: m.url, title: m.title)]],
      const {},
    );
    final items = [for (final s in merged) SourceSuggestionItem(manga: byUrl[s.url]!, hits: s.hits)];
    _save(
      cacheKey,
      [for (final i in items) {'manga': i.manga.toJson(), 'hits': i.hits}],
      suggestionsTtl(SuggestionRow.source, empty: items.isEmpty),
    );
    return items;
  }

  /// One search with the source's default filters; an empty answer is tried once without filters.
  Future<List<SourceManga>> _search(MangaSource source, String query) async {
    if (source is FilterableSource) {
      final filtered = await source.searchWithFilters(query, 1, await source.filters());
      if (filtered.mangas.isNotEmpty) return filtered.mangas;
    }
    return (await source.search(query, 1)).mangas;
  }
}
