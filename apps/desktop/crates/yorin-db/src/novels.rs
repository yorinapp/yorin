//! The Novels repository: queries over the iOS `v110-novels` tables (`novel`, `novel_chapter`, `novel_history`,
//! `novel_category`, `novel_categories`, `novel_external_id`, `novel_track`, `novel_source_repo`), the same set as iOS
//! `MangaData/Novels/AppDatabase+Novels.swift`, plus the history and updates lists and the desktop plugin storage
//! (`v910-desktop-novels`). Same tables and meaning as iOS, so a file moves between the apps.
//!
//! Rows are plain Rust types; the IPC shapes are built from them in `src-tauri/src/novels`.

use std::collections::HashMap;

use rusqlite::{params, params_from_iter, Connection, OptionalExtension, Row};
use serde::{Deserialize, Serialize};
use specta::Type;

use crate::{manga::now_ms, Result};

/// `novel.kind`: 0 web novel, 1 light novel, 2 book.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Type)]
#[serde(rename_all = "lowercase")]
pub enum NovelKind {
    Web,
    Light,
    Book,
}

impl NovelKind {
    pub fn from_db(v: i64) -> Self {
        match v {
            1 => NovelKind::Light,
            2 => NovelKind::Book,
            _ => NovelKind::Web,
        }
    }

    pub fn to_db(self) -> i64 {
        match self {
            NovelKind::Web => 0,
            NovelKind::Light => 1,
            NovelKind::Book => 2,
        }
    }
}

/// A row of `novel`.
#[derive(Debug, Clone, PartialEq)]
pub struct NovelRow {
    pub id: i64,
    pub source_id: i64,
    pub url: String,
    pub title: String,
    pub author: Option<String>,
    pub artist: Option<String>,
    pub description: Option<String>,
    /// Comma separated.
    pub genre: Option<String>,
    pub status: i64,
    pub cover_url: Option<String>,
    pub kind: NovelKind,
    pub favorite: bool,
    pub date_added: i64,
    pub last_update: i64,
    pub initialized: bool,
    pub viewer_flags: i64,
    pub chapter_flags: i64,
    pub file_path: Option<String>,
    pub file_sha256: Option<String>,
}

impl NovelRow {
    pub fn genres(&self) -> Vec<String> {
        split_genres(self.genre.as_deref())
    }
}

pub fn split_genres(genre: Option<&str>) -> Vec<String> {
    genre
        .unwrap_or_default()
        .split(',')
        .map(str::trim)
        .filter(|g| !g.is_empty())
        .map(str::to_string)
        .collect()
}

const NOVEL_COLS: &str = "n._id, n.source_id, n.url, n.title, n.author, n.artist, n.description, n.genre, n.status, \
     n.cover_url, n.kind, n.favorite, n.date_added, n.last_update, n.initialized, n.viewer_flags, n.chapter_flags, \
     n.file_path, n.file_sha256";

fn novel_row(r: &Row<'_>) -> rusqlite::Result<NovelRow> {
    Ok(NovelRow {
        id: r.get(0)?,
        source_id: r.get(1)?,
        url: r.get(2)?,
        title: r.get(3)?,
        author: r.get(4)?,
        artist: r.get(5)?,
        description: r.get(6)?,
        genre: r.get(7)?,
        status: r.get(8)?,
        cover_url: r.get(9)?,
        kind: NovelKind::from_db(r.get(10)?),
        favorite: r.get::<_, i64>(11)? != 0,
        date_added: r.get(12)?,
        last_update: r.get(13)?,
        initialized: r.get::<_, i64>(14)? != 0,
        viewer_flags: r.get(15)?,
        chapter_flags: r.get(16)?,
        file_path: r.get(17)?,
        file_sha256: r.get(18)?,
    })
}

/// A novel as a source's listing gives it (what `network_to_local` stores).
#[derive(Debug, Clone, PartialEq)]
pub struct NewNovel {
    pub kind: NovelKind,
    pub source_id: i64,
    pub url: String,
    pub title: String,
    pub cover_url: Option<String>,
}

/// What a source's details call returned (`None` keeps the stored value).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct NovelDetails {
    pub title: Option<String>,
    pub author: Option<String>,
    pub artist: Option<String>,
    pub description: Option<String>,
    pub genres: Option<Vec<String>>,
    pub status: Option<i64>,
    pub cover_url: Option<String>,
}

pub fn novel(conn: &Connection, id: i64) -> Result<Option<NovelRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {NOVEL_COLS} FROM novel n WHERE n._id = ?"),
            [id],
            novel_row,
        )
        .optional()?)
}

pub fn novel_by_url(conn: &Connection, source_id: i64, url: &str) -> Result<Option<NovelRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {NOVEL_COLS} FROM novel n WHERE n.source_id = ? AND n.url = ?"),
            params![source_id, url],
            novel_row,
        )
        .optional()?)
}

/// A host that never resolves (what a plugin declares as its `site` when the real base URL is a setting).
fn placeholder_host(host: &str) -> bool {
    let h = host.to_ascii_lowercase();
    ["invalid", "example", "test", "localhost"]
        .iter()
        .any(|t| h == *t || h.ends_with(&format!(".{t}")))
}

/// Whether a cover address is a usable kind of address: http(s) or `data:`.
fn cover_is_loadable_kind(cover: &str) -> bool {
    let c = cover.trim();
    c.starts_with("https://") || c.starts_with("http://") || c.starts_with("data:")
}

/// Whether a stored cover address can never load: not http(s) or data, or on a placeholder host.
pub fn cover_is_invalid(cover: &str) -> bool {
    let c = cover.trim();
    if c.starts_with("data:") {
        return false;
    }
    let Some(rest) = c.strip_prefix("https://").or_else(|| c.strip_prefix("http://")) else {
        return true;
    };
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = host.rsplit('@').next().unwrap_or("").split(':').next().unwrap_or("");
    host.is_empty() || placeholder_host(host)
}

/// The stored novel for a source listing entry, inserting it if new. A known novel keeps its data, except its cover
/// follows the listing: a missing or invalid stored cover is replaced by a new one, and a different new cover replaces
/// the stored one while the novel is not in the library (a library novel keeps the cover it was added with; its
/// details refresh may still change it).
pub fn network_to_local(conn: &Connection, n: &NewNovel) -> Result<NovelRow> {
    if let Some(stored) = novel_by_url(conn, n.source_id, &n.url)? {
        let fresh = n.cover_url.as_deref().filter(|c| cover_is_loadable_kind(c));
        let replace = match (&stored.cover_url, fresh) {
            (_, None) => false,
            (None, Some(_)) => true,
            (Some(old), Some(new)) => {
                old != new && stored.kind == NovelKind::Web && (cover_is_invalid(old) || !stored.favorite)
            }
        };
        if replace {
            conn.execute(
                "UPDATE novel SET cover_url = ? WHERE _id = ?",
                params![fresh, stored.id],
            )?;
            return Ok(novel(conn, stored.id)?.unwrap_or(stored));
        }
        return Ok(stored);
    }
    conn.execute(
        "INSERT INTO novel(source_id, url, title, cover_url, kind) VALUES (?, ?, ?, ?, ?)",
        params![n.source_id, n.url, n.title, n.cover_url, n.kind.to_db()],
    )?;
    Ok(novel(conn, conn.last_insert_rowid())?.expect("row just inserted"))
}

/// Applies what a source's details call returned and marks the novel initialized.
pub fn update_details(conn: &Connection, id: i64, d: &NovelDetails, now: i64) -> Result<Option<NovelRow>> {
    let Some(mut n) = novel(conn, id)? else {
        return Ok(None);
    };
    if let Some(title) = d.title.as_ref().filter(|t| !t.trim().is_empty()) {
        n.title = title.clone();
    }
    n.author = d.author.clone().or(n.author);
    n.artist = d.artist.clone().or(n.artist);
    n.description = d.description.clone().or(n.description);
    if let Some(genres) = &d.genres {
        n.genre = Some(genres.join(", "));
    }
    n.status = d.status.unwrap_or(n.status);
    n.cover_url = d.cover_url.clone().or(n.cover_url);
    conn.execute(
        "UPDATE novel SET title = ?, author = ?, artist = ?, description = ?, genre = ?, status = ?, cover_url = ?, \
         initialized = 1, last_update = ? WHERE _id = ?",
        params![
            n.title,
            n.author,
            n.artist,
            n.description,
            n.genre,
            n.status,
            n.cover_url,
            now,
            id
        ],
    )?;
    novel(conn, id)
}

pub fn set_kind(conn: &Connection, id: i64, kind: NovelKind) -> Result<()> {
    conn.execute("UPDATE novel SET kind = ? WHERE _id = ?", params![kind.to_db(), id])?;
    Ok(())
}

/// Adds to or removes from the library. Adding stamps `date_added`; removing clears categories.
pub fn set_favorite(conn: &Connection, id: i64, favorite: bool, categories: &[i64], now: i64) -> Result<()> {
    conn.execute(
        "UPDATE novel SET favorite = ?, date_added = CASE WHEN ? THEN ? ELSE date_added END WHERE _id = ?",
        params![favorite as i64, favorite, now, id],
    )?;
    conn.execute("DELETE FROM novel_categories WHERE novel_id = ?", [id])?;
    if favorite {
        for c in categories {
            conn.execute(
                "INSERT OR IGNORE INTO novel_categories(novel_id, category_id) VALUES (?, ?)",
                params![id, c],
            )?;
        }
    }
    Ok(())
}

/// Removes a novel and everything under it (chapters, history, links, tracks). Used for books the user removes.
pub fn delete_novel(conn: &Connection, id: i64) -> Result<()> {
    conn.execute("DELETE FROM novel WHERE _id = ?", [id])?;
    Ok(())
}

/// Moves the novels saved under source `from` to `to`, with their sync stamps: the source changed its id. Where both
/// ids have the same novel, the one with nothing of the user's is deleted; if both have, the old one stays.
pub fn move_source(conn: &Connection, from: i64, to: i64) -> Result<()> {
    let tx = conn.unchecked_transaction()?;
    let old: Vec<(i64, String)> = tx
        .prepare("SELECT _id, url FROM novel WHERE source_id = ?")?
        .query_map([from], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<std::result::Result<_, _>>()?;
    if old.is_empty() {
        return Ok(());
    }
    // Not the user's changes: nothing is stamped for sync, the existing stamps move with their novels.
    let suppress: i64 = tx.query_row("SELECT suppress FROM sync_flags WHERE id = 1", [], |r| r.get(0))?;
    tx.execute("UPDATE sync_flags SET suppress = 1 WHERE id = 1", [])?;
    for (id, url) in old {
        if let Some(other) = novel_by_url(&tx, to, &url)? {
            if !has_user_data(&tx, other.id)? {
                delete_novel(&tx, other.id)?;
            } else {
                if !has_user_data(&tx, id)? {
                    delete_novel(&tx, id)?;
                }
                continue;
            }
        }
        tx.execute("UPDATE novel SET source_id = ? WHERE _id = ?", params![to, id])?;
        let (old_key, new_key) = (format!("{from}\n{url}"), format!("{to}\n{url}"));
        for table in ["novel_sync_changes", "novel_sync_position_devices"] {
            let not_category = if table == "novel_sync_changes" {
                "entity != 'category' AND "
            } else {
                ""
            };
            tx.execute(
                &format!(
                    "UPDATE OR REPLACE {table} SET key = ?1 || substr(key, length(?2) + 1) \
                     WHERE {not_category}(key = ?2 OR substr(key, 1, length(?2) + 1) = ?2 || char(10))"
                ),
                params![new_key, old_key],
            )?;
        }
    }
    tx.execute("UPDATE sync_flags SET suppress = ? WHERE id = 1", [suppress])?;
    tx.commit()?;
    Ok(())
}

/// Whether deleting the novel would lose something of the user's.
fn has_user_data(conn: &Connection, id: i64) -> Result<bool> {
    Ok(conn.query_row(
        "SELECT n.favorite = 1 OR n.file_path IS NOT NULL OR EXISTS(
             SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id AND (
                 c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0 OR c.downloaded = 1
                 OR EXISTS(SELECT 1 FROM novel_history h WHERE h.chapter_id = c._id)))
         FROM novel n WHERE n._id = ?",
        [id],
        |r| r.get(0),
    )?)
}

// ── Library ───────────────────────────────────────────────────────────────────────────────────

/// A novel library entry with the counts the library shows.
#[derive(Debug, Clone, PartialEq)]
pub struct LibraryNovel {
    pub novel: NovelRow,
    pub unread: u32,
    pub read_count: u32,
    pub total: u32,
    /// When a chapter of this novel was last read, 0 if never.
    pub last_read: i64,
    /// Newest `date_fetch` among its chapters.
    pub latest_fetch: i64,
    /// Categories it belongs to; empty means the default category.
    pub category_ids: Vec<i64>,
    /// Unread chapters fetched after both the last read and the day it was added. A first sync stores
    /// `date_fetch` = 0, so it never counts.
    pub new_chapters: u32,
    /// 0..1 over the chapter list: read chapters plus the progress of the ones in progress.
    pub progress: f64,
    /// When the novel was pinned to the top of the library (ms); 0 = not pinned (`library_pins`).
    pub pinned_at: i64,
}

/// The library (`kinds` `None` = every kind), with chapter counts and progress, by title.
pub fn library(conn: &Connection, kinds: Option<&[NovelKind]>) -> Result<Vec<LibraryNovel>> {
    let mut sql = format!(
        "SELECT {NOVEL_COLS}, \
         (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 0), \
         (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 1), \
         (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id), \
         (SELECT COALESCE(SUM(c.progress), 0) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 0), \
         COALESCE((SELECT MAX(h.last_read) FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id \
            WHERE c.novel_id = n._id), 0), \
         COALESCE((SELECT MAX(c.date_fetch) FROM novel_chapter c WHERE c.novel_id = n._id), 0), \
         COALESCE((SELECT GROUP_CONCAT(k.category_id) FROM novel_categories k WHERE k.novel_id = n._id), ''), \
         (SELECT COUNT(*) FROM novel_chapter c WHERE c.novel_id = n._id AND c.read = 0 AND c.date_fetch > 0 \
            AND c.date_fetch > MAX(n.date_added, COALESCE((SELECT MAX(h.last_read) FROM novel_history h \
                JOIN novel_chapter x ON x._id = h.chapter_id WHERE x.novel_id = n._id), 0))), \
         n.pinned_at \
         FROM novel n WHERE n.favorite = 1"
    );
    let mut args: Vec<i64> = Vec::new();
    if let Some(kinds) = kinds {
        if kinds.is_empty() {
            return Ok(Vec::new());
        }
        let mut values: Vec<i64> = kinds.iter().map(|k| k.to_db()).collect();
        values.sort_unstable();
        values.dedup();
        sql.push_str(&format!(
            " AND n.kind IN ({})",
            values.iter().map(|_| "?").collect::<Vec<_>>().join(",")
        ));
        args = values;
    }
    sql.push_str(" ORDER BY n.title COLLATE NOCASE");
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt
        .query_map(params_from_iter(args), |r| {
            let novel = novel_row(r)?;
            let unread: i64 = r.get(19)?;
            let read_count: i64 = r.get(20)?;
            let total: i64 = r.get(21)?;
            let partial: f64 = r.get(22)?;
            let ids: String = r.get(25)?;
            Ok(LibraryNovel {
                novel,
                unread: unread as u32,
                read_count: read_count as u32,
                total: total as u32,
                last_read: r.get(23)?,
                latest_fetch: r.get(24)?,
                category_ids: ids.split(',').filter_map(|c| c.parse().ok()).collect(),
                new_chapters: r.get::<_, i64>(26)? as u32,
                pinned_at: crate::library_pins::pinned_at(r.get(27)?),
                progress: if total > 0 {
                    ((read_count as f64 + partial) / total as f64).min(1.0)
                } else {
                    0.0
                },
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// What a library update checks: favourite plugin novels (never books), through the shared rules.
#[derive(Debug, Clone, Default)]
pub struct UpdateQueue {
    pub check: Vec<LibraryNovel>,
    pub skipped: Vec<(LibraryNovel, yorin_core::library_update::SkipReason)>,
}

/// The library update's queue for novels: the library or one category (`Some(0)` is the default one, whose update
/// ignores the category settings), through [`yorin_core::library_update::skip_reason`]. Books and anything without
/// a plugin source (no `parseNovel`) are left out silently. Novels have no release schedule, so the smart-update
/// rule never skips them.
pub fn update_queue(
    conn: &Connection,
    category: Option<u32>,
    rules: &yorin_core::library_update::UpdateRules,
    local_source: i64,
) -> Result<UpdateQueue> {
    use yorin_core::library_update::{skip_reason, Candidate};
    let mut rules = rules.clone();
    if category.is_some() {
        rules.included.clear();
        rules.excluded.clear();
    }
    let mut queue = UpdateQueue::default();
    for e in library(conn, None)? {
        if e.novel.kind == NovelKind::Book || e.novel.source_id == local_source || e.novel.file_path.is_some() {
            continue;
        }
        if category.is_some_and(|c| {
            let c = c as i64;
            !(e.category_ids.contains(&c) || (c == 0 && e.category_ids.is_empty()))
        }) {
            continue;
        }
        let c = Candidate {
            categories: e.category_ids.clone(),
            update_strategy: 0,
            // Tachiyomi statuses: 2 is completed (the same numbers as manga).
            status: e.novel.status as i32,
            total_chapters: e.total,
            unread: e.unread,
            read: e.read_count,
            next_update: None,
            tracker_finished: false,
        };
        match skip_reason(&c, &rules) {
            None => queue.check.push(e),
            Some(r) if r.by_category() => {}
            Some(r) => queue.skipped.push((e, r)),
        }
    }
    Ok(queue)
}

// ── External ids ──────────────────────────────────────────────────────────────────────────────

/// Replaces the given providers' ids; providers not named are kept.
pub fn set_external_ids(conn: &Connection, novel_id: i64, ids: &[(&str, &str)]) -> Result<()> {
    for (provider, value) in ids {
        conn.execute(
            "INSERT INTO novel_external_id(novel_id, provider, value) VALUES (?, ?, ?) \
             ON CONFLICT(novel_id, provider) DO UPDATE SET value = excluded.value",
            params![novel_id, provider, value],
        )?;
    }
    Ok(())
}

pub fn external_ids(conn: &Connection, novel_id: i64) -> Result<Vec<(String, String)>> {
    let mut stmt =
        conn.prepare("SELECT provider, value FROM novel_external_id WHERE novel_id = ? ORDER BY provider")?;
    let rows = stmt
        .query_map([novel_id], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

// ── Chapters ──────────────────────────────────────────────────────────────────────────────────

/// A row of `novel_chapter`.
#[derive(Debug, Clone, PartialEq)]
pub struct ChapterRow {
    pub id: i64,
    pub novel_id: i64,
    pub url: String,
    pub name: String,
    pub number: f64,
    pub volume: f64,
    pub source_order: i64,
    pub date_upload: i64,
    pub date_fetch: i64,
    pub read: bool,
    pub bookmark: bool,
    pub locator: Option<String>,
    pub progress: f64,
    pub last_read: i64,
    pub downloaded: bool,
}

impl ChapterRow {
    /// Anything the user did to it: such a chapter is kept even when the source drops it.
    pub fn has_state(&self) -> bool {
        self.read || self.bookmark || self.locator.is_some() || self.progress > 0.0
    }
}

const CHAPTER_COLS: &str = "c._id, c.novel_id, c.url, c.name, c.number, c.volume, c.source_order, c.date_upload, \
     c.date_fetch, c.read, c.bookmark, c.locator, c.progress, c.last_read, c.downloaded";

fn chapter_row(r: &Row<'_>) -> rusqlite::Result<ChapterRow> {
    Ok(ChapterRow {
        id: r.get(0)?,
        novel_id: r.get(1)?,
        url: r.get(2)?,
        name: r.get(3)?,
        number: r.get(4)?,
        volume: r.get(5)?,
        source_order: r.get(6)?,
        date_upload: r.get(7)?,
        date_fetch: r.get(8)?,
        read: r.get::<_, i64>(9)? != 0,
        bookmark: r.get::<_, i64>(10)? != 0,
        locator: r.get(11)?,
        progress: r.get(12)?,
        last_read: r.get(13)?,
        downloaded: r.get::<_, i64>(14)? != 0,
    })
}

/// A chapter as a source's list gives it.
#[derive(Debug, Clone, PartialEq)]
pub struct NewChapter {
    pub url: String,
    pub name: String,
    /// -1 when unknown.
    pub number: f64,
    /// -1 when none.
    pub volume: f64,
    pub date_upload: i64,
}

/// Chapters in source order (the source's first item first).
pub fn chapters(conn: &Connection, novel_id: i64) -> Result<Vec<ChapterRow>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT {CHAPTER_COLS} FROM novel_chapter c WHERE c.novel_id = ? ORDER BY c.source_order, c._id"
    ))?;
    let rows = stmt
        .query_map([novel_id], chapter_row)?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

pub fn chapter(conn: &Connection, id: i64) -> Result<Option<ChapterRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {CHAPTER_COLS} FROM novel_chapter c WHERE c._id = ?"),
            [id],
            chapter_row,
        )
        .optional()?)
}

pub fn chapter_by_url(conn: &Connection, novel_id: i64, url: &str) -> Result<Option<ChapterRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {CHAPTER_COLS} FROM novel_chapter c WHERE c.novel_id = ? AND c.url = ?"),
            params![novel_id, url],
            chapter_row,
        )
        .optional()?)
}

/// Stores the chapter list a source returned, in its order. New chapters get `date_fetch` = `now`; known ones (same
/// url) keep their read state and locator and take the source's details; chapters the source dropped are removed
/// unless they carry state or history. The first sync of a novel is never "new": its chapters get `date_fetch` = 0.
/// Returns how many chapters were new (0 on a first sync).
pub fn sync_chapters(conn: &mut Connection, novel_id: i64, list: &[NewChapter], now: i64) -> Result<usize> {
    let tx = conn.transaction()?;
    let stored: Vec<ChapterRow> = {
        let mut stmt = tx.prepare(&format!(
            "SELECT {CHAPTER_COLS} FROM novel_chapter c WHERE c.novel_id = ?"
        ))?;
        let rows = stmt
            .query_map([novel_id], chapter_row)?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        rows
    };
    let first_sync = stored.is_empty();
    let mut by_url: HashMap<String, ChapterRow> = HashMap::new();
    for c in stored {
        by_url.entry(c.url.clone()).or_insert(c);
    }
    let mut added = 0;
    let mut seen = std::collections::HashSet::new();
    for (order, incoming) in list.iter().enumerate() {
        // A source listing the same url twice keeps its first.
        if !seen.insert(incoming.url.clone()) {
            continue;
        }
        if by_url.remove(&incoming.url).is_some() {
            tx.execute(
                "UPDATE novel_chapter SET name = ?, number = ?, volume = ?, source_order = ?, date_upload = ? \
                 WHERE novel_id = ? AND url = ?",
                params![
                    incoming.name,
                    incoming.number,
                    incoming.volume,
                    order as i64,
                    incoming.date_upload,
                    novel_id,
                    incoming.url
                ],
            )?;
        } else {
            tx.execute(
                "INSERT INTO novel_chapter(novel_id, url, name, number, volume, source_order, date_upload, date_fetch) \
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                params![
                    novel_id,
                    incoming.url,
                    incoming.name,
                    incoming.number,
                    incoming.volume,
                    order as i64,
                    incoming.date_upload,
                    if first_sync { 0 } else { now }
                ],
            )?;
            if !first_sync {
                added += 1;
            }
        }
    }
    let with_history: std::collections::HashSet<i64> = {
        let mut stmt = tx.prepare(
            "SELECT h.chapter_id FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id \
             WHERE c.novel_id = ?",
        )?;
        let rows = stmt
            .query_map([novel_id], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        rows
    };
    for gone in by_url.values() {
        if !gone.has_state() && !with_history.contains(&gone.id) && !gone.downloaded {
            tx.execute("DELETE FROM novel_chapter WHERE _id = ?", [gone.id])?;
        }
    }
    tx.execute(
        "UPDATE novel SET initialized = 1, last_update = ? WHERE _id = ?",
        params![now, novel_id],
    )?;
    tx.commit()?;
    Ok(added)
}

/// Marks chapters read or unread. Unread also clears the locator and progress, so it starts over.
pub fn set_chapters_read(conn: &Connection, ids: &[i64], read: bool) -> Result<()> {
    for id in ids {
        if read {
            conn.execute("UPDATE novel_chapter SET read = 1 WHERE _id = ?", [id])?;
        } else {
            conn.execute(
                "UPDATE novel_chapter SET read = 0, locator = NULL, progress = 0 WHERE _id = ?",
                [id],
            )?;
        }
    }
    Ok(())
}

pub fn set_chapters_bookmark(conn: &Connection, ids: &[i64], bookmark: bool) -> Result<()> {
    for id in ids {
        conn.execute(
            "UPDATE novel_chapter SET bookmark = ? WHERE _id = ?",
            params![bookmark as i64, id],
        )?;
    }
    Ok(())
}

/// Marks every chapter before this one (source order) read.
pub fn mark_previous_read(conn: &Connection, chapter_id: i64) -> Result<()> {
    let Some(c) = chapter(conn, chapter_id)? else {
        return Ok(());
    };
    conn.execute(
        "UPDATE novel_chapter SET read = 1 WHERE novel_id = ? AND source_order < ?",
        params![c.novel_id, c.source_order],
    )?;
    Ok(())
}

pub fn set_chapter_downloaded(conn: &Connection, chapter_id: i64, downloaded: bool) -> Result<()> {
    conn.execute(
        "UPDATE novel_chapter SET downloaded = ? WHERE _id = ?",
        params![downloaded as i64, chapter_id],
    )?;
    Ok(())
}

/// One reader progress write: the locator JSON, the progress inside the chapter and whether the chapter counts as
/// read now (which never clears it).
#[derive(Debug, Clone, PartialEq)]
pub struct Progress {
    pub locator: Option<String>,
    pub progress: f64,
    pub mark_read: bool,
    /// Reading time since the previous write, added to the history's total.
    pub read_ms: i64,
}

/// One progress write from the reader: locator and progress, the read mark, `last_read` and history. Incognito
/// callers skip this entirely.
pub fn save_progress(conn: &Connection, chapter_id: i64, p: &Progress, time: i64) -> Result<()> {
    let Some(c) = chapter(conn, chapter_id)? else {
        return Ok(());
    };
    conn.execute(
        "UPDATE novel_chapter SET locator = ?, progress = ?, read = ?, last_read = ? WHERE _id = ?",
        params![
            p.locator,
            p.progress.clamp(0.0, 1.0),
            (c.read || p.mark_read) as i64,
            c.last_read.max(time),
            chapter_id
        ],
    )?;
    conn.execute(
        "INSERT INTO novel_history(chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?) \
         ON CONFLICT(chapter_id) DO UPDATE SET last_read = MAX(last_read, excluded.last_read), \
         read_duration_ms = read_duration_ms + excluded.read_duration_ms",
        params![chapter_id, time, p.read_ms.max(0)],
    )?;
    Ok(())
}

// ── History and updates ───────────────────────────────────────────────────────────────────────

/// A history entry: the novel with the chapter last read.
#[derive(Debug, Clone, PartialEq)]
pub struct HistoryEntry {
    pub novel_id: i64,
    pub source_id: i64,
    pub kind: NovelKind,
    pub title: String,
    pub cover_url: Option<String>,
    pub chapter_id: i64,
    pub chapter_name: String,
    pub chapter_number: f64,
    pub chapter_read: bool,
    pub chapter_progress: f64,
    pub last_read: i64,
    /// Reading time over the whole novel.
    pub read_duration_ms: i64,
}

/// The reading history, newest first, one entry per novel (its latest chapter).
pub fn history(conn: &Connection, limit: i64) -> Result<Vec<HistoryEntry>> {
    let mut stmt = conn.prepare(
        "SELECT n._id, n.source_id, n.kind, n.title, n.cover_url, c._id, c.name, c.number, c.read, c.progress, \
         h.last_read, (SELECT COALESCE(SUM(h3.read_duration_ms), 0) FROM novel_history h3 \
            JOIN novel_chapter c3 ON c3._id = h3.chapter_id WHERE c3.novel_id = n._id) \
         FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id JOIN novel n ON n._id = c.novel_id \
         WHERE h.last_read = (SELECT MAX(h2.last_read) FROM novel_history h2 \
            JOIN novel_chapter c2 ON c2._id = h2.chapter_id WHERE c2.novel_id = n._id) \
         GROUP BY n._id ORDER BY h.last_read DESC LIMIT ?",
    )?;
    let rows = stmt
        .query_map([limit], |r| {
            Ok(HistoryEntry {
                novel_id: r.get(0)?,
                source_id: r.get(1)?,
                kind: NovelKind::from_db(r.get(2)?),
                title: r.get(3)?,
                cover_url: r.get(4)?,
                chapter_id: r.get(5)?,
                chapter_name: r.get(6)?,
                chapter_number: r.get(7)?,
                chapter_read: r.get::<_, i64>(8)? != 0,
                chapter_progress: r.get(9)?,
                last_read: r.get(10)?,
                read_duration_ms: r.get(11)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// Clears the reading history of one novel (read marks stay).
pub fn remove_history(conn: &Connection, novel_id: i64) -> Result<()> {
    conn.execute(
        "DELETE FROM novel_history WHERE chapter_id IN (SELECT _id FROM novel_chapter WHERE novel_id = ?)",
        [novel_id],
    )?;
    Ok(())
}

pub fn clear_history(conn: &Connection) -> Result<()> {
    conn.execute("DELETE FROM novel_history", [])?;
    Ok(())
}

/// A chapter that appeared after the novel was added.
#[derive(Debug, Clone, PartialEq)]
pub struct UpdateEntry {
    pub novel_id: i64,
    pub kind: NovelKind,
    pub title: String,
    pub cover_url: Option<String>,
    pub chapter_id: i64,
    pub chapter_name: String,
    pub chapter_number: f64,
    pub date_fetch: i64,
    pub date_upload: i64,
    pub read: bool,
    pub bookmark: bool,
    pub downloaded: bool,
}

/// New chapters of library novels (fetched after the first sync), newest first, since `since_ms`.
pub fn updates(conn: &Connection, since_ms: i64, limit: i64) -> Result<Vec<UpdateEntry>> {
    let mut stmt = conn.prepare(
        "SELECT n._id, n.kind, n.title, n.cover_url, c._id, c.name, c.number, c.date_fetch, c.date_upload, c.read, \
         c.bookmark, c.downloaded FROM novel_chapter c JOIN novel n ON n._id = c.novel_id \
         WHERE n.favorite = 1 AND c.date_fetch > 0 AND c.date_fetch >= ? AND c.date_fetch > n.date_added \
         ORDER BY c.date_fetch DESC, c.source_order DESC LIMIT ?",
    )?;
    let rows = stmt
        .query_map(params![since_ms, limit], |r| {
            Ok(UpdateEntry {
                novel_id: r.get(0)?,
                kind: NovelKind::from_db(r.get(1)?),
                title: r.get(2)?,
                cover_url: r.get(3)?,
                chapter_id: r.get(4)?,
                chapter_name: r.get(5)?,
                chapter_number: r.get(6)?,
                date_fetch: r.get(7)?,
                date_upload: r.get(8)?,
                read: r.get::<_, i64>(9)? != 0,
                bookmark: r.get::<_, i64>(10)? != 0,
                downloaded: r.get::<_, i64>(11)? != 0,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

// ── Categories ────────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
pub struct CategoryRow {
    pub id: i64,
    pub name: String,
    pub sort: i64,
    pub flags: i64,
    pub sync_uuid: String,
}

pub fn categories(conn: &Connection) -> Result<Vec<CategoryRow>> {
    let mut stmt = conn.prepare("SELECT _id, name, sort, flags, sync_uuid FROM novel_category ORDER BY sort, _id")?;
    let rows = stmt
        .query_map([], |r| {
            Ok(CategoryRow {
                id: r.get(0)?,
                name: r.get(1)?,
                sort: r.get(2)?,
                flags: r.get(3)?,
                sync_uuid: r.get(4)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// A new category at the end.
pub fn create_category(conn: &Connection, name: &str) -> Result<CategoryRow> {
    let sort: i64 = conn.query_row("SELECT COALESCE(MAX(sort), -1) + 1 FROM novel_category", [], |r| {
        r.get(0)
    })?;
    conn.execute(
        "INSERT INTO novel_category(name, sort) VALUES (?, ?)",
        params![name, sort],
    )?;
    let id = conn.last_insert_rowid();
    Ok(categories(conn)?
        .into_iter()
        .find(|c| c.id == id)
        .expect("row just inserted"))
}

pub fn rename_category(conn: &Connection, id: i64, name: &str) -> Result<()> {
    conn.execute("UPDATE novel_category SET name = ? WHERE _id = ?", params![name, id])?;
    Ok(())
}

pub fn delete_category(conn: &Connection, id: i64) -> Result<()> {
    conn.execute("DELETE FROM novel_category WHERE _id = ?", [id])?;
    Ok(())
}

/// Sets the order of all categories to the given id order.
pub fn reorder_categories(conn: &Connection, ids: &[i64]) -> Result<()> {
    for (i, id) in ids.iter().enumerate() {
        conn.execute(
            "UPDATE novel_category SET sort = ? WHERE _id = ?",
            params![i as i64, id],
        )?;
    }
    Ok(())
}

/// Replaces the categories of each novel.
pub fn set_categories(conn: &Connection, novel_ids: &[i64], category_ids: &[i64]) -> Result<()> {
    for n in novel_ids {
        conn.execute("DELETE FROM novel_categories WHERE novel_id = ?", [n])?;
        for c in category_ids {
            conn.execute(
                "INSERT OR IGNORE INTO novel_categories(novel_id, category_id) VALUES (?, ?)",
                params![n, c],
            )?;
        }
    }
    Ok(())
}

pub fn category_ids(conn: &Connection, novel_id: i64) -> Result<Vec<i64>> {
    let mut stmt = conn.prepare("SELECT category_id FROM novel_categories WHERE novel_id = ? ORDER BY category_id")?;
    let rows = stmt
        .query_map([novel_id], |r| r.get(0))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// Takes novels out of the library (their categories go too).
pub fn remove_from_library(conn: &Connection, ids: &[i64]) -> Result<()> {
    for id in ids {
        conn.execute("UPDATE novel SET favorite = 0 WHERE _id = ?", [id])?;
        conn.execute("DELETE FROM novel_categories WHERE novel_id = ?", [id])?;
    }
    Ok(())
}

// ── Tracks ────────────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
pub struct TrackRow {
    pub id: i64,
    pub novel_id: i64,
    pub tracker_id: i64,
    pub remote_id: i64,
    pub library_id: Option<i64>,
    pub title: String,
    pub last_chapter_read: f64,
    pub total_chapters: i64,
    pub status: i64,
    pub score: f64,
    pub remote_url: String,
    pub start_date: i64,
    pub finish_date: i64,
    pub private: bool,
}

pub fn tracks(conn: &Connection, novel_id: i64) -> Result<Vec<TrackRow>> {
    let mut stmt = conn.prepare(
        "SELECT _id, novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, total_chapters, status, \
         score, remote_url, start_date, finish_date, private FROM novel_track WHERE novel_id = ? ORDER BY tracker_id",
    )?;
    let rows = stmt
        .query_map([novel_id], |r| {
            Ok(TrackRow {
                id: r.get(0)?,
                novel_id: r.get(1)?,
                tracker_id: r.get(2)?,
                remote_id: r.get(3)?,
                library_id: r.get(4)?,
                title: r.get(5)?,
                last_chapter_read: r.get(6)?,
                total_chapters: r.get(7)?,
                status: r.get(8)?,
                score: r.get(9)?,
                remote_url: r.get(10)?,
                start_date: r.get(11)?,
                finish_date: r.get(12)?,
                private: r.get::<_, i64>(13)? != 0,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// Inserts or replaces the novel's record for that tracker (one per tracker).
pub fn save_track(conn: &Connection, t: &TrackRow) -> Result<()> {
    conn.execute(
        "INSERT INTO novel_track(novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, \
         total_chapters, status, score, remote_url, start_date, finish_date, private) \
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        params![
            t.novel_id,
            t.tracker_id,
            t.remote_id,
            t.library_id,
            t.title,
            t.last_chapter_read,
            t.total_chapters,
            t.status,
            t.score,
            t.remote_url,
            t.start_date,
            t.finish_date,
            t.private as i64
        ],
    )?;
    Ok(())
}

pub fn delete_track(conn: &Connection, novel_id: i64, tracker_id: i64) -> Result<()> {
    conn.execute(
        "DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?",
        params![novel_id, tracker_id],
    )?;
    Ok(())
}

// ── Plugin repositories ───────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
pub struct SourceRepoRow {
    pub url: String,
    pub name: String,
    /// `lnreader`.
    pub kind: String,
    pub added_at: i64,
    pub position: i64,
}

pub fn source_repos(conn: &Connection) -> Result<Vec<SourceRepoRow>> {
    let mut stmt =
        conn.prepare("SELECT url, name, kind, added_at, position FROM novel_source_repo ORDER BY position, added_at")?;
    let rows = stmt
        .query_map([], |r| {
            Ok(SourceRepoRow {
                url: r.get(0)?,
                name: r.get(1)?,
                kind: r.get(2)?,
                added_at: r.get(3)?,
                position: r.get(4)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

/// Adds a repository, or updates the name and kind of the one with the same url (keeping its position).
pub fn save_source_repo(conn: &Connection, url: &str, name: &str, kind: &str) -> Result<()> {
    let updated = conn.execute(
        "UPDATE novel_source_repo SET name = ?, kind = ? WHERE url = ?",
        params![name, kind, url],
    )?;
    if updated == 0 {
        let position: i64 = conn.query_row(
            "SELECT COALESCE(MAX(position), -1) + 1 FROM novel_source_repo",
            [],
            |r| r.get(0),
        )?;
        conn.execute(
            "INSERT INTO novel_source_repo(url, name, kind, added_at, position) VALUES (?, ?, ?, ?, ?)",
            params![url, name, kind, now_ms(), position],
        )?;
    }
    Ok(())
}

pub fn remove_source_repo(conn: &Connection, url: &str) -> Result<()> {
    conn.execute("DELETE FROM novel_source_repo WHERE url = ?", [url])?;
    Ok(())
}

/// Sets the order of all repositories to the given url order.
pub fn reorder_source_repos(conn: &Connection, urls: &[String]) -> Result<()> {
    for (i, url) in urls.iter().enumerate() {
        conn.execute(
            "UPDATE novel_source_repo SET position = ? WHERE url = ?",
            params![i as i64, url],
        )?;
    }
    Ok(())
}

// ── Local books ───────────────────────────────────────────────────────────────────────────────

/// A book already imported with this file hash (`file_sha256`), whatever its path says.
pub fn book_by_sha(conn: &Connection, sha256: &str) -> Result<Option<NovelRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {NOVEL_COLS} FROM novel n WHERE n.file_sha256 = ? ORDER BY n._id LIMIT 1"),
            [sha256],
            novel_row,
        )
        .optional()?)
}

/// Points a book at its file (a re-import of a missing file, or a first import).
pub fn set_book_file(conn: &Connection, id: i64, path: Option<&str>, sha256: Option<&str>) -> Result<()> {
    conn.execute(
        "UPDATE novel SET file_path = ?, file_sha256 = COALESCE(?, file_sha256) WHERE _id = ?",
        params![path, sha256, id],
    )?;
    Ok(())
}

// ── Desktop: plugin storage ───────────────────────────────────────────────────────────────────

pub fn storage_get(conn: &Connection, plugin_id: &str, key: &str) -> Result<Option<String>> {
    Ok(conn
        .query_row(
            "SELECT value FROM desktop_novel_plugin_storage WHERE plugin_id = ? AND key = ?",
            params![plugin_id, key],
            |r| r.get(0),
        )
        .optional()?)
}

pub fn storage_set(conn: &Connection, plugin_id: &str, key: &str, value: &str) -> Result<()> {
    conn.execute(
        "INSERT INTO desktop_novel_plugin_storage(plugin_id, key, value) VALUES (?, ?, ?) \
         ON CONFLICT(plugin_id, key) DO UPDATE SET value = excluded.value",
        params![plugin_id, key, value],
    )?;
    Ok(())
}

pub fn storage_remove(conn: &Connection, plugin_id: &str, key: &str) -> Result<()> {
    conn.execute(
        "DELETE FROM desktop_novel_plugin_storage WHERE plugin_id = ? AND key = ?",
        params![plugin_id, key],
    )?;
    Ok(())
}

pub fn storage_keys(conn: &Connection, plugin_id: &str) -> Result<Vec<String>> {
    let mut stmt = conn.prepare("SELECT key FROM desktop_novel_plugin_storage WHERE plugin_id = ? ORDER BY key")?;
    let rows = stmt
        .query_map([plugin_id], |r| r.get(0))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

pub fn storage_clear(conn: &Connection, plugin_id: &str) -> Result<()> {
    conn.execute(
        "DELETE FROM desktop_novel_plugin_storage WHERE plugin_id = ?",
        [plugin_id],
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SRC: i64 = 4_242;

    fn db() -> Connection {
        crate::open_in_memory().unwrap()
    }

    fn new(url: &str, title: &str) -> NewNovel {
        NewNovel {
            kind: NovelKind::Web,
            source_id: SRC,
            url: url.into(),
            title: title.into(),
            cover_url: None,
        }
    }

    fn ch(url: &str, n: f64) -> NewChapter {
        NewChapter {
            url: url.into(),
            name: format!("Chapter {n}"),
            number: n,
            volume: -1.0,
            date_upload: 0,
        }
    }

    #[test]
    fn a_source_that_changed_its_id_takes_its_novels_and_stamps_along() {
        let conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        set_favorite(&conn, a.id, true, &[], 5).unwrap();
        // An untouched row browsed under the new id gives way.
        let mut browsed = new("/n/a", "Alpha");
        browsed.source_id = 9;
        network_to_local(&conn, &browsed).unwrap();

        move_source(&conn, SRC, 9).unwrap();
        move_source(&conn, SRC, 9).unwrap();

        assert_eq!(novel_by_url(&conn, 9, "/n/a").unwrap().unwrap().id, a.id);
        assert!(novel_by_url(&conn, SRC, "/n/a").unwrap().is_none());
        let keys: Vec<String> = conn
            .prepare("SELECT DISTINCT key FROM novel_sync_changes WHERE entity = 'novel'")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<std::result::Result<_, _>>()
            .unwrap();
        assert_eq!(keys, vec!["9\n/n/a".to_string()]);
    }

    #[test]
    fn a_novel_the_user_has_under_both_ids_stays_twice() {
        let conn = db();
        for source_id in [SRC, 9] {
            let mut n = new("/n/a", "Alpha");
            n.source_id = source_id;
            let row = network_to_local(&conn, &n).unwrap();
            set_favorite(&conn, row.id, true, &[], 5).unwrap();
        }
        move_source(&conn, SRC, 9).unwrap();
        assert!(novel_by_url(&conn, SRC, "/n/a").unwrap().is_some());
    }

    #[test]
    fn network_to_local_keeps_the_stored_row_and_fills_a_missing_cover() {
        let conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        assert!(!a.favorite && !a.initialized);
        let mut again = new("/n/a", "Renamed");
        again.cover_url = Some("https://novels.example/a.jpg".into());
        let b = network_to_local(&conn, &again).unwrap();
        assert_eq!(b.id, a.id);
        assert_eq!(b.title, "Alpha");
        assert_eq!(b.cover_url.as_deref(), Some("https://novels.example/a.jpg"));
        again.cover_url = Some("https://novels.example/other.jpg".into());
        // Not in the library, so a changed cover replaces the stored one.
        assert_eq!(
            network_to_local(&conn, &again).unwrap().cover_url.as_deref(),
            Some("https://novels.example/other.jpg")
        );
        // A library novel keeps its cover unless the stored one can never load.
        conn.execute(
            "UPDATE novel SET cover_url = 'https://cdn.real.org/old.jpg' WHERE _id = ?",
            [a.id],
        )
        .unwrap();
        set_favorite(&conn, a.id, true, &[], 1).unwrap();
        let mut changed = new("/n/a", "Alpha");
        changed.cover_url = Some("https://cdn.real.org/new.jpg".into());
        assert_eq!(
            network_to_local(&conn, &changed).unwrap().cover_url.as_deref(),
            Some("https://cdn.real.org/old.jpg")
        );
        let mut broken = new("/n/b", "Beta");
        broken.cover_url = Some("/relative/c.jpg".into());
        // (a relative cover is not a loadable kind: it is never stored over a good one, nor does it replace)
        let b2 = network_to_local(&conn, &new("/n/b", "Beta")).unwrap();
        conn.execute(
            "UPDATE novel SET cover_url = 'covers/old.jpg', favorite = 1 WHERE _id = ?",
            [b2.id],
        )
        .unwrap();
        assert_eq!(
            network_to_local(&conn, &broken).unwrap().cover_url.as_deref(),
            Some("covers/old.jpg")
        );
        broken.cover_url = Some("https://cdn.real.org/b.jpg".into());
        assert_eq!(
            network_to_local(&conn, &broken).unwrap().cover_url.as_deref(),
            Some("https://cdn.real.org/b.jpg")
        );
        assert!(cover_is_invalid("covers/old.jpg") && cover_is_invalid("https://x.invalid/a.jpg"));
        assert!(!cover_is_invalid("https://cdn.real.org/a.jpg") && !cover_is_invalid("data:image/png;base64,AA"));
    }

    #[test]
    fn details_merge_and_initialize() {
        let conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        let d = NovelDetails {
            author: Some("A. Writer".into()),
            genres: Some(vec!["Fantasy".into(), "Slice of life".into()]),
            status: Some(1),
            ..Default::default()
        };
        let n = update_details(&conn, a.id, &d, 1_000).unwrap().unwrap();
        assert_eq!(n.title, "Alpha");
        assert_eq!(n.author.as_deref(), Some("A. Writer"));
        assert_eq!(n.genres(), vec!["Fantasy", "Slice of life"]);
        assert!(n.initialized);
        assert_eq!(n.last_update, 1_000);
        // Nothing given keeps what is stored.
        let n = update_details(&conn, a.id, &NovelDetails::default(), 2_000)
            .unwrap()
            .unwrap();
        assert_eq!(n.author.as_deref(), Some("A. Writer"));
        assert_eq!(update_details(&conn, 999, &d, 1).unwrap(), None);
    }

    #[test]
    fn first_sync_is_not_new_and_later_ones_are() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        assert_eq!(
            sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0)], 100).unwrap(),
            0
        );
        let list = chapters(&conn, a.id).unwrap();
        assert_eq!(list.len(), 2);
        assert!(list.iter().all(|c| c.date_fetch == 0));
        assert_eq!(
            sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0), ch("/3", 3.0)], 200).unwrap(),
            1
        );
        let list = chapters(&conn, a.id).unwrap();
        assert_eq!(list.iter().map(|c| c.date_fetch).collect::<Vec<_>>(), vec![0, 0, 200]);
        assert_eq!(list.iter().map(|c| c.source_order).collect::<Vec<_>>(), vec![0, 1, 2]);
    }

    #[test]
    fn sync_keeps_state_and_drops_untouched_chapters() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0), ch("/3", 3.0)], 1).unwrap();
        let list = chapters(&conn, a.id).unwrap();
        set_chapters_read(&conn, &[list[0].id], true).unwrap();
        set_chapters_bookmark(&conn, &[list[1].id], true).unwrap();
        // The source now lists only /3, reordered and renamed.
        let mut renamed = ch("/3", 3.0);
        renamed.name = "Three".into();
        sync_chapters(&mut conn, a.id, &[renamed], 2).unwrap();
        let list = chapters(&conn, a.id).unwrap();
        // /1 is read and /2 is bookmarked: both stay.
        assert_eq!(list.len(), 3);
        let three = list.iter().find(|c| c.url == "/3").unwrap();
        assert_eq!(three.name, "Three");
        assert_eq!(three.source_order, 0);
        // A chapter with history stays too.
        let two = list.iter().find(|c| c.url == "/2").unwrap().id;
        set_chapters_bookmark(&conn, &[two], false).unwrap();
        save_progress(
            &conn,
            two,
            &Progress {
                locator: None,
                progress: 0.0,
                mark_read: false,
                read_ms: 5,
            },
            9,
        )
        .unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/3", 3.0)], 3).unwrap();
        assert_eq!(chapters(&conn, a.id).unwrap().len(), 3);
        remove_history(&conn, a.id).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/3", 3.0)], 4).unwrap();
        assert_eq!(chapters(&conn, a.id).unwrap().len(), 2);
    }

    #[test]
    fn progress_writes_history_and_never_unreads() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0)], 1).unwrap();
        let first = chapters(&conn, a.id).unwrap()[0].id;
        let write = |progress: f64, mark_read: bool, read_ms: i64, at: i64| {
            save_progress(
                &conn,
                first,
                &Progress {
                    locator: Some(r#"{"chapter":"/1","block":3,"offset":10,"progression":0.4}"#.into()),
                    progress,
                    mark_read,
                    read_ms,
                },
                at,
            )
            .unwrap()
        };
        write(0.4, false, 1_000, 50);
        let c = chapter(&conn, first).unwrap().unwrap();
        assert!(!c.read);
        assert_eq!(c.progress, 0.4);
        assert_eq!(c.last_read, 50);
        write(1.7, true, 500, 60);
        let c = chapter(&conn, first).unwrap().unwrap();
        assert!(c.read);
        assert_eq!(c.progress, 1.0);
        // A later write without the mark keeps it read, and an older time keeps the later last_read.
        write(0.2, false, 0, 10);
        let c = chapter(&conn, first).unwrap().unwrap();
        assert!(c.read);
        assert_eq!(c.last_read, 60);
        let h = history(&conn, 10).unwrap();
        assert_eq!(h.len(), 1);
        assert_eq!(h[0].last_read, 60);
        assert_eq!(h[0].read_duration_ms, 1_500);
        assert_eq!(h[0].chapter_id, first);
        // Unread clears the locator and progress.
        set_chapters_read(&conn, &[first], false).unwrap();
        let c = chapter(&conn, first).unwrap().unwrap();
        assert!(!c.read && c.locator.is_none() && c.progress == 0.0);
    }

    #[test]
    fn mark_previous_follows_source_order() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0), ch("/3", 3.0)], 1).unwrap();
        let list = chapters(&conn, a.id).unwrap();
        mark_previous_read(&conn, list[2].id).unwrap();
        let read: Vec<bool> = chapters(&conn, a.id).unwrap().iter().map(|c| c.read).collect();
        assert_eq!(read, vec![true, true, false]);
    }

    #[test]
    fn library_counts_progress_and_new_chapters() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "alpha")).unwrap();
        let mut light = new("/n/b", "Beta");
        light.kind = NovelKind::Light;
        let b = network_to_local(&conn, &light).unwrap();
        network_to_local(&conn, &new("/n/c", "Not in library")).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0)], 1).unwrap();
        let cat = create_category(&conn, "Reading").unwrap();
        set_favorite(&conn, a.id, true, &[cat.id], 1_000).unwrap();
        set_favorite(&conn, b.id, true, &[], 1_000).unwrap();
        // A new chapter after it was added, and one in progress.
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0), ch("/3", 3.0)], 2_000).unwrap();
        let first = chapters(&conn, a.id).unwrap()[0].id;
        save_progress(
            &conn,
            first,
            &Progress {
                locator: None,
                progress: 0.5,
                mark_read: false,
                read_ms: 0,
            },
            500,
        )
        .unwrap();
        let lib = library(&conn, None).unwrap();
        assert_eq!(
            lib.iter().map(|e| e.novel.title.as_str()).collect::<Vec<_>>(),
            ["alpha", "Beta"]
        );
        let e = &lib[0];
        assert_eq!((e.total, e.unread, e.read_count), (3, 3, 0));
        assert_eq!(e.category_ids, vec![cat.id]);
        assert_eq!(e.new_chapters, 1);
        assert_eq!(e.latest_fetch, 2_000);
        assert!((e.progress - 0.5 / 3.0).abs() < 1e-9);
        let only_light = library(&conn, Some(&[NovelKind::Light])).unwrap();
        assert_eq!(only_light.len(), 1);
        assert_eq!(only_light[0].novel.id, b.id);
        assert!(library(&conn, Some(&[])).unwrap().is_empty());

        let ups = updates(&conn, 0, 50).unwrap();
        assert_eq!(ups.len(), 1);
        assert_eq!(ups[0].chapter_name, "Chapter 3");

        // Removing from the library clears categories and the entry.
        remove_from_library(&conn, &[a.id]).unwrap();
        assert!(category_ids(&conn, a.id).unwrap().is_empty());
        assert_eq!(library(&conn, None).unwrap().len(), 1);
    }

    #[test]
    fn categories_crud_and_assignment() {
        let conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        let one = create_category(&conn, "One").unwrap();
        let two = create_category(&conn, "Two").unwrap();
        assert_eq!((one.sort, two.sort), (0, 1));
        assert_ne!(one.sync_uuid, two.sync_uuid);
        reorder_categories(&conn, &[two.id, one.id]).unwrap();
        let names: Vec<_> = categories(&conn).unwrap().into_iter().map(|c| c.name).collect();
        assert_eq!(names, ["Two", "One"]);
        rename_category(&conn, one.id, "Uno").unwrap();
        set_categories(&conn, &[a.id], &[one.id, two.id, one.id]).unwrap();
        assert_eq!(category_ids(&conn, a.id).unwrap(), vec![one.id, two.id]);
        delete_category(&conn, one.id).unwrap();
        assert_eq!(category_ids(&conn, a.id).unwrap(), vec![two.id]);
    }

    #[test]
    fn external_ids_tracks_and_repos() {
        let conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        set_external_ids(&conn, a.id, &[("anilist", "1"), ("isbn", "9780000000000")]).unwrap();
        set_external_ids(&conn, a.id, &[("anilist", "2")]).unwrap();
        assert_eq!(
            external_ids(&conn, a.id).unwrap(),
            vec![("anilist".into(), "2".into()), ("isbn".into(), "9780000000000".into())]
        );

        let track = TrackRow {
            id: 0,
            novel_id: a.id,
            tracker_id: 2,
            remote_id: 77,
            library_id: None,
            title: "Alpha".into(),
            last_chapter_read: 3.0,
            total_chapters: 10,
            status: 1,
            score: 8.0,
            remote_url: String::new(),
            start_date: 0,
            finish_date: 0,
            private: false,
        };
        save_track(&conn, &track).unwrap();
        save_track(
            &conn,
            &TrackRow {
                score: 9.0,
                ..track.clone()
            },
        )
        .unwrap();
        let tracks = tracks(&conn, a.id).unwrap();
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].score, 9.0);
        delete_track(&conn, a.id, 2).unwrap();
        assert!(super::tracks(&conn, a.id).unwrap().is_empty());

        save_source_repo(&conn, "https://novels.example/a.json", "A", "lnreader").unwrap();
        save_source_repo(&conn, "https://novels.example/b.json", "B", "lnreader").unwrap();
        save_source_repo(&conn, "https://novels.example/a.json", "A renamed", "lnreader").unwrap();
        let repos = source_repos(&conn).unwrap();
        assert_eq!(
            repos.iter().map(|r| r.name.as_str()).collect::<Vec<_>>(),
            ["A renamed", "B"]
        );
        reorder_source_repos(
            &conn,
            &[
                "https://novels.example/b.json".into(),
                "https://novels.example/a.json".into(),
            ],
        )
        .unwrap();
        assert_eq!(source_repos(&conn).unwrap()[0].name, "B");
        remove_source_repo(&conn, "https://novels.example/b.json").unwrap();
        assert_eq!(source_repos(&conn).unwrap().len(), 1);
    }

    #[test]
    fn history_is_one_entry_per_novel_and_clears() {
        let mut conn = db();
        let a = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        let b = network_to_local(&conn, &new("/n/b", "Beta")).unwrap();
        sync_chapters(&mut conn, a.id, &[ch("/1", 1.0), ch("/2", 2.0)], 1).unwrap();
        sync_chapters(&mut conn, b.id, &[ch("/1", 1.0)], 1).unwrap();
        let p = Progress {
            locator: None,
            progress: 0.1,
            mark_read: false,
            read_ms: 10,
        };
        let a_chapters = chapters(&conn, a.id).unwrap();
        save_progress(&conn, a_chapters[0].id, &p, 10).unwrap();
        save_progress(&conn, a_chapters[1].id, &p, 30).unwrap();
        save_progress(&conn, chapters(&conn, b.id).unwrap()[0].id, &p, 20).unwrap();
        let h = history(&conn, 10).unwrap();
        assert_eq!(
            h.iter().map(|e| (e.title.as_str(), e.last_read)).collect::<Vec<_>>(),
            [("Alpha", 30), ("Beta", 20)]
        );
        assert_eq!(h[0].chapter_id, a_chapters[1].id);
        assert_eq!(h[0].read_duration_ms, 20);
        remove_history(&conn, a.id).unwrap();
        assert_eq!(history(&conn, 10).unwrap().len(), 1);
        clear_history(&conn).unwrap();
        assert!(history(&conn, 10).unwrap().is_empty());
    }

    #[test]
    fn update_queue_skips_books_and_applies_the_rules() {
        use yorin_core::library_update::UpdateRules;
        let mut conn = db();
        let plain = network_to_local(&conn, &new("/n/a", "Alpha")).unwrap();
        let done = network_to_local(&conn, &new("/n/b", "Beta")).unwrap();
        let book = network_to_local(
            &conn,
            &NewNovel {
                kind: NovelKind::Book,
                source_id: 7,
                url: "sha256:aa".into(),
                title: "A book".into(),
                cover_url: None,
            },
        )
        .unwrap();
        for n in [&plain, &done, &book] {
            set_favorite(&conn, n.id, true, &[], 1).unwrap();
        }
        update_details(
            &conn,
            done.id,
            &NovelDetails {
                status: Some(2),
                ..Default::default()
            },
            1,
        )
        .unwrap();
        sync_chapters(&mut conn, plain.id, &[ch("/1", 1.0)], 1).unwrap();
        let q = update_queue(&conn, None, &UpdateRules::everything(), 7).unwrap();
        assert_eq!(q.check.len(), 2);
        let mut rules = UpdateRules::everything();
        rules.restrictions.completed = true;
        let q = update_queue(&conn, None, &rules, 7).unwrap();
        assert_eq!(q.check.iter().map(|e| e.novel.id).collect::<Vec<_>>(), vec![plain.id]);
        assert_eq!(q.skipped.len(), 1);
        assert_eq!(q.skipped[0].0.novel.id, done.id);
        // A category update only looks at that category.
        let cat = create_category(&conn, "C").unwrap();
        set_categories(&conn, &[done.id], &[cat.id]).unwrap();
        let q = update_queue(&conn, Some(cat.id as u32), &UpdateRules::everything(), 7).unwrap();
        assert_eq!(q.check.len(), 1);
        assert_eq!(q.check[0].novel.id, done.id);
    }

    #[test]
    fn books_match_by_sha_and_delete_with_their_rows() {
        let mut conn = db();
        let book = network_to_local(
            &conn,
            &NewNovel {
                kind: NovelKind::Book,
                source_id: 7,
                url: "sha256:abc".into(),
                title: "A book".into(),
                cover_url: None,
            },
        )
        .unwrap();
        set_book_file(&conn, book.id, Some("/books/abc.epub"), Some("abc")).unwrap();
        sync_chapters(&mut conn, book.id, &[ch("a.xhtml", 1.0)], 1).unwrap();
        let found = book_by_sha(&conn, "abc").unwrap().unwrap();
        assert_eq!(found.id, book.id);
        // The file went missing: the path clears, the sha stays, a re-import points it again.
        set_book_file(&conn, book.id, None, None).unwrap();
        let found = book_by_sha(&conn, "abc").unwrap().unwrap();
        assert!(found.file_path.is_none());
        assert!(book_by_sha(&conn, "zzz").unwrap().is_none());
        delete_novel(&conn, book.id).unwrap();
        assert!(chapters(&conn, book.id).unwrap().is_empty());
        assert!(novel(&conn, book.id).unwrap().is_none());
    }

    #[test]
    fn plugin_storage_is_per_plugin() {
        let conn = db();
        storage_set(&conn, "p1", "k", "1").unwrap();
        storage_set(&conn, "p1", "k", "2").unwrap();
        storage_set(&conn, "p1", "j", "3").unwrap();
        storage_set(&conn, "p2", "k", "9").unwrap();
        assert_eq!(storage_get(&conn, "p1", "k").unwrap().as_deref(), Some("2"));
        assert_eq!(storage_keys(&conn, "p1").unwrap(), ["j", "k"]);
        storage_remove(&conn, "p1", "j").unwrap();
        storage_clear(&conn, "p1").unwrap();
        assert_eq!(storage_get(&conn, "p1", "k").unwrap(), None);
        assert_eq!(storage_get(&conn, "p2", "k").unwrap().as_deref(), Some("9"));
    }

    #[test]
    fn kind_round_trip() {
        for k in [NovelKind::Web, NovelKind::Light, NovelKind::Book] {
            assert_eq!(NovelKind::from_db(k.to_db()), k);
        }
        assert_eq!(NovelKind::from_db(99), NovelKind::Web);
    }
}
