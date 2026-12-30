/// How alike two series titles are, 0–100 (port of `MediaCore/TitleSimilarity.swift`, kept identical to the
/// Android and desktop matchers so every app picks the same entries).
///
/// Normalising: NFKD with accent marks dropped, lowercase, "&" → "and", "×" → "x", apostrophes dropped, split on
/// anything that isn't a letter or digit. A leading "the"/"a"/"an" and every "the" go; ordinals and roman numerals
/// II–IX (not V) become digits; when the title has a number, "season"/"part"/"vol"/"volume" go; and romanised long
/// vowels are folded ("ou"/"oo" → "o", "uu" → "u", the particle "wo" → "o").
///
/// Scoring: 100 when the words are the same in any order, or the same with spaces removed; otherwise the mean of
/// the token-set and token-sort ratios (ratio = 2·LCS / (|a| + |b|)), rounded. Different numbers cap it: at 60 when
/// both titles have numbers, at 80 when only one does. A hit through an alternative title counts 95 % unless exact.
library;

import 'package:collection/collection.dart';

import 'media_text.dart';

abstract final class TitleSimilarity {
  /// A best match at or above this is a "strong" match, confirmable in bulk.
  static const strongThreshold = 90;

  /// The cap when both titles have numbers and they differ ("Season 2" vs "Season 3").
  static const bothNumbersCap = 60;

  /// The cap when only one title has a number (a sequel vs the first series).
  static const oneNumberCap = 80;

  /// What a fuzzy hit through an alternative title is worth.
  static const alternativeWeight = 0.95;

  // MARK: Scoring

  /// Our title against its title, or any of our alternative titles against any of its titles (95 % unless exact).
  static int scoreWithAlternatives({
    required String title,
    List<String> alternatives = const [],
    required String remoteTitle,
    List<String> remoteAlternatives = const [],
  }) {
    var best = score(title, remoteTitle);
    if (best >= 100) return best;
    final pairs = <(String, String)>[
      for (final a in alternatives) (a, remoteTitle),
      for (final mine in [title, ...alternatives])
        for (final theirs in remoteAlternatives) (mine, theirs),
    ];
    for (final (mine, theirs) in pairs) {
      final pair = score(mine, theirs);
      final weighted = pair == 100 ? 100 : (pair * alternativeWeight).round();
      if (weighted > best) best = weighted;
      if (best == 100) break;
    }
    return best;
  }

  /// The similarity of two titles, 0–100.
  static int score(String first, String second) {
    final left = tokens(first);
    final right = tokens(second);
    if (left.isEmpty || right.isEmpty) return 0;
    if (const ListEquality<String>().equals([...left]..sort(), [...right]..sort()) || left.join() == right.join()) {
      return 100;
    }
    final mean = (tokenSetRatio(left.toSet(), right.toSet()) + tokenSortRatio(left, right)) / 2;
    var result = mean.round();
    final leftNumbers = _numbers(left);
    final rightNumbers = _numbers(right);
    if (!const SetEquality<String>().equals(leftNumbers, rightNumbers)) {
      final cap = leftNumbers.isNotEmpty && rightNumbers.isNotEmpty ? bothNumbersCap : oneNumberCap;
      if (result > cap) result = cap;
    }
    return result;
  }

  /// rapidfuzz's `token_set_ratio` on token sets, 0–100 unrounded.
  static double tokenSetRatio(Set<String> left, Set<String> right) {
    final common = (left.intersection(right).toList()..sort()).join(' ');
    final onlyLeft = (left.difference(right).toList()..sort()).join(' ');
    final onlyRight = (right.difference(left).toList()..sort()).join(' ');
    final combinedLeft = [common, onlyLeft].where((s) => s.isNotEmpty).join(' ');
    final combinedRight = [common, onlyRight].where((s) => s.isNotEmpty).join(' ');
    var best = ratio(combinedLeft, combinedRight);
    if (common.isNotEmpty) {
      for (final r in [ratio(common, combinedLeft), ratio(common, combinedRight)]) {
        if (r > best) best = r;
      }
    }
    return best;
  }

  /// rapidfuzz's `token_sort_ratio`, 0–100 unrounded.
  static double tokenSortRatio(List<String> left, List<String> right) =>
      ratio(([...left]..sort()).join(' '), ([...right]..sort()).join(' '));

  /// The indel similarity, 2·LCS / (|a| + |b|), 0–100 unrounded (rapidfuzz's `ratio`).
  static double ratio(String first, String second) {
    final left = first.runes.toList();
    final right = second.runes.toList();
    final total = left.length + right.length;
    if (total == 0) return 100;
    if (left.isEmpty || right.isEmpty) return 0;
    var previous = List<int>.filled(right.length + 1, 0);
    var current = List<int>.filled(right.length + 1, 0);
    for (final l in left) {
      for (var i = 0; i < right.length; i++) {
        current[i + 1] = l == right[i]
            ? previous[i] + 1
            : (previous[i + 1] > current[i] ? previous[i + 1] : current[i]);
      }
      final swap = previous;
      previous = current;
      current = swap;
    }
    return 2 * previous[right.length] / total * 100;
  }

  // MARK: Normalising

  static const _romanNumerals = {'ii': '2', 'iii': '3', 'iv': '4', 'vi': '6', 'vii': '7', 'viii': '8', 'ix': '9'};
  static const _volumeWords = {'season', 'part', 'vol', 'volume'};

  /// The title's normalised words, in order.
  static List<String> tokens(String title) {
    final folded = foldMarks(title)
        .toLowerCase()
        .replaceAll('&', ' and ')
        .replaceAll('×', 'x')
        .replaceAll("'", '')
        .replaceAll('’', '');
    var words = splitKeeping(folded, isAlphanumericChar);
    if (words.isNotEmpty && const ['the', 'a', 'an'].contains(words.first)) {
      words = words.sublist(1);
    }
    words = words.where((w) => w != 'the').map(_numbered).toList();
    if (words.any(_isNumber)) {
      words = words.where((w) => !_volumeWords.contains(w)).toList();
    }
    return words.map(_romanised).toList();
  }

  static String _numbered(String word) {
    final digits = _romanNumerals[word];
    if (digits != null) return digits;
    if (word.length > 2) {
      final suffix = word.substring(word.length - 2);
      final number = word.substring(0, word.length - 2);
      if (const ['st', 'nd', 'rd', 'th'].contains(suffix) && codePoints(number).every(isNumberChar)) {
        return number;
      }
    }
    return word;
  }

  static String _romanised(String word) {
    if (word == 'wo') return 'o';
    var folded = word;
    for (final (long, short) in const [('ou', 'o'), ('oo', 'o'), ('uu', 'u')]) {
      folded = folded.replaceAll(long, short);
    }
    return folded;
  }

  static bool _isNumber(String word) => word.isNotEmpty && codePoints(word).every(isNumberChar);

  static Set<String> _numbers(List<String> tokens) => tokens.where(_isNumber).toSet();

  // MARK: Queries

  /// The title without its subtitle (after ":" or " - ") and a trailing "(…)", for searching only.
  static String searchableMainTitle(String title) {
    var main = title;
    if (main.endsWith(')')) {
      final open = main.lastIndexOf('(');
      if (open > 0) main = main.substring(0, open);
    }
    for (final separator in const [':', ' - ']) {
      final index = main.indexOf(separator);
      if (index > 0) main = main.substring(0, index);
    }
    return trimSpaces(main);
  }

  /// Alternative titles a source lists in the description: lines like "Alternative Titles:", "Associated Names:",
  /// "Alt Name:" or "aka:", with the names after the label (split on ",", ";", "/" or "|") or on the following lines
  /// until a blank line or another label.
  static List<String> alternativeTitles(String? description) {
    if (description == null) return const [];
    const labels = ['alternative titles', 'alternative title', 'associated names', 'alt names', 'alt name', 'aka'];
    final result = <String>[];
    var collecting = false;
    for (final rawLine in description.split(RegExp(r'\r\n|[\n\r  \u0085\u000B\u000C]'))) {
      final line = trimSpaces(rawLine);
      final lowered = line.toLowerCase();
      final label = labels.firstWhereOrNull((l) => lowered.startsWith('$l:'));
      if (label != null) {
        final rest = line.substring(label.length + 1);
        final names = rest.split(RegExp('[,;/|]')).map(trimSpaces).where((n) => n.isNotEmpty).toList();
        result.addAll(names);
        collecting = names.isEmpty;
      } else if (collecting) {
        if (line.isEmpty || line.endsWith(':') || line.contains(': ')) {
          collecting = false;
        } else {
          result.add(line);
        }
      }
    }
    return result;
  }
}
