/// The state behind Search's results split by type (iOS `UnifiedSearchView`): "In your library" first, then Movies,
/// TV shows, Anime (AniList's catalog, then your anime sources), Manga (every enabled manga source) and Books.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import 'global_search_model.dart';
import 'media_search_service.dart';
import 'search_hit.dart';
import 'search_logic.dart';
import 'search_preferences.dart';

/// Debounce before typing starts a search (iOS `UnifiedSearchView.debounce`).
const searchDebounce = Duration(milliseconds: 600);

/// Which global-search instance the unified view uses for its manga row.
const unifiedMangaScope = 'unified';

/// One unified search: its scope, and which page owns it (the Search tab, or a section's own search pushed from
/// Modern Browse, which must not share the tab's results).
class UnifiedSearchKey {
  const UnifiedSearchKey(this.scope, [this.instance = tab]);

  static const tab = 'tab';

  final SearchScope scope;
  final String instance;

  /// The global-search instance of its manga row.
  String get mangaScope => instance == tab ? unifiedMangaScope : '$unifiedMangaScope-$instance';

  @override
  bool operator ==(Object other) => other is UnifiedSearchKey && other.scope == scope && other.instance == instance;

  @override
  int get hashCode => Object.hash(scope, instance);
}

class UnifiedSearchState {
  const UnifiedSearchState({
    this.searched = '',
    this.library = const [],
    this.movies = const [],
    this.shows = const [],
    this.animeCatalog = const [],
    this.catalogsDone = true,
    this.anime,
    this.animeProgress,
    this.books,
  });

  /// The query the results are for; empty before a search.
  final String searched;
  final List<SearchHit> library;

  /// What the add-on catalogs have answered so far; each shows as it answers.
  final List<SearchHit> movies;
  final List<SearchHit> shows;

  /// Anime found by the add-ons' catalogs (and CloudStream extensions of anime), after AniList's.
  final List<SearchHit> animeCatalog;

  /// Every add-on catalog has an outcome (results, failure or timeout); until then the sections they feed load.
  final bool catalogsDone;

  /// Null while that section is still asking.
  final List<SearchHit>? anime;

  /// The installed anime sources' results as they arrive, after the catalogs' under Anime.
  final SourceSearchProgress<int, SearchHit>? animeProgress;
  final List<SearchHit>? books;

  UnifiedSearchState copyWith({
    String? searched,
    List<SearchHit>? library,
    List<SearchHit>? movies,
    List<SearchHit>? shows,
    List<SearchHit>? animeCatalog,
    bool? catalogsDone,
    List<SearchHit>? Function()? anime,
    SourceSearchProgress<int, SearchHit>? Function()? animeProgress,
    List<SearchHit>? Function()? books,
  }) =>
      UnifiedSearchState(
        searched: searched ?? this.searched,
        library: library ?? this.library,
        movies: movies ?? this.movies,
        shows: shows ?? this.shows,
        animeCatalog: animeCatalog ?? this.animeCatalog,
        catalogsDone: catalogsDone ?? this.catalogsDone,
        anime: anime != null ? anime() : this.anime,
        animeProgress: animeProgress != null ? animeProgress() : this.animeProgress,
        books: books != null ? books() : this.books,
      );

  /// The result rows for [sections], with [mangaHits] under Manga.
  List<SearchRow<SearchHit>> rows(Set<SearchSection> sections, List<SearchHit> mangaHits) {
    final hits = <SearchSection, List<SearchHit>>{
      SearchSection.library: library,
      SearchSection.movies: movies,
      SearchSection.shows: shows,
      SearchSection.anime: [...?anime, ...animeCatalog, ...?animeProgress?.items],
      SearchSection.manga: mangaHits,
      SearchSection.books: books ?? const [],
    };
    return UnifiedSearch.group(UnifiedSearch.scoped(hits, sections, (h) => h.kind), key: (h) => h.key);
  }

  /// The sections still asking.
  Set<SearchSection> loading(Set<SearchSection> sections, {required bool mangaLoading}) => {
        if (!catalogsDone) ...[SearchSection.movies, SearchSection.shows],
        if (anime == null || animeProgress?.isDone != true || !catalogsDone) SearchSection.anime,
        if (mangaLoading) SearchSection.manga,
        if (books == null) SearchSection.books,
      }.intersection(sections);
}

abstract final class UnifiedSearchLogic {
  /// Takes [moved] out of Movies and TV shows (by id) and, when the scope shows Anime, adds those not there yet under
  /// Anime (iOS `moveDetectedAnime`).
  static UnifiedSearchState moveDetectedAnime(UnifiedSearchState state, List<SearchHit> moved, {required bool toAnime}) {
    final ids = {for (final hit in moved) hit.id};
    final known = {for (final hit in [...?state.anime, ...state.animeCatalog]) hit.id};
    return state.copyWith(
      movies: state.movies.where((h) => !ids.contains(h.id)).toList(),
      shows: state.shows.where((h) => !ids.contains(h.id)).toList(),
      animeCatalog: toAnime ? [...state.animeCatalog, ...moved.where((h) => !known.contains(h.id))] : state.animeCatalog,
    );
  }
}

/// Every manga source's results, first page each, in source order.
List<SearchHit> mangaHitsOf(GlobalSearchState global) => [
      for (final row in global.rows)
        if (row.state case SourceSearchResults(:final items))
          for (final item in items) SearchHit.manga(item, row.source.id),
    ];

class UnifiedSearchNotifier extends Notifier<UnifiedSearchState> {
  UnifiedSearchNotifier(this.key);
  final UnifiedSearchKey key;

  SearchScope get scope => key.scope;

  int _generation = 0;

  @override
  UnifiedSearchState build() => const UnifiedSearchState();

  /// The rows the scope shows: its sections less those of the modes that are off.
  Set<SearchSection> get sections =>
      scope.sections.difference(SearchScope.hiddenSections(ref.read(searchModesProvider)));

  /// Clears the results (the field was emptied).
  void clear() {
    _generation++;
    state = const UnifiedSearchState();
  }

  /// Starts searching [raw]; [record] adds it to the history (submit, a tap on a recent search).
  Future<void> start(String raw, {bool record = true}) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    if (record) await ref.read(searchPreferencesProvider.notifier).recordSearch(text);
    if (!ref.mounted) return;
    final generation = ++_generation;
    final sections = this.sections;
    final video = sections.any(const {SearchSection.movies, SearchSection.shows, SearchSection.anime}.contains);
    final wantsAnime = sections.contains(SearchSection.anime);
    final wantsBooks = sections.contains(SearchSection.books);
    state = UnifiedSearchState(
      searched: text,
      catalogsDone: !video,
      anime: wantsAnime ? null : const [],
      animeProgress: wantsAnime ? null : const SourceSearchProgress(order: []),
      books: wantsBooks ? null : const [],
    );
    bool current() => ref.mounted && generation == _generation;
    final media = ref.read(mediaSearchServiceProvider);

    if (sections.contains(SearchSection.manga)) {
      ref.read(globalSearchProvider(key.mangaScope).notifier).search(text);
    }
    Future<void> run(Future<void> Function() job) async {
      try {
        await job();
      } catch (_) {
        // A section that fails shows nothing; the others carry on.
      }
    }

    await Future.wait([
      run(() async {
        final found = await _searchLibrary(text, media);
        if (current()) state = state.copyWith(library: found);
      }),
      if (video)
        run(() async {
          // Each catalog shows as it answers; one that fails or takes longer than 25 s is skipped.
          await media.catalogs(text, (found) {
            if (!current()) return;
            state = state.copyWith(
              movies: [...state.movies, ...?found[SearchSection.movies]],
              shows: [...state.shows, ...?found[SearchSection.shows]],
              animeCatalog: wantsAnime ? [...state.animeCatalog, ...?found[SearchSection.anime]] : state.animeCatalog,
            );
          });
          if (!current()) return;
          state = state.copyWith(catalogsDone: true);
          // The cards found to be anime in the background move under Anime later (iOS `moveDetectedAnime`).
          final moved = await media.detectedAnime(text);
          if (!current() || moved.isEmpty) return;
          state = UnifiedSearchLogic.moveDetectedAnime(state, moved, toAnime: wantsAnime);
        }),
      if (wantsAnime) ...[
        run(() async {
          final found = await media.anime(text).timeout(SourceSearch.timeout, onTimeout: () => const <SearchHit>[]);
          if (current()) state = state.copyWith(anime: () => [...found, ...?state.anime]);
        }),
        run(() async {
          // Each source shows as it answers; one that fails or takes longer than 25 s is skipped.
          await media.animeSources(
            text,
            onStart: (order) {
              if (current()) state = state.copyWith(animeProgress: () => SourceSearchProgress(order: order));
            },
            onOutcome: (id, outcome) {
              final progress = state.animeProgress;
              if (current() && progress != null) state = state.copyWith(animeProgress: () => progress.record(outcome, id));
            },
          );
        }),
      ],
      if (wantsBooks)
        run(() async {
          final found = await media.books(text).timeout(SourceSearch.timeout, onTimeout: () => const <SearchHit>[]);
          if (current()) state = state.copyWith(books: () => found);
        }),
    ]);
    // A section whose service threw stays "loading"; settle it so no placeholder is left behind.
    if (current()) {
      final progress = state.animeProgress ?? const SourceSearchProgress<int, SearchHit>(order: []);
      state = state.copyWith(
        catalogsDone: true,
        anime: () => state.anime ?? const [],
        // A source that never reported counts as skipped, so no placeholder is left behind.
        animeProgress: () => progress.isDone
            ? progress
            : SourceSearchProgress(
                order: progress.order,
                outcomes: {for (final id in progress.order) id: progress.outcomes[id] ?? const SourceTimedOut<SearchHit>()},
              ),
        books: () => state.books ?? const [],
      );
    }
  }

  Future<List<SearchHit>> _searchLibrary(String text, MediaSearchService media) async {
    final titles = ref.read(mangaRepositoryProvider).library();
    final mangaHits = [
      for (final item in titles)
        if (UnifiedSearch.libraryMatches(title: item.manga.title, query: text)) SearchHit.libraryManga(item.manga),
    ];
    final mediaHits = await media.libraryMedia(text).catchError((_) => const <SearchHit>[]);
    return [...mediaHits.where((h) => UnifiedSearch.libraryMatches(title: h.title, query: text)), ...mangaHits];
  }
}

final unifiedSearchProvider = NotifierProvider.autoDispose.family<UnifiedSearchNotifier, UnifiedSearchState, UnifiedSearchKey>(
  UnifiedSearchNotifier.new,
);
