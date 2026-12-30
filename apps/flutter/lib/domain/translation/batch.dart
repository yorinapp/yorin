// Request batching and the cache key. Contract: contracts/fixtures/translation/README.md, "Batches" and "Cache key".
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'segments.dart';

class TranslationBatchOptions {
  const TranslationBatchOptions({
    required this.maxChars,
    required this.maxSegments,
    required this.contextLines,
    required this.separatorCost,
  });

  final int maxChars;
  final int maxSegments;
  final int contextLines;
  final int separatorCost;

  /// Google free: about 4,500 characters a request, joined with `\n|||\n`.
  static const online = TranslationBatchOptions(maxChars: 4500, maxSegments: 100, contextLines: 0, separatorCost: 5);

  /// LLM providers: 40 segments or 6,000 characters, with the 3 lines before as context.
  static const llm = TranslationBatchOptions(maxChars: 6000, maxSegments: 40, contextLines: 3, separatorCost: 0);
  static const deepl = TranslationBatchOptions(maxChars: 4500, maxSegments: 50, contextLines: 0, separatorCost: 0);

  static TranslationBatchOptions? preset(String name) => switch (name) {
    'online' => online,
    'llm' => llm,
    'deepl' => deepl,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is TranslationBatchOptions &&
      other.maxChars == maxChars &&
      other.maxSegments == maxSegments &&
      other.contextLines == contextLines &&
      other.separatorCost == separatorCost;

  @override
  int get hashCode => Object.hash(maxChars, maxSegments, contextLines, separatorCost);
}

class TranslationSegmentText {
  const TranslationSegmentText(this.id, this.text);
  final int id;
  final String text;
}

class TranslationBatch {
  const TranslationBatch(this.ids, this.chars, this.contextIds);
  final List<int> ids;
  final int chars;
  final List<int> contextIds;

  @override
  String toString() => 'TranslationBatch($ids, $chars, $contextIds)';
}

List<TranslationBatch> batchSegments(List<TranslationSegmentText> segments, TranslationBatchOptions o) {
  final items = segments.where((s) => translationTrim(s.text).isNotEmpty).toList();
  final groups = <(List<int>, int)>[];
  var cur = <int>[];
  var chars = 0;
  for (final s in items) {
    final n = codePointLength(s.text);
    var add = n + (cur.isEmpty ? 0 : o.separatorCost);
    if (cur.isNotEmpty && (chars + add > o.maxChars || cur.length + 1 > o.maxSegments)) {
      groups.add((cur, chars));
      cur = [];
      chars = 0;
      add = n;
    }
    cur.add(s.id);
    chars += add;
  }
  if (cur.isNotEmpty) groups.add((cur, chars));
  var pos = 0;
  return [
    for (final (ids, c) in groups)
      () {
        final from = pos - o.contextLines < 0 ? 0 : pos - o.contextLines;
        final context = o.contextLines > 0 ? items.sublist(from, pos).map((s) => s.id).toList() : <int>[];
        pos += ids.length;
        return TranslationBatch(ids, c, context);
      }(),
  ];
}

/// One text per segment: its translation, or its own text.
List<String> assembleTranslations(List<TranslationSegmentText> segments, Map<int, String> translated) =>
    segments.map((s) => translated[s.id] ?? s.text).toList();

/// Hex SHA-256 of the trimmed text, languages, engine and model joined with U+001F.
String translationCacheKey(String text, String source, String target, String engine, String model) {
  final joined = [translationTrim(normalizeNewlines(text)), source, target, engine, model].join('\u001F');
  return sha256.convert(utf8.encode(joined)).toString();
}
