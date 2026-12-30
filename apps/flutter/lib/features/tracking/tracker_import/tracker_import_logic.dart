/// Settings › Library › "Import from trackers": the pure parts (iOS `MediaCore/TrackerImport.swift`): status mapping,
/// title matching, dedupe and progress.
library;

import '../../../domain/media/title_similarity.dart';
import '../../media_tracking/tracker_models.dart' show AnimeStatus;

/// What an imported entry becomes.
enum TrackerImportKind {
  manga('Manga'),
  anime('Anime'),
  movie('Movies'),
  show('TV shows');

  const TrackerImportKind(this.title);
  final String title;
}

/// A tracker list, across trackers. Repeating is folded into current.
enum TrackerImportStatus {
  current,
  planning,
  completed,
  paused,
  dropped;

  /// AniList's `MediaListStatus` (`CURRENT`, `PLANNING`, `COMPLETED`, `PAUSED`, `DROPPED`, `REPEATING`).
  static TrackerImportStatus? fromAniList(String name) => switch (name.toUpperCase()) {
    'CURRENT' || 'REPEATING' => current,
    'PLANNING' => planning,
    'COMPLETED' => completed,
    'PAUSED' => paused,
    'DROPPED' => dropped,
    _ => null,
  };

  /// MyAnimeList's `list_status.status` (`reading`/`watching`, `plan_to_read`/`plan_to_watch`, …).
  static TrackerImportStatus? fromMyAnimeList(String name) => switch (name.toLowerCase()) {
    'reading' || 'watching' => current,
    'plan_to_read' || 'plan_to_watch' => planning,
    'completed' => completed,
    'on_hold' => paused,
    'dropped' => dropped,
    _ => null,
  };

  /// iOS `TrackerImporter.status(_:)`: an anime, movie or show list status.
  static TrackerImportStatus fromAnime(AnimeStatus status) => switch (status) {
    AnimeStatus.watching || AnimeStatus.rewatching => current,
    AnimeStatus.planToWatch => planning,
    AnimeStatus.completed => completed,
    AnimeStatus.onHold => paused,
    AnimeStatus.dropped => dropped,
  };

  /// The library category an entry of this kind goes into.
  String category(TrackerImportKind kind) => switch ((this, kind)) {
    (current, TrackerImportKind.manga) => 'Reading',
    (current, _) => 'Watching',
    (planning, TrackerImportKind.manga) => 'Plan to read',
    (planning, _) => 'Plan to watch',
    (completed, _) => 'Completed',
    (paused, TrackerImportKind.manga) => 'Paused',
    (paused, _) => 'On hold',
    (dropped, _) => 'Dropped',
  };
}

/// One entry from a tracker list.
class TrackerImportEntry {
  const TrackerImportEntry({
    required this.tracker,
    required this.kind,
    required this.remoteId,
    required this.title,
    this.altTitles = const [],
    required this.status,
    this.progress = 0,
    this.year,
  });

  final int tracker;
  final TrackerImportKind kind;
  final int remoteId;
  final String title;
  final List<String> altTitles;
  final TrackerImportStatus status;

  /// Chapters read or episodes watched.
  final int progress;
  final int? year;

  String get id => '$tracker-${kind.name}-$remoteId';
}

/// A search result from one source, [sourceIndex] being its place in the user's source order.
class TrackerImportCandidate {
  const TrackerImportCandidate({required this.sourceIndex, required this.title, this.altTitles = const [], required this.key});
  final int sourceIndex;
  final String title;
  final List<String> altTitles;
  final String key;
}

abstract final class TrackerImport {
  /// A result has to score at least this to be added without asking.
  static const threshold = TitleSimilarity.strongThreshold;

  /// The entry's score against a title (its English, romaji, native names and synonyms all count).
  static int score(TrackerImportEntry entry, String title, [List<String> altTitles = const []]) =>
      TitleSimilarity.scoreWithAlternatives(
        title: entry.title,
        alternatives: entry.altTitles,
        remoteTitle: title,
        remoteAlternatives: altTitles,
      );

  /// The result to add: from the first source (in order) with a result scoring at least [threshold], that source's
  /// best result. Null when no source has one.
  static TrackerImportCandidate? bestMatch(TrackerImportEntry entry, List<TrackerImportCandidate> candidates) {
    final scored = [
      for (final c in candidates)
        if (score(entry, c.title, c.altTitles) case final s when s >= threshold) (c, s),
    ];
    if (scored.isEmpty) return null;
    final source = scored.map((e) => e.$1.sourceIndex).reduce((a, b) => a < b ? a : b);
    (TrackerImportCandidate, int)? best;
    for (final e in scored) {
      if (e.$1.sourceIndex != source) continue;
      // Stable: the source's own order breaks ties.
      if (best == null || e.$2 > best.$2) best = e;
    }
    return best?.$1;
  }

  /// Whether a library title is the entry (exact words, or a strong score).
  static bool matchesLibraryTitle(TrackerImportEntry entry, String title, [List<String> altTitles = const []]) =>
      score(entry, title, altTitles) >= threshold;

  /// One entry per title and kind, the first tracker's winning (callers list AniList first); entries of statuses not
  /// chosen are dropped. Order is kept.
  static List<TrackerImportEntry> deduplicated(List<TrackerImportEntry> entries, {Set<TrackerImportStatus>? statuses}) {
    final seenIds = <String>{};
    final seenTitles = <String>{};
    return [
      for (final entry in entries)
        if ((statuses == null || statuses.contains(entry.status)) && seenIds.add(entry.id))
          if (TitleSimilarity.tokens(entry.title).join(' ') case final words
              when words.isEmpty || seenTitles.add('${entry.kind.name}|$words'))
            entry,
    ];
  }

  /// Entries per kind and status, for the preview.
  static Map<TrackerImportKind, Map<TrackerImportStatus, int>> counts(List<TrackerImportEntry> entries) {
    final counts = <TrackerImportKind, Map<TrackerImportStatus, int>>{};
    for (final entry in entries) {
      final byStatus = counts.putIfAbsent(entry.kind, () => {});
      byStatus[entry.status] = (byStatus[entry.status] ?? 0) + 1;
    }
    return counts;
  }

  /// The unread chapters to mark read for tracker progress: numbered chapters at or below it. Progress is never
  /// lowered, so nothing is ever marked unread.
  static List<int> chaptersToMarkRead(List<({int id, double number, bool read})> chapters, int progress) {
    if (progress <= 0) return const [];
    return [for (final c in chapters) if (!c.read && c.number > 0 && c.number <= progress) c.id];
  }
}
