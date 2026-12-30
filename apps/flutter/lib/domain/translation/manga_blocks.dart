/// Lettering rules that come after `mangaBalloons`: one block per caption (OCR lines of one caption joined again) and
/// the fit of a block into its room (docs/translation-engine.md, Manga and comics; lettering items 18 to 21).
library;

import 'dart:math' as math;

import 'layout.dart';
import 'segments.dart';

/// A rectangle, origin top left (page pixels or normalised, as the caller uses it).
class TranslationBox {
  const TranslationBox(this.x, this.y, this.w, this.h);

  final double x, y, w, h;

  double get maxX => x + w;
  double get maxY => y + h;
  double get midX => x + w / 2;
  double get midY => y + h / 2;
  double get area => math.max(0.0, w) * math.max(0.0, h);

  double overlap(TranslationBox o) =>
      math.max(0.0, math.min(maxX, o.maxX) - math.max(x, o.x)) *
      math.max(0.0, math.min(maxY, o.maxY) - math.max(y, o.y));

  bool contains(double px, double py) => px >= x && px <= maxX && py >= y && py <= maxY;

  @override
  bool operator ==(Object other) =>
      other is TranslationBox && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'TranslationBox($x, $y, $w, $h)';
}

/// The size and lines [mangaFitBlock] chose.
class TranslationBlockFit {
  const TranslationBlockFit(this.size, this.lines, {required this.overflow});

  final double size;
  final List<String> lines;

  /// Even the smallest size did not fit: the caller clips to the room.
  final bool overflow;
}

/// Lines of one caption: heights within 30%, at most this many line heights apart.
const mangaBlockHeightTolerance = 0.3;
const mangaBlockGap = 1.2;

/// Centres or left edges this close (share of the wider line) are aligned.
const mangaBlockAlign = 0.2;

/// Free text's room: its box grown by this share of its width and height.
const mangaFreeTextGrowth = 0.15;

/// Caption room: the box inset by this many line heights (at least 2 px).
const mangaCaptionInset = 0.25;

/// The smallest size, as a share of the original line height.
const mangaMinSizeShare = 0.45;

final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Whether line [b] (below) carries on the paragraph of line [a] (above), in page pixels: similar height (lines with
/// no letters or digits, such as "…", skip that test), a vertical gap under 1.2 line heights, and centres, left edges
/// or spans that line up. Two lines whose left and right edges both jump the same way (centred text moving into
/// another lobe of a joined balloon, item 13b) never do.
bool mangaContinuesBlock(TranslationBox a, String aText, TranslationBox b, String bText) {
  final ha = a.h, hb = b.h;
  if (ha <= 0 || hb <= 0 || a.w <= 0 || b.w <= 0) return false;
  if (_letterOrDigit.hasMatch(aText) &&
      _letterOrDigit.hasMatch(bText) &&
      (ha - hb).abs() > mangaBlockHeightTolerance * math.max(ha, hb)) {
    return false;
  }
  final gap = b.y - a.maxY;
  if (gap > mangaBlockGap * math.max(ha, hb) || gap < -0.5 * math.min(ha, hb)) return false;
  final wide = math.max(a.w, b.w);
  final left = b.x - a.x, right = b.maxX - a.maxX;
  if ((left > 0.15 * wide && right > 0.15 * wide) || (left < -0.15 * wide && right < -0.15 * wide)) return false;
  final centred = (b.midX - a.midX).abs() <= mangaBlockAlign * wide;
  final leftAligned = left.abs() <= mangaBlockAlign * wide;
  final spans = math.min(a.maxX, b.maxX) - math.max(a.x, b.x) >= 0.5 * math.min(a.w, b.w);
  return centred || leftAligned || spans;
}

/// Two lines are in the same enclosing region (closed balloon or caption box): both have none, their regions overlap
/// by more than half of the smaller, or the one without a region has its centre in the other's.
bool mangaSameRegion(TranslationBox a, TranslationBox? ra, TranslationBox b, TranslationBox? rb) {
  if (ra == null && rb == null) return true;
  if (ra != null && rb != null) return ra.overlap(rb) > 0.5 * math.min(ra.area, rb.area);
  if (ra != null) return ra.contains(b.midX, b.midY);
  return rb!.contains(a.midX, a.midY);
}

/// Joins blocks that are one caption split by the OCR (item 18): the lowest line of the upper block and the highest
/// line of the lower one pass [mangaContinuesBlock] and [mangaSameRegion]. [regions] are per page line index,
/// normalised like the lines. Vertical (CJK column) blocks are left alone. Unchanged input is returned as is.
List<TranslationBalloon> mangaMergeBlocks(
  List<TranslationBalloon> balloons,
  TranslationPage page,
  Map<int, TranslationBox> regions,
  TranslationReadingMode mode,
) {
  final pw = page.width, ph = page.height;
  TranslationBox px(int i) {
    final l = page.lines[i];
    return TranslationBox(l.x * pw, l.y * ph, l.w * pw, l.h * ph);
  }

  TranslationBox? region(int i) {
    final r = regions[i];
    return r == null ? null : TranslationBox(r.x * pw, r.y * ph, r.w * pw, r.h * ph);
  }

  bool valid(int k) => k >= 0 && k < page.lines.length;
  final blocks = [...balloons];
  var merged = false;
  var changed = true;
  while (changed) {
    changed = false;
    search:
    for (var i = 0; i < blocks.length; i++) {
      for (var j = 0; j < blocks.length; j++) {
        if (i == j || blocks[i].vertical || blocks[j].vertical) continue;
        final upper = blocks[i], lower = blocks[j];
        if (!(upper.y < lower.y || (upper.y == lower.y && i < j))) continue;
        final up = upper.lines.where(valid).toList(), down = lower.lines.where(valid).toList();
        if (up.isEmpty || down.isEmpty) continue;
        final a = up.reduce((p, q) => px(q).maxY > px(p).maxY ? q : p);
        final b = down.reduce((p, q) => px(q).y < px(p).y ? q : p);
        if (!mangaContinuesBlock(px(a), page.lines[a].text, px(b), page.lines[b].text) ||
            !mangaSameRegion(px(a), region(a), px(b), region(b))) {
          continue;
        }
        blocks[i] = mangaBlock(
          [
            for (final k in [...up, ...down]) (k, page.lines[k]),
          ],
          pw,
          ph,
        );
        blocks.removeAt(j);
        merged = true;
        changed = true;
        break search;
      }
    }
  }
  return merged ? mangaInReadingOrder(blocks, mode) : balloons;
}

/// Where a block on a box, tone or art is lettered (item 19): the caption box inset by a quarter line height, never
/// smaller than the text itself inside it; with no box, the text's own box grown by 15%.
TranslationBox mangaLetteringRoom(TranslationBox text, TranslationBox? caption, double lineHeight) {
  final c = caption;
  if (c == null) {
    final gw = text.w * mangaFreeTextGrowth, gh = text.h * mangaFreeTextGrowth;
    return TranslationBox(text.x - gw / 2, text.y - gh / 2, text.w + gw, text.h + gh);
  }
  final d = math.max(2.0, mangaCaptionInset * lineHeight);
  final inset = TranslationBox(c.x + d, c.y + d, math.max(0.0, c.w - 2 * d), math.max(0.0, c.h - 2 * d));
  final x0 = math.max(c.x, math.min(inset.x, text.x)), y0 = math.max(c.y, math.min(inset.y, text.y));
  final x1 = math.min(c.maxX, math.max(inset.maxX, text.maxX)), y1 = math.min(c.maxY, math.max(inset.maxY, text.maxY));
  return TranslationBox(x0, y0, math.max(0.0, x1 - x0), math.max(0.0, y1 - y0));
}

/// One size for the whole block (items 19, 21): start at the original line height (or the reader's fixed size), wrap
/// by the real width ([measure] of a line at a size), and shrink 3% at a time, re-wrapping, until the lines fit
/// [width] × [height] at [spacing] × size each. Never below 0.45 × the original line height: then `overflow`.
TranslationBlockFit mangaFitBlock(
  String text, {
  required double width,
  required double height,
  required double lineHeight,
  double? fixedSize,
  double spacing = 1.12,
  required double Function(String line, double size) measure,
}) {
  final target = math.max(1.0, fixedSize ?? lineHeight);
  final smallest = math.min(target, math.max(1.0, mangaMinSizeShare * lineHeight));
  var size = target;
  while (true) {
    final lines = mangaWrapMeasured(text, width: width, size: size, measure: measure);
    if (lines != null && lines.length * size * spacing <= height + 1e-9) {
      return TranslationBlockFit(size, lines, overflow: false);
    }
    if (size <= smallest) break;
    size = math.max(smallest, size - math.max(0.5, size * 0.03));
  }
  final lines = mangaWrapMeasured(text, width: width, size: smallest, measure: measure, cut: true) ?? [text];
  return TranslationBlockFit(smallest, lines, overflow: true);
}

/// Greedy wrap by measured width; null when a word is wider than the line (unless [cut], then it stands alone). Text
/// without spaces in CJK breaks between any two characters.
List<String>? mangaWrapMeasured(
  String text, {
  required double width,
  required double size,
  required double Function(String line, double size) measure,
  bool cut = false,
}) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final para = translationTrim(raw);
    if (para.isEmpty) continue;
    final cjk = !para.contains(' ') && para.runes.any(isCjkCodePoint);
    final words = cjk
        ? [for (final r in para.runes) String.fromCharCode(r)]
        : para.split(' ').where((w) => w.isNotEmpty).toList();
    final joiner = cjk ? '' : ' ';
    var current = '';
    for (final word in words) {
      final candidate = current.isEmpty ? word : '$current$joiner$word';
      if (measure(candidate, size) <= width + 1e-9) {
        current = candidate;
        continue;
      }
      if (current.isNotEmpty) out.add(current);
      if (measure(word, size) > width + 1e-9 && !cut) return null;
      current = word;
    }
    if (current.isNotEmpty) out.add(current);
  }
  return out;
}
