/// SwiftUI's `VStack(spacing:)` / `LazyVStack(spacing:)` for rows that may render nothing: [spacing] goes only
/// between children that take up height, so a row that lays out at zero height (an `EmptyView`, here a
/// `SizedBox.shrink`) adds no gap.
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class GapColumn extends MultiChildRenderObjectWidget {
  const GapColumn({super.key, required this.spacing, super.children});

  final double spacing;

  @override
  RenderGapColumn createRenderObject(BuildContext context) => RenderGapColumn(spacing: spacing);

  @override
  void updateRenderObject(BuildContext context, RenderGapColumn renderObject) => renderObject.spacing = spacing;
}

class _GapParentData extends ContainerBoxParentData<RenderBox> {}

class RenderGapColumn extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _GapParentData>, RenderBoxContainerDefaultsMixin<RenderBox, _GapParentData> {
  // ignore: prefer_initializing_formals
  RenderGapColumn({required double spacing}) : _spacing = spacing;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GapParentData) child.parentData = _GapParentData();
  }

  @override
  void performLayout() {
    final inner = BoxConstraints(minWidth: constraints.maxWidth, maxWidth: constraints.maxWidth);
    var y = 0.0;
    var placed = false;
    var child = firstChild;
    while (child != null) {
      child.layout(inner, parentUsesSize: true);
      final data = child.parentData! as _GapParentData;
      if (child.size.height > 0) {
        if (placed) y += _spacing;
        data.offset = Offset(0, y);
        y += child.size.height;
        placed = true;
      } else {
        data.offset = Offset(0, y);
      }
      child = data.nextSibling;
    }
    size = constraints.constrain(Size(constraints.maxWidth, y));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _sum((c) => c.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _sum((c) => c.getMaxIntrinsicHeight(width));

  @override
  double computeMinIntrinsicWidth(double height) => _max((c) => c.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) => _max((c) => c.getMaxIntrinsicWidth(height));

  double _sum(double Function(RenderBox) measure) {
    var total = 0.0;
    var count = 0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      final h = measure(c);
      if (h > 0) {
        total += h;
        count++;
      }
    }
    return total + math.max(0, count - 1) * _spacing;
  }

  double _max(double Function(RenderBox) measure) {
    var result = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      result = math.max(result, measure(c));
    }
    return result;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
