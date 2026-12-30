/// J2K's tap zones, as iOS ports them (`App/Reader/ReaderNavigation.swift`). Regions are fractions of the screen;
/// anywhere not covered opens the menu.
library;

import '../../l10n/l10n.dart';
import 'reading_mode.dart';

enum TapRegion { next, previous, left, right, menu }

/// A rectangle in 0…1 screen fractions.
class ZoneRect {
  const ZoneRect(this.x, this.y, this.width, this.height);
  final double x, y, width, height;

  /// Half-open, like CGRect.contains.
  bool contains(double px, double py) => px >= x && px < x + width && py >= y && py < y + height;
}

enum TapNavigation {
  lShaped,
  kindlish,
  edge,
  rightAndLeft,
  disabled;

  /// J2K's default per viewer: right-and-left for horizontal pagers, L shaped otherwise.
  static TapNavigation defaultFor(ReadingMode mode) =>
      mode == ReadingMode.leftToRight || mode == ReadingMode.rightToLeft ? rightAndLeft : lShaped;

  /// The setting's choice for [mode]: J2K's navigation mode code (`reader_navigation_mode_pager` and `_webtoon`;
  /// 0 default, 1 L shaped, 2 kindlish, 3 edge, 4 right and left, 5 disabled).
  static TapNavigation fromCode(int code, ReadingMode mode) => switch (code) {
        1 => lShaped,
        2 => kindlish,
        3 => edge,
        4 => rightAndLeft,
        5 => disabled,
        _ => defaultFor(mode),
      };

  /// The titles of the codes, in code order.
  static List<String> codeTitles(L10n l10n) => [
        l10n.readerTapZonesDefault,
        l10n.readerTapZonesLShaped,
        l10n.readerTapZonesKindle,
        l10n.readerTapZonesEdge,
        l10n.readerTapZonesRightAndLeft,
        l10n.readerTapZonesDisabled,
      ];

  List<(ZoneRect, TapRegion)> get regions => switch (this) {
        lShaped => const [
            (ZoneRect(0, 0.33, 0.33, 0.33), TapRegion.previous),
            (ZoneRect(0, 0, 1, 0.33), TapRegion.previous),
            (ZoneRect(0.66, 0.33, 0.34, 0.33), TapRegion.next),
            (ZoneRect(0, 0.66, 1, 0.34), TapRegion.next),
          ],
        kindlish => const [
            (ZoneRect(0.33, 0.33, 0.67, 0.67), TapRegion.next),
            (ZoneRect(0, 0.33, 0.33, 0.67), TapRegion.previous),
          ],
        edge => const [
            (ZoneRect(0, 0, 0.33, 1), TapRegion.next),
            (ZoneRect(0.33, 0.66, 0.33, 0.34), TapRegion.previous),
            (ZoneRect(0.66, 0, 0.34, 1), TapRegion.next),
          ],
        rightAndLeft => const [
            (ZoneRect(0, 0, 0.33, 1), TapRegion.left),
            (ZoneRect(0.66, 0, 0.34, 1), TapRegion.right),
          ],
        disabled => const [],
      };

  /// What a tap at [x], [y] (0…1 in both axes) does. [invert] is J2K's `TappingInvertMode` name, which mirrors
  /// the tap point (iOS `region(at:inversion:)`): `HORIZONTAL` flips x, `VERTICAL` flips y, `BOTH` flips both.
  TapRegion regionAt(double x, double y, {String invert = 'NONE'}) {
    if (flipsX(invert)) x = 1 - x;
    if (flipsY(invert)) y = 1 - y;
    for (final (rect, region) in regions) {
      if (rect.contains(x, y)) return region;
    }
    return TapRegion.menu;
  }

  static bool flipsX(String invert) => invert == 'HORIZONTAL' || invert == 'BOTH';
  static bool flipsY(String invert) => invert == 'VERTICAL' || invert == 'BOTH';

  /// The zones as drawn on screen with [invert] applied, each with whether it goes forward (+1) or back (-1) in
  /// [mode] (iOS `overlayRegions`).
  List<(ZoneRect, int)> overlayRegions(ReadingMode mode, {String invert = 'NONE'}) => [
        for (final (rect, region) in regions)
          (
            ZoneRect(
              flipsX(invert) ? 1 - (rect.x + rect.width) : rect.x,
              flipsY(invert) ? 1 - (rect.y + rect.height) : rect.y,
              rect.width,
              rect.height,
            ),
            step(region, mode),
          ),
      ];

  /// Forward (+1), back (-1) or the menu (0). Left and right are physical: in right-to-left, left is the next page.
  static int step(TapRegion region, ReadingMode mode) => switch (region) {
        TapRegion.next => 1,
        TapRegion.previous => -1,
        TapRegion.left => mode == ReadingMode.rightToLeft ? 1 : -1,
        TapRegion.right => mode == ReadingMode.rightToLeft ? -1 : 1,
        TapRegion.menu => 0,
      };
}
