/// Small text and ordering helpers shared by the media core, written so the Dart port behaves like the Swift
/// originals (`apps/ios/Packages/MangaKit/Sources/MediaCore`). Plain Dart, no Flutter imports.
library;

/// Swift's `Int.max` stand-in for sort keys; web-safe.
const int mediaIntMax = 9007199254740991;

/// A stable sort (Dart's `List.sort` is not): equal elements keep their order.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final indexed = <(int, T)>[];
  var i = 0;
  for (final item in items) {
    indexed.add((i++, item));
  }
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// Lexicographic order of two int lists (Swift's `lexicographicallyPrecedes`), as a comparator result.
int compareIntLists(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return a.length.compareTo(b.length);
}

bool _isSwiftWhitespaceUnit(int c) =>
    c == 0x09 ||
    c == 0x20 ||
    c == 0xA0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200A) ||
    c == 0x202F ||
    c == 0x205F ||
    c == 0x3000;

/// Swift's `trimmingCharacters(in: .whitespaces)`: spaces (Unicode Zs) and tabs, not newlines.
String trimSpaces(String text) {
  var start = 0;
  var end = text.length;
  while (start < end && _isSwiftWhitespaceUnit(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isSwiftWhitespaceUnit(text.codeUnitAt(end - 1))) {
    end--;
  }
  return (start == 0 && end == text.length) ? text : text.substring(start, end);
}

/// Swift's `trimmingCharacters(in: .whitespacesAndNewlines)`.
String trimSpacesAndNewlines(String text) => text.trim();

final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _number = RegExp(r'\p{N}', unicode: true);
final RegExp _alnum = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// `Character.isLetter` for one character (a code point string).
bool isLetterChar(String ch) => _letter.hasMatch(ch);

/// `Character.isNumber` for one character.
bool isNumberChar(String ch) => _number.hasMatch(ch);

/// `CharacterSet.alphanumerics` (letters, marks and numbers) for one code point.
bool isAlphanumericChar(String ch) => _alnum.hasMatch(ch);

bool isAsciiDigit(int c) => c >= 0x30 && c <= 0x39;

/// Whether every code unit is an ASCII digit (false for the empty string).
bool isAsciiDigits(String text) {
  if (text.isEmpty) return false;
  for (final c in text.codeUnits) {
    if (!isAsciiDigit(c)) return false;
  }
  return true;
}

/// Iterates code points as strings.
Iterable<String> codePoints(String text) => text.runes.map(String.fromCharCode);

/// Splits on runs of characters that fail `keep`, dropping empty pieces (Swift `split(whereSeparator:)`).
List<String> splitKeeping(String text, bool Function(String ch) keep) {
  final out = <String>[];
  final buf = StringBuffer();
  for (final ch in codePoints(text)) {
    if (keep(ch)) {
      buf.write(ch);
    } else if (buf.isNotEmpty) {
      out.add(buf.toString());
      buf.clear();
    }
  }
  if (buf.isNotEmpty) out.add(buf.toString());
  return out;
}

// MARK: Folding (NFKD with marks dropped, approximately)

const Map<String, String> _latinBases = {
  'A': 'ÀÁÂÃÄÅĀĂĄǍǞǠǺȀȂȦḀẠẢẤẦẨẪẬẮẰẲẴẶ',
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'C': 'ÇĆĈĊČḈ',
  'c': 'çćĉċčḉ',
  'D': 'ĎḊḌḎḐḒ',
  'd': 'ďḋḍḏḑḓ',
  'E': 'ÈÉÊËĒĔĖĘĚȄȆȨḔḖḘḚḜẸẺẼẾỀỂỄỆ',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'G': 'ĜĞĠĢǦǴḠ',
  'g': 'ĝğġģǧǵḡ',
  'H': 'ĤȞḢḤḦḨḪ',
  'h': 'ĥȟḣḥḧḩḫẖ',
  'I': 'ÌÍÎÏĨĪĬĮİǏȈȊḬḮỈỊ',
  'i': 'ìíîïĩīĭįǐȉȋḭḯỉị',
  'J': 'Ĵ',
  'j': 'ĵǰ',
  'K': 'ĶǨḰḲḴ',
  'k': 'ķǩḱḳḵ',
  'L': 'ĹĻĽḶḸḺḼ',
  'l': 'ĺļľḷḹḻḽ',
  'M': 'ḾṀṂ',
  'm': 'ḿṁṃ',
  'N': 'ÑŃŅŇǸṄṆṈṊ',
  'n': 'ñńņňǹṅṇṉṋ',
  'O': 'ÒÓÔÕÖŌŎŐƠǑǪǬȌȎȪȬȮȰṌṎṐṒỌỎỐỒỔỖỘỚỜỞỠỢ',
  'o': 'òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợ',
  'R': 'ŔŖŘȐȒṘṚṜṞ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  'S': 'ŚŜŞŠȘṠṢṤṦṨ',
  's': 'śŝşšșṡṣṥṧṩ',
  'T': 'ŢŤȚṪṬṮṰ',
  't': 'ţťțṫṭṯṱẗ',
  'U': 'ÙÚÛÜŨŪŬŮŰŲƯǓǕǗǙǛȔȖṲṴṶṸṺỤỦỨỪỬỮỰ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'V': 'ṼṾ',
  'v': 'ṽṿ',
  'W': 'ŴẀẂẄẆẈ',
  'w': 'ŵẁẃẅẇẉẘ',
  'X': 'ẊẌ',
  'x': 'ẋẍ',
  'Y': 'ÝŶŸȲẎỲỴỶỸ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'Z': 'ŹŻŽẐẒẔ',
  'z': 'źżžẑẓẕ',
};

const Map<String, String> _compat = {
  'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st', 'Ĳ': 'IJ', 'ĳ': 'ij',
  'Ŀ': 'L·', 'ŀ': 'l·', 'ŉ': 'ʼn', 'ſ': 's', '…': '...', '‥': '..', '¹': '1', '²': '2', '³': '3', '⁰': '0',
  '½': '1⁄2', '¼': '1⁄4', '¾': '3⁄4', 'Ⅰ': 'I', 'Ⅱ': 'II', 'Ⅲ': 'III', 'Ⅳ': 'IV', 'Ⅴ': 'V', 'Ⅵ': 'VI',
  'Ⅶ': 'VII', 'Ⅷ': 'VIII', 'Ⅸ': 'IX', 'Ⅹ': 'X', 'ⅰ': 'i', 'ⅱ': 'ii', 'ⅲ': 'iii', 'ⅳ': 'iv', 'ⅴ': 'v',
  '™': 'TM', ' ': ' ', '　': ' ', ' ': ' ', ' ': ' ', ' ': ' ', 'ª': 'a', 'º': 'o',
};

const String _voicedKana = 'がぎぐげござじずぜぞだぢづでどばびぶべぼガギグゲゴザジズゼゾダヂヅデドバビブベボ';
const String _semiVoicedKana = 'ぱぴぷぺぽパピプペポ';

final Map<int, String> _foldTable = () {
  final map = <int, String>{};
  _latinBases.forEach((base, variants) {
    for (final r in variants.runes) {
      map[r] = base;
    }
  });
  _compat.forEach((k, v) => map[k.runes.first] = v);
  for (final r in _voicedKana.runes) {
    map[r] = String.fromCharCode(r - 1);
  }
  for (final r in _semiVoicedKana.runes) {
    map[r] = String.fromCharCode(r - 2);
  }
  map['ゔ'.runes.first] = 'う';
  map['ヴ'.runes.first] = 'ウ';
  map['ヷ'.runes.first] = 'ワ';
  map['ヸ'.runes.first] = 'ヰ';
  map['ヹ'.runes.first] = 'ヱ';
  map['ヺ'.runes.first] = 'ヲ';
  return map;
}();

bool _isCombiningMark(int r) =>
    (r >= 0x0300 && r <= 0x036F) ||
    (r >= 0x1AB0 && r <= 0x1AFF) ||
    (r >= 0x1DC0 && r <= 0x1DFF) ||
    (r >= 0x20D0 && r <= 0x20FF) ||
    (r >= 0xFE20 && r <= 0xFE2F) ||
    r == 0x3099 ||
    r == 0x309A;

/// NFKD with nonspacing marks dropped, as far as titles need it: accented Latin letters lose their marks, voiced
/// kana lose their dakuten, full-width ASCII becomes ASCII and common compatibility characters (ligatures,
/// superscripts, roman numerals) are expanded.
String foldMarks(String text) {
  final out = StringBuffer();
  for (final r in text.runes) {
    if (_isCombiningMark(r)) continue;
    if (r >= 0xFF01 && r <= 0xFF5E) {
      out.writeCharCode(r - 0xFEE0);
      continue;
    }
    final mapped = _foldTable[r];
    if (mapped != null) {
      out.write(mapped);
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

/// Finder-like ordering (`localizedStandardCompare`): case-insensitive, digit runs compared by value.
int naturalCompare(String a, String b) {
  final ra = a.toLowerCase();
  final rb = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < ra.length && j < rb.length) {
    final ca = ra.codeUnitAt(i);
    final cb = rb.codeUnitAt(j);
    if (isAsciiDigit(ca) && isAsciiDigit(cb)) {
      var ei = i;
      while (ei < ra.length && isAsciiDigit(ra.codeUnitAt(ei))) {
        ei++;
      }
      var ej = j;
      while (ej < rb.length && isAsciiDigit(rb.codeUnitAt(ej))) {
        ej++;
      }
      final na = BigInt.parse(ra.substring(i, ei));
      final nb = BigInt.parse(rb.substring(j, ej));
      final c = na.compareTo(nb);
      if (c != 0) return c;
      i = ei;
      j = ej;
      continue;
    }
    if (ca != cb) return ca.compareTo(cb);
    i++;
    j++;
  }
  final rest = (ra.length - i).compareTo(rb.length - j);
  return rest != 0 ? rest : a.compareTo(b);
}

/// A loose JSON int: numbers (truncated) and numeric strings.
int? jsonInt(Object? value) {
  if (value is bool) return null;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// A JSON string with whitespace-only values read as missing (the value itself is kept untrimmed).
String? jsonText(Object? value) {
  if (value is! String || trimSpaces(value).isEmpty) return null;
  return value;
}
