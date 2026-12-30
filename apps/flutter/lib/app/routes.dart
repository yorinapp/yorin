/// Route paths, one place, so features link without importing each other.
abstract final class Routes {
  static const library = '/library';
  static const recents = '/recents';
  static const browse = '/browse';
  static const search = '/search';
  static const settings = '/settings';

  /// A source's listing: `/browse/source/<sourceId>`.
  static String source(int sourceId) => '$browse/source/$sourceId';

  /// Manga details: `/browse/source/<sourceId>/manga` with a `SourceManga` as `extra`.
  static String manga(int sourceId) => '${source(sourceId)}/manga';

  /// The reader, full screen above the tabs, with a `ReaderArgs` as `extra`.
  static const reader = '/reader';

  /// The player, full screen above the tabs, with a `PlayerArgs` as `extra`.
  static const player = '/player';
}
