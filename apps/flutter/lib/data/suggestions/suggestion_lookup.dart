/// Finding a recommended title in the user's sources: the sheet's Open in <source> and Search all sources.
library;

import 'dart:async';

import '../../domain/manga.dart';
import '../../domain/suggestions/suggestions.dart';
import '../../sources/manga_source.dart';

/// A title found in a source.
class SourceHit {
  const SourceHit(this.sourceId, this.manga);
  final int sourceId;
  final SourceManga manga;
}

/// The best entry of [source]'s first search page for [title]: the one named as the title (or close enough, by the
/// same similarity AniList matches use), else null.
Future<SourceHit?> findInSource(MangaSource source, String title) async {
  final page = await source.search(title, 1);
  SourceManga? best;
  var bestScore = 0.0;
  for (final manga in page.mangas) {
    final score = suggestionSimilarity(normaliseSuggestionTitle(title), normaliseSuggestionTitle(manga.title));
    if (score > bestScore) {
      best = manga;
      bestScore = score;
    }
  }
  if (best == null || bestScore < suggestionsAniListThreshold) return null;
  return SourceHit(source.id, best);
}

/// Smart search: [title] in every source, a few at a time. One confident match opens directly; none or several
/// return null and the caller shows the global search results.
Future<SourceHit?> smartSearch(
  List<MangaSource> sources,
  String title, {
  int concurrency = 6,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final hits = <SourceHit>[];
  var next = 0;
  Future<void> worker() async {
    while (next < sources.length) {
      final source = sources[next++];
      try {
        if (await findInSource(source, title).timeout(timeout) case final hit?) hits.add(hit);
      } catch (_) {
        // A source that fails or is slow is left out.
      }
    }
  }

  await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
  return hits.length == 1 ? hits.single : null;
}
