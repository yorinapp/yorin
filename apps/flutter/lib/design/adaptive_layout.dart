import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tablet layout helpers: iOS `AdaptiveLayout` (iPad) and Android's tablet UI (`isTabletUi`, `tablet_ui_mode`).
/// Phones keep their layouts; these change things on a tablet, and most only in a window of regular width.
abstract final class AdaptiveLayout {
  /// Android's `UiPreferences.tabletUiMode` as it is stored: AUTOMATIC, ALWAYS, LANDSCAPE or NEVER. Set at start
  /// and when the setting changes (the iPad build ignores it, as iOS has no such setting).
  static String androidTabletMode = 'AUTOMATIC';

  /// The device is a tablet: its screen (not the window, which Split View narrows) is 600 points or more on the
  /// short side (UIKit `userInterfaceIdiom == .pad`).
  static bool isTabletDevice(BuildContext context) {
    final display = View.of(context).display;
    return (display.size / display.devicePixelRatio).shortestSide >= 600;
  }

  /// The window gets the tablet layouts: a tablet in a window of regular width. iOS `isPadRegular(sizeClass)`; on
  /// Android the "Tablet UI" setting decides (Automatic from 700 dp wide in portrait, 600 dp in landscape).
  static bool isPadRegular(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (defaultTargetPlatform == TargetPlatform.android) {
      final landscape = size.width > size.height;
      final smallest = size.shortestSide;
      return switch (androidTabletMode) {
        'ALWAYS' => true,
        'LANDSCAPE' => landscape,
        'NEVER' => false,
        _ => smallest >= (landscape ? 600 : 700),
      };
    }
    return isTabletDevice(context) && size.width >= 600;
  }

  /// Cover grids on a tablet use somewhat larger covers, which suit its viewing distance (iOS only, as before).
  static double coverScale(BuildContext context) =>
      defaultTargetPlatform == TargetPlatform.iOS && isTabletDevice(context) ? 1.3 : 1;

  /// The widest a plain list's rows get before the list gains side margins.
  static const readableWidth = 820.0;

  /// Side margins that keep content at most [maxWidth] wide in a container [width] wide.
  static double sideMargin(double width, {double maxWidth = readableWidth}) => ((width - maxWidth) / 2).clamp(0, double.infinity);

  /// Window width from which the tablet sidebar shows its labels; narrower windows (a portrait tablet, Split View)
  /// get the icon rail, until the sidebar toggle says otherwise.
  static const sidebarExpandedWidth = 1100.0;

  /// The tablet sidebar's width with labels, and as an icon rail.
  static const sidebarWidth = 260.0;
  static const railWidth = 76.0;

  /// The poster width of the tablet's library and catalogue grids: about seven columns in a 1366-point window.
  static const posterWidth = 128.0;

  /// The anime, TV and movie title page's panel (Up next, Resume, Watch from) beside the episodes.
  static const titlePanelWidth = 400.0;

  /// The tablet manga title page (v2): the backdrop header's height, the side margin of the page, the pinned bar's height
  /// (below the status bar) and how many episode cards sit in a row.
  static const titleHeaderHeight = 394.0;
  static const titleMargin = 36.0;
  static const titlePinnedBarHeight = 72.0;
  static const titleGridColumns = 3;
  static const titlePosterWidth = 170.0;
  static const titleRoundButton = 48.0;
  static const titlePopoverWidth = 420.0;

  /// The tablet Browse's source list and the Settings' page list.
  static const sourceListWidth = 240.0;

  /// The collapsed Browse sources column: just the toggle.
  static const sourceListCollapsedWidth = 56.0;
  static const settingsListWidth = 380.0;

  /// A window wide enough for the tablet title page (below it the phone's single column shows).
  static const titleTwoPaneWidth = 900.0;
}

/// Keeps a full-width scrolling page's content to a readable width on wide windows (iOS `readableContentWidth`).
class ReadableContentWidth extends StatelessWidget {
  const ReadableContentWidth({super.key, required this.child, this.maxWidth = AdaptiveLayout.readableWidth});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
