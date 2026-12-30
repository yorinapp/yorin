import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// Colours the iOS screens derive from the palette (`Palette.card(dark:)` and `readableAccent(on:)` in
/// `App/Manga/ChapterListComponents.swift`).
extension PaletteExtras on Palette {
  /// The card behind grouped rows: the page lifted toward white (and a touch of the theme colour on dark themes).
  Color card({required bool dark}) => dark
      ? Color.lerp(Color.lerp(background, const Color(0xFFFFFFFF), 0.07), primary, 0.05)!
      : Color.lerp(background, const Color(0xFFFFFFFF), 0.75)!;

  /// The theme colour when it reads as text on [fill], otherwise the plain text colour.
  Color readableAccent(Color fill) => contrastRatio(primary, fill) >= 3 ? primary : onSurface;
}

/// WCAG contrast ratio between two opaque colours, from 1 to 21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}
