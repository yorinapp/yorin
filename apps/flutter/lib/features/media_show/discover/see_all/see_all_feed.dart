/// What a See all page lists: one feed per kind of row, each holding its filters. A filter choice is another feed, so
/// the grid (phone and TV) is the same for all of them.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/discover/see_all.dart';
import '../../../../data/db/media_records.dart' show MediaKind;
import '../../../../l10n/l10n.dart';
import '../../../media_tracking/media_tracking_providers.dart' show traktClientProvider;
import '../../../media_tracking/tracker_http.dart';
import '../../../media_tracking/trakt_client.dart';
import '../../../stremio/core/stremio_addons.dart';
import '../../../stremio/core/stremio_manifest.dart';
import '../../../stremio/core/stremio_models.dart';
import '../../../stremio/core/tv_discover_rows.dart';
import '../../../stremio/data/stremio_hub.dart';
import '../../../stremio/data/stremio_recommendations.dart';
import '../../catalog/anilist_queries.dart';
import '../../catalog/catalog_models.dart';
import '../../catalog/catalog_providers.dart';
import '../discover_layout.dart';

/// One poster of the grid.
sealed class SeeAllEntry {
  const SeeAllEntry();
  String get key;
}

class SeeAllCatalogEntry extends SeeAllEntry {
  const SeeAllCatalogEntry(this.media);
  final CatalogMedia media;

  @override
  String get key => 'anilist:${media.id}';
}

class SeeAllStremioEntry extends SeeAllEntry {
  const SeeAllStremioEntry(this.item);
  final StremioMetaPreview item;

  @override
  String get key => 'stremio:${item.type}:${item.id}';
}

typedef SeeAllPage = ({List<SeeAllEntry> entries, bool more});

class SeeAllOption {
  const SeeAllOption(this.label, this.selected, this.next);
  final String label;
  final bool selected;
  final SeeAllFeed next;
}

/// One capsule of the filter bar. [label] is what the phone shows, [name] and [value] the TV's "Sort: Trending".
class SeeAllCapsule {
  const SeeAllCapsule({
    required this.name,
    required this.value,
    required this.label,
    required this.options,
    this.filled = false,
    this.tinted = false,
  });
  final String name;
  final String value;
  final String label;

  /// A set year or genre.
  final bool filled;

  /// The sort capsule.
  final bool tinted;
  final List<SeeAllOption> options;
}

sealed class SeeAllFeed {
  const SeeAllFeed(this.title);

  /// The row's title.
  final String title;

  /// Who answers, for the error text and the TV header.
  String get sourceName;

  List<SeeAllCapsule> capsules(L10n l10n) => const [];

  /// Under "No titles match these filters".
  String emptyHint(L10n l10n) => isFiltered ? l10n.mediaSeeAllEmptyMessage : l10n.mediaSeeAllEmptyListMessage;

  /// Whether a Clear button shows (a year or genre is set).
  bool get isFiltered => false;

  /// The same list with no year or genre.
  SeeAllFeed get cleared => this;

  /// Page [page] (from 1), with [loaded] entries already on screen.
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded});

  /// A genre capsule over [options] (label, feed), "Any" first unless [any] is null.
  static SeeAllCapsule genreCapsule(
    L10n l10n,
    String? selected, {
    required SeeAllFeed? any,
    required Iterable<(String, SeeAllFeed)> options,
  }) =>
      SeeAllCapsule(
        name: l10n.mediaFilterGenre,
        value: selected ?? l10n.mediaFilterAny,
        label: selected ?? l10n.mediaFilterGenre,
        filled: selected != null,
        options: [
          if (any != null) SeeAllOption(l10n.mediaFilterAny, selected == null, any),
          for (final (label, next) in options) SeeAllOption(label, selected == label, next),
        ],
      );

  static SeeAllCapsule yearCapsule(
    L10n l10n, {
    required int? year,
    required int? decade,
    required bool decades,
    required SeeAllFeed any,
    required SeeAllFeed Function(int year) ofYear,
    SeeAllFeed Function(int decade)? ofDecade,
  }) {
    final now = DateTime.now().year;
    final set = year != null ? '$year' : (decade != null ? l10n.mediaSeeAllDecade('$decade') : null);
    return SeeAllCapsule(
      name: l10n.mediaFilterYear,
      value: set ?? l10n.mediaFilterAny,
      label: set ?? l10n.mediaFilterYear,
      filled: set != null,
      options: [
        SeeAllOption(l10n.mediaFilterAny, set == null, any),
        if (decades)
          for (final d in SeeAllYears.decades(now)) SeeAllOption(l10n.mediaSeeAllDecade('$d'), decade == d, ofDecade!(d)),
        for (final y in SeeAllYears.years(now)) SeeAllOption('$y', year == y, ofYear(y)),
      ],
    );
  }
}

/// An AniList row: its query, 30 a page.
class AniListFeed extends SeeAllFeed {
  const AniListFeed(super.title, this.query);
  final CatalogQuery query;

  static const perPage = 30;

  @override
  String get sourceName => 'AniList';

  @override
  bool get isFiltered => query.year != null || query.decade != null || query.genre != null;

  @override
  AniListFeed get cleared =>
      _with(query.copyWith(clearYear: true, clearDecade: true, clearGenre: true, clearSeason: true, clearFormat: true));

  AniListFeed _with(CatalogQuery next) => AniListFeed(title, next);

  @override
  List<SeeAllCapsule> capsules(L10n l10n) => [
        SeeAllCapsule(
          name: l10n.mediaSeeAllSort,
          value: query.sort.label(l10n),
          label: query.sort.label(l10n),
          tinted: true,
          options: [
            for (final s in CatalogSort.browsable)
              SeeAllOption(s.label(l10n), query.sort == s, _with(query.copyWith(sort: s))),
          ],
        ),
        SeeAllFeed.yearCapsule(
          l10n,
          year: query.year,
          decade: query.decade,
          decades: true,
          any: _with(query.copyWith(clearYear: true, clearDecade: true)),
          ofYear: (y) => _with(query.copyWith(year: y, clearDecade: true)),
          // A season needs a single year.
          ofDecade: (d) => _with(query.copyWith(decade: d, clearYear: true, clearSeason: true)),
        ),
        SeeAllCapsule(
          name: l10n.mediaFilterSeason,
          value: query.season?.title ?? l10n.mediaFilterAny,
          label: query.season?.title ?? l10n.mediaFilterSeason,
          filled: query.season != null,
          options: [
            SeeAllOption(l10n.mediaFilterAny, query.season == null, _with(query.copyWith(clearSeason: true))),
            for (final s in CatalogSeason.values)
              SeeAllOption(
                s.title,
                query.season == s,
                // A season needs a year: the current one unless one is set.
                _with(query.copyWith(
                    season: s, year: query.year ?? AniListQueries.season(DateTime.now()).$2, clearDecade: true)),
              ),
          ],
        ),
        SeeAllCapsule(
          name: l10n.mediaFilterFormat,
          value: query.format?.title ?? l10n.mediaFilterAny,
          label: query.format?.title ?? l10n.mediaFilterFormat,
          filled: query.format != null,
          options: [
            SeeAllOption(l10n.mediaFilterAny, query.format == null, _with(query.copyWith(clearFormat: true))),
            for (final f in CatalogFormat.values)
              SeeAllOption(f.title, query.format == f, _with(query.copyWith(format: f))),
          ],
        ),
        SeeAllFeed.genreCapsule(
          l10n,
          query.genre,
          any: _with(query.copyWith(clearGenre: true)),
          options: [for (final g in AniListQueries.genres) (g, _with(query.copyWith(genre: g)))],
        ),
      ];

  @override
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded}) async {
    final result = await ref.read(aniListClientProvider).browse(query, page: page, perPage: perPage);
    return (entries: [for (final m in result.items) SeeAllCatalogEntry(m)], more: result.hasNextPage);
  }

  @override
  bool operator ==(Object other) => other is AniListFeed && other.title == title && other.query == query;

  @override
  int get hashCode => Object.hash(title, query);
}

/// "Because you watched": one list, without what is already in the library.
class BecauseFeed extends SeeAllFeed {
  const BecauseFeed(super.title, this.anilistId);
  final int anilistId;

  @override
  String get sourceName => 'AniList';

  @override
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded}) async {
    final adult = ref.read(discoverPrefsProvider).adult;
    final library = ref.read(catalogLibraryProvider).links.inLibrary;
    final list = await ref.read(aniListClientProvider).recommendations(anilistId);
    return (
      entries: <SeeAllEntry>[
        for (final m in list)
          if (library[m.id] == null && (adult || !m.isAdult)) SeeAllCatalogEntry(m),
      ],
      more: false,
    );
  }

  @override
  bool operator ==(Object other) => other is BecauseFeed && other.title == title && other.anilistId == anilistId;

  @override
  int get hashCode => Object.hash(title, anilistId);
}

/// Trakt's "Recommended for you": shows and movies interleaved, up to 100 of each, one page.
class TraktRecommendedFeed extends SeeAllFeed {
  const TraktRecommendedFeed(super.title);

  @override
  String get sourceName => 'Trakt';

  @override
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded}) async {
    final trakt = await ref.read(traktClientProvider.future);
    if (!trakt.isLoggedIn) return (entries: const <SeeAllEntry>[], more: false);
    Object? failure;
    Future<List<StremioMetaPreview>?> half(String kind, MediaKind media) async {
      try {
        final url = seeAllTraktUrl(sort: 'recommendations', kind: kind, page: page)!;
        final items = TraktRequests.parseItems(await trakt.call(TrackerRequest.get(url)), media);
        return [for (final item in items) ?stremioPreviewOf(item)];
      } on Object catch (error) {
        failure = error;
        return null;
      }
    }

    final halves = await Future.wait([half('show', MediaKind.tv), half('movie', MediaKind.movie)]);
    if (halves[0] == null && halves[1] == null) throw failure!;
    return (
      entries: <SeeAllEntry>[
        for (final p in interleaveRecommendations(halves[0] ?? const <StremioMetaPreview>[], halves[1] ?? const []))
          SeeAllStremioEntry(p),
      ],
      more: false,
    );
  }

  @override
  bool operator ==(Object other) => other is TraktRecommendedFeed && other.title == title;

  @override
  int get hashCode => title.hashCode;
}

StremioAddonRef? _addon(Ref ref, String key) =>
    ref.read(stremioHubProvider).refs.where((a) => a.manifestUrl == key).firstOrNull;

/// A Cinemeta row: popular or top rated movies or shows, of a year or a genre.
class CinemetaFeed extends SeeAllFeed {
  const CinemetaFeed(super.title, {required this.addonKey, required this.type, required this.sort, this.year, this.genre});

  final String addonKey;
  final String type;
  final String sort;
  final int? year;
  final SeeAllGenre? genre;

  @override
  String get sourceName => 'Cinemeta';

  @override
  bool get isFiltered => year != null || genre != null;

  @override
  CinemetaFeed get cleared => _with(year: null, genre: null);

  /// [year] and [genre] are taken as given: Cinemeta filters by one of them, not both.
  CinemetaFeed _with({String? sort, required int? year, required SeeAllGenre? genre}) =>
      CinemetaFeed(title, addonKey: addonKey, type: type, sort: sort ?? this.sort, year: year, genre: genre);

  @override
  List<SeeAllCapsule> capsules(L10n l10n) {
    String sortName(String s) => s == 'rating' ? l10n.mediaSortTopRated : l10n.mediaSortPopular;
    const capabilities = SeeAllCapabilities.cinemeta;
    final custom = genre != null && !SeeAllGenre.all.contains(genre) ? genre : null;
    return [
      SeeAllCapsule(
        name: l10n.mediaSeeAllSort,
        value: sortName(sort),
        label: sortName(sort),
        tinted: true,
        options: [
          for (final s in capabilities.sorts)
            // Cinemeta's year catalog has one order, so Top rated drops the year (as on iOS).
            SeeAllOption(sortName(s), sort == s, _with(sort: s, year: s == 'rating' ? null : year, genre: genre)),
        ],
      ),
      SeeAllFeed.yearCapsule(
        l10n,
        year: year,
        decade: null,
        decades: capabilities.decade,
        any: _with(year: null, genre: genre),
        ofYear: (y) => _with(year: y, genre: null),
      ),
      SeeAllFeed.genreCapsule(
        l10n,
        genre?.label,
        any: _with(year: year, genre: null),
        options: [
          for (final g in [...SeeAllGenre.all.where((g) => g.cinemeta != null), ?custom])
            (g.label, _with(year: null, genre: g)),
        ],
      ),
    ];
  }

  @override
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded}) async {
    final addon = _addon(ref, addonKey);
    if (addon == null) return (entries: const <SeeAllEntry>[], more: false);
    final request = seeAllCinemetaRequest(sort: sort, loaded: loaded, year: year, genre: genre);
    final catalog = addon.manifest.catalogs.where((c) => c.type == type && c.id == request.catalogId).firstOrNull ??
        StremioCatalog(type: type, id: request.catalogId, name: title);
    final items = await ref.read(stremioHubProvider.notifier).catalog(addon, catalog, extras: request.extras);
    return (
      entries: <SeeAllEntry>[for (final i in items) SeeAllStremioEntry(i)],
      more: seeAllHasMore(pageSize: SeeAllCapabilities.cinemeta.pageSize, got: items.length, page: page),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CinemetaFeed &&
      other.title == title &&
      other.addonKey == addonKey &&
      other.type == type &&
      other.sort == sort &&
      other.year == year &&
      other.genre == genre;

  @override
  int get hashCode => Object.hash(title, addonKey, type, sort, year, genre);
}

/// Another add-on's catalog: its own genres, and its other type when it has one.
class AddonFeed extends SeeAllFeed {
  const AddonFeed(
    super.title, {
    required this.addon,
    required this.type,
    required this.catalogId,
    this.genre,
  });

  /// The add-on as the row had it; [load] asks the installed one.
  final StremioAddonRef addon;
  final String type;
  final String catalogId;
  final String? genre;

  @override
  String get sourceName => addon.name;

  StremioCatalog? get _catalog =>
      addon.manifest.catalogs.where((c) => c.type == type && c.id == catalogId).firstOrNull;

  @override
  bool get isFiltered => genre != null && !(_catalog?.genreRequired ?? false);

  @override
  String emptyHint(L10n l10n) => isFiltered ? l10n.mediaSeeAllEmptyGenreMessage : l10n.mediaSeeAllEmptyListMessage;

  @override
  AddonFeed get cleared => _with(type: type, genre: (_catalog?.genreRequired ?? false) ? genre : null);

  AddonFeed _with({required String type, required String? genre}) =>
      AddonFeed(title, addon: addon, type: type, catalogId: catalogId, genre: genre);

  @override
  List<SeeAllCapsule> capsules(L10n l10n) {
    final catalog = _catalog;
    if (catalog == null) return const [];
    String typeName(String t) => t == 'movie' ? l10n.browseMovies : l10n.browseShows;
    final sibling = TvDiscoverRows.sibling(addon, catalog);
    final genres = catalog.genreOptions;
    return [
      if (sibling != null)
        SeeAllCapsule(
          name: l10n.mediaSeeAllType,
          value: typeName(type),
          label: typeName(type),
          options: [
            for (final c in [if (type == 'movie') catalog else sibling, if (type == 'movie') sibling else catalog])
              SeeAllOption(
                typeName(c.type),
                c.type == type,
                _with(type: c.type, genre: c.genreOptions.contains(genre) ? genre : null),
              ),
          ],
        ),
      if (genres.isNotEmpty)
        SeeAllFeed.genreCapsule(
          l10n,
          genre,
          any: catalog.genreRequired ? null : _with(type: type, genre: null),
          options: [for (final g in genres) (g, _with(type: type, genre: g))],
        ),
    ];
  }

  @override
  Future<SeeAllPage> load(Ref ref, {required int page, required int loaded}) async {
    final installed = _addon(ref, addon.manifestUrl);
    final catalog = installed?.manifest.catalogs.where((c) => c.type == type && c.id == catalogId).firstOrNull;
    if (installed == null || catalog == null) return (entries: const <SeeAllEntry>[], more: false);
    final items = await ref.read(stremioHubProvider.notifier).catalog(installed, catalog, extras: [
      if (genre != null) (name: 'genre', value: genre!),
      if (loaded > 0) (name: 'skip', value: '$loaded'),
    ]);
    return (
      entries: <SeeAllEntry>[for (final i in items) SeeAllStremioEntry(i)],
      more: catalog.pagesWithSkip && seeAllHasMore(pageSize: 0, got: items.length, page: page),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AddonFeed &&
      other.title == title &&
      other.addon.manifestUrl == addon.manifestUrl &&
      other.type == type &&
      other.catalogId == catalogId &&
      other.genre == genre;

  @override
  int get hashCode => Object.hash(title, addon.manifestUrl, type, catalogId, genre);
}

/// The feed behind a Movies & TV catalog row, or a genre chip over it.
SeeAllFeed stremioRowFeed(TvCatalogRow row, String title, {String? genre}) {
  final fixed = row.fixed;
  if (fixed == null) {
    return AddonFeed(title,
        addon: row.addon, type: row.catalog.type, catalogId: row.catalog.id, genre: genre ?? row.extras['genre']);
  }
  return CinemetaFeed(
    title,
    addonKey: row.addon.manifestUrl,
    type: fixed.type,
    sort: fixed.catalogId == 'imdbRating' ? 'rating' : 'popular',
    year: fixed.thisYear && genre == null ? int.tryParse(row.extras['genre'] ?? '') : null,
    genre: genre == null ? null : SeeAllGenre.fromCinemeta(genre),
  );
}
