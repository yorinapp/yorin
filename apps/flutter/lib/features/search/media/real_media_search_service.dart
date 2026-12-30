/// The real [MediaSearchService] (iOS `UnifiedSearchView`'s search functions and `SearchPopularRows`): add-on
/// catalogs (Cinemeta and the rest) for Movies, TV shows and anime, AniList's catalog and the installed anime
/// sources for Anime, Open Library, Google Books and AniList's light novels for Books, the media library, and the
/// popular rows before a search. Phone Search and TV Search both read it through `mediaSearchServiceProvider`.
library;

import '../../browse/browse_prefs.dart' show filterLanguagesProvider, showsLanguage;
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../data/db/providers.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../sources/media/media_providers.dart';
import '../../library/library_modes.dart';
import '../../media_show/catalog/catalog_models.dart';
import '../../media_show/catalog/catalog_providers.dart';
import '../../media_show/discover/discover_layout.dart';
import '../../media_show/discover/discover_grid_screen.dart';
import '../../media_show/media_show_paths.dart';
import '../../novels/books/book_metadata_client.dart';
import '../../settings/settings_keys.dart';
import '../../servers/yorin_server_hub.dart' show yorinServerHubProvider;
import '../../stremio/core/stremio_addons.dart';
import '../../stremio/core/stremio_models.dart';
import '../../stremio/core/tv_discover_rows.dart';
import '../../stremio/data/anime_detect_store.dart';
import '../../stremio/data/stremio_hub.dart';
import '../../stremio/ui/stremio_nav.dart' show pushStremioPage;
import '../../stremio/ui/tv_discover_model.dart' show TvCatalogQuery;
import '../../stremio/ui/tv_discover_screen.dart' show TvCatalogGridScreen;
import '../media_search_service.dart';
import '../search_hit.dart';
import '../search_logic.dart';
import 'media_search_hits.dart';
import '../../../l10n/l10n.dart';

class RealMediaSearchService implements MediaSearchService {
  RealMediaSearchService(this._ref);
  final Ref _ref;

  /// The movie and TV cards of each query's catalog answer, for [detectedAnime].
  final _checked = <String, List<StremioMetaPreview>>{};

  static const rowLimit = 20;

  bool get _english {
    final store = _ref.read(settingsStoreProvider).value;
    return store != null && store.get(AppSettingKeys.englishTitles);
  }

  bool get _adult => _ref.read(discoverPrefsProvider).adult;

  @override
  Future<List<SearchHit>> libraryMedia(String query) async {
    final library = await _ref.read(mediaLibraryProvider.future);
    return [
      for (final entry in library)
        if (UnifiedSearch.libraryMatches(title: entry.media.title, query: query)) MediaSearchHits.libraryMedia(entry),
    ];
  }

  @override
  Future<void> catalogs(String query, void Function(Map<SearchSection, List<SearchHit>> found) onAnswer) async {
    final hub = _ref.read(stremioHubProvider.notifier);
    try {
      await hub.start().timeout(SourceSearch.timeout);
    } on Object {
      // A hub that is slow to start is searched with what it has.
    }
    final pairs = StremioSelection.searchCatalogs(hub.refs);
    if (pairs.isEmpty) return;
    final store = _ref.read(animeDetectStoreProvider);
    final servers = _ref.read(yorinServerHubProvider.notifier);
    // Cards of animation titles are checked in the background (cached, one at a time); the results show at once with
    // what is known, and [detectedAnime] moves the rest under Anime when the check is done (iOS `moveDetectedAnime`).
    final checked = _checked[query] = <StremioMetaPreview>[];
    // A title that two catalogs both return stays once (the first), as Stremio shows it.
    final seen = <SearchSection, Set<String>>{};
    await SourceSearch.run<int, StremioMetaPreview>(
      [for (var i = 0; i < pairs.length; i++) i],
      perform: (index) => hub.catalog(pairs[index].addon, pairs[index].catalog, extras: [(name: 'search', value: query)]),
      onOutcome: (index, outcome) {
        if (outcome is! SourceResults<StremioMetaPreview>) return;
        final pair = pairs[index];
        // A CloudStream extension that is only anime files its results under Anime whatever type its catalog declares.
        final section = SearchSection.forCatalog(
          pair.catalog.type,
          extensionTypes: servers.animeKind(pair.addon.manifestUrl) == 'only' ? const ['anime'] : null,
        );
        if (section == null) return;
        if (section != SearchSection.anime) checked.addAll(outcome.items);
        final found = <SearchSection, List<SearchHit>>{};
        for (final item in outcome.items) {
          final isAnime = item.type == 'anime' || store.isAnime(item.id);
          final target = section != SearchSection.anime && isAnime ? SearchSection.anime : section;
          if (!(seen[target] ??= {}).add('${item.type}:${item.id}')) continue;
          (found[target] ??= []).add(MediaSearchHits.stremio(item, anime: target == SearchSection.anime || isAnime));
        }
        if (found.isNotEmpty) onAnswer(found);
      },
    );
  }

  @override
  Future<List<SearchHit>> detectedAnime(String query) async {
    final items = _checked.remove(query) ?? const <StremioMetaPreview>[];
    if (items.isEmpty) return const [];
    final store = _ref.read(animeDetectStoreProvider);
    await store.detectCards(items);
    return [
      for (final item in items)
        if (store.isAnime(item.id)) MediaSearchHits.stremio(item, anime: true),
    ];
  }

  @override
  Future<List<SearchHit>> anime(String query) async {
    final adult = _adult;
    final english = _english;
    final found = await _ref.read(aniListClientProvider).search(query, adult: adult);
    return [
      for (final media in found)
        if (adult || !media.isAdult) MediaSearchHits.anilist(media, english: english),
    ];
  }

  @override
  Future<void> animeSources(
    String query, {
    required void Function(List<int> order) onStart,
    required void Function(int sourceId, SourceSearchOutcome<SearchHit> outcome) onOutcome,
  }) async {
    try {
      await _ref.read(installedMediaSourcesProvider.future).timeout(SourceSearch.timeout);
    } on Object {
      // Searched with what is installed.
    }
    final languages = _ref.read(filterLanguagesProvider);
    final hiddenByLanguage = {
      for (final s in _ref.read(installedMediaSourcesProvider).value ?? const [])
        if (!showsLanguage(languages, s.entry.lang)) s.id,
    };
    final sources = [for (final s in _ref.read(animeSourcesProvider)) if (!hiddenByLanguage.contains(s.id)) s];
    onStart([for (final source in sources) source.id]);
    final byId = {for (final source in sources) source.id: source};
    await SourceSearch.run<int, SearchHit>(
      byId.keys,
      perform: (id) async {
        final source = byId[id]!;
        final items = await source.search(query);
        return [for (final item in items) MediaSearchHits.source(item, sourceId: source.id, sourceName: source.name)];
      },
      onOutcome: onOutcome,
    );
  }

  @override
  Future<List<SearchHit>> books(String query) async {
    final results = await _ref.read(bookMetadataClientProvider).search(query);
    return [for (final book in results.books) MediaSearchHits.book(book)];
  }

  @override
  Future<List<PopularRow>> popular(Set<SearchSection> sections) async {
    final wantsVideo = sections.contains(SearchSection.movies) || sections.contains(SearchSection.shows);
    final rows = await Future.wait([
      if (wantsVideo) _popularVideo(sections) else Future.value(const <PopularRow>[]),
      if (sections.contains(SearchSection.anime)) _popularAnime().then((r) => [?r]) else Future.value(const <PopularRow>[]),
    ]);
    return [for (final r in rows) ...r];
  }

  @override
  Future<PopularRow?> popularHeader(SearchSection section) async {
    switch (section) {
      case SearchSection.movies || SearchSection.shows:
        final movies = section == SearchSection.movies;
        final catalog = await _popularCatalog(movies ? 'movie' : 'series');
        if (catalog == null) return null;
        return _videoRow(movies ? currentL10n().browsePopularMovies : currentL10n().browsePopularTVShows, catalog, const []);
      case SearchSection.anime:
        return _animeRow(const [], adult: _adult);
      default:
        return null;
    }
  }

  /// The add-on catalog behind a popular row of [type] (iOS `TvDiscoverRows.popular` after `hub.start`).
  Future<TvCatalogRow?> _popularCatalog(String type) async {
    final hub = _ref.read(stremioHubProvider.notifier);
    await hub.start();
    return TvDiscoverRows.popular(hub.refs, type: type, year: DateTime.now().year);
  }

  PopularRow _videoRow(String title, TvCatalogRow catalog, List<SearchHit> hits) => PopularRow(
        title: title,
        hits: hits,
        // "Show all": the catalog's paged grid (iOS `.tvCatalog(TVCatalogQuery)`).
        showAll: (context) => pushStremioPage(
          context,
          TvCatalogGridScreen(
            query: TvCatalogQuery(
              title: title,
              addonKey: catalog.addon.manifestUrl,
              type: catalog.catalog.type,
              catalogId: catalog.catalog.id,
              genre: catalog.extras['genre'],
            ),
          ),
        ),
      );

  PopularRow _animeRow(List<SearchHit> hits, {required bool adult}) => PopularRow(
        title: currentL10n().browsePopularAnime,
        hits: hits,
        showAllLocation: MediaShowPaths.grid,
        showAllExtra: DiscoverGridArgs(
          title: currentL10n().browsePopularAnime,
          query: CatalogQuery(sort: CatalogSort.trending, adult: adult),
        ),
      );

  Future<List<PopularRow>> _popularVideo(Set<SearchSection> sections) async {
    final hub = _ref.read(stremioHubProvider.notifier);
    final store = _ref.read(animeDetectStoreProvider);
    Future<PopularRow?> row(String title, String type) async {
      final catalog = await _popularCatalog(type);
      if (catalog == null) return null;
      try {
        final items = await hub.catalog(catalog.addon, catalog.catalog, extras: catalog.extraValues);
        if (items.isEmpty) return null;
        return _videoRow(title, catalog, [
          for (final item in items.take(rowLimit))
            MediaSearchHits.stremio(
              item,
              anime: item.type == 'anime' || store.isAnime(item.id),
              detectedAnime: store.isAnime(item.id),
              posterCaption: true,
            ),
        ]);
      } catch (_) {
        return null;
      }
    }

    final found = await Future.wait([
      if (sections.contains(SearchSection.movies)) row(currentL10n().browsePopularMovies, 'movie') else Future.value(null),
      if (sections.contains(SearchSection.shows)) row(currentL10n().browsePopularTVShows, 'series') else Future.value(null),
    ]);
    return [?found.elementAtOrNull(0), ?found.elementAtOrNull(1)];
  }

  Future<PopularRow?> _popularAnime() async {
    final adult = _adult;
    final english = _english;
    try {
      final page = await _ref
          .read(aniListClientProvider)
          .browse(CatalogQuery(sort: CatalogSort.trending, adult: adult), perPage: rowLimit);
      final items = [for (final m in page.items) if (adult || !m.isAdult) m];
      if (items.isEmpty) return null;
      return _animeRow(
        [for (final m in items) MediaSearchHits.anilist(m, english: english, posterCaption: true, romajiTitle: true)],
        adult: adult,
      );
    } catch (_) {
      return null;
    }
  }
}

/// The real service for `mediaSearchServiceProvider`.
final realMediaSearchServiceProvider = Provider<MediaSearchService>((ref) => RealMediaSearchService(ref));

/// The search scopes of the modes that are on (iOS `MediaModeStore.visibleModes`), for `searchModesProvider`.
final modeSearchScopesProvider = Provider<List<SearchScope>>((ref) {
  final visible = ref.watch(modeProvider).visible;
  return [
    for (final mode in visible)
      switch (mode) {
        LibraryMode.manga => SearchScope.manga,
        LibraryMode.anime => SearchScope.anime,
        LibraryMode.moviesTV => SearchScope.moviesTV,
        LibraryMode.novels => SearchScope.novels,
      },
  ];
});

/// The two overrides to add to the app's provider overrides.
List<Override> mediaSearchOverrides() => [
      mediaSearchServiceProvider.overrideWith((ref) => RealMediaSearchService(ref)),
      searchModesProvider.overrideWith((ref) => ref.watch(modeSearchScopesProvider)),
    ];
