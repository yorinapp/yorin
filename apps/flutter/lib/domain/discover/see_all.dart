/// The pure rules of See all, the full-list page behind a Home/Discover row (`docs/see-all.md`), pinned by
/// `contracts/fixtures/discover/see-all-cases.json`: what each row's source can filter, the genre names per source,
/// the Year menu, the request per page and when to stop paging.
library;

/// One genre of the shared movie and show list; a null field means that source has no such genre.
class SeeAllGenre {
  const SeeAllGenre(this.id, this.label, {this.trakt, this.tmdbMovie, this.tmdbTv, this.cinemeta});

  /// A genre only Cinemeta's own list has ("Biography"), picked from a Discover genre chip.
  SeeAllGenre.cinemetaOnly(String name)
      : this(name.toLowerCase(), name, cinemeta: name);

  final String id;
  final String label;
  final String? trakt;
  final int? tmdbMovie;
  final int? tmdbTv;
  final String? cinemeta;

  static const all = [
    SeeAllGenre('action', 'Action', trakt: 'action', tmdbMovie: 28, tmdbTv: 10759, cinemeta: 'Action'),
    SeeAllGenre('adventure', 'Adventure', trakt: 'adventure', tmdbMovie: 12, tmdbTv: 10759, cinemeta: 'Adventure'),
    SeeAllGenre('animation', 'Animation', trakt: 'animation', tmdbMovie: 16, tmdbTv: 16, cinemeta: 'Animation'),
    SeeAllGenre('comedy', 'Comedy', trakt: 'comedy', tmdbMovie: 35, tmdbTv: 35, cinemeta: 'Comedy'),
    SeeAllGenre('crime', 'Crime', trakt: 'crime', tmdbMovie: 80, tmdbTv: 80, cinemeta: 'Crime'),
    SeeAllGenre('documentary', 'Documentary', trakt: 'documentary', tmdbMovie: 99, tmdbTv: 99, cinemeta: 'Documentary'),
    SeeAllGenre('drama', 'Drama', trakt: 'drama', tmdbMovie: 18, tmdbTv: 18, cinemeta: 'Drama'),
    SeeAllGenre('family', 'Family', trakt: 'family', tmdbMovie: 10751, tmdbTv: 10751, cinemeta: 'Family'),
    SeeAllGenre('fantasy', 'Fantasy', trakt: 'fantasy', tmdbMovie: 14, tmdbTv: 10765, cinemeta: 'Fantasy'),
    SeeAllGenre('history', 'History', trakt: 'history', tmdbMovie: 36, cinemeta: 'History'),
    SeeAllGenre('horror', 'Horror', trakt: 'horror', tmdbMovie: 27, cinemeta: 'Horror'),
    SeeAllGenre('music', 'Music', trakt: 'music', tmdbMovie: 10402),
    SeeAllGenre('mystery', 'Mystery', trakt: 'mystery', tmdbMovie: 9648, tmdbTv: 9648, cinemeta: 'Mystery'),
    SeeAllGenre('romance', 'Romance', trakt: 'romance', tmdbMovie: 10749, cinemeta: 'Romance'),
    SeeAllGenre('science-fiction', 'Science fiction', trakt: 'science-fiction', tmdbMovie: 878, tmdbTv: 10765, cinemeta: 'Sci-Fi'),
    SeeAllGenre('thriller', 'Thriller', trakt: 'thriller', tmdbMovie: 53, cinemeta: 'Thriller'),
    SeeAllGenre('war', 'War', trakt: 'war', tmdbMovie: 10752, tmdbTv: 10768, cinemeta: 'War'),
    SeeAllGenre('western', 'Western', trakt: 'western', tmdbMovie: 37, tmdbTv: 37, cinemeta: 'Western'),
  ];

  static SeeAllGenre? byId(String? id) => all.where((g) => g.id == id).firstOrNull;

  /// The shared genre Cinemeta calls [name], else one of its own.
  static SeeAllGenre fromCinemeta(String name) =>
      all.where((g) => g.cinemeta == name).firstOrNull ?? SeeAllGenre.cinemetaOnly(name);

  @override
  bool operator ==(Object other) => other is SeeAllGenre && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Which filter capsules a row shows: empty [sorts] or [kinds] means no such capsule.
class SeeAllCapabilities {
  const SeeAllCapabilities({
    this.sorts = const [],
    this.kinds = const [],
    this.year = false,
    this.decade = false,
    this.genre,
    this.exclusive = false,
    this.pageSize = 0,
  });

  final List<String> sorts;
  final List<String> kinds;
  final bool year;
  final bool decade;

  /// The field of [SeeAllGenre] the source uses (`trakt`, `tmdbMovie`, `cinemeta`); null for no Genre capsule.
  final String? genre;

  /// Picking a year clears the genre and the other way round.
  final bool exclusive;

  /// The page the app asks for; 0 when the source decides.
  final int pageSize;

  static const none = SeeAllCapabilities();
  static const traktRecommendations = SeeAllCapabilities(pageSize: 100);
  static const cinemeta = SeeAllCapabilities(
    sorts: ['popular', 'rating'],
    year: true,
    genre: 'cinemeta',
    exclusive: true,
  );

  static SeeAllCapabilities of(String source, [String? list]) => switch (source) {
        'trakt' when list == 'recommendations' => traktRecommendations,
        'trakt' => const SeeAllCapabilities(
            sorts: ['trending', 'popular', 'anticipated'],
            kinds: ['movie', 'show'],
            year: true,
            decade: true,
            genre: 'trakt',
            pageSize: 30,
          ),
        'tmdb' => const SeeAllCapabilities(genre: 'tmdbMovie', pageSize: 20),
        'cinemeta' => cinemeta,
        _ => none,
      };
}

/// The Year menu under "Any": the decades, newest first, then every year from next year down to 1950.
abstract final class SeeAllYears {
  static const oldest = 1950;

  static List<int> decades(int currentYear) => [for (var d = currentYear ~/ 10 * 10; d >= oldest; d -= 10) d];

  static List<int> years(int currentYear) => [for (var y = currentYear + 1; y >= oldest; y--) y];
}

/// AniList takes a decade as a `startDate` range (FuzzyDateInt); a single year stays `seasonYear`.
({int greater, int lesser}) anilistDecadeRange(int decade) =>
    (greater: (decade - 1) * 10000 + 9999, lesser: (decade + 10) * 10000);

/// Whether to ask for the next page after [page] brought [got] items. [pageSize] 0: the source decides.
bool seeAllHasMore({required int pageSize, required int got, required int page, int? totalPages}) {
  if (got == 0) return false;
  if (totalPages != null) return page < totalPages && page < 500;
  return pageSize == 0 || got >= pageSize;
}

/// [incoming] without the entries already in [loaded] (or twice in itself), by [id].
List<T> seeAllFresh<T>(Iterable<T> loaded, Iterable<T> incoming, Object Function(T) id) {
  final seen = {for (final e in loaded) id(e)};
  return [for (final e in incoming) if (seen.add(id(e))) e];
}

/// Trakt's page of a list (`trending`, `popular`, `anticipated`, `recommendations`); null when there is no such page.
String? seeAllTraktUrl({
  required String sort,
  required String kind,
  required int page,
  int? year,
  int? decade,
  SeeAllGenre? genre,
}) {
  final kinds = kind == 'movie' ? 'movies' : 'shows';
  if (sort == 'recommendations') {
    if (page > 1) return null;
    return 'https://api.trakt.tv/recommendations/$kinds'
        '?limit=${SeeAllCapabilities.traktRecommendations.pageSize}'
        '&ignore_collected=true&ignore_watchlisted=true&extended=full';
  }
  final years = year != null ? '$year' : (decade == null ? null : '$decade-${decade + 9}');
  return 'https://api.trakt.tv/$kinds/$sort?page=$page&limit=${SeeAllCapabilities.of('trakt').pageSize}&extended=full'
      '${years == null ? '' : '&years=$years'}'
      '${genre?.trakt == null ? '' : '&genres=${genre!.trakt}'}';
}

/// TMDB's "In cinemas soon": theatrical releases from [today] (`yyyy-MM-dd`) to 90 days on, by popularity. `{key}`
/// stands for the user's key.
String seeAllTmdbUpcomingUrl({required String today, required int page, SeeAllGenre? genre}) {
  final from = DateTime.parse(today);
  final to = DateTime.utc(from.year, from.month, from.day + 90);
  String day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return 'https://api.themoviedb.org/3/discover/movie?api_key={key}&language=en-US&include_adult=false&page=$page'
      '&sort_by=popularity.desc&primary_release_date.gte=${day(from)}&primary_release_date.lte=${day(to)}'
      '&with_release_type=2%7C3'
      '${genre?.tmdbMovie == null ? '' : '&with_genres=${genre!.tmdbMovie}'}';
}

/// A Cinemeta page: the catalog to ask and its extras, in order. A year uses the year catalog and wins over a genre.
({String catalogId, List<({String name, String value})> extras}) seeAllCinemetaRequest({
  required String sort,
  required int loaded,
  int? year,
  SeeAllGenre? genre,
}) {
  final value = year != null ? '$year' : genre?.cinemeta;
  return (
    catalogId: year != null ? 'year' : (sort == 'rating' ? 'imdbRating' : 'top'),
    extras: [
      if (value != null) (name: 'genre', value: value),
      if (loaded > 0) (name: 'skip', value: '$loaded'),
    ],
  );
}

String seeAllCinemetaUrl({
  required String sort,
  required String kind,
  required int loaded,
  int? year,
  SeeAllGenre? genre,
}) {
  final request = seeAllCinemetaRequest(sort: sort, loaded: loaded, year: year, genre: genre);
  final extras = [for (final e in request.extras) '${e.name}=${Uri.encodeComponent(e.value)}'].join('&');
  return 'https://v3-cinemeta.strem.io/catalog/$kind/${request.catalogId}${extras.isEmpty ? '' : '/$extras'}.json';
}
