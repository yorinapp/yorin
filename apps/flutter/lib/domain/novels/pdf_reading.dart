/// The rules around the PDF reader as plain functions. Port of `apps/desktop/src/lib/novels/pdf.ts` (the reference
/// for the look and the numbers): fit and zoom, spreads, margin cropping, themes, the status line and the outline. A
/// PDF is one chapter; the locator is `{"chapter": <id>, "page": <0-based page>}` and the progress
/// `(page + 1) / total`.
///
/// Rendering, the outline and text search come from a PDF engine behind [PdfDocumentSource] (not in this folder: the
/// reader feature wires one in, see PORT_INVENTORY P19b).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'text_fold.dart';
import '../../l10n/l10n.dart';

/// What the PDF reader needs of a PDF engine. The reader feature implements it over its renderer (pdfium or the
/// platform's own); this folder stays pure Dart.
abstract interface class PdfDocumentSource {
  /// Number of pages (0 for an unreadable file).
  int get pageCount;

  /// The size of page [index] in PDF points (0-based).
  Future<PdfPageSize> pageSize(int index);

  /// Renders page [index] to RGBA (4 bytes a pixel) at [scale] screen points per PDF point.
  Future<PdfRenderedPage> render(int index, {required double scale});

  /// The document outline as the engine gives it.
  Future<List<PdfRawOutline>> outline();

  /// The 0-based pages whose text contains [query] (case and accents ignored), in page order.
  Future<List<int>> search(String query);

  /// Where [query] (case and accents ignored) appears on page [index]: one rectangle a line of each match, as
  /// fractions of the page with the origin at its top left (PDFKit's `highlightedSelections`).
  Future<List<PdfRect>> matchRects(int index, String query);

  Future<void> close();
}

class PdfPageSize {
  const PdfPageSize(this.width, this.height);
  final double width;
  final double height;

  @override
  bool operator ==(Object other) => other is PdfPageSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);
}

class PdfRenderedPage {
  const PdfRenderedPage({required this.rgba, required this.width, required this.height});
  final Uint8List rgba;
  final int width;
  final int height;
}

enum PdfFit { width, page, custom }

enum PdfLayout { paged, scroll }

enum PdfSpread { auto, off, on }

enum PdfTheme {
  paper('#FBF8F1', '#1E1F55', 0, 0),
  sepia('#F2E6CF', '#3B2E1E', 0, 0.38),
  night('#17131F', '#E9DFCB', 0.9, 0),
  black('#000000', '#C9C6B4', 1, 0);

  const PdfTheme(this.deskBg, this.deskFg, this.invertStrength, this.warmth);

  /// The desk and ink colours (`#RRGGBB`), the web reader's own.
  final String deskBg;
  final String deskFg;

  /// How much the page keeps of its own white when inverted (Night keeps a little light: 0.9 of the way).
  final double invertStrength;

  /// Sepia warms the page; strength 0 for the others.
  final double warmth;

  /// Night and Black turn the page bitmap inside out and the hue back, so photos stay plausible.
  bool get inverts => this == night || this == black;
}

class PdfSize {
  const PdfSize(this.width, this.height);
  final double width;
  final double height;
}

/// A part of a page as fractions of its width and height, measured from the top left.
class PdfRect {
  const PdfRect(this.x0, this.y0, this.x1, this.y1);
  final double x0;
  final double y0;
  final double x1;
  final double y1;

  static const full = PdfRect(0, 0, 1, 1);

  @override
  bool operator ==(Object other) => other is PdfRect && other.x0 == x0 && other.y0 == y0 && other.x1 == x1 && other.y1 == y1;

  @override
  int get hashCode => Object.hash(x0, y0, x1, y1);
}

class PdfBox {
  const PdfBox(this.x, this.y, this.width, this.height);
  final double x;
  final double y;
  final double width;
  final double height;
}

/// What is remembered for one book: how it fits and the zoom used when the fit is custom.
class PdfBookPrefs {
  PdfBookPrefs({this.fit = PdfFit.page, double zoom = 1}) : zoom = PdfReading.clampZoom(zoom);
  final PdfFit fit;
  final double zoom;

  /// Whatever was saved (null, bad JSON, odd values) gives a usable value; the default is the whole page.
  factory PdfBookPrefs.decode(String? json) {
    final object = _object(json);
    if (object == null) return PdfBookPrefs();
    final fitName = object['fit'];
    final fit = PdfFit.values.where((f) => f.name == fitName).firstOrNull ?? PdfFit.page;
    final z = object['zoom'];
    final zoom = z is num && z.isFinite ? z.toDouble() : 1.0;
    return PdfBookPrefs(fit: fit, zoom: zoom);
  }

  String get json => jsonEncode({'fit': fit.name, 'zoom': zoom});

  @override
  bool operator ==(Object other) => other is PdfBookPrefs && other.fit == fit && other.zoom == zoom;

  @override
  int get hashCode => Object.hash(fit, zoom);
}

Map<String, dynamic>? _object(String? json) {
  if (json == null) return null;
  try {
    final v = jsonDecode(json);
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}

/// How every PDF is shown (the same for all books).
class PdfViewPrefs {
  const PdfViewPrefs({
    this.layout = PdfLayout.paged,
    this.spread = PdfSpread.auto,
    this.coverAlone = true,
    this.theme = PdfTheme.paper,
    this.brightness = 1.0,
    this.crop = false,
  });

  final PdfLayout layout;
  final PdfSpread spread;

  /// Page 1 stays alone, so the pairs fall as in a printed book.
  final bool coverAlone;
  final PdfTheme theme;

  /// 0.5 to 1.2; 1 leaves the page as it is.
  final double brightness;

  /// Trim blank margins.
  final bool crop;

  factory PdfViewPrefs.decode(String? json) {
    final o = _object(json);
    if (o == null) return const PdfViewPrefs();
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    final b = o['brightness'];
    return PdfViewPrefs(
      layout: pick(PdfLayout.values, o['layout'], PdfLayout.paged),
      spread: pick(PdfSpread.values, o['spread'], PdfSpread.auto),
      coverAlone: o['coverAlone'] is bool ? o['coverAlone'] as bool : true,
      theme: pick(PdfTheme.values, o['theme'], PdfTheme.paper),
      brightness: PdfReading.clampBrightness(b is num ? b.toDouble() : 1),
      crop: o['crop'] is bool ? o['crop'] as bool : false,
    );
  }

  PdfViewPrefs copyWith({
    PdfLayout? layout,
    PdfSpread? spread,
    bool? coverAlone,
    PdfTheme? theme,
    double? brightness,
    bool? crop,
  }) =>
      PdfViewPrefs(
        layout: layout ?? this.layout,
        spread: spread ?? this.spread,
        coverAlone: coverAlone ?? this.coverAlone,
        theme: theme ?? this.theme,
        brightness: brightness ?? this.brightness,
        crop: crop ?? this.crop,
      );

  String get json => jsonEncode({
        'brightness': brightness,
        'coverAlone': coverAlone,
        'crop': crop,
        'layout': layout.name,
        'spread': spread.name,
        'theme': theme.name,
      });

  @override
  bool operator ==(Object other) =>
      other is PdfViewPrefs &&
      other.layout == layout &&
      other.spread == spread &&
      other.coverAlone == coverAlone &&
      other.theme == theme &&
      other.brightness == brightness &&
      other.crop == crop;

  @override
  int get hashCode => Object.hash(layout, spread, coverAlone, theme, brightness, crop);
}

/// An outline node as the engine gives it: a title, the page it points to (0-based, null without one), children.
class PdfRawOutline {
  const PdfRawOutline({required this.title, this.page, this.children = const []});
  final String title;
  final int? page;
  final List<PdfRawOutline> children;
}

class PdfOutlineEntry {
  const PdfOutlineEntry({required this.title, required this.page, required this.depth, required this.id});
  final String title;

  /// 0-based page index.
  final int page;
  final int depth;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is PdfOutlineEntry && other.title == title && other.page == page && other.depth == depth && other.id == id;

  @override
  int get hashCode => Object.hash(title, page, depth, id);
}

abstract final class PdfReading {
  static const minZoom = 0.25;
  static const maxZoom = 5.0;
  static const zoomStepFactor = 1.25;
  static const minSearch = 2;
  static const minBrightness = 0.5;
  static const maxBrightness = 1.2;

  static int clampPage(int page, {required int total}) {
    final high = total - 1 < 0 ? 0 : total - 1;
    return page < 0 ? 0 : (page > high ? high : page);
  }

  /// `(page + 1) / total`, 0 for an empty document.
  static double progress(int page, {required int total}) {
    if (total <= 0) return 0;
    final p = (clampPage(page, total: total) + 1) / total;
    return p > 1 ? 1 : p;
  }

  static double clampZoom(double zoom) => zoom < minZoom ? minZoom : (zoom > maxZoom ? maxZoom : zoom);

  /// The saved page index kept inside the document; the first page when the locator has none.
  static int pageFromLocator(String? locator, {required int total}) {
    var page = 0;
    final object = _object(locator);
    final n = object?['page'];
    if (n is num && n.isFinite) page = n.floor();
    return clampPage(page, total: total);
  }

  // MARK: Fit

  /// Points to screen points for a page of [page] size in a [box].
  static double fitScale(PdfFit fit, {required double zoom, required PdfSize page, required PdfSize box}) {
    if (page.width <= 0 || page.height <= 0) return 1;
    if (fit == PdfFit.custom) return clampZoom(zoom);
    final width = (box.width < 1 ? 1 : box.width) / page.width;
    final height = (box.height < 1 ? 1 : box.height) / page.height;
    final scale = fit == PdfFit.width ? width : (width < height ? width : height);
    return clampZoom(scale);
  }

  /// One zoom step in (`1`) or out (`-1`) from the scale in use; the result is a custom zoom.
  static double zoomStep(double scale, {required int direction}) {
    final next = direction >= 0 ? scale * zoomStepFactor : scale / zoomStepFactor;
    return (clampZoom(next) * 1000).round() / 1000;
  }

  static String fitLabel(PdfFit fit, {required double scale}) => switch (fit) {
        PdfFit.width => currentL10n().corePdfFitWidth,
        PdfFit.page => currentL10n().corePdfFitPage,
        PdfFit.custom => '${(scale * 100).round()}%',
      };

  static double clampBrightness(double value) =>
      value.isFinite ? (value < minBrightness ? minBrightness : (value > maxBrightness ? maxBrightness : value)) : 1;

  /// Whether two pages show side by side: always, never, or when the box is clearly wider than tall.
  static bool usesSpread(PdfSpread mode, {required double boxW, required double boxH, required int total}) {
    if (total < 2 || mode == PdfSpread.off) return false;
    if (mode == PdfSpread.on) return true;
    return boxW >= 600 && boxW >= boxH * 1.3;
  }

  // MARK: Margins

  /// The area of a rendered page (RGBA, 4 bytes a pixel, on white) that holds ink; the rest is blank margin. A row or
  /// column counts when at least two pixels are clearly darker than paper, so a stray speck does not hold the margin.
  /// Blank pages and pages that would lose almost nothing give the whole page. Padded by 1.5%.
  static PdfRect cropRect(Uint8List data, {required int width, required int height}) {
    if (width < 8 || height < 8 || data.length < width * height * 4) return PdfRect.full;
    final rows = List<int>.filled(height, 0);
    final cols = List<int>.filled(width, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final base = (y * width + x) * 4;
        if (data[base + 3] > 16) {
          final m = data[base] < data[base + 1] ? data[base] : data[base + 1];
          final low = m < data[base + 2] ? m : data[base + 2];
          if (low < 215) {
            rows[y]++;
            cols[x]++;
          }
        }
      }
    }
    final x0 = cols.indexWhere((c) => c >= 2);
    final x1 = cols.lastIndexWhere((c) => c >= 2);
    final y0 = rows.indexWhere((c) => c >= 2);
    final y1 = rows.lastIndexWhere((c) => c >= 2);
    if (x0 < 0 || y0 < 0 || x1 <= x0 || y1 <= y0) return PdfRect.full;
    const pad = 0.015;
    double hi(double v) => v < 0 ? 0 : v;
    double lo(double v) => v > 1 ? 1 : v;
    final rect = PdfRect(
      hi(x0 / width - pad),
      hi(y0 / height - pad),
      lo((x1 + 1) / width + pad),
      lo((y1 + 1) / height + pad),
    );
    final kept = (rect.x1 - rect.x0) * (rect.y1 - rect.y0);
    // A page that is nearly all ink, or one with a lone mark in a corner, is shown whole.
    if (kept > 0.96 || rect.x1 - rect.x0 < 0.2 || rect.y1 - rect.y0 < 0.2) return PdfRect.full;
    return rect;
  }

  /// The part of a page (`x`, `y` from the bottom left, as PDF boxes are) that is shown for [rect].
  static PdfBox croppedBox({
    required double x,
    required double y,
    required double width,
    required double height,
    required PdfRect rect,
  }) {
    final w = width * (rect.x1 - rect.x0);
    final h = height * (rect.y1 - rect.y0);
    return PdfBox(x + width * rect.x0, y + height * (1 - rect.y1), w < 1 ? 1 : w, h < 1 ? 1 : h);
  }

  // MARK: Status

  /// "p. 12 / 340 · 3%", or "pp. 12–13 / 340 · 3%" when two pages are shown. [pages] are 0-based indexes.
  static String statusLine(List<int> pages, {required int total}) {
    if (total <= 0 || pages.isEmpty) return '';
    final first = pages.reduce((a, b) => a < b ? a : b);
    final last = pages.reduce((a, b) => a > b ? a : b);
    final percent = (progress(last, total: total) * 100).floor();
    final place = first == last ? 'p. ${first + 1}' : 'pp. ${first + 1}–${last + 1}';
    return '$place / $total · $percent%';
  }

  // MARK: Outline

  /// The outline flattened in reading order with its depth. A node without a title or a page inside the document is
  /// dropped but its children stay, one level up. Titles are trimmed and their blanks folded.
  static List<PdfOutlineEntry> outlineEntries(List<PdfRawOutline> nodes, {required int total}) {
    final out = <PdfOutlineEntry>[];
    void walk(List<PdfRawOutline> list, int depth) {
      for (final node in list) {
        final title = node.title.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
        final page = node.page;
        final shown = title.isNotEmpty && page != null && page >= 0 && page < total;
        if (shown) out.add(PdfOutlineEntry(title: title, page: page, depth: depth, id: 'o${out.length}'));
        walk(node.children, shown ? depth + 1 : depth);
      }
    }

    walk(nodes, 0);
    return out;
  }

  /// The entry that holds [page]: the last one at or before it.
  static PdfOutlineEntry? currentEntry(List<PdfOutlineEntry> entries, {required int page}) {
    for (var i = entries.length - 1; i >= 0; i--) {
      if (entries[i].page <= page) return entries[i];
    }
    return null;
  }

  /// Entries whose title contains [query] (case and accents ignored); all of them for a blank query.
  static List<PdfOutlineEntry> filter(List<PdfOutlineEntry> entries, String query) {
    final needle = foldText(query.trim());
    if (needle.isEmpty) return entries;
    return entries.where((e) => foldText(e.title).contains(needle)).toList();
  }

  // MARK: Search

  /// The hit after or before [current] (wrapping), or the first/last when there is no current one; -1 for none.
  static int stepHit({required int count, required int current, required int direction}) {
    if (count <= 0) return -1;
    if (current < 0) return direction >= 0 ? 0 : count - 1;
    return ((current + direction) % count + count) % count;
  }

  /// The first hit on or after [page] (so a search starts where the reader is), else the first one.
  static int firstHit(List<int> pages, {required int from}) {
    if (pages.isEmpty) return -1;
    final i = pages.indexWhere((p) => p >= from);
    return i < 0 ? 0 : i;
  }
}
