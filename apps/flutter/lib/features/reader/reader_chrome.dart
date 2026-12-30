/// The reader's chrome, as iOS draws it (`ReaderComponents.swift`, `ReaderViewControls.swift`,
/// `ReaderRegularMenu.swift`): the dark frosted glass, the round controls, the captioned capsules, the iOS 26 page
/// slider, J2K's vertical seekbar, the toast and the tap zones overlay. Measured against
/// `design-reference/ios/reader-*-menu-*.png`.
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/reduce_transparency.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import 'reading_mode.dart';
import 'tap_navigation.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// The reader's dark glass (iOS `ReaderGlass`): `ultraThinMaterial` in the dark scheme under a black [tint], with a
/// 1 point white hairline at 12%. Over a black page it reads as (15, 15, 16), as on iOS; over a white one it stays
/// dark, as the dark material does. Reduce Transparency makes it solid (white 0.11) and Increase Contrast draws the
/// hairline at 40%.
class ReaderGlass extends StatelessWidget {
  const ReaderGlass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(24)),
    this.tint = 0.45,
    this.padding = EdgeInsets.zero,
    this.shadow = const [BoxShadow(color: Color(0x4D000000), blurRadius: 24, offset: Offset(0, 4))],
  });

  final Widget child;
  final BorderRadius radius;
  final double tint;
  final EdgeInsetsGeometry padding;
  final List<BoxShadow> shadow;

  /// The solid fill with Reduce Transparency on (iOS `Color(white: 0.11)`).
  static const solid = Color(0xFF1C1C1C);

  @override
  Widget build(BuildContext context) {
    // Increase Contrast draws the hairline at 40% (iOS `colorSchemeContrast == .increased`).
    final border = Border.all(color: _white.withValues(alpha: MediaQuery.maybeHighContrastOf(context) ?? false ? 0.4 : 0.12));
    return ValueListenableBuilder<bool>(
      valueListenable: ReduceTransparency.enabled,
      builder: (context, reduce, _) => DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadow),
        child: ClipRRect(
          borderRadius: radius,
          child: reduce
              // Reduce Transparency: a solid fill in place of the material and its tint.
              ? DecoratedBox(
                  decoration: BoxDecoration(color: solid, borderRadius: radius, border: border),
                  child: Padding(padding: padding, child: child),
                )
              : GlassBackdrop(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: DecoratedBox(
                    // The material in the dark scheme every reader control uses (`.environment(colorScheme, .dark)`):
                    // a grey veil that darkens bright pages and lifts black ones to (27, 27, 28), then the tint.
                    decoration: const BoxDecoration(color: Color.fromRGBO(68, 68, 70, 0.4)),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: _black.withValues(alpha: tint), borderRadius: radius, border: border),
                      child: Padding(padding: padding, child: child),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The menu's bars (iOS `readerBar()`): [ReaderGlass] with 24 point corners and a soft shadow; text is white.
class ReaderBar extends StatelessWidget {
  const ReaderBar({super.key, required this.child, this.padding = const EdgeInsets.all(10)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ReaderGlass(
        padding: padding,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: _white),
          child: IconTheme.merge(data: const IconThemeData(color: _white), child: child),
        ),
      );
}

// MARK: Glyphs

/// SF Symbols the reader uses that CupertinoIcons lacks, drawn to their shapes.
enum ReaderGlyph {
  /// `bookmark.square` and `bookmark.square.fill`.
  bookmarkSquare,
  bookmarkSquareFill,

  /// `rectangle.portrait.arrowtriangle.2.inward`, the long strip's mode.
  longStrip,

  /// `square.dashed`, Minimal's shortcuts button.
  squareDashed;

  /// The SF Symbol name, for native menus.
  String get symbol => switch (this) {
        bookmarkSquare => 'bookmark.square',
        bookmarkSquareFill => 'bookmark.square.fill',
        longStrip => 'rectangle.portrait.arrowtriangle.2.inward',
        squareDashed => 'square.dashed',
      };
}

/// A [ReaderGlyph] at [size] points (the SF Symbol's point size).
class ReaderGlyphIcon extends StatelessWidget {
  const ReaderGlyphIcon(this.glyph, {super.key, this.size = 17, this.color});
  final ReaderGlyph glyph;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? IconTheme.of(context).color ?? _white;
    return SizedBox.square(
      dimension: size * 1.24,
      child: CustomPaint(painter: _GlyphPainter(glyph, color)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);
  final ReaderGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.085
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    switch (glyph) {
      case ReaderGlyph.bookmarkSquare || ReaderGlyph.bookmarkSquareFill:
        // Measured on the iPhone's 17 pt semibold symbol: a 15.5 point square (outside edge) with a 1.55 point line,
        // the ribbon 6 points wide, 2.5 points under the top line.
        final ribbon = Path()
          ..moveTo(s * 0.359, s * 0.3)
          ..lineTo(s * 0.641, s * 0.3)
          ..lineTo(s * 0.641, s * 0.668)
          ..lineTo(s * 0.5, s * 0.604)
          ..lineTo(s * 0.359, s * 0.668)
          ..close();
        if (glyph == ReaderGlyph.bookmarkSquareFill) {
          final box = RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.132, s * 0.132, s * 0.736, s * 0.736), Radius.circular(s * 0.19));
          canvas.saveLayer(Offset.zero & size, Paint());
          canvas.drawRRect(box, fill);
          canvas.drawPath(ribbon, Paint()..blendMode = BlendMode.clear);
          canvas.restore();
        } else {
          final box = RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.168, s * 0.168, s * 0.664, s * 0.664), Radius.circular(s * 0.155));
          canvas.drawRRect(box, stroke..strokeWidth = s * 0.073);
          canvas.drawPath(ribbon, fill);
        }
      case ReaderGlyph.longStrip:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.3, s * 0.12, s * 0.4, s * 0.76), Radius.circular(s * 0.08)),
          stroke,
        );
        Path triangle(double tip, double base) => Path()
          ..moveTo(tip, s * 0.5)
          ..lineTo(base, s * 0.38)
          ..lineTo(base, s * 0.62)
          ..close();
        canvas.drawPath(triangle(s * 0.2, s * 0.04), fill);
        canvas.drawPath(triangle(s * 0.8, s * 0.96), fill);
      case ReaderGlyph.squareDashed:
        final rect = RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.12, s * 0.12, s * 0.76, s * 0.76), Radius.circular(s * 0.17));
        final path = Path()..addRRect(rect);
        for (final metric in path.computeMetrics()) {
          var d = 0.0;
          while (d < metric.length) {
            canvas.drawPath(metric.extractPath(d, math.min(d + s * 0.2, metric.length)), stroke);
            d += s * 0.36;
          }
        }
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color;
}

/// A symbol: a CupertinoIcons [icon] or a drawn [glyph], at an SF Symbol's [size] in points (CupertinoIcons draw a
/// little smaller than SF Symbols of the same point size, so they are scaled up to match).
class ReaderSymbol extends StatelessWidget {
  const ReaderSymbol({super.key, this.icon, this.glyph, this.size = 17, this.color})
      : assert(icon != null || glyph != null);
  final IconData? icon;
  final ReaderGlyph? glyph;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => glyph != null
      ? ReaderGlyphIcon(glyph!, size: size, color: color)
      : Icon(icon, size: size * 1.24, color: color);
}

// MARK: Controls

/// A round reader button (iOS `ReaderControl`): a white symbol (17 pt, semibold) on a 40 point disc of white at 14%;
/// [highlighted] draws the symbol in the accent. Disabled at 35%.
class ReaderControl extends StatelessWidget {
  const ReaderControl({
    super.key,
    this.icon,
    this.glyph,
    required this.label,
    this.onPressed,
    this.highlighted = false,
  });
  final IconData? icon;
  final ReaderGlyph? glyph;
  final String label;
  final VoidCallback? onPressed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Opacity(
            opacity: onPressed == null ? 0.35 : 1,
            child: ReaderControlIcon(icon: icon, glyph: glyph, highlighted: highlighted),
          ),
        ),
      );
}

/// The round button's face, also a menu's label (iOS `ReaderControlIcon`).
class ReaderControlIcon extends StatelessWidget {
  const ReaderControlIcon({super.key, this.icon, this.glyph, this.highlighted = false});
  final IconData? icon;
  final ReaderGlyph? glyph;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _white.withValues(alpha: 0.14), shape: BoxShape.circle),
        child: ReaderSymbol(icon: icon, glyph: glyph, color: highlighted ? context.palette.primary : _white),
      );
}

/// A reader button that opens a menu (SwiftUI `Menu` with a `ReaderControlIcon` label).
class ReaderMenuControl extends StatelessWidget {
  const ReaderMenuControl({super.key, required this.icon, required this.label, required this.entries});
  final IconData icon;
  final String label;
  final List<YorinMenuEntry> Function() entries;

  @override
  Widget build(BuildContext context) => YorinMenuButton(
        semanticLabel: label,
        entries: entries,
        child: ReaderControlIcon(icon: icon),
      );
}

/// How much of the bottom row's captions fit (iOS `ReaderBarTier`): capsules with a caption beside the icon, a small
/// caption under each icon, or icons only (a last resort, at the largest text sizes).
enum ReaderBarTier { labels, captions, icons }

/// The caption style of each tier, with the text size applied by the [Text] that draws it.
final TextStyle _labelStyle = IosType.subheadline.medium.copyWith(color: _white);
final TextStyle _captionStyle = IosType.caption2.medium.copyWith(color: _white);

/// Above this text scale (Dynamic Type's accessibility sizes) the bar has no room for captions: icons only.
const _accessibilityScale = 1.35;

/// An icon with its caption, for the bottom bar's buttons (iOS `ReaderControlLabel`). The caption is always one line,
/// never wrapped or hyphenated: [ReaderBarTier.labels] draws a 40 point capsule with a 16 pt symbol and the
/// subheadline caption beside it, [ReaderBarTier.captions] a 44 by 28 capsule with a caption2 line under it (the
/// [caption], or the [title]), and [ReaderBarTier.icons] the round face. [highlighted] is the accent.
class ReaderControlLabel extends StatelessWidget {
  const ReaderControlLabel({
    super.key,
    this.icon,
    this.glyph,
    required this.title,
    this.caption,
    this.highlighted = false,
    this.tier = ReaderBarTier.labels,
  });
  final IconData? icon;
  final ReaderGlyph? glyph;
  final String title;
  final String? caption;
  final bool highlighted;
  final ReaderBarTier tier;

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? context.palette.primary : _white;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (tier == ReaderBarTier.icons || scale > _accessibilityScale) {
      return ReaderControlIcon(icon: icon, glyph: glyph, highlighted: highlighted);
    }
    if (tier == ReaderBarTier.captions) {
      return Column(mainAxisSize: MainAxisSize.min, spacing: 3, children: [
        Container(
          width: 44,
          height: 28,
          alignment: Alignment.center,
          decoration: ShapeDecoration(color: _white.withValues(alpha: 0.14), shape: const StadiumBorder()),
          child: ReaderSymbol(icon: icon, glyph: glyph, size: 16, color: color),
        ),
        Text(caption ?? title, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: _captionStyle.copyWith(color: color)),
      ]);
    }
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: ShapeDecoration(color: _white.withValues(alpha: 0.14), shape: const StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        ReaderSymbol(icon: icon, glyph: glyph, size: 16, color: color),
        const SizedBox(width: 8),
        Text(title, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: _labelStyle.copyWith(color: color)),
      ]),
    );
  }
}

/// One button of the bottom bar: a tap or a menu, drawn as the tier asks. [capsule] buttons (reading mode, Translate,
/// Settings) are captioned capsules in [ReaderBarTier.labels]; the others are round there, as on iOS.
class ReaderBarItem {
  const ReaderBarItem({
    this.icon,
    this.glyph,
    required this.title,
    String? caption,
    this.semanticLabel,
    this.semanticValue,
    this.capsule = false,
    this.highlighted = false,
    this.onTap,
    this.menu,
    this.anchorKey,
  })  : caption = caption ?? title,
        assert(onTap != null || menu != null);
  final IconData? icon;
  final ReaderGlyph? glyph;
  final String title;
  final String caption;
  final String? semanticLabel;
  final String? semanticValue;
  final bool capsule;
  final bool highlighted;
  final VoidCallback? onTap;
  final List<YorinMenuEntry> Function()? menu;

  /// Marks the face, for the one-time tip that points at it.
  final GlobalKey? anchorKey;

  /// The width this item takes in [tier], for picking the tier that fits.
  double width(BuildContext context, ReaderBarTier tier) {
    final scaler = MediaQuery.textScalerOf(context);
    if (tier == ReaderBarTier.icons || scaler.scale(1) > _accessibilityScale) return 40;
    double text(String t, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: t, style: CupertinoTheme.of(context).textTheme.textStyle.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    if (tier == ReaderBarTier.captions) return math.max(44, text(caption, _captionStyle));
    if (!capsule) return 40;
    return 28 + 16 * 1.24 + 8 + text(title, _labelStyle);
  }

  Widget build(BuildContext context, ReaderBarTier tier) {
    final face = KeyedSubtree(
      key: anchorKey,
      child: !capsule && tier == ReaderBarTier.labels
          ? ReaderControlIcon(icon: icon, glyph: glyph, highlighted: highlighted)
          : ReaderControlLabel(icon: icon, glyph: glyph, title: title, caption: caption, highlighted: highlighted, tier: tier),
    );
    final label = semanticLabel ?? title;
    if (menu case final entries?) {
      return Semantics(
        value: semanticValue,
        child: YorinMenuButton(semanticLabel: label, entries: entries, child: face),
      );
    }
    return Semantics(
      button: true,
      label: label,
      value: semanticValue,
      excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: face),
    );
  }
}

/// The reading mode's symbol (iOS `ReadingMode.systemImage`).
({IconData? icon, ReaderGlyph? glyph, String symbol}) readingModeSymbol(ReadingMode mode) => switch (mode) {
      ReadingMode.leftToRight => (icon: CupertinoIcons.arrow_right_square, glyph: null, symbol: 'arrow.right.square'),
      ReadingMode.rightToLeft => (icon: CupertinoIcons.arrow_left_square, glyph: null, symbol: 'arrow.left.square'),
      ReadingMode.vertical => (icon: CupertinoIcons.arrow_down_square, glyph: null, symbol: 'arrow.down.square'),
      ReadingMode.webtoon => (icon: null, glyph: ReaderGlyph.longStrip, symbol: ReaderGlyph.longStrip.symbol),
      ReadingMode.continuousVertical =>
        (icon: CupertinoIcons.arrow_down_to_line, glyph: null, symbol: 'arrow.down.to.line.compact'),
    };

/// A CupertinoIcons stand-in for the reading mode, for places that need an [IconData] (Flutter menus).
IconData readingModeIcon(ReadingMode mode) =>
    readingModeSymbol(mode).icon ?? CupertinoIcons.rectangle_arrow_up_right_arrow_down_left;

// MARK: Bars

/// A one-line title that scrolls when it does not fit (iOS `MarqueeText`, J2K's marquee toolbar title).
class MarqueeText extends StatefulWidget {
  const MarqueeText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> with SingleTickerProviderStateMixin {
  // iOS `Marquee`: 48 points between the copies, 30 points a second, 1.5 s at rest before each pass.
  static const _gap = 48.0;
  static const _speed = 30.0;
  static const _pause = 1.5;
  late final _ticker = createTicker((elapsed) => setState(() => _elapsed = elapsed.inMicroseconds / 1e6));
  double _elapsed = 0;

  @override
  void didUpdateWidget(MarqueeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _elapsed = 0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: CupertinoTheme.of(context).textTheme.textStyle.merge(widget.style)),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        final height = painter.height;
        painter.dispose();
        final scrolls = width > box.maxWidth && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
        if (scrolls != _ticker.isActive) {
          // Started and stopped after the frame, not while building.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || scrolls == _ticker.isActive) return;
            if (scrolls) {
              _ticker.start();
            } else {
              _ticker.stop();
              _elapsed = 0;
            }
          });
        }
        final text = Text(widget.text, maxLines: 1, softWrap: false, overflow: scrolls ? TextOverflow.visible : TextOverflow.ellipsis, style: widget.style);
        if (!scrolls) return text;
        final cycle = (width + _gap) / _speed + _pause;
        final t = _elapsed % cycle;
        final offset = t < _pause ? 0.0 : -(t - _pause) * _speed;
        return ClipRect(
          child: SizedBox(
            height: height,
            width: box.maxWidth,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              child: Transform.translate(
                offset: Offset(offset, 0),
                child: Row(mainAxisSize: MainAxisSize.min, children: [text, const SizedBox(width: _gap), text]),
              ),
            ),
          ),
        );
      });
}

/// The top bar (iOS `topBar`): close, the title and chapter, then [actions] (bookmark the chapter, bookmark the page,
/// the capture menu, the chapter list), 10 points apart.
class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({super.key, required this.title, required this.chapterName, required this.onClose, this.actions = const []});

  final String title;
  final String chapterName;
  final VoidCallback onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ReaderBar(
        child: Row(
          children: [
            ReaderControl(icon: CupertinoIcons.chevron_back, label: context.l10n.commonClose, onPressed: onClose),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MarqueeText(title, style: IosType.headline.copyWith(color: _white)),
                  const SizedBox(height: 2),
                  MarqueeText(chapterName, style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.7))),
                ],
              ),
            ),
            const SizedBox(width: 4),
            for (final (i, action) in actions.indexed) ...[if (i > 0) const SizedBox(width: 10), action],
          ],
        ),
      );
}

/// The page slider of the bottom bar (SwiftUI `Slider` on iOS 26): a 6 point track of white at 13% filled with the
/// accent up to a 37 by 24 point white capsule thumb. [rightToLeft] fills from the right, as the pages turn.
class ReaderPageSlider extends StatefulWidget {
  const ReaderPageSlider({
    super.key,
    required this.page,
    required this.count,
    required this.onChanged,
    required this.onChangeEnd,
    this.rightToLeft = false,
  });

  final int page;
  final int count;
  final bool rightToLeft;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  static const thumbWidth = 37.0;
  static const thumbHeight = 24.0;
  static const trackHeight = 6.0;

  @override
  State<ReaderPageSlider> createState() => _ReaderPageSliderState();
}

class _ReaderPageSliderState extends State<ReaderPageSlider> {
  bool _dragging = false;
  int? _last;

  int _pageAt(double x, double width) {
    if (widget.count <= 1) return 0;
    final usable = math.max(width - ReaderPageSlider.thumbWidth, 1.0);
    var fraction = ((x - ReaderPageSlider.thumbWidth / 2) / usable).clamp(0.0, 1.0);
    if (widget.rightToLeft) fraction = 1 - fraction;
    return (fraction * (widget.count - 1)).round();
  }

  void _move(double x, double width) {
    final page = _pageAt(x, width);
    if (page != _last) {
      _last = page;
      HapticFeedback.selectionClick();
      widget.onChanged(page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.palette.primary;
    return Semantics(
      slider: true,
      label: context.l10n.readerPageSliderLabel,
      value: context.l10n.readerPageOf(widget.page + 1, widget.count),
      increasedValue: widget.page + 1 < widget.count ? context.l10n.readerPageOf(widget.page + 2, widget.count) : null,
      decreasedValue: widget.page > 0 ? context.l10n.readerPageOf(widget.page, widget.count) : null,
      onIncrease: widget.page + 1 < widget.count ? () => widget.onChangeEnd(widget.page + 1) : null,
      onDecrease: widget.page > 0 ? () => widget.onChangeEnd(widget.page - 1) : null,
      child: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth;
        final fraction = widget.count > 1 ? widget.page.clamp(0, widget.count - 1) / (widget.count - 1) : 0.0;
        final travel = width - ReaderPageSlider.thumbWidth;
        final thumbLeft = (widget.rightToLeft ? 1 - fraction : fraction) * travel;
        final thumbCenter = thumbLeft + ReaderPageSlider.thumbWidth / 2;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            setState(() => _dragging = true);
            _last = widget.page;
            _move(d.localPosition.dx, width);
          },
          onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onChangeEnd(_last ?? widget.page);
          },
          onTapUp: (d) => widget.onChangeEnd(_pageAt(d.localPosition.dx, width)),
          child: SizedBox(
            height: 28,
            width: width,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: ReaderPageSlider.trackHeight,
                  decoration: BoxDecoration(color: _white.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(3)),
                ),
                Positioned(
                  left: widget.rightToLeft ? thumbCenter : 0,
                  right: widget.rightToLeft ? 0 : width - thumbCenter,
                  child: Container(
                    height: ReaderPageSlider.trackHeight,
                    decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
                AnimatedPositioned(
                  duration: Duration(milliseconds: _dragging ? 0 : 120),
                  left: thumbLeft,
                  child: AnimatedScale(
                    scale: _dragging ? 1.12 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: Container(
                      width: ReaderPageSlider.thumbWidth,
                      height: ReaderPageSlider.thumbHeight,
                      decoration: const ShapeDecoration(
                        color: _white,
                        shape: StadiumBorder(),
                        shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 2))],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// J2K's vertical seekbar (iOS `VerticalPageSlider`): a 4 point track with a tick per page, the first page at the
/// top, a 22 point white thumb; it reports every page passed while dragging.
class VerticalPageSlider extends StatefulWidget {
  const VerticalPageSlider({super.key, required this.page, required this.count, required this.onChanged, required this.onChangeEnd});
  final int page;
  final int count;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  static const thumb = 22.0;

  static int pageAt(double y, double height, int count) {
    if (count <= 1) return 0;
    final usable = math.max(height - thumb, 1.0);
    return (((y - thumb / 2) / usable).clamp(0.0, 1.0) * (count - 1)).round();
  }

  static double positionOf(int index, double height, int count) =>
      count <= 1 ? thumb / 2 : thumb / 2 + (height - thumb) * index / (count - 1);

  @override
  State<VerticalPageSlider> createState() => _VerticalPageSliderState();
}

class _VerticalPageSliderState extends State<VerticalPageSlider> {
  bool _dragging = false;
  int? _last;

  void _move(double y, double height) {
    final page = VerticalPageSlider.pageAt(y, height, widget.count);
    if (page != _last) {
      _last = page;
      HapticFeedback.selectionClick();
      widget.onChanged(page);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        slider: true,
        label: context.l10n.readerPageSliderLabel,
        value: context.l10n.readerPageOf(widget.page + 1, widget.count),
        child: SizedBox(
          width: 36,
          child: LayoutBuilder(builder: (context, box) {
            final height = box.maxHeight;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (d) {
                setState(() => _dragging = true);
                _last = widget.page;
                _move(d.localPosition.dy, height);
              },
              onVerticalDragUpdate: (d) => _move(d.localPosition.dy, height),
              onVerticalDragEnd: (_) {
                setState(() => _dragging = false);
                widget.onChangeEnd(_last ?? widget.page);
              },
              child: CustomPaint(
                size: Size(36, height),
                painter: _VerticalSliderPainter(
                  page: widget.page,
                  count: widget.count,
                  accent: context.palette.primary,
                  dragging: _dragging,
                ),
              ),
            );
          }),
        ),
      );
}

class _VerticalSliderPainter extends CustomPainter {
  _VerticalSliderPainter({required this.page, required this.count, required this.accent, required this.dragging});
  final int page;
  final int count;
  final Color accent;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    const t = VerticalPageSlider.thumb;
    final mid = size.width / 2;
    final thumbY = VerticalPageSlider.positionOf(page, size.height, count);
    final track = Rect.fromLTWH(mid - 2, t / 2, 4, math.max(size.height - t, 0));
    canvas.drawRRect(RRect.fromRectAndRadius(track, const Radius.circular(2)), Paint()..color = _white.withValues(alpha: 0.25));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(track.left, track.top, 4, thumbY - track.top), const Radius.circular(2)),
      Paint()..color = accent,
    );
    if (count > 1 && (size.height - t) / (count - 1) >= 4) {
      for (var i = 0; i < count; i++) {
        final y = VerticalPageSlider.positionOf(i, size.height, count);
        canvas.drawRect(Rect.fromLTWH(mid - 5, y - 0.75, 10, 1.5), Paint()..color = _white.withValues(alpha: i <= page ? 0.9 : 0.45));
      }
    }
    final r = t / 2 * (dragging ? 1.15 : 1);
    canvas.drawCircle(Offset(mid, thumbY + 1), r, Paint()..color = const Color(0x4D000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawCircle(Offset(mid, thumbY), r, Paint()..color = _white);
  }

  @override
  bool shouldRepaint(_VerticalSliderPainter old) =>
      old.page != page || old.count != count || old.accent != accent || old.dragging != dragging;
}

/// The page slider between the chapter buttons, as a row (iOS `bottomSlider`) or a docked column (`sideSlider`).
class ReaderSliderRow extends StatelessWidget {
  const ReaderSliderRow({
    super.key,
    required this.page,
    required this.pageCount,
    required this.showSlider,
    required this.showChapterButtons,
    required this.rightToLeft,
    required this.onSlide,
    required this.onSlideEnd,
    required this.onPreviousChapter,
    required this.onNextChapter,
    this.vertical = false,
  });

  final int page;
  final int pageCount;
  final bool showSlider;
  final bool showChapterButtons;
  final bool rightToLeft;
  final bool vertical;
  final ValueChanged<int> onSlide;
  final ValueChanged<int> onSlideEnd;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  @override
  Widget build(BuildContext context) {
    final number = IosType.caption.semibold.tabular.copyWith(color: _white);
    final slides = showSlider && pageCount > 1;
    Widget chapter({required bool previous}) => ReaderControl(
          icon: vertical
              ? (previous ? CupertinoIcons.arrow_up_to_line : CupertinoIcons.arrow_down_to_line)
              : (previous ? CupertinoIcons.backward_end_fill : CupertinoIcons.forward_end_fill),
          label: previous ? context.l10n.readerShortcutPreviousChapter : context.l10n.readerShortcutNextChapter,
          onPressed: previous ? onPreviousChapter : onNextChapter,
        );
    if (vertical) {
      return Column(
        spacing: 10,
        children: [
          if (showChapterButtons) chapter(previous: true),
          if (slides) ...[
            Text('${page + 1}', style: number),
            Expanded(child: VerticalPageSlider(page: page, count: pageCount, onChanged: onSlide, onChangeEnd: onSlideEnd)),
            Text('$pageCount', style: number),
          ] else
            const Spacer(),
          if (showChapterButtons) chapter(previous: false),
        ],
      );
    }
    return Row(
      spacing: 10,
      children: [
        if (showChapterButtons) chapter(previous: true),
        if (slides) ...[
          ConstrainedBox(constraints: const BoxConstraints(minWidth: 24), child: Text('${page + 1}', textAlign: TextAlign.center, style: number)),
          Expanded(
            child: ReaderPageSlider(page: page, count: pageCount, rightToLeft: rightToLeft, onChanged: onSlide, onChangeEnd: onSlideEnd),
          ),
          ConstrainedBox(constraints: const BoxConstraints(minWidth: 24), child: Text('$pageCount', textAlign: TextAlign.center, style: number)),
        ] else
          const Spacer(),
        if (showChapterButtons) chapter(previous: false),
      ],
    );
  }
}

/// The bottom bar (iOS `menu`'s lower half): the slider row when it sits at the bottom, then the row of [items] (the
/// buttons chosen in Settings, the web page and Settings), evenly spaced. Every caption stays on one line: when the
/// captions beside the icons do not fit, each icon keeps a small caption under it, and only huge text sizes drop to
/// bare icons. 14 points of padding and between the rows.
class ReaderBottomBar extends StatelessWidget {
  const ReaderBottomBar({super.key, required this.sliderRow, required this.items});

  /// Null when the slider is docked on a side, or hidden with the chapter buttons.
  final Widget? sliderRow;
  final List<ReaderBarItem> items;

  /// The first tier whose buttons fit [width] with at least 8 points between them.
  static ReaderBarTier tierFor(BuildContext context, List<ReaderBarItem> items, double width) {
    for (final tier in ReaderBarTier.values) {
      final needed = items.fold<double>(0, (sum, item) => sum + item.width(context, tier)) + 8.0 * math.max(items.length - 1, 0);
      if (needed <= width) return tier;
    }
    return ReaderBarTier.icons;
  }

  @override
  Widget build(BuildContext context) => ReaderBar(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 14,
          children: [
            ?sliderRow,
            LayoutBuilder(builder: (context, box) {
              final tier = tierFor(context, items, box.maxWidth);
              return Row(
                mainAxisAlignment: items.length == 1 ? MainAxisAlignment.end : MainAxisAlignment.spaceBetween,
                children: [for (final item in items) item.build(context, tier)],
              );
            }),
          ],
        ),
      );
}

/// The one-time tip that points at the Translate button after the update (iOS `ReaderBarTip`): over the button when
/// there is room above it, else under it, in the reader's glass, with Customise and Got it. A tap anywhere else also
/// dismisses it (and goes through to what is under it).
class ReaderBarTip extends StatefulWidget {
  const ReaderBarTip({super.key, required this.anchorKey, required this.onCustomise, required this.onDismiss});
  final GlobalKey anchorKey;
  final VoidCallback onCustomise;
  final VoidCallback onDismiss;

  @override
  State<ReaderBarTip> createState() => _ReaderBarTipState();
}

class _ReaderBarTipState extends State<ReaderBarTip> {
  Rect? _anchor;
  final _tip = GlobalKey();

  @override
  void initState() {
    super.initState();
    _track();
  }

  /// Follows the button: the menu slides in, and a rotation or a new tier moves it.
  void _track() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final target = widget.anchorKey.currentContext?.findRenderObject() as RenderBox?;
        final me = context.findRenderObject() as RenderBox?;
        Rect? rect;
        if (target != null && me != null && target.attached && target.hasSize && me.hasSize) {
          rect = MatrixUtils.transformRect(target.getTransformTo(me), Offset.zero & target.size);
        }
        if (rect != _anchor) setState(() => _anchor = rect);
        _track();
      });

  @override
  Widget build(BuildContext context) {
    final anchor = _anchor;
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      if (anchor == null) return const SizedBox.shrink();
      final width = math.min(300.0, size.width - 32);
      final left = (anchor.center.dx - width / 2).clamp(16.0, math.max(16.0, size.width - width - 16)).toDouble();
      final above = anchor.top > 220;
      final arrowX = (anchor.center.dx - left - 7).clamp(18.0, math.max(18.0, width - 32)).toDouble();
      final l10n = context.l10n;
      final card = Container(
        key: _tip,
        width: width,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 10, children: [
          Text(l10n.readerBarTip, style: IosType.subheadline.copyWith(color: _white)),
          Row(children: [
            _TipButton(title: l10n.readerBarTipCustomise, prominent: false, onTap: widget.onCustomise),
            const Spacer(),
            _TipButton(title: l10n.readerBarTipGotIt, prominent: true, onTap: widget.onDismiss),
          ]),
        ]),
      );
      final arrow = Padding(
        padding: EdgeInsets.only(left: arrowX),
        child: CustomPaint(size: const Size(14, 8), painter: _TipArrowPainter(up: !above)),
      );
      return Stack(children: [
        Positioned.fill(
          child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: (e) {
            final tip = _tip.currentContext?.findRenderObject() as RenderBox?;
            if (tip != null && tip.hasSize && (tip.localToGlobal(Offset.zero) & tip.size).contains(e.position)) return;
            widget.onDismiss();
          }),
        ),
        Positioned(
          left: left,
          top: above ? null : anchor.bottom + 4,
          bottom: above ? size.height - anchor.top + 4 : null,
          child: Semantics(
            container: true,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!above) arrow,
              ReaderGlass(radius: BorderRadius.circular(18), tint: 0.6, child: card),
              if (above) arrow,
            ]),
          ),
        ),
      ]);
    });
  }
}

class _TipButton extends StatelessWidget {
  const _TipButton({required this.title, required this.prominent, required this.onTap});
  final String title;
  final bool prominent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: ShapeDecoration(
              color: prominent ? context.palette.primary : _white.withValues(alpha: 0.16),
              shape: const StadiumBorder(),
            ),
            child: Text(title, maxLines: 1, style: IosType.subheadline.medium.copyWith(color: prominent ? context.palette.onPrimary : _white)),
          ),
        ),
      );
}

class _TipArrowPainter extends CustomPainter {
  _TipArrowPainter({required this.up});
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
          ..moveTo(0, size.height)
          ..lineTo(size.width / 2, 0)
          ..lineTo(size.width, size.height))
        : (Path()
          ..moveTo(0, 0)
          ..lineTo(size.width / 2, size.height)
          ..lineTo(size.width, 0));
    canvas.drawPath(path..close(), Paint()..color = const Color(0xFF1F1F1F));
  }

  @override
  bool shouldRepaint(_TipArrowPainter old) => old.up != up;
}

/// "3 / 12" over the bottom of the page while the menu is hidden (iOS `pageNumber`).
class PageNumberPill extends StatelessWidget {
  const PageNumberPill({super.key, required this.page, required this.count, this.chapter = ''});
  final int page;
  final int count;

  /// The current chapter's name, the pill's accessibility value.
  final String chapter;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: context.l10n.readerPageNumberLabel(page + 1, count),
        value: chapter,
        identifier: 'reader-page-number',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: ShapeDecoration(color: _black.withValues(alpha: 0.55), shape: const StadiumBorder()),
          child: Text('${page + 1} / $count', style: IosType.caption.semibold.tabular.copyWith(color: _white)),
        ),
      );
}

/// A short message over the pages on the reader's glass (iOS `ReaderToast`): footnote semibold, two lines at most.
class ReaderToast extends StatelessWidget {
  const ReaderToast({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: ReaderGlass(
          radius: BorderRadius.circular(100),
          tint: 0.5,
          shadow: const [],
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: IosType.footnote.semibold.copyWith(color: _white),
          ),
        ),
      );
}

/// J2K's navigation overlay (iOS `TapZonesOverlay`): the tap zones in colour with their names, shown briefly when
/// the reader opens or the zones change.
class TapZonesOverlay extends StatelessWidget {
  const TapZonesOverlay({super.key, required this.navigation, required this.mode, required this.invert});
  final TapNavigation navigation;
  final ReadingMode mode;
  final String invert;

  static const _menu = Color(0xCC95818D);
  static const _next = Color(0xCCA6CFD5);
  static const _previous = Color(0xCC7D1128);

  @override
  Widget build(BuildContext context) {
    final regions = navigation.overlayRegions(mode, invert: invert);
    final coversCentre = regions.any((r) => r.$1.contains(0.5, 0.5));
    Widget label(String title) => Text(
          title,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: _white,
            shadows: [Shadow(offset: Offset(1.5, 1.5)), Shadow(blurRadius: 4)],
          ),
        );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          return Stack(children: [
            const Positioned.fill(child: ColoredBox(color: _menu)),
            if (!coversCentre) Center(child: label(context.l10n.readerTapZoneMenu)),
            for (final (rect, step) in regions)
              Positioned(
                left: rect.x * w,
                top: rect.y * h,
                width: rect.width * w,
                height: rect.height * h,
                child: ColoredBox(
                  color: step > 0 ? _next : _previous,
                  child: Center(child: label(step > 0 ? context.l10n.readerTapZoneNext : context.l10n.readerTapZonePrevious)),
                ),
              ),
          ]);
        }),
      ),
    );
  }
}
