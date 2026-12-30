/// Supabase's JSON as the Friends League sends it, and the contract's stable keys (iOS `FriendsModels.swift`,
/// `FriendsJSON`, `FriendsHash`). No Flutter imports.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

typedef Json = Map<String, Object?>;

/// Starts [future] for a later `await` alongside others: when an earlier `await` throws first, this one's error
/// still counts as handled instead of surfacing as an uncaught async error. Awaiting it still throws.
Future<T> inParallel<T>(Future<T> future) {
  future.then<void>((_) {}, onError: (Object _) {});
  return future;
}

/// Loose readers for decoded JSON: a wrong type reads as null (or the default), never throws.
abstract final class J {
  static Json? object(Object? value) => value is Map ? value.cast<String, Object?>() : null;

  static List<Object?>? array(Object? value) => value is List ? value.cast<Object?>() : null;

  static String? string(Object? value) => value is String ? value : null;

  static int? integer(Object? value) => switch (value) {
        final int v => v,
        final double v => v.toInt(),
        final String v => int.tryParse(v) ?? double.tryParse(v)?.toInt(),
        _ => null,
      };

  static double? number(Object? value) => switch (value) {
        final num v => v.toDouble(),
        final String v => double.tryParse(v),
        _ => null,
      };

  static bool? boolean(Object? value) => value is bool ? value : null;

  static DateTime? date(Object? value) => value is String ? FriendsJson.parseDate(value) : null;

  static List<String> strings(Object? value) => [
        for (final item in array(value) ?? const <Object?>[])
          if (item is String) item,
      ];

  /// A list of JSON objects decoded with [decode]; rows that fail are skipped.
  static List<T> rows<T>(Object? value, T? Function(Json) decode) => [
        for (final item in array(value) ?? const <Object?>[])
          if (object(item) case final Json row)
            if (decode(row) case final T decoded) decoded,
      ];

  /// `{"Action": 3}` as a map of counts.
  static Map<String, int> counts(Object? value) => {
        for (final MapEntry(:key, :value) in (object(value) ?? const <String, Object?>{}).entries)
          if (integer(value) case final int count) key: count,
      };
}

/// Postgres timestamps: `2026-11-11T10:00:00.123456+00:00`, with a space or `T`, any number of fractional digits,
/// and `Z` or an offset.
abstract final class FriendsJson {
  /// UTC with milliseconds and a `Z`, as iOS `ISO8601DateFormatter` writes with fractional seconds.
  static String formatDate(DateTime date) {
    final utc = date.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = utc.millisecond.toString().padLeft(3, '0');
    return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-${two(utc.day)}'
        'T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}.${ms}Z';
  }

  static final _pattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?\s*(Z|z|[+\-]\d{2}(?::?\d{2})?)?$',
  );

  /// Parses ISO 8601 with any fraction (cut to microseconds), a space or `T`, and `Z` or an offset; no zone reads
  /// as UTC.
  static DateTime? parseDate(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    int g(int i) => int.parse(match.group(i)!);
    final fraction = ('${match.group(7) ?? ''}000000').substring(0, 6);
    final micros = int.parse(fraction);
    var date = DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6), 0, micros);
    final zone = match.group(8);
    if (zone != null && zone.toUpperCase() != 'Z') {
      final sign = zone.startsWith('-') ? -1 : 1;
      final digits = zone.substring(1).replaceAll(':', '');
      final hours = int.parse(digits.substring(0, 2));
      final minutes = digits.length >= 4 ? int.parse(digits.substring(2, 4)) : 0;
      date = date.subtract(Duration(minutes: sign * (hours * 60 + minutes)));
    }
    return date;
  }

  static Object? decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}

/// The contract's stable keys: lowercase hex SHA-256, first 32 characters.
abstract final class FriendsHash {
  static String key(String text) => sha256.convert(utf8.encode(text)).toString().substring(0, 32);

  /// `"<sourceId>|<manga url>"`.
  static String seriesKey({required int sourceId, required String mangaUrl}) => key('$sourceId|$mangaUrl');

  /// `"<sourceId>|<manga url>|<chapter url>"`.
  static String clientId({required int sourceId, required String mangaUrl, required String chapterUrl}) =>
      key('$sourceId|$mangaUrl|$chapterUrl');

  /// The full lowercase hex SHA-256 of [bytes].
  static String hex(List<int> bytes) => sha256.convert(bytes).toString();
}

/// Swift's `localizedCaseInsensitiveCompare` closely enough for names: case-folded, then exact.
int compareNames(String a, String b) {
  final order = a.toLowerCase().compareTo(b.toLowerCase());
  return order;
}

/// "40", "40.5" (`ArenaFormat.number`).
String formatNumber(double value) =>
    value.roundToDouble() == value ? value.toInt().toString() : value.toStringAsFixed(1);
