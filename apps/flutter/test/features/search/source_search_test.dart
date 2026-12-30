// Every source search has a 25 s timeout and a hung source fails alone (iOS `UnifiedSearchSourcesTests`,
// `CatalogSectionTests`); Movies & TV and Anime fill in as each add-on catalog / source answers.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/search/media_search_service.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/search/unified_search_model.dart';

SearchHit _hit(String id, SearchSection kind) => SearchHit(id: id, title: id, key: '${kind.name}|$id', kind: kind);

class _Media extends NoMediaSearchService {
  _Media({required this.catalogGate, required this.sourceGate});
  final Completer<void> catalogGate;
  final Completer<void> sourceGate;

  @override
  Future<void> catalogs(String query, void Function(Map<SearchSection, List<SearchHit>> found) onAnswer) async {
    onAnswer({SearchSection.movies: [_hit('m1', SearchSection.movies)]});
    await catalogGate.future;
    onAnswer({
      SearchSection.shows: [_hit('s1', SearchSection.shows)],
      SearchSection.anime: [_hit('a1', SearchSection.anime)],
    });
  }

  @override
  Future<void> animeSources(
    String query, {
    required void Function(List<int> order) onStart,
    required void Function(int sourceId, SourceSearchOutcome<SearchHit> outcome) onOutcome,
  }) async {
    onStart([1, 2]);
    onOutcome(2, SourceResults([_hit('x2', SearchSection.anime)]));
    await sourceGate.future;
    onOutcome(1, const SourceTimedOut());
  }
}

void main() {
  group('SourceSearch.run', () {
    test('a source that never answers is skipped at the timeout and the others carry on', () async {
      final arrived = <int>[];
      final outcomes = <int, SourceSearchOutcome<int>>{};
      final began = DateTime.now();
      await SourceSearch.run<int, int>(
        [0, 1, 2, 3],
        limit: const Duration(milliseconds: 300),
        perform: (id) async {
          if (id == 1) await Completer<void>().future; // ignores cancellation, never returns
          if (id == 2) await Future<void>.delayed(const Duration(milliseconds: 50));
          if (id == 3) throw StateError('site down');
          return [id];
        },
        onOutcome: (id, outcome) {
          outcomes[id] = outcome;
          if (outcome is SourceResults<int>) arrived.add(id);
        },
      );
      // The fast ones are reported first, in arrival order; the stuck one is skipped at the timeout.
      expect(arrived, [0, 2]);
      expect(outcomes[1], isA<SourceTimedOut<int>>());
      expect(outcomes[3], isA<SourceFailed<int>>());
      expect(DateTime.now().difference(began).inSeconds, lessThan(5));
    });

    test('the limit is 25 seconds', () => expect(SourceSearch.timeout, const Duration(seconds: 25)));
  });

  group('SourceSearchProgress', () {
    test('keeps source order, is done once every source has an outcome, and lists the skipped', () {
      var progress = const SourceSearchProgress<int, String>(order: [1, 2, 3]);
      expect(progress.isDone, isFalse);
      progress = progress.record(const SourceResults(['b']), 2);
      progress = progress.record(const SourceResults(['a']), 1);
      expect(progress.items, ['a', 'b']);
      expect(progress.isDone, isFalse);
      progress = progress.record(const SourceTimedOut(), 3).record(const SourceResults(['x']), 99);
      expect(progress.isDone, isTrue);
      expect(progress.skipped, [3]);
    });
  });

  group('SearchSection.forCatalog', () {
    test('an anime-only extension files under Anime whatever type its catalog declares', () {
      expect(SearchSection.forCatalog('series', extensionTypes: ['Anime', 'OVA']), SearchSection.anime);
      expect(SearchSection.forCatalog('movie', extensionTypes: ['AnimeMovie']), SearchSection.anime);
    });

    test('a mixed or unknown extension follows the catalog type', () {
      expect(SearchSection.forCatalog('movie', extensionTypes: ['Movie', 'Anime']), SearchSection.movies);
      expect(SearchSection.forCatalog('series', extensionTypes: ['TvSeries']), SearchSection.shows);
      expect(SearchSection.forCatalog('series'), SearchSection.shows);
      expect(SearchSection.forCatalog('series', extensionTypes: []), SearchSection.shows);
      expect(SearchSection.forCatalog('other', extensionTypes: ['Anime']), isNull);
    });
  });

  test('Movies & TV and Anime fill in as each catalog and source answers, and the sections load until all are done', () async {
    final catalogGate = Completer<void>();
    final sourceGate = Completer<void>();
    final container = ProviderContainer(overrides: [
      mediaSearchServiceProvider.overrideWithValue(_Media(catalogGate: catalogGate, sourceGate: sourceGate)),
      searchModesProvider.overrideWithValue(SearchScope.values.where((s) => s != SearchScope.all).toList()),
    ]);
    addTearDown(container.dispose);
    final key = const UnifiedSearchKey(SearchScope.all);
    final sub = container.listen(unifiedSearchProvider(key), (_, _) {});
    final done = container.read(unifiedSearchProvider(key).notifier).start('frieren', record: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    var state = sub.read();
    // The first catalog's movies are already there; the rest is still asking.
    expect(state.movies.map((h) => h.id), ['m1']);
    expect(state.catalogsDone, isFalse);
    expect(state.animeProgress!.items.map((h) => h.id), ['x2']);
    final loading = state.loading(SearchScope.all.sections, mangaLoading: false);
    expect(loading, containsAll([SearchSection.movies, SearchSection.shows, SearchSection.anime]));
    final rows = state.rows(SearchScope.all.sections, const []);
    expect(rows.map((r) => r.section), contains(SearchSection.movies));

    catalogGate.complete();
    sourceGate.complete();
    await done;
    state = sub.read();
    expect(state.shows.map((h) => h.id), ['s1']);
    expect(state.catalogsDone, isTrue);
    expect(state.animeProgress!.isDone, isTrue);
    expect(state.rows(SearchScope.all.sections, const []).firstWhere((r) => r.section == SearchSection.anime).items.map((h) => h.id), ['a1', 'x2']);
    expect(state.loading(SearchScope.all.sections, mangaLoading: false), isEmpty);
  });
}
