/// The generated cover of a novel without one: its title in the book serif on a gradient whose hue comes from the
/// title, the same on every platform (desktop `titleHue` in `poster.ts`).
library;

import 'markup.dart';

abstract final class NovelCoverStyle {
  /// A stable hue (0..359) from a title (FNV-1a over its lowercased, trimmed scalars).
  static int hue(String? title) {
    var hash = 0x811C9DC5;
    var start = 0;
    final text = (title ?? '');
    final runes = text.runes.toList();
    var end = runes.length;
    while (start < end && isSpaceRune(runes[start])) {
      start++;
    }
    while (end > start && isSpaceRune(runes[end - 1])) {
      end--;
    }
    final trimmed = String.fromCharCodes(runes.sublist(start, end)).toLowerCase();
    for (final scalar in trimmed.runes) {
      hash ^= scalar;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash % 360;
  }

  /// The title as set on the cover: single spaces, at most 70 characters.
  static String title(String? title) {
    final parts = (title ?? '').split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final text = parts.join(' ');
    final runes = text.runes.toList();
    if (runes.length <= 70) return text;
    return '${String.fromCharCodes(runes.take(69)).trim()}…';
  }
}
