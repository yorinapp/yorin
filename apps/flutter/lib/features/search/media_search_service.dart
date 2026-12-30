import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library_modes.dart';
import 'search_hit.dart';
import 'search_logic.dart';

/// What Search needs from the media side of the app (Stremio add-on catalogs, AniList, anime sources, the book
/// catalogues, the media library): the Movies, TV shows, Anime and Books rows, and the popular rows before a
/// search. The media feature folders (docs/flutter-rewrite.md phases 3-4) provide the real one by overriding
/// [mediaSearchServiceProvider]; until then every row is empty and Search shows its manga results only.
abstract interface class MediaSearchService {
  /// Anime, movie and TV titles of the media library matching [query] (a title's own type in `SearchHit.kind`).
  Future<List<SearchHit>> libraryMedia(String query);

  /// Every add-on catalog with search, all at once. [onAnswer] gets each catalog's new hits, split by the catalog's
  /// type (titles known to be anime sit under [SearchSection.anime]), as it answers; one that fails or takes longer
  /// than [SourceSearch.timeout] is skipped. Completes when every catalog has an outcome.
  Future<void> catalogs(String query, void Function(Map<SearchSection, List<SearchHit>> found) onAnswer);

  /// The movie and TV cards of the last [catalogs] answer for [query] that the background anime check found to be
  /// anime, as Anime hits (iOS `moveDetectedAnime`); Search moves them from Movies and TV shows under Anime.
  Future<List<SearchHit>> detectedAnime(String query);

  /// AniList's catalog.
  Future<List<SearchHit>> anime(String query);

  /// Every installed anime source's first page, all at once: [onStart] gets the sources in order, [onOutcome] each
  /// source's outcome as it ends (a result, a failure, or [SourceTimedOut] after [SourceSearch.timeout]).
  Future<void> animeSources(
    String query, {
    required void Function(List<int> order) onStart,
    required void Function(int sourceId, SourceSearchOutcome<SearchHit> outcome) onOutcome,
  });

  /// Open Library, Google Books and AniList's light novels, merged.
  Future<List<SearchHit>> books(String query);

  /// The popular rows of [sections] (movies, TV shows, anime) before a search; a row with nothing is left out.
  Future<List<PopularRow>> popular(Set<SearchSection> sections);

  /// One popular row's header while its items load: the title and "Show all", with no hits. Null when the row can't
  /// show at all (no add-on has a popular catalog of that type, iOS `TvDiscoverRows.popular` finding none).
  Future<PopularRow?> popularHeader(SearchSection section);
}

class NoMediaSearchService implements MediaSearchService {
  const NoMediaSearchService();

  @override
  Future<List<SearchHit>> libraryMedia(String query) async => const [];
  @override
  Future<void> catalogs(String query, void Function(Map<SearchSection, List<SearchHit>> found) onAnswer) async {}
  @override
  Future<List<SearchHit>> detectedAnime(String query) async => const [];
  @override
  Future<List<SearchHit>> anime(String query) async => const [];
  @override
  Future<void> animeSources(
    String query, {
    required void Function(List<int> order) onStart,
    required void Function(int sourceId, SourceSearchOutcome<SearchHit> outcome) onOutcome,
  }) async => onStart(const []);
  @override
  Future<List<SearchHit>> books(String query) async => const [];
  @override
  Future<List<PopularRow>> popular(Set<SearchSection> sections) async => const [];
  @override
  Future<PopularRow?> popularHeader(SearchSection section) async => null;
}

final mediaSearchServiceProvider = Provider<MediaSearchService>((ref) => const NoMediaSearchService());

/// The scopes whose mode is on (iOS `MediaModeStore.visibleModes`, mapped through `SearchScope.default(for:)`): the
/// capsules offered, and the rows left out for the rest. Follows the app-wide modes ([modeProvider]); by default
/// Manga, Anime and Movies & TV (Books is off until Novels is turned on).
final searchModesProvider = Provider<List<SearchScope>>(
  (ref) => [for (final mode in ref.watch(modeProvider).visible) searchScopeOf(mode)],
);

/// A mode's own search scope (iOS `SearchScope.default(for:)`).
SearchScope searchScopeOf(LibraryMode mode) => switch (mode) {
      LibraryMode.manga => SearchScope.manga,
      LibraryMode.anime => SearchScope.anime,
      LibraryMode.moviesTV => SearchScope.moviesTV,
      LibraryMode.novels => SearchScope.novels,
    };

/// The app-wide mode as its search scope: Search opens on it (never on All, which stays a manual choice). It is
/// the mode chip's mode ([modeProvider]), so switching on any tab moves Search too, as on iOS.
class SearchModeNotifier extends Notifier<SearchScope> {
  @override
  SearchScope build() => searchScopeOf(ref.watch(modeProvider).mode);

  void select(SearchScope scope) {
    final mode = switch (scope) {
      SearchScope.manga => LibraryMode.manga,
      SearchScope.anime => LibraryMode.anime,
      SearchScope.moviesTV => LibraryMode.moviesTV,
      SearchScope.novels => LibraryMode.novels,
      SearchScope.all => null,
    };
    if (mode == null) return;
    ref.read(modeProvider.notifier).select(mode);
    state = searchScopeOf(ref.read(modeProvider).mode);
  }
}

final searchModeProvider = NotifierProvider<SearchModeNotifier, SearchScope>(SearchModeNotifier.new);
