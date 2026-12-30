/// Panel by panel reading (iOS `PanelDetection.swift`, `PanelReading.swift`): a comic page's panels are found on the
/// device. The gutters between panels are found on a small greyscale copy of the page with row and column profiles,
/// and the page is cut along them again and again (XY-cut) until no gutter crosses a piece. Pieces too small to be
/// panels (page numbers, stray text) join their nearest panel. When the cut does not look like a comic layout, the
/// whole page is one panel.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../domain/manga.dart';
import 'page_loader.dart';

/// The panels of each page of a spread (left to right on screen), in fractions of the page as shown; null when they
/// cannot be found (pages not loaded).
typedef PanelFinder = Future<List<List<ui.Rect>>?> Function(
  List<ReaderPage> pages, {
  required bool crop,
  required bool rightToLeft,
});

abstract final class PanelDetector {
  /// Pixels at least this light (or at most this dark, on black pages) count as gutter.
  static const lightThreshold = 200;
  static const darkThreshold = 55;

  /// The share of a gutter line that may still be ink (scan dust, a speech bubble's tail).
  static const inkAllowance = 0.01;

  /// A gutter is at least this fraction of the page's long side thick.
  static const minimumGutter = 0.006;

  /// Pieces under this fraction of the page's area are specks, dropped.
  static const noiseArea = 0.004;

  /// Pieces under this fraction of the page's area, or thinner than [minimumSide] of a side, are not panels on their
  /// own and join their nearest panel.
  static const smallArea = 0.025;
  static const minimumSide = 0.06;

  /// Panels that cover less of the page than this mean the cut went wrong.
  static const minimumCoverage = 0.45;

  /// More panels than this is not a comic layout (a page of text, a texture).
  static const maximumPanels = 16;

  /// How far past its border a panel is shown, as a fraction of the page's short side.
  static const padding = 0.012;

  /// The long side of the copy the page is measured on.
  static const sampleSide = 600;

  static const wholePage = [ui.Rect.fromLTWH(0, 0, 1, 1)];

  /// The panels of a [width] × [height] greyscale page (row major), in reading order: rows top to bottom, panels in
  /// a row right to left in [rightToLeft], left to right otherwise. Rects are fractions of the page (0…1).
  static List<ui.Rect> panels(Uint8List gray, int width, int height, {required bool rightToLeft}) {
    if (width <= 8 || height <= 8 || gray.length < width * height) return wholePage;
    final page = _Grid(gray, width, height);
    final gap = math.max(2, (math.max(width, height) * minimumGutter).round());
    final found = <_Box>[];
    page.cut(page.trimmed(_Box(0, 0, width, height)), gap, rightToLeft, 0, found.add);
    final pageArea = (width * height).toDouble();
    final merged = _merge(found, pageArea, width, height);
    final coverage = merged.fold<double>(0, (sum, b) => sum + b.area) / pageArea;
    if (merged.length < 2 || merged.length > maximumPanels || coverage < minimumCoverage) return wholePage;
    final pad = math.min(width, height) * padding;
    return [
      for (final box in merged)
        () {
          final minX = math.max(0.0, box.x - pad);
          final minY = math.max(0.0, box.y - pad);
          final maxX = math.min(width.toDouble(), box.x + box.width + pad);
          final maxY = math.min(height.toDouble(), box.y + box.height + pad);
          return ui.Rect.fromLTWH(minX / width, minY / height, (maxX - minX) / width, (maxY - minY) / height);
        }(),
    ];
  }

  /// Greyscale from RGBA pixels (transparent counts as white, as on a white page).
  static Uint8List grayOf(Uint8List rgba, int width, int height) {
    final gray = Uint8List(width * height);
    for (var i = 0; i < width * height; i++) {
      final r = rgba[i * 4], g = rgba[i * 4 + 1], b = rgba[i * 4 + 2], a = rgba[i * 4 + 3];
      final luma = (0.299 * r + 0.587 * g + 0.114 * b);
      gray[i] = (luma * a / 255 + 255 * (255 - a) / 255).round().clamp(0, 255);
    }
    return gray;
  }

  /// Drops specks and joins small pieces to their nearest panel, keeping reading order.
  static List<_Box> _merge(List<_Box> boxes, double pageArea, int width, int height) {
    final kept = boxes.where((b) => b.area >= pageArea * noiseArea).toList();
    bool isSmall(_Box b) => b.area < pageArea * smallArea || b.width < width * minimumSide || b.height < height * minimumSide;
    final panels = kept.where((b) => !isSmall(b)).toList();
    if (panels.isEmpty) return kept;
    for (final small in kept.where(isSmall)) {
      var nearest = 0;
      for (var i = 1; i < panels.length; i++) {
        if (panels[i].distance(small) < panels[nearest].distance(small)) nearest = i;
      }
      panels[nearest] = panels[nearest].union(small);
    }
    return panels;
  }
}

/// A piece of the page, in sample pixels.
class _Box {
  const _Box(this.x, this.y, this.width, this.height);
  final int x, y, width, height;

  int get area => width * height;

  _Box union(_Box o) {
    final minX = math.min(x, o.x), minY = math.min(y, o.y);
    final maxX = math.max(x + width, o.x + o.width), maxY = math.max(y + height, o.y + o.height);
    return _Box(minX, minY, maxX - minX, maxY - minY);
  }

  /// The empty space between two boxes (0 when they touch or overlap).
  int distance(_Box o) {
    final dx = math.max(0, math.max(o.x - (x + width), x - (o.x + o.width)));
    final dy = math.max(0, math.max(o.y - (y + height), y - (o.y + o.height)));
    return dx + dy;
  }
}

class _Grid {
  _Grid(this.gray, this.width, this.height) : darkGutters = _dark(gray, width, height);
  final Uint8List gray;
  final int width, height;

  /// Whether the gutters are dark: the page's outer edge is mostly dark.
  final bool darkGutters;

  static bool _dark(Uint8List gray, int width, int height) {
    var dark = 0, total = 0;
    for (var x = 0; x < width; x++) {
      for (final y in [0, height - 1]) {
        total++;
        if (gray[y * width + x] <= PanelDetector.darkThreshold) dark++;
      }
    }
    for (var y = 0; y < height; y++) {
      for (final x in [0, width - 1]) {
        total++;
        if (gray[y * width + x] <= PanelDetector.darkThreshold) dark++;
      }
    }
    return dark * 2 > total;
  }

  bool _gutter(int v) => darkGutters ? v <= PanelDetector.darkThreshold : v >= PanelDetector.lightThreshold;

  int _allowance(int count) => (count * PanelDetector.inkAllowance).floor();

  bool blankRow(int y, _Box box) {
    var ink = 0;
    final limit = _allowance(box.width);
    final start = y * width;
    for (var x = box.x; x < box.x + box.width; x++) {
      if (!_gutter(gray[start + x]) && ++ink > limit) return false;
    }
    return true;
  }

  bool blankColumn(int x, _Box box) {
    var ink = 0;
    final limit = _allowance(box.height);
    for (var y = box.y; y < box.y + box.height; y++) {
      if (!_gutter(gray[y * width + x]) && ++ink > limit) return false;
    }
    return true;
  }

  /// The box without the gutter around its content; empty when it is all gutter.
  _Box trimmed(_Box box) {
    var top = box.y, bottom = box.y + box.height;
    while (top < bottom && blankRow(top, box)) {
      top++;
    }
    while (bottom > top && blankRow(bottom - 1, box)) {
      bottom--;
    }
    if (bottom <= top) return _Box(box.x, box.y, 0, 0);
    final rows = _Box(box.x, top, box.width, bottom - top);
    var left = rows.x, right = rows.x + rows.width;
    while (left < right && blankColumn(left, rows)) {
      left++;
    }
    while (right > left && blankColumn(right - 1, rows)) {
      right--;
    }
    return _Box(left, rows.y, right - left, rows.height);
  }

  List<_Box> _split(_Box box, int gap, {required bool rows}) {
    final length = rows ? box.height : box.width;
    final pieces = <_Box>[];
    var start = 0, blankRun = 0;
    _Box piece(int from, int to) =>
        rows ? _Box(box.x, box.y + from, box.width, to - from) : _Box(box.x + from, box.y, to - from, box.height);
    for (var offset = 0; offset < length; offset++) {
      final blank = rows ? blankRow(box.y + offset, box) : blankColumn(box.x + offset, box);
      if (blank) {
        blankRun++;
        continue;
      }
      if (blankRun >= gap && offset - blankRun > start) {
        pieces.add(piece(start, offset - blankRun));
        start = offset;
      } else if (blankRun >= gap) {
        start = offset;
      }
      blankRun = 0;
    }
    if (length - blankRun > start) pieces.add(piece(start, length - blankRun));
    return pieces;
  }

  /// Cuts a box along its gutters, rows first, and hands each panel to [emit] in reading order.
  void cut(_Box box, int gap, bool rightToLeft, int depth, void Function(_Box) emit) {
    if (box.width <= 0 || box.height <= 0) return;
    if (depth >= 12) return emit(box);
    final rows = _split(box, gap, rows: true);
    if (rows.length > 1) {
      for (final row in rows) {
        cut(trimmed(row), gap, rightToLeft, depth + 1, emit);
      }
      return;
    }
    final columns = _split(box, gap, rows: false);
    if (columns.length > 1) {
      for (final column in rightToLeft ? columns.reversed : columns) {
        cut(trimmed(column), gap, rightToLeft, depth + 1, emit);
      }
      return;
    }
    emit(box);
  }
}

/// The panels found per page image, so a page shown again needs no new detection (iOS `PanelCache`).
class PanelCache {
  static const limit = 300;
  final _panels = <String, List<ui.Rect>>{};

  List<ui.Rect>? operator [](String key) => _panels[key];

  void operator []=(String key, List<ui.Rect> value) {
    _panels.remove(key);
    _panels[key] = value;
    while (_panels.length > limit) {
      _panels.remove(_panels.keys.first);
    }
  }
}

/// Finds panels of pages from [loader]'s bytes, decoded small, cut in an isolate, and kept in [cache].
PanelFinder panelFinder(PageLoader loader, PanelCache cache) => (pages, {required crop, required rightToLeft}) async {
      final result = <List<ui.Rect>>[];
      for (final page in pages) {
        final key = '${loader.keyOf(page)}|$crop|${rightToLeft ? 'rtl' : 'ltr'}';
        var found = cache[key];
        if (found == null) {
          final loaded = loader.peek(page);
          if (loaded == null) return null;
          final size = loader.sizeOf(page);
          final codec = await ui.instantiateImageCodec(
            loaded.bytes,
            targetWidth: size != null && size.width > PanelDetector.sampleSide * 2 ? PanelDetector.sampleSide * 2 : null,
          );
          final ui.Image image;
          try {
            final frame = await codec.getNextFrame();
            image = frame.image;
          } finally {
            codec.dispose();
          }
          final scale = math.min(1.0, PanelDetector.sampleSide / math.max(image.width, image.height));
          final w = math.max(9, (image.width * scale).round());
          final h = math.max(9, (image.height * scale).round());
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder)
            ..drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF))
            ..drawImageRect(
              image,
              ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
              ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
              ui.Paint()..filterQuality = ui.FilterQuality.medium,
            );
          image.dispose();
          final small = await recorder.endRecording().toImage(w, h);
          final data = await small.toByteData();
          small.dispose();
          if (data == null) return null;
          final rgba = data.buffer.asUint8List();
          final whole = await compute(_detect, (rgba, w, h, rightToLeft));
          // Into the shown (cropped) page's fractions.
          final cropRect = crop ? loader.cropOf(page) : null;
          found = cropRect == null ? whole : [for (final r in whole) _into(r, cropRect)];
          cache[key] = found;
        }
        result.add(found);
      }
      return result;
    };

List<ui.Rect> _detect((Uint8List, int, int, bool) input) {
  final (rgba, w, h, rtl) = input;
  return PanelDetector.panels(PanelDetector.grayOf(rgba, w, h), w, h, rightToLeft: rtl);
}

ui.Rect _into(ui.Rect r, ui.Rect crop) {
  final left = ((r.left - crop.left) / crop.width).clamp(0.0, 1.0);
  final top = ((r.top - crop.top) / crop.height).clamp(0.0, 1.0);
  final right = ((r.right - crop.left) / crop.width).clamp(0.0, 1.0);
  final bottom = ((r.bottom - crop.top) / crop.height).clamp(0.0, 1.0);
  return ui.Rect.fromLTRB(left, top, right, bottom);
}
