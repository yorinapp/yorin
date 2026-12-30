/// Chapter number recognition and name cleaning, ported from iOS `MangaCore/ChapterRecognition.swift` (J2K's
/// `util/chapter/ChapterRecognition.kt` and `ChapterSanitizer`). The regular expressions and their order are unchanged.
///
/// iOS computes in `Float` and stores `Double(Float)`; [ChapterRecognition.parseChapterNumber] rounds through float32
/// the same way, so a number recognised here is stored bit-for-bit as iOS stores it (10.1 is 10.100000381469727). No
/// Flutter imports.
library;

import 'dart:typed_data';

final _f32 = Float32List(1);

/// [value] rounded to the nearest float32, as Swift's `Float(value)`.
double toFloat32(double value) {
  _f32[0] = value;
  return _f32[0];
}

abstract final class ChapterRecognition {
  /// All cases with Ch.xx: "Mokushiroku Alice Vol.1 Ch. 4: Misrepresentation" → 4
  static final _basic = RegExp(r'(?<=ch\.) *([0-9]+)(\.[0-9]+)?(\.?[a-z]+)?');

  /// Only one number: "Bleach 567: Down With Snowwhite" → 567
  static final _occurrence = RegExp(r'([0-9]+)(\.[0-9]+)?(\.?[a-z]+)?');

  /// After removing the title: "Solanin 028 Vol. 2" → "028 Vol.2" → 28
  static final _withoutManga = RegExp(r'^([0-9]+)(\.[0-9]+)?(\.?[a-z]+)?');

  /// Tags to drop: "Prison School 12 v.1 vol004 version1243 volume64" → "Prison School 12"
  static final _unwanted = RegExp(r'(?<![a-z])(v|ver|vol|version|volume|season|s).?[0-9]+');

  /// Whitespace to drop: "One Piece 12 special" → "One Piece 12special"
  static final _unwantedWhiteSpace = RegExp(r'(\s)(extra|special|omake)');

  /// The chapter number for [chapterName] in a manga called [mangaTitle], or [current] when the source already gave
  /// one (anything above -1, or -2 which means "not a number" upstream).
  static double parseChapterNumber(String chapterName, String mangaTitle, {double current = -1}) {
    final given = toFloat32(current);
    if (given == -2 || given > -1) return given;

    var name = chapterName.toLowerCase().replaceAll(',', '.').replaceAll('-', '.');

    for (final match in _matches(_unwantedWhiteSpace, name)) {
      name = name.replaceAll(match, _trimSpaces(match));
    }
    for (final match in _matches(_unwanted, name)) {
      name = name.replaceAll(match, '');
    }

    final basic = _basic.firstMatch(name);
    if (basic != null) {
      final n = _number(basic);
      if (n != null) return n;
    }

    final occurrences = _occurrence.allMatches(name).toList();
    if (occurrences.length == 1) {
      final n = _number(occurrences.first);
      if (n != null) return n;
    }

    final withoutManga = _trimSpaces(name.replaceAll(mangaTitle.toLowerCase(), ''));
    final first = _withoutManga.firstMatch(withoutManga);
    if (first != null) {
      final n = _number(first);
      if (n != null) return n;
    }
    final any = _occurrence.firstMatch(withoutManga);
    if (any != null) {
      final n = _number(any);
      if (n != null) return n;
    }
    return given;
  }

  static List<String> _matches(RegExp regex, String text) => [for (final m in regex.allMatches(text)) m[0]!];

  static double? _number(RegExpMatch match) {
    final initial = double.tryParse(match[1] ?? '');
    if (initial == null) return null;
    return toFloat32(toFloat32(initial) + _decimal(match[2], match[3]));
  }

  static double _decimal(String? decimal, String? alpha) {
    if (decimal != null && decimal.isNotEmpty) {
      final value = double.tryParse(decimal);
      if (value != null) return toFloat32(value);
    }
    if (alpha == null || alpha.isEmpty) return 0;
    if (alpha.contains('extra')) return toFloat32(0.99);
    if (alpha.contains('omake')) return toFloat32(0.98);
    if (alpha.contains('special')) return toFloat32(0.97);
    final letters = alpha.startsWith('.') ? alpha.substring(1) : alpha;
    if (letters.isEmpty) return 0;
    final code = letters.codeUnitAt(0);
    if (code > 127) return 0;
    // x.a → x.1, x.b → x.2, …, as upstream's ("0." + (code - 96)).toFloat()
    return toFloat32(double.tryParse('0.${code - 96}') ?? 0);
  }

  /// Swift's `trimmingCharacters(in: .whitespaces)`: spaces and tabs, not newlines.
  static String _trimSpaces(String s) => s.replaceAll(_edgeSpaces, '');
  static final _edgeSpaces = RegExp(r'^[\t\p{Zs}]+|[\t\p{Zs}]+$', unicode: true);
}

/// Cleans chapter names (J2K's `ChapterSanitizer`): trims, drops a leading manga title, then trims whitespace and the
/// separators `-`, `_`, `,` and `:`.
abstract final class ChapterSanitizer {
  static final _edgeWhitespace = RegExp(r'^[\s\u0085]+|[\s\u0085]+$');
  static final _edgeTrim = RegExp(r'^[\s\u0085       　\-_,:]+|'
      r'[\s\u0085       　\-_,:]+$');

  static String sanitize(String name, String mangaTitle) {
    var result = name.replaceAll(_edgeWhitespace, '');
    if (mangaTitle.isNotEmpty && result.startsWith(mangaTitle)) {
      result = result.substring(mangaTitle.length);
    }
    return result.replaceAll(_edgeTrim, '');
  }
}
