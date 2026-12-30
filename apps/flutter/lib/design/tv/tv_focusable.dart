import 'package:cupertino_ui/cupertino_ui.dart';

import 'tv_accent.dart';
import 'tv_layout.dart';

/// A card, button or row the remote can focus: it lifts (scale 1.06), gains an accent border and a soft glow, and
/// scrolls itself on screen. The centre button (ActivateIntent) and a tap call [onSelect].
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.child,
    this.onSelect,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.borderRadius,
    this.accent,
    this.focusedScale = 1.06,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;

  /// Defaults to the 20-point card corner of `TVTheme.cornerRadius`.
  final BorderRadius? borderRadius;

  /// Defaults to the section's [TvAccent].
  final Color? accent;
  final double focusedScale;
  final String? semanticLabel;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode(debugLabel: 'TvFocusable'));
  bool _focused = false;

  @override
  void dispose() {
    _ownNode?.dispose();
    super.dispose();
  }

  void _onFocusChange(bool focused) {
    setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
    if (focused) _reveal();
  }

  /// Scrolls the least that shows the whole lifted card, in every scrollable around it (a row inside a page).
  void _reveal() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final lift = box.size * (widget.focusedScale - 1) / 2;
    final rect = (Offset.zero & box.size).inflate(lift.longestSide + 8);
    box.showOnScreen(rect: rect, duration: TvMotion.scroll, curve: TvMotion.focusCurve);
  }

  void _select() => widget.onSelect?.call();

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final accent = widget.accent ?? TvAccent.of(context);
    final radius = widget.borderRadius ?? BorderRadius.circular(layout.px(TvRailMetrics.cornerRadius));
    return Semantics(
      button: widget.onSelect != null,
      focused: _focused,
      label: widget.semanticLabel,
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _select())},
        child: Focus(
          focusNode: _node,
          autofocus: widget.autofocus,
          onFocusChange: _onFocusChange,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _node.requestFocus();
              _select();
            },
            child: AnimatedScale(
              scale: _focused ? widget.focusedScale : 1,
              duration: TvMotion.focus,
              curve: TvMotion.focusCurve,
              child: AnimatedContainer(
                duration: TvMotion.focus,
                curve: TvMotion.focusCurve,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: _focused ? 0.45 : 0),
                      blurRadius: layout.px(36),
                      spreadRadius: layout.px(2),
                    ),
                  ],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _focused ? accent : accent.withValues(alpha: 0),
                    width: layout.px(6).clamp(2, 6),
                  ),
                ),
                child: ClipRRect(borderRadius: radius, child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
