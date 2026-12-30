/// Matching an anime source's search results to the title AniList identifies (`docs/anime-match.md`, port of
/// `MediaCore/AnimeMatch.swift`; desktop and Android are the same, checked against `contracts/fixtures/anime-match`).
///
/// The score is the catalog matcher's (`TitleSimilarity` over AniList's titles, then the year, season numbers and
/// format) plus the episode rule: a result with more than one episode beyond AniList's count is another show. The
/// pick walks the two best results scoring at least `verifyFloor`: with MAL ids on both sides they must agree (and
/// then it is verified), without them the score must reach `accept`.
library;

import 'package:collection/collection.dart';

import 'media_text.dart';
import 'title_similarity.dart';
import '../../l10n/l10n.dart';

/// The title as AniList knows it.
class AnimeIdentity {
  const AnimeIdentity({
    required this.anilistId,
    this.malId,
    this.romaji,
    this.english,
    this.native,
    this.synonyms = const [],
    this.year,
    this.format,
    this.episodes,
  });

  final int anilistId;
  final int? malId;
  final String? romaji;
  final String? english;
  final String? native;
  final List<String> synonyms;
  final int? year;

  /// AniList's format (`TV`, `MOVIE`, `OVA` …).
  final String? format;
  final int? episodes;

  /// Romaji, English, native, then synonyms; trimmed, empty ones and case-insensitive repeats dropped.
  List<String> get titles {
    final seen = <String>{};
    return [
      ...[romaji, english, native].whereType<String>(),
      ...synonyms,
    ].map((t) => t.trim()).where((t) => t.isNotEmpty && seen.add(t.toLowerCase())).toList();
  }

  /// What to search a source for: romaji, English, then synonyms, skipping ones with the same words.
  List<String> queries({int max = 3}) {
    final seen = <String>{};
    return [
      ...[romaji, english].whereType<String>(),
      ...synonyms,
    ].where((text) {
      final words = TitleSimilarity.tokens(text);
      return words.isNotEmpty && seen.add(words.join('\u0000'));
    }).take(max).toList();
  }

  @override
  bool operator ==(Object other) =>
      other is AnimeIdentity &&
      other.anilistId == anilistId &&
      other.malId == malId &&
      other.romaji == romaji &&
      other.english == english &&
      other.native == native &&
      const ListEquality<String>().equals(other.synonyms, synonyms) &&
      other.year == year &&
      other.format == format &&
      other.episodes == episodes;

  @override
  int get hashCode =>
      Object.hash(anilistId, malId, romaji, english, native, Object.hashAll(synonyms), year, format, episodes);
}

/// One search result of a source.
class AnimeCandidate {
  const AnimeCandidate({
    required this.url,
    required this.title,
    this.englishTitle,
    this.year,
    this.type,
    this.episodes,
  });

  final String url;
  final String title;
  final String? englishTitle;

  /// `"2023"` or `"2023-10-01"`.
  final String? year;

  /// The source's type text (`TV`, `Movie`).
  final String? type;
  final int? episodes;

  @override
  bool operator ==(Object other) =>
      other is AnimeCandidate &&
      other.url == url &&
      other.title == title &&
      other.englishTitle == englishTitle &&
      other.year == year &&
      other.type == type &&
      other.episodes == episodes;

  @override
  int get hashCode => Object.hash(url, title, englishTitle, year, type, episodes);
}

/// The result the pick settled on.
class AnimeMatchResult {
  const AnimeMatchResult({required this.url, required this.score, required this.verified});

  final String url;
  final int score;

  /// The source's MAL id agreed with AniList's.
  final bool verified;

  /// "Verified by MAL id" or "92% title match".
  String get confidenceLabel => verified ? currentL10n().coreMatchVerified : currentL10n().coreMatchScore(score);

  @override
  bool operator ==(Object other) =>
      other is AnimeMatchResult && other.url == url && other.score == score && other.verified == verified;

  @override
  int get hashCode => Object.hash(url, score, verified);

  @override
  String toString() => 'AnimeMatchResult($url, $score, verified: $verified)';
}

typedef ScoredCandidate = ({AnimeCandidate candidate, int score});

abstract final class AnimeMatch {
  /// A match good enough without a MAL id to confirm it.
  static const accept = 88;

  /// Worth a detail call to compare MAL ids.
  static const verifyFloor = 60;

  /// Results whose MAL id is checked, best first.
  static const verifyCount = 2;

  /// Episodes beyond AniList's count that still count as the same show (a recap or a special).
  static const episodeSlack = 1;
  static const episodePenalty = 15;

  // MARK: Scoring

  static final _seasonPatterns = [
    RegExp(r'\bseason\s*(\d+)\b', caseSensitive: false),
    RegExp(r'\b(\d+)(?:st|nd|rd|th)\s+season\b', caseSensitive: false),
    RegExp(r'\bpart\s*(\d+)\b', caseSensitive: false),
    RegExp(r'\bcour\s*(\d+)\b', caseSensitive: false),
    RegExp(r'\bs(\d+)\b', caseSensitive: false),
  ];
  static const _roman = {'II': 2, 'III': 3, 'IV': 4, 'V': 5, 'VI': 6};

  /// The season or part number a title names ("Season 2", "2nd Season", "Part 2", a trailing "II").
  static int? seasonNumber(String title) {
    for (final pattern in _seasonPatterns) {
      final match = pattern.firstMatch(title);
      if (match != null) return int.tryParse(match.group(1)!);
    }
    final trimmed = trimSpaces(title);
    if (!trimmed.contains(' ')) return null;
    final parts = trimmed.split(' ').where((p) => p.isNotEmpty);
    if (parts.isEmpty) return null;
    return _roman[parts.last];
  }

  /// The catalog score: our titles (main first) against the result's, then year, season numbers and format.
  static int titleScore({required List<String> titles, int? year, String? format, required AnimeCandidate item}) {
    final theirs = [item.title, item.englishTitle].whereType<String>().where((t) => t.isNotEmpty).toList();
    if (titles.isEmpty || theirs.isEmpty) return 0;
    var score = TitleSimilarity.scoreWithAlternatives(
      title: titles.first,
      alternatives: titles.sublist(1),
      remoteTitle: theirs.first,
      remoteAlternatives: theirs.sublist(1),
    );
    final theirYearText = item.year;
    final theirYear = theirYearText == null
        ? null
        : int.tryParse(theirYearText.length > 4 ? theirYearText.substring(0, 4) : theirYearText);
    if (year != null && theirYear != null) {
      switch ((year - theirYear).abs()) {
        case 0:
          score += 4;
        case 1:
          break;
        default:
          score -= 35;
      }
    }
    final ourSeason = titles.map(seasonNumber).firstWhereOrNull((n) => n != null);
    final theirSeason = theirs.map(seasonNumber).firstWhereOrNull((n) => n != null);
    if (ourSeason != null && theirSeason != null && ourSeason != theirSeason) {
      score -= 40;
    } else if ((ourSeason ?? 1) > 1 && theirSeason == null) {
      score -= 15;
    } else if ((theirSeason ?? 1) > 1 && ourSeason == null) {
      score -= 15;
    }
    final type = item.type;
    if (type != null && type.isNotEmpty) {
      final theirMovie = type.toLowerCase().contains('movie');
      if (theirMovie != (format == 'MOVIE')) score -= 10;
    }
    return score.clamp(0, 100);
  }

  /// 0–100: how well `item` is the title AniList identified.
  static int score(AnimeIdentity identity, AnimeCandidate item) {
    var score = titleScore(titles: identity.titles, year: identity.year, format: identity.format, item: item);
    final ours = identity.episodes;
    final theirs = item.episodes;
    if (ours != null && ours > 0 && theirs != null && theirs > 0 && theirs > ours + episodeSlack) {
      score -= episodePenalty;
    }
    return score.clamp(0, 100);
  }

  // MARK: Picking

  /// The results with their scores, best first (ties keep the source's order); a repeated URL counts once.
  static List<ScoredCandidate> rank(AnimeIdentity identity, List<AnimeCandidate> candidates) {
    final seen = <String>{};
    final unique = candidates.where((c) => seen.add(c.url));
    final scored = [for (final c in unique) (candidate: c, score: score(identity, c))];
    return stableSorted(scored, (a, b) => b.score.compareTo(a.score));
  }

  /// The results worth a MAL-id check (the detail call), best first.
  static List<ScoredCandidate> toVerify(List<ScoredCandidate> ranked) =>
      ranked.where((r) => r.score >= verifyFloor).take(verifyCount).toList();

  /// Matching MAL ids accept anything worth verifying, different ones reject even a perfect title, and without ids
  /// on both sides only a strong title match counts.
  static bool accepts({int? malId, required int score, int? sourceMalId}) {
    if (malId != null && sourceMalId != null) return malId == sourceMalId && score >= verifyFloor;
    return score >= accept;
  }

  /// The match among `candidates`; `malId` answers the source's MAL id for a result (asked only for `toVerify`'s
  /// results, and only when AniList has a MAL id).
  static Future<AnimeMatchResult?> pick(
    AnimeIdentity identity,
    List<AnimeCandidate> candidates,
    Future<int?> Function(AnimeCandidate) malId,
  ) async {
    for (final (:candidate, :score) in toVerify(rank(identity, candidates))) {
      final theirs = identity.malId == null ? null : await malId(candidate);
      if (accepts(malId: identity.malId, score: score, sourceMalId: theirs)) {
        return AnimeMatchResult(
          url: candidate.url,
          score: score,
          verified: theirs != null && theirs == identity.malId,
        );
      }
    }
    return null;
  }
}

/// Where the anime picker's results came from (`docs/anime-match.md` section 4).
sealed class AnimeMatchBasis {
  const AnimeMatchBasis();

  /// How the identity lookup ended: an entry, nothing confident (null), or an error (`failed`).
  factory AnimeMatchBasis.from(AnimeIdentity? identity, {bool failed = false}) {
    if (failed) return const AnimeMatchUnavailable();
    if (identity == null) return const AnimeMatchUnknown();
    return AnimeMatchFromAniList(identity);
  }

  /// The label above a source's search results when AniList couldn't help; null when it did.
  String? fallbackLabel(String source);
}

/// AniList identified the title; sources are matched automatically.
final class AnimeMatchFromAniList extends AnimeMatchBasis {
  const AnimeMatchFromAniList(this.identity);
  final AnimeIdentity identity;

  @override
  String? fallbackLabel(String source) => null;

  @override
  bool operator ==(Object other) => other is AnimeMatchFromAniList && other.identity == identity;

  @override
  int get hashCode => identity.hashCode;
}

/// AniList failed or timed out: the source's own search, labelled.
final class AnimeMatchUnavailable extends AnimeMatchBasis {
  const AnimeMatchUnavailable();

  @override
  String? fallbackLabel(String source) => currentL10n().coreMatchAniListUnavailable(source);

  @override
  bool operator ==(Object other) => other is AnimeMatchUnavailable;

  @override
  int get hashCode => 1;
}

/// AniList answered but has no confident entry for the title: the source's own search, labelled.
final class AnimeMatchUnknown extends AnimeMatchBasis {
  const AnimeMatchUnknown();

  @override
  String? fallbackLabel(String source) => currentL10n().coreMatchAniListUnknown(source);

  @override
  bool operator ==(Object other) => other is AnimeMatchUnknown;

  @override
  int get hashCode => 2;
}
