// The back swipe drives the page route's own animation controller, as `CupertinoRouteTransitionMixin` does.
// ignore_for_file: invalid_use_of_protected_member
/// The iOS 26 back swipe from anywhere in the content (`NavigationStack`'s content swipe), not only from the
/// 20-point left edge strip `CupertinoPageRoute` listens to. A rightward horizontal drag on a pushed page pops it,
/// following the finger, with the same release rules as the edge swipe. Horizontal scroll views, carousels, page
/// views and swipe actions under the finger win the gesture first (they are deeper in the hit test), as on iOS.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';

import 'shell_navigation.dart';

class ContentBackSwipe extends StatefulWidget {
  const ContentBackSwipe({
    super.key,
    required this.rootNavigator,
    required this.child,
    this.blocked,
    this.nested = false,
  });

  final GlobalKey<NavigatorState> rootNavigator;

  /// [rootNavigator] is a navigator of its own inside a sheet (`RoutedStack`): only its pages swipe back, never the
  /// tab's behind the sheet.
  final bool nested;
  final Widget child;

  /// True where only the edge swipe may pop (the readers and the player, whose own drags fill the screen).
  final bool Function()? blocked;

  /// The page a back swipe starting now would pop: the front navigator's top page, when it is a Cupertino page
  /// (not a full-screen cover, popup or custom transition) that allows the pop gesture.
  static PageRoute<dynamic>? swipeablePage(NavigatorState? root, {bool nested = false}) {
    final navigator = nested ? root : ShellNavigation.frontNavigator(root);
    if (navigator == null) return null;
    final route = ShellNavigation.topRoute(navigator);
    if (route is! PageRoute || route is! CupertinoRouteTransitionMixin) return null;
    if (route.fullscreenDialog || !route.popGestureEnabled) return null;
    return route;
  }

  @override
  State<ContentBackSwipe> createState() => _ContentBackSwipeState();
}

class _ContentBackSwipeState extends State<ContentBackSwipe> {
  late final _RightwardDragRecognizer _recognizer;
  PageRoute<dynamic>? _route;
  NavigatorState? _navigator;
  AnimationController? _controller;

  // As `CupertinoPageRoute`'s back gesture.
  static const _minFlingVelocity = 1.0; // Screen widths per second.
  static const _droppedDuration = Duration(milliseconds: 350);

  @override
  void initState() {
    super.initState();
    _recognizer = _RightwardDragRecognizer(debugOwner: this)
      ..onStart = _start
      ..onUpdate = _update
      ..onEnd = _end
      ..onCancel = _cancel;
  }

  @override
  void dispose() {
    _recognizer.dispose();
    if (_navigator?.mounted ?? false) _navigator!.didStopUserGesture();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    if (widget.blocked?.call() ?? false) return;
    if (ContentBackSwipe.swipeablePage(widget.rootNavigator.currentState, nested: widget.nested) == null) return;
    _recognizer.addPointer(event);
  }

  void _start(DragStartDetails details) {
    final route = ContentBackSwipe.swipeablePage(widget.rootNavigator.currentState, nested: widget.nested);
    final controller = route?.controller;
    if (route == null || controller == null) return;
    _route = route;
    _controller = controller;
    _navigator = route.navigator!..didStartUserGesture();
  }

  void _update(DragUpdateDetails details) {
    final controller = _controller;
    if (controller == null) return;
    controller.value -= _logical(details.primaryDelta! / context.size!.width);
  }

  void _end(DragEndDetails details) => _finish(_logical(details.velocity.pixelsPerSecond.dx / context.size!.width));

  void _cancel() => _finish(0);

  double _logical(double value) => Directionality.of(context) == TextDirection.rtl ? -value : value;

  /// `_CupertinoBackGestureController.dragEnd`.
  void _finish(double velocity) {
    final controller = _controller;
    final route = _route;
    final navigator = _navigator;
    _controller = null;
    _route = null;
    _navigator = null;
    if (controller == null || route == null || navigator == null) return;
    const curve = Curves.fastEaseInToSlowEaseOut;
    final isCurrent = route.isCurrent;
    final bool animateForward;
    if (!isCurrent) {
      animateForward = route.isActive;
    } else if (velocity.abs() >= _minFlingVelocity) {
      animateForward = velocity <= 0;
    } else {
      animateForward = controller.value > 0.5;
    }
    if (animateForward) {
      controller.animateTo(1.0, duration: _droppedDuration, curve: curve);
    } else {
      if (isCurrent) navigator.pop();
      if (controller.isAnimating) controller.animateBack(0.0, duration: _droppedDuration, curve: curve);
    }
    if (controller.isAnimating) {
      late AnimationStatusListener listener;
      listener = (status) {
        navigator.didStopUserGesture();
        controller.removeStatusListener(listener);
      };
      controller.addStatusListener(listener);
    } else {
      navigator.didStopUserGesture();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(behavior: HitTestBehavior.translucent, onPointerDown: _pointerDown, child: widget.child);
  }
}

/// A horizontal drag that only starts towards the back direction (right; the app is left to right), so a leftward
/// or vertical drag is left to the content.
class _RightwardDragRecognizer extends HorizontalDragGestureRecognizer {
  _RightwardDragRecognizer({super.debugOwner});

  final _accepted = <int>{};

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      globalDistanceMoved > computeHitSlop(pointerDeviceKind, gestureSettings);

  @override
  void acceptGesture(int pointer) {
    _accepted.add(pointer);
    super.acceptGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _accepted.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    if (event is PointerMoveEvent &&
        !_accepted.contains(event.pointer) &&
        globalDistanceMoved < -computeHitSlop(event.kind, gestureSettings)) {
      resolve(GestureDisposition.rejected);
    }
  }
}
