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

/// The Recommended answer: every merged card (up to [suggestionsFullCap]) and the providers that did not answer.
class RecommendedResult {
  const RecommendedResult(this.items, [this.failed = const []]);
  final List<MergedRecommendation> items;

  /// What the row shows.
  List<MergedRecommendation> get row => items.take(suggestionsRowCap).toList();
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
      // A bare list is an older save that kept only the row's 20: ask again.
      if (saved is Map) return RecommendedResult(_decodeMerged(saved['full']));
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
    final items = mergeRecommendations(lists, cap: suggestionsFullCap);
    final result = RecommendedResult(items, [for (final p in SuggestionProvider.values) if (failed.contains(p)) p]);
    if (cacheKey != null && failed.isEmpty) {
      _save(cacheKey, {'full': [for (final m in items) _encodeMerged(m)]}, suggestionsTtl(SuggestionRow.recommended, empty: items.isEmpty));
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

  static List<MergedRecommendation> _decodeMerged(Object? saved) {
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

  /// The From <source> row: the first page of the keyword searches in the series' own source, merged and ranked. Throws when every search failed.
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
    final pager = await fromSourcePager(source: source, series: series, altTitles: altTitles);
    final items = pager.items(suggestionsRowCap);
    _save(
      cacheKey,
      [for (final i in items) {'manga': i.manga.toJson(), 'hits': i.hits}],
      suggestionsTtl(SuggestionRow.source, empty: items.isEmpty),
    );
    return items;
  }

  /// The full From <source> list: the related list and each query's first page, then further pages on demand. Not
  /// cached. Throws when every search failed.
  Future<FromSourcePager> fromSourcePager({
    required MangaSource source,
    required SourceManga series,
    List<String> altTitles = const [],
  }) async {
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
    final pager = FromSourcePager._(source, series, related, [
      for (final query in suggestionKeywords(series.title, altTitles)) _SourceQuery(query),
    ]);
    await pager.loadMore();
    if (pager._queries.isNotEmpty && pager._queries.every((q) => q.failed)) {
      throw StateError('every search failed');
    }
    return pager;
  }
}

/// One keyword query and what its pages have answered so far.
class _SourceQuery {
  _SourceQuery(this.text);

  final String text;
  final List<SourceManga> results = [];
  final Set<String> urls = {};
  int pages = 0;
  bool failed = false;
  bool done = false;

  /// The first page needed the source's default filters (not the retry without them); later pages ask the same way.
  bool filtered = false;
}

/// The From <source> searches, one page of every live query at a time. An empty page, a page with nothing new for
/// its query, a failed page or the [suggestionsFullPages]th page ends that query.
class FromSourcePager {
  FromSourcePager._(this._source, this._series, this._related, this._queries);

  final MangaSource _source;
  final SourceManga _series;
  final List<SourceManga> _related;
  final List<_SourceQuery> _queries;

  bool get hasMore => _queries.any((q) => !q.done);

  /// The next page of every live query, at most [suggestionsMaxConcurrent] at a time.
  Future<void> loadMore() async {
    final live = [for (final q in _queries) if (!q.done) q];
    var next = 0;
    Future<void> worker() async {
      while (next < live.length) {
        await _load(live[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < suggestionsMaxConcurrent; i++) worker()]);
  }

  Future<void> _load(_SourceQuery query) async {
    final page = query.pages + 1;
    final List<SourceManga> found;
    try {
      found = await _search(query, page);
    } catch (_) {
      query.failed = page == 1;
      query.done = true;
      return;
    }
    query.pages = page;
    var fresh = false;
    for (final m in found) {
      if (query.urls.add(m.url)) {
        query.results.add(m);
        fresh = true;
      }
    }
    if (!fresh || page >= suggestionsFullPages) query.done = true;
  }

  /// The first page with the source's default filters, tried once without them when empty.
  Future<List<SourceManga>> _search(_SourceQuery query, int page) async {
    final source = _source;
    if (source is FilterableSource && (page == 1 || query.filtered)) {
      final found = await source.searchWithFilters(query.text, page, await source.filters());
      if (page > 1 || found.mangas.isNotEmpty) {
        query.filtered = true;
        return found.mangas;
      }
    }
    return (await source.search(query.text, page)).mangas;
  }

  /// Everything so far, merged and ranked, at most [cap].
  List<SourceSuggestionItem> items(int cap) {
    final lists = [if (_related.isNotEmpty) _related, for (final q in _queries) q.results];
    final byUrl = <String, SourceManga>{};
    for (final list in lists) {
      for (final m in list) {
        byUrl.putIfAbsent(m.url, () => m);
      }
    }
    final merged = mergeSourceResults(
      SuggestionSourceEntry(url: _series.url, title: _series.title),
      [for (final list in lists) [for (final m in list) SuggestionSourceEntry(url: m.url, title: m.title)]],
      const {},
      cap: cap,
    );
    final items = [for (final s in merged) SourceSuggestionItem(manga: byUrl[s.url]!, hits: s.hits)];
    if (cap < suggestionsFullCap) return items;
    // The full list: titles already shown keep their place and later pages only add at the end, so nothing jumps
    // while scrolling (contracts/fixtures/suggestions/README.md).
    final byItem = {for (final i in items) i.manga.url: i};
    final kept = [for (final url in _shown) ?byItem[url]];
    final known = {for (final i in kept) i.manga.url};
    final ordered = [...kept, ...items.where((i) => !known.contains(i.manga.url))].take(cap).toList();
    _shown = [for (final i in ordered) i.manga.url];
    return ordered;
  }

  List<String> _shown = const [];
}
