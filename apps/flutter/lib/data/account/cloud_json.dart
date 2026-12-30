/// JSON values as the account contract keeps them (iOS `CloudJSON`): plain Dart JSON (`null`, `bool`, `num`,
/// `String`, `List`, `Map<String, Object?>`), so a row's unknown fields go back to the server unchanged
/// (`contracts/fixtures/sync/README.md`, "Row data"). No Flutter imports.
library;

import 'dart:convert';

/// A JSON object.
typedef JsonMap = Map<String, Object?>;

/// Typed reads that behave like the Swift accessors: `string` only for strings, `double` for numbers and numeric
/// strings, `bool` only for booleans.
abstract final class Cj {
  static String? string(Object? v) => v is String ? v : null;

  static double? number(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  /// Swift's `Int64(double)`: truncates toward zero.
  static int? integer(Object? v) {
    final d = number(v);
    if (d == null || d.isNaN || d.isInfinite) return null;
    return d.truncate();
  }

  static bool? boolean(Object? v) => v is bool ? v : null;

  static JsonMap? object(Object? v) {
    if (v is Map<String, Object?>) return v;
    if (v is Map) return v.map((key, value) => MapEntry(key.toString(), value));
    return null;
  }

  static List<Object?>? array(Object? v) => v is List ? v.cast<Object?>() : null;

  /// `.string(value)` or `.null`.
  static Object? optional(String? value) => value;

  /// Decodes UTF-8 JSON text; null for empty input.
  static Object? decode(String text) => text.isEmpty ? null : jsonDecode(text);

  /// Encodes as Swift's `JSONEncoder` with `.sortedKeys` does: keys sorted by code points, whole numbers without
  /// a fraction ("1400000", not "1400000.0").
  static String encode(Object? value) {
    final out = StringBuffer();
    _write(value, out);
    return out.toString();
  }

  static void _write(Object? value, StringBuffer out) {
    if (value == null) {
      out.write('null');
    } else if (value is bool) {
      out.write(value ? 'true' : 'false');
    } else if (value is int) {
      out.write(value);
    } else if (value is double) {
      if (value.isFinite && value.roundToDouble() == value && value.abs() < 9e15) {
        out.write(value.toInt());
      } else {
        out.write(jsonEncode(value));
      }
    } else if (value is num) {
      out.write(value);
    } else if (value is String) {
      out.write(jsonEncode(value));
    } else if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _write(value[i], out);
      }
      out.write(']');
    } else if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(value[keys[i]], out);
      }
      out.write('}');
    } else {
      out.write(jsonEncode(value.toString()));
    }
  }

  /// Structural equality (numbers compare by value, so 1 and 1.0 are equal).
  static bool equals(Object? a, Object? b) {
    if (a is num && b is num) return a == b;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!equals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !equals(a[key], b[key])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// A hash consistent with [equals].
  static int hash(Object? v) {
    if (v is num) return v.toDouble().hashCode;
    if (v is List) return Object.hashAll(v.map(hash));
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return Object.hashAll([for (final k in keys) Object.hash(k, hash(v[k]))]);
    }
    return v.hashCode;
  }
}
