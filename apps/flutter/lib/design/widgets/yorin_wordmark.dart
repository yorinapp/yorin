import 'package:flutter/widgets.dart';

/// The outlined "Yorin" wordmark (iOS `YorinWordmark`): the O is the ring and the star dots the i, the star always
/// in the accent. Drawn from the same paths as `YorinWordmarkLetters.svg` and `YorinWordmarkStar.svg` (viewBox
/// -1.8 -74 230.4 79).
class YorinWordmark extends StatelessWidget {
  const YorinWordmark({super.key, required this.color, this.height = 34, this.semanticLabel = 'Yorin'});

  final Color color;
  final double height;
  final String semanticLabel;

  static const _aspect = 230.4 / 79;

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticLabel,
        excludeSemantics: true,
        child: SizedBox(
          width: height * _aspect,
          height: height,
          child: CustomPaint(painter: _WordmarkPainter(color)),
        ),
      );
}

class _WordmarkPainter extends CustomPainter {
  _WordmarkPainter(this.color);

  final Color color;

  static const _star = Color(0xFFFFC27A);

  static Path _letters() {
    final p = Path();
    // Y
    p
      ..moveTo(29.5, -28)
      ..lineTo(2.2, -70)
      ..lineTo(15.5, -70)
      ..lineTo(36.8, -36.5)
      ..lineTo(30.6, -36.5)
      ..lineTo(51.9, -70)
      ..lineTo(65, -70)
      ..lineTo(37.5, -28)
      ..close()
      ..moveTo(27.9, 0)
      ..lineTo(27.9, -35.2)
      ..lineTo(39.4, -35.2)
      ..lineTo(39.4, 0)
      ..close();
    // r
    p
      ..moveTo(115, 0)
      ..lineTo(115, -48)
      ..lineTo(126, -48)
      ..lineTo(126, 0)
      ..close()
      ..moveTo(126, -26.7)
      ..lineTo(122.2, -28.6)
      ..quadraticBezierTo(122.2, -37.7, 126.25, -43.35)
      ..quadraticBezierTo(130.3, -49, 138.5, -49)
      ..quadraticBezierTo(142.1, -49, 145, -47.7)
      ..quadraticBezierTo(147.9, -46.4, 150.4, -43.5)
      ..lineTo(143.2, -36.1)
      ..quadraticBezierTo(141.9, -37.5, 140.3, -38.1)
      ..quadraticBezierTo(138.7, -38.7, 136.6, -38.7)
      ..quadraticBezierTo(132, -38.7, 129, -35.8)
      ..quadraticBezierTo(126, -32.9, 126, -26.7)
      ..close();
    // i
    p
      ..moveTo(157.5, 0)
      ..lineTo(157.5, -48)
      ..lineTo(168.5, -48)
      ..lineTo(168.5, 0)
      ..close();
    // n
    p
      ..moveTo(213.6, 0)
      ..lineTo(213.6, -27.7)
      ..quadraticBezierTo(213.6, -32.5, 210.55, -35.6)
      ..quadraticBezierTo(207.5, -38.7, 202.72, -38.7)
      ..quadraticBezierTo(199.47, -38.7, 196.99, -37.3)
      ..quadraticBezierTo(194.5, -35.9, 193.1, -33.4)
      ..quadraticBezierTo(191.7, -30.9, 191.7, -27.7)
      ..lineTo(187.4, -30.1)
      ..quadraticBezierTo(187.4, -35.6, 189.8, -39.85)
      ..quadraticBezierTo(192.2, -44.1, 196.44, -46.55)
      ..quadraticBezierTo(200.68, -49, 206.04, -49)
      ..quadraticBezierTo(211.4, -49, 215.6, -46.25)
      ..quadraticBezierTo(219.8, -43.5, 222.2, -39.15)
      ..quadraticBezierTo(224.6, -34.8, 224.6, -30.1)
      ..lineTo(224.6, 0)
      ..close()
      ..moveTo(180.7, 0)
      ..lineTo(180.7, -48)
      ..lineTo(191.7, -48)
      ..lineTo(191.7, 0)
      ..close();
    return p;
  }

  /// The O: a ring whose hole sits up and to the right (even-odd).
  static Path _ring() => Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: const Offset(54.57 + 25.655, -23.47), radius: 25.655))
    ..addOval(Rect.fromCircle(center: const Offset(65.89 + 18.4, -27.54), radius: 18.4));

  static Path _starPath() => Path()
    ..moveTo(163.1, -77.6)
    ..cubicTo(165.27, -67.02, 165.27, -67.02, 175.84, -64.86)
    ..cubicTo(165.27, -62.69, 165.27, -62.69, 163.1, -52.12)
    ..cubicTo(160.93, -62.69, 160.93, -62.69, 150.36, -64.86)
    ..cubicTo(160.93, -67.02, 160.93, -67.02, 163.1, -77.6)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 230.4, size.height / 79)
      ..translate(1.8, 74);
    final ink = Paint()..color = color;
    canvas
      ..drawPath(_letters(), ink)
      ..drawPath(_ring(), ink)
      ..drawPath(_starPath(), Paint()..color = _star)
      ..restore();
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.color != color;
}
