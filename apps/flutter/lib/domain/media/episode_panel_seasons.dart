/// The player's Episodes panel seasons and a series page's season row (ports of
/// `MediaCore/EpisodePanelSeasons.swift` and `MediaCore/ShowSeasons.swift`).
library;

import 'media_text.dart';
import '../../l10n/l10n.dart';

class PanelSeason {
  const PanelSeason({required this.number, required this.label, required this.count});

  final int number;
  final String label;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is PanelSeason && other.number == number && other.label == label && other.count == count;

  @override
  int get hashCode => Object.hash(number, label, count);

  @override
  String toString() => 'PanelSeason($number, $label, $count)';
}

/// One season at a time, picked with chips (a few seasons) or a menu (many), opening on the playing episode's
/// season. Specials (season 0) come last; episodes without a season (absolute numbering) make no selector. Seasons
/// are numbers: 1, 2, 3… regular, 0 Specials, `noSeason` (-1) none.
abstract final class EpisodePanelSeasons {
  /// Seasons shown as chips up to this many; a menu beyond.
  static const chipLimit = 6;

  /// Episodes without a season next to ones with one (listed last as "Other").
  static const noSeason = -1;

  /// "Season 2", "Specials", "Other".
  static String label(int number) {
    if (number == 0) return currentL10n().coreSeasonSpecials;
    if (number < 0) return currentL10n().coreSeasonOther;
    return currentL10n().coreSeason(number);
  }

  /// The seasons to pick from (one entry per episode in, in any order), in order: 1, 2, 3…, Specials, Other.
  /// Empty when there is only one group.
  static List<PanelSeason> seasons(List<int> episodeSeasons) {
    final distinct = episodeSeasons.where((s) => s >= 0).toSet();
    final regular = [
      ...(distinct.where((s) => s > 0).toList()..sort()),
      if (distinct.contains(0)) 0,
    ];
    final loose = episodeSeasons.any((s) => s < 0);
    final all = loose && regular.isNotEmpty ? [...regular, noSeason] : regular;
    if (all.length <= 1) return const [];
    final counts = <int, int>{};
    for (final s in episodeSeasons) {
      final k = s < noSeason ? noSeason : s;
      counts[k] = (counts[k] ?? 0) + 1;
    }
    return [for (final n in all) PanelSeason(number: n, label: label(n), count: counts[n] ?? 0)];
  }

  /// More seasons than chips fit: a menu instead.
  static bool usesMenu(List<PanelSeason> seasons) => seasons.length > chipLimit;

  /// The season the panel opens on: the playing episode's, else the first. Null without a selector.
  static int? openingSeason({int? playing, required List<PanelSeason> seasons}) {
    if (seasons.isEmpty) return null;
    if (playing != null) {
      final season = playing < 0 ? noSeason : playing;
      if (seasons.any((s) => s.number == season)) return season;
    }
    return seasons.first.number;
  }

  /// The season to show: the one picked, while it still exists, else the opening one.
  static int? shownSeason({int? picked, int? playing, required List<PanelSeason> seasons}) {
    if (picked != null && seasons.any((s) => s.number == picked)) return picked;
    return openingSeason(playing: playing, seasons: seasons);
  }

  /// That season's episodes in order (all of them, in season order, when `season` is null).
  static List<E> episodes<E>(
    List<E> list, {
    required int? season,
    required int Function(E) seasonOf,
    required double Function(E) numberOf,
  }) {
    final picked = season == null
        ? list
        : list.where((e) => season == noSeason ? seasonOf(e) < 0 : seasonOf(e) == season).toList();
    int rank(int s) => s < 0 ? 1000000 : (s == 0 ? 100000 : s);
    return stableSorted(picked, (a, b) {
      final l = rank(seasonOf(a));
      final r = rank(seasonOf(b));
      if (l != r) return l.compareTo(r);
      return numberOf(a).compareTo(numberOf(b));
    });
  }

  /// A partly watched episode's progress (0–1); null when unstarted, finished or without a runtime.
  static double? progress({required bool seen, required int positionMs, required int durationMs}) {
    if (seen || positionMs <= 0 || durationMs <= 0) return null;
    final p = positionMs / durationMs;
    return p > 1 ? 1 : p;
  }
}

/// A series page's seasons (Nuvio's season row): the regular seasons in order with Specials (season 0) last.
abstract final class ShowSeasons {
  /// The distinct seasons of `numbers`, ascending, season 0 last; empty when there is only one.
  static List<double> ordered(Iterable<double> numbers) {
    final all = numbers.where((n) => n >= 0).toSet();
    if (all.length <= 1) return const [];
    return [...(all.where((n) => n > 0).toList()..sort()), if (all.contains(0)) 0];
  }

  /// How many of `numbers` (one per episode) are in each season.
  static Map<double, int> episodeCounts(Iterable<double> numbers) {
    final counts = <double, int>{};
    for (final n in numbers) {
      counts[n] = (counts[n] ?? 0) + 1;
    }
    return counts;
  }
}
