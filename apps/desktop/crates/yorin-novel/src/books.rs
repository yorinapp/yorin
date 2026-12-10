//! Book search and metadata (`docs/NOVELS_PLAN.md`, Phase 3): Open Library, Google Books and (through the tracker's
//! client, converted in the app) AniList light novels, merged into one [`Book`]; plus the rules for "Find a copy": which
//! results of Project Gutenberg, an OPDS server or a plugin are the book looked for.
//!
//! This module only builds the URLs and reads the answers; the app makes the requests with a generic
//! `Yorin (https://yorin.app)` User-Agent and nothing about the user ([`USER_AGENT`]).
//!
//! - Open Library: `https://openlibrary.org/search.json`, trending `https://openlibrary.org/trending/daily.json`, covers
//!   `https://covers.openlibrary.org/b/id/<cover_i>-M.jpg` (no key; checked 2026-12-07).
//! - Google Books: `https://www.googleapis.com/books/v1/volumes?q=`. It is documented to work without a key, but the
//!   shared keyless quota was exhausted when checked (HTTP 429, 2026-12-07), so it is only ever a second source:
//!   a failure leaves Open Library's answer alone.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use yorin_core::titles::normalise;

pub const USER_AGENT: &str = "Yorin (https://yorin.app)";
pub const OPEN_LIBRARY_SEARCH: &str = "https://openlibrary.org/search.json";
pub const OPEN_LIBRARY_TRENDING: &str = "https://openlibrary.org/trending/daily.json";
pub const OPEN_LIBRARY_COVERS: &str = "https://covers.openlibrary.org";
pub const GOOGLE_BOOKS: &str = "https://www.googleapis.com/books/v1/volumes";

/// One book, merged over the catalogues that know it. Ids stay `None` where a catalogue does not list it.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct Book {
    pub title: String,
    pub authors: Vec<String>,
    pub year: Option<i64>,
    pub cover_url: Option<String>,
    pub description: Option<String>,
    /// ISBN-13 where known, else ISBN-10.
    pub isbn: Option<String>,
    /// The Open Library work id (`OL27482W`).
    pub openlibrary: Option<String>,
    pub google: Option<String>,
    pub anilist: Option<String>,
    /// A light novel (AniList's format NOVEL): the library tags it as one.
    pub light_novel: bool,
}

impl Book {
    /// The `novel_external_id` pairs this book gives (`anilist`, `openlibrary`, `isbn`; Google's id is not stored).
    pub fn external_ids(&self) -> Vec<(&'static str, String)> {
        let mut out = vec![];
        if let Some(v) = &self.openlibrary {
            out.push(("openlibrary", v.clone()));
        }
        if let Some(v) = &self.isbn {
            out.push(("isbn", v.clone()));
        }
        if let Some(v) = &self.anilist {
            out.push(("anilist", v.clone()));
        }
        out
    }
}

pub(crate) fn encode(text: &str) -> String {
    let mut out = String::new();
    for b in text.trim().bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

pub fn open_library_search_url(query: &str, limit: u32) -> String {
    format!(
        "{OPEN_LIBRARY_SEARCH}?q={}&limit={limit}&fields=key,title,subtitle,author_name,first_publish_year,cover_i,isbn",
        encode(query)
    )
}

pub fn open_library_trending_url(limit: u32) -> String {
    format!("{OPEN_LIBRARY_TRENDING}?limit={limit}")
}

/// A cover by its Open Library cover id (`M` is about 180 px wide).
pub fn open_library_cover(cover_id: i64) -> String {
    format!("{OPEN_LIBRARY_COVERS}/b/id/{cover_id}-M.jpg")
}

pub fn google_books_url(query: &str, limit: u32) -> String {
    format!(
        "{GOOGLE_BOOKS}?q={}&maxResults={limit}&printType=books&fields=items(id,volumeInfo(title,subtitle,authors,publishedDate,description,industryIdentifiers,imageLinks))",
        encode(query)
    )
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

/// An ISBN-13 from a list, else the first ISBN-10 (digits and a trailing X).
fn best_isbn(list: &[String]) -> Option<String> {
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

fn work_id(key: &str) -> Option<String> {
    key.strip_prefix("/works/")
        .filter(|k| !k.is_empty())
        .map(str::to_string)
}

/// A title with its subtitle: "Title: Subtitle" unless it is already in the title.
fn titled(title: &str, subtitle: Option<&str>) -> String {
    match subtitle.map(str::trim).filter(|s| !s.is_empty()) {
        Some(s) if !title.to_lowercase().contains(&s.to_lowercase()) => format!("{}: {s}", title.trim()),
        _ => title.trim().to_string(),
    }
}

/// The books in an Open Library answer: `docs` of `search.json`, or `works` of the trending lists.
pub fn parse_open_library(json: &Value) -> Vec<Book> {
    let list = json["docs"].as_array().or_else(|| json["works"].as_array());
    list.into_iter()
        .flatten()
        .filter_map(|d| {
            let title = d["title"].as_str().filter(|t| !t.trim().is_empty())?;
            Some(Book {
                title: titled(title, d["subtitle"].as_str()),
                authors: strings(&d["author_name"]),
                year: d["first_publish_year"].as_i64(),
                cover_url: d["cover_i"].as_i64().filter(|c| *c > 0).map(open_library_cover),
                description: None,
                isbn: best_isbn(&strings(&d["isbn"])),
                openlibrary: d["key"].as_str().and_then(work_id),
                ..Default::default()
            })
        })
        .collect()
}

/// A Google Books thumbnail over https (the API answers `http://`).
fn https(url: &str) -> String {
    url.strip_prefix("http://")
        .map(|rest| format!("https://{rest}"))
        .unwrap_or_else(|| url.to_string())
}

pub fn parse_google_books(json: &Value) -> Vec<Book> {
    json["items"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|item| {
            let info = &item["volumeInfo"];
            let title = info["title"].as_str().filter(|t| !t.trim().is_empty())?;
            let ids: Vec<String> = info["industryIdentifiers"]
                .as_array()
                .into_iter()
                .flatten()
                .filter(|i| matches!(i["type"].as_str(), Some("ISBN_13" | "ISBN_10")))
                .filter_map(|i| i["identifier"].as_str().map(str::to_string))
                .collect();
            Some(Book {
                title: titled(title, info["subtitle"].as_str()),
                authors: strings(&info["authors"]),
                year: info["publishedDate"]
                    .as_str()
                    .and_then(|d| d.get(..4))
                    .and_then(|y| y.parse().ok()),
                cover_url: info["imageLinks"]["thumbnail"]
                    .as_str()
                    .or_else(|| info["imageLinks"]["smallThumbnail"].as_str())
                    .map(https),
                description: info["description"]
                    .as_str()
                    .map(str::trim)
                    .filter(|d| !d.is_empty())
                    .map(str::to_string),
                isbn: best_isbn(&ids),
                google: item["id"].as_str().map(str::to_string),
                ..Default::default()
            })
        })
        .collect()
}

/// The key two catalogue entries of one book share: its ISBN, else the title and first author's surname.
fn key_of(b: &Book) -> String {
    let surname = b
        .authors
        .first()
        .map(|a| normalise(a.rsplit(' ').next().unwrap_or(a)))
        .unwrap_or_default();
    format!("{}|{surname}", normalise(&main_title(&b.title)))
}

/// The title without its subtitle ("Title: Subtitle", "Title (series)").
pub fn main_title(title: &str) -> String {
    let cut = title.find([':', '(']).unwrap_or(title.len());
    title[..cut].trim().to_string()
}

/// Merges lists of results, each in relevance order: lists interleave (every catalogue's best match first), a book
/// two catalogues share becomes one (the first copy leads, and gaps in it, such as a cover or a description, are filled
/// from the others), and `limit` caps the result.
pub fn merge(lists: Vec<Vec<Book>>, limit: usize) -> Vec<Book> {
    let mut out: Vec<Book> = vec![];
    let longest = lists.iter().map(Vec::len).max().unwrap_or(0);
    for i in 0..longest {
        for list in &lists {
            let Some(b) = list.get(i) else { continue };
            let key = key_of(b);
            let found = out
                .iter()
                .position(|o| key_of(o) == key || matches!((&o.isbn, &b.isbn), (Some(x), Some(y)) if x == y));
            match found {
                Some(at) => fill(&mut out[at], b),
                None => out.push(b.clone()),
            }
        }
    }
    out.truncate(limit);
    out
}

fn fill(into: &mut Book, from: &Book) {
    if into.authors.is_empty() {
        into.authors = from.authors.clone();
    }
    into.year = into.year.or(from.year);
    into.cover_url = into.cover_url.take().or_else(|| from.cover_url.clone());
    into.description = into.description.take().or_else(|| from.description.clone());
    into.isbn = into.isbn.take().or_else(|| from.isbn.clone());
    into.openlibrary = into.openlibrary.take().or_else(|| from.openlibrary.clone());
    into.google = into.google.take().or_else(|| from.google.clone());
    into.anilist = into.anilist.take().or_else(|| from.anilist.clone());
    into.light_novel |= from.light_novel;
}

// MARK: Find a copy

/// What to type in a source's search box for `book`: the title without its subtitle, plus the first author's
/// surname for catalogues that search authors too (`with_author`).
pub fn copy_query(book: &Book, with_author: bool) -> String {
    let title = main_title(&book.title);
    match book.authors.first().filter(|_| with_author) {
        Some(a) => format!("{title} {}", a.rsplit(' ').next().unwrap_or(a)),
        None => title,
    }
}

fn words(text: &str) -> Vec<String> {
    normalise(text)
        .split(' ')
        .filter(|w| !w.is_empty())
        .map(str::to_string)
        .collect()
}

/// Surnames of "Last, First" and "First Last" names alike (Gutenberg lists "Tolkien, J. R. R.").
pub(crate) fn surnames(authors: &[String]) -> Vec<String> {
    authors
        .iter()
        .flat_map(|a| {
            let name = match a.split_once(',') {
                Some((last, _)) => last.to_string(),
                None => a.rsplit(' ').next().unwrap_or(a).to_string(),
            };
            words(&name)
        })
        .filter(|w| w.len() > 1)
        .collect()
}

/// Whether a source's result (`title`, `authors` where the source gives them) is the book looked for: the same title
/// (after dropping a subtitle and the `a`/`an`/`the` lead), or one containing the other when the shorter has at
/// least two words; and, when both sides name authors, a surname in common.
pub fn is_copy(book: &Book, title: &str, authors: &[String]) -> bool {
    let strip = |t: &str| -> Vec<String> {
        let mut w = words(&main_title(t));
        if w.len() > 1 && matches!(w[0].as_str(), "the" | "a" | "an") {
            w.remove(0);
        }
        w
    };
    let (want, got) = (strip(&book.title), strip(title));
    if want.is_empty() || got.is_empty() {
        return false;
    }
    let (short, long) = if want.len() <= got.len() {
        (&want, &got)
    } else {
        (&got, &want)
    };
    let same = want == got;
    let inside = short.len() >= 2 && long.windows(short.len()).any(|w| w == short.as_slice());
    if !(same || inside) {
        return false;
    }
    let (a, b) = (surnames(&book.authors), surnames(authors));
    a.is_empty() || b.is_empty() || a.iter().any(|x| b.contains(x))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    // Hand-written in the shape of the real answers; the books are invented.
    fn open_library() -> Value {
        json!({"numFound": 2, "start": 0, "docs": [
            {"key": "/works/OL100W", "title": "The Lantern Year", "subtitle": "A Novel", "author_name": ["Ada Example"],
             "first_publish_year": 2011, "cover_i": 555,
             "isbn": ["0123456789", "978-0-12-345678-6", "9780123456786"]},
            {"key": "/works/OL101W", "title": "Untitled Moon", "author_name": []},
            {"title": ""}
        ]})
    }

    fn google() -> Value {
        json!({"items": [
            {"id": "gb1", "volumeInfo": {"title": "The Lantern Year", "authors": ["Ada Example"], "publishedDate": "2011-05-01",
                "description": "A year told in lanterns.", "industryIdentifiers": [
                    {"type": "ISBN_10", "identifier": "0123456789"}, {"type": "ISBN_13", "identifier": "9780123456786"}],
                "imageLinks": {"thumbnail": "http://books.example/c?id=gb1&zoom=1"}}},
            {"id": "gb2", "volumeInfo": {"title": "Moon Letters"}}
        ]})
    }

    #[test]
    fn open_library_search_and_trending_parse() {
        let books = parse_open_library(&open_library());
        assert_eq!(books.len(), 2);
        let b = &books[0];
        assert_eq!(b.title, "The Lantern Year: A Novel");
        assert_eq!(b.authors, vec!["Ada Example"]);
        assert_eq!((b.year, b.openlibrary.as_deref()), (Some(2011), Some("OL100W")));
        assert_eq!(b.isbn.as_deref(), Some("9780123456786"), "ISBN-13 wins, hyphens go");
        assert_eq!(
            b.cover_url.as_deref(),
            Some("https://covers.openlibrary.org/b/id/555-M.jpg")
        );
        assert_eq!(books[1].cover_url, None);
        // The trending list is the same books under `works`.
        let trending = json!({"query": "/trending/daily", "works": open_library()["docs"].clone()});
        assert_eq!(parse_open_library(&trending).len(), 2);
    }

    #[test]
    fn google_books_parse_and_use_https() {
        let books = parse_google_books(&google());
        assert_eq!(books.len(), 2);
        assert_eq!(books[0].year, Some(2011));
        assert_eq!(books[0].isbn.as_deref(), Some("9780123456786"));
        assert_eq!(
            books[0].cover_url.as_deref(),
            Some("https://books.example/c?id=gb1&zoom=1")
        );
        assert_eq!(books[0].google.as_deref(), Some("gb1"));
        assert!(books[1].authors.is_empty());
        // A quota error (no `items`) is an empty list.
        assert!(parse_google_books(&json!({"error": {"code": 429}})).is_empty());
    }

    #[test]
    fn urls_are_encoded_and_generic() {
        assert!(open_library_search_url("the hobbit & more", 20).contains("q=the%20hobbit%20%26%20more&limit=20"));
        assert!(google_books_url("a b", 10)
            .starts_with("https://www.googleapis.com/books/v1/volumes?q=a%20b&maxResults=10"));
        assert_eq!(
            open_library_trending_url(12),
            "https://openlibrary.org/trending/daily.json?limit=12"
        );
        assert_eq!(USER_AGENT, "Yorin (https://yorin.app)");
    }

    #[test]
    fn catalogues_merge_into_one_book() {
        let ol = parse_open_library(&open_library());
        let gb = parse_google_books(&google());
        let anilist = vec![Book {
            title: "Moon Letters".into(),
            anilist: Some("321".into()),
            light_novel: true,
            ..Default::default()
        }];
        let merged = merge(vec![ol, gb, anilist], 10);
        assert_eq!(merged.len(), 3, "{merged:#?}");
        let lantern = &merged[0];
        assert_eq!(lantern.openlibrary.as_deref(), Some("OL100W"));
        assert_eq!(lantern.google.as_deref(), Some("gb1"));
        assert_eq!(lantern.description.as_deref(), Some("A year told in lanterns."));
        // Interleaved: each catalogue's best first, then the second ones.
        assert_eq!(merged[1].title, "Moon Letters");
        assert_eq!(merged[1].anilist.as_deref(), Some("321"));
        assert!(merged[1].light_novel);
        assert_eq!(merge(vec![parse_open_library(&open_library())], 1).len(), 1);
    }

    #[test]
    fn external_ids_are_the_stored_providers() {
        let b = Book {
            openlibrary: Some("OL1W".into()),
            isbn: Some("9780123456786".into()),
            anilist: Some("9".into()),
            google: Some("g".into()),
            ..Default::default()
        };
        assert_eq!(
            b.external_ids(),
            vec![
                ("openlibrary", "OL1W".to_string()),
                ("isbn", "9780123456786".to_string()),
                ("anilist", "9".to_string())
            ]
        );
    }

    #[test]
    fn copy_queries() {
        let b = Book {
            title: "The Lantern Year: A Novel".into(),
            authors: vec!["Ada Example".into()],
            ..Default::default()
        };
        assert_eq!(copy_query(&b, false), "The Lantern Year");
        assert_eq!(copy_query(&b, true), "The Lantern Year Example");
    }

    #[test]
    fn copies_match_on_title_and_author() {
        let b = Book {
            title: "The Lantern Year".into(),
            authors: vec!["Ada Example".into()],
            ..Default::default()
        };
        assert!(is_copy(&b, "The Lantern Year", &[]));
        assert!(is_copy(&b, "Lantern Year", &[]));
        assert!(is_copy(&b, "The Lantern Year: A Novel", &["Example, Ada".into()]));
        // Gutenberg lists "Last, First".
        assert!(is_copy(&b, "Lantern Year", &["Example, Ada".to_string()]));
        // Another author's book of the same name is not it.
        assert!(!is_copy(&b, "The Lantern Year", &["Other, Person".to_string()]));
        assert!(!is_copy(&b, "Lantern Songs", &[]));
        // A one-word title must match whole.
        let moon = Book {
            title: "Moon".into(),
            ..Default::default()
        };
        assert!(is_copy(&moon, "Moon", &[]));
        assert!(!is_copy(&moon, "Moon over Lanterns", &[]));
        // A fuller title that holds the wanted one.
        assert!(is_copy(&b, "Tales of the Lantern Year Festival", &[]));
    }
}
