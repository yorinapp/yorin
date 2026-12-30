/// Tall pages of the long strip are cut into slices so no texture is taller than the GPU allows (iOS
/// `StripSlicing`, here in logical pixels along the strip). A slice is a band of the page, measured from its top.
library;

import 'dart:math' as math;

/// A band of a page: [top] to [bottom] in the page's own logical height.
class Band {
  const Band(this.top, this.bottom);
  final double top;
  final double bottom;
  double get height => bottom - top;

  @override
  bool operator ==(Object other) => other is Band && other.top == top && other.bottom == bottom;
  @override
  int get hashCode => Object.hash(top, bottom);
  @override
  String toString() => 'Band($top, $bottom)';
}

abstract final class StripSlicing {
  /// A page is sliced once it is taller than this many viewports.
  static const threshold = 3.5;

  /// Each slice is about this many viewports high.
  static const sliceScreens = 1.0;

  /// The largest decoded height (device pixels) a single piece may have, whatever the viewport: below Skia's and
  /// Impeller's 8192 limit on low-end GPUs, with some headroom.
  static const maxPieceDevicePixels = 4096;

  /// The bands one page of [pageHeight] is shown in, for a viewport [viewport] high: one band unless the page is
  /// taller than [threshold] viewports, else slices of about [sliceScreens] viewports, whole pixel boundaries.
  static List<Band> slices({required double pageHeight, required double viewport, double devicePixelRatio = 1}) {
    final height = math.max(pageHeight, 0.0);
    if (viewport <= 0) return [Band(0, height)];
    final byViewport = height > viewport * threshold ? (height / (viewport * sliceScreens)).ceil() : 1;
    final byTexture = (height * devicePixelRatio / maxPieceDevicePixels).ceil();
    final count = math.max(math.max(byViewport, byTexture), 1);
    if (count == 1) return [Band(0, height)];
    final bounds = [for (var i = 0; i <= count; i++) (height * i / count).roundToDouble()];
    bounds[count] = height;
    return [for (var i = 0; i < count; i++) Band(bounds[i], bounds[i + 1])];
  }

  /// The pixel rows [start, end) of an image [pixelHeight] rows tall that show [band] of a page [pageHeight] high.
  static (int, int) pixelRows({required Band band, required double pageHeight, required int pixelHeight}) {
    if (pageHeight <= 0 || pixelHeight <= 0) return (0, 0);
    int row(double y) => (y / pageHeight * pixelHeight).round().clamp(0, pixelHeight);
    final top = row(band.top);
    return (top, math.max(top, row(band.bottom)));
  }
}
