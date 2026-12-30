/// A light touch of in-app shine over a card, a little stronger per grade (CARD_SPEC section 4 "Animated in app"): a
/// soft glare that follows the tilt on every grade from Uncommon, a faint foil tint from Epic and a few small glints
/// from Legendary (iOS `Cards/CardShine.swift`). Gradients and a small canvas only, clipped to the card's rounded rect.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../core/cards.dart';

/// The repeatable 0..1 value per step the effects share (iOS `CardMotion.noise`).
double cardNoise(double step) {
  final value = math.sin(step * 12.9898) * 43758.5453;
  return value - value.floorToDouble();
}

/// Where the light shows: the detail view at full strength, peeking neighbours a little lower, thumbnails lower still.
enum CardShineContext {
  detail(1),
  neighbour(0.8),
  thumbnail(0.7);

  const CardShineContext(this.intensity);
  final double intensity;
}

class CardShineStyle {
  const CardShineStyle({
    this.glare = 0,
    this.glareWidth = 0.22,
    this.glareColor = const Color(0xFFFFFFFF),
    this.foil = const [],
    this.foilOpacity = 0,
    this.glints = 0,
    this.glintColor = const Color(0xFFFFFFFF),
  });

  /// The glare band's peak opacity, half width (fraction of the diagonal) and colour.
  final double glare;
  final double glareWidth;
  final Color glareColor;

  /// The foil tint's colours (repeated across the card) and opacity; empty for none.
  final List<Color> foil;
  final double foilOpacity;

  /// Small four-point glints twinkling at fixed spots.
  final int glints;
  final Color glintColor;

  /// The glare never goes brighter than this, so faces under it stay readable.
  static const maxGlare = 0.3;

  static const gold = [Color(0xFFFBBF24), Color(0xFFFFF3C4), Color(0xFFF59E0B)];
  static const violet = [Color(0xFFC026D3), Color(0xFF818CF8), Color(0xFFE879F9)];
  static const aurora = [Color(0xFF22D3EE), Color(0xFF8B5CF6), Color(0xFFF472B6)];
  static const prism = [
    Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF00C7BE), Color(0xFF007AFF), Color(0xFFAF52DE), //
  ];

  static CardShineStyle of(CardGrade grade) => switch (grade) {
        CardGrade.common => const CardShineStyle(),
        CardGrade.uncommon => const CardShineStyle(glare: 0.12, glareWidth: 0.3),
        CardGrade.rare => const CardShineStyle(glare: 0.2, glareColor: Color(0xFFE6F0FF)),
        CardGrade.epic => const CardShineStyle(glare: 0.22, foil: violet, foilOpacity: 0.1),
        CardGrade.legendary => const CardShineStyle(
            glare: 0.25, glareColor: Color(0xFFFFF3D6), foil: gold, foilOpacity: 0.12, glints: 3, glintColor: Color(0xFFFFF1B8)),
        CardGrade.mythic => const CardShineStyle(glare: 0.26, foil: aurora, foilOpacity: 0.12, glints: 4, glintColor: Color(0xFFCFFAFE)),
        CardGrade.secret => const CardShineStyle(glare: 0.28, foil: prism, foilOpacity: 0.12, glints: 5),
      };

  /// The pack's own shine effects drawn live (holo, foil, sparkles, star dust): a little stronger on screen than in
  /// prints, x1.25 for Rare and Epic, x1.3 for Legendary and up.
  static double packOpacity(double opacity, String effect, CardGrade grade) {
    if (!const ['holo_rainbow', 'foil_noise', 'sparkle_burst', 'star_dust'].contains(effect)) return opacity;
    final boost = switch (grade) {
      CardGrade.common || CardGrade.uncommon => 1.0,
      CardGrade.rare || CardGrade.epic => 1.25,
      CardGrade.legendary || CardGrade.mythic || CardGrade.secret => 1.3,
    };
    return math.min(opacity * boost, math.max(opacity, 0.85));
  }

  /// The glare band's centre along the card's diagonal (0 top-leading .. 1 bottom-trailing): follows the tilt, with a
  /// slow drift so it still breathes when the phone is still.
  static double glarePosition({required Offset tilt, double? time}) {
    final drift = time == null ? 0 : 0.06 * math.sin(time / 2.6);
    return 0.5 + 0.42 * (tilt.dx + tilt.dy) / 2 + drift;
  }

  /// The band's gradient stops, clamped inside 0..1 and in order.
  static (List<Color>, List<double>) bandStops({required double center, required double width, required Color color, required double peak}) {
    double clamp(double v, double lo, double hi) => math.min(math.max(v, lo), hi);
    final lower = clamp(center - width, 0, 1);
    final mid = clamp(center, lower, 1);
    final upper = clamp(center + width, mid, 1);
    return (
      [
        color.withValues(alpha: 0),
        color.withValues(alpha: peak * 0.45),
        color.withValues(alpha: peak),
        color.withValues(alpha: peak * 0.45),
        color.withValues(alpha: 0),
      ],
      [
        lower,
        clamp(center - width * 0.35, lower, mid),
        mid,
        clamp(center + width * 0.35, mid, upper),
        upper,
      ],
    );
  }

  /// Where glint [index] sits, as fractions of the card, well inside its edges.
  static Offset glintSpot(int index) {
    final seed = index + 7.0;
    return Offset(0.15 + 0.7 * cardNoise(seed), 0.12 + 0.76 * cardNoise(seed + 0.37));
  }

  /// A glint's largest radius, as a fraction of the card's width.
  static const glintRadius = 0.03;
}

/// The shine over a card. [time] null draws the still version (Reduce Motion, thumbnails, peeking neighbours). Clips
/// itself to the card's rounded rect, so nothing draws past the card.
class CardShineLayer extends StatelessWidget {
  const CardShineLayer({super.key, required this.grade, this.tilt = Offset.zero, this.time, this.shineContext = CardShineContext.detail, this.radiusFraction = 0.024});
  final CardGrade grade;
  final Offset tilt;
  final double? time;
  final CardShineContext shineContext;

  /// The card's corner radius as a fraction of its width (iOS 2.4 %; the Flutter face uses 5 %).
  final double radiusFraction;

  @override
  Widget build(BuildContext context) {
    final style = CardShineStyle.of(grade);
    if (style.glare <= 0 && style.foil.isEmpty && style.glints == 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          size: Size.infinite,
          painter: CardShinePainter(style: style, tilt: tilt, time: time, strength: shineContext.intensity, radiusFraction: radiusFraction),
        ),
      ),
    );
  }
}

class CardShinePainter extends CustomPainter {
  const CardShinePainter({required this.style, required this.tilt, required this.time, required this.strength, this.radiusFraction = 0.024});
  final CardShineStyle style;
  final Offset tilt;
  final double? time;
  final double strength;
  final double radiusFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(size.width * radiusFraction)));
    if (style.foil.isNotEmpty) _foil(canvas, rect);
    if (style.glare > 0) _glare(canvas, rect);
    if (style.glints > 0) _glints(canvas, size);
    canvas.restore();
  }

  /// The foil tint: the colours repeated along the diagonal, shifted by the tilt, overlaid.
  void _foil(Canvas canvas, Rect rect) {
    final shift = (tilt.dx - tilt.dy) * 0.5 + (time == null ? 0 : 0.08 * math.sin(time! / 3.4));
    final colors = [...style.foil, ...style.foil, ...style.foil];
    final shader = LinearGradient(
      colors: colors,
      begin: Alignment(-3 + shift * 2, -3 + shift * 2),
      end: Alignment(5 + shift * 2, 5 + shift * 2),
    ).createShader(rect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.overlay
        ..color = const Color(0xFFFFFFFF).withValues(alpha: style.foilOpacity * strength),
    );
  }

  /// The glare: a soft band across the diagonal that slides with the tilt.
  void _glare(Canvas canvas, Rect rect) {
    final (colors, stops) = CardShineStyle.bandStops(
      center: CardShineStyle.glarePosition(tilt: tilt, time: time),
      width: style.glareWidth,
      color: style.glareColor,
      peak: math.min(style.glare * strength, CardShineStyle.maxGlare),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors, stops: stops).createShader(rect)
        ..blendMode = BlendMode.screen,
    );
  }

  void _glints(Canvas canvas, Size size) {
    for (var index = 0; index < style.glints; index++) {
      final spot = CardShineStyle.glintSpot(index);
      final seed = index + 7.0;
      final period = 1.8 + 1.6 * cardNoise(seed + 3);
      final t = time;
      final wave = t == null ? (index == 0 ? 0.8 : 0.0) : math.max(0.0, math.sin(2 * math.pi * (t / period + cardNoise(seed + 5))));
      if (wave <= 0.05) continue;
      final radius = size.width * CardShineStyle.glintRadius * (0.6 + 0.4 * cardNoise(seed + 9)) * wave;
      canvas.drawPath(
        glint(Offset(spot.dx * size.width, spot.dy * size.height), radius),
        Paint()..color = style.glintColor.withValues(alpha: 0.7 * wave * strength),
      );
    }
  }

  /// A four-point star.
  static Path glint(Offset p, double radius) {
    final waist = radius * 0.18;
    return Path()
      ..moveTo(p.dx, p.dy - radius)
      ..quadraticBezierTo(p.dx + waist, p.dy - waist, p.dx + radius, p.dy)
      ..quadraticBezierTo(p.dx + waist, p.dy + waist, p.dx, p.dy + radius)
      ..quadraticBezierTo(p.dx - waist, p.dy + waist, p.dx - radius, p.dy)
      ..quadraticBezierTo(p.dx - waist, p.dy - waist, p.dx, p.dy - radius)
      ..close();
  }

  @override
  bool shouldRepaint(CardShinePainter old) => old.tilt != tilt || old.time != time || old.style != style || old.strength != strength;
}
