/// SwiftUI's `.sheet` at its default (large) detent: a card over the scaled-back page, pulled down to dismiss (from
/// anywhere above the content, or from the content's list once it is at the top), rather than a full-screen cover.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'sheet_insets.dart';

/// The page sheet route for [builder]. The sheet's scroll controller is the content's primary one, so a list that
/// uses it (no controller of its own) hands a downward drag at its top to the sheet, as on iOS.
CupertinoSheetRoute<T> pageSheetRoute<T>(WidgetBuilder builder, {RouteSettings? settings}) => PageSheetRoute<T>(
  settings: settings,
  // The route takes the top inset off (`removeTop`); the content gets the sheet toolbar's own back.
  scrollableBuilder: (context, controller) => SheetTopInset(
    child: PrimaryScrollController(controller: controller, child: Builder(builder: builder)),
  ),
);

/// Presents [builder] as a page sheet over the whole app (the root navigator), as `.sheet` covers the tab bar.
Future<T?> showPageSheet<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context, rootNavigator: true).push<T>(pageSheetRoute<T>(builder));

/// [CupertinoSheetRoute] as the iOS 26 large sheet: cupertino_ui draws the iOS 18 one (the page behind scaled back on
/// a black fill, the sheet's top 8% of the screen down, 12-point corners). An iOS 26 `.sheet` leaves the presenting
/// page in place, only dimmed, puts its top just under the status bar ([topGapFor]), rounds its corners at
/// [SheetInsets.radius], and its toolbar sits [SheetInsets.barTop] below its top edge.
class PageSheetRoute<T> extends CupertinoSheetRoute<T> {
  // A custom top gap is what turns off cupertino_ui's delegated (scale and black fill) transition of the page behind.
  PageSheetRoute({super.settings, required super.scrollableBuilder, super.enableDrag}) : super(topGap: _fallbackGap);

  static const _fallbackGap = 0.08;

  /// The dim over the presenting page, as `UISheetPresentationController`'s dimming view.
  static const dim = Color(0x33000000);

  /// The sheet's top as a fraction of the screen height: 1 point under the status bar.
  static double topGapFor(MediaQueryData? media) {
    if (media == null || media.size.height <= 0) return _fallbackGap;
    return ((media.viewPadding.top + 1) / media.size.height).clamp(0.01, 0.9);
  }

  @override
  double get topGap {
    final context = navigator?.context;
    return topGapFor(context == null ? null : MediaQuery.maybeOf(context));
  }

  @override
  Color? get barrierColor => dim;

  @override
  Widget buildContent(BuildContext context) => ClipRSuperellipse(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(SheetInsets.radius)),
    child: super.buildContent(context),
  );
}
