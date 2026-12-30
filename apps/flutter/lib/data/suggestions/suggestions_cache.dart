/// The Suggestions caches (docs/suggestions.md, "Data, backup, sync"): Recommended 7 days by resolved ids, From
/// <source> 1 day by source and url, empty answers 1 day. Device-local, outside backups; kept as one JSON text in the
/// settings store so it survives a relaunch. Expired entries are dropped on each save.
library;

import 'dart:convert';

import '../../domain/suggestions/suggestions.dart';

class SuggestionsCache {
  SuggestionsCache._(this._entries);

  /// The cache saved as [encoded] (empty or unreadable: nothing cached).
  factory SuggestionsCache.decode(String? encoded) {
    final entries = <String, ({int at, int ttl, Object? value})>{};
    if (encoded != null && encoded.isNotEmpty) {
      try {
        final root = jsonDecode(encoded);
        if (root is Map) {
          for (final MapEntry(:key, :value) in root.entries) {
            if (key is String && value is Map && value['at'] is int && value['ttl'] is int) {
              entries[key] = (at: value['at'] as int, ttl: value['ttl'] as int, value: value['value']);
            }
          }
        }
      } on FormatException {
        // A damaged save: start again.
      }
    }
    return SuggestionsCache._(entries);
  }

  final Map<String, ({int at, int ttl, Object? value})> _entries;

  static int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

  /// The saved value while it is fresh.
  Object? read(String key, {DateTime? now}) {
    final entry = _entries[key];
    if (entry == null) return null;
    return suggestionsCacheFresh(entry.at, _seconds(now ?? DateTime.now()), entry.ttl) ? entry.value : null;
  }

  /// Saves [value] for [ttl] seconds and returns the text to persist, without expired entries.
  String write(String key, Object? value, int ttl, {DateTime? now}) {
    final at = _seconds(now ?? DateTime.now());
    _entries.removeWhere((_, e) => !suggestionsCacheFresh(e.at, at, e.ttl));
    _entries[key] = (at: at, ttl: ttl, value: value);
    return encode();
  }

  String encode() => jsonEncode({
    for (final MapEntry(:key, :value) in _entries.entries) key: {'at': value.at, 'ttl': value.ttl, 'value': value.value},
  });
}
