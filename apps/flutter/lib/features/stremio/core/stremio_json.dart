/// Lenient readers over decoded JSON, shared by the Stremio parsers (port of `MediaCore/Stremio/StremioJSON.swift`).
/// Blank strings read as missing, numbers may come as strings and strings as numbers, as add-ons are inconsistent.
library;

import 'dart:convert';
import 'dart:typed_data';

abstract final class StremioJson {
  /// The top-level object of `data` (UTF-8 JSON), or null when it is not one.
  static Map<String, Object?>? object(List<int> data) {
    try {
      final decoded = jsonDecode(utf8.decode(data, allowMalformed: true));
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?>? objectOf(Uint8List data) => object(data);

  static String? text(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is String) return value.trim().isEmpty ? null : value;
    if (value is num) return _numberText(value);
    return null;
  }

  static String _numberText(num value) => value is int || value == value.truncateToDouble() && value.abs() < 1e15
      ? value.toInt().toString()
      : value.toString();

  static bool? boolean(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value == 'true' ? true : (value == 'false' ? false : null);
    return null;
  }

  static int? integer(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? number(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  /// A string list; null when the key is missing. A single string reads as a one-item list.
  static List<String>? strings(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is List) {
      return [
        for (final item in value)
          if (item is String && item.isNotEmpty)
            item
          else if (item is num)
            _numberText(item),
      ];
    }
    if (value is String) return [value];
    return null;
  }

  /// A display list: arrays, or a comma-separated string ("Drama, Crime"). Empty when missing.
  static List<String> list(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is List) {
      return [
        for (final item in value)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
    }
    if (value is String) {
      return [
        for (final part in value.split(','))
          if (part.trim().isNotEmpty) part.trim(),
      ];
    }
    return const [];
  }

  static List<Map<String, Object?>> objects(Map<String, Object?>? obj, String key) {
    final value = obj?[key];
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item is Map) item.cast<String, Object?>(),
    ];
  }

  /// Milliseconds since 1970 from an ISO 8601 date or date-time ("2008-01-21T05:00:00.000Z", "2010-07-16").
  static int? dateMs(String? text) {
    final trimmed = text?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final full = DateTime.tryParse(trimmed);
    if (full != null) return full.toUtc().millisecondsSinceEpoch;
    if (trimmed.length >= 10) {
      final day = DateTime.tryParse('${trimmed.substring(0, 10)}T00:00:00Z');
      if (day != null) return day.millisecondsSinceEpoch;
    }
    return null;
  }

  /// The first four-digit run in `text` ("2008-2013" gives 2008).
  static int? year(String? text) {
    if (text == null) return null;
    var digits = '';
    for (final unit in text.codeUnits) {
      if (unit >= 0x30 && unit <= 0x39) {
        digits += String.fromCharCode(unit);
        if (digits.length == 4) return int.parse(digits);
      } else {
        digits = '';
      }
    }
    return null;
  }
}
