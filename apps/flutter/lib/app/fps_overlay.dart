/// The debugging FPS overlay (Settings > Advanced > Debugging > Show FPS): live frames per second, the last second's
/// UI (build) and raster times as avg/max ms, and how many frames took over 16.7 ms. A timings callback exists only
/// while it is on, so off costs nothing.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class FpsOverlay extends StatefulWidget {
  const FpsOverlay({super.key});

  @override
  State<FpsOverlay> createState() => _FpsOverlayState();
}

class _FpsOverlayState extends State<FpsOverlay> {
  /// (when it finished, build ms, raster ms), the frames of the last second.
  final _frames = <(int, double, double)>[];
  final _clock = Stopwatch()..start();
  Timer? _timer;
  String _text = 'FPS ...';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _refresh());
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _timer?.cancel();
    super.dispose();
  }

  void _onTimings(List<ui.FrameTiming> timings) {
    final now = _clock.elapsedMilliseconds;
    for (final t in timings) {
      _frames.add((now, t.buildDuration.inMicroseconds / 1000, t.rasterDuration.inMicroseconds / 1000));
    }
  }

  void _refresh() {
    final cutoff = _clock.elapsedMilliseconds - 1000;
    _frames.removeWhere((f) => f.$1 < cutoff);
    final n = _frames.length;
    var ui0 = 0.0, uiMax = 0.0, ra = 0.0, raMax = 0.0;
    var janky = 0;
    for (final f in _frames) {
      ui0 += f.$2;
      ra += f.$3;
      if (f.$2 > uiMax) uiMax = f.$2;
      if (f.$3 > raMax) raMax = f.$3;
      if (f.$2 > 16.7 || f.$3 > 16.7) janky++;
    }
    String ms(double v) => v.toStringAsFixed(1);
    final text = 'FPS $n\n'
        'UI ${ms(n == 0 ? 0 : ui0 / n)}/${ms(uiMax)} ms\n'
        'GPU ${ms(n == 0 ? 0 : ra / n)}/${ms(raMax)} ms\n'
        'Slow $janky';
    if (text != _text && mounted) setState(() => _text = text);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Positioned(
      top: top + 4,
      right: 8,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(6)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              _text,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: Color(0xFF7CFC8A),
                fontSize: 11,
                height: 1.25,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
