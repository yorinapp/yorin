/// Route paths of the media screens, one place (the screens link through these, not through each other).
library;

abstract final class MediaShowPaths {
  /// A title page: `MediaTarget` as `extra`.
  static const detail = '/media/detail';

  /// The AniList info page of a catalog title: `CatalogMedia` as `extra`.
  static const catalogInfo = '/media/catalog';

  /// A See-all grid: `DiscoverGridArgs` as `extra`.
  static const grid = '/media/grid';

  /// The airing schedule.
  static const schedule = '/media/schedule';
}
