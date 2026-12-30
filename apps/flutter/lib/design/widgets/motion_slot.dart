/// SwiftUI's `.animation(Motion.list, value: items.map(\.id))` on a grid, list or row: when the order of the items
/// changes (a sort, a filter, a removal), each item that stays on screen slides from where it was to its new place
/// instead of jumping there.
///
/// Wrap each item in a [MotionSlot] keyed by its identity and give every slot the same [MotionSlot.trigger] (the
/// ids in order, e.g. [MotionSlot.orderOf]). A slot measures its place in its list's content (a sliver child's
/// layout offset, or its offset in a Row), so scrolling never animates; a change of place animates only when the
/// trigger changed with it, as SwiftUI animates only changes made with the value, so a new column count or a
/// window resize moves the items at once.
///
/// In a SliverGrid or SliverList give `findChildIndexCallback` (so an item's element follows it to its new index)
/// and `addRepaintBoundaries: false` (the slot draws its own boundary inside, and must itself be painted again when
/// the sliver lays its children out anew).
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class MotionSlot extends StatefulWidget {
  const MotionSlot({
    super.key,
    required this.trigger,
    required this.child,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.easeOutCubic,
    this.repaintBoundary = true,
  });

  /// Changes whenever the order of the items changes.
  final Object? trigger;
  final Widget child;

  /// `Motion.list` is `.snappy(duration: 0.3)`.
  final Duration duration;
  final Curve curve;

  /// Draws [child] in its own layer, as SliverGrid's own repaint boundaries would.
  final bool repaintBoundary;

  /// A trigger for [ids] in their order.
  static int orderOf(Iterable<Object?> ids) => Object.hashAll(ids);

  @override
  State<MotionSlot> createState() => _MotionSlotState();
}

class _MotionSlotState extends State<MotionSlot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.duration)
    ..addListener(_tick);
  final _renderKey = GlobalKey();
  Offset _from = Offset.zero;

  _RenderMotionSlot? get _render => _renderKey.currentContext?.findRenderObject() as _RenderMotionSlot?;

  void _tick() {
    final t = widget.curve.transform(_controller.value);
    _render?.translation = _from * (1 - t);
  }

  /// The slot was painted [from] away from its new place: slide from there, starting with the next frame.
  void _moved(Offset from) {
    _from = from;
    _controller.stop();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(MotionSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _MotionSlotBox(
    key: _renderKey,
    trigger: widget.trigger,
    // iOS `motionAnimation`: no movement with Reduce Motion.
    enabled: !(MediaQuery.maybeDisableAnimationsOf(context) ?? false),
    onMoved: _moved,
    child: widget.repaintBoundary ? RepaintBoundary(child: widget.child) : widget.child,
  );
}

class _MotionSlotBox extends SingleChildRenderObjectWidget {
  const _MotionSlotBox({super.key, required this.trigger, required this.enabled, required this.onMoved, super.child});

  final Object? trigger;
  final bool enabled;
  final ValueChanged<Offset> onMoved;

  @override
  _RenderMotionSlot createRenderObject(BuildContext context) =>
      _RenderMotionSlot(trigger: trigger, enabled: enabled, onMoved: onMoved);

  @override
  void updateRenderObject(BuildContext context, _RenderMotionSlot renderObject) {
    renderObject
      ..trigger = trigger
      ..enabled = enabled
      ..onMoved = onMoved;
  }
}

class _RenderMotionSlot extends RenderProxyBox {
  _RenderMotionSlot({required this.trigger, required this.enabled, required this.onMoved});

  Object? trigger;
  bool enabled;
  ValueChanged<Offset> onMoved;

  /// The trigger and place of the last paint.
  Object? _paintedTrigger;
  Offset? _paintedPlace;

  Offset _translation = Offset.zero;
  Offset get translation => _translation;
  set translation(Offset value) {
    if (value == _translation) return;
    _translation = value;
    markNeedsPaint();
  }

  /// Where this slot is in its list's content: the layout offset of the sliver child holding it, or its offset in
  /// a Flex (a Row of pills), plus its own place inside that child.
  Offset? _place() {
    RenderObject? node = this;
    var inner = Offset.zero;
    while (node != null) {
      final data = node.parentData;
      if (data is SliverGridParentData) {
        return Offset(data.crossAxisOffset ?? 0, data.layoutOffset ?? 0) + inner;
      }
      if (data is SliverMultiBoxAdaptorParentData) return Offset(0, data.layoutOffset ?? 0) + inner;
      if (data is FlexParentData) return data.offset + inner;
      final parent = node.parent;
      if (data is BoxParentData) {
        inner += data.offset;
      } else if (parent is! RenderBox) {
        return null;
      }
      node = parent;
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place = _place();
    final before = _paintedPlace;
    if (enabled && place != null && before != null && place != before && trigger != _paintedTrigger) {
      // Painted where it was this frame (no markNeedsPaint while painting), then slid home.
      _translation = before - place + _translation;
      onMoved(_translation);
    }
    _paintedPlace = place;
    _paintedTrigger = trigger;
    super.paint(context, offset + _translation);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: _translation,
    position: position,
    hitTest: (result, transformed) => super.hitTestChildren(result, position: transformed),
  );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(_translation.dx, _translation.dy, 0, 1);
}
