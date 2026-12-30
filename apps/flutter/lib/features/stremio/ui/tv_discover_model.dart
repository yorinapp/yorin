/// Browse > Discover in Movies & TV (port of `TVDiscoverModel.swift`): the hero from Cinemeta's top rated movies,
/// Continue watching, Trakt's recommendations, Cinemeta's popular / top rated / new rows, genres, then a row per other
/// add-on catalog.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../media_show/media_target.dart';
import '../core/stremio_addons.dart';
import '../core/stremio_anime_kind.dart';
import '../core/stremio_library.dart';
import '../core/stremio_manifest.dart';
import '../core/stremio_models.dart';
import '../core/tv_discover_rows.dart';
import '../data/anime_detect_store.dart';
import '../data/stremio_entry_store.dart';
import '../data/stremio_hub.dart';
import '../data/stremio_recommendations.dart';
import '../data/stremio_storage.dart';
import '../../../l10n/l10n.dart';

/// A row's loading state.
sealed class Loadable<T> {
  const Loadable();
}

class Loading<T> extends Loadable<T> {
  const Loading();
}

class Ready<T> extends Loadable<T> {
  const Ready(this.value);
  final T value;
}

class Failed<T> extends Loadable<T> {
  const Failed(this.message);
  final String message;
}

/// A See-all grid for one add-on catalog, with its type and genre.
class TvCatalogQuery {
  const TvCatalogQuery({required this.title, required this.addonKey, required this.type, required this.catalogId, this.genre});
  final String title;

  /// The add-on's manifest url (as the hub's refs have it).
  final String addonKey;
  final String type;
  final String catalogId;
  final String? genre;

  TvCatalogQuery copyWith({String? type, Object? genre = _keep}) => TvCatalogQuery(
    title: title,
    addonKey: addonKey,
    type: type ?? this.type,
    catalogId: catalogId,
    genre: identical(genre, _keep) ? this.genre : genre as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is TvCatalogQuery &&
      other.addonKey == addonKey &&
      other.type == type &&
      other.catalogId == catalogId &&
      other.genre == genre &&
      other.title == title;

  @override
  int get hashCode => Object.hash(title, addonKey, type, catalogId, genre);
}

const Object _keep = Object();

/// Discover's row order and hidden rows (`pref_tv_discover_order`, `pref_tv_discover_hidden`), as the Android app keeps
/// them.
class TvDiscoverPrefs {
  const TvDiscoverPrefs({this.order = const [], this.hidden = const {}});
  final List<String> order;
  final Set<String> hidden;
}

final tvDiscoverPrefsProvider = NotifierProvider<TvDiscoverPrefsNotifier, TvDiscoverPrefs>(TvDiscoverPrefsNotifier.new);

class TvDiscoverPrefsNotifier extends Notifier<TvDiscoverPrefs> {
  @override
  TvDiscoverPrefs build() {
    final prefs = ref.watch(stremioPreferencesProvider).value;
    if (prefs == null) return const TvDiscoverPrefs();
    return TvDiscoverPrefs(
      order: prefs.getStringList(StremioKeys.discoverOrder) ?? const [],
      hidden: (prefs.getStringList(StremioKeys.discoverHidden) ?? const []).toSet(),
    );
  }

  Future<void> _save() async {
    final prefs = await ref.read(stremioPreferencesProvider.future);
    await prefs.setStringList(StremioKeys.discoverOrder, state.order);
    await prefs.setStringList(StremioKeys.discoverHidden, state.hidden.toList()..sort());
  }

  void toggle(String id) {
    final hidden = {...state.hidden};
    if (!hidden.remove(id)) hidden.add(id);
    state = TvDiscoverPrefs(order: state.order, hidden: hidden);
    _save();
  }

  void setOrder(List<String> order) {
    state = TvDiscoverPrefs(order: order, hidden: state.hidden);
    _save();
  }

  void resetLayout() {
    state = const TvDiscoverPrefs();
    _save();
  }
}

/// Trakt's "Recommended for you" as catalog items; empty when not logged in.
final stremioRecommendationsProvider = Provider<Future<List<StremioMetaPreview>> Function()>(
  (ref) => () => loadStremioRecommendations(ref),
);

class TvDiscoverState {
  const TvDiscoverState({
    this.catalogRows = const [],
    this.rows = const {},
    this.featured = const Loading(),
    this.recommended = const [],
    this.continueWatching = const [],
    this.started = false,
  });

  final List<TvCatalogRow> catalogRows;
  final Map<String, Loadable<List<StremioMetaPreview>>> rows;
  final Loadable<List<StremioMetaPreview>> featured;
  final List<StremioMetaPreview> recommended;
  final List<MediaHistoryItem> continueWatching;
  final bool started;

  List<String> get genres => TvDiscoverRows.genreOptions(catalogRows);

  TvCatalogRow? row(String id) => catalogRows.where((r) => r.id == id).firstOrNull;

  TvDiscoverState copyWith({
    List<TvCatalogRow>? catalogRows,
    Map<String, Loadable<List<StremioMetaPreview>>>? rows,
    Loadable<List<StremioMetaPreview>>? featured,
    List<StremioMetaPreview>? recommended,
    List<MediaHistoryItem>? continueWatching,
    bool? started,
  }) => TvDiscoverState(
    catalogRows: catalogRows ?? this.catalogRows,
    rows: rows ?? this.rows,
    featured: featured ?? this.featured,
    recommended: recommended ?? this.recommended,
    continueWatching: continueWatching ?? this.continueWatching,
    started: started ?? this.started,
  );
}

abstract final class TvDiscoverText {
  static Map<String, String> get fixedTitles {
    final l10n = currentL10n();
    return {
      TvDiscoverRows.featured: l10n.browseRowFeatured,
      TvDiscoverRows.continueWatching: l10n.browseRowContinueWatching,
      TvDiscoverRows.recommended: l10n.browseRowRecommended,
      TvDiscoverRows.genres: l10n.browseRowGenres,
      'popular_movies': l10n.browseRowPopularMovies,
      'popular_series': l10n.browseRowPopularShows,
      'top_movies': l10n.browseRowTopMovies,
      'top_series': l10n.browseRowTopShows,
      'new_movies': l10n.browseRowNewMovies,
      'new_series': l10n.browseRowNewShows,
    };
  }

  static String typeName(String type) => switch (type) {
    'movie' => currentL10n().browseMovies,
    'series' => currentL10n().browseShows,
    'anime' => currentL10n().browseAnime,
    'tv' || 'channel' => currentL10n().browseTypeTV,
    _ => type.isEmpty ? type : type[0].toUpperCase() + type.substring(1),
  };

  /// A caption like "Anime · 2010 · ★ 8.8".
  static String? caption(StremioMetaPreview item, {bool isAnime = false}) {
    final parts = [
      if (isAnime) currentL10n().browseAnime,
      item.year?.toString() ?? item.releaseInfo,
      if (item.imdbRating != null && item.imdbRating! > 0) '★ ${item.imdbRating!.toStringAsFixed(1)}',
    ].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

final tvDiscoverProvider = NotifierProvider.autoDispose<TvDiscoverNotifier, TvDiscoverState>(TvDiscoverNotifier.new);

class TvDiscoverNotifier extends Notifier<TvDiscoverState> {
  @override
  TvDiscoverState build() => const TvDiscoverState();

  StremioHubNotifier get _hub => ref.read(stremioHubProvider.notifier);

  /// Every row id, in the user's order.
  List<String> available() {
    final prefs = ref.read(tvDiscoverPrefsProvider);
    return TvDiscoverRows.ordered(
      stored: prefs.order,
      available: TvDiscoverRows.available(state.catalogRows, hasGenres: state.genres.isNotEmpty),
    );
  }

  /// The row's title: ours for the fixed rows, else the catalog's name.
  String title(String id) => TvDiscoverText.fixedTitles[id] ?? state.row(id)?.catalog.name ?? id;

  /// "Movies - Cinemeta" for an add-on's own catalog; the year for the new rows.
  String? caption(String id) {
    final row = state.row(id);
    if (row == null) return null;
    if (row.fixed?.thisYear ?? false) return row.extras['genre'];
    if (row.fixed != null) return null;
    return '${TvDiscoverText.typeName(row.catalog.type)} · ${row.addon.name}';
  }

  /// Edit Discover's label: name, type and add-on for catalog rows.
  String editTitle(String id) {
    final row = state.row(id);
    if (row == null || row.fixed != null) return title(id);
    return '${row.catalog.name} · ${TvDiscoverText.typeName(row.catalog.type)} · ${row.addon.name}';
  }

  Future<void> start() async {
    await _hub.start();
    if (!ref.mounted) return;
    final repo = ref.read(mediaRepositoryProvider);
    state = state.copyWith(
      catalogRows: TvDiscoverRows.catalogRows(_hub.refs, year: DateTime.now().year),
      continueWatching: repo.continueWatching(limit: 20, kinds: const {MediaKind.tv, MediaKind.movie}),
    );
    if (state.started) return;
    state = state.copyWith(started: true);
    await reload();
  }

  Future<void> reload() async {
    final rows = TvDiscoverRows.catalogRows(_hub.refs, year: DateTime.now().year);
    state = state.copyWith(catalogRows: rows, rows: {for (final r in rows) r.id: const Loading()});
    _loadFeatured();
    for (final row in rows) {
      loadRow(row.id);
    }
    _loadRecommended();
  }

  void _setRow(String id, Loadable<List<StremioMetaPreview>> value) {
    if (!ref.mounted) return;
    state = state.copyWith(rows: {...state.rows, id: value});
  }

  Future<void> loadRow(String id) async {
    final row = state.row(id);
    if (row == null) return;
    _setRow(id, const Loading());
    try {
      final items = await _hub.catalog(row.addon, row.catalog, extras: row.extraValues);
      _setRow(id, Ready(items));
      await ref.read(animeDetectStoreProvider).detectCards(items);
    } catch (error) {
      _setRow(id, Failed('$error'));
    }
  }

  /// Up to six of Cinemeta's top rated movies with a background, else popular movies.
  Future<void> _loadFeatured() async {
    final source =
        state.catalogRows.where((r) => r.fixed == TvFixedRow.topMovies).firstOrNull ??
        state.catalogRows.where((r) => r.fixed == TvFixedRow.popularMovies).firstOrNull;
    if (source == null) {
      state = state.copyWith(featured: const Ready([]));
      return;
    }
    state = state.copyWith(featured: const Loading());
    try {
      final items = await _hub.catalog(source.addon, source.catalog, extras: source.extraValues);
      if (ref.mounted) state = state.copyWith(featured: Ready([for (final i in items) if (i.background != null) i].take(6).toList()));
    } catch (error) {
      if (ref.mounted) state = state.copyWith(featured: Failed('$error'));
    }
  }

  Future<void> _loadRecommended() async {
    try {
      final items = await ref.read(stremioRecommendationsProvider)();
      if (ref.mounted) state = state.copyWith(recommended: items);
    } catch (_) {}
  }

  /// The show page for a catalog item.
  static MediaTarget target(StremioMetaPreview item) => StremioEntryStore.targetOf(item);

  /// Adds a catalog item to the library without opening it (the hero's +); its page fills the episodes later. An
  /// anime goes straight into the Anime library: the detection first, at most [AnimeOnAddPlan.wait].
  Future<bool> addToLibrary(StremioMetaPreview item) async {
    final repo = ref.read(mediaRepositoryProvider);
    final store = ref.read(animeDetectStoreProvider);
    final kind = StremioAnimeKind.isAnime(id: item.id, genres: item.genres)
        ? MediaKind.anime
        : (item.type == 'movie' ? MediaKind.movie : MediaKind.tv);
    final url = StremioLibrary.entryUrl(item.type, item.id);
    final detectTitle = AnimeDetectStore.titleOf(item);
    AnimeOnAddPlan plan = const SaveAsIs();
    if (detectTitle != null) plan = await store.planForAdding(detectTitle);
    try {
      var saved = StremioEntryStore.storeBare(
        repo,
        kind: kind,
        url: url,
        title: item.name,
        poster: item.poster,
        background: item.background,
        description: item.description,
        year: item.year,
      );
      final id = saved.id;
      if (id == null) return false;
      final imdb = StremioLibrary.imdbIdFromUrl(url);
      if (imdb != null) repo.setExternalIds(id, {'imdb': imdb, 'stremio:${item.type}': item.id});
      if (plan is SaveAsAnime && saved.kind != MediaKind.anime) {
        saved = StremioAnimeLibrary.markAnime(repo, plan.ids, saved, imdbId: imdb);
      }
      repo.setFavorite(id, true);
      if (plan is SaveAndRecheck && detectTitle != null) {
        store.detect(detectTitle).then((detection) {
          final ids = detection.ids;
          if (ids == null) return;
          final current = repo.byId(id);
          if (current == null || current.kind == MediaKind.anime) return;
          StremioAnimeLibrary.markAnime(repo, ids, current, imdbId: imdb);
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// A See-all grid's paging state.
class TvCatalogGridState {
  const TvCatalogGridState({this.items = const [], this.loading = false, this.exhausted = false, this.failed});
  final List<StremioMetaPreview> items;
  final bool loading;
  final bool exhausted;
  final String? failed;
}

final tvCatalogGridProvider = NotifierProvider.autoDispose.family<TvCatalogGridNotifier, TvCatalogGridState, TvCatalogQuery>(
  TvCatalogGridNotifier.new,
);

class TvCatalogGridNotifier extends Notifier<TvCatalogGridState> {
  TvCatalogGridNotifier(this.query);
  final TvCatalogQuery query;

  @override
  TvCatalogGridState build() => const TvCatalogGridState();

  StremioAddonRef? get addon => ref.read(stremioHubProvider).refs.where((a) => a.manifestUrl == query.addonKey).firstOrNull;

  StremioCatalog? get catalog =>
      addon?.manifest.catalogs.where((c) => c.type == query.type && c.id == query.catalogId).firstOrNull;

  Future<void> reload() async {
    state = const TvCatalogGridState();
    await loadMore();
  }

  Future<void> loadMore() async {
    final addon = this.addon;
    final catalog = this.catalog;
    if (state.loading || state.exhausted || addon == null || catalog == null) return;
    state = TvCatalogGridState(items: state.items, loading: true, exhausted: state.exhausted);
    final extras = <StremioExtraValue>[if (query.genre != null) (name: 'genre', value: query.genre!)];
    if (state.items.isNotEmpty) {
      if (!catalog.pagesWithSkip) {
        state = TvCatalogGridState(items: state.items, exhausted: true);
        return;
      }
      extras.add((name: 'skip', value: '${state.items.length}'));
    }
    try {
      final page = await ref.read(stremioHubProvider.notifier).catalog(addon, catalog, extras: extras);
      if (!ref.mounted) return;
      final known = {for (final i in state.items) i.ref};
      final fresh = [for (final i in page) if (!known.contains(i.ref)) i];
      state = TvCatalogGridState(items: [...state.items, ...fresh], exhausted: fresh.isEmpty || !catalog.pagesWithSkip);
    } catch (error) {
      if (ref.mounted) state = TvCatalogGridState(items: state.items, failed: '$error');
    }
  }
}
