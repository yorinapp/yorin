/// The iOS 26 `Slider` with a `step` (Liquid Glass): a 6-point capsule track filled in the tint up to a wide white
/// pill thumb, a tick mark under the track at every step, and the minimum and maximum value labels at its ends.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';

class StepSlider extends StatefulWidget {
  const StepSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.minimumLabel,
    this.maximumLabel,
    this.semanticLabel,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final Widget? minimumLabel;
  final Widget? maximumLabel;
  final String? semanticLabel;

  /// The control's height, the track centred in it.
  static const height = 34.0;
  static const trackHeight = 6.0;
  static const thumbWidth = 38.0;
  static const thumbHeight = 24.0;

  /// From the track's centre to the ticks' centre.
  static const tickOffset = 8.0;
  static const tickSize = 2.0;

  /// Between a value label and the track.
  static const labelGap = 9.0;

  @override
  State<StepSlider> createState() => _StepSliderState();
}

class _StepSliderState extends State<StepSlider> {
  bool _dragging = false;

  int get _steps => ((widget.max - widget.min) / widget.step).round();

  double get _fraction => ((widget.value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);

  void _update(double dx, double width) {
    final travel = width - StepSlider.thumbWidth;
    if (travel <= 0) return;
    final fraction = ((dx - StepSlider.thumbWidth / 2) / travel).clamp(0.0, 1.0);
    final index = (fraction * _steps).round();
    final value = double.parse((widget.min + index * widget.step).toStringAsFixed(6));
    if (value != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(value);
    }
  }

  void _nudge(int by) {
    final index = (((widget.value - widget.min) / widget.step).round() + by).clamp(0, _steps);
    widget.onChanged(double.parse((widget.min + index * widget.step).toStringAsFixed(6)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final track = CupertinoColors.systemFill.resolveFrom(context);
    final tick = CupertinoColors.tertiaryLabel.resolveFrom(context);
    final slider = LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final travel = width - StepSlider.thumbWidth;
      final thumbCenter = StepSlider.thumbWidth / 2 + travel * _fraction;
      const mid = StepSlider.height / 2;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _update(d.localPosition.dx, width),
        onHorizontalDragStart: (d) {
          setState(() => _dragging = true);
          _update(d.localPosition.dx, width);
        },
        onHorizontalDragUpdate: (d) => _update(d.localPosition.dx, width),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        child: SizedBox(
          height: StepSlider.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Ticks, one per step, under the track and along the thumb's travel.
              for (var i = 0; i <= _steps; i++)
                Positioned(
                  left: StepSlider.thumbWidth / 2 + travel * i / _steps - StepSlider.tickSize / 2,
                  top: mid + StepSlider.tickOffset - StepSlider.tickSize / 2,
                  child: Container(
                    width: StepSlider.tickSize,
                    height: StepSlider.tickSize,
                    decoration: BoxDecoration(color: tick, shape: BoxShape.circle),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: mid - StepSlider.trackHeight / 2,
                height: StepSlider.trackHeight,
                child: DecoratedBox(decoration: ShapeDecoration(color: track, shape: const StadiumBorder())),
              ),
              Positioned(
                left: 0,
                width: thumbCenter,
                top: mid - StepSlider.trackHeight / 2,
                height: StepSlider.trackHeight,
                child: DecoratedBox(decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder())),
              ),
              Positioned(
                left: thumbCenter - StepSlider.thumbWidth / 2,
                top: mid - StepSlider.thumbHeight / 2,
                child: AnimatedScale(
                  scale: _dragging ? 1.25 : 1,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    width: StepSlider.thumbWidth,
                    height: StepSlider.thumbHeight,
                    decoration: ShapeDecoration(
                      color: const Color(0xFFFFFFFF).withValues(alpha: _dragging ? 0.85 : 1),
                      shape: const StadiumBorder(),
                      shadows: const [
                        BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2)),
                        BoxShadow(color: Color(0x0F000000), blurRadius: 1, offset: Offset(0, 0.5)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
    return Semantics(
      label: widget.semanticLabel,
      slider: true,
      value: widget.value.toStringAsFixed(1),
      increasedValue: (widget.value + widget.step).clamp(widget.min, widget.max).toStringAsFixed(1),
      decreasedValue: (widget.value - widget.step).clamp(widget.min, widget.max).toStringAsFixed(1),
      onIncrease: () => _nudge(1),
      onDecrease: () => _nudge(-1),
      child: Row(
        children: [
          if (widget.minimumLabel != null) ...[widget.minimumLabel!, const SizedBox(width: StepSlider.labelGap)],
          Expanded(child: slider),
          if (widget.maximumLabel != null) ...[const SizedBox(width: StepSlider.labelGap), widget.maximumLabel!],
        ],
      ),
    );
  }
}

/// SF `square.grid.3x3` (`columns` 3) or `square.grid.2x2` (2): outlined rounded squares in a [size] box.
class GridGlyph extends StatelessWidget {
  const GridGlyph({super.key, required this.columns, this.size = 12, this.color});
  final int columns;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size.square(size),
          painter: _GridGlyphPainter(columns, color ?? context.palette.onSurface),
        ),
      );
}

class _GridGlyphPainter extends CustomPainter {
  _GridGlyphPainter(this.columns, this.color);
  final int columns;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * (columns == 3 ? 0.085 : 0.1);
    final gap = size.width * (columns == 3 ? 0.12 : 0.16);
    final cell = (size.width - gap * (columns - 1)) / columns;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    for (var row = 0; row < columns; row++) {
      for (var col = 0; col < columns; col++) {
        final rect = Rect.fromLTWH(col * (cell + gap), row * (cell + gap), cell, cell).deflate(stroke / 2);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.22)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GridGlyphPainter old) => old.columns != columns || old.color != color;
}
