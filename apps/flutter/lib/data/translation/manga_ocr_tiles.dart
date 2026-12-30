/// Reading tall webtoon pages in tiles (docs/translation-engine.md, Manga and comics). A recogniser scales a big
/// picture down before reading it, so on a whole strip, many times taller than wide, every balloon is too small to be
/// found. Tall pages are read in overlapping tiles about 1.5 × as tall as wide, and the boxes mapped back to the page.
library;

import 'dart:math' as math;

import '../../domain/translation/layout.dart';

/// The tiles of a [width] × [height] page as (top, height) in pixels: one tile (the whole page) unless the page is
/// more than 1.25 × a tile tall; then tiles 1.5 × as tall as wide, overlapping by a fifth.
List<(int, int)> mangaOcrTiles(int width, int height) {
  final tile = math.max(1, (width * 1.5).toInt());
  if (height <= tile * 5 ~/ 4) return [(0, height)];
  final step = tile - tile ~/ 5;
  final out = <(int, int)>[];
  for (var top = 0; top < height; top += step) {
    final h = math.min(tile, height - top);
    out.add((top, h));
    if (top + h >= height) break;
  }
  return out;
}

/// Intersection over the smaller box, so a line cut by a tile edge still matches its whole copy.
double mangaOcrShared(TranslationOcrLine a, TranslationOcrLine b) {
  final w = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x);
  final h = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y);
  if (w <= 0 || h <= 0) return 0;
  return w * h / math.max(1e-9, math.min(a.w * a.h, b.w * b.h));
}

/// The lines of all tiles (each already in page coordinates, in tile order) as one list. A line in an overlap is read
/// by two tiles: the later copy is dropped when it shares more than 40% with a line of an EARLIER tile. Lines of the
/// same tile are never dropped (two close lines of one balloon overlap a little).
List<TranslationOcrLine> mangaJoinTiles(List<List<TranslationOcrLine>> tiles) {
  final out = <TranslationOcrLine>[];
  for (final tile in tiles) {
    final earlier = out.length;
    for (final line in tile) {
      var seen = false;
      for (var i = 0; i < earlier && !seen; i++) {
        seen = mangaOcrShared(out[i], line) > 0.4;
      }
      if (!seen) out.add(line);
    }
  }
  return out;
}
