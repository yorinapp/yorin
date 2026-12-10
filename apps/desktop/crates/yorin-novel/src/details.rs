//! Details from catalogs for a novel's title page (`docs/NOVELS_PLAN.md`, "Details from catalogs"): Open Library and
//! Google Books for books, AniList (format NOVEL) for light and web novels.
//!
//! Pure logic, pinned by `contracts/fixtures/novels/details/`: the auto-match score, the stored link
//! (`novel_external_id`, provider [`LINK_PROVIDER`]), the parsers of the catalogs' answers and the cache rules. The
//! app makes the requests (generic user-agent, no cookies, never a plugin's session).

use serde::{Deserialize, Serialize};
use serde_json::Value;
use yorin_core::titles::normalise;

use crate::books::{encode, main_title, surnames};

/// The `novel_external_id` provider that holds the link (`<catalog>:<id>:<auto|manual>`, or `none:manual`).
pub const LINK_PROVIDER: &str = "details";
/// A candidate is accepted when its score (0 to 100) reaches this.
pub const THRESHOLD: u32 = 80;
/// A linked novel's details are refreshed in the background after this many days.
pub const TTL_DAYS: i64 = 30;
/// "No match found" is remembered this many days, so a page open does not search again.
pub const NO_MATCH_TTL_DAYS: i64 = 1;
const DAY_MS: i64 = 86_400_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Catalog {
    OpenLibrary,
    GoogleBooks,
    AniList,
}

impl Catalog {
    /// The name stored in the link.
    pub fn key(self) -> &'static str {
        match self {
            Catalog::OpenLibrary => "openlibrary",
            Catalog::GoogleBooks => "googlebooks",
            Catalog::AniList => "anilist",
        }
    }
    pub fn from_key(key: &str) -> Option<Self> {
        match key {
            "openlibrary" => Some(Catalog::OpenLibrary),
            "googlebooks" => Some(Catalog::GoogleBooks),
            "anilist" => Some(Catalog::AniList),
            _ => None,
        }
    }
    /// What the page says: "From Open Library".
    pub fn label(self) -> &'static str {
        match self {
            Catalog::OpenLibrary => "Open Library",
            Catalog::GoogleBooks => "Google Books",
            Catalog::AniList => "AniList",
        }
    }
    /// The catalogs searched for an entry: books (a book file or a plugin novel tagged book) use the book catalogs,
    /// everything else AniList's light novels.
    pub fn searched(book: bool) -> &'static [Catalog] {
        if book {
            &[Catalog::OpenLibrary, Catalog::GoogleBooks]
        } else {
            &[Catalog::AniList]
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Series {
    pub name: String,
    pub position: Option<f64>,
}

/// What a catalog knows about one work. Search results fill what the search gives; the by-id fetch fills the rest.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Details {
    pub catalog: Catalog,
    pub id: String,
    pub title: String,
    /// Other titles of the work (AniList's romaji, english, native); only used to match.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub alt_titles: Vec<String>,
    pub authors: Vec<String>,
    pub year: Option<i64>,
    pub cover_url: Option<String>,
    pub description: Option<String>,
    pub genres: Vec<String>,
    /// 0 to 5, one decimal.
    pub rating: Option<f64>,
    pub rating_count: Option<i64>,
    pub pages: Option<i64>,
    pub publisher: Option<String>,
    pub series: Option<Series>,
    pub isbn: Option<String>,
    pub link_url: Option<String>,
}

impl Details {
    fn new(catalog: Catalog, id: &str, title: &str) -> Self {
        Self {
            catalog,
            id: id.to_string(),
            title: title.to_string(),
            alt_titles: vec![],
            authors: vec![],
            year: None,
            cover_url: None,
            description: None,
            genres: vec![],
            rating: None,
            rating_count: None,
            pages: None,
            publisher: None,
            series: None,
            isbn: None,
            link_url: None,
        }
    }
}

// ── The stored link ───────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Link {
    pub catalog: Catalog,
    pub id: String,
    pub manual: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LinkState {
    /// No row: nothing was ever matched; the page may auto-match.
    Unset,
    /// `none:manual`: the user unlinked; never auto-match again.
    Unlinked,
    Linked(Link),
}

pub fn parse_link(value: Option<&str>) -> LinkState {
    let Some(value) = value else { return LinkState::Unset };
    if value == "none:manual" {
        return LinkState::Unlinked;
    }
    let mut parts = value.splitn(3, ':');
    let (Some(catalog), Some(id), Some(mode)) = (parts.next(), parts.next(), parts.next()) else {
        return LinkState::Unset;
    };
    match (Catalog::from_key(catalog), mode, id.is_empty()) {
        (Some(catalog), "auto" | "manual", false) => LinkState::Linked(Link {
            catalog,
            id: id.to_string(),
            manual: mode == "manual",
        }),
        _ => LinkState::Unset,
    }
}

pub fn format_link(state: &LinkState) -> String {
    match state {
        LinkState::Unset | LinkState::Unlinked => "none:manual".into(),
        LinkState::Linked(l) => format!(
            "{}:{}:{}",
            l.catalog.key(),
            l.id,
            if l.manual { "manual" } else { "auto" }
        ),
    }
}

/// What an auto-match may write: only where there is no row. A manual choice (or an unlink) is never overridden.
pub fn after_auto(state: &LinkState, found: &Link) -> Option<LinkState> {
    matches!(state, LinkState::Unset).then(|| {
        LinkState::Linked(Link {
            manual: false,
            ..found.clone()
        })
    })
}

/// A manual choice always wins.
pub fn after_manual(chosen: &Link) -> LinkState {
    LinkState::Linked(Link {
        manual: true,
        ..chosen.clone()
    })
}

pub fn after_unlink() -> LinkState {
    LinkState::Unlinked
}

// ── Matching ──────────────────────────────────────────────────────────────────────────────────

/// What the page knows about the entry.
#[derive(Debug, Clone, Default)]
pub struct Query {
    pub title: String,
    /// The entry's author field as saved ("A & B", "Last, First").
    pub author: Option<String>,
    pub year: Option<i64>,
}

/// Splits an author field into names: `;`, `&`, ` and `, `/`. A comma stays ("Last, First").
pub fn split_authors(author: &str) -> Vec<String> {
    author
        .replace(" and ", ";")
        .replace(" & ", ";")
        .replace('&', ";")
        .replace(" / ", ";")
        .split(';')
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

const MARKERS: [&str; 14] = [
    "summary",
    "study guide",
    "analysis",
    "workbook",
    "companion",
    "omnibus",
    "box set",
    "boxed set",
    "boxset",
    "collection",
    "trivia",
    "cliffsnotes",
    "sparknotes",
    "critical essays",
];

fn volume_word(w: &str) -> bool {
    matches!(w, "vol" | "volume" | "book" | "part" | "bk" | "no")
}

/// The words of a title that matter (main title, no leading article, no volume marker) and its volume number.
fn title_words(title: &str) -> (Vec<String>, Option<u32>) {
    let mut words: Vec<String> = normalise(&main_title(title))
        .split(' ')
        .filter(|w| !w.is_empty())
        .map(str::to_string)
        .collect();
    let mut volume = None;
    let n = words.len();
    if n >= 3 && volume_word(&words[n - 2]) {
        if let Ok(v) = words[n - 1].parse::<u32>() {
            volume = Some(v);
            words.truncate(n - 2);
        }
    } else if n >= 2 {
        if let Ok(v) = words[n - 1].parse::<u32>() {
            if v <= 99 {
                volume = Some(v);
                words.truncate(n - 1);
            }
        }
    }
    if words.len() > 1 && matches!(words[0].as_str(), "the" | "a" | "an") {
        words.remove(0);
    }
    (words, volume)
}

/// 0 to 100: how much two titles are the same work.
fn title_points(query: &str, candidate: &str) -> u32 {
    let ((a, va), (b, vb)) = (title_words(query), title_words(candidate));
    if a.is_empty() || b.is_empty() {
        return 0;
    }
    if let (Some(x), Some(y)) = (va, vb) {
        if x != y {
            return 0;
        }
    }
    let (short, long) = if a.len() <= b.len() { (&a, &b) } else { (&b, &a) };
    let base = if a == b {
        100
    } else if long.windows(short.len()).any(|w| w == short.as_slice()) {
        95 * short.len() as u32 / long.len() as u32
    } else {
        let inter = a.iter().filter(|w| b.contains(w)).count() as u32;
        let union = (a.len() + b.len()) as u32 - inter;
        60 * inter / union
    };
    if va.is_some() != vb.is_some() {
        base * 90 / 100
    } else {
        base
    }
}

/// The score of one candidate, 0 to 100 (integers, so every platform gets the same number):
/// `(60 title + 30 author + 10 year) / 100`, minus 50 for a candidate whose title carries a marker such as
/// "study guide" or "omnibus" that the entry's title does not.
pub fn score(query: &Query, candidate: &Details) -> u32 {
    let title = std::iter::once(&candidate.title)
        .chain(&candidate.alt_titles)
        .map(|t| title_points(&query.title, t))
        .max()
        .unwrap_or(0);
    let wanted = query.author.as_deref().map(split_authors).unwrap_or_default();
    let (a, b) = (surnames(&wanted), surnames(&candidate.authors));
    let author = if a.is_empty() || b.is_empty() {
        50
    } else if a.iter().any(|x| b.contains(x)) {
        100
    } else {
        0
    };
    let year = match (query.year, candidate.year) {
        (Some(x), Some(y)) if (x - y).abs() <= 1 => 100,
        _ => 50,
    };
    let mut points = (60 * title + 30 * author + 10 * year) / 100;
    let query_text = normalise(&query.title);
    let candidate_text = normalise(&candidate.title);
    if MARKERS
        .iter()
        .any(|m| candidate_text.contains(m) && !query_text.contains(m))
    {
        points = points.saturating_sub(50);
    }
    points
}

/// The best candidate at or above [`THRESHOLD`] (the first of equal scores), with its score.
pub fn best_match<'a>(query: &Query, candidates: &'a [Details]) -> Option<(&'a Details, u32)> {
    let mut best: Option<(&Details, u32)> = None;
    for c in candidates {
        let s = score(query, c);
        if s >= THRESHOLD && best.is_none_or(|(_, b)| s > b) {
            best = Some((c, s));
        }
    }
    best
}

// ── Requests ──────────────────────────────────────────────────────────────────────────────────

const OL_FIELDS: &str = "key,title,subtitle,author_name,first_publish_year,cover_i,isbn,ratings_average,ratings_count,number_of_pages_median,publisher,subject";

pub fn open_library_url(title: &str, author: Option<&str>, limit: u32) -> String {
    let mut url = format!(
        "https://openlibrary.org/search.json?title={}",
        encode(&main_title(title))
    );
    if let Some(a) = author.map(split_authors).and_then(|a| a.into_iter().next()) {
        url.push_str(&format!("&author={}", encode(&a)));
    }
    format!("{url}&limit={limit}&fields={OL_FIELDS}")
}

/// One work by id (the search with `key:`; the description comes from [`open_library_work_url`]).
pub fn open_library_id_url(id: &str) -> String {
    format!(
        "https://openlibrary.org/search.json?q=key%3A%2Fworks%2F{}&limit=1&fields={OL_FIELDS}",
        encode(id)
    )
}

pub fn open_library_work_url(id: &str) -> String {
    format!("https://openlibrary.org/works/{}.json", encode(id))
}

pub fn google_books_search_url(title: &str, author: Option<&str>, limit: u32) -> String {
    let mut q = format!("intitle:\"{}\"", main_title(title));
    if let Some(a) = author.map(split_authors).and_then(|a| a.into_iter().next()) {
        q.push_str(&format!(" inauthor:\"{a}\""));
    }
    format!(
        "https://www.googleapis.com/books/v1/volumes?q={}&maxResults={limit}&printType=books",
        encode(&q)
    )
}

pub fn google_books_volume_url(id: &str) -> String {
    format!("https://www.googleapis.com/books/v1/volumes/{}", encode(id))
}

pub const ANILIST_MEDIA_FIELDS: &str = "id title { userPreferred romaji english native } coverImage { large extraLarge } description(asHtml: false) genres averageScore volumes chapters startDate { year } siteUrl staff(perPage: 4, sort: RELEVANCE) { edges { role node { name { full } } } }";

/// Variables: `{"search": "<title>"}`. Public, no token; adult titles left out like Discover.
pub fn anilist_search_query() -> String {
    format!(
        "query ($search: String) {{ Page(page: 1, perPage: 10) {{ media(type: MANGA, format: NOVEL, search: $search, isAdult: false) {{ {ANILIST_MEDIA_FIELDS} }} }} }}"
    )
}

/// Variables: `{"id": <number>}`.
pub fn anilist_media_query() -> String {
    format!("query ($id: Int) {{ Media(id: $id, type: MANGA) {{ {ANILIST_MEDIA_FIELDS} }} }}")
}

// ── Parsers ───────────────────────────────────────────────────────────────────────────────────

fn text(v: &Value) -> Option<String> {
    v.as_str().map(str::trim).filter(|s| !s.is_empty()).map(str::to_string)
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array().into_iter().flatten().filter_map(text).collect()
}

fn one_decimal(x: f64) -> f64 {
    (x * 10.0).round() / 10.0
}

/// Dedupes in order and keeps at most 8.
fn genres(list: impl IntoIterator<Item = String>) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for g in list {
        if !out.iter().any(|o| o.eq_ignore_ascii_case(&g)) {
            out.push(g);
        }
    }
    out.truncate(8);
    out
}

fn isbn(list: &[String]) -> Option<String> {
    let clean = |s: &String| s.replace('-', "");
    list.iter()
        .map(clean)
        .find(|i| i.len() == 13 && i.chars().all(|c| c.is_ascii_digit()))
        .or_else(|| {
            list.iter()
                .map(clean)
                .find(|i| i.len() == 10 && i[..9].chars().all(|c| c.is_ascii_digit()))
        })
}

fn https(url: &str) -> String {
    url.strip_prefix("http://")
        .map(|r| format!("https://{r}"))
        .unwrap_or_else(|| url.to_string())
}

/// Plain text from a catalog's description: `<br>` and `</p>` become line breaks, other tags go, entities decode,
/// blank runs shrink to one blank line.
pub fn clean_text(raw: &str) -> String {
    let raw = raw.replace("\r\n", "\n").replace('\r', "\n");
    let chars: Vec<char> = raw.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        let tag_start = c == '<'
            && chars
                .get(i + 1)
                .is_some_and(|n| n.is_ascii_alphabetic() || *n == '/' || *n == '!');
        if let (true, Some(end)) = (tag_start, chars[i..].iter().position(|&x| x == '>')) {
            let tag: String = chars[i + 1..i + end].iter().collect::<String>().to_lowercase();
            let name = tag
                .trim_start_matches('/')
                .split(|c: char| !c.is_ascii_alphanumeric())
                .next()
                .unwrap_or("");
            if name == "br" {
                out.push('\n');
            } else if tag.starts_with('/') && matches!(name, "p" | "div" | "h1" | "h2" | "h3" | "blockquote") {
                out.push_str("\n\n");
            } else if tag.starts_with('/') && name == "li" {
                out.push('\n');
            }
            i += end + 1;
        } else {
            out.push(c);
            i += 1;
        }
    }
    let out = out
        .replace("&nbsp;", " ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
        .replace("&amp;", "&");
    let mut lines: Vec<&str> = out.split('\n').map(str::trim_end).collect();
    let mut cleaned: Vec<&str> = vec![];
    for line in lines.drain(..) {
        if line.is_empty() && cleaned.last().is_none_or(|l| l.is_empty()) {
            continue;
        }
        cleaned.push(line);
    }
    cleaned.join("\n").trim().to_string()
}

/// `Name (Series #2)`, `(Series, Book 2)`, `(Series Vol. 2)`: the series and the position, from a trailing bracket.
pub fn series_from_title(title: &str) -> Option<Series> {
    let title = title.trim();
    let inner = title.strip_suffix(')')?;
    let inner = &inner[inner.rfind('(')? + 1..];
    let (name, number) = match inner.find('#') {
        Some(at) => (&inner[..at], &inner[at + 1..]),
        None => {
            let words: Vec<&str> = inner.split_whitespace().collect();
            let n = words.len();
            let numbered = n >= 3 && volume_word(words[n - 2].trim_end_matches('.').to_lowercase().as_str());
            if !numbered {
                return None;
            }
            let at = inner.rfind(words[n - 2])?;
            (&inner[..at], words[n - 1])
        }
    };
    let name = name.trim().trim_end_matches([',', ';', ':']).trim();
    let position: f64 = number.trim().parse().ok()?;
    (!name.is_empty()).then(|| Series {
        name: name.to_string(),
        position: Some(position),
    })
}

fn titled(title: &str, subtitle: Option<&str>) -> String {
    match subtitle.map(str::trim).filter(|s| !s.is_empty()) {
        Some(s) if !title.to_lowercase().contains(&s.to_lowercase()) => format!("{}: {s}", title.trim()),
        _ => title.trim().to_string(),
    }
}

fn open_library_doc(d: &Value) -> Option<Details> {
    let id = d["key"].as_str()?.strip_prefix("/works/").filter(|k| !k.is_empty())?;
    let title = text(&d["title"])?;
    let mut out = Details::new(Catalog::OpenLibrary, id, &titled(&title, d["subtitle"].as_str()));
    out.authors = strings(&d["author_name"]);
    out.year = d["first_publish_year"].as_i64();
    out.cover_url = d["cover_i"]
        .as_i64()
        .filter(|c| *c > 0)
        .map(|c| format!("https://covers.openlibrary.org/b/id/{c}-L.jpg"));
    out.genres = genres(strings(&d["subject"]));
    out.rating = d["ratings_average"].as_f64().filter(|r| *r > 0.0).map(one_decimal);
    out.rating_count = d["ratings_count"].as_i64().filter(|c| *c > 0);
    out.pages = d["number_of_pages_median"].as_i64().filter(|p| *p > 0);
    out.publisher = strings(&d["publisher"]).into_iter().next();
    out.isbn = isbn(&strings(&d["isbn"]));
    out.series = series_from_title(&out.title);
    out.link_url = Some(format!("https://openlibrary.org/works/{id}"));
    Some(out)
}

/// Open Library's `search.json`: one candidate per work.
pub fn parse_open_library(json: &Value) -> Vec<Details> {
    json["docs"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(open_library_doc)
        .collect()
}

/// The description of `/works/<id>.json` (a string, or `{"value": …}`).
pub fn parse_open_library_work(json: &Value) -> Option<String> {
    let raw = text(&json["description"]).or_else(|| text(&json["description"]["value"]))?;
    Some(clean_text(&raw)).filter(|d| !d.is_empty())
}

fn google_volume(item: &Value) -> Option<Details> {
    let info = &item["volumeInfo"];
    let id = text(&item["id"])?;
    let title = text(&info["title"])?;
    let mut out = Details::new(Catalog::GoogleBooks, &id, &titled(&title, info["subtitle"].as_str()));
    out.authors = strings(&info["authors"]);
    out.year = info["publishedDate"]
        .as_str()
        .and_then(|d| d.get(..4))
        .and_then(|y| y.parse().ok());
    let images = &info["imageLinks"];
    out.cover_url = ["extraLarge", "large", "medium", "thumbnail", "smallThumbnail"]
        .iter()
        .find_map(|k| text(&images[*k]))
        .map(|u| https(&u).replace("&edge=curl", ""));
    out.description = text(&info["description"])
        .map(|d| clean_text(&d))
        .filter(|d| !d.is_empty());
    out.genres = genres(
        strings(&info["categories"])
            .iter()
            .flat_map(|c| c.split('/').map(|p| p.trim().to_string()).collect::<Vec<_>>())
            .filter(|p| !p.is_empty()),
    );
    out.rating = info["averageRating"].as_f64().filter(|r| *r > 0.0).map(one_decimal);
    out.rating_count = info["ratingsCount"].as_i64().filter(|c| *c > 0);
    out.pages = info["pageCount"].as_i64().filter(|p| *p > 0);
    out.publisher = text(&info["publisher"]);
    let ids: Vec<String> = info["industryIdentifiers"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|i| matches!(i["type"].as_str(), Some("ISBN_13" | "ISBN_10")))
        .filter_map(|i| text(&i["identifier"]))
        .collect();
    out.isbn = isbn(&ids);
    out.series = series_from_title(&title).or_else(|| info["subtitle"].as_str().and_then(subtitle_series));
    out.link_url = Some(
        text(&info["infoLink"])
            .map(|u| https(&u))
            .unwrap_or_else(|| format!("https://books.google.com/books?id={id}")),
    );
    Some(out)
}

/// A subtitle that is only a series position ("Wayfarers, Book 2").
fn subtitle_series(subtitle: &str) -> Option<Series> {
    series_from_title(&format!("({})", subtitle.trim()))
}

/// Google Books `volumes?q=`: one candidate per item.
pub fn parse_google_books(json: &Value) -> Vec<Details> {
    json["items"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(google_volume)
        .collect()
}

/// Google Books `volumes/<id>`.
pub fn parse_google_volume(json: &Value) -> Option<Details> {
    google_volume(json)
}

fn anilist_media(m: &Value) -> Option<Details> {
    let id = m["id"].as_i64().filter(|i| *i > 0)?;
    let t = &m["title"];
    let mut names: Vec<String> = ["userPreferred", "english", "romaji", "native"]
        .iter()
        .filter_map(|k| text(&t[*k]))
        .collect();
    if names.is_empty() {
        return None;
    }
    let title = names.remove(0);
    names.retain(|n| *n != title);
    names.dedup();
    let mut out = Details::new(Catalog::AniList, &id.to_string(), &title);
    out.alt_titles = names;
    let edges: Vec<(&str, String)> = m["staff"]["edges"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|e| Some((e["role"].as_str().unwrap_or(""), text(&e["node"]["name"]["full"])?)))
        .collect();
    let story: Vec<String> = edges
        .iter()
        .filter(|(r, _)| r.to_lowercase().contains("story"))
        .map(|(_, n)| n.clone())
        .collect();
    out.authors = if story.is_empty() { vec![] } else { story };
    out.year = m["startDate"]["year"].as_i64();
    out.cover_url = text(&m["coverImage"]["extraLarge"]).or_else(|| text(&m["coverImage"]["large"]));
    out.description = text(&m["description"])
        .map(|d| clean_text(&d))
        .filter(|d| !d.is_empty());
    out.genres = genres(strings(&m["genres"]));
    out.rating = m["averageScore"]
        .as_f64()
        .filter(|s| *s > 0.0)
        .map(|s| one_decimal(s / 20.0));
    out.link_url = Some(text(&m["siteUrl"]).unwrap_or_else(|| format!("https://anilist.co/manga/{id}")));
    Some(out)
}

/// AniList `data.Page.media`.
pub fn parse_anilist(json: &Value) -> Vec<Details> {
    json["data"]["Page"]["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(anilist_media)
        .collect()
}

/// AniList `data.Media`.
pub fn parse_anilist_media(json: &Value) -> Option<Details> {
    anilist_media(&json["data"]["Media"])
}

// ── Cache ─────────────────────────────────────────────────────────────────────────────────────

/// The file `<cache>/details/<novel id>.json`: the last answer, never in a backup.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CacheEntry {
    pub fetched_at: i64,
    /// `None`: the search found no match.
    pub details: Option<Details>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Freshness {
    /// Show it, ask nothing.
    Fresh,
    /// Show it, refresh in the background.
    Stale,
    /// Nothing usable: fetch (or auto-match).
    Missing,
}

pub fn freshness(entry: Option<&CacheEntry>, link: &LinkState, now_ms: i64) -> Freshness {
    let Some(entry) = entry else { return Freshness::Missing };
    let age = now_ms - entry.fetched_at;
    match (link, &entry.details) {
        (LinkState::Linked(l), Some(d)) if d.catalog == l.catalog && d.id == l.id => {
            if age < TTL_DAYS * DAY_MS {
                Freshness::Fresh
            } else {
                Freshness::Stale
            }
        }
        (LinkState::Unset, None) if age < NO_MATCH_TTL_DAYS * DAY_MS => Freshness::Fresh,
        _ => Freshness::Missing,
    }
}

/// A looked-up catalog cover for a source's novel (`None`: no match), kept per (source, path).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoverEntry {
    pub fetched_at: i64,
    pub cover: Option<String>,
}

/// Looked-up covers (hits and misses) are kept for [`TTL_DAYS`] days, so each novel is looked up once.
pub fn cover_fresh(entry: &CoverEntry, now_ms: i64) -> bool {
    now_ms - entry.fetched_at < TTL_DAYS * DAY_MS
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::path::Path;

    const DIR: &str = "../../../../contracts/fixtures/novels/details/";

    fn read(name: &str) -> Value {
        let path = Path::new(env!("CARGO_MANIFEST_DIR")).join(DIR).join(name);
        serde_json::from_str(&std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display())))
            .unwrap()
    }

    fn candidate(c: &Value) -> Details {
        let mut d = Details::new(
            Catalog::from_key(c["catalog"].as_str().unwrap()).unwrap(),
            c["id"].as_str().unwrap(),
            c["title"].as_str().unwrap(),
        );
        d.alt_titles = strings(&c["altTitles"]);
        d.authors = strings(&c["authors"]);
        d.year = c["year"].as_i64();
        d
    }

    #[test]
    fn match_cases_match_the_contract() {
        let cases = read("match-cases.json");
        for case in cases["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let q = &case["query"];
            let query = Query {
                title: q["title"].as_str().unwrap().to_string(),
                author: q["author"].as_str().map(str::to_string),
                year: q["year"].as_i64(),
            };
            let candidates: Vec<Details> = case["candidates"].as_array().unwrap().iter().map(candidate).collect();
            for (c, want) in candidates.iter().zip(case["scores"].as_array().unwrap()) {
                assert_eq!(
                    i64::from(score(&query, c)),
                    want.as_i64().unwrap(),
                    "{name}: score of {}",
                    c.id
                );
            }
            let got = best_match(&query, &candidates).map(|(d, _)| d.id.as_str());
            assert_eq!(got, case["match"].as_str(), "{name}");
        }
        assert_eq!(cases["threshold"].as_u64(), Some(u64::from(THRESHOLD)));
    }

    #[test]
    fn link_cases_match_the_contract() {
        let cases = read("link-cases.json");
        for case in cases["links"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let state = parse_link(case["existing"].as_str());
            let found = match parse_link(case["candidate"].as_str()) {
                LinkState::Linked(l) => Some(l),
                _ => None,
            };
            let next = match case["action"].as_str().unwrap() {
                "auto" => after_auto(&state, found.as_ref().unwrap()),
                "manual" => Some(after_manual(found.as_ref().unwrap())),
                "unlink" => Some(after_unlink()),
                "parse" => None,
                other => panic!("{other}"),
            };
            let written = next.map(|s| format_link(&s));
            assert_eq!(written.as_deref(), case["written"].as_str(), "{name}");
        }
    }

    #[test]
    fn cache_cases_match_the_contract() {
        let cases = read("cache-cases.json");
        assert_eq!(
            (cases["ttlDays"].as_i64(), cases["noMatchTtlDays"].as_i64()),
            (Some(TTL_DAYS), Some(NO_MATCH_TTL_DAYS))
        );
        let now = 1_800_000_000_000_i64;
        for case in cases["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let link = parse_link(case["link"].as_str());
            let entry = case.get("entry").filter(|e| !e.is_null()).map(|e| {
                let details = e["details"].as_str().map(|d| {
                    let mut p = d.splitn(2, ':');
                    Details::new(Catalog::from_key(p.next().unwrap()).unwrap(), p.next().unwrap(), "x")
                });
                CacheEntry {
                    fetched_at: now - (e["ageHours"].as_f64().unwrap() * 3_600_000.0) as i64,
                    details,
                }
            });
            let want = match case["expected"].as_str().unwrap() {
                "fresh" => Freshness::Fresh,
                "stale" => Freshness::Stale,
                "missing" => Freshness::Missing,
                other => panic!("{other}"),
            };
            assert_eq!(freshness(entry.as_ref(), &link, now), want, "{name}");
        }
    }

    #[test]
    fn recorded_responses_parse_to_the_expected_details() {
        let cases = read("parse-cases.json");
        for case in cases["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let json = read(&format!("responses/{}", case["response"].as_str().unwrap()));
            let got: Value = match case["parser"].as_str().unwrap() {
                "openLibrarySearch" => serde_json::to_value(parse_open_library(&json)).unwrap(),
                "openLibraryWork" => json!(parse_open_library_work(&json)),
                "googleBooksSearch" => serde_json::to_value(parse_google_books(&json)).unwrap(),
                "googleBooksVolume" => serde_json::to_value(parse_google_volume(&json)).unwrap(),
                "anilistSearch" => serde_json::to_value(parse_anilist(&json)).unwrap(),
                "anilistMedia" => serde_json::to_value(parse_anilist_media(&json)).unwrap(),
                other => panic!("{other}"),
            };
            assert_eq!(got, case["expected"], "{name}");
        }
    }

    #[test]
    fn text_and_series_cases_match_the_contract() {
        let cases = read("parse-cases.json");
        for c in cases["text"].as_array().unwrap() {
            assert_eq!(clean_text(c["in"].as_str().unwrap()), c["out"].as_str().unwrap(), "{c}");
        }
        for c in cases["series"].as_array().unwrap() {
            let got = series_from_title(c["title"].as_str().unwrap())
                .map(|s| json!({"name": s.name, "position": s.position}));
            assert_eq!(got.unwrap_or(Value::Null), c["series"], "{c}");
        }
    }

    #[test]
    fn urls_are_generic_and_encoded() {
        assert_eq!(
            open_library_url("The Lantern Year: A Novel", Some("Ada Example & Bo Example"), 10),
            format!("https://openlibrary.org/search.json?title=The%20Lantern%20Year&author=Ada%20Example&limit=10&fields={OL_FIELDS}")
        );
        assert!(open_library_id_url("OL100W").contains("q=key%3A%2Fworks%2FOL100W"));
        assert_eq!(
            open_library_work_url("OL100W"),
            "https://openlibrary.org/works/OL100W.json"
        );
        assert!(google_books_search_url("Moon Letters", None, 10)
            .starts_with("https://www.googleapis.com/books/v1/volumes?q=intitle%3A%22Moon%20Letters%22&maxResults=10"));
        assert_eq!(
            google_books_volume_url("gb2"),
            "https://www.googleapis.com/books/v1/volumes/gb2"
        );
        assert!(anilist_search_query().contains("format: NOVEL") && anilist_search_query().contains("isAdult: false"));
    }

    #[test]
    fn looked_up_covers_stay_for_the_ttl() {
        let hit = CoverEntry {
            fetched_at: 0,
            cover: Some("https://c.example/1.jpg".into()),
        };
        let miss = CoverEntry {
            fetched_at: 0,
            cover: None,
        };
        assert!(cover_fresh(&hit, 29 * DAY_MS) && cover_fresh(&miss, 29 * DAY_MS));
        assert!(!cover_fresh(&hit, 31 * DAY_MS));
    }

    #[test]
    fn a_manual_choice_beats_auto() {
        let found = Link {
            catalog: Catalog::AniList,
            id: "1".into(),
            manual: false,
        };
        assert!(after_auto(&LinkState::Unset, &found).is_some());
        assert!(after_auto(&LinkState::Unlinked, &found).is_none());
        let manual = after_manual(&Link {
            catalog: Catalog::OpenLibrary,
            id: "OL1W".into(),
            manual: false,
        });
        assert!(after_auto(&manual, &found).is_none());
        assert_eq!(format_link(&manual), "openlibrary:OL1W:manual");
    }
}
