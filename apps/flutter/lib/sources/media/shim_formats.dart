import 'dart:convert';

import 'media_json.dart';

/// What a pasted JSON file is among the shim formats (`contracts/source-shims`, rules 3 and 4 of
/// `contracts/fixtures/sources/format-links.json`), and how Sora's own fields read.
abstract final class ShimFormats {
  /// An object with `sourceName` and `scriptUrl` (or `searchBaseUrl`).
  static bool isSoraModule(Map<Object?, Object?> json) =>
      json['sourceName'] is String && (json['scriptUrl'] is String || json['searchBaseUrl'] is String);

  /// A Hayase manifest: an object with an `extensions` array and `manifestVersion`, or an array whose entries have
  /// `type` and `code`.
  static bool isHayaseManifest(Object? json) {
    if (json is Map) return json['extensions'] is List && json.containsKey('manifestVersion');
    if (json is List) {
      return json.isNotEmpty && json.every((e) => e is Map && e.containsKey('type') && e.containsKey('code'));
    }
    return false;
  }

  /// Sora's `language` ("English (DUB)", "Japanese") as a language code; "" when it is none Yorin knows by name.
  static String soraLanguage(String language) {
    final name = language.replaceAll(RegExp(r'\s*\(.*\)\s*'), '').trim().toLowerCase();
    return const {
          'english': 'en', 'japanese': 'ja', 'spanish': 'es', 'french': 'fr', 'german': 'de', 'italian': 'it',
          'portuguese': 'pt', 'russian': 'ru', 'arabic': 'ar', 'korean': 'ko', 'chinese': 'zh', 'turkish': 'tr',
          'indonesian': 'id', 'vietnamese': 'vi', 'thai': 'th', 'hindi': 'hi', 'polish': 'pl', 'dutch': 'nl',
        }[name] ??
        '';
  }

  /// A Sora module's `type` (`anime`, `movies`, `shows`, or a list) as the media types the app browses by.
  static List<String> soraTypes(Object? type) {
    final raw = type is List ? jsonStrings(type) : [?jsonNonEmpty(type)];
    final out = <String>{};
    for (final t in raw) {
      switch (t.toLowerCase()) {
        case 'movie' || 'movies':
          out.add('movie');
        case 'show' || 'shows' || 'tv' || 'series':
          out.add('tv');
        default:
          out.add('anime');
      }
    }
    return out.isEmpty ? const ['anime'] : out.toList();
  }

  /// [text] decoded, or null when it is not JSON.
  static Object? tryJson(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}
