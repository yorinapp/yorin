/// Turns subtitle bytes into text (port of `MediaCore/SubtitleEncoding.swift`): a BOM decides (UTF-8, UTF-16
/// LE/BE), then strict UTF-8, then Windows-1252, which never fails. Windows-1252 is decoded from our own table
/// (undefined bytes map to the same code point, as browsers do) so every app produces identical text.
library;

import 'dart:convert';

abstract final class SubtitleEncoding {
  static String decode(List<int> bytes) {
    if (_startsWith(bytes, const [0xEF, 0xBB, 0xBF])) {
      final rest = bytes.sublist(3);
      return _strictUtf8(rest) ?? decodeWindows1252(rest);
    }
    if (_startsWith(bytes, const [0xFF, 0xFE])) return _utf16(bytes.sublist(2), littleEndian: true);
    if (_startsWith(bytes, const [0xFE, 0xFF])) return _utf16(bytes.sublist(2), littleEndian: false);
    return _strictUtf8(bytes) ?? decodeWindows1252(bytes);
  }

  static bool _startsWith(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static String? _strictUtf8(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  static String _utf16(List<int> bytes, {required bool littleEndian}) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add(littleEndian ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  static String decodeWindows1252(List<int> bytes) {
    final out = StringBuffer();
    for (final byte in bytes) {
      out.writeCharCode(byte >= 0x80 && byte <= 0x9F ? _cp1252High[byte - 0x80] : byte);
    }
    return out.toString();
  }

  /// Code points for bytes 0x80–0x9F.
  static const _cp1252High = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
  ];
}
