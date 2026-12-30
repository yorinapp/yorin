/// The Dock tab bar (Settings › Appearance › Tab bar › Dock), drawn by Flutter on every platform: one floating glass
/// capsule holding a round mode orb (the current mode's accent, its icon in white; tap for the mode menu, swipe to
/// cycle), a thin divider, and the tabs as icons, the selected one expanded into a tinted pill with its label. While
/// the content scrolls down the capsule draws in to the orb and the selected pill.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../l10n/l10n.dart';
import '../theme.dart';
import 'floating_tab_bar.dart' show FloatingDockMode, FloatingModeMenu;
import 'glass.dart';
import 'glass_tab_bar.dart' show GlassTabBar, GlassTabBarItem, TabBarIcon;

class DockTabBar extends StatefulWidget {
  const DockTabBar({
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

  /// A tap on a tab, the selected one included (the shell scrolls to the top on a re-tap).
  final ValueChanged<int> onTap;
  final Color? tint;

  /// Drawn in to the orb and the selected pill (the content is scrolling down).
  final bool collapsed;

  /// The mode menu's rows; no orb with fewer than two.
  final List<FloatingDockMode> modes;
  final ValueChanged<int>? onModeSelected;
  final bool outlinedIcons;

  static const height = 60.0;
  static const orbSize = 44.0;
  static const tabSize = 44.0;
  static const sideMargin = 16.0;
  static const maxWidth = 520.0;
  static const curve = Curves.easeOutCubic;
  static const duration = Duration(milliseconds: 250);

  static double bottomMargin(EdgeInsets viewPadding) => GlassTabBar.bottomMargin(viewPadding);

  /// What the dock covers at the bottom of the screen, from its top edge down: the scroll inset it asks for.
  static double insetFor(EdgeInsets viewPadding) => height + bottomMargin(viewPadding);

  @override
  State<DockTabBar> createState() => _DockTabBarState();
}

class _DockTabBarState extends State<DockTabBar> {
  final _orbKey = GlobalKey();
  ModalRoute<void>? _menuRoute;

  bool get _menuOpen => _menuRoute?.isActive ?? false;

  bool get _hasModes => widget.modes.length > 1 && widget.onModeSelected != null;
  int get _modeIndex {
    final i = widget.modes.indexWhere((m) => m.selected);
    return i < 0 ? 0 : i;
  }

  /// The menu is a route of its own, placed from the orb's rect when it opens, so rebuilding the bar (a setting, a
  /// mode, the glass style) can't leave it half attached.
  void _toggleMenu() {
    HapticFeedback.selectionClick();
    if (_menuOpen) {
      _closeMenu();
      return;
    }
    final box = _orbKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final orb = box.localToGlobal(Offset.zero) & box.size;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final route = RawDialogRoute<void>(
      barrierDismissible: true,
      barrierLabel: context.l10n.commonClose,
      barrierColor: const Color(0x00000000),
      transitionDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
      transitionBuilder: (context, animation, _, child) {
        final v = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: v,
          child: ScaleTransition(
            scale: Tween(begin: 0.86, end: 1.0).animate(v),
            alignment: Alignment.bottomLeft,
            child: child,
          ),
        );
      },
      pageBuilder: (context, _, _) => CustomSingleChildLayout(
        delegate: _AboveOrb(orb),
        child: FloatingModeMenu(
          modes: widget.modes,
          onSelected: (i) {
            _closeMenu();
            widget.onModeSelected?.call(i);
          },
        ),
      ),
    );
    _menuRoute = route;
    Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
      if (identical(_menuRoute, route)) _menuRoute = null;
      if (mounted) setState(() {});
    });
    setState(() {});
  }

  void _closeMenu() {
    final route = _menuRoute;
    if (route == null || !route.isActive) return;
    route.navigator?.removeRoute(route);
    _menuRoute = null;
    if (mounted) setState(() {});
  }

  void _cycle(int step) {
    final n = widget.modes.length;
    HapticFeedback.lightImpact();
    widget.onModeSelected?.call((_modeIndex + step + n) % n);
  }

  @override
  void didUpdateWidget(DockTabBar old) {
    super.didUpdateWidget(old);
    if (!_hasModes) _closeMenu();
  }

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final side = math.max(DockTabBar.sideMargin, (screenWidth - DockTabBar.maxWidth) / 2);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final palette = context.palette;
    final tint = widget.tint ?? palette.primary;
    final duration = reduceMotion ? Duration.zero : DockTabBar.duration;
    final collapsed = widget.collapsed;
    return SizedBox(
      height: DockTabBar.insetFor(viewPadding),
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 0, side, DockTabBar.bottomMargin(viewPadding)),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: DockTabBar.height,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                height: DockTabBar.height,
                child: LiquidGlass(
                  key: const ValueKey('dockTabBar.capsule'),
                  shape: const StadiumBorder(),
                  shadow: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_hasModes) ...[
                          _orb(context),
                          AnimatedContainer(
                            duration: duration,
                            curve: DockTabBar.curve,
                            width: 1,
                            height: 26,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            color: palette.onSurface.withValues(alpha: 0.18),
                          ),
                        ],
                        for (var i = 0; i < widget.items.length; i++)
                          _AnimatedSlot(
                            duration: duration,
                            visible: !collapsed || i == widget.currentIndex,
                            child: _DockTab(
                              item: widget.items[i],
                              selected: i == widget.currentIndex,
                              tint: tint,
                              duration: duration,
                              outlined: widget.outlinedIcons,
                              onTap: () {
                                _closeMenu();
                                widget.onTap(i);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _orb(BuildContext context) {
    final palette = context.palette;
    final mode = widget.modes[_modeIndex];
    final color = mode.color ?? palette.primary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return KeyedSubtree(
      key: _orbKey,
      child: Semantics(
        button: true,
        label: context.l10n.dockModeLabel(mode.label),
        expanded: _menuOpen,
        excludeSemantics: true,
        onTap: _toggleMenu,
        onIncrease: () => _cycle(1),
        onDecrease: () => _cycle(-1),
        child: GestureDetector(
          key: const ValueKey('dockTabBar.orb'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggleMenu,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() < 120) return;
            _closeMenu();
            _cycle(v < 0 ? 1 : -1);
          },
          child: SizedBox.square(
            dimension: DockTabBar.tabSize,
            child: Center(
              child: AnimatedContainer(
                duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                width: DockTabBar.orbSize,
                height: DockTabBar.orbSize,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: AnimatedSwitcher(
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                  child: Icon(mode.icon, key: ValueKey(mode.label), size: 22, color: CupertinoColors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts the menu above the orb, its left edge on the orb's, kept on screen.
class _AboveOrb extends SingleChildLayoutDelegate {
  const _AboveOrb(this.orb);

  final Rect orb;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = orb.left.clamp(8.0, math.max(8.0, size.width - child.width - 8)).toDouble();
    final y = math.max(8.0, orb.top - 14 - child.height);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_AboveOrb old) => old.orb != orb;
}

/// Animates a tab's slot between its width and nothing (drawn in).
class _AnimatedSlot extends StatelessWidget {
  const _AnimatedSlot({required this.duration, required this.visible, required this.child});

  final Duration duration;
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: duration,
      curve: DockTabBar.curve,
      alignment: Alignment.centerLeft,
      child: visible ? child : const SizedBox(width: 0, height: DockTabBar.tabSize),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.tint,
    required this.duration,
    required this.onTap,
    this.outlined = false,
  });

  final GlassTabBarItem item;
  final bool selected;
  final Color tint;
  final Duration duration;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final color = selected ? tint : palette.secondaryText;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: duration,
            curve: DockTabBar.curve,
            constraints: const BoxConstraints(minWidth: DockTabBar.tabSize, minHeight: 40),
            padding: EdgeInsets.symmetric(horizontal: selected ? 12 : 0),
            decoration: ShapeDecoration(
              color: tint.withValues(alpha: selected ? 0.16 : 0),
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Badge(
                  count: item.badge,
                  child: TabBarIcon(item: item, selected: selected, outlined: outlined, color: color, size: 22),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: scaler,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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
          left: 14,
          top: -2,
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
