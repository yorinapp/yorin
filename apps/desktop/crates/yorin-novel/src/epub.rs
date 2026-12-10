//! EPUB parsing (`contracts/fixtures/novels/epub/*.expected.json`): zip, `META-INF/container.xml`, the OPF (metadata,
//! manifest, spine, cover), the table of contents from `nav.xhtml` (EPUB 3) or the NCX (EPUB 2), the chapter list,
//! and resources by href for the reader's custom protocol. All hrefs are zip paths: resolved against the file that
//! holds them, `..` folded, percent-decoded (TOC hrefs keep their `#fragment`).

use std::{
    fs::File,
    io::{Read, Seek},
    path::Path,
    sync::Mutex,
};

use quick_xml::{events::Event, Reader};
use serde::Serialize;
use sha2::{Digest, Sha256};
use zip::ZipArchive;

use crate::{ids::hex, NovelError};

/// What the apps need from a book without a web view.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EpubInfo {
    pub package: Package,
    pub metadata: Metadata,
    /// The zip path of the cover image.
    pub cover: Option<String>,
    pub spine: Vec<SpineItem>,
    pub toc: Vec<TocEntry>,
    /// The linear spine items as `novel_chapter` rows.
    pub chapters: Vec<Chapter>,
    /// zip path to media type, for every manifest item.
    #[serde(skip)]
    pub media_types: Vec<(String, String)>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Package {
    /// The OPF's zip path.
    pub path: String,
    pub version: String,
    /// `nav`, `ncx` or `none`.
    pub toc_source: String,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Metadata {
    pub title: Option<String>,
    pub author: Option<String>,
    pub language: Option<String>,
    pub identifier: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct SpineItem {
    pub idref: String,
    pub href: String,
    pub linear: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct TocEntry {
    pub title: String,
    pub href: String,
    pub level: u32,
    pub children: Vec<TocEntry>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Chapter {
    pub number: u32,
    pub name: String,
    pub href: String,
    pub volume: Option<String>,
}

/// An open book: its parsed info plus the zip for resources.
pub struct Epub<R: Read + Seek> {
    pub info: EpubInfo,
    archive: Mutex<ZipArchive<R>>,
}

pub type EpubFile = Epub<File>;

impl EpubFile {
    pub fn open(path: impl AsRef<Path>) -> Result<EpubFile, NovelError> {
        Epub::new(File::open(path).map_err(|e| NovelError::Io(e.to_string()))?)
    }
}

impl<R: Read + Seek> Epub<R> {
    pub fn new(reader: R) -> Result<Self, NovelError> {
        let mut archive = ZipArchive::new(reader).map_err(|e| NovelError::Epub(e.to_string()))?;
        let info = parse(&mut archive)?;
        Ok(Self {
            info,
            archive: Mutex::new(archive),
        })
    }

    /// The bytes and media type of a zip path (what the reader's protocol serves). `href` may be percent-encoded
    /// and carry a fragment or query.
    pub fn resource(&self, href: &str) -> Result<(Vec<u8>, String), NovelError> {
        let path = clean_path(href);
        let mut archive = self.archive.lock().unwrap_or_else(|e| e.into_inner());
        let data = read_entry(&mut archive, &path)?;
        let media = self
            .info
            .media_types
            .iter()
            .find(|(p, _)| *p == path)
            .map(|(_, m)| m.clone())
            .unwrap_or_else(|| guess_media_type(&path).to_string());
        Ok((data, media))
    }

    /// The book's own CSS for a chapter: the `<style>` blocks and the stylesheets the chapter links, in order
    /// (what the reader's `open.css` takes when "publisher styles" is on). At most 512 KiB; missing sheets are skipped.
    pub fn chapter_css(&self, chapter_href: &str, html: &str) -> String {
        const MAX: usize = 512 * 1024;
        let base = clean_path(chapter_href);
        let mut out = String::new();
        for source in css_sources(html) {
            let css = match source {
                CssSource::Inline(css) => css,
                CssSource::Link(href) => match self.resource(&resolve(&base, &href)) {
                    Ok((bytes, _)) => String::from_utf8_lossy(&bytes).into_owned(),
                    Err(_) => continue,
                },
            };
            if out.len() + css.len() > MAX {
                break;
            }
            out.push_str(&css);
            out.push('\n');
        }
        out
    }

    /// The cover image, if the book has one.
    pub fn cover(&self) -> Option<(Vec<u8>, String)> {
        self.resource(self.info.cover.as_deref()?).ok()
    }
}

/// `sha256:<hex>` of a file, streamed: the entry url of a local book.
pub fn file_url(path: impl AsRef<Path>) -> Result<String, NovelError> {
    let mut file = File::open(path).map_err(|e| NovelError::Io(e.to_string()))?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buffer).map_err(|e| NovelError::Io(e.to_string()))?;
        if n == 0 {
            break;
        }
        hasher.update(&buffer[..n]);
    }
    Ok(format!("sha256:{}", hex(&hasher.finalize())))
}

// ── Paths ─────────────────────────────────────────────────────────────────────────────────────

pub fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = ((bytes[i + 1] as char).to_digit(16), (bytes[i + 2] as char).to_digit(16)) {
                out.push((hi * 16 + lo) as u8);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Folds `.` and `..`, drops a leading `/`.
fn fold(path: &str) -> String {
    let mut parts: Vec<&str> = vec![];
    for part in path.split('/') {
        match part {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            p => parts.push(p),
        }
    }
    parts.join("/")
}

/// A zip path from an href without its fragment or query.
/// A chapter's style source: a `<style>` block's text or a linked stylesheet's href (relative links only).
#[derive(Debug, PartialEq, Eq)]
enum CssSource {
    Inline(String),
    Link(String),
}

/// The `<style>` blocks and `<link rel="stylesheet">` hrefs of a chapter, in document order.
fn css_sources(html: &str) -> Vec<CssSource> {
    let lower = html.to_ascii_lowercase();
    let mut found: Vec<(usize, CssSource)> = Vec::new();
    let mut at = 0;
    while let Some(i) = lower[at..].find("<style") {
        let start = at + i;
        let Some(open_end) = lower[start..].find('>') else {
            break;
        };
        let body = start + open_end + 1;
        let Some(end) = lower[body..].find("</style") else {
            break;
        };
        found.push((start, CssSource::Inline(html[body..body + end].to_string())));
        at = body + end;
    }
    at = 0;
    while let Some(i) = lower[at..].find("<link") {
        let start = at + i;
        let Some(tag_end) = lower[start..].find('>') else { break };
        let tag = &html[start..start + tag_end];
        at = start + tag_end;
        let attr = |name: &str| -> Option<String> {
            let k = tag.to_ascii_lowercase().find(&format!("{name}="))? + name.len() + 1;
            let rest = &tag[k..];
            let q = rest.chars().next().filter(|c| *c == '"' || *c == '\'')?;
            let end = rest[1..].find(q)?;
            Some(rest[1..1 + end].to_string())
        };
        if !attr("rel").is_some_and(|r| r.to_ascii_lowercase().contains("stylesheet")) {
            continue;
        }
        match attr("href") {
            Some(h) if !h.contains("://") && !h.starts_with("data:") && !h.starts_with("//") => {
                found.push((start, CssSource::Link(h)));
            }
            _ => {}
        }
    }
    found.sort_by_key(|(at, _)| *at);
    found.into_iter().map(|(_, s)| s).collect()
}

fn clean_path(href: &str) -> String {
    let no_fragment = href.split('#').next().unwrap_or("");
    let no_query = no_fragment.split('?').next().unwrap_or("");
    fold(&percent_decode(no_query))
}

fn dir_of(path: &str) -> &str {
    path.rsplit_once('/').map(|(d, _)| d).unwrap_or("")
}

/// Resolves `href` (percent-encoded, maybe with a fragment) against the file at zip path `base`. The fragment stays.
fn resolve(base: &str, href: &str) -> String {
    let (file, fragment) = match href.split_once('#') {
        Some((f, frag)) => (f, Some(frag)),
        None => (href, None),
    };
    let path = if file.is_empty() {
        base.to_string()
    } else if file.starts_with('/') {
        fold(&percent_decode(file))
    } else {
        fold(&format!("{}/{}", dir_of(base), percent_decode(file)))
    };
    match fragment {
        Some(f) => format!("{path}#{f}"),
        None => path,
    }
}

fn without_fragment(href: &str) -> &str {
    href.split('#').next().unwrap_or(href)
}

fn read_entry<R: Read + Seek>(archive: &mut ZipArchive<R>, path: &str) -> Result<Vec<u8>, NovelError> {
    let index = archive.index_for_name(path).or_else(|| {
        (0..archive.len()).find(|&i| {
            archive
                .name_for_index(i)
                .is_some_and(|n| n.is_ok_and(|n| n.eq_ignore_ascii_case(path)))
        })
    });
    let index = index.ok_or_else(|| NovelError::Epub(format!("{path} is not in the book")))?;
    let mut file = archive.by_index(index).map_err(|e| NovelError::Epub(e.to_string()))?;
    let mut data = Vec::with_capacity(file.size().min(64 * 1024 * 1024) as usize);
    file.read_to_end(&mut data)
        .map_err(|e| NovelError::Epub(e.to_string()))?;
    Ok(data)
}

fn guess_media_type(path: &str) -> &'static str {
    match path.rsplit('.').next().map(str::to_ascii_lowercase).as_deref() {
        Some("xhtml") | Some("xht") => "application/xhtml+xml",
        Some("html") | Some("htm") => "text/html",
        Some("css") => "text/css",
        Some("png") => "image/png",
        Some("jpg") | Some("jpeg") => "image/jpeg",
        Some("gif") => "image/gif",
        Some("svg") => "image/svg+xml",
        Some("webp") => "image/webp",
        Some("ttf") => "font/ttf",
        Some("otf") => "font/otf",
        Some("woff") => "font/woff",
        Some("woff2") => "font/woff2",
        Some("ncx") => "application/x-dtbncx+xml",
        Some("mp3") => "audio/mpeg",
        _ => "application/octet-stream",
    }
}

// ── A small XML tree (names without namespace prefixes) ────────────────────────────────────────

#[derive(Debug, Default)]
struct Node {
    /// The local name.
    name: String,
    /// `(full name, value)`.
    attrs: Vec<(String, String)>,
    children: Vec<Node>,
    /// Text directly inside, entities resolved.
    text: String,
    /// All descendant text in document order.
    all_text: String,
}

impl Node {
    /// An attribute by full name (`epub:type`) or, failing that, by local name (`type`).
    fn attr(&self, name: &str) -> Option<&str> {
        self.attrs
            .iter()
            .find(|(k, _)| k == name)
            .or_else(|| self.attrs.iter().find(|(k, _)| k.rsplit(':').next() == Some(name)))
            .map(|(_, v)| v.as_str())
    }

    fn elements<'a>(&'a self, name: &'a str) -> impl Iterator<Item = &'a Node> {
        self.children.iter().filter(move |c| c.name == name)
    }

    fn first<'a>(&'a self, name: &'a str) -> Option<&'a Node> {
        self.elements(name).next()
    }

    /// Every descendant named `name`, depth first.
    fn descendants<'a>(&'a self, name: &str, out: &mut Vec<&'a Node>) {
        for child in &self.children {
            if child.name == name {
                out.push(child);
            }
            child.descendants(name, out);
        }
    }

    fn collapsed_text(&self) -> String {
        self.all_text.split_whitespace().collect::<Vec<_>>().join(" ")
    }
}

fn local(name: &str) -> String {
    name.rsplit(':').next().unwrap_or("").to_string()
}

fn node_from(e: &quick_xml::events::BytesStart<'_>) -> Node {
    let attrs = e
        .attributes()
        .filter_map(Result::ok)
        .map(|a| {
            (
                a.key.as_ref().to_string(),
                a.normalized_value(quick_xml::XmlVersion::Implicit1_0)
                    .map(|v| v.into_owned())
                    .unwrap_or_default(),
            )
        })
        .collect();
    Node {
        name: local(e.name().as_ref()),
        attrs,
        ..Node::default()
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

fn parse_xml(data: &[u8]) -> Result<Node, String> {
    let text = String::from_utf8_lossy(data);
    let text = text.trim_start_matches('\u{feff}');
    let mut reader = Reader::from_str(text);
    let mut stack: Vec<Node> = vec![Node::default()];
    let add_text = |stack: &mut Vec<Node>, s: &str| {
        if let Some(top) = stack.last_mut() {
            top.text.push_str(s);
        }
        for n in stack.iter_mut() {
            n.all_text.push_str(s);
        }
    };
    loop {
        match reader.read_event().map_err(|e| e.to_string())? {
            Event::Start(e) => stack.push(node_from(&e)),
            Event::Empty(e) => {
                let node = node_from(&e);
                if let Some(top) = stack.last_mut() {
                    top.children.push(node);
                }
            }
            Event::End(_) => {
                if stack.len() > 1 {
                    let node = stack.pop().unwrap_or_default();
                    if let Some(top) = stack.last_mut() {
                        top.children.push(node);
                    }
                }
            }
            Event::Text(t) => add_text(&mut stack, &t.xml10_content()),
            Event::CData(t) => add_text(&mut stack, &t.xml10_content()),
            Event::GeneralRef(r) => {
                if let Ok(Some(c)) = r.resolve_char_ref() {
                    add_text(&mut stack, &c.to_string());
                } else if let Some(s) = entity_text(&r.xml10_content()) {
                    add_text(&mut stack, s);
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    while stack.len() > 1 {
        let node = stack.pop().unwrap_or_default();
        if let Some(top) = stack.last_mut() {
            top.children.push(node);
        }
    }
    let root = stack.pop().unwrap_or_default();
    root.children
        .into_iter()
        .next()
        .ok_or_else(|| "empty document".to_string())
}

fn read_xml<R: Read + Seek>(archive: &mut ZipArchive<R>, path: &str) -> Result<Node, NovelError> {
    let data = read_entry(archive, path)?;
    parse_xml(&data).map_err(|e| NovelError::Epub(format!("{path}: {e}")))
}

// ── The book ──────────────────────────────────────────────────────────────────────────────────

struct ManifestItem {
    id: String,
    path: String,
    media_type: String,
    properties: Vec<String>,
}

fn parse<R: Read + Seek>(archive: &mut ZipArchive<R>) -> Result<EpubInfo, NovelError> {
    let container = read_xml(archive, "META-INF/container.xml")?;
    let mut roots = vec![];
    container.descendants("rootfile", &mut roots);
    let opf_path = roots
        .iter()
        .find_map(|r| r.attr("full-path"))
        .map(|p| fold(&percent_decode(p)))
        .ok_or_else(|| NovelError::Epub("container.xml names no package".into()))?;
    let opf = read_xml(archive, &opf_path)?;
    let version = opf.attr("version").unwrap_or("2.0").to_string();

    let manifest: Vec<ManifestItem> = opf
        .first("manifest")
        .map(|m| {
            m.elements("item")
                .filter_map(|i| {
                    Some(ManifestItem {
                        id: i.attr("id")?.to_string(),
                        path: clean_path(&resolve(&opf_path, i.attr("href")?)),
                        media_type: i.attr("media-type").unwrap_or("").to_string(),
                        properties: i
                            .attr("properties")
                            .unwrap_or("")
                            .split_whitespace()
                            .map(String::from)
                            .collect(),
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    let item = |id: &str| manifest.iter().find(|m| m.id == id);

    let metadata = parse_metadata(&opf);

    let cover = manifest
        .iter()
        .find(|m| m.properties.iter().any(|p| p == "cover-image"))
        .or_else(|| {
            let id = opf
                .first("metadata")?
                .elements("meta")
                .find(|m| m.attr("name") == Some("cover"))?
                .attr("content")?;
            item(id)
        })
        .map(|m| m.path.clone());

    let spine_node = opf.first("spine");
    let spine: Vec<SpineItem> = spine_node
        .map(|s| {
            s.elements("itemref")
                .filter_map(|r| {
                    let idref = r.attr("idref")?;
                    Some(SpineItem {
                        idref: idref.to_string(),
                        href: item(idref)?.path.clone(),
                        linear: r.attr("linear").map(|l| !l.eq_ignore_ascii_case("no")).unwrap_or(true),
                    })
                })
                .collect()
        })
        .unwrap_or_default();

    // The TOC: the EPUB 3 nav, else the NCX.
    let mut toc_source = "none";
    let mut toc: Vec<TocEntry> = vec![];
    if let Some(nav) = manifest.iter().find(|m| m.properties.iter().any(|p| p == "nav")) {
        if let Ok(doc) = read_xml(archive, &nav.path) {
            if let Some(entries) = parse_nav(&doc, &nav.path) {
                toc = entries;
                toc_source = "nav";
            }
        }
    }
    if toc_source == "none" {
        let ncx = spine_node
            .and_then(|s| s.attr("toc"))
            .and_then(item)
            .or_else(|| manifest.iter().find(|m| m.media_type == "application/x-dtbncx+xml"));
        if let Some(ncx) = ncx {
            if let Ok(doc) = read_xml(archive, &ncx.path) {
                if let Some(map) = doc.first("navMap") {
                    toc = ncx_points(map, &ncx.path, 1);
                    toc_source = "ncx";
                }
            }
        }
    }

    let chapters = build_chapters(archive, &spine, &toc);
    let media_types = manifest
        .iter()
        .map(|m| (m.path.clone(), m.media_type.clone()))
        .collect();
    Ok(EpubInfo {
        package: Package {
            path: opf_path,
            version,
            toc_source: toc_source.to_string(),
        },
        metadata,
        cover,
        spine,
        toc,
        chapters,
        media_types,
    })
}

fn parse_metadata(opf: &Node) -> Metadata {
    let none = Metadata {
        title: None,
        author: None,
        language: None,
        identifier: None,
    };
    let Some(meta) = opf.first("metadata") else {
        return none;
    };
    let text = |n: &Node| {
        let t = n.collapsed_text();
        (!t.is_empty()).then_some(t)
    };
    // `<meta refines="#id" property="...">value</meta>`
    let refined = |id: Option<&str>, property: &str| -> Option<String> {
        let id = id?;
        meta.elements("meta")
            .find(|m| {
                m.attr("refines").map(|r| r.trim_start_matches('#')) == Some(id) && m.attr("property") == Some(property)
            })
            .and_then(text)
    };
    let titles: Vec<&Node> = meta.elements("title").collect();
    let title = titles
        .iter()
        .find(|t| refined(t.attr("id"), "title-type").as_deref() == Some("main"))
        .or(titles.first())
        .and_then(|t| text(t));
    let author = meta
        .elements("creator")
        .find(|c| {
            let role = c
                .attr("role")
                .map(str::to_string)
                .or_else(|| refined(c.attr("id"), "role"));
            role.map(|r| r.trim() == "aut").unwrap_or(true)
        })
        .and_then(text);
    let language = meta.elements("language").next().and_then(text);
    let unique = opf.attr("unique-identifier");
    let identifiers: Vec<&Node> = meta.elements("identifier").collect();
    let identifier = identifiers
        .iter()
        .find(|i| unique.is_some() && i.attr("id") == unique)
        .or(identifiers.first())
        .and_then(|i| text(i));
    Metadata {
        title,
        author,
        language,
        identifier,
    }
}

/// The `nav epub:type="toc"` as a tree; `None` when the document has none.
fn parse_nav(doc: &Node, path: &str) -> Option<Vec<TocEntry>> {
    let mut navs = vec![];
    doc.descendants("nav", &mut navs);
    let nav = navs
        .into_iter()
        .find(|n| n.attr("type").is_some_and(|t| t.split_whitespace().any(|w| w == "toc")))?;
    Some(nav.first("ol").map(|ol| nav_list(ol, path, 1)).unwrap_or_default())
}

fn nav_list(ol: &Node, path: &str, level: u32) -> Vec<TocEntry> {
    ol.elements("li")
        .filter_map(|li| {
            let label = li.first("a").or_else(|| li.first("span"))?;
            let title = label.collapsed_text();
            let href = if label.name == "a" {
                label.attr("href").map(|h| resolve(path, h)).unwrap_or_default()
            } else {
                String::new()
            };
            let children = li.first("ol").map(|o| nav_list(o, path, level + 1)).unwrap_or_default();
            Some(TocEntry {
                title,
                href,
                level,
                children,
            })
        })
        .collect()
}

fn ncx_points(parent: &Node, path: &str, level: u32) -> Vec<TocEntry> {
    parent
        .elements("navPoint")
        .map(|p| TocEntry {
            title: p.first("navLabel").map(Node::collapsed_text).unwrap_or_default(),
            href: p
                .first("content")
                .and_then(|c| c.attr("src"))
                .map(|s| resolve(path, s))
                .unwrap_or_default(),
            level,
            children: ncx_points(p, path, level + 1),
        })
        .collect()
}

/// The first TOC entry (depth first) for each file, with the volume it belongs to.
fn toc_lookup<'a>(
    entries: &'a [TocEntry],
    volume: Option<&'a str>,
    out: &mut Vec<(&'a str, &'a str, Option<&'a str>)>,
) {
    for entry in entries {
        let own_volume = if entry.level == 1 && !entry.children.is_empty() {
            Some(entry.title.as_str())
        } else if entry.level == 1 {
            None
        } else {
            volume
        };
        if !entry.href.is_empty() {
            out.push((without_fragment(&entry.href), entry.title.as_str(), own_volume));
        }
        toc_lookup(&entry.children, own_volume, out);
    }
}

fn build_chapters<R: Read + Seek>(archive: &mut ZipArchive<R>, spine: &[SpineItem], toc: &[TocEntry]) -> Vec<Chapter> {
    let mut lookup = vec![];
    toc_lookup(toc, None, &mut lookup);
    spine
        .iter()
        .filter(|s| s.linear)
        .enumerate()
        .map(|(i, item)| {
            let hit = lookup.iter().find(|(href, _, _)| *href == item.href);
            let name = match hit {
                Some((_, title, _)) if !title.is_empty() => title.to_string(),
                _ => document_title(archive, &item.href).unwrap_or_else(|| file_stem(&item.href)),
            };
            Chapter {
                number: i as u32 + 1,
                name,
                href: item.href.clone(),
                volume: hit.and_then(|(_, _, v)| v.map(String::from)),
            }
        })
        .collect()
}

fn document_title<R: Read + Seek>(archive: &mut ZipArchive<R>, path: &str) -> Option<String> {
    let doc = read_xml(archive, path).ok()?;
    let mut titles = vec![];
    doc.descendants("title", &mut titles);
    titles.first().map(|t| t.collapsed_text()).filter(|t| !t.is_empty())
}

fn file_stem(path: &str) -> String {
    let name = path.rsplit('/').next().unwrap_or(path);
    name.rsplit_once('.').map(|(s, _)| s).unwrap_or(name).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    const DIR: &str = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/novels/epub/"
    );

    fn open(name: &str) -> EpubFile {
        EpubFile::open(format!("{DIR}{name}.epub")).unwrap()
    }

    fn expected(name: &str) -> Value {
        let mut v: Value =
            serde_json::from_str(&std::fs::read_to_string(format!("{DIR}{name}.expected.json")).unwrap()).unwrap();
        v.as_object_mut().unwrap().remove("file");
        v
    }

    #[test]
    fn a_chapters_styles_are_found_in_order() {
        let html = r#"<html><head><link rel="stylesheet" type="text/css" href="../css/book.css"/>
            <STYLE>p { text-indent: 1em }</STYLE><link rel="icon" href="x.png"/>
            <link href="https://site.example/a.css" rel="stylesheet"/></head><body/></html>"#;
        assert_eq!(
            css_sources(html),
            vec![
                CssSource::Link("../css/book.css".into()),
                CssSource::Inline("p { text-indent: 1em }".into())
            ]
        );
        assert!(css_sources("<p>no styles</p>").is_empty());
    }

    #[test]
    fn epub2_ncx_matches_the_fixture() {
        let book = open("epub2-ncx");
        assert_eq!(serde_json::to_value(&book.info).unwrap(), expected("epub2-ncx"));
    }

    #[test]
    fn epub3_nav_matches_the_fixture() {
        let book = open("epub3-nav");
        assert_eq!(serde_json::to_value(&book.info).unwrap(), expected("epub3-nav"));
    }

    #[test]
    fn resources_are_read_by_href() {
        let book = open("epub3-nav");
        let (cover, media) = book.cover().unwrap();
        assert!(cover.starts_with(b"\x89PNG"));
        assert_eq!(media, "image/png");
        // As a chapter links its image: relative, percent-encoded or with a fragment all resolve to a zip path.
        let (map, _) = book.resource("EPUB/text/../images/map.png").unwrap();
        assert!(map.starts_with(b"\x89PNG"));
        let (chapter, media) = book.resource("EPUB/text/v2c1.xhtml#x").unwrap();
        assert_eq!(media, "application/xhtml+xml");
        assert!(String::from_utf8(chapter).unwrap().contains("<ruby"));
        assert!(book.resource("EPUB/missing.xhtml").is_err());
    }

    #[test]
    fn file_url_is_the_ids_fixture_hash() {
        assert_eq!(
            file_url(format!("{DIR}epub2-ncx.epub")).unwrap(),
            "sha256:d9cb246e72c95cdc369e86d03c25f0f29d2eb26a8bd6868c206392435410eff4"
        );
    }

    #[test]
    fn rejects_other_files() {
        assert!(Epub::new(std::io::Cursor::new(b"not a zip".to_vec())).is_err());
    }

    #[test]
    fn paths() {
        assert_eq!(
            resolve("EPUB/package.opf", "text/a%20b.xhtml#x"),
            "EPUB/text/a b.xhtml#x"
        );
        assert_eq!(resolve("EPUB/text/a.xhtml", "../images/m.png"), "EPUB/images/m.png");
        assert_eq!(resolve("OEBPS/toc.ncx", "ch.xhtml"), "OEBPS/ch.xhtml");
        assert_eq!(resolve("nav.xhtml", "ch.xhtml"), "ch.xhtml");
    }
}
