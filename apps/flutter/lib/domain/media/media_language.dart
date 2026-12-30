/// Display names for the language codes media providers use (ISO 639-1, both ISO 639-2 forms, and the few
/// OpenSubtitles-specific codes). Port of `MediaCore/MediaLanguage.swift`.
library;

import 'media_text.dart';

abstract final class MediaLanguage {
  static String _normalize(String? code) => trimSpaces(code ?? '').toLowerCase().replaceAll('_', '-');

  static String? _primary(String normalized) {
    for (final part in normalized.split('-')) {
      if (part.isNotEmpty) return part;
    }
    return null;
  }

  /// English display name for `code`. Tries the whole code (lowercased, `_` read as `-`), then its primary
  /// subtag; unknown codes come back uppercased, and an empty or missing code is "Unknown".
  static String displayName(String? code) {
    final normalized = _normalize(code);
    if (normalized.isEmpty) return 'Unknown';
    final name = _names[normalized];
    if (name != null) return name;
    final primary = _primary(normalized);
    if (primary != null) {
      final byPrimary = _names[primary];
      if (byPrimary != null) return byPrimary;
    }
    return normalized.toUpperCase();
  }

  /// Whether two codes name the same language (`ja` and `jpn` do).
  static bool matches(String? lhs, String? rhs) {
    if (lhs == null || rhs == null || lhs.isEmpty || rhs.isEmpty) return false;
    return displayName(lhs).toLowerCase() == displayName(rhs).toLowerCase();
  }

  /// Whether `code` names a language this table knows (a code or an English name); `und`, empty and unknown
  /// codes are not.
  static bool isKnown(String? code) {
    final normalized = _normalize(code);
    if (normalized.isEmpty) return false;
    if (_names.containsKey(normalized)) return true;
    final primary = _primary(normalized);
    if (primary != null && _names.containsKey(primary)) return true;
    return _table.any((e) => e.$2.toLowerCase() == normalized);
  }

  /// One code per language in the table (the two-letter one, `es-419` and `pt-br` for the regional ones), for
  /// language pickers.
  static final List<String> pickerCodes = [
    for (final (codes, _) in _table)
      ...codes.split(' ').where((c) => c.length == 2 || c.contains('-')).take(1),
  ];

  static final Map<String, String> _names = {
    for (final (codes, name) in _table)
      for (final code in codes.split(' ')) code: name,
  };

  static const List<(String, String)> _table = [
    ('en eng', 'English'), ('ja jpn', 'Japanese'), ('es spa', 'Spanish'),
    ('spn es-419 es-mx ea', 'Spanish (Latin America)'), ('pt por', 'Portuguese'),
    ('pob pt-br pb', 'Portuguese (Brazil)'), ('fr fre fra', 'French'), ('de ger deu', 'German'),
    ('it ita', 'Italian'), ('zh chi zho', 'Chinese'), ('ko kor', 'Korean'), ('ar ara', 'Arabic'),
    ('ru rus', 'Russian'), ('pl pol', 'Polish'), ('tr tur', 'Turkish'), ('nl dut nld', 'Dutch'),
    ('sv swe', 'Swedish'), ('no nor nb nob', 'Norwegian'), ('da dan', 'Danish'), ('fi fin', 'Finnish'),
    ('cs cze ces', 'Czech'), ('hu hun', 'Hungarian'), ('ro rum ron', 'Romanian'), ('el gre ell', 'Greek'),
    ('he heb', 'Hebrew'), ('hi hin', 'Hindi'), ('id ind', 'Indonesian'), ('ms may msa', 'Malay'),
    ('th tha', 'Thai'), ('vi vie', 'Vietnamese'), ('uk ukr', 'Ukrainian'), ('bg bul', 'Bulgarian'),
    ('hr hrv', 'Croatian'), ('sr srp', 'Serbian'), ('sk slo slk', 'Slovak'), ('sl slv', 'Slovenian'),
    ('et est', 'Estonian'), ('lv lav', 'Latvian'), ('lt lit', 'Lithuanian'), ('fa per fas', 'Persian'),
    ('bn ben', 'Bengali'), ('ta tam', 'Tamil'), ('te tel', 'Telugu'), ('ur urd', 'Urdu'),
    ('ca cat', 'Catalan'), ('eu baq eus', 'Basque'), ('gl glg', 'Galician'), ('is ice isl', 'Icelandic'),
    ('tl tgl fil', 'Filipino'), ('sq alb sqi', 'Albanian'), ('mk mac mkd', 'Macedonian'),
    ('bs bos', 'Bosnian'), ('ka geo kat', 'Georgian'), ('hy arm hye', 'Armenian'),
  ];
}
