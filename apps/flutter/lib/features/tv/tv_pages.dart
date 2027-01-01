/// The TV pages of Home, Anime, Movies & TV and Manga (Android `TvPages.kt`, iOS `TVHomeView`, `TVAnimeView`,
/// `TVMoviesView`, `TVLibraryView`): a hero and rows for the remote, built from the library and the discover models.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../browse/sources_screen.dart';
import '../../domain/library_pins.dart';
import '../media_library/media_library_state.dart' show mediaCategoriesShownIn;
import '../media_show/catalog/catalog_models.dart' show CatalogMedia, LoadFailed, LoadPending, LoadReady, Loadable;
import '../../l10n/l10n.dart';
import '../media_show/discover/catalog_actions.dart';
import '../media_show/discover/discover_layout.dart';
import '../media_show/discover/discover_model.dart';
import '../media_show/discover/see_all/see_all_feed.dart';
import '../stremio/core/stremio_models.dart';
import '../stremio/core/tv_discover_rows.dart';
import '../stremio/ui/tv_discover_model.dart' as stremio;
import 'tv_items.dart';
import 'tv_models.dart';
import 'tv_see_all_page.dart';
import 'tv_rules.dart';
import 'tv_state.dart';
import 'tv_widgets.dart';

TvRowData _libraryRow(String key, String title, Iterable<LibraryMedia> entries, TvItems items) =>
    TvRowData(key: key, title: title, items: [for (final e in entries) items.library(e)]);

/// An AniList row: placeholders while it loads, left out when it fails.
TvRowData? _catalogRow(DiscoverRow row, String title, Loadable<List<CatalogMedia>>? state, TvItems items) => switch (state) {
      null || LoadPending() => TvRowData(key: row.rawValue, title: title, items: const [], loading: true),
      LoadReady(:final value) => TvRowData(
          key: row.rawValue,
          title: title,
          items: [for (final m in value) items.catalog(m)],
          onSeeAll: () => openTvSeeAll(
              items.context, AniListFeed(title, items.ref.read(discoverModelProvider.notifier).query(row))),
        ),
      LoadFailed() => null,
    };

/// An add-on catalog row.
TvRowData? _stremioRow(
  String key,
  String title,
  stremio.Loadable<List<StremioMetaPreview>>? state,
  TvItems items,
  TvCatalogRow? row,
) =>
    switch (state) {
      null || stremio.Loading() => TvRowData(key: key, title: title, items: const [], loading: true),
      stremio.Ready(:final value) => TvRowData(
          key: key,
          title: title,
          items: [for (final m in value) items.stremio(m)],
          onSeeAll: row == null ? null : () => openTvSeeAll(items.context, stremioRowFeed(row, title)),
        ),
      stremio.Failed() => null,
    };

TvRowData _recommendedRow(List<StremioMetaPreview> recommended, TvItems items) {
  final title = items.context.l10n.tvRecommendedForYou;
  return TvRowData(
    key: 'recommended',
    title: title,
    items: [for (final m in recommended) items.stremio(m)],
    onSeeAll: () => openTvSeeAll(items.context, TraktRecommendedFeed(title)),
  );
}

TvRowData _continueRow(Iterable<MediaHistoryItem> history, TvItems items) => TvRowData(
      key: 'continue',
      title: items.context.l10n.tvContinueWatching,
      items: [for (final h in history) items.continuing(h)],
      wide: true,
    );

const _fixedRows = {
  TvDiscoverRows.featured,
  TvDiscoverRows.continueWatching,
  TvDiscoverRows.genres,
  TvDiscoverRows.recommended,
};

/// Home: what you are watching, your titles, then what is trending, mixing the modes that are on.
class TvHomePage extends ConsumerStatefulWidget {
  const TvHomePage({super.key});

  @override
  ConsumerState<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends ConsumerState<TvHomePage> {
  @override
  void initState() {
    super.initState();
    if (ref.read(tvMoviesOnProvider)) Future.microtask(() => ref.read(stremio.tvDiscoverProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final items = TvItems(context, ref);
    final animeOn = ref.watch(tvAnimeOnProvider);
    final moviesOn = ref.watch(tvMoviesOnProvider);
    final library = ref.watch(mediaLibraryProvider).value ?? const <LibraryMedia>[];
    final history = ref.watch(recentMediaHistoryProvider).value ?? const <MediaHistoryItem>[];
    final hides = ref.watch(tvContinueHiddenProvider);
    final movies = moviesOn ? ref.watch(stremio.tvDiscoverProvider) : null;
    final anime = animeOn ? ref.watch(discoverModelProvider) : null;
    final continuing = TvRules.continuing(
      history,
      hides: hides,
      excluded: {if (!animeOn) MediaKind.anime, if (!moviesOn) ...{MediaKind.tv, MediaKind.movie}},
    );
    final animeFeatured = anime?.featured.value ?? const <CatalogMedia>[];
    final moviesFeatured = switch (movies?.featured) {
      stremio.Ready(:final value) => value,
      _ => const <StremioMetaPreview>[],
    };
    final hero = [
      for (final h in continuing.where((h) => h.media.backgroundUrl != null).take(2))
        items.library(_asLibrary(h, library), eyebrow: context.l10n.tvContinueWatching),
      ...TvRules.interleave(
        [for (final m in moviesFeatured.take(3)) items.stremio(m, eyebrow: context.l10n.tvFeatured)],
        [for (final m in animeFeatured.take(3)) items.catalog(m, eyebrow: context.l10n.tvTrendingNow)],
      ),
    ];
    final animeLibrary = TvRules.ofKinds(library, const {MediaKind.anime});
    final showsLibrary = TvRules.ofKinds(library, const {MediaKind.tv, MediaKind.movie});
    final rows = TvRules.visibleRows([
      _continueRow(continuing, items),
      if (animeOn) _libraryRow('anime', context.l10n.tvYourAnime, TvRules.recent(animeLibrary), items),
      if (moviesOn) _libraryRow('shows', context.l10n.tvYourShows, TvRules.recent(showsLibrary), items),
      if (anime != null) _catalogRow(DiscoverRow.trending, context.l10n.tvTrendingNow, anime.rows[DiscoverRow.trending], items),
      if (movies != null) ...[
        _stremioRow('popular_movies', context.l10n.tvPopularMovies, movies.rows['popular_movies'], items, movies.row('popular_movies')),
        _stremioRow('popular_series', context.l10n.tvPopularShows, movies.rows['popular_series'], items, movies.row('popular_series')),
        _recommendedRow(movies.recommended, items),
      ],
      if (anime != null) _catalogRow(DiscoverRow.season, context.l10n.tvThisSeason, anime.rows[DiscoverRow.season], items),
      if (movies != null) _stremioRow('top_movies', context.l10n.tvTopRatedMovies, movies.rows['top_movies'], items, movies.row('top_movies')),
    ]);
    return TvBrowse(
      hero: hero,
      rows: rows,
      empty: TvEmpty(message: context.l10n.tvHomeEmpty),
    );
  }

  /// The library entry of a history item (its counts), for the hero's Play and page.
  LibraryMedia _asLibrary(MediaHistoryItem item, List<LibraryMedia> library) =>
      library.where((l) => l.media.id == item.media.id).firstOrNull ??
      LibraryMedia(
        media: item.media,
        unseen: 0,
        seen: 0,
        totalEpisodes: 1,
        lastSeen: item.history.lastSeen,
        latestFetch: 0,
        categoryIds: const [],
        newEpisodes: 0,
      );
}

/// Anime: Continue watching, the library by category, then AniList's rows.
class TvAnimePage extends ConsumerWidget {
  const TvAnimePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = TvItems(context, ref);
    final library = TvRules.ofKinds(ref.watch(mediaLibraryProvider).value ?? const [], const {MediaKind.anime});
    final categories = mediaCategoriesShownIn(ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[], MediaCategorySection.anime);
    final history = ref.watch(recentMediaHistoryProvider).value ?? const <MediaHistoryItem>[];
    final hides = ref.watch(tvContinueHiddenProvider);
    final anime = ref.watch(discoverModelProvider);
    final rows = TvRules.visibleRows([
      _continueRow(TvRules.continuing(history, kinds: const {MediaKind.anime}, hides: hides), items),
      for (final row in TvRules.categoryRows(library, categories, defaultName: context.l10n.tvLibraryRow))
        _libraryRow(row.key, row.name, row.entries, items),
      for (final row in DiscoverRow.catalogRows) _catalogRow(row, row.title, anime.rows[row], items),
    ]);
    return TvBrowse(
      hero: [for (final m in (anime.featured.value ?? const <CatalogMedia>[]).take(6)) items.catalog(m, eyebrow: context.l10n.tvTrendingNow)],
      rows: rows,
      empty: TvEmpty(message: context.l10n.tvNothingHereYet),
    );
  }
}

/// Movies & TV: Continue watching, the library by category, recommendations, then the add-ons' rows in the user's
/// Discover order.
class TvMoviesPage extends ConsumerStatefulWidget {
  const TvMoviesPage({super.key});

  @override
  ConsumerState<TvMoviesPage> createState() => _TvMoviesPageState();
}

class _TvMoviesPageState extends ConsumerState<TvMoviesPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(stremio.tvDiscoverProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final items = TvItems(context, ref);
    final model = ref.watch(stremio.tvDiscoverProvider);
    final notifier = ref.read(stremio.tvDiscoverProvider.notifier);
    final prefs = ref.watch(stremio.tvDiscoverPrefsProvider);
    final kinds = const {MediaKind.tv, MediaKind.movie};
    final library = TvRules.ofKinds(ref.watch(mediaLibraryProvider).value ?? const [], kinds);
    final categories = mediaCategoriesShownIn(ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[], MediaCategorySection.movies);
    final history = ref.watch(recentMediaHistoryProvider).value ?? const <MediaHistoryItem>[];
    final hides = ref.watch(tvContinueHiddenProvider);
    final featured = switch (model.featured) {
      stremio.Ready(:final value) => value,
      _ => const <StremioMetaPreview>[],
    };
    final rows = TvRules.visibleRows([
      _continueRow(TvRules.continuing(history, kinds: kinds, hides: hides), items),
      for (final row in TvRules.categoryRows(library, categories, defaultName: context.l10n.tvLibraryRow))
        _libraryRow(row.key, row.name, row.entries, items),
      _recommendedRow(model.recommended, items),
      for (final id in notifier.available())
        if (!_fixedRows.contains(id) && !prefs.hidden.contains(id)) _stremioRow(id, notifier.title(id), model.rows[id], items, model.row(id)),
    ]);
    return TvBrowse(
      hero: [for (final m in featured) items.stremio(m, eyebrow: context.l10n.tvFeatured)],
      rows: rows,
      empty: TvEmpty(message: context.l10n.tvMoviesEmpty),
    );
  }
}

/// The phone's manga Browse on TV (Android `TvMangaBrowseScreen`): the sources to browse, extensions to install,
/// migration. A provider so a test can swap the screen.
final tvMangaBrowseBuilderProvider = Provider<WidgetBuilder>((ref) => (context) => const SourcesScreen());

/// Manga: the library as a poster grid; titles open the manga page and its reader.
class TvMangaPage extends ConsumerWidget {
  const TvMangaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = TvLayout.of(context);
    final items = TvItems(context, ref);
    final library = ref.watch(libraryProvider);
    final manga = [...library.value ?? const []]..sort((a, b) => a.manga.title.toLowerCase().compareTo(b.manga.title.toLowerCase()));
    final browse = TvButton(
      label: context.l10n.tvBrowseSources,
      icon: CupertinoIcons.compass,
      // Pushed, as on Android: Back returns to this page with the button focused.
      onSelect: () => Navigator.of(context, rootNavigator: true)
          .push(YorinPageRoute<void>(builder: ref.read(tvMangaBrowseBuilderProvider))),
    );
    if (!library.hasValue) return const SizedBox.shrink();
    if (manga.isEmpty) {
      return TvEmpty(message: context.l10n.tvNothingHereYet, action: browse);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), layout.px(TvMetrics.safeVertical), 0, 0),
          child: Row(
            spacing: layout.px(32),
            children: [
              Text(
                context.l10n.tvYourManga,
                style: TextStyle(fontSize: layout.px(TvRailMetrics.headline), fontWeight: FontWeight.w600, color: TvMetrics.text),
              ),
              browse,
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              // A cell is a poster and its title line.
              final spacing = layout.px(TvRailMetrics.cardGap);
              final cell = (box.maxWidth - layout.px(TvSizes.rowPad) - layout.px(TvMetrics.safeHorizontal) - spacing * (TvMetrics.gridColumns - 1)) /
                  TvMetrics.gridColumns;
              final height = TvCard.height(layout, cell, false);
              return TvGrid(
                itemCount: manga.length,
                childAspectRatio: cell / height,
                padding: EdgeInsets.fromLTRB(
                  layout.px(TvSizes.rowPad),
                  layout.px(32),
                  layout.px(TvMetrics.safeHorizontal),
                  layout.px(TvMetrics.safeVertical),
                ),
                itemBuilder: (context, index) => TvCard(item: items.manga(manga[index]), width: cell),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Wraps a page with what titles need to open: the catalog opener ("Finding it on your sources...").
class TvCatalogHost extends StatelessWidget {
  const TvCatalogHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => CatalogOpener(child: child);
}
