import 'dart:math' as math;

/// The reader's "Page width" on wide screens (a tablet, or landscape): the share of the screen width the long strip
/// or each paged page or spread takes, centred. Pure logic; the key is `reader_page_width` (percent, synced).
abstract final class PageWidth {
  /// Full, then 90 to 50 percent.
  static const choices = [100, 90, 80, 70, 60, 50];
  static const full = 100;

  /// The choice nearest to [percent] (ties go to the wider one).
  static int nearest(int percent) {
    var best = choices.first;
    for (final choice in choices) {
      if ((choice - percent).abs() < (best - percent).abs()) best = choice;
    }
    return best;
  }

  /// The old wide side padding (p percent per side, -1 for "same as phone") as a page width: 100 - 2p rounded to
  /// the nearest choice, and Full for "same as phone".
  static int fromWidePadding(int padding) => padding < 0 ? full : nearest(full - 2 * padding);

  /// The stored value: this setting when it was ever set, else the migrated old wide padding (null when never set).
  static int resolve({required int? stored, required int? legacyWidePadding}) {
    if (stored != null) return nearest(stored);
    if (legacyWidePadding != null) return fromWidePadding(legacyWidePadding);
    return full;
  }

  /// Whether the screen is wide: a tablet in either orientation, or wider than tall (iOS `StripWidth.isWide`).
  static bool isWide({required double width, required double height, required bool pad}) => pad || width > height;

  /// The width share in effect: the setting on wide screens, Full otherwise (0.5 to 1.0).
  static double factor({required int percent, required double width, required double height, required bool pad}) =>
      isWide(width: width, height: height, pad: pad) ? nearest(percent) / 100 : 1;

  /// The centred box's width inside [total].
  static double boxWidth({required int percent, required double total, required double height, required bool pad}) =>
      total * factor(percent: percent, width: total, height: height, pad: pad);

  /// The long strip's side padding as a percent of the width on each side: the centred box on wide screens, the
  /// phone setting otherwise.
  static double stripSidePadding({
    required int percent,
    required int phonePadding,
    required double width,
    required double height,
    required bool pad,
  }) =>
      isWide(width: width, height: height, pad: pad)
          ? (100 - nearest(percent)) / 2
          : math.max(0, phonePadding).toDouble();
}
