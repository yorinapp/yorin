import 'dart:math' as math;

import '../../domain/novels/text_fold.dart';

/// Typo-tolerant library search, iOS `FuzzySearch` (FuzzySearch.swift). Text is compared folded (case, accents and
/// width ignored) with punctuation as spaces, so "Kimetsu no Yaiba!" matches "kimetsu yaiba" and "Pokémon" matches
/// "pokemon". Every query word has to match some field, by whole word, word start, anywhere, or within a typo or two
/// for longer words; the score ranks the matches. A word starting with "-" excludes series containing it.
abstract final class FuzzySearch {
  /// Fields weighted at least this count as titles.
  static const titleWeight = 0.9;

  static final _letterOrNumber = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// Lower case, no accents or width variants, punctuation to spaces (apostrophes vanish, so "Don't" is "dont"),
  /// single spaces.
  static String normalize(String text) {
    final folded = foldText(compatFold(text));
    final result = StringBuffer();
    var lastWasSpace = true;
    for (final rune in folded.runes) {
      final c = String.fromCharCode(rune);
      if (c == "'" || c == '’' || c == '`') continue;
      if (_letterOrNumber.hasMatch(c)) {
        result.write(c);
        lastWasSpace = false;
      } else if (!lastWasSpace) {
        result.write(' ');
        lastWasSpace = true;
      }
    }
    final out = result.toString();
    return out.endsWith(' ') ? out.substring(0, out.length - 1) : out;
  }

  static List<String> words(String text) => [for (final w in normalize(text).split(' ')) if (w.isNotEmpty) w];

  /// How well [fields] match [query], higher is better; null when they don't.
  static double? score(FuzzyQuery query, List<FuzzyField> fields) {
    final prepared = <_PreparedField>[
      for (final field in fields)
        if (normalize(field.text) case final text when text.isNotEmpty) _PreparedField(field, text),
    ];
    for (final excluded in query.excluded) {
      if (prepared.any((p) => p.text.contains(excluded))) return null;
    }
    if (query.words.isEmpty) return query.excluded.isEmpty ? null : 0;
    var total = 0.0;
    for (final word in query.words) {
      var best = 0.0;
      for (final p in prepared) {
        best = math.max(best, p.score(word) * p.field.weight);
      }
      if (best <= 0) return null;
      total += best;
    }
    var score = total / query.words.length;
    // The query as typed, as the start of a title or anywhere in one, ranks first.
    final titles = prepared.where((p) => p.field.weight >= titleWeight);
    if (titles.any((p) => p.text.startsWith(query.phrase))) {
      score += 0.5;
    } else if (titles.any((p) => p.text.contains(query.phrase))) {
      score += 0.25;
    }
    return score;
  }

  /// Edits allowed for a word of this length: none up to 3 letters, one up to 5, then two.
  static int allowedTypos(int length) => length < 4 ? 0 : (length < 6 ? 1 : 2);

  /// A near miss of [query] against [word], or against its start for words still being typed ("berserl" for
  /// "berserk"); 0 when too far off.
  static double typoScore(String query, String word) {
    final q = query.runes.toList();
    final w = word.runes.toList();
    final allowed = allowedTypos(q.length);
    if (allowed <= 0) return 0;
    final whole = _distance(q, w, allowed);
    if (whole <= allowed) return 0.65 - 0.1 * (whole - 1);
    if (w.length > q.length) {
      final start = _distance(q, w.sublist(0, q.length), allowed);
      if (start <= allowed) return 0.55 - 0.1 * (start - 1);
    }
    return 0;
  }

  /// Optimal string alignment distance (Levenshtein plus swapped neighbours), giving up past [limit] (returning
  /// `limit + 1`).
  static int distance(String lhs, String rhs, {int? limit}) => _distance(lhs.runes.toList(), rhs.runes.toList(), limit);

  static int _distance(List<int> left, List<int> right, int? limit) {
    if (limit != null && (left.length - right.length).abs() > limit) return limit + 1;
    if (left.isEmpty || right.isEmpty) return math.max(left.length, right.length);
    var previous2 = List<int>.filled(right.length + 1, 0);
    var previous = List<int>.generate(right.length + 1, (i) => i);
    var current = List<int>.filled(right.length + 1, 0);
    for (var row = 1; row <= left.length; row++) {
      current[0] = row;
      var rowBest = current[0];
      for (var column = 1; column <= right.length; column++) {
        final cost = left[row - 1] == right[column - 1] ? 0 : 1;
        var value = math.min(math.min(previous[column] + 1, current[column - 1] + 1), previous[column - 1] + cost);
        if (row > 1 && column > 1 && left[row - 1] == right[column - 2] && left[row - 2] == right[column - 1]) {
          value = math.min(value, previous2[column - 2] + 1);
        }
        current[column] = value;
        rowBest = math.min(rowBest, value);
      }
      if (limit != null && rowBest > limit) return limit + 1;
      final spare = previous2;
      previous2 = previous;
      previous = current;
      current = spare;
    }
    return previous[right.length];
  }
}

/// Something a series is known by, and how much a match in it counts.
class FuzzyField {
  const FuzzyField(this.text, this.weight, {this.allowsTypos = true});

  final String text;
  final double weight;

  /// Whether near misses count (not for genres, where "drama" would find "dream").
  final bool allowsTypos;
}

/// A query split once, to score many series against.
class FuzzyQuery {
  factory FuzzyQuery(String raw) {
    final words = <String>[];
    final excluded = <String>[];
    for (final term in raw.split(RegExp(r'\s+'))) {
      if (term.isEmpty) continue;
      if (term.startsWith('-') && term.runes.length > 1) {
        final normalized = FuzzySearch.normalize(term.substring(1));
        if (normalized.isNotEmpty) excluded.add(normalized);
      } else {
        words.addAll(FuzzySearch.words(term));
      }
    }
    return FuzzyQuery._(words, excluded);
  }

  FuzzyQuery._(this.words, this.excluded) : phrase = words.join(' ');

  final List<String> words;
  final List<String> excluded;

  /// The words joined, for whole-phrase bonuses.
  final String phrase;

  bool get isEmpty => words.isEmpty && excluded.isEmpty;
}

class _PreparedField {
  _PreparedField(this.field, this.text)
      : words = text.split(' '),
        joined = text.replaceAll(' ', '');

  final FuzzyField field;
  final String text;
  final List<String> words;
  final String joined;

  /// 1 for a whole word, then word start, anywhere, and near misses.
  double score(String query) {
    if (words.contains(query)) return 1;
    if (words.any((w) => w.startsWith(query))) return 0.9;
    if (text.contains(query) || joined.contains(query)) return 0.75;
    if (!field.allowsTypos) return 0;
    var best = 0.0;
    for (final w in words) {
      best = math.max(best, FuzzySearch.typoScore(query, w));
    }
    return best;
  }
}
