/// Clears each balloon's original text and letters the translation (docs/translation-engine.md, Manga and comics):
/// manga_ink.dart reads the page (closed balloon or art, flat or gradient, the letters' colour and outline) and
/// clears the letters; the size comes from the shared `fitLettering`, capped at the original's, and Arabic, Hebrew
/// and the other right-to-left scripts are shaped and ordered by the text engine.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextAlign, TextDirection, TextPainter, TextSpan, TextStyle, FontWeight;

import '../../domain/translation/layout.dart';
import '../../domain/translation/manga_blocks.dart';
import 'manga_ink.dart';
import 'manga_tone.dart';
import 'manga_translation.dart';

/// Whether text is drawn in capitals under [textCase]: `auto` ("As written") follows the original lettering.
bool mangaUppercase(String textCase, {required bool originalUpper}) => switch (textCase) {
  'upper' => true,
  'normal' => false,
  _ => originalUpper,
};

/// The average glyph width over the font size the wrapping assumes.
double mangaCharWidthRatio(String target, {required bool upper}) {
  if (const {'ja', 'ko', 'zh-Hans', 'zh-Hant'}.contains(target)) return 1.0;
  if (target == 'th') return 0.6;
  return upper ? 0.64 : 0.54;
}

/// The book face narration boxes are lettered in when the reader kept the default font (bundled, see pubspec).
const mangaNarrationFont = 'Newsreader';

/// The lettering fonts offered in Settings, by id: `""` Comic (the default), `clean`, `narrow`, `serif`.
const mangaFontIds = ['', 'clean', 'narrow', 'serif'];

/// The font family for a lettering font id ([mangaFontIds]); any other value is taken as a family name (older
/// settings). Comic and Narrow are the system's own faces; Clean and Serif are bundled.
String mangaFontFamily(String id, {bool? ios}) {
  final apple = ios ?? Platform.isIOS;
  return switch (id) {
    '' => apple ? 'Chalkboard SE' : 'casual',
    'clean' => 'Inter',
    'narrow' => apple ? 'Avenir Next Condensed' : 'sans-serif-condensed',
    'serif' => mangaNarrationFont,
    _ => id,
  };
}

/// [lines] with stray outline marks taken off ([inkTrimOutlineTokens]), each checked against the closed balloon it
/// sits in. Only lines that start or end with such a mark are checked.
List<TranslationOcrLine> mangaCleanLines(InkPixels page, List<TranslationOcrLine> lines) {
  final w = page.width.toDouble(), h = page.height.toDouble();
  final mark = RegExp(r'^(?:[/|\\1lI]*[/|\\][/|\\1lI]*|[1lI])\s|\s(?:[/|\\1lI]*[/|\\][/|\\1lI]*|[1lI])$');
  return [
    for (final l in lines)
      if (!mark.hasMatch(l.text.trim()))
        l
      else
        inkTrimOutlineTokens(
          l,
          () {
            final box = InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h);
            return inkBalloonInterior(page, box, inkSampleFill(page, box))?.rect;
          }(),
          w,
          h,
        ),
  ];
}

ui.Color _colour(InkRgb c) => ui.Color.fromARGB(255, c.r, c.g, c.b);

class FlutterMangaRenderer implements MangaRenderer {
  const FlutterMangaRenderer();

  @override
  Future<MangaLayout> layout(
    Uint8List bytes, {
    required List<TranslationOcrLine> lines,
    required TranslationReadingMode mode,
    required double minConfidence,
  }) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      final w = image.width.toDouble(), h = image.height.toDouble();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (data == null) return MangaLayout(lines, mangaBalloons(TranslationPage(w, h, lines), mode, minConfidence: minConfidence));
      final page = InkPixels(image.width, image.height, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final cleaned = mangaCleanLines(page, lines);
      final balloons = mangaBalloons(TranslationPage(w, h, cleaned), mode, minConfidence: minConfidence);
      // Each line's caption box or closed balloon, once per page: balloons split per balloon (items 13, 13b), then
      // joined again per caption (item 18), so each balloon or caption is translated and lettered as one block.
      // Splitting and joining go by closed balloons only: caption boxes are found too rarely on real scans to keep
      // lines apart (or together; item 22).
      final regions = {
        for (final e in inkLineRegions(page, cleaned, minConfidence: minConfidence).entries)
          if (!e.value.caption) e.key: e.value,
      };
      final split = inkSplitByBalloon(balloons, cleaned, page, mode, minConfidence: minConfidence, regions: regions);
      final merged = mangaMergeBlocks(split, TranslationPage(w, h, cleaned), {
        for (final e in regions.entries)
          e.key: TranslationBox(e.value.rect.left / w, e.value.rect.top / h, e.value.rect.width / w, e.value.rect.height / h),
      }, mode);
      return MangaLayout(cleaned, merged);
    } finally {
      image.dispose();
    }
  }

  @override
  Future<Uint8List> render(
    Uint8List bytes, {
    required List<TranslationBalloon> balloons,
    required List<String> texts,
    required List<TranslationOcrLine> lines,
    required String target,
    required TranslationReadingMode mode,
    required MangaStyle style,
    bool skipEffects = true,
  }) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    codec.dispose();
    final w = image.width;
    final h = image.height;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final page = data == null ? null : InkPixels(w, h, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final out = page?.copy();
    // The page's usual line thickness: text on art much bigger than that is a sound effect.
    final usual = inkThickness([for (final l in lines) InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h)]);
    final jobs = <(TranslationBalloon, String, InkPlan, bool)>[];
    // Lines no balloon took (low confidence, a big first letter): cleared with the balloon they sit in.
    final used = {for (final b in balloons) ...b.lines};
    final stray = [
      for (var k = 0; k < lines.length; k++)
        if (!used.contains(k)) InkBox.ltwh(lines[k].x * w, lines[k].y * h, lines[k].w * w, lines[k].h * h),
    ];
    final allBoxes = [for (final l in lines) InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h)];
    for (var i = 0; i < balloons.length; i++) {
      final b = balloons[i];
      if (texts[i].trim().isEmpty) continue;
      final originals = [for (final k in b.lines) if (k >= 0 && k < lines.length) lines[k]];
      final upper = mangaUppercase(style.textCase, originalUpper: inkOriginalUpper(originals.map((l) => l.text)));
      final text = upper ? texts[i].toUpperCase() : texts[i];
      final box = InkBox.ltwh(b.x * w, b.y * h, b.w * w, b.h * h);
      final lineBoxes = [for (final l in originals) InkBox.ltwh(l.x * w, l.y * h, l.w * w, l.h * h)];
      final InkPlan? plan;
      if (page != null && out != null) {
        // The screentone caption box the block sits in: the union of its lines' boxes (item 19).
        final others = [for (var k = 0; k < lines.length; k++) if (!b.lines.contains(k)) allBoxes[k]];
        InkBox? caption;
        for (final l in lineBoxes) {
          final c = toneCaptionBox(page, l, math.min(l.width, l.height), allBoxes);
          if (c != null) caption = caption?.union(c) ?? c;
        }
        plan = inkPlan(
          page,
          out,
          text: box,
          lines: lineBoxes,
          usualThickness: usual,
          skipEffects: skipEffects,
          stray: stray,
          caption: caption,
          others: others,
          fits: (room, lineHeight) => _fitsAtTarget(text, room, lineHeight, style, w),
        );
      } else {
        // The pixels could not be read: a white box with black letters.
        final pad = math.max(4.0, math.min(box.width, box.height) * 0.16);
        plan = InkPlan(
          textBox: box.inset(-pad, -pad),
          fill: InkRgb.white,
          textColour: InkRgb.black,
          paintCover: true,
          maxSize: lineBoxes.isEmpty ? double.infinity : inkThickness(lineBoxes) * 1.1,
        );
      }
      if (plan == null) continue;
      jobs.add((b, text, plan, upper));
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    ui.Image? cleared;
    if (out != null && jobs.isNotEmpty) {
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(out.rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
      cleared = await done.future;
    }
    canvas.drawImage(cleared ?? image, ui.Offset.zero, ui.Paint());
    final pageRect = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    for (final (b, text, plan, upper) in jobs) {
      if (plan.room != null) {
        _letterBlock(canvas, plan.room!, text, plan, style, w);
        continue;
      }
      var box = ui.Rect.fromLTRB(plan.textBox.left, plan.textBox.top, plan.textBox.right, plan.textBox.bottom);
      if (plan.paintCover) {
        canvas.drawRRect(
          ui.RRect.fromRectAndRadius(box, ui.Radius.circular(math.min(box.width, box.height) * 0.28)),
          ui.Paint()..color = _colour(plan.fill),
        );
      }
      // Vertical text on art leaves a narrow box: the translation may use more width.
      if (b.vertical && !plan.closed) {
        box = ui.Rect.fromCenter(center: box.center, width: box.width * 1.5, height: box.height).intersect(pageRect);
      }
      _letter(canvas, box, text, plan, target, upper, style, w);
    }
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(w, h);
    final png = await rendered.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    cleared?.dispose();
    rendered.dispose();
    picture.dispose();
    return png!.buffer.asUint8List();
  }

  void _letter(ui.Canvas canvas, ui.Rect box, String text, InkPlan plan, String target, bool upper, MangaStyle style, int pageWidth) {
    final minSize = (pageWidth * 0.011).round().clamp(7, 18);
    // A fixed size is in points on a phone-wide page; otherwise never larger than the original lettering (its line
    // thickness is about the size it was set in).
    final phone = math.max(1.0, pageWidth / 390);
    final maxSize = style.size > 0
        ? math.max(minSize, (style.size * phone).round())
        : math.max(minSize, math.min((pageWidth * 0.04).round().clamp(14, 72), plan.maxSize.isFinite ? plan.maxSize.floor() : 1 << 20));
    var width = box.width;
    TranslationFitResult fit;
    var tries = 0;
    do {
      fit = fitLettering(
        TranslationFitInput(
          width: width,
          height: box.height,
          text: text,
          charWidthRatio: mangaCharWidthRatio(target, upper: upper),
          lineHeight: 1.12,
          padding: 0.05,
          minSize: minSize,
          maxSize: maxSize,
        ),
      );
      // A word cut in the middle reads badly: widen the lettering area a little and fit again.
      final cut = fit.lines.any((l) => !text.contains(l.replaceAll('\n', ' ')) && !_wholeWords(text, l));
      if (!cut) break;
      width *= 1.3;
    } while (++tries < 3);
    final direction = fit.rtl ? TextDirection.rtl : TextDirection.ltr;
    final narration = plan.narration && style.font.isEmpty;
    final family = narration ? mangaNarrationFont : mangaFontFamily(style.font);
    // Black and white: by the balloon's brightness, no outline.
    final plain = style.colors == 'plain';
    final textColour = plain ? (plan.fill.luma > 0.45 ? InkRgb.black : InkRgb.white) : plan.textColour;
    final bold = style.bold || narration;
    TextPainter painter(String line, double size, {ui.Paint? foreground}) => TextPainter(
      text: TextSpan(
        text: line,
        style: TextStyle(
          fontSize: size,
          color: foreground == null ? _colour(textColour) : null,
          foreground: foreground,
          height: 1.0,
          fontFamily: family,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontVariations: family == mangaNarrationFont && bold ? const [ui.FontVariation('wght', 700)] : null,
        ),
      ),
      textDirection: direction,
      textAlign: TextAlign.center,
    )..layout();
    // The real font is wider or narrower than the fit's estimate: shrink until the widest line fits.
    var size = fit.fontSize.toDouble();
    final inner = box.width * 0.88;
    for (var i = 0; i < 6; i++) {
      var widest = 0.0;
      for (final line in fit.lines) {
        final p = painter(line, size);
        widest = math.max(widest, p.width);
        p.dispose();
      }
      if (widest <= inner || size <= 6) break;
      size = math.max(6, size * inner / widest * 0.98);
    }
    // The original's outline, drawn under the letters (half of it shows outside the glyphs).
    final stroke = plan.stroke == null || plain
        ? null
        : (ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = size * plan.strokePercent / 100
            ..strokeJoin = ui.StrokeJoin.round
            ..color = _colour(plan.stroke!));
    final lineHeight = size * 1.12;
    final total = fit.lines.length * lineHeight;
    var y = box.center.dy - total / 2 + (lineHeight - size) / 2;
    for (final line in fit.lines) {
      final p = painter(line, size);
      final at = ui.Offset(box.center.dx - p.width / 2, y);
      if (stroke != null) {
        final s = painter(line, size, foreground: stroke);
        s.paint(canvas, at);
        s.dispose();
      }
      p.paint(canvas, at);
      y += lineHeight;
      p.dispose();
    }
  }

  /// Whether [text] fits [room] at its starting size (the original [lineHeight] or the reader's fixed size), in the
  /// face free text is lettered in: the free-text room grows until it does (item 22).
  bool _fitsAtTarget(String text, InkBox room, double lineHeight, MangaStyle style, int pageWidth) {
    final family = mangaFontFamily(style.font);
    final double? fixed = style.size > 0 ? style.size * math.max(1.0, pageWidth / 390) : null;
    final fit = mangaFitBlock(
      text.trim(),
      width: room.width,
      height: room.height,
      lineHeight: lineHeight,
      fixedSize: fixed,
      measure: (line, size) {
        final p = TextPainter(
          text: TextSpan(
            text: line,
            style: TextStyle(
              fontSize: size,
              height: 1.0,
              fontFamily: family,
              fontWeight: style.bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final width = p.width;
        p.dispose();
        return width;
      },
    );
    return !fit.overflow && fit.size >= (fixed ?? lineHeight) - 1e-6;
  }

  /// Letters a block with no closed balloon in [room] (items 19 to 21): one size for the whole block, starting at the
  /// original line height ("Like the original") or the reader's size, shrunk and re-wrapped by the real font's widths
  /// until it fits, never under 0.45 × the original line height, and never drawn outside the room. The outline is
  /// drawn outside the letters: a stroke of twice its width under the letters.
  void _letterBlock(ui.Canvas canvas, InkBox room, String text, InkPlan plan, MangaStyle style, int pageWidth) {
    if (room.width <= 4 || room.height <= 4) return;
    // On a cover the colours come from the cover; on the page, black and white by the paper when asked.
    final plain = style.colors == 'plain' && !plan.onTone;
    final colour = plain ? (plan.fill.luma > 0.45 ? InkRgb.black : InkRgb.white) : plan.textColour;
    final outline = plain ? null : plan.stroke;
    final outlineWidth = outline == null ? 0.0 : plan.strokeWidth;
    final narration = plan.narration && style.font.isEmpty;
    final family = narration ? mangaNarrationFont : mangaFontFamily(style.font);
    final bold = style.bold || narration;
    final direction = text.runes.any(isRtlCodePoint) ? TextDirection.rtl : TextDirection.ltr;
    TextPainter painter(String line, double size, {ui.Paint? foreground}) => TextPainter(
      text: TextSpan(
        text: line,
        style: TextStyle(
          fontSize: size,
          color: foreground == null ? _colour(colour) : null,
          foreground: foreground,
          height: 1.0,
          fontFamily: family,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontVariations: family == mangaNarrationFont && bold ? const [ui.FontVariation('wght', 700)] : null,
        ),
      ),
      textDirection: direction,
      textAlign: TextAlign.center,
    )..layout();
    final phone = math.max(1.0, pageWidth / 390);
    final fit = mangaFitBlock(
      text.trim(),
      width: room.width,
      height: room.height,
      lineHeight: plan.lineHeight,
      fixedSize: style.size > 0 ? style.size * phone : null,
      measure: (line, size) {
        final p = painter(line, size);
        final width = p.width;
        p.dispose();
        return width + outlineWidth * 2;
      },
    );
    final size = fit.size;
    final step = size * 1.12;
    final stroke = outline == null
        ? null
        : (ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = outlineWidth * 2
            ..strokeJoin = ui.StrokeJoin.round
            ..color = _colour(outline));
    final clip = ui.Rect.fromLTRB(room.left, room.top, room.right, room.bottom);
    canvas.save();
    canvas.clipRect(clip);
    var y = clip.center.dy - step * fit.lines.length / 2;
    for (final line in fit.lines) {
      final p = painter(line, size);
      final at = ui.Offset(clip.center.dx - p.width / 2, y + (step - p.height) / 2);
      if (stroke != null) {
        final s = painter(line, size, foreground: stroke);
        s.paint(canvas, at);
        s.dispose();
      }
      p.paint(canvas, at);
      p.dispose();
      y += step;
    }
    canvas.restore();
  }

  /// Whether every word of [line] is a whole word of [text] (the greedy wrap never splits one unless it must).
  bool _wholeWords(String text, String line) {
    final words = text.split(RegExp(r'\s+')).toSet();
    return line.split(' ').every((w) => w.isEmpty || words.contains(w));
  }
}
