/// A row's trailing swipe actions (SwiftUI `.swipeActions(edge: .trailing)`): dragging the row to the left shows the
/// buttons under it, a short swipe leaves them open, a long one runs the first, and a tap elsewhere closes them.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/widgets/ios_type.dart';

class SwipeAction {
  const SwipeAction({required this.label, this.icon, required this.color, required this.onTap});
  final String label;

  /// Null for a text-only button (`Button("Remove", role: .destructive)` without a systemImage).
  final IconData? icon;
  final Color color;
  final VoidCallback onTap;
}

class SwipeActionsRow extends StatefulWidget {
  const SwipeActionsRow({super.key, required this.actions, required this.child});
  final List<SwipeAction> actions;
  final Widget child;

  /// One button's width.
  static const buttonWidth = 74.0;

  @override
  State<SwipeActionsRow> createState() => _SwipeActionsRowState();
}

class _SwipeActionsRowState extends State<SwipeActionsRow> with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController(vsync: this, lowerBound: 0, upperBound: double.infinity);
  double _width = 0;
  bool _armed = false;

  double get _open => SwipeActionsRow.buttonWidth * widget.actions.length;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _animateTo(double value) =>
      _offset.animateTo(value, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);

  void _update(DragUpdateDetails details) {
    final next = (_offset.value - details.delta.dx).clamp(0.0, _width);
    _offset.value = next;
    final armed = next > _width * 0.6;
    if (armed != _armed) {
      _armed = armed;
      HapticFeedback.mediumImpact();
      setState(() {});
    }
  }

  void _end(DragEndDetails details) {
    if (_armed && widget.actions.isNotEmpty) {
      _armed = false;
      widget.actions.first.onTap();
      _animateTo(0);
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    final open = velocity < -300 || (velocity <= 300 && _offset.value > _open / 2);
    _animateTo(open ? _open : 0);
  }

  void _run(SwipeAction action) {
    _animateTo(0);
    action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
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
                children: [
                  if (shown > 0)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: shown,
                      child: Row(
                        children: [
                          for (var i = 0; i < widget.actions.length; i++)
                            if (!_armed || i == 0)
                              Expanded(
                                flex: _armed ? 1 : 1,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _run(widget.actions[i]),
                                  child: ColoredBox(
                                    color: widget.actions[i].color,
                                    child: Semantics(
                                      button: true,
                                      label: widget.actions[i].label,
                                      excludeSemantics: true,
                                      child: ClipRect(
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            if (widget.actions[i].icon case final icon?) ...[
                                              Icon(icon, size: 20, color: const Color(0xFFFFFFFF)),
                                              const SizedBox(height: 2),
                                            ],
                                            Text(
                                              widget.actions[i].label,
                                              maxLines: 1,
                                              overflow: TextOverflow.clip,
                                              // A text-only button shows its title in body, as UIKit's does.
                                              style: (widget.actions[i].icon == null ? IosType.body : IosType.caption.semibold)
                                                  .copyWith(color: const Color(0xFFFFFFFF)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(-shown, 0),
                    child: shown > 0
                        ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _animateTo(0), child: AbsorbPointer(child: child))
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
