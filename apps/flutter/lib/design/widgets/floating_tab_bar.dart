/// The experimental floating dock (Settings › Appearance › Tab bar › Floating), drawn by Flutter on every platform in
/// place of the system tab bar. Two pieces of glass float above the bottom edge: a capsule of tabs (an icon over a
/// small label, the selected one on a soft tinted pill) and, on its right, a round mode button whose popover menu
/// switches the app mode, as the mode chip does. While the content scrolls down the capsule draws in: the labels fade
/// away, it gets shorter and narrows to its icons, and slides over to sit next to the mode button. It opens again on
/// the way back up, at the top, or on a tab change. The space it reserves ([insetFor]) is the open dock's, so the
/// content is never laid out again as it draws in.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../theme.dart';
import 'glass.dart';
import 'glass_tab_bar.dart' show GlassTabBar, GlassTabBarItem, TabBarIcon;
import '../../l10n/l10n.dart';

/// One row of the dock's mode menu.
class FloatingDockMode {
  const FloatingDockMode({required this.label, required this.icon, required this.selected, this.color});

  final String label;
  final IconData icon;

  /// The app's current mode: a check and a tinted row.
  final bool selected;

  /// The mode's accent (the Dock's mode orb); the theme's primary when null.
  final Color? color;
}

class FloatingTabBar extends StatefulWidget {
  const FloatingTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    this.tint,
    this.collapsed = false,
    this.modes = const [],
    this.onModeSelected,
    this.outlinedIcons = false,
  });

  final List<GlassTabBarItem> items;
  final int currentIndex;

  /// A tap on a tab, the selected one included.
  final ValueChanged<int> onTap;

  /// The selected tab's colour; the theme's primary when null.
  final Color? tint;

  /// Drawn in to its icons (the content is scrolling down).
  final bool collapsed;

  /// The mode menu's rows; no mode button with fewer than two.
  final List<FloatingDockMode> modes;

  /// A row of the mode menu picked, by its index in [modes].
  final ValueChanged<int>? onModeSelected;

  /// Settings › Appearance › Tab icons › Outlined: the Cupertino outlines rather than the iPhone app's SF Symbols.
  final bool outlinedIcons;

  /// The open capsule's height (the system tab bar's), and drawn in.
  static const height = GlassTabBar.height;
  static const collapsedHeight = 50.0;

  /// The round mode button.
  static const modeButtonSize = 56.0;
  static const modeGap = 8.0;

  /// One tab's width once drawn in, and the capsule's padding either side.
  static const collapsedTabWidth = 52.0;
  static const _capsulePad = 4.0;

  /// The side margin on a phone (the system tab bar's); wider screens keep a phone-sized dock, centred.
  static const sideMargin = GlassTabBar.sideMargin;
  static const maxWidth = 520.0;

  static const menuWidth = 224.0;
  static const menuRadius = 28.0;
  static const menuRowHeight = 48.0;

  static const curve = Curves.easeOutCubic;
  static const duration = Duration(milliseconds: 260);

  /// The gap under the dock: the system tab bar's, so the dock sits where the iPhone app's bar does (22 points over a
  /// home indicator).
  static double bottomMargin(EdgeInsets viewPadding) => GlassTabBar.bottomMargin(viewPadding);

  /// What the dock covers at the bottom of the screen, from its top edge down: the scroll inset it asks for.
  static double insetFor(EdgeInsets viewPadding) => height + bottomMargin(viewPadding);

  @override
  State<FloatingTabBar> createState() => _FloatingTabBarState();
}

class _FloatingTabBarState extends State<FloatingTabBar> {
  final _menu = OverlayPortalController();
  final _anchor = LayerLink();

  bool get _hasModes => widget.modes.length > 1 && widget.onModeSelected != null;

  void _toggleMenu() {
    HapticFeedback.selectionClick();
    _menu.isShowing ? _menu.hide() : _menu.show();
    setState(() {});
  }

  void _closeMenu() {
    if (!_menu.isShowing) return;
    _menu.hide();
    setState(() {});
  }

  @override
  void didUpdateWidget(FloatingTabBar old) {
    super.didUpdateWidget(old);
    if (!_hasModes && _menu.isShowing) _menu.hide();
  }

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final side = math.max(FloatingTabBar.sideMargin, (screenWidth - FloatingTabBar.maxWidth) / 2);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: FloatingTabBar.insetFor(viewPadding),
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 0, side, FloatingTabBar.bottomMargin(viewPadding)),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: FloatingTabBar.height,
            child: LayoutBuilder(
              builder: (context, constraints) => TweenAnimationBuilder<double>(
                tween: Tween<double>(end: widget.collapsed ? 1 : 0),
                duration: reduceMotion ? Duration.zero : FloatingTabBar.duration,
                curve: FloatingTabBar.curve,
                builder: (context, t, _) => _dock(context, constraints.maxWidth, t),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The dock at [t]: 0 open, 1 drawn in.
  Widget _dock(BuildContext context, double width, double t) {
    final modes = _hasModes;
    final buttonRoom = modes ? FloatingTabBar.modeButtonSize + FloatingTabBar.modeGap : 0.0;
    final open = width - buttonRoom;
    final shut = math.min(
      open,
      widget.items.length * FloatingTabBar.collapsedTabWidth + FloatingTabBar._capsulePad * 2,
    );
    final capsuleWidth = open + (shut - open) * t;
    final capsuleHeight = FloatingTabBar.height - (FloatingTabBar.height - FloatingTabBar.collapsedHeight) * t;
    final capsule = SizedBox(
      key: const ValueKey('floatingTabBar.dock'),
      width: capsuleWidth,
      height: capsuleHeight,
      child: _Capsule(
        items: widget.items,
        currentIndex: widget.currentIndex,
        tint: widget.tint ?? context.palette.primary,
        labels: 1 - t,
        outlined: widget.outlinedIcons,
        onTap: (i) {
          _closeMenu();
          widget.onTap(i);
        },
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // With the mode button the capsule keeps to its left and, drawn in, sits right next to it; alone it is centred.
        if (modes)
          Positioned(
            right: buttonRoom,
            top: 0,
            bottom: 0,
            child: Center(child: capsule),
          )
        else
          Center(child: capsule),
        if (modes) Positioned(right: 0, top: 0, bottom: 0, child: Center(child: _modeButton(context))),
      ],
    );
  }

  Widget _modeButton(BuildContext context) {
    final palette = context.palette;
    return CompositedTransformTarget(
      link: _anchor,
      child: OverlayPortal(
        controller: _menu,
        overlayChildBuilder: _menuOverlay,
        child: Semantics(
          button: true,
          label: context.l10n.coreChangeMode,
          expanded: _menu.isShowing,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('floatingTabBar.modeButton'),
            behavior: HitTestBehavior.opaque,
            onTap: _toggleMenu,
            child: SizedBox.square(
              dimension: FloatingTabBar.modeButtonSize,
              child: LiquidGlass(
                shape: const CircleBorder(),
                child: Center(child: Icon(CupertinoIcons.line_horizontal_3, size: 24, color: palette.onSurface)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuOverlay(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        // A tap anywhere else closes the menu without reaching what is under it.
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('floatingTabBar.menuBarrier'),
            behavior: HitTestBehavior.opaque,
            onTap: _closeMenu,
          ),
        ),
        Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: _anchor,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topRight,
            followerAnchor: Alignment.bottomRight,
            offset: const Offset(0, -10),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, v, child) => Opacity(
                opacity: v,
                child: Transform.scale(scale: 0.86 + 0.14 * v, alignment: Alignment.bottomRight, child: child),
              ),
              child: FloatingModeMenu(
                modes: widget.modes,
                onSelected: (i) {
                  _closeMenu();
                  widget.onModeSelected?.call(i);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The glass capsule of tabs, with the selected tab's pill sliding between them.
class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.items,
    required this.currentIndex,
    required this.tint,
    required this.labels,
    required this.onTap,
    this.outlined = false,
  });

  final List<GlassTabBarItem> items;
  final int currentIndex;
  final Color tint;
  final bool outlined;

  /// 1 the labels show, 0 they are gone.
  final double labels;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LiquidGlass(
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(FloatingTabBar._capsulePad),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = constraints.maxWidth / items.length;
            return Stack(
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: currentIndex.toDouble()),
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  builder: (context, at, _) => Positioned(
                    left: at * slot,
                    top: 0,
                    bottom: 0,
                    width: slot,
                    // The system tab bar's pill: a shade under the glass, not a tint.
                    child: DecoratedBox(
                      key: const ValueKey('floatingTabBar.indicator'),
                      decoration: ShapeDecoration(
                        color: GlassTokens.selection(dark: context.isDark),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _DockTab(
                          item: items[i],
                          selected: i == currentIndex,
                          tint: tint,
                          labels: labels,
                          outlined: outlined,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.tint,
    required this.labels,
    required this.onTap,
    this.outlined = false,
  });

  final GlassTabBarItem item;
  final bool selected;
  final Color tint;
  final double labels;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // The capsule's height is fixed, so very large text stops growing here rather than clipping.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Badge(
                count: item.badge,
                child: TabBarIcon(
                  item: item,
                  selected: selected,
                  outlined: outlined,
                  color: selected ? tint : palette.onSurface,
                ),
              ),
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: labels,
                  child: Padding(
                    padding: EdgeInsets.zero,
                    child: Opacity(
                      opacity: labels,
                      child: Text(
                        item.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        textScaler: scaler,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          letterSpacing: 0.1,
                          // As the system bar: the selected tab's label in the tint, the others in the label colour.
                          color: selected ? tint : palette.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The mode button's popover: a row per mode, the current one checked.
class FloatingModeMenu extends StatelessWidget {
  const FloatingModeMenu({super.key, required this.modes, required this.onSelected});

  final List<FloatingDockMode> modes;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    return SizedBox(
      width: FloatingTabBar.menuWidth,
      child: LiquidGlass(
        key: const ValueKey('floatingTabBar.modeMenu'),
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(FloatingTabBar.menuRadius)),
        ),
        blurSigma: GlassTokens.menuBlurSigma,
        fill: GlassTokens.menuFill(dark: dark),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < modes.length; i++)
                Semantics(
                  button: true,
                  selected: modes[i].selected,
                  label: modes[i].label,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(i),
                    child: Container(
                      height: FloatingTabBar.menuRowHeight,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: modes[i].selected
                          ? ShapeDecoration(
                              color: palette.primary.withValues(alpha: 0.14),
                              shape: const RoundedSuperellipseBorder(
                                borderRadius: BorderRadius.all(Radius.circular(20)),
                              ),
                            )
                          : null,
                      child: Row(
                        children: [
                          Icon(modes[i].icon, size: 20, color: palette.onSurface),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              modes[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: palette.onSurface),
                            ),
                          ),
                          if (modes[i].selected) Icon(CupertinoIcons.checkmark, size: 17, color: palette.primary),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tab's count: a red capsule over the icon's top right; none at 0.
class _Badge extends StatelessWidget {
  const _Badge({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: 17,
          top: -3,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: const ShapeDecoration(color: CupertinoColors.systemRed, shape: StadiumBorder()),
            child: Text('$count', style: const TextStyle(fontSize: 11, height: 1.1, color: CupertinoColors.white)),
          ),
        ),
      ],
    );
  }
}
