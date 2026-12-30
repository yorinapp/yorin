/// Which season each episode of an anime source's flat list belongs to, so the title opens in the same seasons layout
/// as a Movies & TV show (port of `MediaCore/EpisodeSeasonInference.swift`, contract fixture `episode-seasons`). A
/// source that gives season numbers is trusted; otherwise "S2E5" / "Season 2" in the names, then a restart in the
/// numbering (12, 11 ... 1, 12, 11 ... 1). Nothing found, or a single season, gives [unset] for every episode.
library;

class SeasonEntry {
  const SeasonEntry({this.title, required this.number, this.season});

  final String? title;
  final double number;

  /// The season the source itself gave, if any.
  final double? season;
}

abstract final class EpisodeSeasonInference {
  /// The stored value of "no season" (`media_episode.season_number`).
  static const double unset = -1;

  /// One season number per entry, in the same order ([unset] when the list is one season).
  static List<double> seasons(List<SeasonEntry> entries) {
    final none = List<double>.filled(entries.length, unset);
    if (entries.length <= 1) return none;
    final found = _fromSource(entries) ?? _fromNames(entries) ?? _fromRestarts(entries);
    if (found == null || found.toSet().length <= 1) return none;
    return found;
  }

  static List<double>? _fromSource(List<SeasonEntry> entries) {
    if (!entries.any((e) => (e.season ?? -1) >= 0)) return null;
    return [for (final e in entries) (e.season ?? -1) >= 0 ? e.season! : 1];
  }

  static final _patterns = [
    RegExp(r'\bS(\d{1,2})\s*[ .·:-]?\s*E(?:P)?\s*\d', caseSensitive: false),
    RegExp(r'\bseason\s*(\d{1,2})\b', caseSensitive: false),
    RegExp(r'\b(\d{1,2})x\d{1,3}\b'),
  ];

  /// The season one episode name states ("S2E5", "Season 2", "2x05"); null when it states none.
  static double? seasonNamed(String title) {
    for (final pattern in _patterns) {
      final match = pattern.firstMatch(title);
      final value = match == null ? null : double.tryParse(match.group(1)!);
      if (value != null) return value;
    }
    return null;
  }

  /// Every episode must say its season, or follow one that does (the list's first or last must).
  static List<double>? _fromNames(List<SeasonEntry> entries) {
    final named = [for (final e in entries) e.title == null ? null : seasonNamed(e.title!)];
    if (named.first == null && named.last == null) return null;
    if (named.whereType<double>().length * 2 < entries.length) return null;
    double? previous;
    final result = <double>[];
    for (final value in named) {
      previous = value ?? previous;
      result.add(previous ?? -1);
    }
    // Names that start late: the leading ones belong to the first season named.
    final first = named.whereType<double>().firstOrNull ?? 1;
    return [for (final r in result) r < 0 ? first : r];
  }

  /// A numbering that starts over. Lists run oldest or newest first; each run needs three episodes, and a list that has
  /// Sub and Dub copies of the same episodes is not seasons.
  static List<double>? _fromRestarts(List<SeasonEntry> entries) {
    final numbers = [for (final e in entries) e.number];
    final titles = entries.map((e) => e.title).whereType<String>().join(' ').toLowerCase();
    if (titles.contains('dub') || titles.contains('(sub')) return null;
    var up = 0;
    var down = 0;
    for (var i = 1; i < numbers.length; i++) {
      if (numbers[i] > numbers[i - 1]) {
        up++;
      } else if (numbers[i] < numbers[i - 1]) {
        down++;
      }
    }
    final ascending = up >= down;
    final runs = <List<int>>[
      [0],
    ];
    for (var i = 1; i < numbers.length; i++) {
      final restart = ascending ? numbers[i] <= numbers[i - 1] : numbers[i] >= numbers[i - 1];
      if (restart) {
        runs.add([i]);
      } else {
        runs.last.add(i);
      }
    }
    if (runs.length <= 1 || !runs.every((r) => r.length >= 3)) return null;
    final result = List<double>.filled(entries.length, unset);
    for (var position = 0; position < runs.length; position++) {
      final season = (ascending ? position + 1 : runs.length - position).toDouble();
      for (final i in runs[position]) {
        result[i] = season;
      }
    }
    return result;
  }
}
