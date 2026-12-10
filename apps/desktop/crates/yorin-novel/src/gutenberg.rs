//! Project Gutenberg as a built-in source (`md5("novel/gutenberg")`, entry url = the ebook number).
//!
//! Its OPDS 2 feed is "available for testing, ask the maintainers" (gutenberg.org/ebooks/offline_catalogs.html,
//! checked 2026-12-07), so this reads the public OPDS 1 catalog at `/ebooks/search.opds/`, which the site says it
//! will sunset in 2027; the parser is the same either way. Robot policy: requests go one at a time, two seconds
//! apart ([`Pacer`]).
//!
//! A list page (popular, search) has one navigation entry per book (`/ebooks/<n>.opds`, its author as the
//! summary); a book's own page (`/ebooks/<n>.opds`) has the acquisition links.

use std::{future::Future, time::Duration};

use tokio::{sync::Mutex, time::Instant};

use crate::opds::Feed;

pub const HOST: &str = "www.gutenberg.org";
pub const CATALOG: &str = "https://www.gutenberg.org/ebooks/search.opds/";
/// The pause between two requests to the site.
pub const GAP: Duration = Duration::from_secs(2);

pub fn popular_url() -> String {
    format!("{CATALOG}?sort_order=downloads")
}

pub fn search_url(query: &str) -> String {
    let mut out = String::new();
    for b in query.trim().bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    format!("{CATALOG}?query={out}")
}

pub fn detail_url(number: u64) -> String {
    format!("https://{HOST}/ebooks/{number}.opds")
}

/// A book's cover (its own file under `/cache/epub/`).
pub fn cover_url(number: u64) -> String {
    format!("https://{HOST}/cache/epub/{number}/pg{number}.cover.medium.jpg")
}

pub fn thumbnail_url(number: u64) -> String {
    format!("https://{HOST}/cache/epub/{number}/pg{number}.cover.small.jpg")
}

/// Whether `url` is a page of the site (the only place a cursor from the webview may point to).
pub fn is_site_url(url: &str) -> bool {
    url::Url::parse(url)
        .map(|u| u.scheme() == "https" && u.host_str() == Some(HOST))
        .unwrap_or(false)
}

/// The ebook number in `https://www.gutenberg.org/ebooks/345`, `/ebooks/345.opds`, `/ebooks/345.epub3.images` or an
/// id like `urn:gutenberg:345:2`. Subject, author and search pages (`/ebooks/subject/1222.opds`) have none.
pub fn ebook_number(text: &str) -> Option<u64> {
    if let Some(rest) = text.strip_prefix("urn:gutenberg:") {
        return rest.split(':').next()?.parse().ok();
    }
    let path = url::Url::parse(text)
        .ok()
        .map(|u| u.path().to_string())
        .unwrap_or_else(|| text.split(['?', '#']).next().unwrap_or("").to_string());
    let rest = path.strip_prefix("/ebooks/")?;
    let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
    let tail = &rest[digits.len()..];
    (!digits.is_empty() && (tail.is_empty() || tail.starts_with('.'))).then(|| digits.parse().ok())?
}

/// A book in a list page.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    pub number: u64,
    pub title: String,
    pub author: Option<String>,
}

/// The books of a list page, in order (its navigation entries that point at one book).
pub fn entries(feed: &Feed) -> Vec<Entry> {
    feed.navigation
        .iter()
        .filter(|n| url::Url::parse(&n.href).is_ok_and(|u| u.host_str() == Some(HOST)))
        .filter_map(|n| {
            Some(Entry {
                number: ebook_number(&n.href)?,
                title: n.title.clone(),
                author: n.summary.clone().map(|a| display_name(&a)).filter(|a| !a.is_empty()),
            })
        })
        .collect()
}

/// Every download a book's page offers. The real page has one entry per edition (without images, with images), the
/// first one without, so the best file is picked over all of them.
pub fn acquisitions(feed: &Feed) -> Vec<crate::opds::Acquisition> {
    feed.publications.iter().flat_map(|p| p.acquisitions.clone()).collect()
}

/// "Stoker, Bram" as "Bram Stoker" (one comma only; anything else as it is).
pub fn display_name(name: &str) -> String {
    let name = name.trim();
    match name.split_once(',') {
        Some((last, first)) if !first.contains(',') && !first.trim().is_empty() => {
            format!("{} {}", first.trim(), last.trim())
        }
        _ => name.to_string(),
    }
}

/// The blurb of a book page: the text after "Summary:" up to the next field. The page's `content` is the whole
/// catalog record, flattened; `None` when it has no summary.
pub fn summary_of(content: &str) -> Option<String> {
    let after = content.split_once("Summary:")?.1;
    let end = ["Reading Level:", "Author:", "EBook No.:", "Credits:"]
        .iter()
        .filter_map(|m| after.find(m))
        .min()
        .unwrap_or(after.len());
    let text = after[..end].trim();
    (!text.is_empty()).then(|| text.to_string())
}

/// Runs the site's requests one at a time with [`GAP`] between the end of one and the start of the next.
pub struct Pacer {
    gap: Duration,
    last: Mutex<Option<Instant>>,
}

impl Pacer {
    pub fn new(gap: Duration) -> Self {
        Self {
            gap,
            last: Mutex::new(None),
        }
    }

    pub async fn run<T>(&self, request: impl Future<Output = T>) -> T {
        let mut last = self.last.lock().await;
        if let Some(at) = *last {
            tokio::time::sleep_until(at + self.gap).await;
        }
        let out = request.await;
        *last = Some(Instant::now());
        out
    }
}

impl Default for Pacer {
    fn default() -> Self {
        Self::new(GAP)
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::*;
    use crate::opds::parse_feed;

    #[test]
    fn numbers_come_from_urls_and_ids() {
        assert_eq!(ebook_number("https://www.gutenberg.org/ebooks/345.opds"), Some(345));
        assert_eq!(ebook_number("/ebooks/1342.opds"), Some(1342));
        assert_eq!(ebook_number("https://www.gutenberg.org/ebooks/345"), Some(345));
        assert_eq!(
            ebook_number("https://www.gutenberg.org/ebooks/345.epub3.images"),
            Some(345)
        );
        assert_eq!(ebook_number("urn:gutenberg:345:2"), Some(345));
        assert_eq!(ebook_number("https://www.gutenberg.org/ebooks/subject/1222.opds"), None);
        assert_eq!(ebook_number("https://www.gutenberg.org/ebooks/author/190.opds"), None);
        assert_eq!(
            ebook_number("https://www.gutenberg.org/ebooks/search.opds/?query=x"),
            None
        );
        assert_eq!(ebook_number("https://www.gutenberg.org/ebooks/12abc"), None);
    }

    #[test]
    fn urls() {
        assert_eq!(
            search_url(" war & peace "),
            "https://www.gutenberg.org/ebooks/search.opds/?query=war%20%26%20peace"
        );
        assert_eq!(detail_url(11), "https://www.gutenberg.org/ebooks/11.opds");
        assert!(is_site_url(
            "https://www.gutenberg.org/ebooks/search.opds/?start_index=26"
        ));
        assert!(!is_site_url("http://www.gutenberg.org/ebooks/1.opds"));
        assert!(!is_site_url("https://www.gutenberg.org.evil.example/ebooks/1.opds"));
        assert!(!is_site_url("https://example.com/"));
    }

    #[test]
    fn names() {
        assert_eq!(display_name("Stoker, Bram"), "Bram Stoker");
        assert_eq!(display_name("Anonymous"), "Anonymous");
        assert_eq!(display_name("Doe, Jane, Jr."), "Doe, Jane, Jr.");
    }

    const LIST: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:opensearch="http://a9.com/-/spec/opensearch/1.1/">
<id>http://www.gutenberg.org/ebooks/search.opds/</id>
<title>All Books</title>
<link rel="search" type="application/opensearchdescription+xml" href="https://www.gutenberg.org/catalog/osd-books.xml"/>
<link rel="next" type="application/atom+xml;profile=opds-catalog" href="/ebooks/search.opds/?start_index=26"/>
<entry>
<id>https://www.gutenberg.org/ebooks/subjects/search.opds/?query=lamp</id>
<title>Subjects</title>
<content type="text">One subject heading matches your search.</content>
<link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/subjects/search.opds/?query=lamp"/>
</entry>
<entry>
<id>https://www.gutenberg.org/ebooks/1001.opds</id>
<title>The Lamp at Dusk</title>
<content type="text">Tanaka, Mira</content>
<link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/1001.opds"/>
<link type="image/png" rel="http://opds-spec.org/image/thumbnail" href="data:image/png;base64,AAAA"/>
</entry>
</feed>"#;

    #[test]
    fn list_pages_give_their_books() {
        let feed = parse_feed(LIST.as_bytes(), "https://www.gutenberg.org/ebooks/search.opds/").unwrap();
        assert_eq!(
            entries(&feed),
            vec![Entry {
                number: 1001,
                title: "The Lamp at Dusk".into(),
                author: Some("Mira Tanaka".into())
            }]
        );
        assert_eq!(
            feed.next.as_deref(),
            Some("https://www.gutenberg.org/ebooks/search.opds/?start_index=26")
        );
    }

    #[test]
    fn a_book_page_has_its_downloads() {
        let page = r#"<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dcterms="http://purl.org/dc/terms/">
<title>The Lamp at Dusk by Mira Tanaka</title>
<entry><title>The Lamp at Dusk</title>
<content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Title: The Lamp at Dusk</p>
<p>Summary: "The Lamp at Dusk" is a short tale. (This is an automatically generated summary.)</p>
<p>Reading Level: Easy to read.</p><p>Author: Tanaka, Mira</p></div></content>
<id>urn:gutenberg:1001:2</id>
<author><name>Tanaka, Mira</name></author>
<dcterms:language>en</dcterms:language>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" title="EPUB (no images)" href="https://www.gutenberg.org/ebooks/1001.epub.noimages"/>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" title="EPUB3" href="https://www.gutenberg.org/ebooks/1001.epub3.images"/>
<link type="application/x-mobipocket-ebook" rel="http://opds-spec.org/acquisition" href="https://www.gutenberg.org/ebooks/1001.kindle.images"/>
<link type="application/atom+xml;profile=opds-catalog" rel="related" href="/ebooks/author/9.opds" title="By Tanaka, Mira"/>
</entry></feed>"#;
        let feed = parse_feed(page.as_bytes(), &detail_url(1001)).unwrap();
        let book = &feed.publications[0];
        assert_eq!(ebook_number(book.id.as_deref().unwrap()), Some(1001));
        assert_eq!(book.authors, vec!["Tanaka, Mira"]);
        assert_eq!(book.language.as_deref(), Some("en"));
        let (pick, _) = crate::opds::pick_acquisition(&book.acquisitions).unwrap();
        assert_eq!(pick.href, "https://www.gutenberg.org/ebooks/1001.epub3.images");
        assert_eq!(
            summary_of(book.summary.as_deref().unwrap()).as_deref(),
            Some("\"The Lamp at Dusk\" is a short tale. (This is an automatically generated summary.)")
        );
        assert_eq!(summary_of("no blurb here"), None);
    }

    /// The live page (checked 2026-12-10) lists two editions; the first has only the no-images EPUB.
    #[test]
    fn the_best_download_is_picked_over_every_edition() {
        let page = r#"<feed xmlns="http://www.w3.org/2005/Atom"><title>Example Book by Example Author</title>
<entry><title>Example Book</title><id>urn:gutenberg:2001:2</id>
<content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>This edition had all images removed.</p></div></content>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" href="https://www.gutenberg.org/ebooks/2001.epub.noimages"/>
<link type="application/x-mobipocket-ebook" rel="http://opds-spec.org/acquisition" href="https://www.gutenberg.org/ebooks/2001.kindle.noimages"/>
</entry>
<entry><title>Example Book</title><id>urn:gutenberg:2001:3</id>
<content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>This edition has images.</p></div></content>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" href="https://www.gutenberg.org/ebooks/2001.epub3.images"/>
</entry></feed>"#;
        let feed = parse_feed(page.as_bytes(), &detail_url(2001)).unwrap();
        assert_eq!(feed.publications.len(), 2);
        let all = acquisitions(&feed);
        let (pick, _) = crate::opds::pick_acquisition(&all).unwrap();
        assert_eq!(pick.href, "https://www.gutenberg.org/ebooks/2001.epub3.images");
    }

    #[tokio::test]
    async fn requests_are_one_at_a_time_and_spaced() {
        let pacer = std::sync::Arc::new(Pacer::new(Duration::from_millis(120)));
        let started = Instant::now();
        let runs = Arc::new(std::sync::Mutex::new(Vec::<(Instant, Instant)>::new()));
        let mut tasks = vec![];
        for _ in 0..3 {
            let (pacer, runs) = (pacer.clone(), runs.clone());
            tasks.push(tokio::spawn(async move {
                pacer
                    .run(async {
                        let begin = Instant::now();
                        tokio::time::sleep(Duration::from_millis(20)).await;
                        runs.lock().unwrap().push((begin, Instant::now()));
                    })
                    .await;
            }));
        }
        for t in tasks {
            t.await.unwrap();
        }
        let runs = runs.lock().unwrap();
        assert_eq!(runs.len(), 3);
        for pair in runs.windows(2) {
            assert!(pair[1].0 >= pair[0].1 + Duration::from_millis(120), "too close");
        }
        assert!(started.elapsed() >= Duration::from_millis(280));
    }
}
