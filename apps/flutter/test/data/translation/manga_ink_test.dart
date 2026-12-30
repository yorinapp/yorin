import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/manga_ink.dart';
import 'package:yorin/data/translation/manga_ocr_tiles.dart';
import 'package:yorin/data/translation/manga_tone.dart';
import 'package:yorin/domain/translation/layout.dart';

void _rect(InkPixels p, int x, int y, int w, int h, InkRgb c) {
  for (var yy = y; yy < y + h; yy++) {
    for (var xx = x; xx < x + w; xx++) {
      p.set(xx, yy, c);
    }
  }
}

/// A box outline [t] pixels thick.
void _frame(InkPixels p, int x, int y, int w, int h, int t, InkRgb c) {
  _rect(p, x, y, w, t, c);
  _rect(p, x, y + h - t, w, t, c);
  _rect(p, x, y, t, h, c);
  _rect(p, x + w - t, y, t, h, c);
}

/// Three letter-like blocks in [c] inside the box at x, y (60 × 20).
void _letters(InkPixels p, int x, int y, InkRgb c) {
  for (var k = 0; k < 3; k++) {
    _rect(p, x + k * 22, y, 14, 20, c);
  }
}

/// A vertical gradient from [a] at the top to [b] at the bottom over the box.
void _gradient(InkPixels p, int x, int y, int w, int h, InkRgb a, InkRgb b) {
  for (var yy = 0; yy < h; yy++) {
    final t = yy / (h - 1);
    final c = InkRgb(
      (a.r + (b.r - a.r) * t).round(),
      (a.g + (b.g - a.g) * t).round(),
      (a.b + (b.b - a.b) * t).round(),
    );
    _rect(p, x, y + yy, w, 1, c);
  }
}

/// A filled ellipse in [fill] with a [t] px outline in [line].
void _ellipse(InkPixels p, double cx, double cy, double rx, double ry, InkRgb fill, InkRgb line, {double t = 3}) {
  for (var y = 0; y < p.height; y++) {
    for (var x = 0; x < p.width; x++) {
      final dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
      final d = dx * dx + dy * dy;
      final inner = (rx - t) / rx;
      if (d <= inner * inner) {
        p.set(x, y, fill);
      } else if (d <= 1) {
        p.set(x, y, line);
      }
    }
  }
}

const _pink = InkRgb(255, 217, 230);
const _red = InkRgb(115, 20, 51);
const _sky = InkRgb(120, 140, 200);

void main() {
  group('closed balloon', () {
    test('a framed balloon is found, and filling it covers the letters and keeps the frame', () {
      final page = InkPixels.filled(400, 400, _sky);
      _rect(page, 110, 140, 160, 90, _pink);
      _frame(page, 110, 140, 160, 90, 4, InkRgb.black);
      _letters(page, 165, 170, _red);
      const text = InkBox(165, 170, 225, 190);
      final fill = inkSampleFill(page, text);
      expect(fill, _pink);
      final inside = inkBalloonInterior(page, text, fill);
      expect(inside, isNotNull);
      expect(inside!.rect.left, closeTo(114, 2));
      expect(inside.rect.right, closeTo(266, 2));
      expect(inside.round, isFalse, reason: 'a rectangle is narration');
      final out = page.copy();
      inside.fill(page, out, fill);
      expect(out.at(170, 180), _pink, reason: 'the letters are gone');
      expect(out.at(111, 180), InkRgb.black, reason: 'the frame stays');
      expect(out.at(50, 50), _sky, reason: 'nothing outside');
    });

    test('a balloon counts when 80% of the text lies in its real shape, not in its bounding box', () {
      final page = InkPixels.filled(400, 400, _sky);
      _ellipse(page, 200, 200, 100, 60, InkRgb.white, InkRgb.black);
      // Centred: all of it inside.
      expect(inkBalloonInterior(page, const InkBox(155, 185, 245, 215), InkRgb.white), isNotNull);
      // Over the ellipse's upper left: inside its bounding box, but only about two thirds of it in the balloon.
      expect(inkBalloonInterior(page, const InkBox(100, 148, 190, 178), InkRgb.white), isNull);
      // Text that touches or crosses the outline still counts while 80% of it is inside.
      expect(inkBalloonInterior(page, const InkBox(110, 185, 200, 215), InkRgb.white), isNotNull);
    });

    test('text straight on the background leaks to the window edge: no balloon (no band across the page)', () {
      final page = InkPixels.filled(400, 400, _sky);
      _letters(page, 165, 170, _red);
      const text = InkBox(165, 170, 225, 190);
      expect(inkBalloonInterior(page, text, inkSampleFill(page, text)), isNull);
    });

    test('a balloon open on one side leaks out too', () {
      final page = InkPixels.filled(400, 400, InkRgb.white);
      // A wide sky-coloured band, framed on three sides only.
      _rect(page, 0, 120, 400, 4, InkRgb.black);
      _rect(page, 0, 236, 400, 4, InkRgb.black);
      _letters(page, 165, 170, InkRgb.black);
      const text = InkBox(165, 170, 225, 190);
      expect(inkBalloonInterior(page, text, inkSampleFill(page, text)), isNull);
    });
  });

  test('a gradient box is told from a flat one', () {
    final page = InkPixels.filled(300, 300, InkRgb.white);
    _gradient(page, 20, 20, 200, 120, const InkRgb(26, 20, 51), const InkRgb(77, 51, 128));
    _rect(page, 20, 180, 200, 100, _pink);
    expect(inkIsGradient(page, const InkBox(20, 20, 220, 140)), isTrue);
    expect(inkIsGradient(page, const InkBox(20, 180, 220, 280)), isFalse);
  });

  group('look', () {
    test('white letters with a black outline: white fill, black outline about as wide as drawn', () {
      final page = InkPixels.filled(200, 120, const InkRgb(128, 128, 128));
      // Three outlined letters: a 3 px black rim around 14 × 24 white blocks.
      for (var k = 0; k < 3; k++) {
        final x = 40 + k * 30;
        _rect(page, x - 3, 37, 20, 30, InkRgb.black);
        _rect(page, x, 40, 14, 24, InkRgb.white);
      }
      const region = InkBox(20, 20, 160, 90);
      const line = InkBox(37, 37, 137, 67);
      final mask = inkMask(page, region, [line]);
      final look = inkLook(page, region, mask, inkSampleFill(page, line))!;
      expect(look.text, InkRgb.white);
      expect(look.stroke, InkRgb.black);
      expect(look.strokeWidth, inInclusiveRange(1.5, 4.5));
    });

    test('plain dark red letters: one colour, no outline', () {
      final page = InkPixels.filled(200, 120, _pink);
      _letters(page, 40, 40, _red);
      const region = InkBox(20, 20, 140, 90);
      const line = InkBox(40, 40, 100, 60);
      final look = inkLook(page, region, inkMask(page, region, [line]), inkSampleFill(page, line))!;
      expect(look.text, _red);
      expect(look.stroke, isNull);
    });
  });

  test('repair paints the letters out with the gradient behind them', () {
    const top = InkRgb(20, 20, 60), bottom = InkRgb(80, 60, 140);
    final page = InkPixels.filled(200, 160, InkRgb.white);
    _gradient(page, 0, 0, 200, 160, top, bottom);
    final clean = page.copy();
    _letters(page, 60, 70, InkRgb.white);
    const line = InkBox(60, 70, 120, 90);
    const region = InkBox(50, 60, 130, 100);
    final mask = inkMask(page, region, [line]);
    expect(mask.where((m) => m).length, greaterThan(500));
    final out = page.copy();
    inkRepair(page, out, region, mask, 2);
    for (final (x, y) in [(65, 72), (90, 80), (110, 88)]) {
      expect(out.at(x, y).distance(clean.at(x, y)), lessThan(12), reason: 'at $x,$y');
    }
    expect(out.at(10, 10), clean.at(10, 10), reason: 'outside the region nothing changes');
  });

  test('plan: a big outlined word on art is a sound effect and is left as drawn', () {
    final page = InkPixels.filled(400, 400, _sky);
    _rect(page, 100, 100, 200, 80, InkRgb.white);
    final out = page.copy();
    final plan = inkPlan(page, out, text: const InkBox(100, 100, 300, 180), lines: const [InkBox(100, 100, 300, 180)], usualThickness: 20);
    expect(plan, isNull);
    expect(out.rgba, page.rgba);
    // With "skip unsure text" off it is translated, repaired on the art.
    expect(
      inkPlan(page, out, text: const InkBox(100, 100, 300, 180), lines: const [InkBox(100, 100, 300, 180)], usualThickness: 20, skipEffects: false),
      isNotNull,
    );
  });

  test('plan: a flat closed balloon is filled in its shape and lettered in the original colour, capped at its size', () {
    final page = InkPixels.filled(400, 400, _sky);
    _rect(page, 110, 140, 160, 90, _pink);
    _frame(page, 110, 140, 160, 90, 4, InkRgb.black);
    _letters(page, 165, 170, _red);
    final out = page.copy();
    final plan = inkPlan(page, out, text: const InkBox(165, 170, 225, 190), lines: const [InkBox(165, 170, 225, 190)], usualThickness: 20)!;
    expect(plan.closed, isTrue);
    expect(plan.narration, isTrue);
    expect(plan.textColour, _red);
    expect(plan.maxSize, closeTo(22, 0.01));
    expect(out.at(170, 180), _pink);
    expect(out.at(20, 20), _sky);
  });


  test('two touching balloons read as one group are split per balloon', () {
    final page = InkPixels.filled(400, 320, _sky);
    _ellipse(page, 150, 130, 80, 50, InkRgb.white, InkRgb.black);
    _ellipse(page, 230, 215, 80, 50, InkRgb.white, InkRgb.black);
    const boxes = [(105, 128), (105, 150), (185, 180), (185, 202)];
    for (final (x, y) in boxes) {
      _letters(page, x + 10, y, InkRgb.black);
    }
    final lines = [
      for (final (i, (x, y)) in boxes.indexed)
        TranslationOcrLine(x / 400, y / 320, 90 / 400, 18 / 320, ['YOU CAME', 'BACK?', 'I NEVER', 'LEFT.'][i], 0.9),
    ];
    final grouped = mangaBalloons(TranslationPage(400, 320, lines), TranslationReadingMode.webtoon);
    expect(grouped.length, 1, reason: 'the core takes the two balloons for one');
    final split = inkSplitByBalloon(grouped, lines, page, TranslationReadingMode.webtoon);
    expect(split.map((b) => b.text), ['YOU CAME BACK?', 'I NEVER LEFT.']);
    expect(split.map((b) => b.lines), [
      [0, 1],
      [2, 3],
    ]);
    expect(split.map((b) => b.id), [1, 2]);
    // One balloon stays one.
    final single = mangaBalloons(TranslationPage(400, 320, lines.sublist(0, 2)), TranslationReadingMode.webtoon);
    expect(identical(inkSplitByBalloon(single, lines, page, TranslationReadingMode.webtoon), single), isTrue);
  });

  test('a joined two-lobe balloon is split where the lines\' centring axis jumps; left-aligned text is not', () {
    final page = InkPixels.filled(400, 320, _sky);
    // One shape: both outlines, then both insides white, so the lobes share one inside.
    _ellipse(page, 150, 130, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 230, 215, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 150, 130, 77, 47, InkRgb.white, InkRgb.white);
    _ellipse(page, 230, 215, 77, 47, InkRgb.white, InkRgb.white);
    const boxes = [(100, 128), (110, 150), (190, 180), (195, 202)];
    for (final (x, y) in boxes) {
      _letters(page, x + 10, y, InkRgb.black);
    }
    final lines = [
      for (final (i, (x, y)) in boxes.indexed)
        TranslationOcrLine(x / 400, y / 320, (i.isEven ? 90 : 70) / 400, 18 / 320, ['YOU CAME', 'BACK?', 'I NEVER', 'LEFT.'][i], 0.9),
    ];
    final grouped = mangaBalloons(TranslationPage(400, 320, lines), TranslationReadingMode.webtoon);
    expect(grouped.length, 1);
    final split = inkSplitByBalloon(grouped, lines, page, TranslationReadingMode.webtoon);
    expect(split.map((b) => b.text), ['YOU CAME BACK?', 'I NEVER LEFT.']);
    // Left-aligned lines keep their left edge: one part.
    const aligned = [
      TranslationOcrLine(0.25, 0.4, 0.3, 0.05, 'THAT NIGHT,', 0.9),
      TranslationOcrLine(0.25, 0.46, 0.5, 0.05, 'THE CLAN RETURNED', 0.9),
    ];
    final narration = mangaBalloons(const TranslationPage(400, 320, aligned), TranslationReadingMode.webtoon);
    expect(inkSplitByBalloon(narration, aligned, InkPixels.filled(400, 320, InkRgb.white), TranslationReadingMode.webtoon).length, 1);
  });

  test('in a joined two-lobe balloon each part is lettered around its own text, not the seam', () {
    final page = InkPixels.filled(400, 320, _sky);
    _ellipse(page, 150, 130, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 230, 215, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 150, 130, 77, 47, InkRgb.white, InkRgb.white);
    _ellipse(page, 230, 215, 77, 47, InkRgb.white, InkRgb.white);
    // Long centred blocks in each lobe.
    const first = InkBox(95, 105, 205, 150), second = InkBox(175, 195, 285, 240);
    for (final b in [first, second]) {
      _rect(page, b.left.toInt() + 4, b.top.toInt() + 4, b.width.toInt() - 8, 14, InkRgb.black);
      _rect(page, b.left.toInt() + 14, b.top.toInt() + 26, b.width.toInt() - 28, 14, InkRgb.black);
    }
    final out = page.copy();
    final a = inkPlan(page, out, text: first, lines: const [InkBox(99, 109, 201, 123), InkBox(109, 131, 191, 145)])!;
    final b = inkPlan(page, out, text: second, lines: const [InkBox(179, 199, 281, 213), InkBox(189, 221, 271, 235)])!;
    expect(a.closed && b.closed, isTrue, reason: 'both lobes share one closed inside');
    // Each box sits around its own text: the first lobe's above the second's, neither centred on the seam.
    expect((a.textBox.midY - first.midY).abs(), lessThan(12));
    expect((b.textBox.midY - second.midY).abs(), lessThan(12));
    expect((a.textBox.midX - first.midX).abs(), lessThan(12));
    expect((b.textBox.midX - second.midX).abs(), lessThan(12));
    expect(a.textBox.bottom, lessThanOrEqualTo(b.textBox.top + 10));
  });

  test('in a two-lobe balloon, text near the seam is kept inside its own lobe\'s outline', () {
    final page = InkPixels.filled(400, 320, _sky);
    _ellipse(page, 150, 130, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 230, 215, 80, 50, InkRgb.black, InkRgb.black);
    _ellipse(page, 150, 130, 77, 47, InkRgb.white, InkRgb.white);
    _ellipse(page, 230, 215, 77, 47, InkRgb.white, InkRgb.white);
    // Two lines low and right in the first lobe, against the seam where it joins the second (the user's page).
    const text = InkBox(140, 128, 220, 172);
    const lines = [InkBox(140, 128, 220, 148), InkBox(150, 152, 210, 172)];
    for (final l in lines) {
      _rect(page, l.left.toInt() + 2, l.top.toInt() + 2, l.width.toInt() - 4, 14, InkRgb.black);
    }
    final plan = inkPlan(page, page.copy(), text: text, lines: lines)!;
    expect(plan.closed, isTrue, reason: 'the two lobes are one closed inside');
    bool inLobe(double x, double y) {
      bool e(double cx, double cy) => ((x - cx) / 77) * ((x - cx) / 77) + ((y - cy) / 47) * ((y - cy) / 47) <= 1;
      return e(150, 130) || e(230, 215);
    }
    final b = plan.textBox;
    for (final (x, y) in [(b.left, b.top), (b.right, b.top), (b.left, b.bottom), (b.right, b.bottom), (b.left, b.midY), (b.right, b.midY)]) {
      expect(inLobe(x, y), isTrue, reason: 'point $x,$y is outside the outline');
    }
  });

  group('text touching its outline', () {
    // An ellipse whose text overruns its left outline (recognised boxes are loose).
    InkPixels overrun(InkRgb Function(int x, int y) fill) {
      // Art far from the balloon colours, so a flood that leaks shows.
      final page = InkPixels.filled(300, 200, const InkRgb(200, 230, 150));
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 300; x++) {
          final e = ((x - 150) / 95) * ((x - 150) / 95) + ((y - 100) / 70) * ((y - 100) / 70);
          final inText = x >= 52 && x < 162 && y >= 85 && y < 115;
          if (inText && (x + y) % 4 < 2 && e <= 1) {
            page.set(x, y, InkRgb.black);
          } else if (e <= 1) {
            page.set(x, y, fill(x, y));
          } else if (e <= 1.1) {
            page.set(x, y, InkRgb.black);
          }
        }
      }
      return page;
    }

    const text = InkBox(52, 85, 162, 115);
    bool outlineKept(InkPixels page, InkPixels out) {
      // Along the outline's row band, every outline pixel is as drawn.
      for (var y = 88; y < 112; y++) {
        for (var x = 50; x < 62; x++) {
          final e = ((x - 150) / 95) * ((x - 150) / 95) + ((y - 100) / 70) * ((y - 100) / 70);
          if (e > 1.0 && e <= 1.1 && out.at(x, y) != page.at(x, y)) return false;
        }
      }
      return true;
    }

    test('a flat balloon is still found as closed and its outline stays', () {
      final page = overrun((_, _) => InkRgb.white);
      final out = page.copy();
      final plan = inkPlan(page, out, text: text, lines: const [text])!;
      expect(plan.closed, isTrue);
      expect(outlineKept(page, out), isTrue);
      expect(out.at(100, 100), InkRgb.white, reason: 'the letters inside are cleared');
    });

    test('on a gradient balloon the outline is not taken for ink or repaired', () {
      final page = overrun((_, y) => InkRgb(60 + y ~/ 2, 60 + y ~/ 2, 160));
      final out = page.copy();
      final plan = inkPlan(page, out, text: text, lines: const [text])!;
      expect(plan.closed, isTrue);
      expect(outlineKept(page, out), isTrue);
      expect(out.at(101, 100).distance(page.at(120, 70)) < 200, isTrue);
    });
  });

  group('outline read as a glyph', () {
    // A white balloon 100..300 × 60..140 with a 4 px outline; the line starts on the left outline.
    InkPixels balloon() {
      final page = InkPixels.filled(400, 200, _sky);
      _rect(page, 100, 60, 200, 80, InkRgb.white);
      _frame(page, 100, 60, 200, 80, 4, InkRgb.black);
      return page;
    }

    test('a leading "/" or "1" on the outline is dropped, and the box shrinks with it', () {
      final page = balloon();
      final interior = inkBalloonInterior(page, const InkBox(120, 90, 280, 110), InkRgb.white)!.rect;
      for (final mark in ['/', '/1', '|', '1', 'l']) {
        final text = '$mark HELLO THERE';
        final line = TranslationOcrLine(98 / 400, 90 / 200, 180 / 400, 20 / 200, text, 0.9);
        final out = inkTrimOutlineTokens(line, interior, 400, 200);
        expect(out.text, 'HELLO THERE', reason: mark);
        expect(out.x * 400, greaterThan(100));
      }
      // Several marks in one token go as well.
      expect(inkTrimOutlineTokens(TranslationOcrLine(98 / 400, 0.45, 0.45, 0.1, '// HELLO', 0.9), interior, 400, 200).text, 'HELLO');
      // A trailing mark on the right outline goes too.
      expect(inkTrimOutlineTokens(TranslationOcrLine(150 / 400, 0.45, 152 / 400, 0.1, 'HELLO THERE |', 0.9), interior, 400, 200).text, 'HELLO THERE');
    });

    test('a real "I" or a mark well inside the balloon stays, and nothing is dropped without a balloon', () {
      final page = balloon();
      final interior = inkBalloonInterior(page, const InkBox(120, 90, 280, 110), InkRgb.white)!.rect;
      const inside = TranslationOcrLine(140 / 400, 0.45, 120 / 400, 0.1, "I WON'T LOSE", 0.9);
      expect(inkTrimOutlineTokens(inside, interior, 400, 200).text, "I WON'T LOSE");
      const edge = TranslationOcrLine(98 / 400, 0.45, 0.45, 0.1, '/ HELLO', 0.9);
      expect(inkTrimOutlineTokens(edge, null, 400, 200).text, '/ HELLO');
    });
  });

  test('a line no balloon took (a big first letter) is cleared with the balloon it sits in', () {
    const top = InkRgb(20, 20, 60), bottom = InkRgb(80, 60, 140);
    final page = InkPixels.filled(300, 220, _sky);
    _gradient(page, 60, 50, 160, 120, top, bottom);
    _frame(page, 56, 46, 168, 128, 4, InkRgb.black);
    _letters(page, 120, 100, InkRgb.white);
    // The first letter, read as its own low-confidence line.
    _rect(page, 92, 96, 16, 26, InkRgb.white);
    final out = page.copy();
    final plan = inkPlan(page, out, text: const InkBox(120, 98, 182, 124), lines: const [InkBox(120, 98, 182, 124)], stray: const [InkBox(92, 96, 108, 122), InkBox(10, 10, 30, 20)])!;
    expect(plan.closed, isTrue);
    // Same row, left of the letter: the gradient there is what the letter's place gets.
    expect(out.at(100, 110).distance(page.at(80, 110)), lessThan(24), reason: 'the first letter is cleared');
    expect(out.at(20, 15), page.at(20, 15), reason: 'a line elsewhere is left alone');
    // Without it, the letter stays.
    final before = page.copy();
    inkPlan(page, before, text: const InkBox(120, 98, 182, 124), lines: const [InkBox(120, 98, 182, 124)]);
    expect(before.at(100, 110), InkRgb.white);
  });

  test('original capitals', () {
    expect(inkOriginalUpper(['YOU CAME BACK?', 'AFTER ALL']), isTrue);
    expect(inkOriginalUpper(['You came back?']), isFalse);
    expect(inkOriginalUpper(['戻ってきたの？']), isFalse);
    expect(inkOriginalUpper(['OK']), isFalse, reason: 'too few letters');
  });

  group('webtoon tiles', () {
    test('a tall page is read in overlapping tiles 1.5 × as tall as wide; a short one whole', () {
      expect(mangaOcrTiles(800, 1200), [(0, 1200)]);
      expect(mangaOcrTiles(800, 1500), [(0, 1500)]);
      final tiles = mangaOcrTiles(800, 9600);
      expect(tiles.first, (0, 1200));
      expect(tiles[1].$1, 960, reason: '20% overlap');
      final (lastTop, lastH) = tiles.last;
      expect(lastTop + lastH, 9600);
    });

    test('a later tile drops only copies of an earlier tile\'s lines, never lines of its own tile', () {
      const a1 = TranslationOcrLine(0.1, 0.10, 0.3, 0.02, 'YOU CAME BACK?', 0.9);
      const a2 = TranslationOcrLine(0.1, 0.115, 0.3, 0.02, 'AFTER ALL THIS TIME?', 0.9);
      const copy = TranslationOcrLine(0.1, 0.101, 0.3, 0.018, 'YOU CAME BACK?', 0.9);
      const next = TranslationOcrLine(0.4, 0.3, 0.3, 0.02, 'I REMEMBER', 0.9);
      final joined = mangaJoinTiles([
        [a1, a2],
        [copy, next],
      ]);
      expect(joined.map((l) => l.text), ['YOU CAME BACK?', 'AFTER ALL THIS TIME?', 'I REMEMBER']);
    });
  });

  group('walled-in text (item 22b)', () {
    const text = InkBox(100, 100, 300, 160);
    test('a flood a few pixels past the text is the outline walling in its own letters', () {
      // Line height 30: grown 0.25 L + 3 = 10.5 px.
      expect(toneWalledInText(text, const InkBox(92, 91, 309, 170), 30), isTrue);
    });
    test('a flood further out than 0.25 L + 3 px is a real balloon', () {
      expect(toneWalledInText(text, const InkBox(85, 100, 300, 160), 30), isFalse);
      expect(toneWalledInText(text, const InkBox(100, 100, 300, 175), 30), isFalse);
    });
  });
}
