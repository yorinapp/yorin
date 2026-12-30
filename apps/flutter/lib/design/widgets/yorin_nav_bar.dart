/// The iOS 26 navigation bar: no bar background at the scroll edge, glass buttons (a round back button, the trailing
/// items in one glass capsule), the title inline in the middle, and once content scrolls under it the scroll-edge
/// effect (the page's colour fading out over a soft blur) instead of a solid bar. Measured from
/// `design-reference/ios/settings-sources-*.png` and `manga-details-*.png`: 44-point glass buttons 16 points from the
/// edges, their top at the safe area, the bar 54 points tall, a large title under it.
///
/// [YorinNavigationBar] replaces `CupertinoNavigationBar` (same parameters) and [YorinSliverNavigationBar]
/// `CupertinoSliverNavigationBar` (a large title that collapses into the inline one).
library;

import 'package:flutter/rendering.dart' show OverScrollHeaderStretchConfiguration;

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'back_title.dart';
import 'glass.dart';
import 'sf_symbol.dart';
import 'yorin_menu.dart';
import '../../l10n/l10n.dart';

/// Bar metrics.
abstract final class NavBarMetrics {
  /// The bar under the status bar.
  static const height = 54.0;

  /// A glass button.
  static const button = 44.0;
  static const edge = 16.0;

  /// UIKit's layout margin for [context]'s screen: [edge] on most iPhones, 20 points on the large ones (414 points
  /// wide and up: the Plus and Max models, and iPads), where the bar buttons, list sections and the title page sit
  /// 4 points further in.
  static double edgeOf(BuildContext context) => MediaQuery.sizeOf(context).width >= 414 ? 20 : edge;

  /// The large title's row under the bar.
  static const largeTitleHeight = 52.0;

  /// How far the large title sits below the bar's bottom edge, inside [largeTitleHeight]: iOS 26's large title
  /// baseline is 4 points lower than the row's top (measured on the Settings and Browse tab roots).
  static const largeTitleTop = 4.0;

  /// How far the scroll-edge effect reaches below the bar.
  static const edgeFade = 18.0;
}

// MARK: Glass buttons

/// A 44-point round glass button with an icon (the iOS 26 toolbar's single buttons and the back button).
/// [prominent] fills it with [tint] and draws the icon white (`.glassProminent`).
class GlassIconButton extends StatefulWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.onLongPress,
    this.semanticLabel,
    this.semanticIdentifier,
    this.color,
    this.prominent = false,
    this.tint,
    this.iconSize = 20,
    this.symbol,
    this.symbolWeight = FontWeight.w500,
  });

  final IconData icon;

  /// An SF Symbol drawn instead of [icon] (which stays the fallback where the host can't draw symbols), at
  /// [iconSize] points and [symbolWeight]: SwiftUI's `Image(systemName:)` in a toolbar.
  final String? symbol;
  final FontWeight symbolWeight;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  /// The accessibility identifier (`BackButton` on the back button, as UIKit's).
  final String? semanticIdentifier;

  /// The icon colour; the label colour when null.
  final Color? color;
  final bool prominent;
  final Color? tint;
  final double iconSize;

  @override
  State<GlassIconButton> createState() => _GlassIconButtonState();
}

class _GlassIconButtonState extends State<GlassIconButton> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = widget.onPressed != null;
    final tint = widget.tint ?? palette.primary;
    final iconColor = widget.prominent ? const Color(0xFFFFFFFF) : (widget.color ?? palette.onSurface);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      identifier: widget.semanticIdentifier,
      excludeSemantics: widget.semanticLabel != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _press(false);
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _pressed ? 1.08 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: SizedBox.square(
            dimension: NavBarMetrics.button,
            child: LiquidGlass(
              shape: const CircleBorder(),
              fill: widget.prominent ? tint : null,
              child: Center(
                child: widget.symbol == null
                    ? Icon(
                        widget.icon,
                        size: widget.iconSize,
                        color: enabled ? iconColor : iconColor.withValues(alpha: 0.35),
                      )
                    : SfSymbol(
                        widget.symbol!,
                        size: widget.iconSize,
                        weight: widget.symbolWeight,
                        fallback: widget.icon,
                        color: enabled ? iconColor : iconColor.withValues(alpha: 0.35),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The iOS 26 back button: a glass circle with a chevron, in the label colour. Like UIKit's, VoiceOver reads the
/// previous page's title ([BackTitles.labelFor], else [fallbackLabel]) and its identifier is `BackButton`.
class GlassBackButton extends StatelessWidget {
  const GlassBackButton({super.key, this.onPressed, this.fallbackLabel});

  final VoidCallback? onPressed;

  /// The label when the previous page's title is not known ("Back" when null).
  final String? fallbackLabel;

  /// The chevron's point size.
  static const backSymbolSize = 20.0;

  @override
  Widget build(BuildContext context) => GlassIconButton(
    icon: CupertinoIcons.chevron_back,
    // UIKit's `chevron.backward`: on an iPhone (iOS 26) about 8.5 by 17.5 points, a third taller than the Cupertino
    // glyph.
    symbol: 'chevron.backward',
    symbolWeight: FontWeight.w500,
    iconSize: backSymbolSize,
    semanticLabel: BackTitles.labelFor(ModalRoute.of(context), fallback: fallbackLabel ?? context.l10n.coreBack),
    semanticIdentifier: 'BackButton',
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    onLongPress: () => showBackHistoryMenu(context),
  );

  /// UIKit's back button menu: a long press lists the pages under this one, nearest first, and jumps back to the
  /// one picked.
  static Future<void> showBackHistoryMenu(BuildContext context) async {
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    final pages = BackTitles.history(route, fallback: context.l10n.coreBack);
    if (navigator == null || pages.isEmpty) return;
    await showYorinMenu(context, [
      for (final (page, title) in pages)
        YorinMenuAction(
          label: title,
          onTap: () {
            if (page.isActive) navigator.popUntil((r) => identical(r, page));
          },
        ),
    ]);
  }
}

/// Toolbar items grouped in one glass capsule, 44 points tall (a `ToolbarItemGroup`).
class GlassToolbarGroup extends StatelessWidget {
  const GlassToolbarGroup({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 2),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: NavBarMetrics.button,
    child: LiquidGlass(
      child: Padding(
        padding: padding,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    ),
  );
}

/// A bar item that draws its own background and stays off glass, as a toolbar button with a filled label does on
/// iOS 26 (Settings › Sources' primary-colour '+' circle). [glassBarItem] passes it through unchanged.
class PlainBarItem extends StatelessWidget {
  const PlainBarItem({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Puts a bar item on glass, as iOS 26 does by itself: a lone icon button in a circle, anything else (a text
/// button, a row of buttons) in a capsule. Items that already are glass pass through.
Widget glassBarItem(Widget item) {
  if (item is GlassIconButton ||
      item is GlassToolbarGroup ||
      item is GlassBackButton ||
      item is LiquidGlass ||
      item is PlainBarItem) {
    return item;
  }
  if (item is CupertinoButton && item.child is Icon) {
    return SizedBox.square(
      dimension: NavBarMetrics.button,
      child: LiquidGlass(
        shape: const CircleBorder(),
        child: Center(child: item),
      ),
    );
  }
  if (item is Row) return GlassToolbarGroup(children: item.children);
  return SizedBox(
    height: NavBarMetrics.button,
    child: LiquidGlass(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Center(widthFactor: 1, child: item),
      ),
    ),
  );
}

// MARK: Scroll-edge effect

/// iOS 26's scroll-edge styles (`.scrollEdgeEffectStyle`): [soft], the default on every bar, a light progressive
/// blur that lets the content show through; [hard], the Library's, an almost opaque band in the page colour;
/// [bar], a large-title `List` with `.searchable` (Settings): the bar's own frosted material, an even, nearly
/// opaque band over a strong blur that ends at the bar's bottom edge, with no fade below it.
enum ScrollEdgeStyle { soft, hard, bar }

/// What iOS 26 draws behind the bar once content scrolls under it, fading out [NavBarMetrics.edgeFade] below the
/// bar. The default [ScrollEdgeStyle.soft] blurs the content progressively (strongest under the status bar) with a
/// light veil of the page colour, so no solid band appears over a title's backdrop or a list; [ScrollEdgeStyle.hard]
/// is the page colour, strong at the top, over a light blur. [visible] animates it in and out.
class ScrollEdgeEffect extends StatelessWidget {
  const ScrollEdgeEffect({
    super.key,
    required this.visible,
    required this.height,
    this.color,
    this.style = ScrollEdgeStyle.soft,
    this.tint = true,
  });

  final bool visible;

  /// Off: only the progressive blur behind the bar, with no veil of the page colour (the manga Library's bar with
  /// sticking category headers, where iOS adds nothing of its own and the bar stays transparent).
  final bool tint;

  /// The bar's height including the status bar; the fade reaches below it.
  final double height;

  /// The page colour; the theme background when null.
  final Color? color;

  final ScrollEdgeStyle style;

  /// The veil's alpha at the top, at the bar's bottom edge and at the end of the fade.
  static List<double> veil(ScrollEdgeStyle style) => switch (style) {
    ScrollEdgeStyle.soft => const [0.6, 0.18, 0],
    ScrollEdgeStyle.hard => const [0.94, 0.78, 0],
    ScrollEdgeStyle.bar => const [0.92, 0.92, 0.92],
  };

  @override
  Widget build(BuildContext context) {
    final base = color ?? context.palette.background;
    if (style == ScrollEdgeStyle.bar) return _material(context, base);
    final total = height + NavBarMetrics.edgeFade;
    final alphas = tint ? veil(style) : const [0.0, 0.0, 0.0];
    // A progressive blur in bands: stronger towards the top, none at the bar's bottom edge.
    final bands = switch (style) {
      ScrollEdgeStyle.soft => const [(0.0, 0.45, 5.0), (0.45, 0.75, 3.0), (0.75, 1.0, 1.5)],
      ScrollEdgeStyle.hard || ScrollEdgeStyle.bar => const [(0.0, 1.0, 6.0)],
    };
    final blurHeight = height - 8;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: SizedBox(
          height: total,
          child: BackdropGroup(
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final (from, to, sigma) in bands)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: blurHeight * from,
                    height: blurHeight * (to - from),
                    child: ClipRect(
                      // The bands share one read of the backdrop: they do not overlap, so each sees what it would
                      // alone, at the cost of one backdrop read instead of one per band.
                      child: GlassBackdrop(grouped: true, 
                        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (tint)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, (height - 12) / total, 1],
                        colors: [for (final a in alphas) base.withValues(alpha: a)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [ScrollEdgeStyle.bar]: one even band exactly [height] tall, blurred and filled to its bottom edge (the bar's
  /// hairline, drawn by the bar, sits on that edge).
  Widget _material(BuildContext context, Color base) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: SizedBox(
        height: height,
        child: ClipRect(
          child: GlassBackdrop(
            solid: base,
            filter: ImageFilter.blur(
              sigmaX: GlassTokens.barBlurSigma,
              sigmaY: GlassTokens.barBlurSigma,
              tileMode: TileMode.mirror,
            ),
            child: ColoredBox(
              color: tint ? GlassTokens.barMaterial(base, dark: context.isDark) : const Color(0x00000000),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ),
  );
}

// MARK: The inline bar

/// The iOS 26 inline navigation bar for `CupertinoPageScaffold.navigationBar`. Takes `CupertinoNavigationBar`'s
/// parameters: [middle] is the inline title; [leading] replaces the glass back button (which shows when the route
/// can pop and [automaticallyImplyLeading]); [trailing] is put on glass. There is no bar background: at rest the page
/// shows through, and once the content scrolls the scroll-edge effect fades it out under the bar.
///
/// The content is laid out below the bar (it fades into the edge effect rather than sliding under the buttons), so
/// pages need no top padding of their own. [scrollsUnder] lays it out under the bar instead, with
/// `MediaQuery.padding.top` covering the bar (a page that pads its scroll view itself); a fully transparent
/// [backgroundColor] does the same and never shows the edge effect (pages that draw a backdrop under the bar, like
/// a title's details). An opaque [backgroundColor] draws a solid bar (sheets with their own surface). [border] is
/// ignored (iOS 26 bars have no hairline); [previousPageTitle] is only the back button's accessibility label when
/// the previous page's title is unknown (iOS 26 back buttons show no title).
class YorinNavigationBar extends StatefulWidget implements ObstructingPreferredSizeWidget {
  const YorinNavigationBar({
    super.key,
    this.middle,
    this.leading,
    this.trailing,
    this.automaticallyImplyLeading = true,
    this.backgroundColor,
    this.border,
    this.previousPageTitle,
    this.scrolledUnder,
    this.scrollsUnder = false,
    this.centerMiddle = true,
    this.scrollEdgeStyle = ScrollEdgeStyle.soft,
  });

  final Widget? middle;

  /// The scroll-edge effect's style: soft, as iOS 26 bars, unless a page asks for the hard one.
  final ScrollEdgeStyle scrollEdgeStyle;

  /// False puts the inline title right after the leading button (iOS 26 does with a toolbar group at the end, as
  /// on a source's page), rather than centred.
  final bool centerMiddle;
  final Widget? leading;
  final Widget? trailing;
  final bool automaticallyImplyLeading;
  final Color? backgroundColor;
  final Border? border;
  final String? previousPageTitle;

  /// Forces the scroll-edge effect on or off; by default it follows the page's scroll views.
  final bool? scrolledUnder;

  /// Lays the content out under the bar (see the class comment).
  final bool scrollsUnder;

  @override
  Size get preferredSize => const Size.fromHeight(NavBarMetrics.height);

  @override
  bool shouldFullyObstruct(BuildContext context) =>
      !scrollsUnder && !(backgroundColor != null && backgroundColor!.a == 0);

  @override
  State<YorinNavigationBar> createState() => _YorinNavigationBarState();
}

class _YorinNavigationBarState extends State<YorinNavigationBar> {
  ScrollNotificationObserverState? _observer;
  bool _scrolled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context);
    _observer?.addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification notification) {
    if (notification is! ScrollUpdateNotification || notification.depth != 0) return;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return;
    final scrolled = (metrics.axisDirection == AxisDirection.down ? metrics.extentBefore : metrics.extentAfter) > 0;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    final solid = widget.backgroundColor != null && widget.backgroundColor!.a >= 1;
    final route = ModalRoute.of(context);
    BackTitles.register(route, BackTitles.titleOf(widget.middle));
    final canPop = route?.impliesAppBarDismissal ?? false;
    final leading =
        widget.leading ??
        (widget.automaticallyImplyLeading && canPop ? GlassBackButton(fallbackLabel: widget.previousPageTitle) : null);
    final transparent = widget.backgroundColor != null && widget.backgroundColor!.a == 0;
    final edge = widget.scrolledUnder ?? _scrolled;
    final bar = _BarRow(
      leading: leading == null ? null : glassBarItem(leading),
      middle: widget.middle,
      trailing: widget.trailing == null ? null : glassBarItem(widget.trailing!),
      middleVisible: true,
      centerMiddle: widget.centerMiddle,
    );
    return SizedBox(
      height: top + NavBarMetrics.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (solid)
            Positioned.fill(child: ColoredBox(color: widget.backgroundColor!))
          else if (!transparent)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ScrollEdgeEffect(
                visible: edge,
                height: top + NavBarMetrics.height,
                color: palette.background,
                style: widget.scrollEdgeStyle,
              ),
            ),
          // The leading and trailing glass share one read of the backdrop.
          Positioned(
            left: 0,
            right: 0,
            top: top,
            height: NavBarMetrics.height,
            child: GlassGroup(child: bar),
          ),
        ],
      ),
    );
  }
}

/// Leading, centred title, trailing, on one 54-point row; the buttons' tops at the row's top.
class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.leading,
    required this.middle,
    required this.trailing,
    required this.middleVisible,
    this.centerMiddle = true,
  });

  final Widget? leading;
  final Widget? middle;
  final Widget? trailing;
  final bool middleVisible;
  final bool centerMiddle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final titleStyle = CupertinoTheme.of(context).textTheme.navTitleTextStyle.copyWith(color: palette.onSurface);
    return NavigationToolbar(
      leading: leading == null
          ? null
          : Padding(
              padding: EdgeInsets.only(left: NavBarMetrics.edgeOf(context), bottom: 10),
              child: leading,
            ),
      middle: middle == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedOpacity(
                opacity: middleVisible ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: DefaultTextStyle(
                  style: titleStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: middle!,
                ),
              ),
            ),
      trailing: trailing == null
          ? null
          : Padding(
              padding: EdgeInsets.only(right: NavBarMetrics.edgeOf(context), bottom: 10),
              child: trailing,
            ),
      middleSpacing: 12,
      centerMiddle: centerMiddle,
    );
  }
}

// MARK: The large-title bar

/// A tab root's or page's large title that collapses into the inline title (iOS `.navigationTitle` with
/// `.large` display mode), as the first sliver of a `CustomScrollView`. The bar itself has no background until the
/// content goes under it. As `UINavigationBar`: a scroll that stops with the title partly collapsed snaps it to fully
/// large or fully inline, and pulling down at the top stretches the bar and scales the large title up.
class YorinSliverNavigationBar extends StatefulWidget {
  const YorinSliverNavigationBar({
    super.key,
    required this.largeTitle,
    this.middle,
    this.leading,
    this.trailing,
    this.subtitle,
    this.automaticallyImplyLeading = true,
    this.scrollEdgeStyle = ScrollEdgeStyle.soft,
    this.hairline = false,
  });

  final Widget largeTitle;

  /// What shows behind the bar once the content scrolls under it.
  final ScrollEdgeStyle scrollEdgeStyle;

  /// A hairline under the scrolled bar (a large-title `List` with `.searchable`, as Settings).
  final bool hairline;

  /// The inline title once collapsed; [largeTitle] when null.
  final Widget? middle;
  final Widget? leading;
  final Widget? trailing;

  /// A line under the large title ("Where each type of title comes from").
  final Widget? subtitle;
  final bool automaticallyImplyLeading;

  /// The large title's height above the inline bar (the part that collapses).
  static double largeHeight({bool subtitle = false}) => NavBarMetrics.largeTitleHeight + (subtitle ? 22 : 0);

  /// Where a scroll that stopped at [pixels] (from the list's start) settles: the large title fully shown (0) or
  /// fully collapsed ([large]); null when it is already at rest outside the collapsing range.
  static double? snapTarget(double pixels, double large) {
    if (pixels <= 0 || pixels >= large) return null;
    return pixels < large / 2 ? 0 : large;
  }

  @override
  State<YorinSliverNavigationBar> createState() => _YorinSliverNavigationBarState();
}

class _YorinSliverNavigationBarState extends State<YorinSliverNavigationBar> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _position)) return;
    _position?.isScrollingNotifier.removeListener(_scrollingChanged);
    _position = position;
    _position?.isScrollingNotifier.addListener(_scrollingChanged);
  }

  @override
  void dispose() {
    _position?.isScrollingNotifier.removeListener(_scrollingChanged);
    super.dispose();
  }

  /// A scroll came to rest: a half-collapsed large title snaps open or closed, as `UINavigationBar` does.
  void _scrollingChanged() {
    final position = _position;
    if (position == null || position.isScrollingNotifier.value || !position.hasPixels) return;
    if (position.axis != Axis.vertical) return;
    final large = YorinSliverNavigationBar.largeHeight(subtitle: widget.subtitle != null);
    final target = YorinSliverNavigationBar.snapTarget(position.pixels - position.minScrollExtent, large);
    if (target == null) return;
    // After this frame: the notifier fires while the scroll activity is being replaced.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(position, _position) || !position.hasPixels) return;
      if (position.isScrollingNotifier.value) return;
      position.animateTo(
        position.minScrollExtent + target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final route = ModalRoute.of(context);
    BackTitles.register(route, BackTitles.titleOf(widget.middle ?? widget.largeTitle));
    final canPop = route?.impliesAppBarDismissal ?? false;
    final leading = widget.leading ?? (widget.automaticallyImplyLeading && canPop ? const GlassBackButton() : null);
    return SliverPersistentHeader(
      pinned: true,
      delegate: _BarDelegate(
        top: top,
        leading: leading == null ? null : glassBarItem(leading),
        trailing: widget.trailing == null ? null : glassBarItem(widget.trailing!),
        middle: widget.middle ?? widget.largeTitle,
        largeTitle: widget.largeTitle,
        subtitle: widget.subtitle,
        palette: context.palette,
        style: widget.scrollEdgeStyle,
        hairline: widget.hairline ? CupertinoColors.separator.resolveFrom(context) : null,
      ),
    );
  }
}

class _LargeTitle extends StatelessWidget {
  const _LargeTitle({required this.title, this.subtitle});
  final Widget title;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle.copyWith(color: palette.onSurface);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NavBarMetrics.edge),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DefaultTextStyle(style: style, maxLines: 1, overflow: TextOverflow.ellipsis, child: title),
          if (subtitle != null)
            DefaultTextStyle(
              style: TextStyle(fontSize: 15, letterSpacing: -0.23, color: palette.onSurface.withValues(alpha: 0.55)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: subtitle!,
            ),
        ],
      ),
    );
  }
}

class _BarDelegate extends SliverPersistentHeaderDelegate {
  _BarDelegate({
    required this.top,
    required this.leading,
    required this.trailing,
    required this.middle,
    required this.largeTitle,
    required this.subtitle,
    required this.palette,
    this.style = ScrollEdgeStyle.soft,
    this.hairline,
  });

  final ScrollEdgeStyle style;
  final Color? hairline;

  final double top;
  final Widget? leading;
  final Widget? trailing;
  final Widget middle;
  final Widget largeTitle;
  final Widget? subtitle;
  final Object palette;

  double get _large => YorinSliverNavigationBar.largeHeight(subtitle: subtitle != null);

  @override
  double get minExtent => top + NavBarMetrics.height;
  @override
  double get maxExtent => top + NavBarMetrics.height + _large;

  /// Pulled down at the top, the bar grows with the pull (the large title stretches), as a `UINavigationBar`.
  @override
  OverScrollHeaderStretchConfiguration get stretchConfiguration => OverScrollHeaderStretchConfiguration();

  /// The large title's opacity at [shrinkOffset]: it fades over the last stretch before it goes under the bar.
  static double largeTitleOpacity(double shrinkOffset, double large) =>
      (1 - (shrinkOffset - (large - 24)) / 16).clamp(0.0, 1.0);

  /// The large title's scale for a pull of [stretch] points past the top: up to 1.1, as UIKit grows it.
  static double largeTitleScale(double stretch) => 1 + (stretch.clamp(0.0, 120.0) / 120) * 0.1;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final bar = top + NavBarMetrics.height;
    final collapsed = shrinkOffset >= _large - 12;
    return LayoutBuilder(
      builder: (context, constraints) {
        // How far the header is stretched past its height by a pull at the top.
        final stretch = constraints.maxHeight.isFinite
            ? (constraints.maxHeight - maxExtent).clamp(0.0, double.infinity)
            : 0.0;
        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            // The large title scrolls up under the bar with the content, and moves down and grows with a pull.
            Positioned(
              left: 0,
              right: 0,
              top: bar - shrinkOffset + stretch,
              height: _large,
              child: Opacity(
                opacity: largeTitleOpacity(shrinkOffset, _large),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: NavBarMetrics.largeTitleTop),
                    child: Transform.scale(
                      scale: largeTitleScale(stretch),
                      alignment: Alignment.bottomLeft,
                      child: _LargeTitle(title: largeTitle, subtitle: subtitle),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              // The bar material shows with the hairline, once rows reach the bar; the other styles as soon as
              // anything scrolls.
              child: ScrollEdgeEffect(
                visible: style == ScrollEdgeStyle.bar ? shrinkOffset >= _large : shrinkOffset > 0,
                height: bar,
                style: style,
              ),
            ),
            // Once the rows reach the bar (the large title has gone under it).
            if (hairline != null && shrinkOffset >= _large)
              Positioned(
                left: 0,
                right: 0,
                top: bar - 1 / MediaQuery.devicePixelRatioOf(context),
                height: 1 / MediaQuery.devicePixelRatioOf(context),
                child: ColoredBox(color: hairline!),
              ),
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: NavBarMetrics.height,
              child: GlassGroup(
                child: _BarRow(leading: leading, middle: middle, trailing: trailing, middleVisible: collapsed),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  bool shouldRebuild(_BarDelegate old) =>
      old.top != top ||
      old.leading != leading ||
      old.trailing != trailing ||
      old.middle != middle ||
      old.largeTitle != largeTitle ||
      old.subtitle != subtitle ||
      old.palette != palette ||
      old.style != style ||
      old.hairline != hairline;
}
