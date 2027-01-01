/// AniList catalog types for Discover, Schedule and the matcher (port of `Media/Discover/AniListCatalog.swift`).
library;

import '../../../l10n/l10n.dart';

/// One AniList anime as Discover, Schedule and the matcher see it.
class CatalogMedia {
  const CatalogMedia({
    required this.id,
    this.idMal,
    this.romaji,
    this.english,
    this.native,
    this.userPreferred,
    this.synonyms = const [],
    this.format,
    this.status,
    this.episodes,
    this.season,
    this.seasonYear,
    this.year,
    this.averageScore,
    this.popularity,
    this.genres = const [],
    this.isAdult = false,
    this.cover,
    this.color,
    this.banner,
    this.description,
    this.nextEpisode,
    this.nextAiringAt,
  });

  final int id;
  final int? idMal;
  final String? romaji;
  final String? english;
  final String? native;
  final String? userPreferred;
  final List<String> synonyms;
  final String? format;
  final String? status;
  final int? episodes;
  final String? season;
  final int? seasonYear;
  final int? year;
  final int? averageScore;
  final int? popularity;
  final List<String> genres;
  final bool isAdult;
  final String? cover;
  final String? color;
  final String? banner;
  final String? description;
  final int? nextEpisode;
  final DateTime? nextAiringAt;

  String get title {
    for (final t in [userPreferred, romaji, english, native]) {
      if (t != null && t.isNotEmpty) return t;
    }
    return '';
  }

  /// The English title when it reads differently from [title].
  String? get subtitle {
    final e = english;
    if (e == null || e.isEmpty || e.toLowerCase() == title.toLowerCase()) return null;
    return e;
  }

  /// Every title worth matching against, main first.
  List<String> get titles {
    final seen = <String>{};
    return [
      for (final t in [?romaji, ?english, ?userPreferred, ...synonyms])
        if (t.trim().isNotEmpty && seen.add(t.trim().toLowerCase())) t.trim(),
    ];
  }

  int? get startYear => year ?? seasonYear;

  String? get formatLabel => format == null ? null : CatalogFormat.label(format!);

  String? get scoreLabel => averageScore == null ? null : '★ $averageScore%';

  /// "Fall 2023", or the year alone.
  String? get seasonLabel {
    final s = CatalogSeason.parse(season);
    final y = seasonYear ?? year;
    if (s != null && y != null) return '${s.title} $y';
    return startYear?.toString();
  }

  /// A poster's caption: at most two facts, format and score, or format and year.
  String? get posterCaption {
    final facts = [?formatLabel, ?(scoreLabel ?? startYear?.toString())];
    return facts.isEmpty ? null : facts.join(' · ');
  }

  /// "TV · Fall 2023 · 28 eps · ★ 91%" (the info page) or with the year alone (search's Top match).
  String factsLine({bool withSeason = true}) => [
        ?formatLabel,
        ?(withSeason ? seasonLabel : startYear?.toString()),
        if (episodes != null) '$episodes eps',
        ?scoreLabel,
      ].join(' · ');

  @override
  bool operator ==(Object other) => other is CatalogMedia && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// One episode in AniList's `airingSchedule`.
class AiringEntry {
  const AiringEntry({required this.id, required this.episode, required this.airingAt, required this.media});

  final int id;
  final int episode;
  final DateTime airingAt;
  final CatalogMedia media;
}

class CatalogPage {
  const CatalogPage({required this.items, required this.hasNextPage});
  final List<CatalogMedia> items;
  final bool hasNextPage;
}

enum CatalogSort {
  trending('TRENDING_DESC', 'Trending'),
  popularity('POPULARITY_DESC', 'Popular'),
  score('SCORE_DESC', 'Top rated'),
  newest('START_DATE_DESC', 'Newest'),
  searchMatch('SEARCH_MATCH', 'Best match');

  const CatalogSort(this.rawValue, this.title);
  final String rawValue;
  final String title;

  String label(L10n l10n) => switch (this) {
        trending => l10n.mediaSortTrending,
        popularity => l10n.mediaSortPopular,
        score => l10n.mediaSortTopRated,
        newest => l10n.mediaSortNewest,
        searchMatch => l10n.mediaBestMatch,
      };

  /// The sorts a See-all grid offers.
  static const browsable = [popularity, trending, score, newest];
}

enum CatalogSeason {
  winter('WINTER'),
  spring('SPRING'),
  summer('SUMMER'),
  fall('FALL');

  const CatalogSeason(this.rawValue);
  final String rawValue;

  String get title => switch (this) {
        winter => currentL10n().mediaSeasonWinter,
        spring => currentL10n().mediaSeasonSpring,
        summer => currentL10n().mediaSeasonSummer,
        fall => currentL10n().mediaSeasonFall,
      };

  static CatalogSeason? parse(String? raw) {
    for (final s in values) {
      if (s.rawValue == raw) return s;
    }
    return null;
  }
}

enum CatalogFormat {
  tv('TV'),
  tvShort('TV_SHORT'),
  movie('MOVIE'),
  ova('OVA'),
  ona('ONA'),
  special('SPECIAL');

  const CatalogFormat(this.rawValue);
  final String rawValue;

  String get title => label(rawValue);

  static String label(String raw, [L10n? l10n]) => switch (raw) {
        'TV_SHORT' => (l10n ?? currentL10n()).mediaFormatTvShort,
        'MOVIE' => (l10n ?? currentL10n()).mediaFormatMovie,
        'SPECIAL' => (l10n ?? currentL10n()).mediaFormatSpecial,
        'MUSIC' => (l10n ?? currentL10n()).mediaFormatMusic,
        _ => raw,
      };
}

/// A browse request: one Discover row or a See-all grid with its filters. Unset fields aren't sent.
class CatalogQuery {
  const CatalogQuery({
    this.sort = CatalogSort.popularity,
    this.season,
    this.year,
    this.decade,
    this.format,
    this.genre,
    this.search,
    this.adult = false,
  });

  final CatalogSort sort;
  final CatalogSeason? season;
  final int? year;

  /// A decade's first year, instead of [year].
  final int? decade;
  final CatalogFormat? format;
  final String? genre;
  final String? search;
  final bool adult;

  CatalogQuery copyWith({
    CatalogSort? sort,
    CatalogSeason? season,
    int? year,
    int? decade,
    CatalogFormat? format,
    String? genre,
    String? search,
    bool? adult,
    bool clearSeason = false,
    bool clearYear = false,
    bool clearDecade = false,
    bool clearFormat = false,
    bool clearGenre = false,
  }) =>
      CatalogQuery(
        sort: sort ?? this.sort,
        season: clearSeason ? null : season ?? this.season,
        year: clearYear ? null : year ?? this.year,
        decade: clearDecade ? null : decade ?? this.decade,
        format: clearFormat ? null : format ?? this.format,
        genre: clearGenre ? null : genre ?? this.genre,
        search: search ?? this.search,
        adult: adult ?? this.adult,
      );

  @override
  bool operator ==(Object other) =>
      other is CatalogQuery &&
      other.sort == sort &&
      other.season == season &&
      other.year == year &&
      other.decade == decade &&
      other.format == format &&
      other.genre == genre &&
      other.search == search &&
      other.adult == adult;

  @override
  int get hashCode => Object.hash(sort, season, year, decade, format, genre, search, adult);
}

/// Loading, ready or failed, for rows that load on their own.
sealed class Loadable<T> {
  const Loadable();
  T? get value => switch (this) {
        LoadReady<T>(:final value) => value,
        _ => null,
      };
  bool get isLoading => this is LoadPending<T>;
}

class LoadPending<T> extends Loadable<T> {
  const LoadPending();
}

class LoadReady<T> extends Loadable<T> {
  const LoadReady(this.value);
  @override
  final T value;
}

class LoadFailed<T> extends Loadable<T> {
  const LoadFailed(this.message);
  final String message;
}
