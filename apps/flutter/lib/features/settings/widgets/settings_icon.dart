import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/widgets/sf_symbol.dart';

/// The iOS Settings look: a white symbol on a small rounded square of its own colour (`SettingsIcon.swift`).
class SettingsIcon extends StatelessWidget {
  const SettingsIcon({super.key, required this.icon, required this.color, this.size = 29, this.glyph, this.symbol});

  /// The SF Symbol iOS draws (`Image(systemName:)` at 55% of the tile, semibold); [icon] stands in where the host
  /// can't draw it.
  final String? symbol;

  final IconData icon;
  final Color color;
  final double size;

  /// Drawn instead of [icon], for SF Symbols CupertinoIcons lacks (and while [symbol] loads or can't be drawn).
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final base = CupertinoDynamicColor.resolve(color, context);
    // SwiftUI's `color.gradient`: a little lighter at the top.
    final top = Color.lerp(base, const Color(0xFFFFFFFF), 0.12)!;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, base]),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(size * 0.24)),
        ),
        alignment: Alignment.center,
        child: symbol != null
            ? SfSymbol(
                symbol!,
                size: size * 0.55,
                weight: FontWeight.w600,
                color: const Color(0xFFFFFFFF),
                fallback: icon,
                placeholder: glyph == null ? null : SizedBox.square(dimension: size * 0.62, child: glyph),
              )
            : glyph != null
            ? SizedBox.square(dimension: size * 0.62, child: glyph)
            : Icon(icon, size: size * 0.62, color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}

/// SF `puzzlepiece.extension.fill`: a rounded block with a knob on its top and on its right, in white.
class PuzzlePieceGlyph extends StatelessWidget {
  const PuzzlePieceGlyph({super.key, this.color = const Color(0xFFFFFFFF), this.outline = false});

  final Color color;

  /// SF `puzzlepiece.extension` (the outline, as in an empty state) rather than the filled glyph.
  final bool outline;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PuzzlePainter(color, outline));
}

class _PuzzlePainter extends CustomPainter {
  const _PuzzlePainter(this.color, this.outline);

  final Color color;
  final bool outline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final paint = Paint()..color = color;
    if (outline) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.06
        ..strokeJoin = StrokeJoin.round;
    }
    final body = RRect.fromLTRBR(w * 0.04, w * 0.26, w * 0.74, w * 0.92, Radius.circular(w * 0.1));
    final path = Path()
      ..addRRect(body)
      ..addOval(Rect.fromCircle(center: Offset(w * 0.39, w * 0.2), radius: w * 0.14))
      ..addOval(Rect.fromCircle(center: Offset(w * 0.8, w * 0.59), radius: w * 0.14));
    // As one outline: the knobs joined to the block.
    canvas.drawPath(outline ? Path.combine(PathOperation.union, Path()..addRRect(body), path) : path, paint);
  }

  @override
  bool shouldRepaint(_PuzzlePainter oldDelegate) => oldDelegate.color != color || oldDelegate.outline != outline;
}

/// SF `clock.arrow.circlepath`: a clock whose rim is an arrow turning anticlockwise, the head on the left pointing
/// down, with hands at twelve and half past four. In white; traced from the simulator.
class ClockArrowCirclepathGlyph extends StatelessWidget {
  const ClockArrowCirclepathGlyph({super.key, this.color = const Color(0xFFFFFFFF)});

  /// The glyph's colour; white on a settings tile, the text colour in a list (Search's recent searches).
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ClockArrowPainter(color));
}

class _ClockArrowPainter extends CustomPainter {
  const _ClockArrowPainter(this.white);

  final Color white;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.shortestSide;
    final c = size.center(Offset.zero);
    final rim = Paint()
      ..color = white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.round;
    // From the lower left, round by the bottom, right and top, to just above the left.
    const start = 148 * math.pi / 180;
    const sweep = -313 * math.pi / 180;
    canvas.drawArc(Rect.fromCircle(center: c, radius: w * 0.38), start, sweep, false, rim);
    final head = Path()
      ..moveTo(c.dx - w * 0.52, c.dy - w * 0.08)
      ..lineTo(c.dx - w * 0.24, c.dy - w * 0.08)
      ..lineTo(c.dx - w * 0.38, c.dy + w * 0.11)
      ..close();
    canvas.drawPath(
      head,
      Paint()
        ..color = white
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = w * 0.03
        ..style = PaintingStyle.fill,
    );
    final hands = Paint()
      ..color = white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.065
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - w * 0.22)
        ..lineTo(c.dx, c.dy + w * 0.02)
        ..lineTo(c.dx + w * 0.12, c.dy + w * 0.16),
      hands,
    );
  }

  @override
  bool shouldRepaint(_ClockArrowPainter oldDelegate) => oldDelegate.white != white;
}
