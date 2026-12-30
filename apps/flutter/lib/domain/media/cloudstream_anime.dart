/// CloudStream extensions in Anime and in Movies & TV (ports of `MediaCore/CloudStreamModes.swift`,
/// `CloudStreamAnimeMatch.swift`, `CloudStreamChoice`; contract fixture `cloudstream-anime`).
library;

import 'anime_match.dart' show AnimeMatch;
import 'title_similarity.dart';

/// Which Browse modes a CloudStream extension belongs to, from its `tvTypes`. One rule for Browse, Customize Browse,
/// the Sources page and search.
abstract final class CloudStreamModes {
  /// Anime, AnimeMovie and OVA are anime types.
  static bool isAnimeType(String type) {
    final lowered = type.toLowerCase();
    return lowered.contains('anime') || lowered == 'ova';
  }

  /// All types anime: Anime only. Some anime, some not: both. Without anime types, or with unknown types (null or
  /// empty): Movies & TV only.
  static CloudStreamServes serves(List<String>? extensionTypes) {
    final types = extensionTypes;
    if (types == null || types.isEmpty) return const CloudStreamServes(anime: false, moviesTV: true);
    final anime = types.any(isAnimeType);
    final other = types.any((t) => !isAnimeType(t));
    return CloudStreamServes(anime: anime, moviesTV: other || !anime);
  }

  /// Whether a Stremio-compatible add-on shows in the Anime list ([anime]) or the Movies & TV list. Anime takes only
  /// the add-ons that answer anime ids ([servesAnime]), Movies & TV takes every one; a CloudStream extension whose
  /// [types] are known goes by them instead: anime types list it under Anime, anything else under Movies & TV, mixed
  /// in both (iOS `SourcesLogic.addonTabs(servesAnime:cloudStream:)`).
  static bool addonListed({required bool anime, required bool servesAnime, List<String>? types}) {
    if (types != null && types.isNotEmpty) {
      final serves = CloudStreamModes.serves(types);
      return anime ? serves.anime : serves.moviesTV;
    }
    return anime ? servesAnime : true;
  }
}

class CloudStreamServes {
  const CloudStreamServes({required this.anime, required this.moviesTV});

  final bool anime;
  final bool moviesTV;

  @override
  bool operator ==(Object other) => other is CloudStreamServes && other.anime == anime && other.moviesTV == moviesTV;

  @override
  int get hashCode => Object.hash(anime, moviesTV);
}

class CloudStreamCandidate {
  const CloudStreamCandidate({required this.id, required this.type, required this.name, this.year});

  final String id;
  final String type;
  final String name;
  final int? year;
}

/// "Watching from" a CloudStream extension: which of the extension's search results is the anime being watched. The
/// match is strict: the title must score [AnimeMatch.accept] against one of the anime's titles, and a year known on
/// both sides must be within a year.
abstract final class CloudStreamAnimeMatch {
  static int score(CloudStreamCandidate candidate, List<String> titles) {
    var best = 0;
    for (final t in titles) {
      final s = TitleSimilarity.score(t, candidate.name);
      if (s > best) best = s;
    }
    return best;
  }

  /// The best candidate at or above [AnimeMatch.accept]; the first wins a tie (the extension's own order).
  static CloudStreamCandidate? best({
    required List<String> titles,
    int? year,
    required List<CloudStreamCandidate> candidates,
  }) {
    CloudStreamCandidate? best;
    var bestScore = 0;
    for (final candidate in candidates) {
      final theirs = candidate.year;
      if (year != null && theirs != null && (year - theirs).abs() > 1) continue;
      final s = score(candidate, titles);
      if (s >= AnimeMatch.accept && s > bestScore) {
        best = candidate;
        bestScore = s;
      }
    }
    return best;
  }
}

/// The CloudStream extension an anime was switched to ("Watching from") is asked for the episode's streams first,
/// even when its manifest's id prefixes or types would not claim the entry's id.
abstract final class CloudStreamChoice {
  /// [ids] with [chosen] first; added when the usual selection left it out. Without a choice, [ids] as they are.
  static List<T> ordered<T>(List<T> ids, {T? chosen}) {
    if (chosen == null) return ids;
    return [chosen, ...ids.where((i) => i != chosen)];
  }
}
