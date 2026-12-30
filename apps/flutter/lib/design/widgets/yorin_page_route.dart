/// The app's page routes: Cupertino's slide, started one frame later than Flutter starts it.
///
/// Flutter starts a pushed page's slide in the same frame that first builds the page. Building a page the first time
/// (its widgets, text layout, images) can take two or three frames on its own, so the next frame of the slide comes
/// that much later and the page jumps a good part of the way in at once: the stutter at the start of every push.
/// Here the slide waits until the frame that builds the page is done and starts from the next one, so it runs at the
/// display's rate from its first step. Measured with `tool/perf/main_perf.dart`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;

/// A [CupertinoPageRoute] whose push slide starts after the page's first frame (see the library comment).
class YorinPageRoute<T> extends CupertinoPageRoute<T> with DeferredPushStart<T> {
  YorinPageRoute({
    required super.builder,
    super.title,
    super.settings,
    super.requestFocus,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.includeRouteSemantics,
    super.barrierDismissible,
  });
}

/// A [CupertinoPage] whose route's push slide starts after the page's first frame.
class YorinPage<T> extends CupertinoPage<T> {
  const YorinPage({
    required super.child,
    super.maintainState,
    super.title,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.includeRouteSemantics,
    super.canPop,
    super.onPopInvoked,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<T> createRoute(BuildContext context) => _PageBasedYorinRoute<T>(page: this, allowSnapshotting: allowSnapshotting);
}

/// Cupertino's page-based route (`_PageBasedCupertinoPageRoute`, private there), with [DeferredPushStart].
class _PageBasedYorinRoute<T> extends PageRoute<T> with CupertinoRouteTransitionMixin<T>, DeferredPushStart<T> {
  _PageBasedYorinRoute({required CupertinoPage<T> page, super.allowSnapshotting = true}) : super(settings: page);

  CupertinoPage<T> get _page => settings as CupertinoPage<T>;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      fullscreenDialog ? null : CupertinoPageTransition.delegatedTransition;

  @override
  Widget buildContent(BuildContext context) => _page.child;

  @override
  String? get title => _page.title;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  bool get includeRouteSemantics => _page.includeRouteSemantics;

  @override
  String get debugLabel => '${super.debugLabel}(${_page.name})';
}

/// Starts the route's push animation only once the frame that first builds the page has been drawn.
mixin DeferredPushStart<T> on ModalRoute<T> {
  bool _built = false;

  @override
  AnimationController createAnimationController() => DeferredStartController(
        duration: transitionDuration,
        reverseDuration: reverseTransitionDuration,
        debugLabel: debugLabel,
        vsync: navigator!,
      );

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    if (!_built) {
      _built = true;
      // The page's widgets are built in this frame, after this: the slide starts with the next one.
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => (controller as DeferredStartController?)?.release(),
        debugLabel: 'DeferredPushStart',
      );
    }
    return super.buildPage(context, animation, secondaryAnimation);
  }
}

/// An [AnimationController] whose first [forward] from 0 holds at 0 until [release] (the end of the frame that built
/// the page), then runs its duration from there, one frame already done (so it moves in the first frame after). Every
/// other run is a plain [AnimationController] run: the back
/// swipe's, the pop's, a cancelled swipe's return.
class DeferredStartController extends AnimationController {
  DeferredStartController({super.duration, super.reverseDuration, super.debugLabel, required super.vsync});

  bool _deferred = false;
  bool _released = false;
  _HeldStartSimulation? _held;

  /// Lets the held start go (see the class comment).
  void release() {
    _released = true;
    _held?.release();
  }

  /// `--dart-define=YORIN_PLAIN_PUSH=true` starts slides as Flutter does, to measure the difference.
  static const _plain = bool.fromEnvironment('YORIN_PLAIN_PUSH');

  @override
  TickerFuture forward({double? from}) {
    if (_plain || _deferred || (from ?? value) != 0 || value != 0 || duration == null) return super.forward(from: from);
    _deferred = true;
    final scale = animationBehavior == AnimationBehavior.normal && SemanticsBinding.instance.disableAnimations ? 0.05 : 1.0;
    final simulation = _held = _HeldStartSimulation(duration!.inMicroseconds * scale / Duration.microsecondsPerSecond);
    if (_released) simulation.release();
    return animateWith(simulation);
  }
}

/// 0 until [release], then linear from 0 to 1 over [seconds], counted from one 120 Hz frame before the first time
/// it is asked for after the release.
class _HeldStartSimulation extends Simulation {
  _HeldStartSimulation(this.seconds);

  final double seconds;
  bool _released = false;
  double? _start;

  static const _frame = 1 / 120;

  void release() => _released = true;

  double? _elapsed(double time) {
    if (_start == null) {
      if (!_released) return null;
      _start = time - _frame;
    }
    return time - _start!;
  }

  @override
  double x(double time) {
    final elapsed = _elapsed(time);
    if (elapsed == null || seconds <= 0) return elapsed == null ? 0 : 1;
    return (elapsed / seconds).clamp(0.0, 1.0);
  }

  @override
  double dx(double time) => seconds <= 0 ? 0 : 1 / seconds;

  @override
  bool isDone(double time) {
    final elapsed = _elapsed(time);
    return elapsed != null && elapsed >= seconds;
  }
}
