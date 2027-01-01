//! "See all": the full-list page behind a Home or Discover row (`docs/see-all.md`). Pure rules: what each row can be
//! filtered by, the genre names per source, the Year menu, the request per page and when to stop paging.
//! `contracts/fixtures/discover/see-all-cases.json` pins them for every app.

use crate::{anilist, model::Kind, trakt};

/// Cinemeta, for its request URLs. The app asks the installed copy, which may live elsewhere.
pub const CINEMETA_MANIFEST: &str = "https://v3-cinemeta.strem.io/manifest.json";
pub const CINEMETA_ID: &str = "com.linvo.cinemeta";
/// AniList's page size in the grid.
pub const ANILIST_PAGE: u32 = 30;
const TRAKT_PAGE: u32 = 30;
const TRAKT_RECOMMENDATIONS: u32 = 100;
const TMDB_PAGE: u32 = 20;
const TMDB_LAST_PAGE: u32 = 500;

/// One genre of the shared list and what each source calls it (`None`: the source has no such genre).
pub struct Genre {
    pub id: &'static str,
    pub label: &'static str,
    pub trakt: Option<&'static str>,
    pub tmdb_movie: Option<u32>,
    pub tmdb_tv: Option<u32>,
    pub cinemeta: Option<&'static str>,
}

macro_rules! genres {
    ($(($id:literal, $label:literal, $movie:expr, $tv:expr, $cinemeta:expr)),* $(,)?) => {
        pub const GENRES: &[Genre] = &[$(Genre {
            id: $id,
            label: $label,
            trakt: Some($id),
            tmdb_movie: $movie,
            tmdb_tv: $tv,
            cinemeta: $cinemeta,
        }),*];
    };
}

genres![
    ("action", "Action", Some(28), Some(10759), Some("Action")),
    ("adventure", "Adventure", Some(12), Some(10759), Some("Adventure")),
    ("animation", "Animation", Some(16), Some(16), Some("Animation")),
    ("comedy", "Comedy", Some(35), Some(35), Some("Comedy")),
    ("crime", "Crime", Some(80), Some(80), Some("Crime")),
    ("documentary", "Documentary", Some(99), Some(99), Some("Documentary")),
    ("drama", "Drama", Some(18), Some(18), Some("Drama")),
    ("family", "Family", Some(10751), Some(10751), Some("Family")),
    ("fantasy", "Fantasy", Some(14), Some(10765), Some("Fantasy")),
    ("history", "History", Some(36), None, Some("History")),
    ("horror", "Horror", Some(27), None, Some("Horror")),
    ("music", "Music", Some(10402), None, None),
    ("mystery", "Mystery", Some(9648), Some(9648), Some("Mystery")),
    ("romance", "Romance", Some(10749), None, Some("Romance")),
    (
        "science-fiction",
        "Science fiction",
        Some(878),
        Some(10765),
        Some("Sci-Fi")
    ),
    ("thriller", "Thriller", Some(53), None, Some("Thriller")),
    ("war", "War", Some(10752), Some(10768), Some("War")),
    ("western", "Western", Some(37), Some(37), Some("Western")),
];

/// AniList's own genres, in the order iOS lists them; AniList grids use these instead of [`GENRES`].
pub const ANILIST_GENRES: &[&str] = &[
    "Action",
    "Adventure",
    "Comedy",
    "Drama",
    "Fantasy",
    "Romance",
    "Sci-Fi",
    "Slice of Life",
    "Mystery",
    "Supernatural",
    "Sports",
    "Psychological",
    "Thriller",
    "Horror",
    "Mecha",
    "Music",
    "Mahou Shoujo",
];

/// The Season menu of an AniList anime grid, as `(id, label)`.
pub const ANILIST_SEASONS: &[(&str, &str)] = &[
    ("WINTER", "Winter"),
    ("SPRING", "Spring"),
    ("SUMMER", "Summer"),
    ("FALL", "Fall"),
];

/// The Format menu of an AniList anime grid, as `(id, label)`.
pub const ANILIST_FORMATS: &[(&str, &str)] = &[
    ("TV", "TV"),
    ("TV_SHORT", "TV Short"),
    ("MOVIE", "Movie"),
    ("OVA", "OVA"),
    ("ONA", "ONA"),
    ("SPECIAL", "Special"),
];

pub fn genre(id: &str) -> Option<&'static Genre> {
    GENRES.iter().find(|g| g.id == id)
}

/// Whose genre names a row's Genre menu uses.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GenreSource {
    Trakt,
    TmdbMovie,
    Cinemeta,
    AniList,
}

/// A source's genre menu, as `(id, label)`.
pub fn genre_menu(source: GenreSource) -> Vec<(&'static str, &'static str)> {
    if source == GenreSource::AniList {
        return ANILIST_GENRES.iter().map(|g| (*g, *g)).collect();
    }
    GENRES
        .iter()
        .filter(|g| match source {
            GenreSource::Trakt => g.trakt.is_some(),
            GenreSource::TmdbMovie => g.tmdb_movie.is_some(),
            GenreSource::Cinemeta => g.cinemeta.is_some(),
            GenreSource::AniList => false,
        })
        .map(|g| (g.id, g.label))
        .collect()
}

/// The decades (newest first) and the single years (`first` down to `last`) of the Year menu.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct YearMenu {
    pub decades: Vec<u32>,
    pub first_year: u32,
    pub last_year: u32,
}

pub fn year_menu(current_year: u32) -> YearMenu {
    let (first_year, last_year) = (current_year + 1, 1950);
    YearMenu {
        decades: (last_year..=current_year / 10 * 10).rev().step_by(10).collect(),
        first_year,
        last_year,
    }
}

/// The filter capsules of a row. No sorts or kinds: no capsule.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Capabilities {
    pub sorts: &'static [&'static str],
    pub kinds: &'static [&'static str],
    pub year: bool,
    pub decade: bool,
    pub season: bool,
    pub format: bool,
    pub genre: Option<GenreSource>,
    /// Picking a year clears the genre and the other way round.
    pub exclusive: bool,
    /// The page the app asks for; 0: the source decides.
    pub page_size: u32,
}

const NONE: Capabilities = Capabilities {
    sorts: &[],
    kinds: &[],
    year: false,
    decade: false,
    season: false,
    format: false,
    genre: None,
    exclusive: false,
    page_size: 0,
};

/// `source` is "anilist" (anime), "anilist-manga", "trakt", "tmdb", "cinemeta" or "because"; `list` the row's list
/// ("trending", "season"…).
pub fn capabilities(source: &str, list: &str) -> Capabilities {
    match (source, list) {
        ("trakt", "recommendations") => Capabilities {
            page_size: TRAKT_RECOMMENDATIONS,
            ..NONE
        },
        ("trakt", _) => Capabilities {
            sorts: &["trending", "popular", "anticipated"],
            kinds: &["movie", "show"],
            year: true,
            decade: true,
            genre: Some(GenreSource::Trakt),
            exclusive: false,
            page_size: TRAKT_PAGE,
            ..NONE
        },
        ("tmdb", _) => Capabilities {
            genre: Some(GenreSource::TmdbMovie),
            page_size: TMDB_PAGE,
            ..NONE
        },
        ("cinemeta", _) => Capabilities {
            sorts: &["popular", "rating"],
            year: true,
            genre: Some(GenreSource::Cinemeta),
            exclusive: true,
            ..NONE
        },
        // Every anime grid has the same bar, as on iOS; the row only presets it.
        ("anilist", _) => Capabilities {
            sorts: &["popular", "trending", "score", "newest"],
            year: true,
            decade: true,
            season: true,
            format: true,
            genre: Some(GenreSource::AniList),
            page_size: ANILIST_PAGE,
            ..NONE
        },
        ("anilist-manga", list) => Capabilities {
            sorts: if list == "popular" {
                &[]
            } else {
                &["trending", "popular", "score"]
            },
            year: true,
            decade: true,
            genre: Some(GenreSource::AniList),
            page_size: ANILIST_PAGE,
            ..NONE
        },
        _ => NONE,
    }
}

/// What the grid asks for. `year` and `decade` are never both set by the UI; a year wins.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Filters {
    pub sort: String,
    /// "movie" or "show" (Cinemeta says "series").
    pub kind: String,
    pub year: Option<u32>,
    pub decade: Option<u32>,
    pub genre: Option<String>,
    /// AniList anime only: `WINTER`…`FALL` (needs `year`) and `TV`…`SPECIAL`.
    pub season: Option<String>,
    pub format: Option<String>,
}

impl Filters {
    fn genre(&self) -> Option<&'static Genre> {
        self.genre.as_deref().and_then(genre)
    }

    pub fn media_kind(&self) -> Kind {
        if self.kind == "movie" {
            Kind::Movie
        } else {
            Kind::Tv
        }
    }
}

/// A Trakt page; `sort` is the list ("recommendations" needs the user's session and has one page).
pub fn trakt_url(f: &Filters, page: u32) -> Option<String> {
    let plural = if f.kind == "movie" { "movies" } else { "shows" };
    let base = trakt::API;
    if f.sort == "recommendations" {
        return (page <= 1).then(|| {
            format!(
                "{base}/recommendations/{plural}?limit={TRAKT_RECOMMENDATIONS}&ignore_collected=true&ignore_watchlisted=true&extended=full"
            )
        });
    }
    if !matches!(f.sort.as_str(), "trending" | "popular" | "anticipated") {
        return None;
    }
    let mut url = format!(
        "{base}/{plural}/{}?page={}&limit={TRAKT_PAGE}&extended=full",
        f.sort,
        page.max(1)
    );
    if let Some(y) = f.year {
        url += &format!("&years={y}");
    } else if let Some(d) = f.decade {
        url += &format!("&years={d}-{}", d + 9);
    }
    if let Some(g) = f.genre().and_then(|g| g.trakt) {
        url += &format!("&genres={g}");
    }
    Some(url)
}

/// "In cinemas soon": discover/movie for theatrical releases from `today` (`YYYY-MM-DD`) to 90 days on, by
/// popularity. `{key}` stands for the user's TMDB key.
pub fn tmdb_upcoming_url(today: &str, genre_id: Option<&str>, page: u32) -> String {
    let until = crate::model::iso_date(crate::model::ms_from_iso(today) + 90 * 86_400_000).unwrap_or_default();
    let mut url = format!(
        "https://api.themoviedb.org/3/discover/movie?api_key={{key}}&language=en-US&include_adult=false&page={}&sort_by=popularity.desc&primary_release_date.gte={today}&primary_release_date.lte={until}&with_release_type=2%7C3",
        page.max(1)
    );
    if let Some(id) = genre_id.and_then(genre).and_then(|g| g.tmdb_movie) {
        url += &format!("&with_genres={id}");
    }
    url
}

/// A Cinemeta page as a catalog request: `skip` is the number of items already loaded.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StremioRequest {
    pub kind: String,
    pub catalog: String,
    pub extras: Vec<(&'static str, String)>,
}

impl StremioRequest {
    pub fn extra_pairs(&self) -> Vec<(&str, &str)> {
        self.extras.iter().map(|(n, v)| (*n, v.as_str())).collect()
    }

    pub fn url(&self, manifest_url: &str) -> String {
        yorin_stremio::routes::url(manifest_url, "catalog", &self.kind, &self.catalog, &self.extra_pairs())
    }
}

/// Cinemeta takes a year (its "year" catalog, where the year is the `genre` extra) or a genre; the year wins.
pub fn cinemeta_request(f: &Filters, loaded: u32) -> StremioRequest {
    let mut catalog = if f.sort == "rating" { "imdbRating" } else { "top" };
    let mut extras = vec![];
    if let Some(y) = f.year {
        catalog = "year";
        extras.push(("genre", y.to_string()));
    } else if let Some(g) = f.genre().and_then(|g| g.cinemeta) {
        extras.push(("genre", g.to_string()));
    }
    if loaded > 0 {
        extras.push(("skip", loaded.to_string()));
    }
    StremioRequest {
        kind: if f.kind == "movie" { "movie" } else { "series" }.into(),
        catalog: catalog.into(),
        extras,
    }
}

/// A page of an AniList row's grid: the row fixes the status and the default sort, the filters do the rest. Manga has
/// no season year, so its single year is a start-date range too.
pub fn anilist_browse<'a>(f: &'a Filters, manga: bool, list: &str, page: u32) -> anilist::Browse<'a> {
    let sort = match f.sort.as_str() {
        "trending" => "TRENDING_DESC",
        "popular" => "POPULARITY_DESC",
        "score" => "SCORE_DESC",
        "newest" => "START_DATE_DESC",
        _ => match list {
            "trending" => "TRENDING_DESC",
            "top" => "SCORE_DESC",
            _ => "POPULARITY_DESC",
        },
    };
    let started = match (f.year, f.decade) {
        (Some(y), _) if manga => {
            let y = i64::from(y);
            Some(((y - 1) * 10_000 + 9999, (y + 1) * 10_000))
        }
        (None, Some(d)) => Some(anilist_decade(d)),
        _ => None,
    };
    let year = f.year.filter(|_| !manga).map(i64::from);
    anilist::Browse {
        sort,
        season: f.season.as_deref().zip(year),
        status: match list {
            "upcoming" => Some("NOT_YET_RELEASED"),
            "popular" => Some("RELEASING"),
            _ => None,
        },
        genre: f
            .genre
            .as_deref()
            .and_then(|g| ANILIST_GENRES.iter().find(|a| **a == g).copied()),
        format: f.format.as_deref().filter(|_| !manga),
        year,
        started,
        per_page: i64::from(ANILIST_PAGE),
        page: i64::from(page),
    }
}

/// AniList's `startDate_greater` and `startDate_lesser` (fuzzy date ints) for a decade.
pub fn anilist_decade(decade: u32) -> (i64, i64) {
    let d = i64::from(decade);
    ((d - 1) * 10_000 + 9999, (d + 10) * 10_000)
}

/// Whether to ask for the next page: `got` is what this page returned, `page` is 1-based.
pub fn more(page_size: u32, got: u32, page: u32, total_pages: Option<u32>) -> bool {
    if got == 0 || (page_size > 0 && got < page_size) {
        return false;
    }
    total_pages.is_none_or(|t| page < t.min(TMDB_LAST_PAGE))
}

/// Drops items that come back twice (same id).
pub fn dedupe<T>(items: Vec<T>, id: impl Fn(&T) -> String) -> Vec<T> {
    let mut seen = std::collections::HashSet::new();
    items.into_iter().filter(|v| seen.insert(id(v))).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};

    fn filters(v: &Value) -> Filters {
        let text = |k: &str| v[k].as_str().map(str::to_string);
        let num = |k: &str| v[k].as_u64().map(|n| n as u32);
        Filters {
            sort: text("sort").unwrap_or_default(),
            kind: text("kind").unwrap_or_default(),
            year: num("year"),
            decade: num("decade"),
            genre: text("genre"),
            ..Default::default()
        }
    }

    #[test]
    fn shared_cases() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/discover/see-all-cases.json"
        );
        let cases: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        let list = |k: &str| cases[k].as_array().unwrap().clone();

        let genres = list("genres");
        assert_eq!(genres.len(), GENRES.len());
        for (want, g) in genres.iter().zip(GENRES) {
            let got = json!({ "id": g.id, "label": g.label, "trakt": g.trakt, "tmdbMovie": g.tmdb_movie,
                "tmdbTv": g.tmdb_tv, "cinemeta": g.cinemeta });
            assert_eq!(&got, want);
        }
        for c in list("yearMenu") {
            let m = year_menu(c["currentYear"].as_u64().unwrap() as u32);
            let got = json!({ "decades": m.decades, "firstYear": m.first_year, "lastYear": m.last_year });
            assert_eq!(got, c["out"], "{}", c["name"]);
        }
        for c in list("capabilities") {
            let caps = capabilities(
                c["row"]["source"].as_str().unwrap(),
                c["row"]["list"].as_str().unwrap_or_default(),
            );
            let genre = caps.genre.map(|g| match g {
                GenreSource::Trakt => "trakt",
                GenreSource::TmdbMovie => "tmdbMovie",
                GenreSource::Cinemeta => "cinemeta",
                GenreSource::AniList => "anilist",
            });
            let got = json!({ "sorts": caps.sorts, "kinds": caps.kinds, "year": caps.year, "decade": caps.decade,
                "genre": genre, "exclusive": caps.exclusive, "pageSize": caps.page_size });
            assert_eq!(got, c["out"], "{}", c["name"]);
        }
        for c in list("requests") {
            let input = &c["in"];
            let f = filters(input);
            let page = input["page"].as_u64().unwrap_or(1) as u32;
            let got = match input["source"].as_str().unwrap() {
                "trakt" => trakt_url(&f, page),
                "tmdb" => Some(tmdb_upcoming_url(
                    input["today"].as_str().unwrap(),
                    f.genre.as_deref(),
                    page,
                )),
                "cinemeta" => {
                    Some(cinemeta_request(&f, input["loaded"].as_u64().unwrap() as u32).url(CINEMETA_MANIFEST))
                }
                other => panic!("unknown source {other}"),
            };
            assert_eq!(got.as_deref(), c["out"].as_str(), "{}", c["name"]);
        }
        for c in list("anilistDecade") {
            let (greater, lesser) = anilist_decade(c["in"]["decade"].as_u64().unwrap() as u32);
            assert_eq!(
                json!({ "startDate_greater": greater, "startDate_lesser": lesser }),
                c["out"],
                "{}",
                c["name"]
            );
        }
        for c in list("paging") {
            let n = |k: &str| c["in"][k].as_u64().map(|n| n as u32);
            let got = more(
                n("pageSize").unwrap(),
                n("got").unwrap(),
                n("page").unwrap(),
                n("totalPages"),
            );
            assert_eq!(json!({ "more": got }), c["out"], "{}", c["name"]);
        }
    }

    #[test]
    fn anilist_rows_preset_and_filter() {
        let season = Filters {
            season: Some("WINTER".into()),
            year: Some(2027),
            ..Default::default()
        };
        let b = anilist_browse(&season, false, "season", 1);
        assert_eq!(
            (b.sort, b.season, b.year),
            ("POPULARITY_DESC", Some(("WINTER", 2027)), Some(2027))
        );

        let picked = Filters {
            sort: "newest".into(),
            decade: Some(1990),
            format: Some("OVA".into()),
            genre: Some("Slice of Life".into()),
            ..Default::default()
        };
        let b = anilist_browse(&picked, false, "upcoming", 2);
        assert_eq!(
            (b.sort, b.status, b.format),
            ("START_DATE_DESC", Some("NOT_YET_RELEASED"), Some("OVA"))
        );
        assert_eq!(
            (b.genre, b.started, b.page),
            (Some("Slice of Life"), Some(anilist_decade(1990)), 2)
        );

        let manga = Filters {
            year: Some(2000),
            ..Default::default()
        };
        let b = anilist_browse(&manga, true, "top", 1);
        assert_eq!(
            (b.sort, b.year, b.started),
            ("SCORE_DESC", None, Some((19_999_999, 20_010_000)))
        );
    }

    #[test]
    fn repeated_ids_are_dropped() {
        assert_eq!(dedupe(vec![1, 2, 1, 3, 2], |n| n.to_string()), vec![1, 2, 3]);
    }
}
