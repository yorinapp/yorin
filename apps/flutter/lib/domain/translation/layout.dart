// Novel blocks to segments with the "translate ahead" window, and manga pages: OCR lines to balloons in reading order
// and lettering fit. Contract: contracts/fixtures/translation/README.md, "Books" and "Manga and comics".
import 'segments.dart';

/// The fields of a shared-reader block (`shared/novel-reader`, `sanitize.ts`) the translator needs.
class TranslationBookBlock {
  const TranslationBookBlock(this.index, this.tag, this.text, this.html);
  final int index;
  final String tag;
  final String text;
  final String html;
}

/// One entry per block; [segment] is null for images, rules and empty blocks (they stay as they are).
class TranslationBookSegment {
  const TranslationBookSegment(this.index, this.segment);
  final int index;
  final TranslationSegment? segment;
}

const translationBooksDefaultAhead = 3;

bool _translatable(TranslationBookBlock b) => b.tag != 'img' && b.tag != 'hr' && translationTrim(b.text).isNotEmpty;

List<TranslationBookSegment> bookSegments(List<TranslationBookBlock> blocks) => [
  for (final b in blocks)
    TranslationBookSegment(b.index, () {
      if (!_translatable(b)) return null;
      final s = protectSegment(b.html, TranslationFormat.html);
      return s.text.isEmpty ? null : s;
    }()),
];

/// The blocks to translate now: the current one and [k] ahead, minus those already [done].
List<int> bookAheadWindow(List<TranslationBookBlock> blocks, int position, Set<int> done, int k) => blocks
    .where((b) => _translatable(b) && b.index >= position)
    .take(1 + k)
    .map((b) => b.index)
    .where((i) => !done.contains(i))
    .toList();

/// An OCR line box, normalised 0…1 with the origin top left.
class TranslationOcrLine {
  const TranslationOcrLine(this.x, this.y, this.w, this.h, this.text, this.confidence);
  final double x, y, w, h;
  final String text;
  final double confidence;
}

class TranslationPage {
  const TranslationPage(this.width, this.height, this.lines);
  final double width, height;
  final List<TranslationOcrLine> lines;
}

/// `manga` reads right to left, `comic` left to right, `webtoon` top to bottom.
enum TranslationReadingMode { manga, comic, webtoon }

class TranslationBalloon {
  const TranslationBalloon(this.id, this.x, this.y, this.w, this.h, this.lines, this.text, this.vertical);

  /// 1… in reading order.
  final int id;
  final double x, y, w, h;

  /// Indices into [TranslationPage.lines], in reading order inside the balloon.
  final List<int> lines;
  final String text;
  final bool vertical;

  TranslationBalloon withId(int id) => TranslationBalloon(id, x, y, w, h, lines, text, vertical);
}

const translationMangaMinConfidence = 0.5;
const translationMangaGapFactor = 1.0;

bool isCjkCodePoint(int c) =>
    (c >= 0x3000 && c <= 0x30FF) ||
    (c >= 0x3400 && c <= 0x4DBF) ||
    (c >= 0x4E00 && c <= 0x9FFF) ||
    (c >= 0xFF00 && c <= 0xFFEF);

bool isRtlCodePoint(int c) =>
    (c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFE);

/// Dart's `List.sort` is not stable; equal elements keep their order here.
List<T> _stableSorted<T>(List<T> a, int Function(T, T) compare) {
  final indexed = [for (var i = 0; i < a.length; i++) (i, a[i])];
  indexed.sort((x, y) {
    final c = compare(x.$2, y.$2);
    return c != 0 ? c : x.$1.compareTo(y.$1);
  });
  return [for (final e in indexed) e.$2];
}

double _min(double a, double b) => a < b ? a : b;
double _max(double a, double b) => a > b ? a : b;

List<TranslationBalloon> mangaBalloons(
  TranslationPage page,
  TranslationReadingMode mode, {
  double minConfidence = translationMangaMinConfidence,
  double gapFactor = translationMangaGapFactor,
}) {
  final pw = page.width;
  final ph = page.height;
  final lines = <(int, TranslationOcrLine)>[
    for (var i = 0; i < page.lines.length; i++)
      if (page.lines[i].confidence >= minConfidence && translationTrim(page.lines[i].text).isNotEmpty)
        (i, page.lines[i]),
  ];
  final n = lines.length;
  double thick(TranslationOcrLine l) => _min(l.w * pw, l.h * ph);
  final par = List<int>.generate(n, (i) => i);
  int find(int x) {
    while (par[x] != x) {
      par[x] = par[par[x]];
      x = par[x];
    }
    return x;
  }

  for (var a = 0; a < n; a++) {
    for (var b = a + 1; b < n; b++) {
      final la = lines[a].$2;
      final lb = lines[b].$2;
      final dx = _max(0, _max(la.x * pw, lb.x * pw) - _min((la.x + la.w) * pw, (lb.x + lb.w) * pw));
      final dy = _max(0, _max(la.y * ph, lb.y * ph) - _min((la.y + la.h) * ph, (lb.y + lb.h) * ph));
      final t = gapFactor * _min(thick(la), thick(lb));
      if (dx <= t && dy <= t) {
        final ra = find(a);
        final rb = find(b);
        if (ra != rb) par[ra > rb ? ra : rb] = ra < rb ? ra : rb;
      }
    }
  }
  final groups = <int, List<(int, TranslationOcrLine)>>{};
  for (var k = 0; k < n; k++) {
    groups.putIfAbsent(find(k), () => []).add(lines[k]);
  }
  return mangaInReadingOrder([for (final g in groups.values) mangaBlock(g, pw, ph)], mode);
}

/// One balloon from its lines (page line index and line): reading order inside, joined text and bounds.
TranslationBalloon mangaBlock(List<(int, TranslationOcrLine)> group, double pw, double ph) {
  final tall = group.where((e) => e.$2.h * ph > e.$2.w * pw).length;
  final vertical = tall * 2 > group.length;
  final g = _stableSorted(group, (a, b) {
    final ca = a.$2.x + a.$2.w / 2;
    final cb = b.$2.x + b.$2.w / 2;
    if (vertical) {
      if (ca != cb) return cb.compareTo(ca);
      if (a.$2.y != b.$2.y) return a.$2.y.compareTo(b.$2.y);
    } else {
      if (a.$2.y != b.$2.y) return a.$2.y.compareTo(b.$2.y);
      if (ca != cb) return ca.compareTo(cb);
    }
    return a.$1.compareTo(b.$1);
  });
  final text = <int>[];
  for (final e in g) {
    final t = translationTrim(e.$2.text).runes.toList();
    if (text.isNotEmpty && t.isNotEmpty && !(isCjkCodePoint(text.last) && isCjkCodePoint(t.first))) text.add(0x20);
    text.addAll(t);
  }
  final x0 = g.map((e) => e.$2.x).reduce(_min);
  final y0 = g.map((e) => e.$2.y).reduce(_min);
  final x1 = g.map((e) => e.$2.x + e.$2.w).reduce(_max);
  final y1 = g.map((e) => e.$2.y + e.$2.h).reduce(_max);
  return TranslationBalloon(0, x0, y0, x1 - x0, y1 - y0, [for (final e in g) e.$1], String.fromCharCodes(text), vertical);
}

/// Balloons sorted top to bottom, rows right to left (manga) or left to right (comic); ids 1… in that order.
List<TranslationBalloon> mangaInReadingOrder(List<TranslationBalloon> balloons, TranslationReadingMode mode) {
  double cx(TranslationBalloon b) => b.x + b.w / 2;
  var out = _stableSorted(balloons, (a, b) => a.y != b.y ? a.y.compareTo(b.y) : cx(a).compareTo(cx(b)));
  if (mode != TranslationReadingMode.webtoon) {
    final rows = <List<TranslationBalloon>>[];
    for (final b in out) {
      if (rows.isNotEmpty && b.y < rows.last.first.y + rows.last.first.h / 2) {
        rows.last.add(b);
      } else {
        rows.add([b]);
      }
    }
    out = [
      for (final row in rows)
        ..._stableSorted(
          row,
          (a, b) => mode == TranslationReadingMode.manga ? cx(b).compareTo(cx(a)) : cx(a).compareTo(cx(b)),
        ),
    ];
  }
  return [for (var k = 0; k < out.length; k++) out[k].withId(k + 1)];
}

class TranslationFitInput {
  const TranslationFitInput({
    required this.width,
    required this.height,
    required this.text,
    required this.charWidthRatio,
    required this.lineHeight,
    required this.padding,
    required this.minSize,
    required this.maxSize,
  });

  final double width, height;
  final String text;
  final double charWidthRatio, lineHeight, padding;
  final int minSize, maxSize;
}

class TranslationFitResult {
  const TranslationFitResult(this.fontSize, this.lines, this.overflow, this.rtl);
  final int fontSize;
  final List<String> lines;
  final bool overflow;
  final bool rtl;
}

/// Greedy word wrap at [maxChars] code points; words longer than that are cut.
List<String> wrapForLettering(String text, int maxChars) {
  final lines = <String>[];
  for (final raw in text.split('\n')) {
    final para = translationTrim(raw);
    if (para.isEmpty) continue;
    final words = para.contains(' ') ? para.split(' ').where((w) => w.isNotEmpty).toList() : [para];
    var cur = <int>[];
    for (final word in words) {
      var w = word.runes.toList();
      if (w.length > maxChars) {
        if (cur.isNotEmpty) lines.add(String.fromCharCodes(cur));
        while (w.length > maxChars) {
          lines.add(String.fromCharCodes(w, 0, maxChars));
          w = w.sublist(maxChars);
        }
        cur = w;
        continue;
      }
      if (cur.isEmpty) {
        cur = w;
      } else if (cur.length + 1 + w.length <= maxChars) {
        cur = [...cur, 0x20, ...w];
      } else {
        lines.add(String.fromCharCodes(cur));
        cur = w;
      }
    }
    if (cur.isNotEmpty) lines.add(String.fromCharCodes(cur));
  }
  return lines;
}

TranslationFitResult fitLettering(TranslationFitInput c) {
  final iw = c.width * (1 - 2 * c.padding);
  final ih = c.height * (1 - 2 * c.padding);
  final rtl = c.text.runes.any(isRtlCodePoint);
  double maxChars(int size) => (iw / (size * c.charWidthRatio) + 1e-9).floorToDouble();
  for (var size = c.maxSize; size >= c.minSize; size--) {
    final m = maxChars(size);
    if (m >= 1) {
      final lines = wrapForLettering(c.text, m.toInt());
      if (lines.length * size * c.lineHeight <= ih + 1e-9) return TranslationFitResult(size, lines, false, rtl);
    }
  }
  final m = maxChars(c.minSize);
  return TranslationFitResult(c.minSize, wrapForLettering(c.text, m < 1 ? 1 : m.toInt()), true, rtl);
}
