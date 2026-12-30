/// The iOS 26 floating tab bar drawn by Flutter: the fallback where the UIKit bar of `yorin_native_chrome` does not
/// exist (Android, desktop, tests and parity captures). Measured from `design-reference/ios/settings-*.png`: a glass
/// capsule 62 points tall, 21 points from the screen's sides, its bottom 22 points above the screen's edge on a
/// phone with a home indicator; the selected tab sits on a pill, icon and label in the tint, the rest in the label
/// colour. Content scrolls under it: the shell adds [GlassTabBar.insetFor] to the bottom padding.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'glass.dart';
import 'sf_symbol.dart';

class GlassTabBarItem {
  const GlassTabBarItem({
    required this.icon,
    required this.label,
    IconData? activeIcon,
    this.badge = 0,
    this.symbol,
  }) : activeIcon = activeIcon ?? icon;
  final IconData icon;

  /// The red count at the icon's top right (`.badge(_:)`); none at 0.
  final int badge;

  /// The filled Cupertino icon: the selected tab's in the outlined set, and what stands in for [symbol] until iOS has
  /// drawn it (and where it can't: Android, desktop, tests).
  final IconData activeIcon;
  final String label;

  /// The SF Symbol `RootView` gives the tab (`books.vertical.fill`): the iOS icon set draws it, as `UITabBar` does.
  final String? symbol;
}

/// A tab's icon in the bars Flutter draws, in the set picked in Settings › Appearance › Tab icons: the iPhone app's
/// filled SF Symbols ([outlined] false; the default), or the Cupertino outlines with the selected tab's filled.
class TabBarIcon extends StatelessWidget {
  const TabBarIcon({
    super.key,
    required this.item,
    required this.selected,
    required this.color,
    this.outlined = false,
    this.size = symbolSize,
  });

  final GlassTabBarItem item;
  final bool selected;
  final Color color;
  final bool outlined;

  /// The symbol's point size.
  final double size;

  /// `UITabBar`'s symbol size and weight on iOS 26, measured on an iPhone: the books 29 points wide, the gear 25,
  /// the magnifying glass 18 across with a 2-point stroke (the regular weight; the filled symbols read bold).
  static const symbolSize = 23.0;
  static const symbolWeight = FontWeight.w400;

  /// The square the icon is centred in, so a symbol that arrives late does not move the label.
  static const box = 30.0;

  @override
  Widget build(BuildContext context) {
    final symbol = item.symbol;
    final Widget icon = !outlined && symbol != null
        ? SfSymbol(
            symbol,
            key: ValueKey('tabIcon.$symbol'),
            size: size,
            weight: symbolWeight,
            color: color,
            fallback: item.activeIcon,
          )
        : Icon(outlined && !selected ? item.icon : item.activeIcon, size: size, color: color);
    return SizedBox(height: box, child: Center(widthFactor: 1, child: icon));
  }
}

class GlassTabBar extends StatelessWidget {
  const GlassTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    this.tint,
    this.outlinedIcons = false,
  });

  final List<GlassTabBarItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  /// The selected tab's colour; the theme's primary when null.
  final Color? tint;

  /// Settings › Appearance › Tab icons › Outlined: the Cupertino outlines rather than the SF Symbols.
  final bool outlinedIcons;

  static const height = 62.0;
  static const sideMargin = 21.0;

  /// The gap under the bar: 22 points over a home indicator (its 34-point inset less 12), 8 on a phone without one.
  /// Android's three-button bar (an inset of 40 dp or more; no iPhone or iPad has one that tall) is a row of buttons,
  /// not a thin indicator the bar may overlap, so the bar sits 8 dp above it.
  static double bottomMargin(EdgeInsets viewPadding) => viewPadding.bottom >= buttonBarInset
      ? viewPadding.bottom + 8
      : viewPadding.bottom > 20
          ? viewPadding.bottom - 12
          : 8;

  /// The smallest bottom inset taken for Android's three-button navigation bar (48 dp on most phones).
  static const buttonBarInset = 40.0;

  /// What the bar covers at the bottom of the screen, from its top edge down: the scroll inset it asks for.
  static double insetFor(EdgeInsets viewPadding) => height + bottomMargin(viewPadding);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final selectedColor = tint ?? palette.primary;
    final viewPadding = MediaQuery.viewPaddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(sideMargin, 0, sideMargin, bottomMargin(viewPadding)),
      child: SizedBox(
        height: height,
        child: LiquidGlass(
          shadow: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: _TabButton(
                      item: items[i],
                      selected: i == currentIndex,
                      color: i == currentIndex ? selectedColor : palette.onSurface,
                      pill: GlassTokens.selection(dark: dark),
                      outlined: outlinedIcons,
                      // `UITabBar` plays no haptic on a tap.
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.selected,
    required this.color,
    required this.pill,
    required this.onTap,
    this.outlined = false,
  });

  final GlassTabBarItem item;
  final bool selected;
  final Color color;
  final Color pill;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: ShapeDecoration(color: selected ? pill : pill.withValues(alpha: 0), shape: const StadiumBorder()),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Badged(
                count: item.badge,
                child: TabBarIcon(item: item, selected: selected, color: color, outlined: outlined),
              ),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.1, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tab badge as UIKit draws it: a red capsule, white count in 13-point text, over the icon's top right.
class _Badged extends StatelessWidget {
  const _Badged({required this.count, required this.child});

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
          top: -4,
          child: Container(
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: const ShapeDecoration(color: CupertinoColors.systemRed, shape: StadiumBorder()),
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 13,
                height: 1.1,
                color: CupertinoColors.white,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
