import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../../design/tokens.dart';

/// The cold-launch intro (iOS `Shell/LaunchIntro.swift`, docs/brand-launch-animation.md): the Crescent O's
/// crescent sweeps around a faint ring, the star lights with a soft bloom, then the logo eases out over the first
/// screen. The app is built and running underneath; the intro covers it for 640 ms plus the 340 ms exit. Once per
/// process. Reduce Motion shows the finished logo and only fades.

/// A CSS cubic-bezier timing function.
@immutable
class IntroCurve {
  const IntroCurve(this.x1, this.y1, this.x2, this.y2);

  static const easeOut = IntroCurve(0, 0, 0.58, 1);

  final double x1, y1, x2, y2;

  double value(double x) {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    // Solve x(t) = x by bisection (monotonic for 0 <= x1, x2 <= 1), then return y(t).
    var low = 0.0;
    var high = 1.0;
    var param = x;
    for (var i = 0; i < 24; i++) {
      if (_component(param, x1, x2) < x) {
        low = param;
      } else {
        high = param;
      }
      param = (low + high) / 2;
    }
    return _component(param, y1, y2);
  }

  static double _component(double t, double p1, double p2) {
    final rest = 1 - t;
    return 3 * rest * rest * t * p1 + 3 * rest * t * t * p2 + t * t * t;
  }
}

/// Every animated value at one moment, from the same timings and curves as the desktop CSS.
@immutable
class IntroFrame {
  const IntroFrame({
    this.turn = 0,
    this.markScale = 1,
    this.sweep = 1,
    this.glow = 0.6,
    this.glowScale = 1.04,
    this.star = 1,
    this.starScale = 1,
    this.starTurn = 0,
    this.flare = 0,
    this.flareScale = 1.6,
    this.logo = 1,
    this.logoScale = 1,
    this.background = 1,
  });

  static const size = 168.0;

  /// The exit starts here: the app is already up behind the intro.
  static const exitAt = 0.64;
  static const exit = 0.34;
  static const reducedExitAt = 0.2;
  static const reducedExit = 0.18;

  /// Seconds the whole intro lasts.
  static double total({required bool reduceMotion}) =>
      reduceMotion ? reducedExitAt + reducedExit : exitAt + exit;

  final double turn, markScale, sweep, glow, glowScale, star, starScale, starTurn, flare, flareScale;
  final double logo, logoScale, background;

  factory IntroFrame.full(double time) {
    final turn = const IntroCurve(0.2, 0.8, 0.2, 1).value(_progress(time, 0, 0.7));
    final sweep = const IntroCurve(0.55, 0, 0.25, 1).value(_progress(time, 0.06, 0.52));

    final glow = _progress(time, 0.36, 0.48);
    final starP = _progress(time, 0.44, 0.38);
    const pop = IntroCurve(0.3, 0.9, 0.3, 1.2);
    final flareP = _progress(time, 0.48, 0.42);

    final out = const IntroCurve(0.4, 0, 0.7, 0.2).value(_progress(time, exitAt, 0.26));
    return IntroFrame(
      turn: -28 * (1 - turn),
      markScale: 0.94 + 0.06 * turn,
      sweep: sweep,
      glow: _keyframes(glow, const [(0, 0), (0.55, 1), (1, 0.6)], IntroCurve.easeOut),
      glowScale: _keyframes(glow, const [(0, 0.75), (0.55, 1), (1, 1.04)], IntroCurve.easeOut),
      star: _keyframes(starP, const [(0, 0), (0.6, 1), (1, 1)], pop),
      starScale: _keyframes(starP, const [(0, 0), (0.6, 1.2), (1, 1)], pop),
      starTurn: _keyframes(starP, const [(0, -90), (0.6, -8), (1, 0)], pop),
      flare: _keyframes(flareP, const [(0, 0), (0.35, 1), (1, 0)], IntroCurve.easeOut),
      flareScale: 0.4 + 1.2 * IntroCurve.easeOut.value(flareP),
      logo: 1 - out,
      logoScale: 1 + 0.14 * out,
      background: 1 - const IntroCurve(0.2, 0, 0.2, 1).value(_progress(time, exitAt + 0.04, 0.3)),
    );
  }

  factory IntroFrame.reduced(double time) {
    final out = IntroCurve.easeOut.value(_progress(time, reducedExitAt, reducedExit));
    return IntroFrame(logo: 1 - out, background: 1 - out);
  }

  static double _progress(double time, double delay, double duration) =>
      ((time - delay) / duration).clamp(0.0, 1.0);

  /// CSS keyframes: the timing curve applies to each segment.
  static double _keyframes(double progress, List<(double, double)> stops, IntroCurve curve) {
    for (var i = 0; i < stops.length - 1; i++) {
      final lower = stops[i];
      final upper = stops[i + 1];
      if (progress <= upper.$1) {
        final local = (progress - lower.$1) / (upper.$1 - lower.$1);
        return lower.$2 + (upper.$2 - lower.$2) * curve.value(local);
      }
    }
    return stops.isEmpty ? 0 : stops.last.$2;
  }
}

/// The intro's own time: it advances by at most 50 ms per frame, so while the first screen is still being built
/// the intro waits instead of skipping ahead.
class IntroClock {
  Duration? _last;
  double _time = 0;

  double elapsed(Duration at) {
    final last = _last;
    if (last != null) _time += ((at - last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = at;
    return _time;
  }
}

/// True the first time only: a second window or a rebuilt root does not replay the intro.
abstract final class LaunchIntroGate {
  static bool _played = false;

  static bool claim() {
    final first = !_played;
    _played = true;
    return first;
  }

  @visibleForTesting
  static void reset() => _played = false;
}

/// Covers [child] with the intro on the first launch of the process (iOS `launchIntro()`).
class LaunchIntro extends StatefulWidget {
  const LaunchIntro({super.key, required this.child, this.enabled = true});
  final Widget child;

  /// Off for UI tests (`-uitest-reset` on iOS) and for TV.
  final bool enabled;

  @override
  State<LaunchIntro> createState() => _LaunchIntroState();
}

class _LaunchIntroState extends State<LaunchIntro> {
  late bool _showing = widget.enabled && LaunchIntroGate.claim();

  @override
  Widget build(BuildContext context) {
    if (!_showing) return widget.child;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        Positioned.fill(
          child: NativeTabBarCover(child: LaunchIntroView(onFinish: () => setState(() => _showing = false))),
        ),
      ],
    );
  }
}

class LaunchIntroView extends StatefulWidget {
  const LaunchIntroView({super.key, required this.onFinish});
  final VoidCallback onFinish;

  @override
  State<LaunchIntroView> createState() => _LaunchIntroViewState();
}

class _LaunchIntroViewState extends State<LaunchIntroView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = IntroClock();
  double _time = 0;
  bool _finished = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  void _tick(Duration elapsed) {
    // A safety net: never leave the intro up if frames stop arriving.
    final time = elapsed.inMilliseconds >= 5000 ? double.infinity : _clock.elapsed(elapsed);
    if (time >= IntroFrame.total(reduceMotion: _reduceMotion)) {
      _finish();
      return;
    }
    setState(() => _time = time);
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _ticker.stop();
    widget.onFinish();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final light = MediaQuery.platformBrightnessOf(context) == Brightness.light;
    final frame = _reduceMotion ? IntroFrame.reduced(_time) : IntroFrame.full(_time);
    return ExcludeSemantics(
      child: IgnorePointer(
        ignoring: frame.background <= 0.5,
        child: ColoredBox(
          color: (light ? YorinColors.light : YorinColors.night).withValues(alpha: frame.background),
          child: Center(
            child: CustomPaint(
              size: const Size.square(IntroFrame.size),
              painter: IntroPainter(frame: frame, light: light),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the mark in the brand's 100-unit box (CrescentO.svelte, the launcher foreground).
class IntroPainter extends CustomPainter {
  IntroPainter({required this.frame, required this.light});
  final IntroFrame frame;
  final bool light;

  static const center = Offset(48.2, 51.8);
  static const starCenter = Offset(75.42, 24.58);

  static final Path ring = Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(const Rect.fromLTWH(19.2, 22.8, 58, 58))
    ..addOval(const Rect.fromLTWH(32, 26.4, 41.6, 41.6));

  static final Path star = Path()
    ..moveTo(75.42, 16.38)
    ..cubicTo(76.74, 23.26, 76.74, 23.26, 83.62, 24.58)
    ..cubicTo(76.74, 25.89, 76.74, 25.89, 75.42, 32.78)
    ..cubicTo(74.11, 25.89, 74.11, 25.89, 67.22, 24.58)
    ..cubicTo(74.11, 23.26, 74.11, 23.26, 75.42, 16.38)
    ..close();

  /// The circle the sweep follows, starting at the ring's thin top-right tip and running clockwise.
  static final Path sweepCircle = (Path()..addOval(Rect.fromCircle(center: center, radius: 21.5)))
      .transform(_around(center, -math.pi / 4, 1));

  /// Rotation by [radians] and uniform [scale] about [point], as a column-major 4x4.
  static Float64List _around(Offset point, double radians, double scale) {
    final m = Matrix4.identity()
      ..translateByDouble(point.dx, point.dy, 0, 1)
      ..rotateZ(radians)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-point.dx, -point.dy, 0, 1);
    return m.storage;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    canvas.saveLayer(
      const Rect.fromLTWH(-50, -50, 200, 200),
      Paint()..color = Color.fromRGBO(0, 0, 0, frame.logo.clamp(0.0, 1.0)),
    );
    canvas.transform(_around(center, 0, frame.logoScale));
    _glow(canvas, light ? const Color(0xFF3436A0) : YorinColors.moon);
    _ring(canvas, light ? YorinColors.primary : YorinColors.moon, light ? 0.1 : 0.14);
    _star(canvas, light ? YorinColors.accentDeep : YorinColors.accent);
    canvas.restore();
  }

  /// The bloom: a soft halo just outside the ring.
  void _glow(Canvas canvas, Color color) {
    if (frame.glow <= 0) return;
    canvas.save();
    canvas.transform(_around(center, 0, frame.glowScale));
    final shader = ui.Gradient.radial(
      center,
      46,
      [
        color.withValues(alpha: 0),
        color.withValues(alpha: 0.2),
        color.withValues(alpha: 0.06),
        color.withValues(alpha: 0),
      ],
      const [0.4, 0.62, 0.8, 1],
    );
    canvas.drawCircle(
      center,
      46,
      Paint()
        ..shader = shader
        ..color = Color.fromRGBO(0, 0, 0, frame.glow.clamp(0.0, 1.0)),
    );
    canvas.restore();
  }

  /// The ring: its faint track, then the crescent revealed by the sweep.
  void _ring(Canvas canvas, Color moon, double ghost) {
    canvas.save();
    canvas.transform(_around(center, frame.turn * math.pi / 180, frame.markScale));
    canvas.drawPath(ring, Paint()..color = moon.withValues(alpha: ghost));
    if (frame.sweep > 0) {
      canvas.save();
      for (final metric in sweepCircle.computeMetrics()) {
        final stroke = metric.extractPath(0, metric.length * frame.sweep);
        // The sweep as a 17-wide stroke, the clip the crescent is drawn through.
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 17;
        canvas.saveLayer(const Rect.fromLTWH(-50, -50, 200, 200), Paint());
        // The crescent first, then the sweep keeps only what it covers (a mask): nothing of the stroke itself shows.
        canvas.drawPath(ring, Paint()..color = moon);
        canvas.drawPath(stroke, paint..color = const Color(0xFF000000)..blendMode = BlendMode.dstIn);
        canvas.restore();
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// The star's flare and the star.
  void _star(Canvas canvas, Color color) {
    if (frame.flare > 0) {
      canvas.save();
      canvas.transform(_around(starCenter, 0, frame.flareScale));
      final shader = ui.Gradient.radial(starCenter, 16, [color.withValues(alpha: 0.55), color.withValues(alpha: 0)]);
      canvas.drawCircle(
        starCenter,
        16,
        Paint()
          ..shader = shader
          ..color = Color.fromRGBO(0, 0, 0, frame.flare.clamp(0.0, 1.0)),
      );
      canvas.restore();
    }
    if (frame.star > 0) {
      canvas.save();
      canvas.transform(_around(starCenter, frame.starTurn * math.pi / 180, frame.starScale));
      canvas.drawPath(star, Paint()..color = color.withValues(alpha: frame.star.clamp(0.0, 1.0)));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(IntroPainter oldDelegate) => oldDelegate.frame != frame || oldDelegate.light != light;
}
