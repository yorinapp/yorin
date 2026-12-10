//! OPDS 1.2 (Atom) and 2.0 (JSON) catalogs, parsed into one model (`contracts/fixtures/novels/opds/`, the
//! rules are in that folder's README). No network here: the caller fetches, this reads.
//!
//! - [`parse_feed`]: a catalog page (sniffed: `{` is OPDS 2, `<` is OPDS 1) into a [`Feed`], every URL absolute.
//! - [`parse_opensearch`]: an OpenSearch description into the Atom search template; [`expand_template`] fills it.
//! - [`resolve`]: RFC 3986 resolution that leaves `{template}` variables alone.
//! - [`basic_auth_header`] and [`pick_acquisition`]: what a client needs to ask and to download.

use base64::{engine::general_purpose::STANDARD, Engine};
use quick_xml::{events::Event, Reader};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use url::Url;

const ACQUISITION: &str = "http://opds-spec.org/acquisition";
const OPEN_ACCESS: &str = "http://opds-spec.org/acquisition/open-access";
const IMAGE: &str = "http://opds-spec.org/image";
const THUMBNAIL: &str = "http://opds-spec.org/image/thumbnail";
const STANZA_COVER: &str = "x-stanza-cover-image";
const STANZA_THUMBNAIL: &str = "x-stanza-cover-image-thumbnail";

#[derive(Debug, thiserror::Error, Clone, PartialEq, Eq)]
pub enum OpdsError {
    #[error("This address did not return an OPDS catalog.")]
    NotAFeed,
    #[error("The catalog could not be read: {0}")]
    Invalid(String),
}

/// One catalog page, every URL absolute.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Feed {
    pub title: String,
    pub navigation: Vec<NavLink>,
    pub publications: Vec<Publication>,
    /// OPDS 2 groups (a titled shelf of publications or links); OPDS 1 has none.
    pub groups: Vec<Group>,
    pub next: Option<String>,
    pub previous: Option<String>,
    pub search: Option<Search>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NavLink {
    pub title: String,
    pub href: String,
    /// The entry's `summary` or `content` as plain text (OPDS 1 only).
    pub summary: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Group {
    pub title: String,
    /// The group's `self` link ("more").
    pub href: Option<String>,
    pub navigation: Vec<NavLink>,
    pub publications: Vec<Publication>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Publication {
    /// The Atom `id`, or OPDS 2 `metadata.identifier`, else its `self` link; null when none.
    pub id: Option<String>,
    pub title: String,
    pub authors: Vec<String>,
    pub summary: Option<String>,
    pub language: Option<String>,
    pub cover: Option<String>,
    pub thumbnail: Option<String>,
    pub acquisitions: Vec<Acquisition>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Acquisition {
    pub href: String,
    #[serde(rename = "type")]
    pub media_type: String,
}

/// Where a catalog can be searched: an OpenSearch description to fetch, a ready template, or both.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Search {
    pub description: Option<String>,
    pub template: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BookFormat {
    Epub,
    Pdf,
}

impl BookFormat {
    pub fn extension(self) -> &'static str {
        match self {
            Self::Epub => "epub",
            Self::Pdf => "pdf",
        }
    }
}

// ── URLs ──────────────────────────────────────────────────────────────────────────────────────

/// `href` against `base`. A `{variable}` of a URI template survives (the URL parser would escape the braces).
/// `None` for an empty href or a base that is not a URL.
pub fn resolve(base: &str, href: &str) -> Option<String> {
    let href = href.trim();
    if href.is_empty() {
        return None;
    }
    let base = Url::parse(base).ok()?;
    // The URL parser escapes braces, so they are swapped for plain words for the join and back after.
    let protected = href.replace('{', "Xq0penqX").replace('}', "XqC1oseqX");
    let joined = base.join(&protected).ok()?.to_string();
    Some(joined.replace("Xq0penqX", "{").replace("XqC1oseqX", "}"))
}

/// The percent-encoding of one URL component: everything but `A-Z a-z 0-9 - . _ ~`.
fn encode_component(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for b in text.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn template_value(name: &str, terms: &str, page: u32) -> Option<String> {
    match name {
        "searchTerms" | "query" => Some(encode_component(terms)),
        "startPage" | "page" => Some(page.max(1).to_string()),
        "startIndex" => Some("1".to_string()),
        _ => None,
    }
}

/// Fills an OpenSearch (`{searchTerms}`, `{startPage?}`) or RFC 6570 (`{?query,page}`, `{&query}`) template. Known
/// variables are `searchTerms` / `query` (percent-encoded) and `startPage` / `page`; `startIndex` is 1; any other
/// variable is empty (and left out of a `{?…}` list).
pub fn expand_template(template: &str, terms: &str, page: u32) -> String {
    let mut out = String::new();
    let mut rest = template;
    while let Some(open) = rest.find('{') {
        out.push_str(&rest[..open]);
        let Some(close) = rest[open..].find('}') else {
            out.push_str(&rest[open..]);
            return out;
        };
        let body = &rest[open + 1..open + close];
        rest = &rest[open + close + 1..];
        if let Some(op) = body.chars().next().filter(|c| matches!(c, '?' | '&')) {
            let pairs: Vec<String> = body[1..]
                .split(',')
                .filter_map(|n| {
                    let n = n.trim().trim_end_matches('*');
                    template_value(n, terms, page).map(|v| format!("{n}={v}"))
                })
                .collect();
            if !pairs.is_empty() {
                out.push(op);
                out.push_str(&pairs.join("&"));
            }
        } else if let Some(v) = template_value(body.trim_end_matches('?').trim(), terms, page) {
            out.push_str(&v);
        }
    }
    out.push_str(rest);
    out
}

/// `Basic base64(user:password)`; `None` when both are empty. Send it only to the server's own origin.
pub fn basic_auth_header(user: &str, password: &str) -> Option<String> {
    if user.is_empty() && password.is_empty() {
        return None;
    }
    Some(format!("Basic {}", STANDARD.encode(format!("{user}:{password}"))))
}

// ── Choosing a download ───────────────────────────────────────────────────────────────────────

/// The file to download: an EPUB first (Project Gutenberg's "epub3.images", then "epub.images", then a plain one,
/// then "noimages"), a PDF when there is no EPUB. Other types (kepub, mobi, azw3) are not read.
pub fn pick_acquisition(list: &[Acquisition]) -> Option<(&Acquisition, BookFormat)> {
    list.iter()
        .filter_map(|a| {
            let kind = a.media_type.split(';').next().unwrap_or("").trim().to_ascii_lowercase();
            let rank = match kind.as_str() {
                "application/epub+zip" => {
                    if a.href.contains("epub3.images") {
                        0
                    } else if a.href.contains("epub.images") {
                        1
                    } else if a.href.contains("noimages") {
                        3
                    } else {
                        2
                    }
                }
                "application/pdf" => 5,
                _ => return None,
            };
            Some((rank, a, if rank == 5 { BookFormat::Pdf } else { BookFormat::Epub }))
        })
        .min_by_key(|(rank, ..)| *rank)
        .map(|(_, a, f)| (a, f))
}

// ── Reading a catalog ─────────────────────────────────────────────────────────────────────────

/// Reads an OPDS 1 (Atom) or OPDS 2 (JSON) page fetched from `base`.
pub fn parse_feed(body: &[u8], base: &str) -> Result<Feed, OpdsError> {
    let base = Url::parse(base).map_err(|_| OpdsError::Invalid(format!("not a URL: {base}")))?;
    let text = String::from_utf8_lossy(body);
    let text = text.trim_start_matches('\u{feff}').trim_start();
    match text.chars().next() {
        Some('{') => {
            let value: Value = serde_json::from_str(text).map_err(|e| OpdsError::Invalid(e.to_string()))?;
            Ok(parse_json(&value, &base))
        }
        Some('<') => parse_atom(text, &base),
        _ => Err(OpdsError::NotAFeed),
    }
}

/// The Atom search template of an OpenSearch description fetched from `base`: the `Url` of type
/// `application/atom+xml` (OPDS catalog first), else `application/opds+json`.
pub fn parse_opensearch(body: &[u8], base: &str) -> Result<String, OpdsError> {
    let root = parse_xml(&String::from_utf8_lossy(body)).map_err(OpdsError::Invalid)?;
    if root.name != "OpenSearchDescription" {
        return Err(OpdsError::NotAFeed);
    }
    let urls: Vec<(&str, &str)> = root
        .children("Url")
        .filter_map(|u| Some((u.attr("type")?, u.attr("template")?)))
        .collect();
    let pick = |wanted: &str| {
        urls.iter()
            .filter(|(t, _)| t.to_ascii_lowercase().starts_with(wanted))
            .max_by_key(|(t, _)| t.contains("opds-catalog"))
            .map(|(_, template)| *template)
    };
    pick("application/atom+xml")
        .or_else(|| pick("application/opds+json"))
        .and_then(|t| resolve(base, t))
        .ok_or_else(|| OpdsError::Invalid("the description has no catalog search".into()))
}

fn rel_has(rel: &str, wanted: &str) -> bool {
    rel.split_whitespace().any(|r| r == wanted)
}

fn is_acquisition_rel(rel: &str) -> bool {
    rel_has(rel, ACQUISITION) || rel_has(rel, OPEN_ACCESS)
}

fn media_is(media_type: &str, prefix: &str) -> bool {
    media_type.trim().to_ascii_lowercase().starts_with(prefix)
}

struct SearchParts {
    description: Option<String>,
    template: Option<String>,
}

impl SearchParts {
    fn new() -> Self {
        Self {
            description: None,
            template: None,
        }
    }

    /// Takes a `rel="search"` link.
    fn offer(&mut self, href: &str, media_type: &str, base: &Url) {
        let Some(url) = resolve(base.as_str(), href) else {
            return;
        };
        if media_is(media_type, "application/opensearchdescription+xml") {
            self.description.get_or_insert(url);
        } else if url.contains('{') {
            self.template.get_or_insert(url);
        }
    }

    fn finish(self) -> Option<Search> {
        (self.description.is_some() || self.template.is_some()).then_some(Search {
            description: self.description,
            template: self.template,
        })
    }
}

// ── OPDS 1: Atom ──────────────────────────────────────────────────────────────────────────────

#[derive(Default)]
struct El {
    name: String,
    attrs: Vec<(String, String)>,
    kids: Vec<Kid>,
}

enum Kid {
    Text(String),
    El(El),
}

impl El {
    fn attr(&self, key: &str) -> Option<&str> {
        self.attrs.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str())
    }

    fn children<'a>(&'a self, name: &'a str) -> impl Iterator<Item = &'a El> {
        self.kids.iter().filter_map(move |k| match k {
            Kid::El(e) if e.name == name => Some(e),
            _ => None,
        })
    }

    fn first<'a>(&'a self, name: &'a str) -> Option<&'a El> {
        self.children(name).next()
    }

    /// Plain text: tags dropped, block boundaries (`p`, `div`, `br`, `li`, headings) become a space, all runs of
    /// white space one space.
    fn text(&self) -> String {
        fn walk(e: &El, out: &mut String) {
            for k in &e.kids {
                match k {
                    Kid::Text(t) => out.push_str(t),
                    Kid::El(c) => {
                        let block = matches!(
                            c.name.as_str(),
                            "p" | "div"
                                | "br"
                                | "li"
                                | "ul"
                                | "ol"
                                | "blockquote"
                                | "h1"
                                | "h2"
                                | "h3"
                                | "h4"
                                | "h5"
                                | "h6"
                        );
                        if block {
                            out.push(' ');
                        }
                        walk(c, out);
                        if block {
                            out.push(' ');
                        }
                    }
                }
            }
        }
        let mut out = String::new();
        walk(self, &mut out);
        out.split_whitespace().collect::<Vec<_>>().join(" ")
    }
}

fn element(e: &quick_xml::events::BytesStart<'_>) -> El {
    let attrs = e
        .attributes()
        .filter_map(Result::ok)
        .map(|a| {
            let key = a.key.as_ref().to_string();
            (
                key.rsplit(':').next().unwrap_or("").to_string(),
                a.normalized_value(quick_xml::XmlVersion::Implicit1_0)
                    .map(|v| v.into_owned())
                    .unwrap_or_default(),
            )
        })
        .collect();
    El {
        name: e.name().as_ref().rsplit(':').next().unwrap_or("").to_string(),
        attrs,
        kids: vec![],
    }
}

fn entity_text(name: &str) -> Option<&'static str> {
    quick_xml::escape::resolve_predefined_entity(name).or(match name {
        "nbsp" => Some(" "),
        "mdash" => Some("\u{2014}"),
        "ndash" => Some("\u{2013}"),
        "hellip" => Some("\u{2026}"),
        "rsquo" => Some("\u{2019}"),
        "lsquo" => Some("\u{2018}"),
        "rdquo" => Some("\u{201D}"),
        "ldquo" => Some("\u{201C}"),
        _ => None,
    })
}

fn parse_xml(text: &str) -> Result<El, String> {
    let text = text.trim_start_matches('\u{feff}');
    let mut reader = Reader::from_str(text);
    let mut stack: Vec<El> = vec![El::default()];
    let push_text = |stack: &mut Vec<El>, s: &str| {
        if let Some(top) = stack.last_mut() {
            top.kids.push(Kid::Text(s.to_string()));
        }
    };
    loop {
        match reader.read_event().map_err(|e| e.to_string())? {
            Event::Start(e) => stack.push(element(&e)),
            Event::Empty(e) => {
                let node = element(&e);
                if let Some(top) = stack.last_mut() {
                    top.kids.push(Kid::El(node));
                }
            }
            Event::End(_) => {
                if stack.len() > 1 {
                    let node = stack.pop().unwrap_or_default();
                    if let Some(top) = stack.last_mut() {
                        top.kids.push(Kid::El(node));
                    }
                }
            }
            Event::Text(t) => push_text(&mut stack, &t.xml10_content()),
            Event::CData(t) => push_text(&mut stack, &t.xml10_content()),
            Event::GeneralRef(r) => {
                if let Ok(Some(c)) = r.resolve_char_ref() {
                    push_text(&mut stack, &c.to_string());
                } else if let Some(s) = entity_text(&r.xml10_content()) {
                    push_text(&mut stack, s);
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    while stack.len() > 1 {
        let node = stack.pop().unwrap_or_default();
        if let Some(top) = stack.last_mut() {
            top.kids.push(Kid::El(node));
        }
    }
    let root = stack.pop().unwrap_or_default();
    root.kids
        .into_iter()
        .find_map(|k| match k {
            Kid::El(e) => Some(e),
            Kid::Text(_) => None,
        })
        .ok_or_else(|| "empty document".to_string())
}

struct AtomLink {
    rel: String,
    href: String,
    media_type: String,
}

fn atom_links(e: &El, base: &Url) -> Vec<AtomLink> {
    e.children("link")
        .filter_map(|l| {
            let href = l.attr("href")?;
            let href = resolve(base.as_str(), href)?;
            Some(AtomLink {
                rel: l.attr("rel").unwrap_or("").to_string(),
                href,
                media_type: l.attr("type").unwrap_or("").to_string(),
            })
        })
        .collect()
}

fn non_empty(s: String) -> Option<String> {
    (!s.is_empty()).then_some(s)
}

fn parse_atom(text: &str, base: &Url) -> Result<Feed, OpdsError> {
    let root = parse_xml(text).map_err(OpdsError::Invalid)?;
    if root.name != "feed" {
        return Err(OpdsError::NotAFeed);
    }
    let mut feed = Feed {
        title: root.first("title").map(El::text).unwrap_or_default(),
        ..Feed::default()
    };
    let mut search = SearchParts::new();
    for l in atom_links(&root, base) {
        if rel_has(&l.rel, "next") {
            feed.next.get_or_insert(l.href.clone());
        } else if rel_has(&l.rel, "previous") || rel_has(&l.rel, "prev") {
            feed.previous.get_or_insert(l.href.clone());
        } else if rel_has(&l.rel, "search") {
            search.offer(&l.href, &l.media_type, base);
        }
    }
    feed.search = search.finish();

    for entry in root.children("entry") {
        let links = atom_links(entry, base);
        let title = entry.first("title").map(El::text).unwrap_or_default();
        let summary = entry
            .first("summary")
            .map(El::text)
            .and_then(non_empty)
            .or_else(|| entry.first("content").map(El::text).and_then(non_empty));
        let acquisitions: Vec<Acquisition> = links
            .iter()
            .filter(|l| is_acquisition_rel(&l.rel))
            .map(|l| Acquisition {
                href: l.href.clone(),
                media_type: l.media_type.clone(),
            })
            .collect();
        if !acquisitions.is_empty() {
            let image = |names: &[&str]| {
                links
                    .iter()
                    .find(|l| names.iter().any(|n| rel_has(&l.rel, n)))
                    .map(|l| l.href.clone())
            };
            feed.publications.push(Publication {
                id: entry.first("id").map(El::text).and_then(non_empty),
                title: if title.is_empty() { "Untitled".into() } else { title },
                authors: entry
                    .children("author")
                    .filter_map(|a| a.first("name").map(El::text).and_then(non_empty))
                    .collect(),
                summary,
                language: entry.first("language").map(El::text).and_then(non_empty),
                cover: image(&[IMAGE, STANZA_COVER]),
                thumbnail: image(&[THUMBNAIL, STANZA_THUMBNAIL]),
                acquisitions,
            });
            continue;
        }
        // No book to take: a link to another catalog page, or nothing (a web page, a purchase).
        let skipped = [
            "self",
            "alternate",
            "start",
            "up",
            "next",
            "previous",
            "prev",
            "first",
            "last",
            "search",
        ];
        let go = links.iter().find(|l| {
            media_is(&l.media_type, "application/atom+xml")
                && !l.rel.split_whitespace().any(|r| skipped.contains(&r))
                && !rel_has(&l.rel, IMAGE)
                && !rel_has(&l.rel, THUMBNAIL)
        });
        if let Some(l) = go {
            feed.navigation.push(NavLink {
                title,
                href: l.href.clone(),
                summary,
            });
        }
    }
    Ok(feed)
}

// ── OPDS 2: JSON ──────────────────────────────────────────────────────────────────────────────

fn str_of(v: &Value) -> Option<String> {
    v.as_str().map(str::trim).filter(|s| !s.is_empty()).map(str::to_string)
}

fn rels(link: &Value) -> Vec<String> {
    match link.get("rel") {
        Some(Value::String(s)) => s.split_whitespace().map(str::to_string).collect(),
        Some(Value::Array(a)) => a.iter().filter_map(|r| r.as_str().map(str::to_string)).collect(),
        _ => vec![],
    }
}

fn link_href(link: &Value, base: &Url) -> Option<String> {
    resolve(base.as_str(), link.get("href")?.as_str()?)
}

fn nav_of(list: Option<&Value>, base: &Url) -> Vec<NavLink> {
    list.and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(|n| {
                    Some(NavLink {
                        title: str_of(n.get("title")?).unwrap_or_default(),
                        href: link_href(n, base)?,
                        summary: None,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn authors_of(v: Option<&Value>) -> Vec<String> {
    fn one(v: &Value) -> Option<String> {
        match v {
            Value::String(_) => str_of(v),
            Value::Object(o) => o.get("name").and_then(str_of),
            _ => None,
        }
    }
    match v {
        Some(Value::Array(a)) => a.iter().filter_map(one).collect(),
        Some(other) => one(other).into_iter().collect(),
        None => vec![],
    }
}

fn publication_of(p: &Value, base: &Url) -> Option<Publication> {
    let meta = p.get("metadata")?;
    let links = p.get("links").and_then(Value::as_array).cloned().unwrap_or_default();
    let acquisitions: Vec<Acquisition> = links
        .iter()
        .filter(|l| rels(l).iter().any(|r| is_acquisition_rel(r)))
        .filter_map(|l| {
            Some(Acquisition {
                href: link_href(l, base)?,
                media_type: l.get("type").and_then(Value::as_str).unwrap_or("").to_string(),
            })
        })
        .collect();
    if acquisitions.is_empty() {
        return None;
    }
    let by_rel = |wanted: &str| {
        links
            .iter()
            .find(|l| rels(l).iter().any(|r| r == wanted))
            .and_then(|l| link_href(l, base))
    };
    // Images: the widest is the cover and the narrowest the thumbnail (one image is only the cover).
    let mut images: Vec<(i64, String)> = p
        .get("images")
        .and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(|i| Some((i.get("width").and_then(Value::as_i64).unwrap_or(0), link_href(i, base)?)))
                .collect()
        })
        .unwrap_or_default();
    let mut cover = None;
    let mut thumbnail = None;
    if !images.is_empty() {
        let widest = images
            .iter()
            .enumerate()
            .max_by_key(|(i, (w, _))| (*w, -(*i as i64)))
            .map(|(i, _)| i);
        let narrowest = images
            .iter()
            .enumerate()
            .min_by_key(|(i, (w, _))| (*w, *i))
            .map(|(i, _)| i);
        let (w, n) = (widest.unwrap_or(0), narrowest.unwrap_or(0));
        cover = Some(images[w].1.clone());
        if w != n && images[w].0 != images[n].0 {
            thumbnail = Some(std::mem::take(&mut images[n].1));
        }
    }
    let language = match meta.get("language") {
        Some(Value::Array(a)) => a.iter().find_map(str_of),
        Some(v) => str_of(v),
        None => None,
    };
    Some(Publication {
        id: meta.get("identifier").and_then(str_of).or_else(|| by_rel("self")),
        title: meta.get("title").and_then(str_of).unwrap_or_else(|| "Untitled".into()),
        authors: authors_of(meta.get("author")),
        summary: meta.get("description").and_then(str_of),
        language,
        cover: cover.or_else(|| by_rel(IMAGE)),
        thumbnail: thumbnail.or_else(|| by_rel(THUMBNAIL)),
        acquisitions,
    })
}

fn publications_of(list: Option<&Value>, base: &Url) -> Vec<Publication> {
    list.and_then(Value::as_array)
        .map(|a| a.iter().filter_map(|p| publication_of(p, base)).collect())
        .unwrap_or_default()
}

fn parse_json(v: &Value, base: &Url) -> Feed {
    let mut feed = Feed {
        title: v.pointer("/metadata/title").and_then(str_of).unwrap_or_default(),
        navigation: nav_of(v.get("navigation"), base),
        publications: publications_of(v.get("publications"), base),
        ..Feed::default()
    };
    let mut search = SearchParts::new();
    for l in v.get("links").and_then(Value::as_array).into_iter().flatten() {
        let Some(href) = l.get("href").and_then(Value::as_str) else {
            continue;
        };
        let kind = l.get("type").and_then(Value::as_str).unwrap_or("");
        for rel in rels(l) {
            match rel.as_str() {
                "next" => feed.next = feed.next.take().or_else(|| link_href(l, base)),
                "previous" | "prev" => feed.previous = feed.previous.take().or_else(|| link_href(l, base)),
                "search" => search.offer(href, kind, base),
                _ => {}
            }
        }
    }
    feed.search = search.finish();
    for g in v.get("groups").and_then(Value::as_array).into_iter().flatten() {
        feed.groups.push(Group {
            title: g.pointer("/metadata/title").and_then(str_of).unwrap_or_default(),
            href: g
                .get("links")
                .and_then(Value::as_array)
                .and_then(|a| a.iter().find(|l| rels(l).iter().any(|r| r == "self")))
                .and_then(|l| link_href(l, base)),
            navigation: nav_of(g.get("navigation"), base),
            publications: publications_of(g.get("publications"), base),
        });
    }
    feed
}

#[cfg(test)]
mod tests {
    use super::*;

    const DIR: &str = "../../../../contracts/fixtures/novels/opds/";

    fn read(name: &str) -> Vec<u8> {
        std::fs::read(format!("{DIR}{name}")).unwrap_or_else(|e| panic!("{name}: {e}"))
    }

    fn expected(name: &str) -> (String, Value) {
        let v: Value = serde_json::from_slice(&read(name)).unwrap();
        (v["fetchedFrom"].as_str().unwrap().to_string(), v)
    }

    fn check(feed_file: &str, expected_file: &str) {
        let (from, want) = expected(expected_file);
        let feed = parse_feed(&read(feed_file), &from).unwrap();
        assert_eq!(serde_json::to_value(&feed).unwrap(), want["feed"], "{feed_file}");
    }

    #[test]
    fn atom_navigation_feed() {
        check("opds1-root.xml", "opds1-root.expected.json");
    }

    #[test]
    fn atom_acquisition_feed_with_paging() {
        check("opds1-new.xml", "opds1-new.expected.json");
    }

    #[test]
    fn atom_search_results() {
        check("opds1-search-results.xml", "opds1-search-results.expected.json");
    }

    #[test]
    fn json_catalog_with_groups() {
        check("opds2-catalog.json", "opds2-catalog.expected.json");
    }

    #[test]
    fn json_publications_with_paging() {
        check("opds2-publications.json", "opds2-publications.expected.json");
    }

    #[test]
    fn opensearch_description_and_expansion() {
        let (from, want) = expected("opds1-search.expected.json");
        let template = parse_opensearch(&read("opds1-search.xml"), &from).unwrap();
        assert_eq!(template, want["template"]);
        for case in want["expansions"].as_array().unwrap() {
            assert_eq!(
                expand_template(
                    case["template"].as_str().unwrap(),
                    case["terms"].as_str().unwrap(),
                    case["page"].as_u64().unwrap() as u32
                ),
                case["url"].as_str().unwrap(),
                "{case}"
            );
        }
    }

    #[test]
    fn urls_resolve_like_the_fixture_says() {
        let v: Value = serde_json::from_slice(&read("resolve.json")).unwrap();
        for case in v["cases"].as_array().unwrap() {
            assert_eq!(
                resolve(case["base"].as_str().unwrap(), case["href"].as_str().unwrap()).as_deref(),
                case["resolved"].as_str(),
                "{case}"
            );
        }
    }

    #[test]
    fn basic_auth_headers() {
        let v: Value = serde_json::from_slice(&read("basic-auth.json")).unwrap();
        for case in v["cases"].as_array().unwrap() {
            assert_eq!(
                basic_auth_header(case["user"].as_str().unwrap(), case["password"].as_str().unwrap()).as_deref(),
                case["header"].as_str(),
                "{case}"
            );
        }
    }

    #[test]
    fn what_is_not_a_catalog() {
        assert_eq!(
            parse_feed(b"<html><body>Sign in</body></html>", "https://a.example/"),
            Err(OpdsError::NotAFeed)
        );
        assert_eq!(
            parse_feed(b"plain text", "https://a.example/"),
            Err(OpdsError::NotAFeed)
        );
        assert!(matches!(
            parse_feed(b"{ not json", "https://a.example/"),
            Err(OpdsError::Invalid(_))
        ));
        assert!(matches!(parse_feed(b"{}", "nonsense"), Err(OpdsError::Invalid(_))));
    }

    #[test]
    fn a_byte_order_mark_is_fine() {
        let mut body = vec![0xEF, 0xBB, 0xBF];
        body.extend_from_slice(&read("opds1-root.xml"));
        assert_eq!(
            parse_feed(&body, "https://books.example/opds/").unwrap().title,
            "Example Library"
        );
    }

    #[test]
    fn the_download_choice() {
        let a = |href: &str, t: &str| Acquisition {
            href: href.into(),
            media_type: t.into(),
        };
        let list = vec![
            a("https://x.example/1.pdf", "application/pdf"),
            a("https://x.example/1.epub.noimages", "application/epub+zip"),
            a("https://x.example/1.kepub", "application/kepub+zip"),
            a("https://x.example/1.epub3.images", "application/epub+zip"),
            a("https://x.example/1.epub.images", "application/epub+zip"),
        ];
        let (pick, format) = pick_acquisition(&list).unwrap();
        assert_eq!(pick.href, "https://x.example/1.epub3.images");
        assert_eq!(format, BookFormat::Epub);
        let (pick, format) = pick_acquisition(&list[..3]).unwrap();
        assert_eq!(pick.href, "https://x.example/1.epub.noimages");
        assert_eq!(format, BookFormat::Epub);
        let pair = [list[0].clone(), list[2].clone()];
        let (pick, format) = pick_acquisition(&pair).unwrap();
        assert_eq!(pick.href, "https://x.example/1.pdf");
        assert_eq!(format, BookFormat::Pdf);
        assert!(pick_acquisition(&list[2..3]).is_none());
        let typed = a("https://x.example/b", "Application/EPUB+zip; charset=binary");
        assert_eq!(pick_acquisition(&[typed]).unwrap().1, BookFormat::Epub);
    }
}
