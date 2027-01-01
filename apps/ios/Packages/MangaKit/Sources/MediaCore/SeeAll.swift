import Foundation

/// The logic behind a row's See all page (`docs/see-all.md`), pinned by
/// `contracts/fixtures/discover/see-all-cases.json`.
public enum SeeAll {
    // MARK: Genres

    /// Which of a genre's names a source takes.
    public enum GenreField: String, Sendable {
        case trakt
        case tmdbMovie
        case tmdbTv
        case cinemeta
    }

    /// One genre of movie and show rows; nil where a source has no such genre.
    public struct Genre: Sendable, Hashable, Identifiable {
        public let id: String
        public let label: String
        public let trakt: String?
        public let tmdbMovie: Int?
        public let tmdbTv: Int?
        public let cinemeta: String?

        /// The source's name or id for this genre, as a request sends it.
        public func value(_ field: GenreField) -> String? {
            switch field {
            case .trakt: trakt
            case .tmdbMovie: tmdbMovie.map(String.init)
            case .tmdbTv: tmdbTv.map(String.init)
            case .cinemeta: cinemeta
            }
        }
    }

    public static let genres: [Genre] = [
        genre("action", "Action", 28, 10759, "Action"),
        genre("adventure", "Adventure", 12, 10759, "Adventure"),
        genre("animation", "Animation", 16, 16, "Animation"),
        genre("comedy", "Comedy", 35, 35, "Comedy"),
        genre("crime", "Crime", 80, 80, "Crime"),
        genre("documentary", "Documentary", 99, 99, "Documentary"),
        genre("drama", "Drama", 18, 18, "Drama"),
        genre("family", "Family", 10751, 10751, "Family"),
        genre("fantasy", "Fantasy", 14, 10765, "Fantasy"),
        genre("history", "History", 36, nil, "History"),
        genre("horror", "Horror", 27, nil, "Horror"),
        genre("music", "Music", 10402, nil, nil),
        genre("mystery", "Mystery", 9648, 9648, "Mystery"),
        genre("romance", "Romance", 10749, nil, "Romance"),
        genre("science-fiction", "Science fiction", 878, 10765, "Sci-Fi"),
        genre("thriller", "Thriller", 53, nil, "Thriller"),
        genre("war", "War", 10752, 10768, "War"),
        genre("western", "Western", 37, 37, "Western"),
    ]

    private static func genre(_ id: String, _ label: String, _ movie: Int?, _ tv: Int?, _ cinemeta: String?) -> Genre {
        Genre(id: id, label: label, trakt: id, tmdbMovie: movie, tmdbTv: tv, cinemeta: cinemeta)
    }

    /// The genre menu of a row: the genres its source has.
    public static func genres(for field: GenreField) -> [Genre] {
        genres.filter { $0.value(field) != nil }
    }

    /// The source's name or id for the genre `id`; nil (no genre filter) when the source has none.
    public static func genreValue(_ id: String?, _ field: GenreField) -> String? {
        genres.first { $0.id == id }?.value(field)
    }

    // MARK: Years

    /// The Year menu under "Any": the decades, newest first, then every year from next year down to 1950. A decade
    /// is offered only where the row's `decade` capability is set.
    public static func yearMenu(currentYear: Int) -> (decades: [Int], years: [Int]) {
        let first = max(currentYear + 1, oldestYear)
        let decades = stride(from: currentYear / 10 * 10, through: oldestYear, by: -10)
        return (Array(decades), Array(stride(from: first, through: oldestYear, by: -1)))
    }

    public static let oldestYear = 1950

    /// AniList takes a decade as a `startDate` range of `yyyymmdd` numbers, both ends excluded.
    public static func aniListDecadeRange(_ decade: Int) -> (greater: Int, lesser: Int) {
        ((decade - 1) * 10000 + 9999, (decade + 10) * 10000)
    }

    // MARK: Capabilities

    /// Which filter capsules a row shows.
    public struct Capabilities: Sendable, Equatable {
        /// Empty: no Sort capsule.
        public var sorts: [String] = []
        /// Empty: no Movies/Shows capsule.
        public var kinds: [String] = []
        public var year = false
        public var decade = false
        public var genre: GenreField?
        /// Picking a year clears the genre and the other way round.
        public var exclusive = false
        /// The page the app asks for; 0 when the source decides.
        public var pageSize = 0

        public init(
            sorts: [String] = [],
            kinds: [String] = [],
            year: Bool = false,
            decade: Bool = false,
            genre: GenreField? = nil,
            exclusive: Bool = false,
            pageSize: Int = 0
        ) {
            self.sorts = sorts
            self.kinds = kinds
            self.year = year
            self.decade = decade
            self.genre = genre
            self.exclusive = exclusive
            self.pageSize = pageSize
        }
    }

    /// `source`: `trakt`, `tmdb`, `cinemeta` or `because`; `list` the row's list (`trending`, `recommendations`,
    /// `upcoming`, `top`).
    public static func capabilities(source: String, list: String? = nil) -> Capabilities {
        switch source {
        case "trakt" where list == "recommendations":
            Capabilities(pageSize: 100)
        case "trakt":
            Capabilities(
                sorts: ["trending", "popular", "anticipated"], kinds: ["movie", "show"], year: true, decade: true,
                genre: .trakt, pageSize: 30
            )
        case "tmdb":
            Capabilities(genre: .tmdbMovie, pageSize: 20)
        case "cinemeta":
            Capabilities(sorts: ["popular", "rating"], year: true, genre: .cinemeta, exclusive: true)
        default:
            Capabilities()
        }
    }

    // MARK: Requests

    private static let traktAPI = "https://api.trakt.tv"

    /// A Trakt list page (`sort`: a public list or `recommendations`; `kind`: `movie` or `show`). Nil when there is
    /// no such page.
    public static func traktURL(
        sort: String,
        kind: String,
        year: Int? = nil,
        decade: Int? = nil,
        genre: String? = nil,
        page: Int = 1
    ) -> String? {
        if sort == "recommendations" {
            guard page == 1 else { return nil }
            return "\(traktAPI)/recommendations/\(kind)s?limit=100&ignore_collected=true&ignore_watchlisted=true"
                + "&extended=full"
        }
        var url = "\(traktAPI)/\(kind)s/\(sort)?page=\(page)&limit=30&extended=full"
        if let decade {
            url += "&years=\(decade)-\(decade + 9)"
        } else if let year {
            url += "&years=\(year)"
        }
        if let genre = genreValue(genre, .trakt) {
            url += "&genres=\(genre)"
        }
        return url
    }

    /// "In cinemas soon": theatrical releases from `today` (`yyyy-MM-dd`) to 90 days on, by popularity. `{key}`
    /// stands for the user's TMDB key. Nil past TMDB's last page or for a date that can't be read.
    public static func tmdbUpcomingURL(today: String, genre: String? = nil, page: Int = 1) -> String? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        guard page <= maxTMDBPage, let start = formatter.date(from: today) else { return nil }
        let end = formatter.string(from: start.addingTimeInterval(90 * 86400))
        var url = "https://api.themoviedb.org/3/discover/movie?api_key={key}&language=en-US&include_adult=false"
            + "&page=\(page)&sort_by=popularity.desc&primary_release_date.gte=\(today)"
            + "&primary_release_date.lte=\(end)&with_release_type=2%7C3"
        if let genre = genreValue(genre, .tmdbMovie) {
            url += "&with_genres=\(genre)"
        }
        return url
    }

    /// Cinemeta's catalog and `genre` extra for a sort (`popular`, `rating`) with a year or a genre (Cinemeta's
    /// name). Its years are a catalog of their own, which takes the year as the genre; a year wins over both.
    public static func cinemetaCatalog(sort: String, year: Int?, genre: String?) -> (id: String, genre: String?) {
        if let year {
            return ("year", String(year))
        }
        return (sort == "rating" ? "imdbRating" : "top", genre)
    }

    /// A Cinemeta page (`kind`: `movie` or `series`, `genre`: a genre id), skipping the `loaded` items.
    public static func cinemetaURL(
        sort: String,
        kind: String,
        year: Int? = nil,
        genre: String? = nil,
        loaded: Int = 0
    ) -> String {
        let catalog = cinemetaCatalog(sort: sort, year: year, genre: genreValue(genre, .cinemeta))
        var extras: [StremioExtraValue] = []
        if let genre = catalog.genre {
            extras.append((name: "genre", value: genre))
        }
        if loaded > 0 {
            extras.append((name: "skip", value: String(loaded)))
        }
        return StremioRoutes.url(
            base: "https://v3-cinemeta.strem.io", resource: "catalog", type: kind, id: catalog.id, extras: extras
        )
    }

    // MARK: Paging

    public static let maxTMDBPage = 500

    /// Whether to ask for the page after `page`, which brought `got` items. `totalPages` is TMDB's.
    public static func hasMore(pageSize: Int, got: Int, page: Int, totalPages: Int? = nil) -> Bool {
        if got == 0 || (pageSize > 0 && got < pageSize) {
            return false
        }
        if let totalPages {
            return page < min(totalPages, maxTMDBPage)
        }
        return true
    }

    /// The items of `page` that aren't in `items` yet (by id), each once.
    public static func fresh<Item>(_ page: [Item], after items: [Item], id: (Item) -> some Hashable) -> [Item] {
        var seen = Set(items.map(id))
        return page.filter { seen.insert(id($0)).inserted }
    }
}
