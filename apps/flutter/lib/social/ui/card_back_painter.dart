/// The card back (Cards v1.2 "Pull back" pattern with the "Halo" layout), drawn with a `CustomPainter` in the
/// design's 750 x 1050 space, scaled to the card (iOS `CardBackArt.swift`, `CardBackRenderer.swift`; the specs are in
/// `tools/cards/CARD_SPEC.md`). The same drawing paints the live view and the exported PNG.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart' show uiFontFamily;
import '../core/cards.dart';

Color _hex(String hex, [double alpha = 1]) {
  final v = int.parse(hex.substring(1), radix: 16);
  return Color(0xFF000000 | v).withValues(alpha: alpha);
}

/// The card back's colours per stored grade (the `G` table of the approved design). Mythic adds an aurora and
/// Secret a star field.
class CardBackPalette {
  const CardBackPalette({
    required this.accent,
    required this.deep,
    required this.light,
    required this.inner,
    required this.outer,
    required this.ink,
    required this.strength,
    required this.metal,
    this.aurora = false,
    this.stars = false,
  });

  final String accent;
  final String deep;
  final String light;
  final String inner;
  final String outer;
  final String ink;
  final double strength;
  final List<String> metal;
  final bool aurora;
  final bool stars;

  static CardBackPalette of(CardGrade grade) => switch (grade) {
        CardGrade.common => const CardBackPalette(
            accent: '#A9AFB8', deep: '#5E646C', light: '#E6E9ED', inner: '#1A1C20', outer: '#0B0C0E', ink: '#E3E5E9',
            strength: 0.55, metal: ['#E6E9ED', '#A9AFB8', '#5E646C']),
        CardGrade.uncommon => const CardBackPalette(
            accent: '#62CDB8', deep: '#1F8574', light: '#D7FFF6', inner: '#0A231E', outer: '#03100D', ink: '#D5F3EC',
            strength: 0.72, metal: ['#D7FFF6', '#62CDB8', '#1F8574']),
        CardGrade.rare => const CardBackPalette(
            accent: '#AFC4E0', deep: '#5F7898', light: '#F4F8FF', inner: '#141C2B', outer: '#070A10', ink: '#E2EAF6',
            strength: 0.85, metal: ['#F4F8FF', '#AFC4E0', '#4F6A92']),
        CardGrade.epic => const CardBackPalette(
            accent: '#B88CF2', deep: '#7A3FB8', light: '#F2E4FF', inner: '#21123A', outer: '#0D0817', ink: '#E9DCFA',
            strength: 1, metal: ['#F2E4FF', '#B88CF2', '#C04FB0']),
        CardGrade.legendary => const CardBackPalette(
            accent: '#E9C46A', deep: '#A8741E', light: '#FFF1C2', inner: '#2C1F0A', outer: '#120D05', ink: '#F4E7C5',
            strength: 1, metal: ['#FFF1C2', '#E9C46A', '#A8741E']),
        CardGrade.mythic => const CardBackPalette(
            accent: '#9BE7E0', deep: '#7B6CFF', light: '#FFD1F2', inner: '#0E0E15', outer: '#040406', ink: '#E8F2F5',
            strength: 1, metal: ['#5FFFE0', '#8A7CFF', '#FF6CD0'], aurora: true),
        CardGrade.secret => const CardBackPalette(
            accent: '#F6E7C8', deep: '#F2A7C8', light: '#FFFFFF', inner: '#1A1A44', outer: '#070A1E', ink: '#FBF4EA',
            strength: 1, metal: ['#FFFFFF', '#F6E0A8', '#F2A7C8', '#9AA8FF'], stars: true),
      };
}

/// What a back shows: the grade's palette, and (for a real card) the series and "No. 0013 - RANK A".
class CardBackContent {
  const CardBackContent({required this.grade, this.series, this.serial});

  factory CardBackContent.of(YorinCard card) => CardBackContent(grade: card.grade, series: card.seriesTitle, serial: card.serial);

  final CardGrade grade;
  final String? series;
  final int? serial;

  String? get numberLine => serial == null ? null : '№ ${CardSpec.paddedSerial(serial!)} · RANK ${grade.rank}';
  String? get seriesLine => series == null || series!.isEmpty ? null : series!.toUpperCase();
}

/// The back's settings: pattern "Pull back", layout "Halo", title x1.25, logo x1.35, no stats.
abstract final class CardBackDesign {
  static const size = Size(750, 1050);
  static const titleScale = 1.25;
  static const logoScale = 1.35;
  static const ringCenter = Offset(375, 440);
  static const haloCenter = Offset(375, 460);
  static const haloRadius = 260 * logoScale;
  static const logoSize = 120 * logoScale;
  static const seriesBaseline = 950.0;
  static const seriesSize = 9 * titleScale;
  static const numberBaseline = 970.0;
  static const numberSize = 8.0;
  static const seriesMaxWidth = 640.0;
  static const latticeTile = 56.0;

  /// The preview's corner radius: 36 px at the 1500 px master (2.4 % of the width).
  static double cornerRadius(double width) => width * 36 / 1500;

  /// The 70 stars of the Secret back (the design's seeded generator: Park-Miller).
  static List<({Offset center, double radius, double opacity})> stars() {
    var seed = 3;
    double next() {
      seed = (seed * 16807) % 2147483647;
      return (seed - 1) / 2147483646;
    }

    return [
      for (var i = 0; i < 70; i++)
        () {
          final depth = next();
          final x = next() * size.width;
          final y = next() * size.height;
          return (center: Offset(x, y), radius: 0.5 + depth * 1.3, opacity: 0.2 + depth * 0.6);
        }(),
    ];
  }

  static List<(Offset, double)> ringDots() => [
        for (var i = 0; i < 36; i++)
          (
            Offset(ringCenter.dx + 150 * math.cos(i * math.pi / 18), ringCenter.dy + 150 * math.sin(i * math.pi / 18)),
            i % 3 == 0 ? 2.4 : 1.3,
          ),
      ];

  static List<(Offset, Offset)> ringTicks() => [
        for (var i = 0; i < 48; i++)
          (
            Offset(ringCenter.dx + 118 * math.cos(i * math.pi / 24), ringCenter.dy + 118 * math.sin(i * math.pi / 24)),
            Offset(ringCenter.dx + 134 * math.cos(i * math.pi / 24), ringCenter.dy + 134 * math.sin(i * math.pi / 24)),
          ),
      ];
}

class CardBackPainter extends CustomPainter {
  const CardBackPainter(this.content);
  final CardBackContent content;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size, content);

  @override
  bool shouldRepaint(CardBackPainter old) => old.content.grade != content.grade || old.content.series != content.series || old.content.serial != content.serial;

  /// Draws the back scaled uniformly to [size] (5:7).
  static void draw(Canvas canvas, Size size, CardBackContent content) {
    final palette = CardBackPalette.of(content.grade);
    const design = CardBackDesign.size;
    final scale = math.min(size.width / design.width, size.height / design.height);
    canvas.save();
    canvas.translate((size.width - design.width * scale) / 2, (size.height - design.height * scale) / 2);
    canvas.scale(scale);
    final card = Offset.zero & design;
    final r = CardBackDesign.cornerRadius(design.width);
    canvas.clipRRect(RRect.fromRectAndRadius(card, Radius.circular(r)), doAntiAlias: true);
    _background(canvas, palette);
    _extras(canvas, palette);
    canvas.saveLayer(card, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: palette.strength));
    _pullBack(canvas, palette);
    canvas.restore();
    _halo(canvas, palette, content);
    canvas.restore();
  }

  // Background and extras.

  static void _background(Canvas canvas, CardBackPalette p) => _ellipseGradient(
        canvas,
        const Offset(375, 0.42 * 1050),
        const Size(0.85 * 750, 0.85 * 1050),
        [(0, _hex(p.inner)), (1, _hex(p.outer))],
        extend: true,
      );

  static void _extras(Canvas canvas, CardBackPalette p) {
    if (p.aurora) {
      for (final (rect, hex, alpha) in [
        (const Rect.fromLTWH(120 - 380, 180 - 260, 760, 520), '#5FFFE0', 0.18),
        (const Rect.fromLTWH(660 - 400, 880 - 300, 800, 600), '#FF6CD0', 0.16),
        (const Rect.fromLTWH(560 - 300, 300 - 240, 600, 480), '#8A7CFF', 0.2),
      ]) {
        _glow(canvas, rect, hex, alpha);
      }
    }
    if (p.stars) {
      _glow(canvas, const Rect.fromLTWH(560 - 360, 250 - 280, 720, 560), '#F2A7C8', 0.2);
      for (final star in CardBackDesign.stars()) {
        canvas.drawCircle(star.center, star.radius, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: star.opacity));
      }
    }
  }

  // Pattern "Pull back".

  static void _pullBack(Canvas canvas, CardBackPalette p) {
    final accent = p.accent;
    const tile = CardBackDesign.latticeTile;
    final lattice = Path();
    for (var y = 0.0; y < 1050; y += tile) {
      for (var x = 0.0; x < 750; x += tile) {
        lattice
          ..moveTo(x, y + tile / 2)
          ..lineTo(x + tile / 2, y)
          ..lineTo(x + tile, y + tile / 2)
          ..lineTo(x + tile / 2, y + tile)
          ..close();
      }
    }
    _stroke(canvas, lattice, _hex(accent, 0.16), 1);
    // The vignette: black 30 % at the middle fading out by 60 % of its radius.
    _ellipseGradient(
      canvas,
      const Offset(375, 0.43 * 1050),
      const Size(0.7 * 750, 0.7 * 1050),
      [(0, const Color(0x4D000000)), (0.6, const Color(0x00000000))],
      extend: false,
    );
    // The double frame: metal outer line, accent inner line.
    const outer = Rect.fromLTWH(18, 18, 714, 1014);
    _strokeMetal(canvas, RRect.fromRectAndRadius(outer, const Radius.circular(18)), 2, outer, p);
    _stroke(canvas, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(28, 28, 694, 994), const Radius.circular(12))), _hex(accent, 0.55), 1);
    _corners(canvas, accent);
    _edgeMarks(canvas, accent);
    _ring(canvas, accent);
  }

  /// The dotted ring (36 dots) and its 48 ticks round the logo.
  static void _ring(Canvas canvas, String accent) {
    final fill = Paint()..color = _hex(accent, 0.55);
    for (final (center, radius) in CardBackDesign.ringDots()) {
      canvas.drawCircle(center, radius, fill);
    }
    final ticks = Path();
    for (final (a, b) in CardBackDesign.ringTicks()) {
      ticks
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    _stroke(canvas, ticks, _hex(accent, 0.28), 1);
  }

  /// Two arcs (r 70 and 52) round each inner corner, and a small diamond 24 px in.
  static void _corners(Canvas canvas, String accent) {
    for (final (cx, cy, sx, sy) in [(28.0, 28.0, 1.0, 1.0), (722.0, 28.0, -1.0, 1.0), (28.0, 1022.0, 1.0, -1.0), (722.0, 1022.0, -1.0, -1.0)]) {
      final arcs = Path();
      for (final radius in [70.0, 52.0]) {
        arcs
          ..moveTo(cx, cy + sy * radius)
          ..arcToPoint(Offset(cx + sx * radius, cy), radius: Radius.circular(radius), clockwise: sx * sy > 0);
      }
      _stroke(canvas, arcs, _hex(accent, 0.7), 1.2);
      final spot = Offset(cx + sx * 24, cy + sy * 24);
      final diamond = Path()
        ..moveTo(spot.dx, spot.dy - 5 * math.sqrt2)
        ..lineTo(spot.dx + 5 * math.sqrt2, spot.dy)
        ..lineTo(spot.dx, spot.dy + 5 * math.sqrt2)
        ..lineTo(spot.dx - 5 * math.sqrt2, spot.dy)
        ..close();
      _stroke(canvas, diamond, _hex(accent), 1.2);
    }
  }

  /// A star on the middle of each edge.
  static void _edgeMarks(Canvas canvas, String accent) {
    for (final point in const [Offset(375, 26), Offset(375, 1030), Offset(26, 525), Offset(724, 525)]) {
      _text(canvas, '✦', fontSize: 18, color: _hex(accent), at: Offset(point.dx, point.dy + 6));
    }
  }

  // Layout "Halo".

  static void _halo(Canvas canvas, CardBackPalette p, CardBackContent content) {
    const center = CardBackDesign.haloCenter;
    const radius = CardBackDesign.haloRadius;
    _ellipseGradient(
      canvas,
      center,
      const Size(radius, radius),
      [(0, _hex(p.accent, 0.32)), (0.5, _hex(p.accent, 0.08)), (1, _hex(p.accent, 0))],
      extend: false,
    );
    _logo(canvas, p);
    final series = content.seriesLine;
    if (series != null) {
      var size = CardBackDesign.seriesSize;
      const kern = 3.4;
      while (size > 6 && _width(series, size, kern) > CardBackDesign.seriesMaxWidth) {
        size -= 0.25;
      }
      _text(canvas, series, fontSize: size, color: _hex(p.ink, 0.5), kern: kern, at: const Offset(375, CardBackDesign.seriesBaseline), metadata: true);
    }
    final number = content.numberLine;
    if (number != null) {
      _text(canvas, number, fontSize: CardBackDesign.numberSize, color: _hex(p.ink, 0.3), kern: 3, at: const Offset(375, CardBackDesign.numberBaseline), metadata: true);
    }
  }

  /// The logo glyph in the grade's metal gradient, centred on the halo, 95 %.
  static void _logo(Canvas canvas, CardBackPalette p) {
    const size = CardBackDesign.logoSize;
    final painter = TextPainter(
      text: TextSpan(
        text: '栞',
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          fontFamily: 'Hiragino Mincho ProN',
          fontFamilyFallback: const ['Noto Serif CJK JP', 'Noto Serif JP', 'serif'],
          height: 1,
          foreground: Paint()..shader = _metalShader(p, Rect.fromCenter(center: CardBackDesign.haloCenter, width: size, height: size)),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.saveLayer(null, Paint()..color = const Color(0xF2FFFFFF));
    painter.paint(canvas, CardBackDesign.haloCenter - Offset(painter.width / 2, painter.height / 2));
    canvas.restore();
  }

  // Helpers.

  static void _stroke(Canvas canvas, Path path, Color color, double width) => canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );

  static ui.Shader _metalShader(CardBackPalette p, Rect box) {
    final last = math.max(p.metal.length - 1, 1);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [for (final m in p.metal) _hex(m)],
      stops: [for (var i = 0; i < p.metal.length; i++) i / last],
    ).createShader(box);
  }

  static void _strokeMetal(Canvas canvas, RRect rrect, double width, Rect box, CardBackPalette p) => canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = _metalShader(p, box),
      );

  /// A radial gradient stretched to fill the ellipse (SVG's objectBoundingBox radial on a non-square box): stops from
  /// its centre (0) to its rim (1).
  static void _ellipseGradient(Canvas canvas, Offset center, Size radii, List<(double, Color)> stops, {required bool extend}) {
    if (radii.width <= 0 || radii.height <= 0) return;
    canvas.save();
    if (!extend) {
      canvas.clipPath(Path()..addOval(Rect.fromCenter(center: center, width: radii.width * 2, height: radii.height * 2)));
    }
    canvas.translate(center.dx, center.dy);
    canvas.scale(radii.width, radii.height);
    final paint = Paint()
      ..shader = RadialGradient(
        radius: 1,
        colors: [for (final s in stops) s.$2],
        stops: [for (final s in stops) s.$1],
      ).createShader(const Rect.fromLTWH(-1, -1, 2, 2));
    // Far enough to cover the card whatever the scale.
    canvas.drawRect(const Rect.fromLTWH(-20, -20, 40, 40), paint);
    canvas.restore();
  }

  static void _glow(Canvas canvas, Rect rect, String hex, double alpha) => _ellipseGradient(
        canvas,
        rect.center,
        Size(rect.width / 2, rect.height / 2),
        [(0, _hex(hex, alpha)), (1, _hex(hex, 0))],
        extend: false,
      );

  static TextPainter _painter(String string, double fontSize, Color color, double kern, bool metadata) => TextPainter(
        text: TextSpan(
          text: string,
          style: TextStyle(
            fontSize: fontSize,
            color: color,
            letterSpacing: kern,
            fontFamily: metadata ? uiFontFamily : null,
            fontWeight: metadata ? FontWeight.w500 : null,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  static double _width(String string, double size, double kern) => _painter(string, size, const Color(0xFF000000), kern, true).width;

  /// One line centred on [at].dx with its baseline on [at].dy (SVG text-anchor middle; the letter spacing after the
  /// last glyph counts, as in the browser).
  static void _text(Canvas canvas, String string, {required double fontSize, required Color color, double kern = 0, required Offset at, bool metadata = false}) {
    final tp = _painter(string, fontSize, color, kern, metadata);
    final baseline = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(at.dx - tp.width / 2, at.dy - baseline));
  }
}

/// The back on screen, drawn live (the same drawing as the exports).
class CardBackView extends StatelessWidget {
  const CardBackView({super.key, required this.content, this.label});
  final CardBackContent content;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: AspectRatio(aspectRatio: 5 / 7, child: CustomPaint(painter: CardBackPainter(content), size: Size.infinite)),
      );
}

/// The print-ready back as a PNG, [width] px wide (1500 x 2100 at the master size).
Future<Uint8List?> renderCardBackPng(CardBackContent content, {double width = 1500}) async {
  final size = Size(width.roundToDouble(), (width * 7 / 5).roundToDouble());
  final recorder = ui.PictureRecorder();
  CardBackPainter.draw(Canvas(recorder), size, content);
  final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data?.buffer.asUint8List();
}
