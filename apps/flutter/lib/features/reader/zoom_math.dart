/// Page sizing and zoom (iOS `ZoomMath` and `BorderCrop`): pure geometry, no widgets.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'reader_settings.dart';

abstract final class ZoomMath {
  static const pageMaxScale = 5.0;
  static const stripMaxScale = 3.0;
  static const doubleTapScale = 2.0;

  /// The size a page of [pixels] takes at scale 1 in a [viewport] (device pixels per logical pixel [displayScale]).
  static Size baseSize({
    required Size pixels,
    required Size viewport,
    required PageScaleType scaleType,
    required double displayScale,
  }) {
    if (pixels.width <= 0 || pixels.height <= 0 || viewport.width <= 0 || viewport.height <= 0) return viewport;
    final width = viewport.width / pixels.width;
    final height = viewport.height / pixels.height;
    final double factor;
    switch (scaleType) {
      case PageScaleType.fitScreen:
        factor = math.min(width, height);
      case PageScaleType.stretch:
        return viewport;
      case PageScaleType.fitWidth:
        factor = width;
      case PageScaleType.fitHeight:
        factor = height;
      case PageScaleType.original:
        factor = 1 / math.max(displayScale, 1);
      // J2K's smart fit: portrait pages fit the width, spreads fit the height.
      case PageScaleType.smartFit:
        factor = pixels.height > pixels.width ? width : height;
    }
    return Size(pixels.width * factor, pixels.height * factor);
  }

  /// Pages side by side at a common height, as one picture.
  static Size spreadSize(List<Size> pages) {
    final height = pages.fold<double>(0, (m, p) => math.max(m, p.height));
    if (height <= 0) return Size.zero;
    final width = pages.fold<double>(0, (sum, p) => sum + (p.height > 0 ? p.width * height / p.height : 0));
    return Size(width, height);
  }

  /// Where a page larger than the viewport opens: the scroll offset into [content] (negative = centred).
  static Offset startOffset({required Size content, required Size viewport, required ZoomStart start}) {
    final insetX = math.max(0.0, (viewport.width - content.width) / 2);
    final insetY = math.max(0.0, (viewport.height - content.height) / 2);
    final spare = content.width - viewport.width;
    final double x;
    if (spare <= 0) {
      x = -insetX;
    } else {
      x = switch (start) {
        ZoomStart.left || ZoomStart.automatic => 0,
        ZoomStart.right => spare,
        ZoomStart.center => spare / 2,
      };
    }
    return Offset(x, content.height <= viewport.height ? -insetY : 0);
  }

  /// The visible rectangle (in content coordinates) when zoomed to [scale] around [point].
  static Rect zoomRect({required Offset point, required Size viewport, required double scale}) {
    final width = viewport.width / scale;
    final height = viewport.height / scale;
    return Rect.fromLTWH(point.dx - width / 2, point.dy - height / 2, width, height);
  }

  /// A page of pan: one viewport forward or back, clamped to [min], [max].
  static double panOffset({required double current, required double viewport, required double min, required double max, required bool forward}) =>
      (current + (forward ? viewport : -viewport)).clamp(min, math.max(min, max));

  /// Hands a long strip drag that runs past the strip's start or end to the zoom frame, so the part of the zoomed
  /// screen beyond the edge can be reached (iOS `ZoomMath.handoff`). [inner] is the strip's offset and its range, in
  /// strip points; [outer] the zoom frame's offset and its maximum, in screen points.
  static ({double inner, double outer}) handoff({
    required double inner,
    required double innerMin,
    required double innerMax,
    required double outer,
    required double outerMax,
    required double scale,
  }) {
    final upper = math.max(innerMin, innerMax);
    if (inner < innerMin && outer > 0) {
      final move = math.min(outer, (innerMin - inner) * scale);
      return (inner: inner + move / scale, outer: outer - move);
    }
    if (inner > upper && outer < outerMax) {
      final move = math.min(outerMax - outer, (inner - upper) * scale);
      return (inner: inner - move / scale, outer: outer + move);
    }
    return (inner: inner, outer: outer);
  }

  /// The part of a one-finger pan of [delta] that a zoomed or oversized page could not take because it moved only
  /// [moved] (it reached its edge): that part goes to the pager, as UIKit's nested scroll views hand it on. 0 when
  /// the page took the whole drag.
  static double pagerHandoff({required double delta, required double moved}) {
    final rest = delta - moved;
    if (rest.abs() <= 0.5 || delta == 0 || rest.sign != delta.sign) return 0;
    return rest;
  }
}

/// Crop borders: finds the blank margin around a page from a small grayscale copy (iOS `BorderCrop`).
abstract final class BorderCrop {
  static const tolerance = 24;
  static const lightThreshold = 200;
  static const darkThreshold = 55;
  static const minimumKept = 0.3;

  /// The content rectangle in [gray]'s pixels (a [width] x [height] grayscale image), or null when nothing would be
  /// cropped or too much would be.
  static Rect? contentRect(Uint8List gray, int width, int height) {
    if (width <= 2 || height <= 2 || gray.length < width * height) return null;

    bool blank(int count, int Function(int) pixel) {
      final reference = pixel(0);
      if (reference < lightThreshold && reference > darkThreshold) return false;
      // A few specks (scan dust, JPEG noise) do not make a line content.
      final allowed = math.max(1, count ~/ 200);
      var outliers = 0;
      for (var i = 0; i < count; i++) {
        if ((pixel(i) - reference).abs() > tolerance && ++outliers > allowed) return false;
      }
      return true;
    }

    bool row(int y) => blank(width, (x) => gray[y * width + x]);
    bool column(int x) => blank(height, (y) => gray[y * width + x]);

    var top = 0;
    while (top < height - 1 && row(top)) {
      top++;
    }
    var bottom = height;
    while (bottom > top + 1 && row(bottom - 1)) {
      bottom--;
    }
    var left = 0;
    while (left < width - 1 && column(left)) {
      left++;
    }
    var right = width;
    while (right > left + 1 && column(right - 1)) {
      right--;
    }
    final rect = Rect.fromLTWH(left.toDouble(), top.toDouble(), (right - left).toDouble(), (bottom - top).toDouble());
    if (rect.width < width * minimumKept || rect.height < height * minimumKept) return null;
    if (rect.width >= width && rect.height >= height) return null;
    return rect;
  }

  /// [contentRect] of RGBA pixels, as fractions 0..1 of the image (transparent pixels count as white).
  static Rect? fractionOfRgba(Uint8List rgba, int width, int height) {
    if (rgba.length < width * height * 4) return null;
    final gray = Uint8List(width * height);
    for (var i = 0; i < gray.length; i++) {
      final a = rgba[i * 4 + 3];
      final value = (rgba[i * 4] * 299 + rgba[i * 4 + 1] * 587 + rgba[i * 4 + 2] * 114) ~/ 1000;
      gray[i] = ((value * a + 255 * (255 - a)) ~/ 255).clamp(0, 255);
    }
    final rect = contentRect(gray, width, height);
    if (rect == null) return null;
    return Rect.fromLTRB(rect.left / width, rect.top / height, rect.right / width, rect.bottom / height);
  }
}
