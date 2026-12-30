/// A list row's swipe actions on both edges (SwiftUI `.swipeActions(edge: .leading)` and `.swipeActions(edge:
/// .trailing)`) as iOS 26 draws them: dragging uncovers round buttons on the list's background, each with its title
/// under it; a short swipe leaves them open, a long one runs the edge's first action (a full swipe), and a tap on the
/// row or anywhere else closes them.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../../design/widgets/sf_symbol.dart';

class RowSwipeAction {
  const RowSwipeAction({required this.label, required this.icon, required this.color, required this.onTap, this.symbol});
  final String label;
  final IconData icon;

  /// An SF Symbol drawn instead of [icon] where the host can (one CupertinoIcons lacks, such as `bookmark.slash.fill`).
  final String? symbol;
  final Color color;
  final VoidCallback onTap;
}

class RowSwipeActions extends StatefulWidget {
  const RowSwipeActions({super.key, this.leading = const [], this.trailing = const [], required this.child});

  /// Uncovered by a swipe to the right; the first is the leftmost (outermost), as in SwiftUI.
  final List<RowSwipeAction> leading;

  /// Uncovered by a swipe to the left; the first is the rightmost (outermost), as in SwiftUI.
  final List<RowSwipeAction> trailing;
  final Widget child;

  /// A button's height, and its least width (a circle); a longer title widens every button of that edge
  /// (`design-reference/ios-sim/recents-swipe-light.png`: Download and Remove 60 wide, Read a 50-point circle).
  static const buttonSize = 50.0;

  /// Between the buttons, and between them and the screen edge and the row.
  static const gap = 10.0;

  /// The title under each button.
  static const titleStyle = TextStyle(fontSize: 13);

  /// The space between a button and its title.
  static const titleGap = 4.0;

  @override
  State<RowSwipeActions> createState() => _RowSwipeActionsState();
}

class _RowSwipeActionsState extends State<RowSwipeActions> with SingleTickerProviderStateMixin {
  /// Positive: the row moved right (leading buttons show); negative: left.
  late final AnimationController _offset =
      AnimationController(vsync: this, lowerBound: double.negativeInfinity, upperBound: double.infinity, value: 0);
  double _width = 0;
  bool _armed = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _offset.addListener(_watchOpen);
  }

  @override
  void dispose() {
    _stopListening();
    _offset.dispose();
    super.dispose();
  }

  /// While the buttons show, a touch anywhere outside the row closes them (UIKit's swipe actions do).
  void _watchOpen() {
    final open = _offset.value != 0;
    if (open && !_listening) {
      _listening = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_globalPointer);
    } else if (!open) {
      _stopListening();
    }
  }

  void _stopListening() {
    if (!_listening) return;
    _listening = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_globalPointer);
  }

  void _globalPointer(PointerEvent event) {
    if (event is! PointerDownEvent || !mounted) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final local = box.globalToLocal(event.position);
      if (box.paintBounds.contains(local)) return;
    }
    _animateTo(0);
  }

  void _animateTo(double value) =>
      _offset.animateTo(value, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);

  /// One button's width on an edge: at least a circle, wider for a longer title.
  double _buttonWidth(BuildContext context, List<RowSwipeAction> actions) {
    var widest = RowSwipeActions.buttonSize;
    final scaler = MediaQuery.textScalerOf(context);
    for (final action in actions) {
      final painter = TextPainter(
        text: TextSpan(text: action.label, style: _titleStyle(context)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width.ceilToDouble());
      painter.dispose();
    }
    return widest;
  }

  /// How far the row moves to show all of [actions].
  double _openWidth(BuildContext context, List<RowSwipeAction> actions) => actions.isEmpty
      ? 0
      : RowSwipeActions.gap * (actions.length + 1) + _buttonWidth(context, actions) * actions.length;

  TextStyle _titleStyle(BuildContext context) => CupertinoTheme.of(context)
      .textTheme
      .textStyle
      .merge(RowSwipeActions.titleStyle)
      .copyWith(color: CupertinoColors.secondaryLabel.resolveFrom(context));

  void _update(DragUpdateDetails details) {
    final min = widget.trailing.isEmpty ? 0.0 : -_width;
    final max = widget.leading.isEmpty ? 0.0 : _width;
    final next = (_offset.value + details.delta.dx).clamp(min, max);
    _offset.value = next;
    final armed = next.abs() > _width * 0.6;
    if (armed != _armed) {
      _armed = armed;
      HapticFeedback.mediumImpact();
      setState(() {});
    }
  }

  void _end(DragEndDetails details) {
    final value = _offset.value;
    final actions = value >= 0 ? widget.leading : widget.trailing;
    if (_armed && actions.isNotEmpty) {
      _armed = false;
      actions.first.onTap();
      _animateTo(0);
      return;
    }
    final open = _openWidth(context, actions);
    final velocity = details.primaryVelocity ?? 0;
    final toward = value >= 0 ? velocity > 300 : velocity < -300;
    final away = value >= 0 ? velocity < -300 : velocity > 300;
    final keep = actions.isNotEmpty && (toward || (!away && value.abs() > open / 2));
    _animateTo(keep ? (value >= 0 ? open : -open) : 0);
  }

  void _run(RowSwipeAction action) {
    _animateTo(0);
    action.onTap();
  }

  Widget _button(BuildContext context, RowSwipeAction action, double width, double reveal) {
    final title = _titleStyle(context);
    return Semantics(
      button: true,
      label: action.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _run(action),
        child: Opacity(
          opacity: reveal,
          child: Transform.scale(
            scale: 0.5 + 0.5 * reveal,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: width,
                  height: RowSwipeActions.buttonSize,
                  decoration: ShapeDecoration(
                    color: action.color,
                    shape: const StadiumBorder(),
                    shadows: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                  child: Center(
                    child: action.symbol == null
                        ? Icon(action.icon, size: 22, color: const Color(0xFFFFFFFF))
                        : SfSymbol(action.symbol!, size: 19, color: const Color(0xFFFFFFFF), fallback: action.icon),
                  ),
                ),
                const SizedBox(height: RowSwipeActions.titleGap),
                SizedBox(
                  width: width + RowSwipeActions.gap,
                  child: Text(
                    action.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    textAlign: TextAlign.center,
                    style: title,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The buttons in the [shown]-wide space the row uncovered, outermost first from the screen edge.
  Widget _buttons(BuildContext context, List<RowSwipeAction> actions, double shown, {required bool leading}) {
    final width = _buttonWidth(context, actions);
    final open = _openWidth(context, actions);
    final reveal = (shown / open).clamp(0.0, 1.0);
    if (_armed) {
      // A full swipe: the outermost button stretches over the whole space.
      final stretched = math.max(width, shown - RowSwipeActions.gap * 2);
      return Align(
        alignment: leading ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: RowSwipeActions.gap),
          child: _button(context, actions.first, stretched, 1),
        ),
      );
    }
    // Spread with the drag: the buttons sit at their open places scaled to how far the row moved.
    final scale = shown < open ? reveal : 1.0;
    final step = (width + RowSwipeActions.gap) * scale;
    final children = <Widget>[];
    for (var i = 0; i < actions.length; i++) {
      final edge = RowSwipeActions.gap * scale + step * i;
      children.add(Positioned(
        top: 0,
        bottom: 0,
        left: leading ? edge : null,
        right: leading ? null : edge,
        width: width * math.max(scale, 0.0001),
        child: OverflowBox(
          maxWidth: width + RowSwipeActions.gap,
          child: Center(child: _button(context, actions[i], width, reveal)),
        ),
      ));
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.leading.isEmpty && widget.trailing.isEmpty) return widget.child;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return GestureDetector(
          onHorizontalDragUpdate: _update,
          onHorizontalDragEnd: _end,
          child: AnimatedBuilder(
            animation: _offset,
            builder: (context, child) {
              final shown = _offset.value;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (shown > 0)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: 0,
                      width: shown,
                      child: _buttons(context, widget.leading, shown, leading: true),
                    ),
                  if (shown < 0)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: -shown,
                      child: _buttons(context, widget.trailing, -shown, leading: false),
                    ),
                  Transform.translate(
                    offset: Offset(shown, 0),
                    child: shown != 0
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _animateTo(0),
                            child: AbsorbPointer(child: child),
                          )
                        : child,
                  ),
                ],
              );
            },
            child: widget.child,
          ),
        );
      },
    );
  }
}
