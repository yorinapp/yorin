import 'dart:io' show Platform;
import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';

import '../../design/haptics.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../l10n/l10n.dart';

/// iOS `ReaderGlass`: an ultra-thin blur with a black tint and a faint white rim, as a circle or a capsule.
class PlayerGlass extends StatelessWidget {
  const PlayerGlass({super.key, required this.child, this.circle = false, this.tint = 0.3, this.padding, this.radius});

  final Widget child;
  final bool circle;
  final double tint;
  final EdgeInsetsGeometry? padding;

  /// A rounded rectangle of this corner radius instead of a capsule.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final shape = radius != null
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius!), side: const BorderSide(color: Color(0x1FFFFFFF)))
        : circle
        ? const CircleBorder(side: BorderSide(color: Color(0x1FFFFFFF)))
        : const StadiumBorder(side: BorderSide(color: Color(0x1FFFFFFF)));
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: GlassBackdrop(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: shape,
            color: Color.fromRGBO(0, 0, 0, tint + 0.12),
          ),
          child: padding == null ? child : Padding(padding: padding!, child: child),
        ),
      ),
    );
  }
}

/// iOS `PlayerIconButton`: a 17 pt semibold SF Symbol (CupertinoIcons draw thinner, so 19 here) in a 40 pt face, on
/// a glass disc or plain inside a group, with a 44 pt hit area.
class PlayerIconButton extends StatelessWidget {
  const PlayerIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.plain = false,
    this.glyph,
    this.symbol,
  });

  /// Drawn where the host can't draw [symbol] (and while it loads).
  final IconData icon;

  /// The SF Symbol iOS shows, for glyphs CupertinoIcons draws differently (`pip.enter`, `gauge.with.needle`).
  final String? symbol;

  /// Drawn instead of [icon] for a symbol CupertinoIcons lack (`server.rack`).
  final Widget? glyph;
  final String label;
  final VoidCallback onPressed;
  final bool plain;

  static const hitSize = 44.0;

  @override
  Widget build(BuildContext context) {
    final glyph = SizedBox.square(
      dimension: 40,
      child: Center(
        child: this.glyph ??
            (symbol == null
                ? Icon(icon, size: 19, color: const Color(0xFFFFFFFF))
                : SfSymbol(
                    symbol!,
                    size: 17,
                    weight: FontWeight.w600,
                    color: const Color(0xFFFFFFFF),
                    placeholder: Icon(icon, size: 19, color: const Color(0xFFFFFFFF)),
                  )),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.play(HapticEvent.press);
          onPressed();
        },
        child: SizedBox.square(
          dimension: hitSize,
          child: Center(child: plain ? glyph : PlayerGlass(circle: true, child: glyph)),
        ),
      ),
    );
  }
}

/// Icon buttons sharing one translucent capsule.
class PlayerIconGroup extends StatelessWidget {
  const PlayerIconGroup({super.key, required this.children, this.spacing = 2});

  final List<Widget> children;

  /// 2 as iOS `PlayerIconGroup`; the top bar's own group uses 4.
  final double spacing;

  @override
  Widget build(BuildContext context) => PlayerGlass(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: spacing, children: children),
      );
}

/// iOS `AirPlayButton` (an `AVRoutePickerView`, 38 points): the system route picker as a UIKit view on an iPhone or
/// iPad (registered by the Runner as `yorin/airplay_button`), its glyph elsewhere on iOS (parity captures).
class PlayerAirPlayButton extends StatelessWidget {
  const PlayerAirPlayButton({super.key});

  /// AirPlay is an Apple feature: the button shows only where the app runs as iOS.
  static bool get supported => defaultTargetPlatform == TargetPlatform.iOS;

  /// The Runner draws the real picker only on a device; tests (an iOS target on a Mac host) draw the glyph.
  static bool get _native => !kIsWeb && Platform.isIOS;

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.mediaAirPlay,
        button: true,
        child: SizedBox.square(
          dimension: 38,
          child: _native
              ? const UiKitView(viewType: 'yorin/airplay_button')
              : const Center(child: SizedBox(width: 22, height: 20, child: CustomPaint(painter: _AirPlayPainter()))),
        ),
      );
}

/// SF Symbol `airplay.video` as `AVRoutePickerView` draws it: a screen outline open at the bottom with a solid
/// triangle rising into it.
class _AirPlayPainter extends CustomPainter {
  const _AirPlayPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const color = Color(0xFFFFFFFF);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final screen = Path()
      ..moveTo(w * 0.28, h * 0.74)
      ..lineTo(w * 0.12, h * 0.74)
      ..arcToPoint(Offset(w * 0.04, h * 0.66), radius: const Radius.circular(2), clockwise: true)
      ..lineTo(w * 0.04, h * 0.12)
      ..arcToPoint(Offset(w * 0.12, h * 0.04), radius: const Radius.circular(2), clockwise: true)
      ..lineTo(w * 0.88, h * 0.04)
      ..arcToPoint(Offset(w * 0.96, h * 0.12), radius: const Radius.circular(2), clockwise: true)
      ..lineTo(w * 0.96, h * 0.66)
      ..arcToPoint(Offset(w * 0.88, h * 0.74), radius: const Radius.circular(2), clockwise: true)
      ..lineTo(w * 0.72, h * 0.74);
    canvas.drawPath(screen, line);
    final triangle = Path()
      ..moveTo(w * 0.5, h * 0.52)
      ..lineTo(w * 0.76, h * 0.96)
      ..lineTo(w * 0.24, h * 0.96)
      ..close();
    canvas.drawPath(triangle, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_AirPlayPainter old) => false;
}
