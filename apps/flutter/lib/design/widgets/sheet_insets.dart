/// The insets every iOS 26 sheet shares, measured on the native app (`design-reference/ios-sim/browse-add-light.png`,
/// `lib-display-sheet-light.png`): a sheet's `NavigationStack` toolbar puts its glass buttons 16 points below the
/// sheet's top edge (the title's centre about 37 points down), and the sheet's corners are about 38 points.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'ios_type.dart';
import 'yorin_nav_bar.dart' show NavBarMetrics;

abstract final class SheetInsets {
  /// The toolbar's buttons sit this far below the sheet's top edge.
  static const barTop = 16.0;

  /// The sheet's (concentric) corner radius: a large sheet's top corners, and all four of a floating one.
  static const radius = 38.0;

  /// [media] inside a sheet: the sheet starts below the status bar, so the top inset is only the toolbar's own.
  static MediaQueryData inside(MediaQueryData media) => media.copyWith(
    padding: media.padding.copyWith(top: barTop),
    viewPadding: media.viewPadding.copyWith(top: barTop),
  );
}

/// Gives [child] the sheet's top inset ([SheetInsets.barTop]) in place of the status bar's, so a
/// `YorinNavigationBar` (or a `SafeArea`) inside a sheet sits where an iOS 26 sheet toolbar does.
class SheetTopInset extends StatelessWidget {
  const SheetTopInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(data: SheetInsets.inside(MediaQuery.of(context)), child: child);
}

/// An iOS 26 sheet's inline toolbar for sheets that draw their own (not a `YorinNavigationBar`): the buttons
/// [SheetInsets.barTop] below the sheet's top and [NavBarMetrics.edge] from its sides, the title centred between
/// them (and ellipsised, not the buttons clipped, when they are wide). 70 points tall, as the bar of a sheet's
/// `NavigationStack`. The buttons are drawn as given: pass them through `glassBarItem` for the glass look.
class SheetToolbar extends StatelessWidget {
  const SheetToolbar({super.key, required this.title, this.leading, this.trailing});

  final String title;
  final Widget? leading;
  final Widget? trailing;

  /// The toolbar's height: [SheetInsets.barTop], the 44-point buttons, and the bar's 10 points under them.
  static const height = SheetInsets.barTop + NavBarMetrics.button + 10;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(NavBarMetrics.edge, SheetInsets.barTop, NavBarMetrics.edge, 10),
      child: NavigationToolbar(
        leading: leading,
        trailing: trailing,
        middleSpacing: 8,
        // Its own node: a header without actions would otherwise merge into the sheet with the buttons.
        middle: Semantics(
          container: true,
          header: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: IosType.headline.copyWith(color: context.palette.onSurface),
          ),
        ),
      ),
    ),
  );
}
