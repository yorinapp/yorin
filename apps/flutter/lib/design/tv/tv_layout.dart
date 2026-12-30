import 'package:cupertino_ui/cupertino_ui.dart';

import '../tokens.dart';

/// The 10-foot layout, from iOS `TVTheme.swift`. Its sizes are tvOS points on a 1920 × 1080 screen; Android TV lays
/// out at 960 × 540 dp, so every size goes through [TvLayout.px], which scales it to the screen's width.
@immutable
class TvLayout {
  const TvLayout(this.scale);

  /// The layout of the screen [context] is on.
  factory TvLayout.of(BuildContext context) => TvLayout(MediaQuery.sizeOf(context).width / designWidth);

  /// The width the tvOS points are designed for.
  static const designWidth = 1920.0;

  /// Device pixels per tvOS point.
  final double scale;

  /// A tvOS size in logical pixels on this screen.
  double px(double points) => points * scale;

  /// Apple's safe margins: 80 at the sides, 60 top and bottom.
  EdgeInsets get safeArea =>
      EdgeInsets.symmetric(horizontal: px(TvMetrics.safeHorizontal), vertical: px(TvMetrics.safeVertical));

  /// Where a page's content starts: just right of the collapsed side menu.
  double get contentInset => px(TvRailMetrics.contentInset);

  @override
  bool operator ==(Object other) => other is TvLayout && other.scale == scale;

  @override
  int get hashCode => scale.hashCode;
}

/// The side menu and card sizes of `TVTheme.swift` that [TvMetrics] does not carry (tvOS points).
abstract final class TvRailMetrics {
  /// The slim panel sits 24 from the left edge; its icons 48 in (24 + panel padding 8 + pill padding 16).
  static const leading = 24.0;
  static const panelPadding = 8.0;
  static const pillPadding = 16.0;
  static const icon = 56.0;
  static const iconGlyph = 32.0;
  static const collapsed = panelPadding * 2 + pillPadding * 2 + icon;
  static const expanded = 420.0;
  static const row = 80.0;
  static const rowSpacing = 16.0;
  static const panelRadius = 44.0;

  /// Content starts just right of the collapsed panel (24 + 104 = 128, plus 8).
  static const contentInset = 136.0;

  /// The soft fade behind the collapsed icons.
  static const fadeWidth = 320.0;

  static const cardGap = 40.0;
  static const cornerRadius = 20.0;

  /// Type sizes (`TVTheme.Fonts`).
  static const headline = 48.0;
  static const body = 29.0;
  static const brand = 38.0;
}

/// TV motion: the menu spring and the focus lift.
abstract final class TvMotion {
  static const rail = Duration(milliseconds: 380);
  static const railCurve = Curves.easeOutCubic;
  static const focus = Duration(milliseconds: 160);
  static const focusCurve = Curves.easeOut;
  static const scroll = Duration(milliseconds: 220);
}
