import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/manga_render.dart';
import 'package:yorin/data/translation/manga_translation.dart';
import 'package:yorin/domain/translation/layout.dart';

/// A colour manhwa test page (the same as the iOS debug seed's): a pink balloon with dark red letters, a gradient
/// narration box with white letters, a big white outlined "WAIT!" on the art and a white balloon over hatching. The
/// recognised lines are the letters' cap boxes, as a recogniser returns them.
Future<(Uint8List, List<TranslationOcrLine>)> _manhwa() async {
  const w = 800.0, h = 1200.0;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    const ui.Rect.fromLTWH(0, 0, w, h),
    ui.Paint()..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(0, h), const [ui.Color(0xFF3B2B4F), ui.Color(0xFFD97333)]),
  );
  final hatch = ui.Paint()
    ..color = const ui.Color(0x591A1A1A)
    ..strokeWidth = 3;
  for (var i = -400.0; i < 800; i += 14) {
    c.drawLine(ui.Offset(i, 860), ui.Offset(i + 340, 1200), hatch);
  }
  final lines = <TranslationOcrLine>[];
  void text(String s, ui.Rect r, double size, ui.Color colour, {FontWeight weight = FontWeight.w800, ui.Color? stroke}) {
    TextPainter painter(ui.Paint? fg) => TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: fg == null ? colour : null, foreground: fg, height: 1.15),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: r.width, maxWidth: r.width);
    final p = painter(null);
    final at = ui.Offset(r.left, r.center.dy - p.height / 2);
    if (stroke != null) {
      painter(ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = size * 0.12
            ..color = stroke)
          .paint(c, at);
    }
    p.paint(c, at);
    final parts = s.split('\n');
    final metrics = p.computeLineMetrics();
    for (var i = 0; i < parts.length; i++) {
      final m = metrics[i];
      final base = at.dy + m.baseline;
      final box = ui.Rect.fromLTRB(at.dx + m.left - 2, base - size * 0.74, at.dx + m.left + m.width + 2, base + 2);
      lines.add(TranslationOcrLine(box.left / w, box.top / h, box.width / w, box.height / h, parts[i], 0.95));
    }
  }

  const pink = ui.Rect.fromLTWH(60, 70, 400, 220);
  c.drawOval(pink, ui.Paint()..color = const ui.Color(0xFFFFD9E6));
  c.drawOval(pink, ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 4
    ..color = const ui.Color(0xFFC25480));
  text('YOU CAME BACK?\nAFTER ALL THIS TIME?', pink.deflate(60), 28, const ui.Color(0xFF731433));
  const box = ui.Rect.fromLTWH(380, 360, 380, 170);
  c.drawRect(
    box,
    ui.Paint()..shader = ui.Gradient.linear(box.topLeft, box.bottomLeft, const [ui.Color(0xFF1A1433), ui.Color(0xFF4D3380)]),
  );
  text('THAT NIGHT, THE\nSWORD CLAN RETURNED.', ui.Rect.fromLTRB(box.left + 24, box.top + 40, box.right - 24, box.bottom - 40), 26,
      const ui.Color(0xFFF5EBFF), weight: FontWeight.w700);
  text('WAIT!', const ui.Rect.fromLTWH(80, 600, 400, 140), 96, const ui.Color(0xFFFFFFFF), weight: FontWeight.w900, stroke: const ui.Color(0xFF000000));
  const white = ui.Rect.fromLTWH(380, 900, 360, 200);
  c.drawOval(white, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  c.drawOval(white, ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 4
    ..color = const ui.Color(0xFF000000));
  text("I WON'T LOSE\nTHIS TIME.", white.deflate(50), 30, const ui.Color(0xFF000000));
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  return (png, lines);
}

/// Narration on screentone, as in many scanned manga (the iOS debug seed's captions page): two halftone-dot grey boxes
/// (5 px dot grid; one flat, one darker towards the bottom) with black letters in a white outline, the first ending
/// with a short "…" line, and free text on white.
Future<(Uint8List, List<TranslationOcrLine>)> _captions() async {
  const w = 800.0, h = 1200.0;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(const ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  final border = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 6
    ..color = const ui.Color(0xFF000000);
  c.drawRect(const ui.Rect.fromLTWH(20, 20, 760, 560), border);
  c.drawRect(const ui.Rect.fromLTWH(20, 600, 760, 580), border);
  c.drawPath(
    ui.Path()
      ..moveTo(60, 1180)
      ..lineTo(260, 1060)
      ..lineTo(520, 1100)
      ..lineTo(640, 1180)
      ..close(),
    ui.Paint()..color = const ui.Color(0xFF1F1F1F),
  );
  void halftone(ui.Rect r, double Function(double t) radius) {
    c.save();
    c.clipRect(r);
    c.drawRect(r, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    final dot = ui.Paint()..color = const ui.Color(0xFF000000);
    const step = 5.0;
    var row = 0;
    for (var y = r.top; y < r.bottom + step; y += step, row++) {
      final rad = radius((y - r.top) / r.height);
      for (var x = r.left + (row.isEven ? 0 : step / 2); x < r.right + step; x += step) {
        c.drawCircle(ui.Offset(x, y), rad, dot);
      }
    }
    c.restore();
  }

  halftone(const ui.Rect.fromLTWH(480, 120, 250, 330), (_) => 1.9);
  halftone(const ui.Rect.fromLTWH(110, 700, 330, 400), (t) => 1.4 + 1.3 * t);
  final lines = <TranslationOcrLine>[];
  void text(String s, ui.Rect r, double size, {bool outlined = true}) {
    TextPainter painter(ui.Paint? fg) => TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          fontWeight: FontWeight.w800,
          color: fg == null ? const ui.Color(0xFF000000) : null,
          foreground: fg,
          height: 1.15,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: r.width, maxWidth: r.width);
    final p = painter(null);
    final at = ui.Offset(r.left, r.center.dy - p.height / 2);
    if (outlined) {
      // A white outline of 22% of the size, under the letters (as a stroke-only pass at 22 does).
      painter(ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = size * 0.22
            ..strokeJoin = ui.StrokeJoin.round
            ..color = const ui.Color(0xFFFFFFFF))
          .paint(c, at);
    }
    p.paint(c, at);
    final parts = s.split('\n');
    final metrics = p.computeLineMetrics();
    for (var i = 0; i < parts.length; i++) {
      final m = metrics[i];
      final base = at.dy + m.baseline;
      // The whole line (ascent to descent), as a recogniser's line box.
      final box = ui.Rect.fromLTRB(at.dx + m.left - 2, base - m.ascent, at.dx + m.left + m.width + 2, base + m.descent);
      lines.add(TranslationOcrLine(box.left / w, box.top / h, box.width / w, box.height / h, parts[i], 0.95));
    }
  }

  text('My\nroom from\na couple\nyears ago', const ui.Rect.fromLTWH(490, 150, 230, 230), 30);
  text('…', const ui.Rect.fromLTWH(490, 345, 230, 30), 22);
  text("It wasn't that\nlong ago, not\nenough to make\nme forget the\ndays I spent here.", const ui.Rect.fromLTWH(120, 760, 310, 260), 30);
  text("I'm back in\nthis town.", const ui.Rect.fromLTWH(120, 260, 260, 90), 28, outlined: false);
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  return (png, lines);
}

/// Narration on a screentone that fills the whole page (no box around it): black letters in a white outline.
Future<(Uint8List, List<TranslationOcrLine>)> _toneNoBox() async {
  const w = 600.0, h = 400.0;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(const ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  final dot = ui.Paint()..color = const ui.Color(0xFF000000);
  var row = 0;
  for (var y = 0.0; y < h + 5; y += 5, row++) {
    for (var x = row.isEven ? 0.0 : 2.5; x < w + 5; x += 5) {
      c.drawCircle(ui.Offset(x, y), 1.7, dot);
    }
  }
  final lines = <TranslationOcrLine>[];
  const size = 30.0;
  const s = 'It was a long\nway back home.';
  TextPainter painter(ui.Paint? fg) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: FontWeight.w800, color: fg == null ? const ui.Color(0xFF000000) : null, foreground: fg, height: 1.15),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: 300, maxWidth: 300);
  final p = painter(null);
  final at = ui.Offset(150, h / 2 - p.height / 2);
  painter(ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = size * 0.22
        ..strokeJoin = ui.StrokeJoin.round
        ..color = const ui.Color(0xFFFFFFFF))
      .paint(c, at);
  p.paint(c, at);
  final parts = s.split('\n');
  final metrics = p.computeLineMetrics();
  for (var i = 0; i < parts.length; i++) {
    final m = metrics[i];
    final base = at.dy + m.baseline;
    final box = ui.Rect.fromLTRB(at.dx + m.left - 2, base - m.ascent, at.dx + m.left + m.width + 2, base + m.descent);
    lines.add(TranslationOcrLine(box.left / w, box.top / h, box.width / w, box.height / h, parts[i], 0.95));
  }
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  return ((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List(), lines);
}

Future<(ByteData, int)> _rgba(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  return ((await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!, image.width);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
      }
      await loader.load();
    }

    // Real faces, so the letters have real shapes: Inter for the page, Newsreader for narration. The default face in
    // tests draws boxes, so the picture is also saved with Inter picked as the font.
    await load('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf']);
    await load('Newsreader', ['assets/novel_reader/fonts/Newsreader.ttf']);
  });

  test('a colour manhwa page keeps its colours, gradient, sound effect and art', () async {
    final (page, lines) = await _manhwa();
    final balloons = mangaBalloons(TranslationPage(800, 1200, lines), TranslationReadingMode.webtoon);
    const serbian = {
      'YOU': 'Vratio si se? Posle svega ovog vremena?',
      'THAT': 'Te noći se klan mača vratio.',
      'WAIT': 'Čekaj!',
      'I WON': 'Ovaj put neću izgubiti.',
    };
    final texts = [
      for (final b in balloons) serbian.entries.firstWhere((e) => b.text.startsWith(e.key)).value,
    ];
    expect(balloons.length, 4, reason: balloons.map((b) => b.text).join(' | '));
    final out = await const FlutterMangaRenderer().render(
      page,
      balloons: balloons,
      texts: texts,
      lines: lines,
      target: 'sr-Latn',
      mode: TranslationReadingMode.webtoon,
      style: const MangaStyle(),
    );
    final dir = Platform.environment['YORIN_LETTERING_OUT'];
    if (dir != null) {
      Directory(dir).createSync(recursive: true);
      File('$dir/manhwa-original.png').writeAsBytesSync(page);
      File('$dir/manhwa-translated.png').writeAsBytesSync(out);
      final inter = await const FlutterMangaRenderer().render(
        page,
        balloons: balloons,
        texts: texts,
        lines: lines,
        target: 'sr-Latn',
        mode: TranslationReadingMode.webtoon,
        style: const MangaStyle(font: 'Inter'),
      );
      File('$dir/manhwa-translated-inter.png').writeAsBytesSync(inter);
    }
    final (before, width) = await _rgba(page);
    final (after, _) = await _rgba(out);
    int at(ByteData d, int x, int y) => d.getUint32((y * width + x) * 4);
    bool same(int x, int y) => at(before, x, y) == at(after, x, y);
    // The pink balloon stays pink (its inside away from the text, and its rim).
    expect(same(110, 180), isTrue);
    expect(same(60, 180), isTrue);
    // The gradient box keeps its gradient: corners as drawn, and the letters' place close to the colours around it.
    expect(same(384, 364), isTrue);
    expect(same(756, 526), isTrue);
    // WAIT! is a sound effect on the art: left exactly as drawn.
    for (var y = 600; y < 740; y += 7) {
      for (var x = 80; x < 480; x += 7) {
        expect(same(x, y), isTrue, reason: 'WAIT! changed at $x,$y');
      }
    }
    // The hatching around the white balloon is untouched.
    for (final (x, y) in [(372, 905), (390, 915), (745, 1095), (300, 1000), (760, 1000)]) {
      expect(same(x, y), isTrue, reason: 'art changed at $x,$y');
    }
    // The translation changed the text areas.
    var changed = 0;
    for (var y = 130; y < 230; y += 2) {
      for (var x = 120; x < 400; x += 2) {
        if (!same(x, y)) changed++;
      }
    }
    expect(changed, greaterThan(200));
  });

  test('a joined two-lobe balloon is lettered lobe by lobe, each text inside its own lobe', () async {
    const w = 600.0, h = 500.0;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    c.drawRect(const ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFF8FA6C9));
    const a = ui.Rect.fromLTWH(60, 40, 300, 200), b = ui.Rect.fromLTWH(240, 200, 300, 200);
    final rim = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const ui.Color(0xFF000000);
    // One shape: both outlines, then both insides, so the lobes share one inside.
    c.drawOval(a, rim);
    c.drawOval(b, rim);
    c.drawOval(a, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    c.drawOval(b, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    final lines = <TranslationOcrLine>[];
    void text(String s, ui.Offset centre) {
      final p = TextPainter(
        text: TextSpan(text: s, style: const TextStyle(fontFamily: 'Inter', fontSize: 26, fontWeight: FontWeight.w800, color: ui.Color(0xFF000000), height: 1.15)),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      final at = centre - ui.Offset(p.width / 2, p.height / 2);
      p.paint(c, at);
      final parts = s.split('\n');
      final metrics = p.computeLineMetrics();
      for (var i = 0; i < parts.length; i++) {
        final m = metrics[i];
        final base = at.dy + m.baseline;
        lines.add(TranslationOcrLine((at.dx + m.left - 2) / w, (base - 26 * 0.74) / h, (m.width + 4) / w, (26 * 0.74 + 2) / h, parts[i], 0.95));
      }
    }

    // Text low and right in the first lobe and high and left in the second: close to the seam.
    text('HEY! WAIT\nFOR ME!', const ui.Offset(250, 160));
    text("I'M NOT\nWAITING.", const ui.Offset(360, 290));
    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final page = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    const renderer = FlutterMangaRenderer();
    final layout = await renderer.layout(page, lines: lines, mode: TranslationReadingMode.webtoon, minConfidence: translationMangaMinConfidence);
    final balloons = layout.balloons;
    expect(balloons.map((b) => b.text), ['HEY! WAIT FOR ME!', "I'M NOT WAITING."]);
    final out = await renderer.render(
      page,
      balloons: balloons,
      texts: const ['Hej! Čekaj me!', 'Ne čekam.'],
      lines: lines,
      target: 'sr-Latn',
      mode: TranslationReadingMode.webtoon,
      style: const MangaStyle(font: 'Inter'),
    );
    final dir = Platform.environment['YORIN_LETTERING_OUT'];
    if (dir != null) {
      Directory(dir).createSync(recursive: true);
      File('$dir/two-lobe-original.png').writeAsBytesSync(page);
      File('$dir/two-lobe-translated.png').writeAsBytesSync(out);
    }
    // The outline and the sky around it are as drawn.
    final (before, width) = await _rgba(page);
    final (after, _) = await _rgba(out);
    for (final (x, y) in [(20, 20), (580, 480), (60, 140), (210, 42), (540, 300)]) {
      expect(after.getUint32((y * width + x) * 4), before.getUint32((y * width + x) * 4), reason: 'changed at $x,$y');
    }
  });
  test('screentone captions are one block each, lettered inside their box; free text keeps its size', () async {
    final (page, lines) = await _captions();
    const renderer = FlutterMangaRenderer();
    final layout = await renderer.layout(page, lines: lines, mode: TranslationReadingMode.manga, minConfidence: translationMangaMinConfidence);
    final balloons = layout.balloons;
    final texts = [for (final b in balloons) b.text];
    expect(texts, containsAll(<String>[
      'My room from a couple years ago …',
      "It wasn't that long ago, not enough to make me forget the days I spent here.",
      "I'm back in this town.",
    ]));
    expect(balloons.length, 3, reason: texts.join(' | '));
    const serbian = {
      'My': 'Moja soba od pre nekoliko godina …',
      'It': 'Nije prošlo toliko dugo, ne dovoljno da zaboravim dane koje sam ovde proveo.',
      "I'm": 'Vratio sam se u ovaj grad.',
    };
    final out = await renderer.render(
      page,
      balloons: balloons,
      texts: [for (final b in balloons) serbian.entries.firstWhere((e) => b.text.startsWith(e.key)).value],
      lines: layout.lines,
      target: 'sr-Latn',
      mode: TranslationReadingMode.manga,
      style: const MangaStyle(font: 'Inter'),
    );
    final dir = Platform.environment['YORIN_LETTERING_OUT'];
    if (dir != null) {
      Directory(dir).createSync(recursive: true);
      File('$dir/captions-original.png').writeAsBytesSync(page);
      File('$dir/captions-translated.png').writeAsBytesSync(out);
    }
    final (before, width) = await _rgba(page);
    final (after, _) = await _rgba(out);
    int luma(ByteData d, int x, int y) {
      final o = (y * width + x) * 4;
      return (0.299 * d.getUint8(o) + 0.587 * d.getUint8(o + 1) + 0.114 * d.getUint8(o + 2)).round();
    }

    // Outside the boxes and the free text, the page is as drawn (panel borders, the dark shape, paper).
    for (final (x, y) in [(23, 300), (400, 23), (300, 1150), (600, 650), (760, 900), (470, 300), (740, 300)]) {
      expect(luma(after, x, y), luma(before, x, y), reason: 'changed at $x,$y');
    }
    // Nothing is lettered outside the boxes: just outside each box's edge the page is unchanged.
    for (var y = 130; y < 440; y += 6) {
      expect(luma(after, 476, y), luma(before, 476, y), reason: 'left of box A at $y');
      expect(luma(after, 734, y), luma(before, 734, y), reason: 'right of box A at $y');
    }
    for (var y = 710; y < 1090; y += 6) {
      expect(luma(after, 106, y), luma(before, 106, y), reason: 'left of box B at $y');
      expect(luma(after, 444, y), luma(before, 444, y), reason: 'right of box B at $y');
    }
    // Box A is laid in its own flat grey where no letters are: the dots are gone (a row near its bottom, below the
    // text, has no black and white dots left).
    for (var x = 500; x < 710; x++) {
      final l = luma(after, x, 435);
      expect(l, inInclusiveRange(90, 230), reason: 'box A tone at $x');
    }
    // Box B keeps its gradient: lighter at the top than at the bottom.
    expect(luma(after, 275, 712), greaterThan(luma(after, 275, 1088) + 20));
    // Each box got lettered (dark letters inside).
    int dark(int x0, int y0, int x1, int y1) {
      var n = 0;
      for (var y = y0; y < y1; y += 2) {
        for (var x = x0; x < x1; x += 2) {
          if (luma(after, x, y) < 40) n++;
        }
      }
      return n;
    }

    expect(dark(490, 130, 720, 440), greaterThan(150));
    expect(dark(120, 710, 430, 1090), greaterThan(150));
    // In the original's colours: black letters in a white outline (the tone itself is grey).
    var white = 0;
    for (var y = 130; y < 440; y += 2) {
      for (var x = 490; x < 720; x += 2) {
        if (luma(after, x, y) > 230) white++;
      }
    }
    expect(white, greaterThan(100));
    // The free text is lettered where it was, in black.
    expect(dark(150, 260, 350, 350), greaterThan(40));
  });
  test('text on tone with no box gets one flat rounded patch, black in a white outline', () async {
    final (page, lines) = await _toneNoBox();
    const renderer = FlutterMangaRenderer();
    final layout = await renderer.layout(page, lines: lines, mode: TranslationReadingMode.manga, minConfidence: translationMangaMinConfidence);
    expect(layout.balloons.map((b) => b.text), ['It was a long way back home.']);
    final out = await renderer.render(
      page,
      balloons: layout.balloons,
      texts: const ['Bio je to dug put kući.'],
      lines: layout.lines,
      target: 'sr-Latn',
      mode: TranslationReadingMode.manga,
      style: const MangaStyle(font: 'Inter'),
    );
    final dir = Platform.environment['YORIN_LETTERING_OUT'];
    if (dir != null) {
      Directory(dir).createSync(recursive: true);
      File('$dir/tone-patch-original.png').writeAsBytesSync(page);
      File('$dir/tone-patch-translated.png').writeAsBytesSync(out);
    }
    final (before, width) = await _rgba(page);
    final (after, _) = await _rgba(out);
    int at(ByteData d, int x, int y) => d.getUint32((y * width + x) * 4);
    int luma(ByteData d, int x, int y) {
      final o = (y * width + x) * 4;
      return (0.299 * d.getUint8(o) + 0.587 * d.getUint8(o + 1) + 0.114 * d.getUint8(o + 2)).round();
    }

    // Away from the text the tone is as drawn.
    for (final (x, y) in [(20, 20), (580, 380), (60, 200), (540, 200), (300, 40), (300, 360)]) {
      expect(at(after, x, y), at(before, x, y), reason: 'changed at $x,$y');
    }
    // The text's box is one flat colour where no new letter is: no dots and no old letters left.
    final union = layout.lines.map((l) => ui.Rect.fromLTWH(l.x * 600, l.y * 400, l.w * 600, l.h * 400)).reduce((a, b) => a.expandToInclude(b));
    final flat = luma(after, union.left.round() + 2, union.top.round() + 2);
    expect(flat, inInclusiveRange(60, 200));
    for (final (x, y) in [
      (union.left.round() + 2, union.bottom.round() - 2),
      (union.right.round() - 2, union.top.round() + 2),
      (union.right.round() - 2, union.bottom.round() - 2),
    ]) {
      expect((luma(after, x, y) - flat).abs(), lessThanOrEqualTo(2), reason: 'patch not flat at $x,$y');
    }
    // Black letters in a white outline on it.
    var black = 0, white = 0;
    for (var y = union.top.round(); y < union.bottom.round(); y++) {
      for (var x = union.left.round(); x < union.right.round(); x++) {
        final l = luma(after, x, y);
        if (l < 30) black++;
        if (l > 230) white++;
      }
    }
    expect(black, greaterThan(300));
    expect(white, greaterThan(150));
  });
}
