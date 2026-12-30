/// The text a notification carries through the platform, in the iOS shape: a map with the link's
/// `AppLink.rawValue` under `AppLink.userInfoKey`, written as JSON because plugin payloads are strings.
library;

import 'dart:convert';

import '../../app/services/deep_links.dart';

abstract final class NotificationPayload {
  static String? encode(AppLink? link, {Map<String, Object?> data = const {}}) =>
      link == null && data.isEmpty ? null : jsonEncode({if (link != null) AppLink.userInfoKey: link.rawValue, if (data.isNotEmpty) 'data': data});

  /// The extra data of a payload (what a notification's buttons act on), empty for none.
  static Map<String, Object?> dataOf(String? payload) {
    if (payload == null || payload.isEmpty) return const {};
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map && decoded['data'] is Map) return (decoded['data'] as Map).cast<String, Object?>();
    } on FormatException {
      return const {};
    }
    return const {};
  }

  /// The link text of a payload ([encode]'s output, or a bare link text), or null.
  static String? linkText(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        final value = decoded[AppLink.userInfoKey];
        return value is String ? value : null;
      }
    } on FormatException {
      return payload;
    }
    return null;
  }

  /// A stable positive 31-bit id for a string identifier (platforms with numeric ids): FNV-1a.
  static int numericId(String identifier) {
    var hash = 0x811c9dc5;
    for (final unit in identifier.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }
}
