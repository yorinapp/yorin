/// Whether a Stremio (Cinemeta) title is anime (`docs/stremio-anime-detect.md`, port of
/// `MediaCore/AnimeDetect.swift`; desktop and Android are the same, checked against `contracts/fixtures/anime-detect`).
///
/// Three pure steps: `beforeLookup` (the genre gate, no network), `afterAniZip` (ani.zip's answer for the IMDb id,
/// then the country gate) and `afterAniList` (an AniList title search scored with `AnimeMatch`).
library;

import 'media_text.dart';
import 'anime_match.dart';

/// What the Stremio meta says about the title.
class DetectTitle {
  const DetectTitle({
    required this.imdbId,
    required this.isMovie,
    required this.name,
    this.year,
    this.genres = const [],
    this.country,
  });

  final String imdbId;
  final bool isMovie;
  final String name;
  final int? year;
  final List<String> genres;

  /// Cinemeta's `country`: "Japan", "Japan, United States"; null when unknown.
  final String? country;
}

/// An AniList search result (`Media`).
class DetectCandidate {
  const DetectCandidate({
    required this.id,
    this.malId,
    this.format,
    this.country,
    this.year,
    this.episodes,
    this.romaji,
    this.english,
    this.native,
    this.synonyms = const [],
  });

  final int id;
  final int? malId;
  final String? format;
  final String? country;
  final int? year;
  final int? episodes;
  final String? romaji;
  final String? english;
  final String? native;
  final List<String> synonyms;
}

enum DetectVia { anizip, anilist }

class AnimeIds {
  const AnimeIds({required this.anilistId, this.malId, this.kitsuId, required this.via, required this.score});

  final int anilistId;
  final int? malId;
  final int? kitsuId;
  final DetectVia via;

  /// The AniList title score (100 for an ani.zip hit).
  final int score;

  Map<String, Object?> toJson() => {
    'anilistID': anilistId,
    'malID': malId,
    'kitsuID': kitsuId,
    'via': via.name,
    'score': score,
  };

  static AnimeIds? fromJson(Map<String, Object?> json) {
    final anilist = jsonInt(json['anilistID']);
    final via = DetectVia.values.where((v) => v.name == json['via']).firstOrNull;
    if (anilist == null || via == null) return null;
    return AnimeIds(
      anilistId: anilist,
      malId: jsonInt(json['malID']),
      kitsuId: jsonInt(json['kitsuID']),
      via: via,
      score: jsonInt(json['score']) ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AnimeIds &&
      other.anilistId == anilistId &&
      other.malId == malId &&
      other.kitsuId == kitsuId &&
      other.via == via &&
      other.score == score;

  @override
  int get hashCode => Object.hash(anilistId, malId, kitsuId, via, score);
}

sealed class Detection {
  const Detection();

  AnimeIds? get ids => null;

  /// How long it is trusted; null = never cached.
  int? get cacheDays;
}

final class DetectedAnime extends Detection {
  const DetectedAnime(this.animeIds);
  final AnimeIds animeIds;

  @override
  AnimeIds get ids => animeIds;

  @override
  int get cacheDays => 30;

  @override
  bool operator ==(Object other) => other is DetectedAnime && other.animeIds == animeIds;

  @override
  int get hashCode => animeIds.hashCode;
}

final class DetectedNotAnime extends Detection {
  const DetectedNotAnime();

  @override
  int get cacheDays => 1;

  @override
  bool operator ==(Object other) => other is DetectedNotAnime;

  @override
  int get hashCode => 3;
}

/// A lookup failed before anything was certain: not cached, asked again next time.
final class DetectedUnknown extends Detection {
  const DetectedUnknown();

  @override
  int? get cacheDays => null;

  @override
  bool operator ==(Object other) => other is DetectedUnknown;

  @override
  int get hashCode => 4;
}

/// One lookup's outcome.
sealed class LookupAnswer<T> {
  const LookupAnswer();
}

final class LookupFound<T> extends LookupAnswer<T> {
  const LookupFound(this.value);
  final T value;
}

/// ani.zip 404 (it doesn't know the IMDb id).
final class LookupNotFound<T> extends LookupAnswer<T> {
  const LookupNotFound();
}

final class LookupFailed<T> extends LookupAnswer<T> {
  const LookupFailed();
}

abstract final class AnimeDetect {
  static const _animationGenres = {'animation', 'anime'};
  static const _animeCountries = {'japan', 'china', 'korea', 'south korea', 'taiwan', 'hong kong'};
  static const _anilistCountries = {'JP', 'CN', 'KR', 'TW'};

  /// The AniList search query (variable `search`).
  static const anilistQuery =
      'query (\$search: String) { Page(perPage: 8) { media(search: \$search, type: ANIME) { '
      'id idMal format countryOfOrigin seasonYear startDate { year } episodes title { romaji english native } '
      'synonyms } } }';

  /// Step 1, no network: a title whose genres are known and include no animation genre is not anime.
  static Detection? beforeLookup(DetectTitle title) {
    if (!title.imdbId.startsWith('tt')) return const DetectedNotAnime();
    final known = title.genres.map((g) => trimSpaces(g).toLowerCase()).where((g) => g.isNotEmpty).toList();
    if (known.isNotEmpty && !known.any(_animationGenres.contains)) return const DetectedNotAnime();
    return null;
  }

  /// ani.zip's ids from a `mappings?imdb_id=` body (an AniList id is required).
  static AnimeIds? aniZipIds(Map<String, Object?> body) {
    final mappings = body['mappings'];
    if (mappings is! Map) return null;
    int? number(String key) {
      final raw = mappings[key];
      final int? value;
      if (raw is num) {
        value = raw.toInt();
      } else if (raw is String) {
        value = int.tryParse(trimSpaces(raw));
      } else {
        value = null;
      }
      return value != null && value > 0 ? value : null;
    }

    final anilist = number('anilist_id');
    if (anilist == null) return null;
    return AnimeIds(
      anilistId: anilist,
      malId: number('mal_id'),
      kitsuId: number('kitsu_id'),
      via: DetectVia.anizip,
      score: 100,
    );
  }

  /// Cinemeta's country, when known, names a country anime comes from.
  static bool countryAllows(DetectTitle title) {
    final country = title.country == null ? '' : trimSpaces(title.country!);
    if (country.isEmpty) return true;
    return country
        .split(RegExp('[,/;]'))
        .map((c) => trimSpaces(c).toLowerCase())
        .where((c) => c.isNotEmpty)
        .any(_animeCountries.contains);
  }

  /// Step 2: ani.zip knows the IMDb id → anime. Null = ask AniList, unless the country rules it out.
  static Detection? afterAniZip(DetectTitle title, LookupAnswer<Map<String, Object?>> answer) {
    if (answer is LookupFound<Map<String, Object?>>) {
      final ids = aniZipIds(answer.value);
      if (ids != null) return DetectedAnime(ids);
    }
    return countryAllows(title) ? null : const DetectedNotAnime();
  }

  /// The AniList format fits the Stremio type. A series: TV, TV_SHORT or ONA, or an OVA with more than one
  /// episode. A movie: MOVIE, or a one-episode ONA, OVA or special. An unknown episode count doesn't rule a
  /// candidate out; an unknown format fits both.
  static bool formatFits({required bool isMovie, String? format, int? episodes}) {
    if (format == null) return true;
    final f = format.toUpperCase();
    final one = episodes == null || episodes <= 1;
    final many = episodes == null || episodes > 1;
    if (isMovie) return f == 'MOVIE' || (const ['ONA', 'OVA', 'SPECIAL'].contains(f) && one);
    return const ['TV', 'TV_SHORT', 'ONA'].contains(f) || (f == 'OVA' && many);
  }

  /// The anime matcher with the candidate as the identity and the Stremio name, year and type as the result.
  static int score(DetectTitle title, DetectCandidate candidate) {
    final identity = AnimeIdentity(
      anilistId: candidate.id,
      malId: candidate.malId,
      romaji: candidate.romaji,
      english: candidate.english,
      native: candidate.native,
      synonyms: candidate.synonyms,
      year: candidate.year,
      format: candidate.format,
    );
    return AnimeMatch.score(
      identity,
      AnimeCandidate(
        url: '',
        title: title.name,
        year: title.year?.toString(),
        type: title.isMovie ? 'Movie' : 'TV',
      ),
    );
  }

  /// The best accepted candidate (score at least `AnimeMatch.accept`, a fitting format, an anime country of
  /// origin); ties keep AniList's order.
  static ({DetectCandidate candidate, int score})? pick(DetectTitle title, List<DetectCandidate> candidates) {
    ({DetectCandidate candidate, int score})? best;
    for (final candidate in candidates) {
      if (!formatFits(isMovie: title.isMovie, format: candidate.format, episodes: candidate.episodes)) continue;
      final country = candidate.country?.toUpperCase();
      if (country == null || !_anilistCountries.contains(country)) continue;
      final value = score(title, candidate);
      if (value >= AnimeMatch.accept && (best == null || value > best.score)) {
        best = (candidate: candidate, score: value);
      }
    }
    return best;
  }

  /// Step 3: AniList's search answer. `aniZipFailed`: ani.zip couldn't be asked, so "no match" stays unknown.
  static Detection afterAniList(
    DetectTitle title, {
    required bool aniZipFailed,
    required LookupAnswer<List<DetectCandidate>> answer,
  }) {
    final List<DetectCandidate> list;
    switch (answer) {
      case LookupFound(:final value):
        list = value;
      case LookupNotFound():
        list = const [];
      case LookupFailed():
        return const DetectedUnknown();
    }
    final best = pick(title, list);
    if (best != null) {
      return DetectedAnime(
        AnimeIds(
          anilistId: best.candidate.id,
          malId: best.candidate.malId,
          via: DetectVia.anilist,
          score: best.score,
        ),
      );
    }
    return aniZipFailed ? const DetectedUnknown() : const DetectedNotAnime();
  }

  /// AniList `Media` JSON as a candidate.
  static DetectCandidate? candidate(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! num) return null;
    String? text(Object? value) {
      if (value is! String) return null;
      final t = value.trim();
      return t.isEmpty ? null : t;
    }

    int? number(Object? value) => value is num ? value.toInt() : null;
    final title = json['title'] is Map ? json['title'] as Map : const {};
    final start = json['startDate'] is Map ? json['startDate'] as Map : const {};
    final synonyms = json['synonyms'] is List ? json['synonyms'] as List : const [];
    return DetectCandidate(
      id: id.toInt(),
      malId: number(json['idMal']),
      format: text(json['format']),
      country: text(json['countryOfOrigin']),
      year: number(start['year']) ?? number(json['seasonYear']),
      episodes: number(json['episodes']),
      romaji: text(title['romaji']),
      english: text(title['english']),
      native: text(title['native']),
      synonyms: synonyms.map(text).whereType<String>().toList(),
    );
  }

  /// The year Cinemeta gives (`"2026–"`, `"2013–2023"`, `"2016"`).
  static int? year(String? raw) {
    if (raw == null) return null;
    final trimmed = trimSpaces(raw);
    if (trimmed.length < 4) return null;
    final head = trimmed.substring(0, 4);
    return isAsciiDigits(head) ? int.parse(head) : null;
  }
}
