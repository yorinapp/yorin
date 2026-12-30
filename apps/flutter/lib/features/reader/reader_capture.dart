/// The reader's screenshots (iOS `ReaderCapture`, `StripCapture`, `ReaderShot`): where on the strip a capture
/// starts and ends ([StripAnchor], [StripSelection], [StripLayout]), how the selected parts of the page images go
/// into one tall image ([StitchPlan]) and the stitching itself ([ReaderShot.stitch]), and what a capture is
/// labelled with ([ShotInfo]).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import 'image_header.dart';
import 'page_loader.dart';

/// A point on the strip: a page, and how far down it (0 is its top, 1 its bottom). Unlike a y offset it survives
/// pages changing height as their images load, and carries over between layouts of different widths.
class StripAnchor implements Comparable<StripAnchor> {
  const StripAnchor(this.page, this.fraction);
  final int page;
  final double fraction;

  @override
  int compareTo(StripAnchor other) =>
      page == other.page ? fraction.compareTo(other.fraction) : page.compareTo(other.page);

  @override
  bool operator ==(Object other) => other is StripAnchor && other.page == page && other.fraction == fraction;
  @override
  int get hashCode => Object.hash(page, fraction);
  @override
  String toString() => 'StripAnchor($page, $fraction)';
}

/// The vertical stretch of the strip a long screenshot covers.
class StripSelection {
  const StripSelection(this.top, this.bottom);
  final StripAnchor top;
  final StripAnchor bottom;

  /// The whole of [page].
  StripSelection.page(int page) : this(StripAnchor(page, 0), StripAnchor(page, 1));

  /// The pages it touches, top to bottom. A bottom right at a page's top does not take that page.
  List<int> get pages {
    final last = bottom.fraction <= 0 && bottom.page > top.page ? bottom.page - 1 : bottom.page;
    return [for (var p = top.page; p <= math.max(top.page, last); p++) p];
  }

  /// The part of [page] it covers, as fractions of the page's height.
  (double, double) span(int page) {
    final from = page == top.page ? top.fraction : 0.0;
    final to = page == bottom.page ? bottom.fraction : 1.0;
    return (math.min(from, to), math.max(from, to));
  }

  StripSelection copyWith({StripAnchor? top, StripAnchor? bottom}) => StripSelection(top ?? this.top, bottom ?? this.bottom);

  @override
  bool operator ==(Object other) => other is StripSelection && other.top == top && other.bottom == bottom;
  @override
  int get hashCode => Object.hash(top, bottom);
  @override
  String toString() => 'StripSelection($top, $bottom)';
}

/// Pages stacked top to bottom with [gap] between them: converts y offsets to anchors and back.
class StripLayout {
  const StripLayout(this.heights, {this.gap = 0});
  final List<double> heights;
  final double gap;

  double get totalHeight => heights.fold(0.0, (a, b) => a + b) + gap * math.max(heights.length - 1, 0);

  /// Where [page] starts.
  double top(int page) {
    final count = page.clamp(0, heights.length);
    var sum = 0.0;
    for (var i = 0; i < count; i++) {
      sum += heights[i];
    }
    return sum + gap * count;
  }

  double y(StripAnchor anchor) {
    if (anchor.page < 0 || anchor.page >= heights.length) return anchor.page < 0 ? 0 : totalHeight;
    return top(anchor.page) + heights[anchor.page] * anchor.fraction.clamp(0.0, 1.0);
  }

  /// The anchor at [y], clamped to the strip; a y in a gap belongs to the next page's top.
  StripAnchor anchor(double y) {
    if (heights.isEmpty) return const StripAnchor(0, 0);
    var start = 0.0;
    for (var page = 0; page < heights.length; page++) {
      final height = heights[page];
      if (y < start + height || page == heights.length - 1) {
        final fraction = height > 0 ? (y - start) / height : 0.0;
        return StripAnchor(page, fraction.clamp(0.0, 1.0));
      }
      start += height;
      if (y < start + gap) return StripAnchor(page + 1, 0);
      start += gap;
    }
    return StripAnchor(heights.length - 1, 1);
  }

  /// [selection]'s top and bottom edges.
  (double, double) range(StripSelection selection) {
    final top = y(selection.top);
    return (top, math.max(top, y(selection.bottom)));
  }

  /// The selection from [top] to [bottom] (clamped and ordered), at least [minHeight] tall when the strip allows.
  StripSelection selection(double top, double bottom, {double minHeight = 0}) {
    final total = totalHeight;
    var upper = math.min(top, bottom).clamp(0.0, total);
    var lower = math.max(top, bottom).clamp(0.0, total);
    if (lower - upper < minHeight) {
      lower = math.min(upper + minHeight, total);
      upper = math.max(lower - minHeight, 0.0);
    }
    return StripSelection(anchor(upper), anchor(lower));
  }
}

/// One page's part of a [StitchPlan].
class StitchSlice {
  const StitchSlice({required this.page, required this.crop, required this.destination});

  final int page;

  /// In the page image's pixels.
  final ui.Rect crop;

  /// In the stitched image's pixels.
  final ui.Rect destination;

  @override
  bool operator ==(Object other) =>
      other is StitchSlice && other.page == page && other.crop == crop && other.destination == destination;
  @override
  int get hashCode => Object.hash(page, crop, destination);
}

/// How the selected parts of the page images go into one tall image: each page's crop, in its own pixels, scaled
/// to a common width. The width is the widest page's, at most [maxWidth]; past [maxHeight] the image stops, which
/// [truncatedAt] marks so the screen can say so.
class StitchPlan {
  const StitchPlan({required this.width, required this.height, required this.slices, this.truncatedAt});

  static const double maxWidth = 1440;

  /// About 80 MB of pixels at the full width: enough for a long scene, safe for memory.
  static const double maxHeight = 14400;

  final double width;
  final double height;
  final List<StitchSlice> slices;

  /// Where the image stops when the selection is longer than [maxHeight].
  final StripAnchor? truncatedAt;

  bool get truncated => truncatedAt != null;

  /// The plan for [selection] over pages of the given pixel sizes (null for a page whose size is unknown yet, which
  /// is left out). Null when nothing would be drawn.
  static StitchPlan? make(
    StripSelection selection,
    List<ui.Size?> pixelSizes, {
    double maxWidth = StitchPlan.maxWidth,
    double maxHeight = StitchPlan.maxHeight,
  }) {
    final sizes = [
      for (final page in selection.pages)
        if (page >= 0 && page < pixelSizes.length)
          if (pixelSizes[page] case final size? when size.width > 0 && size.height > 0) (page, size),
    ];
    if (sizes.isEmpty) return null;
    final widest = sizes.map((s) => s.$2.width).reduce(math.max);
    final width = math.min(widest, maxWidth).roundToDouble();
    final slices = <StitchSlice>[];
    var bottom = 0.0;
    StripAnchor? truncatedAt;
    for (final (page, size) in sizes) {
      final span = selection.span(page);
      var cropHeight = (span.$2 - span.$1) * size.height;
      if (cropHeight < 0.5) continue;
      final scale = width / size.width;
      var drawn = cropHeight * scale;
      if (bottom + drawn > maxHeight) {
        drawn = maxHeight - bottom;
        cropHeight = drawn / scale;
        truncatedAt = StripAnchor(page, span.$1 + cropHeight / size.height);
      }
      final top = bottom.roundToDouble();
      bottom += drawn;
      slices.add(StitchSlice(
        page: page,
        crop: ui.Rect.fromLTWH(0, span.$1 * size.height, size.width, cropHeight),
        destination: ui.Rect.fromLTWH(0, top, width, bottom.roundToDouble() - top),
      ));
      if (truncatedAt != null) break;
    }
    final height = bottom.roundToDouble();
    if (height < 1 || slices.isEmpty) return null;
    return StitchPlan(width: width, height: height, slices: slices, truncatedAt: truncatedAt);
  }
}

/// What a reader screenshot is labelled with.
class ShotInfo {
  const ShotInfo({
    required this.title,
    required this.chapter,
    this.pages = '',
    this.source = '',
    this.coverUrl,
    this.headers = const {},
  });

  final String title;
  final String chapter;
  final String pages;
  final String source;
  final String? coverUrl;

  /// The cover's request headers (the source's referer).
  final Map<String, String> headers;

  ShotInfo withPages(String pages) =>
      ShotInfo(title: title, chapter: chapter, pages: pages, source: source, coverUrl: coverUrl, headers: headers);

  /// "Page 5 of 40", "Pages 5–7 of 40" (1-based), in [l10n] (the device's language when null).
  static String pagesLabel(int first, int last, int total, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    if (first == last) return total > 0 ? s.readerShotPageOf(first, total) : s.readerShotPage(first);
    return total > 0 ? s.readerShotPagesOf(first, last, total) : s.readerShotPages(first, last);
  }
}

/// A stitched capture: the image, its PNG bytes and the plan it was drawn from.
class ReaderShot {
  const ReaderShot({required this.image, required this.png, required this.plan});
  final ui.Image image;
  final Uint8List png;
  final StitchPlan plan;

  /// The selected stretch of [pages] as one image, at most [StitchPlan.maxWidth] wide (iOS `ReaderShot.stitch`).
  /// Pages never loaded are read first so the plan covers them. Null when nothing could be drawn.
  static Future<ReaderShot?> stitch(List<ReaderPage> pages, StripSelection selection, PageLoader loader) async {
    final bytes = <int, Uint8List>{};
    final sizes = <ui.Size?>[
      for (final page in pages)
        if (loader.sizeOf(page) case final size?) ui.Size(size.width.toDouble(), size.height.toDouble()) else null,
    ];
    for (final index in selection.pages) {
      if (index < 0 || index >= pages.length) continue;
      try {
        final loaded = loader.peek(pages[index]) ?? await loader.load(pages[index]);
        bytes[index] = loaded.bytes;
        if (sizes[index] == null) {
          final size = loaded.size ?? readImageSize(loaded.bytes);
          if (size != null) sizes[index] = ui.Size(size.width.toDouble(), size.height.toDouble());
        }
      } catch (_) {}
    }
    // Images the header could not size are measured by decoding them.
    final decoded = <int, ui.Image>{};
    for (final index in selection.pages) {
      if (index < 0 || index >= pages.length || bytes[index] == null || sizes[index] != null) continue;
      try {
        final image = await _decode(bytes[index]!);
        decoded[index] = image;
        sizes[index] = ui.Size(image.width.toDouble(), image.height.toDouble());
      } catch (_) {}
    }
    final plan = StitchPlan.make(selection, sizes);
    if (plan == null) {
      for (final image in decoded.values) {
        image.dispose();
      }
      return null;
    }
    for (final slice in plan.slices) {
      if (decoded.containsKey(slice.page) || bytes[slice.page] == null) continue;
      try {
        decoded[slice.page] = await _decode(bytes[slice.page]!);
      } catch (_) {}
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
    for (final slice in plan.slices) {
      final image = decoded[slice.page];
      if (image != null) canvas.drawImageRect(image, slice.crop, slice.destination, paint);
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(plan.width.toInt(), plan.height.toInt());
    picture.dispose();
    for (final image in decoded.values) {
      image.dispose();
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    return ReaderShot(image: image, png: data.buffer.asUint8List(), plan: plan);
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }
}
