import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';

/// Every theme as a miniature screen, in a grid that wraps to the width instead of scrolling (`ThemeGrid` on iOS:
/// adaptive columns 76…110 wide, 12 apart, rows 14 apart). The dark grid leaves out light-only themes.
class ThemeGrid extends StatelessWidget {
  const ThemeGrid({
    super.key,
    required this.dark,
    required this.selection,
    required this.onSelect,
    this.padding = const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 22.7),
  });

  /// Around the grid: iOS's `.padding(.vertical, 8)` plus, in a settings row, the row's insets (the default);
  /// the welcome flow's card passes its own.
  final EdgeInsets padding;

  final bool dark;
  final AppTheme selection;
  final ValueChanged<AppTheme> onSelect;

  static const _minWidth = 76.0;
  static const _maxWidth = 110.0;
  static const _spacing = 12.0;

  /// SwiftUI's adaptive grid: as many columns of at least [_minWidth] as fit, sharing the width, at most
  /// [_maxWidth] each.
  static double itemWidth(double available) {
    final columns = ((available + _spacing) / (_minWidth + _spacing)).floor().clamp(1, 1 << 20);
    final width = (available - _spacing * (columns - 1)) / columns;
    return width.clamp(0, _maxWidth).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final themes = AppTheme.values.where((t) => !dark || t.hasDarkVariant);
    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = itemWidth(constraints.maxWidth);
          return Wrap(
            spacing: _spacing,
            runSpacing: 14,
            children: [
              for (final theme in themes)
                SizedBox(
                  width: width,
                  child: ThemePreview(
                    theme: theme,
                    dark: dark,
                    selected: theme == selection,
                    onTap: () => onSelect(theme),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// A miniature screen in a theme's colours: a title, two rows of covers and a tab bar with the accent, like the
/// previews in J2K's theme picker. The selected one has a ring and a check in its accent.
class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key, required this.theme, required this.dark, required this.selected, this.onTap});

  final AppTheme theme;
  final bool dark;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = theme.palette(dark: dark);
    final name = dark ? theme.darkName : theme.lightName;
    final outer = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(3),
                  // The ring is an overlay on the 3 pt padding, not a border around it.
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: selected ? palette.primary : const Color(0x00000000),
                      width: 2.5,
                      strokeAlign: BorderSide.strokeAlignInside,
                    ),
                  ),
                  child: _MiniScreen(
                    palette: palette,
                    cover: previewCardColor(palette, dark: dark && theme.hasDarkVariant),
                    frame: outer.secondaryText.withValues(alpha: 0.25),
                  ),
                ),
                if (selected) Positioned(right: -4, bottom: -4, child: _Check(palette: palette)),
              ],
            ),
            // VStack(spacing: 6) between the preview and the name.
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? outer.onSurface : CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card colour iOS fills the preview's covers with (`Palette.card(dark:)`): the background three quarters of
/// the way to white in light themes; 7% toward white, then 5% toward the accent in dark ones.
Color previewCardColor(Palette palette, {required bool dark}) {
  const white = Color(0xFFFFFFFF);
  return dark
      ? Color.lerp(Color.lerp(palette.background, white, 0.07), palette.primary, 0.05)!
      : Color.lerp(palette.background, white, 0.75)!;
}

class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.palette, required this.cover, required this.frame});

  final Palette palette;
  final Color cover;
  final Color frame;

  @override
  Widget build(BuildContext context) {
    final dot = palette.onSurface.withValues(alpha: 0.35);
    return AspectRatio(
      aspectRatio: 0.62,
      child: Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: frame, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 5,
              decoration: BoxDecoration(
                color: palette.onSurface.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            for (var row = 0; row < 2; row++) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: coverAspectRatio,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: cover, borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [_Dot(palette.primary), _Dot(dot), _Dot(dot)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// `checkmark.circle.fill` at `.body` in palette rendering: the palette's accent disc with SF's bold onPrimary tick
/// (a template symbol can't carry two colours, so the tick is drawn).
class _Check extends StatelessWidget {
  const _Check({required this.palette});
  final Palette palette;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('themeGrid.check'),
    width: 20,
    height: 20,
    decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
    child: CustomPaint(painter: ThemeCheckPainter(palette.onPrimary)),
  );
}

/// The tick of SF `checkmark.circle.fill`: round-capped, about a tenth of the disc thick.
class ThemeCheckPainter extends CustomPainter {
  const ThemeCheckPainter(this.color);
  final Color color;

  /// The stroke as a share of the disc's diameter.
  static const strokeShare = 0.105;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final path = Path()
      ..moveTo(d * 0.29, d * 0.52)
      ..lineTo(d * 0.44, d * 0.67)
      ..lineTo(d * 0.71, d * 0.35);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = d * strokeShare
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(ThemeCheckPainter old) => old.color != color;
}
