/// How a balloon's original lettering looks and what is under it (docs/translation-engine.md, Manga and comics):
/// the balloon test (a flood fill that must stay closed), flat or gradient fill, the letters' colour and outline, and
/// repairing the picture under the letters. Pure Dart on RGBA bytes, so it is tested on small made-up pictures;
/// manga_render.dart draws with it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../domain/translation/layout.dart';
import '../../domain/translation/manga_blocks.dart';
import '../../domain/translation/segments.dart' show translationTrim;
import 'manga_tone.dart';

/// A box in page pixels, origin top left.
class InkBox {
  const InkBox(this.left, this.top, this.right, this.bottom);

  factory InkBox.ltwh(double x, double y, double w, double h) => InkBox(x, y, x + w, y + h);

  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  double get midX => (left + right) / 2;
  double get midY => (top + bottom) / 2;
  bool get isEmpty => width <= 0 || height <= 0;

  InkBox inset(double dx, double dy) => InkBox(left + dx, top + dy, right - dx, bottom - dy);
  InkBox union(InkBox o) =>
      InkBox(math.min(left, o.left), math.min(top, o.top), math.max(right, o.right), math.max(bottom, o.bottom));
  InkBox intersect(InkBox o) =>
      InkBox(math.max(left, o.left), math.max(top, o.top), math.min(right, o.right), math.min(bottom, o.bottom));

  /// The smallest whole-pixel box around this one.
  InkBox integral() => InkBox(left.floorToDouble(), top.floorToDouble(), right.ceilToDouble(), bottom.ceilToDouble());

  bool contains(InkBox o) => o.left >= left && o.top >= top && o.right <= right && o.bottom <= bottom;

  @override
  String toString() => 'InkBox($left, $top, $right, $bottom)';
}

class InkRgb {
  const InkRgb(this.r, this.g, this.b);

  final int r, g, b;

  static const white = InkRgb(255, 255, 255);
  static const black = InkRgb(0, 0, 0);

  double get luma => (0.299 * r + 0.587 * g + 0.114 * b) / 255;

  int distance(InkRgb o) => (r - o.r).abs() + (g - o.g).abs() + (b - o.b).abs();

  @override
  bool operator ==(Object other) => other is InkRgb && other.r == r && other.g == g && other.b == b;

  @override
  int get hashCode => Object.hash(r, g, b);

  @override
  String toString() => 'InkRgb($r, $g, $b)';
}

/// A picture as straight (not premultiplied) RGBA bytes, row by row.
class InkPixels {
  InkPixels(this.width, this.height, this.rgba) : assert(rgba.length >= width * height * 4);

  factory InkPixels.filled(int width, int height, InkRgb c) {
    final data = Uint8List(width * height * 4);
    for (var i = 0; i < width * height; i++) {
      data[i * 4] = c.r;
      data[i * 4 + 1] = c.g;
      data[i * 4 + 2] = c.b;
      data[i * 4 + 3] = 255;
    }
    return InkPixels(width, height, data);
  }

  final int width, height;
  final Uint8List rgba;

  InkBox get bounds => InkBox(0, 0, width.toDouble(), height.toDouble());

  InkRgb at(int x, int y) {
    final o = (y * width + x) * 4;
    return InkRgb(rgba[o], rgba[o + 1], rgba[o + 2]);
  }

  void set(int x, int y, InkRgb c) {
    final o = (y * width + x) * 4;
    rgba[o] = c.r;
    rgba[o + 1] = c.g;
    rgba[o + 2] = c.b;
    rgba[o + 3] = 255;
  }

  InkPixels copy() => InkPixels(width, height, Uint8List.fromList(rgba));
}

/// The balloon's own colour: the median (by brightness) of a thin ring just outside [around].
InkRgb inkSampleFill(InkPixels page, InkBox around) {
  final ring = around.inset(-5, -5).intersect(page.bounds).integral();
  if (ring.width <= 2 || ring.height <= 2) return InkRgb.white;
  // The ring is read on a grid of at most 24 × 24, its border only.
  final w = math.min(ring.width.toInt(), 24), h = math.min(ring.height.toInt(), 24);
  final samples = <InkRgb>[];
  for (var gy = 0; gy < h; gy++) {
    for (var gx = 0; gx < w; gx++) {
      if (gx != 0 && gy != 0 && gx != w - 1 && gy != h - 1) continue;
      final x = (ring.left + (gx + 0.5) * ring.width / w).floor().clamp(0, page.width - 1);
      final y = (ring.top + (gy + 0.5) * ring.height / h).floor().clamp(0, page.height - 1);
      samples.add(page.at(x, y));
    }
  }
  if (samples.isEmpty) return InkRgb.white;
  samples.sort((a, b) => a.luma.compareTo(b.luma));
  return samples[samples.length ~/ 2];
}

/// The inside of a closed balloon around a text box.
class InkBalloon {
  InkBalloon(this.rect, this.round, this._rows, this._window, this._sx, this._sy);

  final InkBox rect;

  /// False for a rectangular box (filled ≥ 90% of its bounds): narration.
  final bool round;

  /// Per grid row: (row, first column, last column) of the filled area.
  final List<(int, int, int)> _rows;
  final InkBox _window;
  final double _sx, _sy;

  /// Whether the page point [x], [y] is inside the balloon's real shape (its filled rows).
  bool contains(double x, double y) {
    final gy = ((y - _window.top) * _sy).floor();
    for (final (row, x0, x1) in _rows) {
      if (row == gy) return x >= _window.left + x0 / _sx && x <= _window.left + (x1 + 1) / _sx;
    }
    return false;
  }

  /// Paints the balloon's real shape in [colour]: each row's span, its ends set at full resolution on [page] (the
  /// search ran on a coarser grid), so the glyphs inside go and the outline stays.
  void fill(InkPixels page, InkPixels out, InkRgb colour) {
    final spans = {for (final (gy, x0, x1) in _rows) gy: (x0, x1)};
    final slack = (1 / _sx).ceil() + 1;
    bool inside(int x, int y) => page.at(x, y).distance(colour) < 90;
    for (var y = math.max(0, rect.top.floor()); y < math.min(out.height, rect.bottom.ceil()); y++) {
      final span = spans[((y + 0.5 - _window.top) * _sy).floor()];
      if (span == null) continue;
      var l = (_window.left + (span.$1 + 0.5) / _sx).floor().clamp(0, page.width - 1);
      var r = (_window.left + (span.$2 + 0.5) / _sx).floor().clamp(0, page.width - 1);
      for (var k = 0; k < slack && l < r && !inside(l, y); k++) {
        l++;
      }
      for (var k = 0; k < slack && l > 0 && inside(l - 1, y); k++) {
        l--;
      }
      for (var k = 0; k < slack && r > l && !inside(r, y); k++) {
        r--;
      }
      for (var k = 0; k < slack && r < page.width - 1 && inside(r + 1, y); k++) {
        r++;
      }
      for (var x = l; x <= r; x++) {
        out.set(x, y, colour);
      }
    }
  }
}

/// The connected area of the balloon colour [fill] around [text], by flood fill from the text box (the glyphs and
/// the outline stop it). Null when there is no closed balloon: the area reaches the search window or the page edge
/// (sky, a wall or a panel background, which would paint a band across the page), or is far bigger than the text.
InkBalloon? inkBalloonInterior(InkPixels page, InkBox text, InkRgb fill) {
  final grow = math.max(math.max(text.width, text.height) * 2.5, 160.0);
  final window = text.inset(-grow, -grow).intersect(page.bounds).integral();
  if (window.width <= 8 || window.height <= 8) return null;
  final scale = math.min(1.0, 480 / math.max(window.width, window.height));
  final w = math.max(8, (window.width * scale).toInt()), h = math.max(8, (window.height * scale).toInt());
  final sx = w / window.width, sy = h / window.height;
  // The window on a grid of at most 480 × 480 (nearest pixel), one byte per channel.
  final grid = Uint8List(w * h * 3);
  for (var gy = 0; gy < h; gy++) {
    final y = (window.top + (gy + 0.5) / sy).floor().clamp(0, page.height - 1);
    for (var gx = 0; gx < w; gx++) {
      final x = (window.left + (gx + 0.5) / sx).floor().clamp(0, page.width - 1);
      final o = (y * page.width + x) * 4, g = (gy * w + gx) * 3;
      grid[g] = page.rgba[o];
      grid[g + 1] = page.rgba[o + 1];
      grid[g + 2] = page.rgba[o + 2];
    }
  }
  bool matches(int i) =>
      (grid[i * 3] - fill.r).abs() + (grid[i * 3 + 1] - fill.g).abs() + (grid[i * 3 + 2] - fill.b).abs() < 90;
  final box = InkBox(
    (text.left - window.left) * sx,
    (text.top - window.top) * sy,
    (text.right - window.left) * sx,
    (text.bottom - window.top) * sy,
  );
  final seen = List<bool>.filled(w * h, false);
  final stack = <int>[];
  for (var y = math.max(0, box.top.toInt()); y < math.min(h, box.bottom.toInt() + 1); y++) {
    for (var x = math.max(0, box.left.toInt()); x < math.min(w, box.right.toInt() + 1); x++) {
      final i = y * w + x;
      if (matches(i)) {
        seen[i] = true;
        stack.add(i);
      }
    }
  }
  if (stack.isEmpty) return null;
  var minX = w, maxX = 0, minY = h, maxY = 0;
  final rowMin = List<int>.filled(h, w), rowMax = List<int>.filled(h, -1);
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w, y = i ~/ w;
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
    if (x < rowMin[y]) rowMin[y] = x;
    if (x > rowMax[y]) rowMax[y] = x;
    void visit(int nx, int ny) {
      if (nx < 0 || nx >= w || ny < 0 || ny >= h) return;
      final j = ny * w + nx;
      if (!seen[j] && matches(j)) {
        seen[j] = true;
        stack.add(j);
      }
    }

    visit(x - 1, y);
    visit(x + 1, y);
    visit(x, y - 1);
    visit(x, y + 1);
  }
  // A balloon is closed: an area that reaches the window or the page edge is background.
  if (minX <= 1 || minY <= 1 || maxX >= w - 2 || maxY >= h - 2) return null;
  final bw = maxX - minX + 1, bh = maxY - minY + 1;
  var area = 0;
  final rows = <(int, int, int)>[];
  for (var y = minY; y <= maxY; y++) {
    if (rowMax[y] < rowMin[y]) continue;
    area += rowMax[y] - rowMin[y] + 1;
    rows.add((y, rowMin[y], rowMax[y]));
  }
  final rect = InkBox.ltwh(window.left + minX / sx, window.top + minY / sy, bw / sx, bh / sy);
  if (rect.width > text.width * 3.2 + 40 ||
      rect.height > text.height * 4 + 40 ||
      rect.width * rect.height > text.width * text.height * 14 ||
      !_covers(rowMin, rowMax, box, w, h)) {
    return null;
  }
  return InkBalloon(rect, area / (bw * bh) < 0.9, rows, window, sx, sy);
}

/// Whether the flooded rows hold the text. The recognised box is loose and the text may touch or cross its own
/// outline, so the balloon counts when at least 80% of the text box's cells lie inside the rows' spans (iOS
/// `Flood.covers`): the real shape, not its bounding box, so a text beside a lobe or a corner does not pass.
bool _covers(List<int> rowMin, List<int> rowMax, InkBox box, int w, int h) {
  var textCells = 0, insideCells = 0;
  for (var y = math.max(0, box.top.toInt()); y < math.min(h, box.bottom.toInt() + 1); y++) {
    for (var x = math.max(0, box.left.toInt()); x < math.min(w, box.right.toInt() + 1); x++) {
      textCells++;
      if (x >= rowMin[y] && x <= rowMax[y]) insideCells++;
    }
  }
  return textCells > 0 && insideCells >= 0.8 * textCells;
}

/// Whether a balloon's fill changes from top to bottom (a gradient or shading): probed 12% from its top and 12% from
/// its bottom.
bool inkIsGradient(InkPixels page, InkBox balloon) {
  InkRgb probe(double y) => inkSampleFill(page, InkBox.ltwh(balloon.midX - 6, y, 12, 4));
  final top = probe(balloon.top + balloon.height * 0.12);
  final bottom = probe(balloon.bottom - balloon.height * 0.12 - 4);
  return top.distance(bottom) >= 40;
}

/// Which pixels of [region] (whole page pixels) are ink: per line box (+2 px), those whose colour is clearly away from
/// the colour sampled around that line, so a gradient behind the text is not taken for ink. Row by row over [region].
List<bool> inkMask(InkPixels page, InkBox region, List<InkBox> lines) {
  final rx = region.left.toInt(), ry = region.top.toInt();
  final w = region.width.toInt(), h = region.height.toInt();
  final mask = List<bool>.filled(w * h, false);
  for (final line in lines) {
    final bg = inkSampleFill(page, line);
    final box = line.inset(-2, -2);
    for (var y = math.max(0, box.top.toInt() - ry); y < math.min(h, box.bottom.ceil() - ry); y++) {
      for (var x = math.max(0, box.left.toInt() - rx); x < math.min(w, box.right.ceil() - rx); x++) {
        if (page.at(rx + x, ry + y).distance(bg) > 110) mask[y * w + x] = true;
      }
    }
  }
  return mask;
}

/// The original letters' colour, and their outline when they have one.
class InkLook {
  const InkLook(this.text, {this.stroke, this.strokeWidth = 0});

  final InkRgb text;
  final InkRgb? stroke;

  /// The outline's width in page pixels.
  final double strokeWidth;
}

/// Reads the letters' look from [mask] over [region]: ink clearly darker and clearly lighter than [background]; when
/// both are there, the group that touches the background most is the outline.
InkLook? inkLook(InkPixels page, InkBox region, List<bool> mask, InkRgb background) {
  final rx = region.left.toInt(), ry = region.top.toInt();
  final w = region.width.toInt(), h = region.height.toInt();
  final bgLuma = background.luma;
  final dark = <int>[], light = <int>[];
  InkRgb px(int i) => page.at(rx + i % w, ry + i ~/ w);
  for (var i = 0; i < mask.length; i++) {
    if (!mask[i]) continue;
    final l = px(i).luma;
    if (l < bgLuma - 0.25) {
      dark.add(i);
    } else if (l > bgLuma + 0.25) {
      light.add(i);
    }
  }
  final total = dark.length + light.length;
  if (total < 12) return null;
  InkRgb median(List<int> idx) {
    final sorted = [for (final i in idx) px(i)]..sort((a, b) => a.luma.compareTo(b.luma));
    return sorted[sorted.length ~/ 2];
  }

  final both = dark.length > total * 0.15 && light.length > total * 0.15;
  if (!both) return InkLook(median(dark.length >= light.length ? dark : light));
  double edgeShare(List<int> idx) {
    var edge = 0;
    for (final i in idx) {
      final x = i % w, y = i ~/ w;
      bool open(int nx, int ny) => nx >= 0 && nx < w && ny >= 0 && ny < h && !mask[ny * w + nx];
      if (open(x - 1, y) || open(x + 1, y) || open(x, y - 1) || open(x, y + 1)) edge++;
    }
    return edge / math.max(1, idx.length);
  }

  final darkOutline = edgeShare(dark) >= edgeShare(light);
  final outline = darkOutline ? dark : light, fill = darkOutline ? light : dark;
  // Outline area ≈ perimeter × width; the perimeter is the fill's pixels next to anything that is not fill (the
  // outline wraps the fill, so counting only those next to the background would find almost none).
  final inFill = List<bool>.filled(w * h, false);
  for (final i in fill) {
    inFill[i] = true;
  }
  var edge = 0;
  for (final i in fill) {
    final x = i % w, y = i ~/ w;
    bool other(int nx, int ny) => nx >= 0 && nx < w && ny >= 0 && ny < h && !inFill[ny * w + nx];
    if (other(x - 1, y) || other(x + 1, y) || other(x, y - 1) || other(x, y + 1)) edge++;
  }
  final perimeter = math.max(1, edge);
  final width = (outline.length / perimeter).clamp(1.0, 6.0);
  return InkLook(median(fill), stroke: median(outline), strokeWidth: width);
}

/// Paints out the letters in [mask] (grown by [grow] pixels) with the picture around them: each covered pixel takes
/// the colours left, right, above and below it, weighted 1/steps², so gradients and shading carry on underneath.
/// Reads [source], writes the covered pixels of [out].
void inkRepair(InkPixels source, InkPixels out, InkBox region, List<bool> mask, int grow) {
  final rx = region.left.toInt(), ry = region.top.toInt();
  final w = region.width.toInt(), h = region.height.toInt();
  var cover = mask;
  if (grow > 0) {
    final grown = List<bool>.filled(w * h, false);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (!cover[y * w + x]) continue;
        for (var yy = math.max(0, y - grow); yy <= math.min(h - 1, y + grow); yy++) {
          for (var xx = math.max(0, x - grow); xx <= math.min(w - 1, x + grow); xx++) {
            grown[yy * w + xx] = true;
          }
        }
      }
    }
    cover = grown;
  }
  const dirs = [(-1, 0), (1, 0), (0, -1), (0, 1)];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!cover[y * w + x]) continue;
      var r = 0.0, g = 0.0, b = 0.0, weight = 0.0;
      for (final (dx, dy) in dirs) {
        var xx = x, yy = y, steps = 0;
        while (xx >= 0 && xx < w && yy >= 0 && yy < h && cover[yy * w + xx]) {
          xx += dx;
          yy += dy;
          steps++;
        }
        if (xx < 0 || xx >= w || yy < 0 || yy >= h) continue;
        final c = source.at(rx + xx, ry + yy);
        final k = 1.0 / (steps * steps);
        r += c.r * k;
        g += c.g * k;
        b += c.b * k;
        weight += k;
      }
      if (weight == 0) continue;
      out.set(rx + x, ry + y, InkRgb((r / weight).round().clamp(0, 255), (g / weight).round().clamp(0, 255), (b / weight).round().clamp(0, 255)));
    }
  }
}

/// The usual stroke size of lines: the median of each box's shorter side.
double inkThickness(List<InkBox> lines) {
  if (lines.isEmpty) return 0;
  final t = [for (final l in lines) math.min(l.width, l.height)]..sort();
  return t[t.length ~/ 2];
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _capital = RegExp(r'\p{Lu}', unicode: true);

/// Whether the original was lettered in capitals: at least 3 letters and more than 80% of them upper case.
bool inkOriginalUpper(Iterable<String> texts) {
  final s = texts.join(' ');
  final letters = _letter.allMatches(s).length;
  final capitals = _capital.allMatches(s).length;
  return letters >= 3 && capitals / letters > 0.8;
}

/// How one balloon is lettered, decided from the page.
class InkPlan {
  const InkPlan({
    required this.textBox,
    required this.fill,
    required this.textColour,
    this.stroke,
    this.strokePercent = 0,
    this.narration = false,
    this.closed = false,
    this.paintCover = false,
    required this.maxSize,
    this.room,
    this.onTone = false,
    this.lineHeight = 0,
    this.strokeWidth = 0,
  });

  /// Where the translation is lettered.
  final InkBox textBox;

  /// The balloon colour around the text.
  final InkRgb fill;
  final InkRgb textColour;
  final InkRgb? stroke;

  /// The outline width as a percentage of the font size.
  final double strokePercent;

  /// A rectangular closed box: lettered in a book face when the reader kept the default font.
  final bool narration;
  final bool closed;

  /// Nothing could be read: the renderer covers [textBox] with a rounded box in [fill].
  final bool paintCover;

  /// The largest font size (page pixels): about the original's size.
  final double maxSize;

  /// No closed balloon (a caption box, text on tone, free text; items 19 to 21): the block is lettered at one size
  /// from [lineHeight] down, wrapped by the real font, and clipped to this room.
  final InkBox? room;

  /// The letters were covered (a caption box's tone or a flat patch): black in a white outline, or white in black on
  /// a dark cover, whatever the reader's colour setting.
  final bool onTone;

  /// The original line height (page pixels).
  final double lineHeight;

  /// With [room]: the outline's width in page pixels, drawn outside the letters.
  final double strokeWidth;
}

/// The lettering box in a closed balloon: around the ORIGINAL text's centre, not the balloon's middle (a joined
/// two-lobe balloon's middle is the seam), a little bigger than the text, and kept inside [inscribed].
InkBox _aroundText(InkBox inscribed, InkBox text, InkBox cover) {
  final w = math.min(inscribed.width, math.max(cover.width, text.width * 1.3));
  final h = math.min(inscribed.height, math.max(cover.height, text.height * 1.4));
  final left = (text.midX - w / 2).clamp(inscribed.left, math.max(inscribed.left, inscribed.right - w)).toDouble();
  final top = (text.midY - h / 2).clamp(inscribed.top, math.max(inscribed.top, inscribed.bottom - h)).toDouble();
  return InkBox.ltwh(left, top, w, h);
}

/// Decides how a balloon over [text] (page pixels; [lines] are its original line boxes) is lettered, and clears its
/// original letters in [out]: a flat closed balloon is filled in its own shape; a gradient box, shading or text on
/// art has only its letters painted out. Null for a sound effect left as drawn (much bigger than the page's usual
/// line [usualThickness], not in a closed balloon, and [skipEffects]).
InkPlan? inkPlan(
  InkPixels page,
  InkPixels out, {
  required InkBox text,
  required List<InkBox> lines,
  double usualThickness = 0,
  bool skipEffects = true,
  List<InkBox> stray = const [],
  InkBox? caption,
  List<InkBox> others = const [],
  bool Function(InkBox room, double lineHeight)? fits,
}) {
  final bounds = page.bounds;
  final pad = math.max(4.0, math.min(text.width, text.height) * 0.16);
  var cover = text.inset(-pad, -pad).intersect(bounds);
  if (cover.width <= 4 || cover.height <= 4) return null;
  final fill = inkSampleFill(page, text);
  final own = lines.isEmpty ? [text] : lines;
  final thickness = inkThickness(own);
  final grow = math.max(2, (thickness * 0.12).round());
  // A line's region is its screentone caption box first, else a closed balloon (as in [inkLineRegions]): letters
  // in a white outline on tone wall in the tone between them, which the flood would take for a balloon. A balloon
  // must be plain inside (item 22): a flood in screentone or shading is not one.
  final flood = caption != null ? null : inkBalloonInterior(page, text, fill);
  final inside = flood != null && tonePlainInside(page, text, thickness, others, flood.rect, flood.contains) ? flood : null;
  // Every original line in this balloon is cleared, also those not grouped into it (a big first letter, a line read
  // with low confidence): in a closed balloon those inside it, on art those right next to the text.
  final near = inside?.rect ?? text.inset(-thickness, -thickness);
  final inkLines = [
    ...own,
    for (final l in stray)
      if (near.contains(InkBox(l.midX, l.midY, l.midX, l.midY))) l,
  ];
  final region = inkLines.fold(text, (a, b) => a.union(b)).inset(-(grow + 6.0), -(grow + 6.0)).intersect(bounds).integral();
  final readable = region.width >= 2 && region.height >= 2;
  final mask = readable ? inkMask(page, region, inkLines) : null;
  if (mask != null && inside != null) {
    // The balloon's own outline is not lettering: where the text touches it, keep it out of the ink (it is neither
    // read for the letters' look nor repaired, so no specks).
    final rx = region.left.toInt(), ry = region.top.toInt(), w = region.width.toInt();
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] && !inside.contains(rx + i % w + 0.5, ry + i ~/ w + 0.5)) mask[i] = false;
    }
  }
  final look = mask == null ? null : inkLook(page, region, mask, fill);
  if (inside == null) {
    // Much bigger than the page's usual text, on art: a sound effect, left as drawn.
    if (skipEffects && usualThickness > 0 && thickness > usualThickness * 1.9) return null;
    return _unenclosed(page, out, fill, inkLines, region, mask, look, thickness, grow, caption, others, fits);
  }
  final flat = !inkIsGradient(page, inside.rect);
  var paintCover = false;
  if (flat) {
    inside.fill(page, out, fill);
    final r = inside.rect.inset(1, 1);
    final k = inside.round ? 0.15 : 0.04;
    var placed = _aroundText(r.inset(r.width * k, r.height * k), text, cover);
    // Keep it inside the real outline (a lobe's edge, not only the bounding box): shrink around the centre until the
    // corners and side midpoints are inside.
    for (var i = 0; i < 14; i++) {
      final p = placed;
      final probes = [
        (p.left, p.top), (p.right, p.top), (p.left, p.bottom), (p.right, p.bottom), (p.left, p.midY), (p.right, p.midY),
      ];
      if (probes.every((q) => inside.contains(q.$1, q.$2)) || p.width < text.width * 0.6) break;
      placed = p.inset(p.width * 0.04, p.height * 0.02);
    }
    cover = placed;
  } else if (mask != null) {
    // A box with a gradient or shading is repaired like art.
    inkRepair(page, out, region, mask, grow);
    cover = _aroundText(inside.rect.inset(inside.rect.width * 0.06, inside.rect.height * 0.1), text, cover);
  } else {
    paintCover = true;
  }
  var colour = fill.luma > 0.45 ? InkRgb.black : InkRgb.white;
  InkRgb? stroke;
  var percent = 0.0;
  if (look != null) {
    if (look.stroke != null) {
      colour = look.text;
      stroke = look.stroke;
      percent = (look.strokeWidth / math.max(1, thickness) * 220).clamp(3.0, 14.0);
    } else if ((look.text.luma - fill.luma).abs() > 0.35) {
      colour = look.text;
    }
  }
  return InkPlan(
    textBox: cover,
    fill: fill,
    textColour: colour,
    stroke: stroke,
    strokePercent: percent,
    narration: !inside.round,
    closed: true,
    paintCover: paintCover,
    maxSize: lines.isEmpty ? double.infinity : thickness * 1.1,
  );
}

/// No closed balloon (items 19 to 22). A caption box found on all four sides that holds the whole text is laid with
/// its tone and lettered inside it; other text whose surroundings are not smooth (tone, hatching, art) gets one flat
/// rounded patch in the colour around it; only text on smooth paper is repaired, in a room widened until the text
/// fits at its original size ([fits]). On a cover the letters are black in a white outline (white in black on a dark
/// one); free text keeps the original letters' look.
InkPlan _unenclosed(
  InkPixels page,
  InkPixels out,
  InkRgb fill,
  List<InkBox> inkLines,
  InkBox region,
  List<bool>? mask,
  InkLook? inkLook,
  double thickness,
  int grow,
  InkBox? caption,
  List<InkBox> others,
  bool Function(InkBox room, double lineHeight)? fits,
) {
  final bounds = page.bounds;
  final union = inkLines.reduce((a, b) => a.union(b));
  // A caption box counts only when it holds the whole text (2 px slack).
  final box = caption != null && caption.inset(-2, -2).contains(union.inset(-thickness * 0.3, -thickness * 0.3).intersect(bounds))
      ? caption
      : null;
  InkPlan onCover(InkBox room, InkRgb background, {required bool narration}) {
    final light = background.luma >= 0.35;
    return InkPlan(
      textBox: room,
      fill: background,
      textColour: light ? InkRgb.black : InkRgb.white,
      stroke: light ? InkRgb.white : InkRgb.black,
      narration: narration,
      maxSize: thickness * 1.1,
      room: room,
      onTone: true,
      lineHeight: thickness,
      strokeWidth: (thickness * 0.1).clamp(1.5, 4.0),
    );
  }

  if (box != null) {
    final tone = toneCover(page, out, lines: inkLines, caption: box, lineHeight: thickness, obstacles: others);
    if (tone != null) {
      final r = mangaLetteringRoom(
        TranslationBox(union.left, union.top, union.width, union.height),
        TranslationBox(box.left, box.top, box.width, box.height),
        thickness,
      );
      return onCover(InkBox.ltwh(r.x, r.y, r.w, r.h).intersect(bounds), tone.background, narration: true);
    }
  }
  if (!toneSmooth(page, union, thickness, others)) {
    final patch = tonePatch(page, inkLines, thickness, others);
    if (patch != null) {
      // Tone, hatching or art and no box: one flat rounded patch over the block, lettered inside it.
      final (rect, colour) = patch;
      tonePaintRounded(out, rect, thickness * 0.2, colour);
      return onCover(rect.inset(thickness * 0.15, thickness * 0.15), colour, narration: false);
    }
  }
  // Paper or a soft gradient: the letters are repaired from the picture around them.
  if (mask != null) inkRepair(page, out, region, mask, grow);
  final room = fits == null
      ? InkBox(
          union.left - union.width * 0.075,
          union.top - union.height * 0.075,
          union.right + union.width * 0.075,
          union.bottom + union.height * 0.075,
        ).intersect(bounds)
      : toneFreeRoom(page, union, thickness, (r) => fits(r, thickness)).intersect(bounds);
  var colour = fill.luma > 0.45 ? InkRgb.black : InkRgb.white;
  InkRgb? stroke;
  var strokeWidth = 0.0;
  final look = inkLook;
  if (look != null) {
    if (look.stroke != null) {
      colour = look.text;
      stroke = look.stroke;
      strokeWidth = math.min(math.max(1.0, thickness * 0.2), math.max(1.0, look.strokeWidth));
    } else if ((look.text.luma - fill.luma).abs() > 0.35) {
      colour = look.text;
    }
  }
  return InkPlan(
    textBox: room,
    fill: fill,
    textColour: colour,
    stroke: stroke,
    maxSize: thickness * 1.1,
    room: room,
    lineHeight: thickness,
    strokeWidth: strokeWidth,
  );
}

/// The enclosing region of one OCR line, in page pixels: a screentone caption box, or a closed balloon.
class InkRegion {
  const InkRegion(this.rect, {required this.caption});

  final InkBox rect;
  final bool caption;
}

/// Each line's region (lettering items 13, 18): its screentone caption box when it sits on tone, else the closed
/// balloon around it; lines with neither (or below [minConfidence], or empty) are left out.
Map<int, InkRegion> inkLineRegions(
  InkPixels page,
  List<TranslationOcrLine> lines, {
  double minConfidence = translationMangaMinConfidence,
}) {
  final w = page.width.toDouble(), h = page.height.toDouble();
  final boxes = [for (final l in lines) InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h)];
  final out = <int, InkRegion>{};
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].confidence < minConfidence || translationTrim(lines[i].text).isEmpty) continue;
    final box = boxes[i];
    final c = toneCaptionBox(page, box, math.min(box.width, box.height), boxes);
    if (c != null) {
      out[i] = InkRegion(c, caption: true);
      continue;
    }
    final b = inkBalloonInterior(page, box, inkSampleFill(page, box));
    if (b != null && tonePlainInside(page, box, math.min(box.width, box.height), boxes, b.rect, b.contains)) {
      out[i] = InkRegion(b.rect, caption: false);
    }
  }
  return out;
}

/// The core groups recognised lines by distance, so two balloons that touch become one group and the translation
/// lands on the seam. Each line of a group is checked for the closed balloon it sits in; lines in different balloons
/// are grouped again per balloon, with the core's rules, before anything is translated. Line indices stay those of
/// [lines]; balloons are numbered again in order.
List<TranslationBalloon> inkSplitByBalloon(
  List<TranslationBalloon> balloons,
  List<TranslationOcrLine> lines,
  InkPixels page,
  TranslationReadingMode mode, {
  double minConfidence = translationMangaMinConfidence,
  Map<int, InkRegion>? regions,
}) {
  final w = page.width.toDouble(), h = page.height.toDouble();
  double area(InkBox r) => r.isEmpty ? 0 : r.width * r.height;
  final out = <TranslationBalloon>[];
  var split = false;
  for (final balloon in balloons) {
    if (balloon.lines.length <= 1) {
      out.add(balloon);
      continue;
    }
    final groups = <(InkBox?, List<int>)>[];
    for (final i in balloon.lines) {
      if (i < 0 || i >= lines.length) continue;
      final l = lines[i];
      final box = InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h);
      // Each line's region, found once per page ([inkLineRegions]); without them, the closed balloon around it.
      final inside = regions != null ? regions[i]?.rect : inkBalloonInterior(page, box, inkSampleFill(page, box))?.rect;
      final k = groups.indexWhere((g) {
        final a = g.$1;
        if (a != null && inside != null) return area(a.intersect(inside)) > 0.5 * math.min(area(a), area(inside));
        if (a == null && inside == null) return true;
        if (a != null) return a.contains(InkBox(box.midX, box.midY, box.midX, box.midY));
        return false;
      });
      if (k >= 0) {
        groups[k].$2.add(i);
      } else {
        groups.add((inside, [i]));
      }
    }
    // Joined balloons (two lobes, one outline) share one inside: their text is centred on different axes. Lines (top
    // to bottom) are cut where both edges jump the same way; left-aligned narration keeps its left edge and is never
    // cut.
    final parts = <List<int>>[];
    for (final (_, indices) in groups) {
      final sorted = [...indices]..sort((a, b) => lines[a].y.compareTo(lines[b].y));
      final cut = <List<int>>[[]];
      for (final i in sorted) {
        if (cut.last.isNotEmpty) {
          final a = lines[cut.last.last], b = lines[i];
          final limit = math.max(a.w, b.w) * 0.15;
          final left = b.x - a.x, right = (b.x + b.w) - (a.x + a.w);
          if ((left > limit && right > limit) || (left < -limit && right < -limit)) cut.add([]);
        }
        cut.last.add(i);
      }
      parts.addAll(cut);
    }
    if (parts.length <= 1) {
      out.add(balloon);
      continue;
    }
    split = true;
    for (final indices in parts) {
      final part = TranslationPage(w, h, [for (final i in indices) lines[i]]);
      for (final b in mangaBalloons(part, mode, minConfidence: minConfidence)) {
        out.add(TranslationBalloon(b.id, b.x, b.y, b.w, b.h, [for (final k in b.lines) indices[k]], b.text, b.vertical));
      }
    }
  }
  if (!split) return balloons;
  return [for (var i = 0; i < out.length; i++) out[i].withId(i + 1)];
}

/// A token made only of outline marks: slashes and bars (with any 1, l or I among them, "/1"), or a lone 1, l or I.
final _outlineToken = RegExp(r'^(?:[/|\\1lI]*[/|\\][/|\\1lI]*|[1lI])$');

/// A recognised line with stray outline marks taken off: a recogniser reads a balloon's outline, where the text
/// crosses it, as "/", "|", "\\" or a lone "1", "l" or "I". A first or last token like that is dropped when its part
/// of the line box (by its share of the characters) reaches the balloon's edge ([interior], the inside of the closed
/// balloon, in page pixels); the box shrinks with it. Without a closed balloon nothing is dropped.
TranslationOcrLine inkTrimOutlineTokens(TranslationOcrLine line, InkBox? interior, double pageWidth, double pageHeight) {
  if (interior == null) return line;
  var text = line.text.trim();
  var x = line.x * pageWidth, w = line.w * pageWidth;
  for (var pass = 0; pass < 2; pass++) {
    final tokens = text.split(RegExp(r'\s+'));
    if (tokens.length < 2) break;
    final first = pass == 0;
    final token = first ? tokens.first : tokens.last;
    if (!_outlineToken.hasMatch(token)) continue;
    // The token's part of the box, and the space after or before it. It is the outline when the line's box starts
    // (or ends) on the balloon's edge or beyond it.
    final share = w * (token.length + 1) / text.length;
    final atEdge = first ? x <= interior.left + 2 : x + w >= interior.right - 2;
    if (!atEdge) continue;
    text = (first ? tokens.skip(1) : tokens.take(tokens.length - 1)).join(' ');
    if (first) x += share;
    w -= share;
  }
  if (text == line.text.trim()) return line;
  return TranslationOcrLine(x / pageWidth, line.y, w / pageWidth, line.h, text, line.confidence);
}
