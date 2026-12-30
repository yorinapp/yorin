/// Text on screentone (halftone dots, as in most scanned manga narration): finds the caption box around it, reads the
/// letters' colours without the dots, and covers them with the tone's own flat colour instead of smearing the dots
/// into streaks (docs/translation-engine.md, Manga and comics; lettering items 19 and 20). Pure Dart on RGBA bytes.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'manga_ink.dart';

/// A colour, 0…1 per channel.
class ToneRgb {
  const ToneRgb(this.r, this.g, this.b);

  final double r, g, b;

  double get luma => 0.299 * r + 0.587 * g + 0.114 * b;

  ToneRgb operator +(ToneRgb o) => ToneRgb(r + o.r, g + o.g, b + o.b);
  ToneRgb operator /(double n) => ToneRgb(r / n, g / n, b / n);

  InkRgb get rgb =>
      InkRgb((r * 255).round().clamp(0, 255), (g * 255).round().clamp(0, 255), (b * 255).round().clamp(0, 255));
}

/// A whole-pixel window of the page: luma per pixel (0…1) and a box blur of radius [r] (luma and colour), from
/// integral images.
class ToneField {
  ToneField(InkPixels page, this.window, this.r)
    : x0 = window.left.toInt(),
      y0 = window.top.toInt(),
      w = window.width.toInt(),
      h = window.height.toInt() {
    final iw = w + 1;
    raw = Float64List(w * h);
    _sums = [for (var c = 0; c < 3; c++) Float64List(iw * (h + 1))];
    for (var y = 0; y < h; y++) {
      final row = [0.0, 0.0, 0.0];
      for (var x = 0; x < w; x++) {
        final o = ((y0 + y) * page.width + x0 + x) * 4;
        for (var c = 0; c < 3; c++) {
          row[c] += page.rgba[o + c];
          _sums[c][(y + 1) * iw + x + 1] = _sums[c][y * iw + x + 1] + row[c];
        }
        raw[y * w + x] = (0.299 * page.rgba[o] + 0.587 * page.rgba[o + 1] + 0.114 * page.rgba[o + 2]) / 255;
      }
    }
    blur = Float64List(w * h);
    for (var i = 0; i < w * h; i++) {
      blur[i] = color(i % w, i ~/ w).luma;
    }
  }

  final InkBox window;
  final int x0, y0, w, h, r;
  late final Float64List raw;
  late final Float64List blur;
  late final List<Float64List> _sums;

  /// Blurred colour at window pixel ([x], [y]).
  ToneRgb color(int x, int y) {
    final ax = math.max(0, x - r), ay = math.max(0, y - r), bx = math.min(w, x + r + 1), by = math.min(h, y + r + 1);
    final iw = w + 1, n = math.max(1, (bx - ax) * (by - ay)) * 255.0;
    double s(int c) =>
        (_sums[c][by * iw + bx] - _sums[c][ay * iw + bx] - _sums[c][by * iw + ax] + _sums[c][ay * iw + ax]) / n;
    return ToneRgb(s(0), s(1), s(2));
  }
}

/// The blur radius: about the dot spacing of usual screentones at this text size.
int toneRadius(double lineHeight) => (lineHeight * 0.12).round().clamp(2, 6);

/// Halftone: pixels differ from their blurred surroundings by 0.06 or more on average (flat colour, gradients and
/// paper are below 0.03).
const toneTextureThreshold = 0.06;

double _median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

/// [rect] on the page in whole pixels, or null when nothing of it is on the page.
InkBox? _window(InkPixels page, InkBox rect) {
  final r = rect.intersect(page.bounds).integral();
  return r.width < 1 || r.height < 1 ? null : r;
}

/// Window pixels inside any of [rects] grown by [grow].
List<bool> _mask(List<InkBox> rects, double grow, ToneField f) {
  final m = List<bool>.filled(f.w * f.h, false);
  for (final rect in rects) {
    final b = rect.inset(-grow, -grow);
    final ya = math.max(0, (b.top - f.y0).toInt()), yb = math.min(f.h, (b.bottom - f.y0).ceil());
    final xa = math.max(0, (b.left - f.x0).toInt()), xb = math.min(f.w, (b.right - f.x0).ceil());
    for (var y = ya; y < yb; y++) {
      for (var x = xa; x < xb; x++) {
        m[y * f.w + x] = true;
      }
    }
  }
  return m;
}

/// The ring one line height (or [ringWidth]) wide around [text], other text left out ([obstacles] and [text] grown
/// 0.2 line heights), clipped to [within]; with [shape], only pixels whose point and the 4 points r + 1 px away left,
/// right, up and down are inside it (the blur never reaches the shape's outline).
class ToneSurroundings {
  const ToneSurroundings(this.texture, this.typical);

  /// Mean |pixel luma − blurred luma|.
  final double texture;

  /// Median |pixel luma − blurred luma|: high only when most pixels are dots, not for a few letters' edges.
  final double typical;
}

ToneSurroundings? toneSurroundings(
  InkPixels page,
  InkBox text,
  double lineHeight,
  List<InkBox> obstacles, {
  InkBox? within,
  bool Function(double x, double y)? shape,
  double? ringWidth,
}) {
  final grow = ringWidth ?? lineHeight;
  var ring = text.inset(-grow, -grow);
  if (within != null) ring = ring.intersect(within);
  if (ring.isEmpty) return null;
  final window = _window(page, ring);
  if (window == null) return null;
  final field = ToneField(page, window, toneRadius(lineHeight));
  final skip = _mask([...obstacles, text], lineHeight * 0.2, field);
  final r = field.r + 1.0;
  var total = 0.0;
  final deviations = <double>[];
  for (var i = 0; i < field.w * field.h; i++) {
    if (skip[i]) continue;
    if (shape != null) {
      final x = field.x0 + i % field.w + 0.5, y = field.y0 + i ~/ field.w + 0.5;
      if (!shape(x, y) || !shape(x - r, y) || !shape(x + r, y) || !shape(x, y - r) || !shape(x, y + r)) continue;
    }
    final d = (field.raw[i] - field.blur[i]).abs();
    total += d;
    deviations.add(d);
  }
  if (deviations.length < 40) return null;
  return ToneSurroundings(total / deviations.length, _median(deviations));
}

/// Whether the text's surroundings (a ring one line height wide, other text left out) are screentone.
bool toneTextured(InkPixels page, InkBox text, double lineHeight, List<InkBox> obstacles) =>
    (toneSurroundings(page, text, lineHeight, obstacles)?.texture ?? 0) >= toneTextureThreshold;

/// A closed balloon is plain inside (lettering item 22): the median |pixel − blurred| is under 0.01 in a ring of
/// min(line height, 16 px) around the text, inside the balloon and away from its outline. A "balloon" flooded in
/// screentone or shading is not one. Fewer than 40 pixels to measure counts as plain, unless the flood is no bigger
/// than the text grown a quarter line height: that is the text's own outline walling in a bit of tone, not a balloon.
bool tonePlainInside(
  InkPixels page,
  InkBox text,
  double lineHeight,
  List<InkBox> obstacles,
  InkBox balloon,
  bool Function(double x, double y) shape,
) {
  final ring = toneSurroundings(
    page,
    text,
    lineHeight,
    [...obstacles, text],
    within: balloon,
    shape: shape,
    ringWidth: math.min(lineHeight, 16),
  );
  // Too few pixels to measure counts as plain, except a flood hugging the text (item 22b): outlined letters on tone
  // wall in their own box, which the flood takes with ~3 px of outline.
  if (ring == null) return !toneWalledInText(text, balloon, lineHeight);
  return ring.typical < 0.01;
}

/// Whether [flood] is no bigger than [text] grown 0.25 line heights + 3 px each way (item 22b, iOS and Android
/// `isWalledInText`).
bool toneWalledInText(InkBox text, InkBox flood, double lineHeight) {
  final d = 0.25 * lineHeight + 3;
  return text.inset(-d, -d).contains(flood);
}

/// Smooth surroundings (paper, flat colour, soft gradients; item 22): the median |pixel − blurred| in a ring one line
/// height wide (other text left out) is under 0.01. A balloon outline or a few lines of art crossing it do not count.
bool toneSmooth(InkPixels page, InkBox text, double lineHeight, List<InkBox> obstacles) =>
    (toneSurroundings(page, text, lineHeight, obstacles)?.typical ?? 0) < 0.01;

/// The flat patch over text on tone or art with no caption box (item 22): the block's box grown 0.3 line heights,
/// then grown to hold every dark (luma < 0.35) or light (> 0.85) blob touching its 2 px edge band that is
/// letter-sized (at most 1.2 line heights each way), never more than one line height past the grown box. Its colour
/// is the median (by luma) blurred colour of a 0.3 line height ring around it (other text grown 0.2 L left out).
(InkBox, InkRgb)? tonePatch(InkPixels page, List<InkBox> lines, double lineHeight, List<InkBox> obstacles) {
  if (lines.isEmpty) return null;
  final bounds = page.bounds;
  final start = lines.reduce((a, b) => a.union(b)).inset(-lineHeight * 0.3, -lineHeight * 0.3).intersect(bounds);
  final limit = start.inset(-lineHeight, -lineHeight).intersect(bounds);
  final window = _window(page, limit.inset(-lineHeight, -lineHeight));
  if (window == null || start.isEmpty) return null;
  final field = ToneField(page, window, toneRadius(lineHeight));
  final w = field.w, h = field.h;
  // In window pixels.
  final local = InkBox(start.left - field.x0, start.top - field.y0, start.right - field.x0, start.bottom - field.y0);
  var grown = local;
  final seen = List<bool>.filled(w * h, false);
  final biggest = (lineHeight * 1.2).toInt();
  int ink(int i) => field.raw[i] < 0.35 ? 1 : (field.raw[i] > 0.85 ? 2 : 0);
  final y0 = math.max(0, local.top.toInt()), y1 = math.min(h - 1, local.bottom.toInt());
  final x0 = math.max(0, local.left.toInt()), x1 = math.min(w - 1, local.right.toInt());
  if (y0 < y1 && x0 < x1) {
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if (!(y < y0 + 2 || y > y1 - 2 || x < x0 + 2 || x > x1 - 2)) continue;
        final first = y * w + x;
        final kind = ink(first);
        if (kind == 0 || seen[first]) continue;
        final stack = [first];
        seen[first] = true;
        var minX = x, maxX = x, minY = y, maxY = y;
        var big = false;
        while (stack.isNotEmpty && !big) {
          final i = stack.removeLast();
          final cx = i % w, cy = i ~/ w;
          minX = math.min(minX, cx);
          maxX = math.max(maxX, cx);
          minY = math.min(minY, cy);
          maxY = math.max(maxY, cy);
          if (maxX - minX > biggest || maxY - minY > biggest) big = true;
          for (final (nx, ny) in [(cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)]) {
            if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
            final j = ny * w + nx;
            if (!seen[j] && ink(j) == kind) {
              seen[j] = true;
              stack.add(j);
            }
          }
        }
        if (!big) grown = grown.union(InkBox(minX.toDouble(), minY.toDouble(), maxX + 1.0, maxY + 1.0));
      }
    }
  }
  final bound = InkBox(limit.left - field.x0, limit.top - field.y0, limit.right - field.x0, limit.bottom - field.y0);
  final inner = grown.intersect(bound);
  // The colour around it.
  final ring = inner.inset(-lineHeight * 0.3, -lineHeight * 0.3);
  final skip = _mask(obstacles, lineHeight * 0.2, field);
  final samples = <ToneRgb>[];
  for (var y = math.max(0, ring.top.toInt()); y < math.min(h, ring.bottom.toInt()); y++) {
    for (var x = math.max(0, ring.left.toInt()); x < math.min(w, ring.right.toInt()); x++) {
      final px = x + 0.5, py = y + 0.5;
      final inside = px >= inner.left && px <= inner.right && py >= inner.top && py <= inner.bottom;
      if (!inside && !skip[y * w + x]) samples.add(field.color(x, y));
    }
  }
  if (samples.isEmpty) return null;
  samples.sort((a, b) => a.luma.compareTo(b.luma));
  final rect = InkBox(inner.left + field.x0, inner.top + field.y0, inner.right + field.x0, inner.bottom + field.y0);
  return (rect, samples[samples.length ~/ 2].rgb);
}

/// Paints [rect] in [colour] on [out] as one rounded rectangle (corner [radius]), its edge pixels blended by
/// coverage.
void tonePaintRounded(InkPixels out, InkBox rect, double radius, InkRgb colour) {
  final r = math.max(0.0, math.min(radius, math.min(rect.width, rect.height) / 2));
  final b = rect.intersect(out.bounds);
  for (var y = math.max(0, b.top.floor()); y < math.min(out.height, b.bottom.ceil()); y++) {
    for (var x = math.max(0, b.left.floor()); x < math.min(out.width, b.right.ceil()); x++) {
      // Coverage of the pixel (2 × 2 samples).
      var hits = 0;
      for (final (sx, sy) in const [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]) {
        final px = x + sx, py = y + sy;
        if (px < rect.left || px > rect.right || py < rect.top || py > rect.bottom) continue;
        final cx = px < rect.left + r ? rect.left + r : (px > rect.right - r ? rect.right - r : px);
        final cy = py < rect.top + r ? rect.top + r : (py > rect.bottom - r ? rect.bottom - r : py);
        if ((px - cx) * (px - cx) + (py - cy) * (py - cy) <= r * r) hits++;
      }
      if (hits == 0) continue;
      final a = hits / 4, o = (y * out.width + x) * 4;
      out.rgba[o] = (a * colour.r + (1 - a) * out.rgba[o]).round();
      out.rgba[o + 1] = (a * colour.g + (1 - a) * out.rgba[o + 1]).round();
      out.rgba[o + 2] = (a * colour.b + (1 - a) * out.rgba[o + 2]).round();
      out.rgba[o + 3] = 255;
    }
  }
}

/// Room for free text on smooth paper (item 22): from the text's box grown 15%, widen (4% of the text width per side
/// and step, up to twice its width) and then heighten (0.25 line heights per side and step, up to the text height
/// + 2 line heights) while the text does not fit at its starting size ([fits]) and each added strip is clear (every
/// pixel within 0.2 luma of the paper colour).
InkBox toneFreeRoom(InkPixels page, InkBox text, double lineHeight, bool Function(InkBox room) fits) {
  final bounds = page.bounds;
  var room = text.inset(-text.width * 0.075, -text.height * 0.075).intersect(bounds);
  if (fits(room)) return room;
  final paper = inkSampleFill(page, text).luma;
  bool clear(InkBox r) {
    if (r.left < 0 || r.top < 0 || r.right > page.width || r.bottom > page.height) return false;
    for (var y = r.top.toInt(); y < r.bottom.toInt(); y++) {
      for (var x = r.left.toInt(); x < r.right.toInt(); x++) {
        if ((page.at(x, y).luma - paper).abs() > 0.2) return false;
      }
    }
    return true;
  }

  while (room.width < text.width * 2 && !fits(room)) {
    final d = text.width * 0.04;
    if (!clear(InkBox(room.left - d, room.top, room.left, room.bottom)) ||
        !clear(InkBox(room.right, room.top, room.right + d, room.bottom))) {
      break;
    }
    room = room.inset(-d, 0);
  }
  while (room.height < text.height + lineHeight * 2 && !fits(room)) {
    final d = lineHeight * 0.25;
    if (!clear(InkBox(room.left, room.top - d, room.right, room.top)) ||
        !clear(InkBox(room.left, room.bottom, room.right, room.bottom + d))) {
      break;
    }
    room = room.inset(0, -d);
  }
  return room;
}

/// The straight-edged tone box around text on screentone (lettering item 19), in page pixels: each side moves out a
/// pixel at a time (left and right first, then top and bottom) while at least half of the new row or column (other
/// text left out) stays within 0.12 of the tone (followed slowly, 20% per step, so gradients are fine but the blurred
/// ramp of an edge is not). A side with no edge within 8 line heights of tone stops half a line height past the text;
/// with fewer than 3 real edges there is no box.
InkBox? toneCaptionBox(InkPixels page, InkBox text, double lineHeight, List<InkBox> obstacles) {
  if (lineHeight < 4 || !toneTextured(page, text, lineHeight, obstacles)) return null;
  final reach = math.max(lineHeight * 10, 200.0);
  final window = _window(page, text.inset(-reach, -reach));
  if (window == null) return null;
  final field = ToneField(page, window, toneRadius(lineHeight));
  final w = field.w, h = field.h;
  final skip = _mask([...obstacles, text], lineHeight * 0.4, field);
  final g = text.inset(-lineHeight * 0.3, -lineHeight * 0.3);
  final start = InkBox(g.left - field.x0, g.top - field.y0, g.right - field.x0, g.bottom - field.y0);
  // Inclusive bounds of the box so far: top, bottom, left, right.
  final side = [
    math.max(0, start.top.toInt()),
    math.min(h - 1, start.bottom.toInt()),
    math.max(0, start.left.toInt()),
    math.min(w - 1, start.right.toInt()),
  ];
  final initial = [...side];
  final limit = (lineHeight * 8).toInt();
  bool outward(int k) => k == 0 || k == 2;
  int extent(int k) => k < 2 ? h : w;
  (int, List<double>) values(int k, int c) {
    final out = <double>[];
    if (k < 2) {
      // Rows: only the outer fifth on each side, beside the text, so letters the OCR missed in the middle of the box
      // do not end it.
      final band = math.max(4, (side[3] - side[2] + 1) ~/ 5);
      var all = 0;
      for (var x = side[2]; x <= side[3]; x++) {
        if (!(x < side[2] + band || x > side[3] - band)) continue;
        all++;
        if (!skip[c * w + x]) out.add(field.blur[c * w + x]);
      }
      return (all, out);
    }
    for (var y = side[0]; y <= side[1]; y++) {
      if (!skip[y * w + c]) out.add(field.blur[y * w + c]);
    }
    return (side[1] - side[0] + 1, out);
  }

  // The tone next to the text (a half line height ring) is where every side starts from.
  final ring = <double>[];
  final around = start.inset(-lineHeight * 0.5, -lineHeight * 0.5);
  for (var y = math.max(0, around.top.toInt()); y < math.min(h, around.bottom.toInt()); y++) {
    for (var x = math.max(0, around.left.toInt()); x < math.min(w, around.right.toInt()); x++) {
      if (!skip[y * w + x]) ring.add(field.blur[y * w + x]);
    }
  }
  if (ring.length < 20) return null;
  final ref = List<double>.filled(4, _median(ring));
  final done = List<bool>.filled(4, false), edge = List<bool>.filled(4, false);
  final travelled = List<int>.filled(4, 0);
  // Left and right first (beside the text there is only tone), then top and bottom across the whole width, where
  // text the OCR missed is a small part of each row.
  for (final k in const [2, 3, 0, 1]) {
    bool passes(List<double> tone) => tone.where((v) => (v - ref[k]).abs() <= 0.12).length >= 0.5 * tone.length;
    while (!done[k]) {
      final next = side[k] + (outward(k) ? -1 : 1);
      if (next < 0 || next >= extent(k)) {
        done[k] = true;
        continue;
      }
      final (all, tone) = values(k, next);
      if (tone.length < 0.3 * all) {
        side[k] = next;
        continue;
      }
      if (!passes(tone)) {
        // Letters (and their outline) poking out of the OCR boxes fail a few rows: the box goes on when tone comes
        // back within 0.6 line heights.
        int? back;
        for (var d = 1; d <= math.max(1, (lineHeight * 0.6).toInt()); d++) {
          final c = next + (outward(k) ? -d : d);
          if (c < 0 || c >= extent(k)) break;
          final (va, vt) = values(k, c);
          if (vt.length >= 0.3 * va && passes(vt)) {
            back = d;
            break;
          }
        }
        if (back != null) {
          side[k] = next + (outward(k) ? -back : back);
          continue;
        }
        done[k] = true;
        edge[k] = true;
        continue;
      }
      side[k] = next;
      // Followed slowly: a gradient moves it, the blurred ramp of an edge does not.
      ref[k] = 0.8 * ref[k] + 0.2 * _median(tone);
      travelled[k]++;
      if (travelled[k] > limit) done[k] = true;
    }
    if (!edge[k]) {
      final half = (lineHeight * 0.5).toInt();
      side[k] = math.min(math.max(0, initial[k] + (outward(k) ? -half : half)), extent(k) - 1);
    }
  }
  // Only a box with all four edges found counts (a box guessed on fewer sides let old letters show; item 22).
  if (edge.contains(false)) return null;
  return InkBox(
    field.x0 + side[2].toDouble(),
    field.y0 + side[0].toDouble(),
    field.x0 + side[3] + 1.0,
    field.y0 + side[1] + 1.0,
  ).intersect(page.bounds);
}

/// What [toneCover] laid down: the tone at the middle of the text, which sets the letters' colours (item 22).
class ToneCover {
  const ToneCover(this.background);

  final InkRgb background;
}

/// Covers text on screentone (lettering item 20), writing into [out]: the tone colour of each row (median of the
/// blurred tone around the text in that row, smoothed over half a line height up and down) is laid flat, with a 2 px
/// soft edge, over the whole caption box (text the OCR missed in it too). Null when no row has tone to sample.
ToneCover? toneCover(
  InkPixels page,
  InkPixels out, {
  required List<InkBox> lines,
  required InkBox caption,
  required double lineHeight,
  List<InkBox> obstacles = const [],
}) {
  if (lines.isEmpty) return null;
  final text = lines.reduce((a, b) => a.union(b));
  final window = _window(page, caption.union(text).inset(-lineHeight, -lineHeight));
  if (window == null) return null;
  final field = ToneField(page, window, toneRadius(lineHeight));
  final w = field.w, h = field.h;
  final halo = _mask(lines, lineHeight * 0.2, field);
  final others = _mask(obstacles, lineHeight * 0.2, field);
  final inBox = _mask([caption.inset(2, 2)], 0, field);
  // Tone per row.
  final rows = List<ToneRgb?>.filled(h, null);
  for (var y = 0; y < h; y++) {
    final samples = <ToneRgb>[];
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (halo[i] || others[i] || !inBox[i]) continue;
      samples.add(field.color(x, y));
    }
    if (samples.length >= 4) {
      samples.sort((a, b) => a.luma.compareTo(b.luma));
      rows[y] = samples[samples.length ~/ 2];
    }
  }
  final any = rows.indexWhere((r) => r != null);
  if (any < 0) return null;
  // A row without samples takes the nearest one above (rows before the first take the first).
  final filled = List<ToneRgb>.filled(h, rows[any]!);
  var last = rows[any]!;
  for (var y = 0; y < h; y++) {
    final r = rows[y];
    if (r != null) last = r;
    filled[y] = last;
  }
  final span = math.max(2 * field.r, lineHeight ~/ 2);
  final tone = [
    for (var y = 0; y < h; y++)
      () {
        final lo = math.max(0, y - span), hi = math.min(h - 1, y + span);
        var sum = const ToneRgb(0, 0, 0);
        for (var k = lo; k <= hi; k++) {
          sum = sum + filled[k];
        }
        return sum / (hi - lo + 1).toDouble();
      }(),
  ];
  // The whole box (inset 2 px) is covered.
  final area = inBox;
  // A soft edge: full inside, two thirds and one third in the two pixel rings outside.
  final alpha = [for (final a in area) a ? 1.0 : 0.0];
  var reached = area;
  for (var step = 1; step <= 2; step++) {
    final next = toneDilate(reached, w, h, 1);
    for (var i = 0; i < w * h; i++) {
      if (next[i] && !reached[i]) alpha[i] = 1 - step / 3;
    }
    reached = next;
  }
  for (var i = 0; i < w * h; i++) {
    final a = alpha[i];
    if (a <= 0) continue;
    final t = tone[i ~/ w];
    final o = ((field.y0 + i ~/ w) * page.width + field.x0 + i % w) * 4;
    final c = [t.r, t.g, t.b];
    for (var k = 0; k < 3; k++) {
      out.rgba[o + k] = (a * c[k] * 255 + (1 - a) * page.rgba[o + k]).round().clamp(0, 255);
    }
    out.rgba[o + 3] = 255;
  }
  return ToneCover(tone[h ~/ 2].rgb);
}

/// [m] grown by [n] pixels (a square).
List<bool> toneDilate(List<bool> m, int w, int h, int n) {
  if (n <= 0) return m;
  final out = [...m];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!m[y * w + x]) continue;
      for (var yy = math.max(0, y - n); yy <= math.min(h - 1, y + n); yy++) {
        for (var xx = math.max(0, x - n); xx <= math.min(w - 1, x + n); xx++) {
          out[yy * w + xx] = true;
        }
      }
    }
  }
  return out;
}
