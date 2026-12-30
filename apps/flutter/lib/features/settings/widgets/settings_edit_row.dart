/// A row of a `List` in edit mode whose section has `.onDelete` and `.onMove`: the red delete control at the leading
/// edge (a tap turns it and slides the row left over a red Delete button), the reorder grip at the trailing edge,
/// and swipe-to-delete. The hairline above it starts at the content, as UIKit's does in edit mode.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../../design/widgets/ios_type.dart';
import 'settings_group.dart';
import '../../../l10n/l10n.dart';

class SettingsEditRow extends StatefulWidget implements SettingsSeparatorInset {
  const SettingsEditRow({
    super.key,
    required this.child,
    required this.onDelete,
    required this.deleteLabel,
    this.reorderIndex,
    this.separated = false,
  });

  final Widget child;
  final VoidCallback onDelete;

  /// VoiceOver's name for the delete control ("Delete English").
  final String deleteLabel;

  /// The row's index in its `ReorderableList`; null hides the grip (`.moveDisabled`).
  final int? reorderIndex;

  /// Draws the hairline above the row (inside a `ReorderableList`, where [SettingsGroup] cannot).
  final bool separated;

  /// From the card's edge to the delete control, and from it to the content.
  static const controlLeading = 13.3;
  static const controlSize = 22.0;
  static const controlGap = 12.0;
  static const contentInset = controlLeading + controlSize + controlGap;

  /// UIKit's Delete confirmation button.
  static const deleteWidth = 74.0;

  @override
  double get separatorInset => contentInset;

  @override
  State<SettingsEditRow> createState() => _SettingsEditRowState();
}

class _SettingsEditRowState extends State<SettingsEditRow> with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  void _toggle() => _reveal.isForwardOrCompleted || _reveal.value > 0 ? _reveal.reverse() : _reveal.forward();

  void _drag(DragUpdateDetails d) =>
      _reveal.value = (_reveal.value - d.delta.dx / SettingsEditRow.deleteWidth).clamp(0.0, 1.0);

  void _dragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    v < -300 || (v <= 300 && _reveal.value > 0.5) ? _reveal.forward() : _reveal.reverse();
  }

  void _delete() {
    HapticFeedback.lightImpact();
    _reveal.value = 0;
    widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final card = settingsCardColor(context);
    return CustomPaint(
      foregroundPainter: widget.separated
          ? _Hairline(SettingsEditRow.contentInset, CupertinoColors.separator.resolveFrom(context))
          : null,
      child: GestureDetector(
        onHorizontalDragUpdate: _drag,
        onHorizontalDragEnd: _dragEnd,
        child: AnimatedBuilder(
          animation: _reveal,
          builder: (context, _) {
            final shift = _reveal.value * SettingsEditRow.deleteWidth;
            return ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: card)),
                  if (shift > 0)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: shift,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _delete,
                        child: Semantics(
                          button: true,
                          label: context.l10n.commonDelete,
                          excludeSemantics: true,
                          child: ColoredBox(
                            color: CupertinoColors.systemRed.resolveFrom(context),
                            child: Center(
                              child: Text(
                                context.l10n.commonDelete,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                style: IosType.body.copyWith(color: const Color(0xFFFFFFFF)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(-shift, 0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: SettingsMetrics.rowHeight),
                      child: Row(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _toggle,
                            child: Semantics(
                              button: true,
                              label: widget.deleteLabel,
                              excludeSemantics: true,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  SettingsEditRow.controlLeading,
                                  8,
                                  SettingsEditRow.controlGap,
                                  8,
                                ),
                                // The control turns upright while the Delete button shows.
                                child: Transform.rotate(
                                  angle: -_reveal.value * math.pi / 2,
                                  child: Icon(
                                    CupertinoIcons.minus_circle_fill,
                                    size: SettingsEditRow.controlSize,
                                    color: CupertinoColors.systemRed.resolveFrom(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              child: widget.child,
                            ),
                          ),
                          if (widget.reorderIndex case final index? when shift == 0)
                            ReorderableDragStartListener(
                              index: index,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 12),
                                child: Icon(
                                  CupertinoIcons.line_horizontal_3,
                                  size: 18,
                                  color: settingsSecondaryLabel(context),
                                ),
                              ),
                            )
                          else
                            const SizedBox(width: SettingsMetrics.inset),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Hairline extends CustomPainter {
  _Hairline(this.inset, this.color);

  final double inset;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dpr = WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio ?? 3;
    canvas.drawRect(
      Rect.fromLTWH(inset, 0, size.width - inset - SettingsMetrics.inset, 1 / dpr),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Hairline old) => old.inset != inset || old.color != color;
}
