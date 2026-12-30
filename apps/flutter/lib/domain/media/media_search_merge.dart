/// The pure parts of Search's media rows (port of the merging in `UnifiedSearchView.swift`): which section an
/// add-on catalog result lands in, how anime found by the detector moves out of Movies and TV shows, and how the
/// Anime row orders AniList's catalog before the anime sources. No I/O.
library;

/// One add-on catalog result, as far as merging cares.
class CatalogResult<S, T> {
  const CatalogResult({required this.section, required this.item, required this.id, required this.isAnime});

  /// The section of the catalog's type (`SearchSection.forCatalogType`).
  final S section;
  final T item;

  /// The title's id (an IMDb id), for the anime check and de-duplication.
  final String id;

  /// Known to be anime (the detector's cache).
  final bool isAnime;
}

abstract final class MediaSearchMerge {
  /// Splits catalog results by section ([anime] is the Anime section). A movie or show known to be anime goes under Anime; a title that two
  /// catalogs both return stays once (the first), as Stremio shows it.
  static Map<S, List<T>> split<S, T>(Iterable<CatalogResult<S, T>> results, {required S anime}) {
    final out = <S, List<T>>{};
    final seen = <S, Set<String>>{};
    for (final r in results) {
      final target = r.section != anime && r.isAnime ? anime : r.section;
      if (!(seen[target] ??= {}).add(r.id)) continue;
      (out[target] ??= []).add(r.item);
    }
    return out;
  }

  /// The Anime row: AniList's catalog first, then add-on anime, then the anime sources (each in its own order).
  static List<T> animeRow<T>({
    required List<T> catalog,
    required List<T> addons,
    required List<T> sources,
  }) => [...catalog, ...addons, ...sources];

  /// The first [limit] items of a source's results, so one chatty source does not fill the row.
  static List<T> capPerSource<T>(Iterable<List<T>> perSource, {int limit = 12}) => [
    for (final items in perSource) ...items.take(limit),
  ];

  /// "2023 · on AllAnime": a source result's caption.
  static String? sourceCaption({String? type, String? year, required String sourceName}) =>
      [?type, ?year, 'on $sourceName'].join(' · ');

  /// "Anime · 2021 · ★ 8.1": a catalog card's caption; `rating` out of 10, null or 0 leaves it out.
  static String? catalogCaption({required bool anime, bool labelAnime = true, int? year, double? rating}) {
    final facts = [
      if (anime && labelAnime) 'Anime',
      ?year?.toString(),
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
    ];
    return facts.isEmpty ? null : facts.join(' · ');
  }
}
