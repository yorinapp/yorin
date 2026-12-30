//! What the app does with the plugin engine, the EPUB parser and the database together (no Tauri in it, so it is
//! tested here): the database-backed repo list and plugin storage, a novel's details and chapter refresh, the text
//! of a chapter (a download, the plugin, or an EPUB spine item), chapter downloads on disk, and importing an EPUB.

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use chrono::{NaiveDate, NaiveDateTime};
use sha2::{Digest, Sha256};
use yorin_db::{
    novels::{self as db, NewChapter, NewNovel, NovelDetails, NovelKind, NovelRow},
    rusqlite::Connection,
};

use crate::{
    contents,
    epub::EpubFile,
    ids::{hex, local_source_id},
    manager::{Installed, Manager, RepoRecord, RepoStore},
    opds::BookFormat,
    ChapterItem, NovelError, NovelItem, PluginStorage, SourceNovel,
};

pub type Db = Arc<Mutex<Connection>>;

fn lock(db: &Db) -> std::sync::MutexGuard<'_, Connection> {
    db.lock().unwrap_or_else(|e| e.into_inner())
}

fn dberr(e: yorin_db::Error) -> NovelError {
    NovelError::Io(format!("database: {e}"))
}

fn ioerr(e: std::io::Error) -> NovelError {
    NovelError::Io(e.to_string())
}

// ── Database-backed stores ────────────────────────────────────────────────────────────────────

/// `novel_source_repo` for the plugin manager.
pub struct DbRepoStore(pub Db);

impl RepoStore for DbRepoStore {
    fn repos(&self) -> Vec<RepoRecord> {
        db::source_repos(&lock(&self.0))
            .unwrap_or_default()
            .into_iter()
            .map(|r| RepoRecord {
                url: r.url,
                name: r.name,
                kind: r.kind,
            })
            .collect()
    }
    fn save_repo(&self, record: &RepoRecord) {
        let _ = db::save_source_repo(&lock(&self.0), &record.url, &record.name, &record.kind);
    }
    fn remove_repo(&self, url: &str) {
        let _ = db::remove_source_repo(&lock(&self.0), url);
    }
}

/// `desktop_novel_plugin_storage` for `@libs/storage`.
pub struct DbStorage(pub Db);

impl PluginStorage for DbStorage {
    fn get(&self, plugin_id: &str, key: &str) -> Option<String> {
        db::storage_get(&lock(&self.0), plugin_id, key).ok().flatten()
    }
    fn set(&self, plugin_id: &str, key: &str, json: &str) {
        let _ = db::storage_set(&lock(&self.0), plugin_id, key, json);
    }
    fn remove(&self, plugin_id: &str, key: &str) {
        let _ = db::storage_remove(&lock(&self.0), plugin_id, key);
    }
    fn keys(&self, plugin_id: &str) -> Vec<String> {
        db::storage_keys(&lock(&self.0), plugin_id).unwrap_or_default()
    }
    fn clear(&self, plugin_id: &str) {
        let _ = db::storage_clear(&lock(&self.0), plugin_id);
    }
}

// ── Mapping what a plugin returns ─────────────────────────────────────────────────────────────

/// LNReader's `NovelStatus` strings as the Tachiyomi numbers the tables use.
pub fn status_number(status: &str) -> Option<i64> {
    Some(match status.trim().to_ascii_lowercase().as_str() {
        "ongoing" => 1,
        "completed" => 2,
        "licensed" => 3,
        "publishing finished" => 4,
        "cancelled" | "canceled" => 5,
        "on hiatus" | "hiatus" => 6,
        _ => return None,
    })
}

/// The number after one of `words` ("Vol. 3", "chapter 12.5"), when the word stands alone.
fn number_after(text: &str, words: &[&str]) -> Option<f64> {
    let lower = text.to_ascii_lowercase();
    for word in words {
        let mut from = 0;
        while let Some(i) = lower[from..].find(word) {
            let start = from + i;
            from = start + word.len();
            if start > 0 && lower.as_bytes()[start - 1].is_ascii_alphanumeric() {
                continue;
            }
            let rest = lower[from..].trim_start_matches(['.', ':', '#', ' ', '\t', '-']);
            let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
            if digits.is_empty() {
                continue;
            }
            let tail = &rest[digits.len()..];
            let fraction: String = tail
                .strip_prefix('.')
                .map(|t| t.chars().take_while(|c| c.is_ascii_digit()).collect())
                .unwrap_or_default();
            let text = if fraction.is_empty() {
                digits
            } else {
                format!("{digits}.{fraction}")
            };
            if let Ok(n) = text.parse() {
                return Some(n);
            }
        }
    }
    None
}

/// The volume a plugin puts in a chapter's name ("Vol. 3 Ch. 12"), or -1.
pub fn volume_of(name: &str) -> f64 {
    number_after(name, &["volume", "vol"]).unwrap_or(-1.0)
}

/// The chapter number: the plugin's own, else the one in the name, else -1.
pub fn number_of(item: &ChapterItem) -> f64 {
    item.chapter_number
        .filter(|n| n.is_finite())
        .or_else(|| number_after(&item.name, &["chapter", "ch"]))
        .unwrap_or(-1.0)
}

/// A plugin's `releaseTime` as epoch ms, or 0: RFC 3339, `YYYY-MM-DD[ HH:MM:SS]`, `Month D, YYYY`, or epoch
/// seconds/milliseconds.
pub fn parse_release(text: &str) -> i64 {
    let t = text.trim();
    if t.is_empty() {
        return 0;
    }
    if let Ok(d) = chrono::DateTime::parse_from_rfc3339(t) {
        return d.timestamp_millis();
    }
    for format in ["%Y-%m-%dT%H:%M:%S%.f", "%Y-%m-%d %H:%M:%S%.f", "%Y-%m-%d %H:%M"] {
        if let Ok(d) = NaiveDateTime::parse_from_str(t, format) {
            return d.and_utc().timestamp_millis();
        }
    }
    for format in ["%Y-%m-%d", "%Y/%m/%d", "%B %d, %Y", "%b %d, %Y", "%d %B %Y", "%d %b %Y"] {
        if let Ok(d) = NaiveDate::parse_from_str(t, format) {
            return d
                .and_hms_opt(0, 0, 0)
                .map(|d| d.and_utc().timestamp_millis())
                .unwrap_or(0);
        }
    }
    match t.parse::<i64>() {
        Ok(n) if n >= 100_000_000_000 => n,
        Ok(n) if n > 0 => n * 1000,
        _ => 0,
    }
}

/// `path` as an absolute URL against the plugin's site (`None` when `path` is empty or not a URL at all).
pub fn absolute(site: &str, path: &str) -> Option<String> {
    let path = path.trim();
    if path.is_empty() {
        return None;
    }
    if path.starts_with("data:") {
        return Some(path.to_string());
    }
    let base = url::Url::parse(&format!("{}/", site.trim_end_matches('/'))).ok()?;
    base.join(path).ok().map(|u| u.to_string())
}

pub fn chapters_of(items: &[ChapterItem]) -> Vec<NewChapter> {
    items
        .iter()
        .map(|c| NewChapter {
            url: c.path.clone(),
            name: c.name.clone(),
            number: number_of(c),
            volume: volume_of(&c.name),
            date_upload: c.release_time.as_deref().map(parse_release).unwrap_or(0),
        })
        .collect()
}

pub fn details_of(novel: &SourceNovel, site: &str) -> NovelDetails {
    let genres: Vec<String> = db::split_genres(novel.genres.as_deref());
    let text = |s: &Option<String>| s.as_ref().map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
    NovelDetails {
        title: Some(novel.name.clone()),
        author: text(&novel.author),
        artist: text(&novel.artist),
        description: text(&novel.summary),
        genres: (!genres.is_empty()).then_some(genres),
        status: novel.status.as_deref().and_then(status_number),
        cover_url: novel.cover.as_deref().and_then(|c| absolute(site, c)),
    }
}

/// A listing entry as a [`NewNovel`] (cover made absolute).
pub fn new_novel(item: &NovelItem, source_id: i64, site: &str) -> NewNovel {
    NewNovel {
        kind: NovelKind::Web,
        source_id,
        url: item.path.clone(),
        title: item.name.clone(),
        cover_url: item.cover.as_deref().and_then(|c| absolute(site, c)),
    }
}

// ── Details and chapters ──────────────────────────────────────────────────────────────────────

/// The most pages of a paged plugin one refresh reads.
const MAX_PAGES: u32 = 500;

#[derive(Debug, Clone, PartialEq)]
pub struct Refreshed {
    pub novel: NovelRow,
    /// New chapters (0 on a novel's first sync, where nothing counts as new).
    pub added: usize,
}

/// Whether a novel is a file on this computer rather than a plugin's: it has no `parseNovel` and never updates.
pub fn is_local(novel: &NovelRow) -> bool {
    novel.kind == NovelKind::Book || novel.file_path.is_some() || novel.source_id == local_source_id()
}

fn installed(manager: &Manager, source_id: i64) -> Result<Arc<Installed>, NovelError> {
    manager
        .get(source_id)
        .ok_or_else(|| NovelError::NotFound("This source is not installed.".into()))
}

/// Calls the plugin's `parseNovel` (and `parsePage` for paged plugins), stores the details and merges the chapters.
/// Books are returned as they are.
pub async fn refresh(db: &Db, manager: &Manager, novel_id: i64, now: i64) -> Result<Refreshed, NovelError> {
    let novel = db::novel(&lock(db), novel_id)
        .map_err(dberr)?
        .ok_or_else(|| NovelError::NotFound("This novel is not in the database.".into()))?;
    if is_local(&novel) {
        return Ok(Refreshed { novel, added: 0 });
    }
    let plugin = installed(manager, novel.source_id)?;
    let site = plugin.entry.site.clone();
    let source = plugin.engine.parse_novel(&novel.url).await?;
    let mut items = source.chapters.clone();
    if let Some(total) = source.total_pages.filter(|t| *t > 1) {
        for page in 2..=total.min(MAX_PAGES) {
            items.extend(plugin.engine.parse_page(&novel.url, &page.to_string()).await?);
        }
    }
    let details = details_of(&source, &site);
    let chapters = chapters_of(&items);
    let mut conn = lock(db);
    let updated = db::update_details(&conn, novel_id, &details, now)
        .map_err(dberr)?
        .unwrap_or(novel);
    let added = db::sync_chapters(&mut conn, novel_id, &chapters, now).map_err(dberr)?;
    Ok(Refreshed { novel: updated, added })
}

// ── Chapter text ──────────────────────────────────────────────────────────────────────────────

/// Where a chapter's text came from.
#[derive(Debug, Clone, PartialEq)]
pub enum TextSource {
    Download,
    Plugin,
    /// An EPUB spine item; `dir` is its zip directory (the base for its relative links and images).
    Epub {
        dir: String,
    },
}

#[derive(Debug, Clone, PartialEq)]
pub struct ChapterText {
    /// The chapter's HTML, as the source gave it (images not yet proxied).
    pub html: String,
    pub source: TextSource,
    /// The page the text came from, as a URL: the base for relative links and images (plugin chapters).
    pub page_url: Option<String>,
    /// An EPUB chapter's own CSS (`<style>` blocks and linked sheets); empty for any other source.
    pub css: String,
}

/// `<dir>/<source id>/<novel hash>/<chapter hash>.html`: where a chapter's download lives (the hashes are the first
/// 32 hex digits of the sha256 of the urls, so any url is a safe file name).
pub fn download_path(dir: &Path, source_id: i64, novel_url: &str, chapter_url: &str) -> PathBuf {
    let short = |s: &str| hex(&Sha256::digest(s.as_bytes()))[..32].to_string();
    dir.join(source_id.to_string())
        .join(short(novel_url))
        .join(format!("{}.html", short(chapter_url)))
}

/// The same path relative to the downloads directory (what the queue stores).
pub fn download_relative(source_id: i64, novel_url: &str, chapter_url: &str) -> String {
    download_path(Path::new(""), source_id, novel_url, chapter_url)
        .to_string_lossy()
        .replace('\\', "/")
}

fn load_pair(db: &Db, chapter_id: i64) -> Result<(NovelRow, db::ChapterRow), NovelError> {
    let conn = lock(db);
    let chapter = db::chapter(&conn, chapter_id)
        .map_err(dberr)?
        .ok_or_else(|| NovelError::NotFound("This chapter is not in the database.".into()))?;
    let novel = db::novel(&conn, chapter.novel_id)
        .map_err(dberr)?
        .ok_or_else(|| NovelError::NotFound("This novel is not in the database.".into()))?;
    Ok((novel, chapter))
}

fn utf8(bytes: Vec<u8>) -> String {
    match String::from_utf8(bytes) {
        Ok(s) => s,
        Err(e) => String::from_utf8_lossy(e.as_bytes()).into_owned(),
    }
}

/// The chapter's HTML: its download if there is one, else the plugin's `parseChapter`, else (a book) the EPUB spine
/// item. A book whose file is missing says so.
pub async fn chapter_text(
    db: &Db,
    manager: &Manager,
    downloads: &Path,
    chapter_id: i64,
) -> Result<ChapterText, NovelError> {
    let (novel, chapter) = load_pair(db, chapter_id)?;
    if is_local(&novel) {
        let path = novel
            .file_path
            .as_deref()
            .map(PathBuf::from)
            .filter(|p| p.is_file())
            .ok_or_else(|| NovelError::NotFound("File missing: import it again.".into()))?;
        let href = chapter.url.clone();
        return tokio::task::spawn_blocking(move || {
            let epub = EpubFile::open(path)?;
            let (bytes, _) = epub.resource(&href)?;
            let dir = href.rsplit_once('/').map(|(d, _)| d.to_string()).unwrap_or_default();
            let html = utf8(bytes);
            let css = epub.chapter_css(&href, &html);
            Ok(ChapterText {
                html,
                source: TextSource::Epub { dir },
                page_url: None,
                css,
            })
        })
        .await
        .map_err(|e| NovelError::Io(e.to_string()))?;
    }
    let file = download_path(downloads, novel.source_id, &novel.url, &chapter.url);
    let site = manager.get(novel.source_id).map(|p| p.entry.site.clone());
    let page_url = site.as_deref().and_then(|s| absolute(s, &chapter.url));
    if let Ok(bytes) = tokio::fs::read(&file).await {
        return Ok(ChapterText {
            html: utf8(bytes),
            source: TextSource::Download,
            page_url,
            css: String::new(),
        });
    }
    let html = installed(manager, novel.source_id)?
        .engine
        .parse_chapter(&chapter.url)
        .await?;
    Ok(ChapterText {
        html,
        source: TextSource::Plugin,
        page_url,
        css: String::new(),
    })
}

/// A book's table of contents: its EPUB's nav/NCX mapped to the spine chapter rows (a "Section n" spine when it has
/// none), with each entry's read state and word count. PDFs and other files have none: `Ok(None)`.
pub async fn book_contents(db: &Db, novel_id: i64) -> Result<Option<Vec<contents::Node>>, NovelError> {
    let (novel, rows) = {
        let conn = lock(db);
        let novel = db::novel(&conn, novel_id)
            .map_err(dberr)?
            .ok_or_else(|| NovelError::NotFound("This novel is not in the database.".into()))?;
        (novel, db::chapters(&conn, novel_id).map_err(dberr)?)
    };
    if !is_local(&novel) || is_pdf(&novel) {
        return Ok(None);
    }
    let path = novel
        .file_path
        .as_deref()
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .ok_or_else(|| NovelError::NotFound("File missing: import it again.".into()))?;
    tokio::task::spawn_blocking(move || {
        let outline = book_outline(&path)?;
        let (toc, words) = (&outline.0, &outline.1);
        let chapters: Vec<contents::ChapterRef> = rows
            .iter()
            .enumerate()
            .map(|(i, c)| contents::ChapterRef {
                id: c.id,
                url: c.url.clone(),
                read: c.read,
                progress: c.progress,
                number: i as u32 + 1,
                words: words.get(&c.url).copied().unwrap_or(0),
            })
            .collect();
        Ok(Some(contents::build(toc, &chapters)))
    })
    .await
    .map_err(|e| NovelError::Io(e.to_string()))?
}

type Outline = (Vec<crate::epub::TocEntry>, std::collections::HashMap<String, u32>);

/// A book file's TOC and per-item word counts, read once per file (size + modified time) and kept for the session:
/// counting words unzips every chapter, and the title page asks again whenever reading progress changes.
fn book_outline(path: &std::path::Path) -> Result<std::sync::Arc<Outline>, NovelError> {
    use std::collections::HashMap;
    use std::sync::{Arc, LazyLock, Mutex};
    type Key = (PathBuf, u64, Option<std::time::SystemTime>);
    static CACHE: LazyLock<Mutex<HashMap<Key, Arc<Outline>>>> = LazyLock::new(Default::default);
    let meta = std::fs::metadata(path).map_err(|e| NovelError::Io(e.to_string()))?;
    let key: Key = (path.to_path_buf(), meta.len(), meta.modified().ok());
    if let Some(hit) = CACHE.lock().unwrap_or_else(|e| e.into_inner()).get(&key) {
        return Ok(hit.clone());
    }
    let epub = EpubFile::open(path)?;
    let words = epub
        .info
        .spine
        .iter()
        .filter_map(|item| {
            let (bytes, _) = epub.resource(&item.href).ok()?;
            Some((item.href.clone(), contents::count_words(&utf8(bytes))))
        })
        .collect();
    let outline = Arc::new((epub.info.toc.clone(), words));
    let mut cache = CACHE.lock().unwrap_or_else(|e| e.into_inner());
    // A handful of books per session: no eviction beyond dropping stale entries of the same file.
    cache.retain(|k, _| k.0 != key.0);
    cache.insert(key, outline.clone());
    Ok(outline)
}

/// Rewrites every `<img src>` (and `data-src`) to `proxy(absolute url)`, so images load through the app and never
/// straight from a site. Relative urls resolve against `base`; `data:` images stay.
pub fn rewrite_images(html: &str, base: Option<&str>, proxy: &dyn Fn(&str) -> String) -> String {
    let lower = html.to_ascii_lowercase();
    let base = base.and_then(|b| url::Url::parse(b).ok());
    let mut out = String::with_capacity(html.len());
    let mut at = 0;
    while let Some(i) = lower[at..].find("<img") {
        let start = at + i;
        let after = start + 4;
        // `<img` must be the whole tag name.
        let boundary = lower.as_bytes().get(after).is_none_or(|b| !b.is_ascii_alphanumeric());
        let Some(end) = lower[after..].find('>').map(|e| after + e) else {
            break;
        };
        out.push_str(&html[at..start]);
        if boundary {
            out.push_str(&rewrite_tag(&html[start..end], &base, proxy));
        } else {
            out.push_str(&html[start..end]);
        }
        at = end;
    }
    out.push_str(&html[at..]);
    out
}

fn rewrite_tag(tag: &str, base: &Option<url::Url>, proxy: &dyn Fn(&str) -> String) -> String {
    let lower = tag.to_ascii_lowercase();
    let mut out = String::with_capacity(tag.len() + 64);
    let mut at = 0;
    let bytes = lower.as_bytes();
    let mut i = 0;
    while i < lower.len() {
        // An attribute name starts after whitespace.
        if i > 0 && bytes[i - 1].is_ascii_whitespace() {
            let name_len = lower[i..]
                .find(|c: char| c == '=' || c.is_ascii_whitespace() || c == '/')
                .unwrap_or(lower.len() - i);
            let name = &lower[i..i + name_len];
            let mut j = i + name_len;
            while j < lower.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if j < lower.len() && bytes[j] == b'=' {
                j += 1;
                while j < lower.len() && bytes[j].is_ascii_whitespace() {
                    j += 1;
                }
                let (value_start, value_end) = match bytes.get(j) {
                    Some(q @ (b'"' | b'\'')) => {
                        let s = j + 1;
                        let e = lower[s..].find(*q as char).map(|e| s + e).unwrap_or(lower.len());
                        (s, e)
                    }
                    _ => {
                        let e = lower[j..]
                            .find(|c: char| c.is_ascii_whitespace())
                            .map(|e| j + e)
                            .unwrap_or(lower.len());
                        (j, e)
                    }
                };
                if matches!(name, "src" | "data-src") && value_end >= value_start {
                    let value = tag[value_start..value_end].trim();
                    let replaced = if value.is_empty() || value.starts_with("data:") {
                        value.to_string()
                    } else {
                        match resolve_image(value, base) {
                            Some(abs) => proxy(&abs),
                            // Not something that can load: leave it empty rather than let it reach the network.
                            None => String::new(),
                        }
                    };
                    out.push_str(&tag[at..value_start]);
                    out.push_str(&replaced);
                    at = value_end;
                }
                i = value_end.max(i + 1);
                continue;
            }
        }
        i += 1;
    }
    out.push_str(&tag[at..]);
    out
}

fn resolve_image(value: &str, base: &Option<url::Url>) -> Option<String> {
    let value = value.replace("&amp;", "&");
    let url = match url::Url::parse(&value) {
        Ok(u) => u,
        Err(_) => base.as_ref()?.join(&value).ok()?,
    };
    matches!(url.scheme(), "http" | "https").then(|| url.to_string())
}

// ── Downloads on disk ─────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
pub struct Saved {
    /// Relative to the downloads directory.
    pub relative: String,
    pub bytes: u64,
}

/// Saves a chapter's raw HTML to its download file (the plugin is asked even when a copy exists) and marks the
/// chapter downloaded.
pub async fn download_chapter(
    db: &Db,
    manager: &Manager,
    downloads: &Path,
    chapter_id: i64,
) -> Result<Saved, NovelError> {
    let (novel, chapter) = load_pair(db, chapter_id)?;
    if is_local(&novel) {
        return Err(NovelError::NotFound("A book is already on this computer.".into()));
    }
    let html = installed(manager, novel.source_id)?
        .engine
        .parse_chapter(&chapter.url)
        .await?;
    if html.trim().is_empty() {
        return Err(NovelError::InvalidResult {
            method: "parseChapter".into(),
            reason: "the chapter is empty".into(),
        });
    }
    let file = download_path(downloads, novel.source_id, &novel.url, &chapter.url);
    if let Some(parent) = file.parent() {
        tokio::fs::create_dir_all(parent).await.map_err(ioerr)?;
    }
    let tmp = file.with_extension("html.part");
    tokio::fs::write(&tmp, html.as_bytes()).await.map_err(ioerr)?;
    tokio::fs::rename(&tmp, &file).await.map_err(ioerr)?;
    db::set_chapter_downloaded(&lock(db), chapter_id, true).map_err(dberr)?;
    Ok(Saved {
        relative: download_relative(novel.source_id, &novel.url, &chapter.url),
        bytes: html.len() as u64,
    })
}

/// Deletes a chapter's download file and clears its flag. Missing files are fine.
pub fn delete_download(db: &Db, downloads: &Path, chapter_id: i64) -> Result<(), NovelError> {
    let (novel, chapter) = load_pair(db, chapter_id)?;
    let file = download_path(downloads, novel.source_id, &novel.url, &chapter.url);
    match std::fs::remove_file(&file) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(e) => return Err(ioerr(e)),
    }
    // An emptied novel folder goes too (`remove_dir` only removes empty ones).
    if let Some(parent) = file.parent() {
        let _ = std::fs::remove_dir(parent);
    }
    db::set_chapter_downloaded(&lock(db), chapter_id, false).map_err(dberr)
}

// ── Local books ───────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
pub struct Imported {
    pub novel: NovelRow,
    pub chapters: usize,
    /// The file was imported before: the same row, its file restored if it was missing.
    pub already: bool,
}

/// `<books>/<sha256>.epub`.
pub fn book_path(books: &Path, sha256: &str) -> PathBuf {
    books.join(format!("{sha256}.epub"))
}

/// `<books>/<sha256>.<epub|pdf>`.
pub fn book_file(books: &Path, sha256: &str, format: BookFormat) -> PathBuf {
    books.join(format!("{sha256}.{}", format.extension()))
}

/// What a file is: a PDF by its first bytes (`%PDF-`), anything else is read as an EPUB.
pub fn sniff_format(path: &Path) -> Result<BookFormat, NovelError> {
    use std::io::Read;
    let mut head = [0u8; 5];
    let n = std::fs::File::open(path)
        .and_then(|mut f| f.read(&mut head))
        .map_err(ioerr)?;
    Ok(if &head[..n] == b"%PDF-" {
        BookFormat::Pdf
    } else {
        BookFormat::Epub
    })
}

/// Whether a book's file is a PDF.
pub fn is_pdf(novel: &NovelRow) -> bool {
    novel
        .file_path
        .as_deref()
        .is_some_and(|p| p.to_ascii_lowercase().ends_with(".pdf"))
}

/// Where a book came from when it is not a plain local file: an OPDS server's or Project Gutenberg's entry. The row
/// gets this source and url (the entry's Atom `id`, or the ebook number) instead of `novel/local` and the hash, and
/// the listing's title, author and summary; the file hash is kept in `file_sha256` all the same.
#[derive(Debug, Clone, PartialEq)]
pub struct Origin {
    pub source_id: i64,
    pub url: String,
    pub title: Option<String>,
    pub author: Option<String>,
    pub description: Option<String>,
    /// The listing's cover, kept when the file has none of its own (a PDF).
    pub cover_url: Option<String>,
    /// The entry is its own book even when another row holds the same file (a plugin's book file next to its
    /// web novel, or a local copy): it matches by its url only, never by the file's hash.
    pub own_entry: bool,
}

/// Imports an EPUB or PDF: copied into `books` as `<sha256>.<epub|pdf>`, one `novel` row per file (source
/// `md5("novel/local")`, url `sha256:<hex>`), chapters from the spine (a PDF has one chapter). A file imported before
/// matches by its hash, and a missing file is put back. The book joins the library.
pub fn import_book(db: &Db, books: &Path, source: &Path, now: i64) -> Result<Imported, NovelError> {
    import_with(db, books, source, now, None)
}

/// [`import_book`] for a file that came from a catalog (`origin`).
pub fn import_with(
    db: &Db,
    books: &Path,
    source: &Path,
    now: i64,
    origin: Option<&Origin>,
) -> Result<Imported, NovelError> {
    let format = sniff_format(source)?;
    let epub = match format {
        BookFormat::Epub => Some(EpubFile::open(source)?),
        BookFormat::Pdf => None,
    };
    let hash_url = crate::epub::file_url(source)?;
    let sha = hash_url.trim_start_matches("sha256:").to_string();
    std::fs::create_dir_all(books).map_err(ioerr)?;
    let dest = book_file(books, &sha, format);
    if !dest.is_file() {
        let tmp = dest.with_extension(format!("{}.part", format.extension()));
        std::fs::copy(source, &tmp).map_err(ioerr)?;
        std::fs::rename(&tmp, &dest).map_err(ioerr)?;
    }
    let dest_text = dest.to_string_lossy().into_owned();
    let (source_id, url) = match origin {
        Some(o) => (o.source_id, o.url.clone()),
        None => (local_source_id(), hash_url),
    };
    let chapters_of = |title: &str| match &epub {
        Some(book) => spine_chapters(book),
        None => vec![NewChapter {
            url: PDF_CHAPTER_URL.into(),
            name: title.to_string(),
            number: 1.0,
            volume: -1.0,
            date_upload: 0,
        }],
    };

    let existing = {
        let conn = lock(db);
        match db::novel_by_url(&conn, source_id, &url).map_err(dberr)? {
            Some(n) => Some(n),
            None if origin.is_some_and(|o| o.own_entry) => None,
            None => db::book_by_sha(&conn, &sha).map_err(dberr)?,
        }
    };
    if let Some(novel) = existing {
        let mut conn = lock(db);
        db::set_book_file(&conn, novel.id, Some(&dest_text), Some(&sha)).map_err(dberr)?;
        // The file this entry had before, when the new one replaces it and no other row uses it.
        if let (Some(old), Some(old_sha)) = (novel.file_path.as_deref(), novel.file_sha256.as_deref()) {
            if old_sha != sha && db::book_by_sha(&conn, old_sha).map_err(dberr)?.is_none() {
                let _ = std::fs::remove_file(old);
            }
        }
        // A removed book comes back into the library; one that is in it stays where it is.
        if !novel.favorite {
            db::set_favorite(&conn, novel.id, true, &[], now).map_err(dberr)?;
        }
        let count = db::chapters(&conn, novel.id).map_err(dberr)?.len();
        let count = if count == 0 {
            let list = chapters_of(&novel.title);
            db::sync_chapters(&mut conn, novel.id, &list, now).map_err(dberr)?;
            list.len()
        } else {
            count
        };
        let novel = db::novel(&conn, novel.id).map_err(dberr)?.unwrap_or(novel);
        return Ok(Imported {
            novel,
            chapters: count,
            already: true,
        });
    }

    let stem = source.file_stem().map(|s| s.to_string_lossy().into_owned());
    let title = origin
        .and_then(|o| o.title.clone())
        .or_else(|| epub.as_ref().and_then(|b| b.info.metadata.title.clone()))
        .filter(|t| !t.trim().is_empty())
        .or(stem)
        .unwrap_or_else(|| "Untitled".into());
    let has_cover = epub.as_ref().is_some_and(|b| b.cover().is_some());
    let author = origin
        .and_then(|o| o.author.clone())
        .or_else(|| epub.as_ref().and_then(|b| b.info.metadata.author.clone()));
    let mut conn = lock(db);
    let novel = db::network_to_local(
        &conn,
        &NewNovel {
            kind: NovelKind::Book,
            source_id,
            url,
            title: title.clone(),
            cover_url: has_cover
                .then(|| format!("epub:{sha}"))
                .or_else(|| origin.and_then(|o| o.cover_url.clone())),
        },
    )
    .map_err(dberr)?;
    db::update_details(
        &conn,
        novel.id,
        &NovelDetails {
            author,
            description: origin.and_then(|o| o.description.clone()),
            ..Default::default()
        },
        now,
    )
    .map_err(dberr)?;
    db::set_book_file(&conn, novel.id, Some(&dest_text), Some(&sha)).map_err(dberr)?;
    let chapters = chapters_of(&title);
    db::sync_chapters(&mut conn, novel.id, &chapters, now).map_err(dberr)?;
    db::set_favorite(&conn, novel.id, true, &[], now).map_err(dberr)?;
    let novel = db::novel(&conn, novel.id).map_err(dberr)?.unwrap_or(novel);
    Ok(Imported {
        novel,
        chapters: chapters.len(),
        already: false,
    })
}

/// Imports a book file Yorin does not read itself (`mobi`, `fb2`, `txt`, ...): copied into `books` as
/// `<sha256>.<ext>`, one `book` row (the `origin`'s url) with its file and no chapters. The same file again replaces
/// the entry's file.
pub fn import_other(
    db: &Db,
    books: &Path,
    source: &Path,
    ext: &str,
    now: i64,
    origin: &Origin,
) -> Result<Imported, NovelError> {
    let hash_url = crate::epub::file_url(source)?;
    let sha = hash_url.trim_start_matches("sha256:").to_string();
    std::fs::create_dir_all(books).map_err(ioerr)?;
    let dest = books.join(format!("{sha}.{ext}"));
    if !dest.is_file() {
        let tmp = books.join(format!("{sha}.{ext}.part"));
        std::fs::copy(source, &tmp).map_err(ioerr)?;
        std::fs::rename(&tmp, &dest).map_err(ioerr)?;
    }
    let dest_text = dest.to_string_lossy().into_owned();
    let conn = lock(db);
    let existing = db::novel_by_url(&conn, origin.source_id, &origin.url).map_err(dberr)?;
    let novel = match existing {
        Some(novel) => {
            if let (Some(old), Some(old_sha)) = (novel.file_path.as_deref(), novel.file_sha256.as_deref()) {
                if old_sha != sha && db::book_by_sha(&conn, old_sha).map_err(dberr)?.is_none() {
                    let _ = std::fs::remove_file(old);
                }
            }
            novel
        }
        None => {
            let title = origin
                .title
                .clone()
                .filter(|t| !t.trim().is_empty())
                .or_else(|| source.file_stem().map(|s| s.to_string_lossy().into_owned()))
                .unwrap_or_else(|| "Untitled".into());
            let novel = db::network_to_local(
                &conn,
                &NewNovel {
                    kind: NovelKind::Book,
                    source_id: origin.source_id,
                    url: origin.url.clone(),
                    title,
                    cover_url: origin.cover_url.clone(),
                },
            )
            .map_err(dberr)?;
            db::update_details(
                &conn,
                novel.id,
                &NovelDetails {
                    author: origin.author.clone(),
                    description: origin.description.clone(),
                    ..Default::default()
                },
                now,
            )
            .map_err(dberr)?;
            novel
        }
    };
    db::set_book_file(&conn, novel.id, Some(&dest_text), Some(&sha)).map_err(dberr)?;
    if !novel.favorite {
        db::set_favorite(&conn, novel.id, true, &[], now).map_err(dberr)?;
    }
    let already = existing_flag(&novel);
    let novel = db::novel(&conn, novel.id).map_err(dberr)?.unwrap_or(novel);
    Ok(Imported {
        novel,
        chapters: 0,
        already,
    })
}

fn existing_flag(novel: &NovelRow) -> bool {
    novel.file_path.is_some()
}

/// What the title-page rules call the entry's url: a stored book file is `sha256:<hex>` (a downloaded plugin file keeps
/// its origin `<novel path>#file:<url>` in the row, which only the core uses); any other row keeps its own url.
pub fn page_url(n: &NovelRow) -> String {
    match (n.file_path.as_deref(), n.file_sha256.as_deref()) {
        (Some(_), Some(sha)) => format!("sha256:{sha}"),
        _ => n.url.clone(),
    }
}

/// The stored file's format by its extension: `fb2.zip` or the last extension, lower-cased; none without one.
pub fn file_format(novel: &NovelRow) -> Option<String> {
    let name = novel
        .file_path
        .as_deref()?
        .rsplit(['/', '\\'])
        .next()?
        .to_ascii_lowercase();
    if name.ends_with(".fb2.zip") {
        return Some("fb2.zip".into());
    }
    name.rsplit_once('.').map(|(_, e)| e.to_string())
}

/// The one chapter of a PDF: its url (the zip path of an EPUB's spine item has no counterpart).
pub const PDF_CHAPTER_URL: &str = "book.pdf";

/// The spine's chapters as rows: `url` is the item's zip path; the TOC's level-1 title is the volume (its number, or
/// its place among the volumes).
fn spine_chapters(book: &EpubFile) -> Vec<NewChapter> {
    let mut volumes: Vec<&str> = Vec::new();
    book.info
        .chapters
        .iter()
        .map(|c| {
            let volume = match c.volume.as_deref() {
                Some(v) => {
                    let number = volume_of(v);
                    if number >= 0.0 {
                        number
                    } else {
                        let place = volumes.iter().position(|x| *x == v).unwrap_or_else(|| {
                            volumes.push(v);
                            volumes.len() - 1
                        });
                        (place + 1) as f64
                    }
                }
                None => -1.0,
            };
            NewChapter {
                url: c.href.clone(),
                name: c.name.clone(),
                number: c.number as f64,
                volume,
                date_upload: 0,
            }
        })
        .collect()
}

/// Removes a book: its rows, and its file when no other row uses it.
pub fn remove_book(db: &Db, novel_id: i64) -> Result<(), NovelError> {
    let conn = lock(db);
    let Some(novel) = db::novel(&conn, novel_id).map_err(dberr)? else {
        return Ok(());
    };
    db::delete_novel(&conn, novel_id).map_err(dberr)?;
    if let Some(path) = novel.file_path.as_deref() {
        let in_use = novel
            .file_sha256
            .as_deref()
            .map(|sha| db::book_by_sha(&conn, sha).map(|b| b.is_some()))
            .transpose()
            .map_err(dberr)?
            .unwrap_or(false);
        if !in_use {
            let _ = std::fs::remove_file(path);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volumes_and_numbers_from_names() {
        assert_eq!(volume_of("Vol. 3 Ch. 12"), 3.0);
        assert_eq!(volume_of("Volume 2: The Road"), 2.0);
        assert_eq!(volume_of("Chapter 5"), -1.0);
        assert_eq!(volume_of("Volcano 4"), -1.0);
        let item = |name: &str, n: Option<f64>| ChapterItem {
            name: name.into(),
            path: "p".into(),
            release_time: None,
            chapter_number: n,
            page: None,
        };
        assert_eq!(number_of(&item("Vol. 3 Ch. 12.5", None)), 12.5);
        assert_eq!(number_of(&item("Chapter 7 - Moon", None)), 7.0);
        assert_eq!(number_of(&item("Prologue", None)), -1.0);
        assert_eq!(number_of(&item("Chapter 7", Some(8.0))), 8.0);
    }

    #[test]
    fn release_times() {
        assert_eq!(parse_release("2026-02-01"), 1_769_904_000_000);
        assert_eq!(
            parse_release("2026-02-01T10:00:00Z"),
            1_769_904_000_000 + 10 * 3_600_000
        );
        assert_eq!(parse_release("February 1, 2026"), 1_769_904_000_000);
        assert_eq!(parse_release("1769904000"), 1_769_904_000_000);
        assert_eq!(parse_release("1769904000000"), 1_769_904_000_000);
        assert_eq!(parse_release("2 days ago"), 0);
        assert_eq!(parse_release(""), 0);
    }

    #[test]
    fn statuses() {
        assert_eq!(status_number("Ongoing"), Some(1));
        assert_eq!(status_number("Publishing Finished"), Some(4));
        assert_eq!(status_number("On Hiatus"), Some(6));
        assert_eq!(status_number("Unknown"), None);
    }

    #[test]
    fn absolute_urls() {
        assert_eq!(
            absolute("https://novels.example", "novel/a").as_deref(),
            Some("https://novels.example/novel/a")
        );
        assert_eq!(
            absolute("https://novels.example/", "/img/a.jpg").as_deref(),
            Some("https://novels.example/img/a.jpg")
        );
        assert_eq!(
            absolute("https://novels.example", "https://cdn.example/a.jpg").as_deref(),
            Some("https://cdn.example/a.jpg")
        );
        assert_eq!(absolute("https://novels.example", " "), None);
    }

    #[test]
    fn download_paths_are_hashed_and_stable() {
        let a = download_path(Path::new("/d"), 5, "novel/a", "ch/1");
        let b = download_path(Path::new("/d"), 5, "novel/a", "ch/1");
        assert_eq!(a, b);
        assert_ne!(a, download_path(Path::new("/d"), 5, "novel/a", "ch/2"));
        let rel = download_relative(5, "novel/a", "../../etc/passwd");
        assert!(rel.starts_with("5/") && rel.ends_with(".html") && !rel.contains(".."));
        assert_eq!(rel.split('/').count(), 3);
        assert_eq!(rel.split('/').nth(1).unwrap().len(), 32);
    }

    fn proxy(url: &str) -> String {
        format!("proxy://img?u={url}")
    }

    #[test]
    fn images_go_through_the_proxy() {
        let html = r#"<p>Hi</p><img src="/a.png" alt="x"><IMG class=c SRC='b/c.jpg'><img src="data:image/png;base64,AAA"><imgx src="/no.png"><img data-src="https://cdn.example/d.png?a=1&amp;b=2" src="">"#;
        let out = rewrite_images(html, Some("https://novels.example/chapter/1"), &proxy);
        assert!(
            out.contains(r#"<img src="proxy://img?u=https://novels.example/a.png" alt="x">"#),
            "{out}"
        );
        assert!(
            out.contains("SRC='proxy://img?u=https://novels.example/chapter/b/c.jpg'"),
            "{out}"
        );
        assert!(out.contains(r#"src="data:image/png;base64,AAA""#));
        assert!(out.contains(r#"<imgx src="/no.png">"#));
        assert!(
            out.contains(r#"data-src="proxy://img?u=https://cdn.example/d.png?a=1&b=2""#),
            "{out}"
        );
        assert!(out.starts_with("<p>Hi</p>"));
    }

    #[test]
    fn images_that_cannot_load_are_emptied() {
        let out = rewrite_images(
            r#"<img src="javascript:alert(1)"><img src="file:///etc/passwd">"#,
            None,
            &proxy,
        );
        assert_eq!(out, r#"<img src=""><img src="">"#);
        // Relative without a base cannot resolve either.
        assert_eq!(rewrite_images(r#"<img src="a.png">"#, None, &proxy), r#"<img src="">"#);
        // Text without images is untouched, including multi-byte characters.
        assert_eq!(rewrite_images("夜輪 <b>x</b>", None, &proxy), "夜輪 <b>x</b>");
    }
}
