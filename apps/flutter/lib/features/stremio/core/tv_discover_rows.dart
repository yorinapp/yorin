/// Builds Movies & TV Discover from the installed add-ons (port of `MediaCore/Stremio/TvDiscoverRows.swift`): hero,
/// Continue watching, Trakt recommendations, Cinemeta's popular / top rated / new-this-year rows, genre capsules,
/// then one row per other add-on catalog that needs no extra. Ids: `featured`, `continue`, `recommended`, the
/// [TvFixedRow] ids, `genres`, `catalog:<manifest id>/<type>/<catalog id>`.
library;

import 'stremio_addons.dart';
import 'stremio_manifest.dart';

/// The Cinemeta-backed rows of Movies & TV Discover.
enum TvFixedRow {
  popularMovies('popular_movies', 'movie', 'top'),
  popularSeries('popular_series', 'series', 'top'),
  topMovies('top_movies', 'movie', 'imdbRating'),
  topSeries('top_series', 'series', 'imdbRating'),
  newMovies('new_movies', 'movie', 'year'),
  newSeries('new_series', 'series', 'year');

  const TvFixedRow(this.id, this.type, this.catalogId);

  /// The row id (stored in the order and hidden sets).
  final String id;
  final String type;

  /// Cinemeta's catalog id.
  final String catalogId;

  /// Asks with `genre=<this year>`.
  bool get thisYear => this == newMovies || this == newSeries;

  /// The fixed row a Cinemeta catalog is shown as, for the add-on page's "Show on Discover" switches.
  static TvFixedRow? forCinemeta(StremioCatalog catalog) {
    for (final row in values) {
      if (row.type == catalog.type && row.catalogId == catalog.id) return row;
    }
    return null;
  }
}

/// A Discover row that shows one add-on catalog.
class TvCatalogRow {
  const TvCatalogRow({required this.id, required this.addon, required this.catalog, this.extras = const {}, this.fixed});
  final String id;
  final StremioAddonRef addon;
  final StremioCatalog catalog;
  final Map<String, String> extras;

  /// Set for the Cinemeta rows (their titles are ours); null for an add-on's own catalog.
  final TvFixedRow? fixed;

  /// [extras] as request extras.
  List<StremioExtraValue> get extraValues {
    final keys = extras.keys.toList()..sort();
    return [for (final k in keys) (name: k, value: extras[k]!)];
  }
}

abstract final class TvDiscoverRows {
  static const featured = 'featured';
  static const continueWatching = 'continue';

  /// Trakt's "Recommended for you"; empty (and so hidden) unless logged in.
  static const recommended = 'recommended';
  static const genres = 'genres';
  static const catalogPrefix = 'catalog:';
  static const cinemetaId = 'com.linvo.cinemeta';

  static String catalogRowId(String manifestId, StremioCatalog catalog) => '$catalogPrefix$manifestId/${catalog.key}';

  /// The row id a catalog of an add-on is shown under: a fixed id for Cinemeta's mapped catalogs, null for Cinemeta's
  /// others, else `catalog:...` when it is discoverable.
  static String? rowId(String manifestId, StremioCatalog catalog) {
    if (manifestId == cinemetaId) return TvFixedRow.forCinemeta(catalog)?.id;
    return catalog.isDiscoverable ? catalogRowId(manifestId, catalog) : null;
  }

  static List<TvCatalogRow> catalogRows(List<StremioAddonRef> addons, {required int year}) {
    final enabled = StremioSelection.ordered([
      for (final a in addons)
        if (a.isUsable && a.manifest.serves('catalog')) a,
    ]);
    final cinemeta = enabled.where((a) => a.manifest.id == cinemetaId).firstOrNull;
    final fixed = <TvCatalogRow>[];
    if (cinemeta != null) {
      for (final row in TvFixedRow.values) {
        final catalog = cinemeta.manifest.catalogs.where((c) => c.type == row.type && c.id == row.catalogId).firstOrNull;
        if (catalog == null) continue;
        final extras = row.thisYear ? {'genre': '$year'} : <String, String>{};
        if (catalog.required(except: extras.keys.toSet()).isNotEmpty) continue;
        fixed.add(TvCatalogRow(id: row.id, addon: cinemeta, catalog: catalog, extras: extras, fixed: row));
      }
    }
    final others = [
      for (final addon in enabled)
        if (addon != cinemeta)
          for (final catalog in StremioSelection.discoverCatalogs(addon))
            TvCatalogRow(id: catalogRowId(addon.manifest.id, catalog), addon: addon, catalog: catalog),
    ];
    return [...fixed, ...others];
  }

  /// The catalog Search's "Popular movies" / "Popular TV shows" row shows for [type] (`movie`, `series`): Cinemeta's
  /// popular one, else the first enabled add-on's plain catalog of that type.
  static TvCatalogRow? popular(List<StremioAddonRef> addons, {required String type, required int year}) {
    final rows = catalogRows(addons, year: year);
    final fixed = type == 'movie' ? TvFixedRow.popularMovies : TvFixedRow.popularSeries;
    return rows.where((r) => r.fixed == fixed).firstOrNull ??
        rows.where((r) => r.fixed == null && r.catalog.type == type).firstOrNull;
  }

  /// Every row id, in the default order.
  static List<String> available(List<TvCatalogRow> rows, {required bool hasGenres}) => [
    featured,
    continueWatching,
    recommended,
    for (final r in rows)
      if (r.fixed != null) r.id,
    if (hasGenres) genres,
    for (final r in rows)
      if (r.fixed == null) r.id,
  ];

  /// Stored order first, then rows the user never placed, each after its default-order neighbour; gone rows drop out.
  static List<String> ordered({required List<String> stored, required List<String> available}) {
    final availableSet = available.toSet();
    final seen = <String>{};
    final known = [
      for (final id in stored)
        if (availableSet.contains(id) && seen.add(id)) id,
    ];
    for (final (index, id) in available.indexed) {
      if (known.contains(id)) continue;
      String? before;
      for (final candidate in available.sublist(0, index).reversed) {
        if (known.contains(candidate)) {
          before = candidate;
          break;
        }
      }
      if (before != null) {
        known.insert(known.indexOf(before) + 1, id);
      } else {
        known.insert(0, id);
      }
    }
    return known;
  }

  static List<String> visible({
    required List<String> stored,
    required Set<String> hidden,
    required List<String> available,
  }) => [
    for (final id in ordered(stored: stored, available: available))
      if (!hidden.contains(id)) id,
  ];

  /// The genre capsules: Cinemeta's popular movies genres, else the first catalog that has some.
  static List<String> genreOptions(List<TvCatalogRow> rows) {
    final row =
        rows.where((r) => r.fixed == TvFixedRow.popularMovies).firstOrNull ??
        rows.where((r) => r.catalog.genreOptions.isNotEmpty).firstOrNull;
    return row?.catalog.genreOptions ?? const [];
  }

  /// The same catalog of the other type (Popular movies / Popular shows), for the grid's type switch.
  static StremioCatalog? sibling(StremioAddonRef addon, StremioCatalog catalog) {
    for (final c in addon.manifest.catalogs) {
      if (c.id == catalog.id && c.type != catalog.type && (c.type == 'movie' || c.type == 'series')) return c;
    }
    return null;
  }
}
