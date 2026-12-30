import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/search/global_search_model.dart';
import 'package:yorin/features/search/search_preferences.dart';
import 'package:yorin/sources/manga_source.dart';

class _Source implements MangaSource {
  _Source(this.id, this.name, {this.lang = 'en', this.results = const [], this.fails = false, this.kind = SourceKind.js});

  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  final SourceKind kind;
  final List<String> results;
  final bool fails;

  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};

  @override
  Future<MangasPage> search(String query, int page) async {
    if (fails) throw Exception('The site did not answer.');
    return MangasPage([for (final t in results) SourceManga(url: '/$id/$t', title: t)], hasNextPage: false);
  }

  @override
  Future<MangasPage> popular(int page) => throw UnimplementedError();
  @override
  Future<MangasPage> latest(int page) => throw UnimplementedError();
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

SourceSearchRow _row(MangaSource s, SourceSearchState state, int order) => SourceSearchRow(source: s, state: state, order: order);

void main() {
  group('searchableSources', () {
    final sources = [_Source(1, 'Zed'), _Source(2, 'Alpha'), _Source(3, 'Beta', lang: 'fr'), _Source(4, 'Pinned')];

    test('enabled languages, not hidden, pinned first then by name', () {
      final found = searchableSources(sources,
          pinned: {'4'}, hidden: {'1'}, languages: {'en'}, onlyPinned: false);
      expect([for (final s in found) s.name], ['Pinned', 'Alpha']);
    });

    test('only pinned keeps just the pinned ones', () {
      final found = searchableSources(sources, pinned: {'4'}, hidden: {}, languages: {'en'}, onlyPinned: true);
      expect([for (final s in found) s.name], ['Pinned']);
    });

    test('a server source shows whatever the languages', () {
      final server = _Source(9, 'Server', lang: 'ja', kind: SourceKind.yorinServer);
      final found = searchableSources([server], pinned: {}, hidden: {}, languages: {'en'}, onlyPinned: false);
      expect(found, hasLength(1));
    });
  });

  group('rankRows', () {
    test('results first, then loading, then empty, then failures; ties keep the search order', () {
      final a = _Source(1, 'a');
      final item = SearchMangaItemStub.item;
      final rows = rankRows([
        _row(a, const SourceSearchFailed('x'), 0),
        _row(_Source(2, 'b'), const SourceSearchResults([]), 1),
        _row(_Source(3, 'c'), const SourceSearchLoading(), 2),
        _row(_Source(4, 'd'), SourceSearchResults([item]), 3),
        _row(_Source(5, 'e'), SourceSearchResults([item]), 4),
      ]);
      expect([for (final r in rows) r.id], [4, 5, 3, 2, 1]);
    });

    test('visibleRows with only results keeps rows with results and those still loading', () {
      final item = SearchMangaItemStub.item;
      final rows = [
        _row(_Source(1, 'a'), SourceSearchResults([item]), 0),
        _row(_Source(2, 'b'), const SourceSearchResults([]), 1),
        _row(_Source(3, 'c'), const SourceSearchLoading(), 2),
      ];
      expect([for (final r in visibleRows(rows, onlyWithResults: true)) r.id], [1, 3]);
      expect(visibleRows(rows, onlyWithResults: false), hasLength(3));
    });
  });

  group('GlobalSearchNotifier', () {
    late YorinDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sourceFamiliesProvider.overrideWithValue([
          Provider<List<MangaSource>>((ref) => [
                _Source(1, 'Alpha', results: ['Frieren', 'Bleach']),
                _Source(2, 'Beta', fails: true),
                _Source(3, 'Gamma'),
              ]),
        ]),
      ]);
    });

    tearDown(() {
      container.dispose();
      db.close();
    });

    test('searches every enabled source, links results to the database and ranks the rows', () async {
      final provider = globalSearchProvider('test');
      final sub = container.listen(provider, (_, _) {});
      await container.read(provider.notifier).search('fri');
      final state = container.read(provider);
      expect(state.query, 'fri');
      expect([for (final r in state.rows) r.id], [1, 3, 2]);
      final results = state.rows.first.state as SourceSearchResults;
      expect([for (final i in results.items) i.manga.title], ['Frieren', 'Bleach']);
      expect(results.items.first.id, greaterThan(0));
      expect(state.rows.last.state, isA<SourceSearchFailed>());
      expect(state.finishedCount, 3);
      sub.close();
    });

    test('pinned only searches just the pinned sources', () async {
      final prefs = container.read(searchPreferencesProvider.notifier);
      await prefs.setOnlyPinned(true);
      final provider = globalSearchProvider('test');
      final sub = container.listen(provider, (_, _) {});
      await container.read(provider.notifier).search('fri');
      expect(container.read(provider).rows, isEmpty);
      sub.close();
    });

    test('toggleFavorite writes the library and marks the result', () async {
      final provider = globalSearchProvider('test');
      final sub = container.listen(provider, (_, _) {});
      final notifier = container.read(provider.notifier);
      await notifier.search('fri');
      final item = (container.read(provider).rows.first.state as SourceSearchResults).items.first;
      notifier.toggleFavorite(item);
      expect(container.read(mangaRepositoryProvider).byId(item.id)!.favorite, isTrue);
      final fresh = (container.read(provider).rows.first.state as SourceSearchResults).items.first;
      expect(fresh.favorite, isTrue);
      sub.close();
    });
  });
}

/// A result item for ranking tests, which never read its record.
abstract final class SearchMangaItemStub {
  static final item = SearchMangaItem(
    record: MangaRecord(source: 1, url: '/m', title: 'T'),
    manga: const SourceManga(url: '/m', title: 'T'),
  );
}
