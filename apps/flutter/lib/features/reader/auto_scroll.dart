/// Auto-scroll (iOS `ReaderAutoScroll`): the long strip scrolls by itself at the chosen speed, the paged viewers turn
/// the page on a timer. A touch, a drag or reaching the end stops it.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../design/haptics.dart';
import 'reader_settings.dart';

/// Distance to scroll for [duration] at [level] (logical pixels); a long gap (a hitch) does not jump the strip.
double autoScrollDistance({required int level, required Duration duration, double zoom = 1}) {
  if (duration <= Duration.zero) return 0;
  final capped = duration > const Duration(milliseconds: 100) ? const Duration(milliseconds: 100) : duration;
  return AutoScrollSpeed.pointsPerSecond(level) * capped.inMicroseconds / 1e6 / (zoom < 1 ? 1 : zoom);
}

/// Splits [pending] into whole device pixels to scroll now and the remainder to carry, so slow speeds still move.
({double step, double rest}) autoScrollStep(double pending, double displayScale) {
  final scale = displayScale < 1 ? 1.0 : displayScale;
  final step = (pending * scale).floorToDouble() / scale;
  return (step: step, rest: pending - step);
}

class ReaderAutoScroll extends ChangeNotifier {
  ReaderAutoScroll({required this.vsync});

  final TickerProvider vsync;

  /// The strip being scrolled (long strip modes).
  ScrollController? strip;

  /// Turns the page; false when there is no next page (paged modes).
  bool Function() turnPage = () => false;

  /// The speed level to scroll at, and the page turn interval.
  int Function() level = () => AutoScrollSpeed.defaultLevel;
  int Function() interval = () => AutoScrollSpeed.defaultInterval;

  /// Whether more of the strip may still come once at its end: the next chapter loading or about to be added
  /// (iOS `ReaderSession.moreToCome`). Auto-scroll then waits at the end instead of stopping.
  bool Function() moreToCome = () => false;

  /// The strip's zoom: zoomed in, the content moves less so the page still passes the screen at the chosen speed
  /// (iOS `AutoScrollSpeed.distance(zoom: strip?.zoomScale)`).
  double Function() zoom = () => 1;

  /// Plays the toggle haptic when auto-scroll or auto turn starts (iOS `ReaderAutoScroll.start`); swapped in tests.
  void Function() startHaptic = () => Haptics.play(HapticEvent.toggle);

  /// The device pixel ratio, for whole-pixel steps.
  double displayScale = 1;

  bool _running = false;
  bool get isRunning => _running;

  Ticker? _ticker;
  Duration? _last;
  double _pending = 0;
  Timer? _pageTimer;

  void toggle({required bool webtoon}) => _running ? pause() : start(webtoon: webtoon);

  void start({required bool webtoon}) {
    pause();
    _running = true;
    startHaptic();
    notifyListeners();
    if (webtoon) {
      _ticker = vsync.createTicker(_tick)..start();
    } else {
      _schedule();
    }
  }

  void pause() {
    if (!_running) return;
    _running = false;
    _ticker?.dispose();
    _ticker = null;
    _last = null;
    _pending = 0;
    _pageTimer?.cancel();
    _pageTimer = null;
    notifyListeners();
  }

  /// A page was shown while running in a paged mode: the timer restarts, so a manual turn gets a full interval.
  void pageShown() {
    if (_running && _ticker == null) _schedule();
  }

  void _tick(Duration elapsed) {
    final controller = strip;
    if (controller == null || !controller.hasClients) {
      pause();
      return;
    }
    final last = _last;
    _last = elapsed;
    if (last == null) return;
    _pending += autoScrollDistance(level: level(), duration: elapsed - last, zoom: zoom());
    final split = autoScrollStep(_pending, displayScale);
    if (split.step <= 0) return;
    _pending = split.rest;
    final position = controller.position;
    final end = position.maxScrollExtent;
    if (position.pixels >= end - 0.5) {
      // At the end: wait for the next chapter, or stop when there is none.
      _pending = 0;
      if (!moreToCome()) pause();
      return;
    }
    controller.jumpTo((position.pixels + split.step).clamp(position.minScrollExtent, end));
  }

  void _schedule() {
    _pageTimer?.cancel();
    _pageTimer = Timer(Duration(seconds: interval()), () {
      if (!_running) return;
      if (turnPage()) {
        _schedule();
      } else {
        pause();
      }
    });
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _pageTimer?.cancel();
    super.dispose();
  }
}
