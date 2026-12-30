/// iOS sheets close with a downward swipe: on their bar anywhere, and in their list once it is scrolled to the top
/// (the list then holds still instead of bouncing). Shared by every sheet that is not a `CupertinoSheetRoute` or a
/// `DetentSheetRoute` (those have their own drag).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show VelocityTracker;

/// A sheet follows a downward swipe and closes past a third of its height or on a fling, as iOS sheets do: on its
/// bar anywhere, and in its list once that is scrolled to the top (the list then holds still instead of bouncing).
class SheetSwipeToDismiss extends StatefulWidget {
  const SheetSwipeToDismiss({super.key, required this.child});
  final Widget child;

  @override
  State<SheetSwipeToDismiss> createState() => _SheetSwipeToDismissState();
}

class _SheetSwipeToDismissState extends State<SheetSwipeToDismiss> with SingleTickerProviderStateMixin {
  static const _slop = 8.0;

  late final AnimationController _offset = AnimationController.unbounded(vsync: this);
  VelocityTracker? _tracker;
  int? _pointer;
  Offset _start = Offset.zero;
  bool _dragging = false;
  bool _undecided = false;
  bool _closing = false;

  /// The scroll offset of the list under the pointer, read from its notifications; 0 when there is none.
  double _listTop = 0;

  bool get _atTop => _listTop <= 0.5;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null || _closing) return;
    _pointer = e.pointer;
    _start = e.position;
    _undecided = true;
    _dragging = false;
    _tracker = VelocityTracker.withKind(e.kind)..addPosition(e.timeStamp, e.position);
    _offset.stop();
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    if (_undecided) {
      final d = e.position - _start;
      if (d.distance < _slop) return;
      _undecided = false;
      _dragging = d.dy > 0 && d.dy.abs() > d.dx.abs() && _atTop;
      if (!_dragging) return;
    }
    if (!_dragging) return;
    _offset.value = (_offset.value + e.delta.dy).clamp(0.0, double.infinity);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    final velocity = _tracker?.getVelocity().pixelsPerSecond.dy ?? 0;
    _tracker = null;
    if (!_dragging) return;
    _dragging = false;
    final height = context.size?.height ?? 400;
    if (_offset.value > height / 3 || (velocity > 700 && _offset.value > 0)) {
      _closing = true;
      Navigator.of(context).pop();
    } else {
      _offset.animateTo(0, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.depth == 0) _listTop = n.metrics.pixels - n.metrics.minScrollExtent;
        return false;
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(physics: _SheetScrollPhysics(held: () => _dragging)),
        child: AnimatedBuilder(
          animation: _offset,
          builder: (context, child) => Transform.translate(offset: Offset(0, _offset.value), child: child),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// iOS scrolling inside a sheet: it bounces at the bottom, but at the top a pull moves the sheet, not the list, and
/// the list holds still while the sheet is being dragged.
class _SheetScrollPhysics extends BouncingScrollPhysics {
  const _SheetScrollPhysics({required this.held, super.parent});
  final bool Function() held;

  @override
  _SheetScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _SheetScrollPhysics(held: held, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      held() ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (value < position.pixels && position.pixels <= position.minScrollExtent) return value - position.pixels;
    if (value < position.minScrollExtent && position.minScrollExtent < position.pixels) {
      return value - position.minScrollExtent;
    }
    return super.applyBoundaryConditions(position, value);
  }
}
