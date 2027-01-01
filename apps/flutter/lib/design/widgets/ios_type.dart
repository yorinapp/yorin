import 'package:flutter/widgets.dart';

/// iOS Dynamic Type sizes at the default text size, so ports of SwiftUI's `.font(.caption)` and friends read the
/// same. The family comes from the surrounding `DefaultTextStyle` (the Cupertino theme's system font).
///
/// Each style carries the tracking and leading SwiftUI applies at that size (Apple's Dynamic Type table, Large):
/// without them every style inherits the Cupertino default text style's -0.41 tracking, which is meant for 17 points,
/// so 15- and 13-point text draws 5-7 % narrower and its lines about 2 points shorter than on iOS. [largeTitle] keeps
/// its natural line height: the bars place it by measured offsets.
abstract final class IosType {
  static const largeTitle = TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: 0.4);
  static const title2 = TextStyle(fontSize: 22, fontWeight: FontWeight.w400, letterSpacing: -0.26, height: 28 / 22);
  static const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w400, letterSpacing: -0.45, height: 25 / 20);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, height: 22 / 17);
  static const body = TextStyle(fontSize: 17, letterSpacing: -0.43, height: 22 / 17);
  static const callout = TextStyle(fontSize: 16, letterSpacing: -0.31, height: 21 / 16);
  static const subheadline = TextStyle(fontSize: 15, letterSpacing: -0.23, height: 20 / 15);
  static const footnote = TextStyle(fontSize: 13, letterSpacing: -0.08, height: 18 / 13);
  static const caption = TextStyle(fontSize: 12, letterSpacing: 0, height: 16 / 12);
  static const caption2 = TextStyle(fontSize: 11, letterSpacing: 0.06, height: 13 / 11);
}

extension TextStyleWeight on TextStyle {
  TextStyle get semibold => copyWith(fontWeight: FontWeight.w600);
  TextStyle get bold => copyWith(fontWeight: FontWeight.w700);
  TextStyle get medium => copyWith(fontWeight: FontWeight.w500);

  /// Monospaced digits, for counters that change (`.monospacedDigit()`).
  TextStyle get tabular => copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

/// The system font's rounded design (SwiftUI `.font(.system(…, design: .rounded))`), by its CoreText name. Where
/// the platform has no such family (Android, tests) the default system font is drawn instead.
const roundedSystemFontFamily = '.AppleSystemUIFontRounded';
