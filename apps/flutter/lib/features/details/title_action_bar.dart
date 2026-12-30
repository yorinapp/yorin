/// The button bar of a title page drawn from the reader's [TitlePageLayout] (iOS `TitleActionBar` and `ActionLabel`):
/// Connected (one 52-point glass capsule, the label beside the icon up to three buttons), Tiles (a card per button)
/// or Compact (52-point round buttons), with the icon colour the layout asks for. The page gives the buttons that
/// apply to the open title and what each does; the layout picks, orders and cuts them.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/sf_symbol.dart';
import '../../design/theme.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_menu.dart';
import '../settings/title_page_layout.dart';

/// One button of the bar: its caption and symbol, whether it is on ([filled]: in the library, tracked), and what a
/// tap does: [onTap], or a pull-down [menu] (SwiftUI `Menu` as the button). [onLongPress] is the second gesture
/// ("Add to library" picks categories). [glyph] replaces the symbol (a tracker's logo).
class TitleBarItem {
  const TitleBarItem({
    required this.label,
    required this.icon,
    this.filled = false,
    this.onTap,
    this.onLongPress,
    this.menu,
    this.glyph,
    this.semanticLabel,
    this.symbol,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final List<YorinMenuEntry> Function()? menu;
  final Widget? glyph;
  final String? semanticLabel;

  /// The SF Symbol the iPhone app shows (`heart.fill`); [icon] where iOS can't draw it.
  final String? symbol;
}

class TitleActionBar extends StatelessWidget {
  const TitleActionBar({super.key, required this.layout, required this.items, this.card});
  final TitlePageLayout layout;

  /// The buttons the title offers. The layout shows the ones it lists, up to its style's maximum, and never Share
  /// while Share sits at the top right.
  final Map<TitleAction, TitleBarItem> items;

  /// The surface behind the bar, to pick a readable accent; defaults to the page card.
  final Color? card;

  /// The height of a connected bar and of a compact button (`TitleActionBar.height`).
  static const height = 52.0;

  /// The actions the bar shows for [layout] and [available].
  static List<TitleAction> shown(TitlePageLayout layout, Set<TitleAction> available) => layout.shownButtons(available);

  /// iOS `dynamicTypeSize.isAccessibilitySize`: the text scaled past the largest standard size. The bar then shows
  /// tiles two by two so the captions fit.
  static bool accessibilitySize(BuildContext context) => MediaQuery.textScalerOf(context).scale(17) / 17 > 1.5;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final surface = card ?? palette.card(dark: context.isDark);
    final buttons = layout.shownButtons(items.keys.toSet());
    if (buttons.isEmpty) return const SizedBox.shrink();
    final white = layout.iconColor == TitleIconColor.white;
    final iconColor = white ? palette.onSurface : palette.readableAccent(surface);
    final beside = TitlePageLayout.labelsBeside(buttons.length);
    final accessible = accessibilitySize(context);
    final style = accessible ? TitleBarStyle.tiles : layout.barStyle;

    Widget glyph(TitleBarItem item, Color color) =>
        // iOS `.font(.title3)`: a 20-point glyph (in the 24-point frame where the style has one).
        item.glyph ??
        (item.symbol == null
            ? Icon(item.icon, size: 20, color: color)
            : SfSymbol(item.symbol!, size: 20, color: color, placeholder: Icon(item.icon, size: 20, color: color)));

    Widget body(TitleBarItem item) {
      final fill = item.filled && !white;
      switch (style) {
        case TitleBarStyle.connected:
          final labelColor = white || item.filled ? palette.onSurface : palette.secondaryText;
          // iOS `lineLimit(1)` with `minimumScaleFactor(0.8)`: shrinks at most 20%, then truncates.
          Widget label(TextStyle style) => Flexible(
                child: MinScaleText(item.label, style: style.copyWith(color: labelColor), minScale: 0.8),
              );
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: beside
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [glyph(item, iconColor), const SizedBox(width: 6), label(IosType.subheadline.semibold)],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        glyph(item, iconColor),
                        const SizedBox(height: 3),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [label(IosType.caption2.medium)]),
                      ],
                    ),
            ),
          );
        case TitleBarStyle.tiles:
          final onFill = fill ? palette.onPrimary : null;
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: ShapeDecoration(
              color: fill ? palette.primary : surface,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Column(
              children: [
                SizedBox(height: 24, child: Center(child: glyph(item, onFill ?? iconColor))),
                const SizedBox(height: 3),
                Text(item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: IosType.caption2.medium.copyWith(color: onFill ?? palette.onSurface)),
              ],
            ),
          );
        case TitleBarStyle.compact:
          return Column(
            children: [
              Container(
                width: height,
                height: height,
                decoration: BoxDecoration(color: fill ? palette.primary : surface, shape: BoxShape.circle),
                child: Center(child: glyph(item, fill ? palette.onPrimary : iconColor)),
              ),
              const SizedBox(height: 4),
              Text(item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ],
          );
      }
    }

    Widget button(TitleAction action) {
      final item = items[action]!;
      final content = body(item);
      final Widget tappable = item.menu != null
          ? YorinMenuButton(entries: item.menu!, semanticLabel: item.semanticLabel ?? item.label, child: content)
          : _Pressable(
              onTap: item.onTap,
              onLongPress: item.onLongPress,
              semanticLabel: item.semanticLabel ?? item.label,
              child: content,
            );
      return Expanded(child: tappable);
    }

    final children = [for (final b in buttons) button(b)];
    if (accessible) {
      // `GridRowsLayout(columns: 2, spacing: 8)`: rows of two as tall as their taller tile; a lone last tile keeps
      // the column's width.
      return Column(children: [
        for (var row = 0; row < children.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              children[row],
              const SizedBox(width: 8),
              if (row + 1 < children.length) children[row + 1] else const Spacer(),
            ]),
          ),
        ],
      ]);
    }
    switch (style) {
      case TitleBarStyle.connected:
        return SizedBox(
          height: height,
          child: LiquidGlass(
            shape: const StadiumBorder(),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                shape: StadiumBorder(side: BorderSide(color: palette.onSurface.withValues(alpha: 0.1), width: 0.5)),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) Container(width: 0.5, height: 24, color: palette.onSurface.withValues(alpha: 0.15)),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        );
      case TitleBarStyle.tiles:
        return Row(children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 8), children[i]],
        ]);
      case TitleBarStyle.compact:
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 4), children[i]],
        ]);
    }
  }
}

/// A plain button (`.buttonStyle(.plain)`): dims while pressed.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.child, this.onTap, this.onLongPress, this.semanticLabel});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.semanticLabel,
        excludeSemantics: widget.semanticLabel != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapCancel: () => _press(false),
          onTapUp: (_) => _press(false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  _press(false);
                  widget.onLongPress!();
                },
          child: AnimatedOpacity(
            opacity: _pressed ? 0.55 : 1,
            duration: Duration(milliseconds: _pressed ? 0 : 180),
            child: widget.child,
          ),
        ),
      );
}


/// One line of text that shrinks to fit, down to [minScale] of its size, and then truncates with an ellipsis (SwiftUI
/// `lineLimit(1)` with `minimumScaleFactor`).
class MinScaleText extends StatelessWidget {
  const MinScaleText(this.text, {super.key, required this.style, this.minScale = 0.8, this.textAlign});
  final String text;
  final TextStyle style;
  final double minScale;
  final TextAlign? textAlign;

  /// The scale [text] gets in [maxWidth]: 1 when it fits, else the fitting scale, never under [minScale].
  static double scaleFor(String text, TextStyle style, double maxWidth, {double minScale = 0.8, TextScaler? scaler}) {
    if (!maxWidth.isFinite) return 1;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: scaler ?? TextScaler.noScaling,
    )..layout();
    final width = painter.width;
    painter.dispose();
    if (width <= maxWidth || width == 0) return 1;
    return (maxWidth / width).clamp(minScale, 1.0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final scale = scaleFor(text, style, constraints.maxWidth, minScale: minScale, scaler: MediaQuery.textScalerOf(context));
        final size = style.fontSize ?? 14;
        return Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: scale == 1 ? style : style.copyWith(fontSize: size * scale),
        );
      });
}
