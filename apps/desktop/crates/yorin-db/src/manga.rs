//! The manga repository: the queries behind the library, manga page, reader, history and updates. Ports of the
//! iOS `AppDatabase` (+Recents) queries over the same tables, so both apps read and write a file the same way.
//!
//! Types derive `specta::Type` and serialise camelCase: they cross IPC unchanged (`src/lib/api/types.ts`).
//! Row ids are `u32` and times `f64` (Unix ms) so TypeScript gets plain numbers; source ids are strings.

use rusqlite::{params, Connection, OptionalExtension, Row};
use serde::{Deserialize, Serialize};
use specta::Type;

use crate::Result;
pub use yorin_core::library_update::Schedule;

pub fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// What a source returned for a manga (the SDK's `SManga`).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct NetworkManga {
    pub url: String,
    pub title: String,
    pub artist: Option<String>,
    pub author: Option<String>,
    pub description: Option<String>,
    pub genre: Option<String>,
    pub status: i32,
    pub thumbnail_url: Option<String>,
    pub update_strategy: i32,
}

/// What a source returned for a chapter (the SDK's `SChapter`).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct NetworkChapter {
    pub url: String,
    pub name: String,
    pub date_upload: i64,
    pub chapter_number: f32,
    pub scanlator: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct MangaRow {
    pub id: u32,
    pub source_id: String,
    pub url: String,
    pub title: String,
    pub author: Option<String>,
    pub artist: Option<String>,
    pub description: Option<String>,
    pub genre: Option<String>,
    pub status: i32,
    pub thumbnail_url: Option<String>,
    pub favorite: bool,
    pub initialized: bool,
    pub last_update: Option<f64>,
    pub date_added: Option<f64>,
    pub filtered_scanlators: Option<String>,
}

const MANGA_COLS: &str = "m._id, m.source, m.url, m.title, m.author, m.artist, m.description, m.genre, m.status, \
     m.thumbnail_url, m.favorite, m.initialized, m.last_update, m.date_added, m.filtered_scanlators";

fn manga_row(r: &Row<'_>, o: usize) -> rusqlite::Result<MangaRow> {
    Ok(MangaRow {
        id: r.get::<_, i64>(o)? as u32,
        source_id: r.get::<_, i64>(o + 1)?.to_string(),
        url: r.get(o + 2)?,
        title: r.get(o + 3)?,
        author: r.get(o + 4)?,
        artist: r.get(o + 5)?,
        description: r.get(o + 6)?,
        genre: r.get(o + 7)?,
        status: r.get(o + 8)?,
        thumbnail_url: r.get(o + 9)?,
        favorite: r.get::<_, i64>(o + 10)? != 0,
        initialized: r.get(o + 11)?,
        last_update: r.get::<_, Option<i64>>(o + 12)?.map(|v| v as f64),
        date_added: r.get::<_, Option<i64>>(o + 13)?.map(|v| v as f64),
        filtered_scanlators: r.get(o + 14)?,
    })
}

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ChapterRow {
    pub id: u32,
    pub manga_id: u32,
    pub url: String,
    pub name: String,
    pub scanlator: Option<String>,
    pub read: bool,
    pub bookmark: bool,
    pub last_page_read: i32,
    pub pages_left: i32,
    pub chapter_number: f64,
    pub source_order: i32,
    pub date_upload: f64,
    pub date_fetch: f64,
}

const CHAPTER_COLS: &str = "c._id, c.manga_id, c.url, c.name, c.scanlator, c.read, c.bookmark, c.last_page_read, \
     c.pages_left, c.chapter_number, c.source_order, c.date_upload, c.date_fetch";

fn chapter_row(r: &Row<'_>, o: usize) -> rusqlite::Result<ChapterRow> {
    Ok(ChapterRow {
        id: r.get::<_, i64>(o)? as u32,
        manga_id: r.get::<_, i64>(o + 1)? as u32,
        url: r.get(o + 2)?,
        name: r.get(o + 3)?,
        scanlator: r.get(o + 4)?,
        read: r.get(o + 5)?,
        bookmark: r.get(o + 6)?,
        last_page_read: r.get(o + 7)?,
        pages_left: r.get(o + 8)?,
        chapter_number: r.get(o + 9)?,
        source_order: r.get(o + 10)?,
        date_upload: r.get::<_, i64>(o + 11)? as f64,
        date_fetch: r.get::<_, i64>(o + 12)? as f64,
    })
}

// MARK: manga

pub fn manga(conn: &Connection, id: i64) -> Result<Option<MangaRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {MANGA_COLS} FROM mangas m WHERE m._id = ?"),
            [id],
            |r| manga_row(r, 0),
        )
        .optional()?)
}

pub fn manga_by_url(conn: &Connection, source: i64, url: &str) -> Result<Option<MangaRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {MANGA_COLS} FROM mangas m WHERE m.url = ? AND m.source = ?"),
            params![url, source],
            |r| manga_row(r, 0),
        )
        .optional()?)
}

/// J2K's `networkToLocalManga`: the stored manga for a listing entry, inserted if new; a known manga keeps its
/// data, except that a missing thumbnail is filled in.
pub fn network_to_local(conn: &Connection, source: i64, m: &NetworkManga) -> Result<MangaRow> {
    if let Some(stored) = manga_by_url(conn, source, &m.url)? {
        if !stored.favorite && stored.thumbnail_url.is_none() && m.thumbnail_url.is_some() {
            conn.execute(
                "UPDATE mangas SET thumbnail_url = ? WHERE _id = ?",
                params![m.thumbnail_url, stored.id],
            )?;
            return Ok(MangaRow {
                thumbnail_url: m.thumbnail_url.clone(),
                ..stored
            });
        }
        return Ok(stored);
    }
    conn.execute(
        "INSERT INTO mangas (source, url, artist, author, description, genre, title, status, thumbnail_url, favorite, \
         last_update, initialized, viewer, hideTitle, chapter_flags, date_added, filtered_scanlators, update_strategy) \
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0, 0, 0, 0, 0, NULL, ?)",
        params![
            source,
            m.url,
            m.artist,
            m.author,
            m.description,
            m.genre,
            m.title,
            m.status,
            m.thumbnail_url,
            m.update_strategy
        ],
    )?;
    let id = conn.last_insert_rowid();
    Ok(manga(conn, id)?.expect("inserted manga"))
}

/// Stores the details a source returned (fields it left out keep their value), marks the manga initialized.
pub fn update_details(conn: &Connection, id: i64, m: &NetworkManga) -> Result<()> {
    conn.execute(
        "UPDATE mangas SET title = CASE WHEN ?1 = '' THEN title ELSE ?1 END, \
         author = COALESCE(?2, author), artist = COALESCE(?3, artist), description = COALESCE(?4, description), \
         genre = COALESCE(?5, genre), status = ?6, thumbnail_url = COALESCE(?7, thumbnail_url), \
         update_strategy = ?8, initialized = 1 WHERE _id = ?9",
        params![
            m.title,
            m.author,
            m.artist,
            m.description,
            m.genre,
            m.status,
            m.thumbnail_url,
            m.update_strategy,
            id
        ],
    )?;
    Ok(())
}

/// Adds to or removes from the library. Adding stamps `date_added`; categories are replaced (0 = default).
pub fn set_favorite(conn: &Connection, id: i64, favorite: bool, categories: &[i64]) -> Result<()> {
    if favorite {
        conn.execute(
            "UPDATE mangas SET favorite = 1, date_added = ? WHERE _id = ?",
            params![now_ms(), id],
        )?;
    } else {
        conn.execute("UPDATE mangas SET favorite = 0 WHERE _id = ?", [id])?;
    }
    conn.execute("DELETE FROM mangas_categories WHERE manga_id = ?", [id])?;
    if favorite {
        for c in categories.iter().filter(|c| **c != 0) {
            conn.execute(
                "INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)",
                params![id, c],
            )?;
        }
    }
    Ok(())
}

pub fn category_ids(conn: &Connection, manga_id: i64) -> Result<Vec<u32>> {
    let mut stmt = conn.prepare("SELECT category_id FROM mangas_categories WHERE manga_id = ? ORDER BY category_id")?;
    let ids = stmt.query_map([manga_id], |r| r.get::<_, i64>(0).map(|v| v as u32))?;
    Ok(ids.collect::<rusqlite::Result<_>>()?)
}

// MARK: library

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LibraryEntry {
    pub id: u32,
    pub source_id: String,
    pub source_name: String,
    /// The title's URL on its source: with the source id it names the series across devices (`source\nurl`).
    pub url: String,
    pub title: String,
    pub author: Option<String>,
    pub thumbnail_url: Option<String>,
    pub status: i32,
    pub unread: u32,
    pub read_count: u32,
    pub bookmarks: u32,
    pub total: u32,
    pub last_read: f64,
    pub latest_fetch: f64,
    pub date_added: f64,
    pub last_update: f64,
    pub category_ids: Vec<u32>,
    /// The genres as the source lists them (trimmed, empties dropped), for smart category rules.
    pub genres: Vec<String>,
    /// Each tracker entry's tracker and its own status number (smart categories map them like iOS
    /// `TrackStatusBadge.from`).
    pub tracks: Vec<LibraryTrack>,
    /// When the title was pinned to the top of the library (ms); 0 = not pinned. Sort with
    /// `src/lib/library/pins.ts` `pinnedFirst` after the active sort.
    pub pinned_at: f64,
}

/// One tracker entry of a library title: `manga_sync.sync_id` and `status`.
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LibraryTrack {
    pub sync_id: i32,
    pub status: i32,
}

/// The iOS `librarySQL`: favourites with unread (scanlator filter applied), read, bookmark and total counts.
pub fn library(conn: &Connection) -> Result<Vec<LibraryEntry>> {
    entries(conn, "m.favorite = 1", &[])
}

/// Stored titles that are not in the library, by series key (`source\nurl`): what the binge queue and top lists
/// show for a series that was added from browsing or left the library (iOS `ResolvedSeries.load`). Keys of unknown
/// titles and malformed keys are left out.
pub fn stored_by_keys(conn: &Connection, keys: &[String]) -> Result<Vec<LibraryEntry>> {
    let mut clauses = Vec::new();
    let mut args: Vec<rusqlite::types::Value> = Vec::new();
    for key in keys {
        let Some((source, url)) = key.split_once('\n') else {
            continue;
        };
        let Ok(source) = source.parse::<i64>() else { continue };
        clauses.push("(m.source = ? AND m.url = ?)");
        args.push(source.into());
        args.push(url.to_string().into());
    }
    if clauses.is_empty() {
        return Ok(vec![]);
    }
    entries(conn, &format!("m.favorite = 0 AND ({})", clauses.join(" OR ")), &args)
}

fn entries(conn: &Connection, filter: &str, args: &[rusqlite::types::Value]) -> Result<Vec<LibraryEntry>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT m._id, m.source, COALESCE(s.name, ''), m.title, m.author, m.thumbnail_url, m.status, \
         (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id AND c.read = 0 \
            AND COALESCE(instr(m.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0), \
         (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id AND c.read = 1), \
         (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id AND c.bookmark = 1), \
         (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id), \
         (SELECT MAX(h.history_last_read) FROM history h JOIN chapters c ON c._id = h.history_chapter_id \
            WHERE c.manga_id = m._id), \
         (SELECT MAX(c.date_fetch) FROM chapters c WHERE c.manga_id = m._id), \
         COALESCE(m.date_added, 0), COALESCE(m.last_update, 0), \
         (SELECT GROUP_CONCAT(mc.category_id) FROM mangas_categories mc WHERE mc.manga_id = m._id), m.genre, \
         (SELECT GROUP_CONCAT(t.sync_id || ':' || t.status) FROM manga_sync t WHERE t.manga_id = m._id), m.url, \
         m.pinned_at FROM mangas m LEFT JOIN sources s ON s._id = m.source WHERE {filter} ORDER BY m.title COLLATE NOCASE"
    ))?;
    let rows = stmt.query_map(rusqlite::params_from_iter(args), |r| {
        let cats: Option<String> = r.get(15)?;
        let genre: Option<String> = r.get(16)?;
        let tracks: Option<String> = r.get(17)?;
        Ok(LibraryEntry {
            id: r.get::<_, i64>(0)? as u32,
            source_id: r.get::<_, i64>(1)?.to_string(),
            source_name: r.get(2)?,
            url: r.get(18)?,
            title: r.get(3)?,
            author: r.get(4)?,
            thumbnail_url: r.get(5)?,
            status: r.get(6)?,
            unread: r.get(7)?,
            read_count: r.get(8)?,
            bookmarks: r.get(9)?,
            total: r.get(10)?,
            last_read: r.get::<_, Option<i64>>(11)?.unwrap_or(0) as f64,
            latest_fetch: r.get::<_, Option<i64>>(12)?.unwrap_or(0) as f64,
            date_added: r.get::<_, i64>(13)? as f64,
            last_update: r.get::<_, i64>(14)? as f64,
            category_ids: cats
                .unwrap_or_default()
                .split(',')
                .filter_map(|v| v.parse().ok())
                .collect(),
            genres: genre
                .unwrap_or_default()
                .split(',')
                .map(str::trim)
                .filter(|g| !g.is_empty())
                .map(str::to_string)
                .collect(),
            tracks: tracks
                .unwrap_or_default()
                .split(',')
                .filter_map(|v| {
                    let (sync_id, status) = v.split_once(':')?;
                    Some(LibraryTrack {
                        sync_id: sync_id.parse().ok()?,
                        status: status.parse().ok()?,
                    })
                })
                .collect(),
            pinned_at: crate::library_pins::pinned_at(r.get(19)?) as f64,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// Full-text search over the library (title, author, artist, genre, description), best match first. Each word is
/// a prefix query, so search-as-you-type works.
pub fn search_library(conn: &Connection, query: &str) -> Result<Vec<u32>> {
    let terms: Vec<String> = query
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| !t.is_empty())
        .map(|t| format!("\"{}\"*", t.replace('"', "")))
        .collect();
    if terms.is_empty() {
        return Ok(vec![]);
    }
    let mut stmt = conn.prepare(
        "SELECT m._id FROM desktop_library_fts f JOIN mangas m ON m._id = f.rowid \
         WHERE desktop_library_fts MATCH ? AND m.favorite = 1 ORDER BY bm25(desktop_library_fts, 10.0, 4.0, 4.0, 2.0, 1.0)",
    )?;
    let ids = stmt.query_map([terms.join(" ")], |r| r.get::<_, i64>(0).map(|v| v as u32))?;
    Ok(ids.collect::<rusqlite::Result<_>>()?)
}

pub fn remove_from_library(conn: &Connection, ids: &[i64]) -> Result<()> {
    for id in ids {
        set_favorite(conn, *id, false, &[])?;
    }
    Ok(())
}

// MARK: migration

/// What a migration carries over (J2K's `MigrationFlags`, iOS `MigrationOptions`): a bitmask.
pub const MIGRATE_CHAPTERS: u32 = 0b001;
pub const MIGRATE_CATEGORIES: u32 = 0b010;
pub const MIGRATE_TRACKING: u32 = 0b100;
pub const MIGRATE_ALL: u32 = 0b111;

/// Moves (or copies) a library entry to the same series on another source: J2K's `migrateMangaInternal` as iOS
/// ports it (`AppDatabase.migrate`), in one transaction. The new manga's chapters must already be synced.
/// `replace` ("Migrate") takes the old manga out of the library and keeps its date added; without it ("Copy") both
/// stay. Returns false when either manga is missing.
pub fn migrate(conn: &mut Connection, old_id: i64, new_id: i64, flags: u32, replace: bool) -> Result<bool> {
    let tx = conn.transaction()?;
    let (Some(old), Some(_)) = (manga(&tx, old_id)?, manga(&tx, new_id)?) else {
        return Ok(false);
    };
    if flags & MIGRATE_CHAPTERS != 0 {
        migrate_chapters(&tx, old_id, new_id)?;
    }
    if flags & MIGRATE_CATEGORIES != 0 {
        tx.execute("DELETE FROM mangas_categories WHERE manga_id = ?", [new_id])?;
        tx.execute(
            "INSERT INTO mangas_categories (manga_id, category_id) \
             SELECT ?, category_id FROM mangas_categories WHERE manga_id = ?",
            params![new_id, old_id],
        )?;
    }
    if flags & MIGRATE_TRACKING != 0 {
        tx.execute(
            "INSERT INTO manga_sync (manga_id, sync_id, remote_id, library_id, title, last_chapter_read, \
             total_chapters, status, score, remote_url, start_date, finish_date, private) \
             SELECT ?, sync_id, remote_id, library_id, title, last_chapter_read, total_chapters, status, score, \
             remote_url, start_date, finish_date, private FROM manga_sync WHERE manga_id = ?",
            params![new_id, old_id],
        )?;
    }
    let date_added = if replace {
        tx.execute("UPDATE mangas SET favorite = 0 WHERE _id = ?", [old_id])?;
        // As leaving the library does (`set_favorite`): the old entry keeps no category links.
        tx.execute("DELETE FROM mangas_categories WHERE manga_id = ?", [old_id])?;
        old.date_added.map(|d| d as i64).unwrap_or(0)
    } else {
        now_ms()
    };
    tx.execute(
        "UPDATE mangas SET favorite = 1, date_added = ?1, \
         chapter_flags = (SELECT chapter_flags FROM mangas WHERE _id = ?2), \
         viewer = (SELECT viewer FROM mangas WHERE _id = ?2) WHERE _id = ?3",
        params![date_added, old_id, new_id],
    )?;
    tx.commit()?;
    Ok(true)
}

/// Chapters with the same number copy read, bookmark, fetch date and history; chapters up to the highest number read
/// are marked read.
fn migrate_chapters(conn: &Connection, old_id: i64, new_id: i64) -> Result<()> {
    let old = chapters(conn, old_id)?;
    // None when nothing was read: an unmatched chapter 0 (a prologue) must not count as read.
    let max_read = old
        .iter()
        .filter(|c| c.read && c.chapter_number >= 0.0)
        .map(|c| c.chapter_number)
        .reduce(f64::max);
    for chapter in chapters(conn, new_id)?.iter().filter(|c| c.chapter_number >= 0.0) {
        let previous = old
            .iter()
            .find(|p| p.chapter_number >= 0.0 && p.chapter_number == chapter.chapter_number);
        if let Some(prev) = previous {
            conn.execute(
                "UPDATE chapters SET bookmark = ?, read = ?, date_fetch = ? WHERE _id = ?",
                params![prev.bookmark, prev.read, prev.date_fetch as i64, chapter.id],
            )?;
            conn.execute(
                "INSERT INTO history (history_chapter_id, history_last_read, history_time_read) \
                 SELECT ?, history_last_read, history_time_read FROM history WHERE history_chapter_id = ? \
                 ON CONFLICT(history_chapter_id) DO UPDATE SET \
                 history_last_read = excluded.history_last_read, history_time_read = excluded.history_time_read",
                params![chapter.id, prev.id],
            )?;
        } else if max_read.is_some_and(|m| chapter.chapter_number <= m) {
            conn.execute("UPDATE chapters SET read = 1 WHERE _id = ?", [chapter.id])?;
        }
    }
    Ok(())
}

// MARK: categories

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Category {
    pub id: u32,
    pub name: String,
    pub sort: i32,
    pub flags: i32,
}

pub fn categories(conn: &Connection) -> Result<Vec<Category>> {
    let mut stmt = conn.prepare("SELECT _id, name, sort, flags FROM categories ORDER BY sort, _id")?;
    let rows = stmt.query_map([], |r| {
        Ok(Category {
            id: r.get::<_, i64>(0)? as u32,
            name: r.get(1)?,
            sort: r.get(2)?,
            flags: r.get(3)?,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn create_category(conn: &Connection, name: &str) -> Result<Category> {
    let sort: i32 = conn.query_row("SELECT COALESCE(MAX(sort), 0) + 1 FROM categories", [], |r| r.get(0))?;
    conn.execute(
        "INSERT INTO categories (name, sort, flags, manga_order) VALUES (?, ?, 0, '')",
        params![name, sort],
    )?;
    Ok(Category {
        id: conn.last_insert_rowid() as u32,
        name: name.into(),
        sort,
        flags: 0,
    })
}

pub fn rename_category(conn: &Connection, id: i64, name: &str) -> Result<()> {
    conn.execute("UPDATE categories SET name = ? WHERE _id = ?", params![name, id])?;
    Ok(())
}

pub fn delete_category(conn: &Connection, id: i64) -> Result<()> {
    conn.execute("DELETE FROM categories WHERE _id = ?", [id])?;
    Ok(())
}

pub fn reorder_categories(conn: &Connection, ids: &[i64]) -> Result<()> {
    for (i, id) in ids.iter().enumerate() {
        conn.execute(
            "UPDATE categories SET sort = ? WHERE _id = ?",
            params![i as i64 + 1, id],
        )?;
    }
    Ok(())
}

/// Replaces the categories of each manga (an empty list = the default category).
pub fn set_categories(conn: &Connection, manga_ids: &[i64], category_ids: &[i64]) -> Result<()> {
    for m in manga_ids {
        conn.execute("DELETE FROM mangas_categories WHERE manga_id = ?", [m])?;
        for c in category_ids.iter().filter(|c| **c != 0) {
            conn.execute(
                "INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)",
                params![m, c],
            )?;
        }
    }
    Ok(())
}

// MARK: chapters

pub fn chapters(conn: &Connection, manga_id: i64) -> Result<Vec<ChapterRow>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT {CHAPTER_COLS} FROM chapters c WHERE c.manga_id = ? ORDER BY c.source_order"
    ))?;
    let rows = stmt.query_map([manga_id], |r| chapter_row(r, 0))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn chapter(conn: &Connection, id: i64) -> Result<Option<ChapterRow>> {
    Ok(conn
        .query_row(
            &format!("SELECT {CHAPTER_COLS} FROM chapters c WHERE c._id = ?"),
            [id],
            |r| chapter_row(r, 0),
        )
        .optional()?)
}

/// Merges a source's chapter list into the database: J2K's `syncChaptersWithSource` as iOS ports it
/// (`ChapterSyncPlan`). New chapters are inserted, changed ones updated, missing ones deleted, numbers
/// recognised, and a chapter re-uploaded under a new URL keeps the read state and fetch date of the one it
/// replaces. Returns the number of chapters new to the user.
pub fn sync_chapters(conn: &mut Connection, manga: &MangaRow, incoming: &[NetworkChapter], now: i64) -> Result<usize> {
    let tx = conn.transaction()?;
    let manga_id = manga.id as i64;
    let stored = chapters(&tx, manga_id)?;
    let mut seen = std::collections::HashSet::new();
    struct New {
        url: String,
        name: String,
        scanlator: Option<String>,
        number: f64,
        order: i32,
        upload: i64,
        read: bool,
        fetch: i64,
        readded: bool,
    }
    let mut records: Vec<New> = incoming
        .iter()
        .filter(|c| seen.insert(c.url.clone()))
        .enumerate()
        .map(|(i, c)| {
            let name = yorin_core::chapters::sanitize_chapter_name(&c.name, &manga.title);
            let number = yorin_core::chapters::parse_chapter_number(&name, &manga.title, c.chapter_number) as f64;
            New {
                url: c.url.clone(),
                name,
                scanlator: c.scanlator.clone(),
                number,
                order: i as i32,
                upload: c.date_upload,
                read: false,
                fetch: 0,
                readded: false,
            }
        })
        .collect();
    let by_url: std::collections::HashMap<&str, &ChapterRow> = stored.iter().map(|c| (c.url.as_str(), c)).collect();
    let incoming_urls: std::collections::HashSet<&str> = records.iter().map(|r| r.url.as_str()).collect();
    let to_delete: Vec<&ChapterRow> = stored
        .iter()
        .filter(|c| !incoming_urls.contains(c.url.as_str()))
        .collect();
    let mut changed = 0usize;
    let mut to_add: Vec<usize> = vec![];
    for (i, r) in records.iter().enumerate() {
        match by_url.get(r.url.as_str()) {
            Some(existing) => {
                if existing.scanlator != r.scanlator
                    || existing.name != r.name
                    || existing.date_upload as i64 != r.upload
                    || existing.chapter_number != r.number
                    || existing.source_order != r.order
                {
                    tx.execute(
                        "UPDATE chapters SET scanlator = ?, name = ?, date_upload = ?, chapter_number = ?, source_order = ? \
                         WHERE _id = ?",
                        params![r.scanlator, r.name, r.upload, r.number, r.order, existing.id],
                    )?;
                    changed += 1;
                }
            }
            None => to_add.push(i),
        }
    }
    if to_add.is_empty() && changed == 0 && to_delete.is_empty() {
        let newest: Option<i64> = tx.query_row(
            "SELECT MAX(date_upload) FROM chapters WHERE manga_id = ?",
            [manga_id],
            |r| r.get(0),
        )?;
        if let Some(n) = newest.filter(|n| *n != 0) {
            tx.execute("UPDATE mangas SET last_update = ? WHERE _id = ?", params![n, manga_id])?;
        }
        tx.commit()?;
        return Ok(0);
    }
    // Fetch dates go up from the oldest new chapter, so sorting by fetch date keeps source order.
    let recognized = |n: f64| n >= 0.0;
    for (fetch, &i) in (now..).zip(to_add.iter().rev()) {
        let r = &mut records[i];
        r.fetch = fetch;
        if !recognized(r.number) {
            continue;
        }
        let same: Vec<&&ChapterRow> = to_delete.iter().filter(|d| d.chapter_number == r.number).collect();
        if same.is_empty() {
            continue;
        }
        if same.iter().any(|d| d.read) {
            r.read = true;
        }
        if let Some(orig) = same.iter().min_by(|a, b| a.date_fetch.total_cmp(&b.date_fetch)) {
            r.fetch = orig.date_fetch as i64;
        }
        r.readded = true;
    }
    for d in &to_delete {
        tx.execute("DELETE FROM chapters WHERE _id = ?", [d.id])?;
    }
    let mut added = 0;
    for &i in &to_add {
        let r = &records[i];
        tx.execute(
            "INSERT INTO chapters (manga_id, url, name, scanlator, read, bookmark, last_page_read, pages_left, \
             chapter_number, source_order, date_fetch, date_upload) VALUES (?, ?, ?, ?, ?, 0, 0, 0, ?, ?, ?, ?)",
            params![
                manga_id,
                r.url,
                r.name,
                r.scanlator,
                r.read,
                r.number,
                r.order,
                r.fetch,
                r.upload
            ],
        )?;
        if !r.readded {
            added += 1;
        }
    }
    let newest: Option<i64> = tx.query_row(
        "SELECT MAX(date_upload) FROM chapters WHERE manga_id = ?",
        [manga_id],
        |r| r.get(0),
    )?;
    match newest.filter(|n| *n != 0) {
        Some(n) => tx.execute("UPDATE mangas SET last_update = ? WHERE _id = ?", params![n, manga_id])?,
        None if !to_add.is_empty() => tx.execute(
            "UPDATE mangas SET last_update = ? WHERE _id = ?",
            params![now, manga_id],
        )?,
        None => 0,
    };
    tx.commit()?;
    Ok(added)
}

/// Marks chapters read or unread; unread chapters lose their progress (J2K). Read ones are logged as finished.
pub fn set_read(conn: &Connection, ids: &[i64], read: bool) -> Result<()> {
    let now = now_ms();
    for id in ids {
        if read {
            conn.execute("UPDATE chapters SET read = 1 WHERE _id = ?", [id])?;
            log_finish(conn, *id, now)?;
        } else {
            conn.execute(
                "UPDATE chapters SET read = 0, last_page_read = 0, pages_left = 0 WHERE _id = ?",
                [id],
            )?;
        }
    }
    Ok(())
}

pub fn set_bookmark(conn: &Connection, ids: &[i64], bookmark: bool) -> Result<()> {
    for id in ids {
        conn.execute("UPDATE chapters SET bookmark = ? WHERE _id = ?", params![bookmark, id])?;
    }
    Ok(())
}

/// Marks every chapter after this one in source order (older chapters) read.
pub fn mark_previous_read(conn: &Connection, chapter_id: i64) -> Result<()> {
    let Some(c) = chapter(conn, chapter_id)? else {
        return Ok(());
    };
    let mut stmt = conn.prepare("SELECT _id FROM chapters WHERE manga_id = ? AND source_order > ? AND read = 0")?;
    let ids: Vec<i64> = stmt
        .query_map(params![c.manga_id, c.source_order], |r| r.get(0))?
        .collect::<rusqlite::Result<_>>()?;
    set_read(conn, &ids, true)
}

/// The habits log (`chapter_finishes` once per chapter, plus `reading_days`), as iOS `HabitsSchema.logFinishes`.
fn log_finish(conn: &Connection, chapter_id: i64, at: i64) -> Result<bool> {
    let n = conn.execute(
        "INSERT OR IGNORE INTO chapter_finishes (chapter_id, manga_id, finished_at) \
         SELECT _id, manga_id, ? FROM chapters WHERE _id = ?",
        params![at, chapter_id],
    )?;
    Ok(n > 0)
}

/// Reader progress; a chapter read to its end becomes read (never unread) and is logged as finished.
pub fn set_progress(conn: &Connection, chapter_id: i64, last_page: i32, pages_left: i32, read: bool) -> Result<()> {
    conn.execute(
        "UPDATE chapters SET last_page_read = ?, pages_left = ?, read = (read OR ?) WHERE _id = ?",
        params![last_page, pages_left, read, chapter_id],
    )?;
    if read {
        log_finish(conn, chapter_id, now_ms())?;
    }
    Ok(())
}

pub fn page_bookmarks(conn: &Connection, chapter_id: i64) -> Result<Vec<i32>> {
    let mut stmt = conn.prepare("SELECT page FROM desktop_page_bookmark WHERE chapter_id = ? ORDER BY page")?;
    let rows = stmt.query_map([chapter_id], |r| r.get(0))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn set_page_bookmarks(conn: &Connection, chapter_id: i64, pages: &[i32]) -> Result<()> {
    conn.execute("DELETE FROM desktop_page_bookmark WHERE chapter_id = ?", [chapter_id])?;
    for p in pages {
        conn.execute(
            "INSERT OR IGNORE INTO desktop_page_bookmark (chapter_id, page) VALUES (?, ?)",
            params![chapter_id, p],
        )?;
    }
    Ok(())
}

// MARK: history

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct HistoryEntry {
    pub chapter_id: u32,
    pub manga_id: u32,
    pub manga_title: String,
    pub thumbnail_url: Option<String>,
    pub chapter_name: String,
    pub chapter_number: f64,
    pub last_page_read: i32,
    pub last_read: f64,
}

/// Upserts the history row for a chapter; `time_read` accumulates.
pub fn record_read(conn: &Connection, chapter_id: i64, at: i64, time_read: i64) -> Result<()> {
    conn.execute(
        "INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, ?) \
         ON CONFLICT(history_chapter_id) DO UPDATE SET history_last_read = excluded.history_last_read, \
         history_time_read = COALESCE(history_time_read, 0) + excluded.history_time_read",
        params![chapter_id, at, time_read],
    )?;
    let day = day_of(at);
    conn.execute(
        "INSERT INTO reading_days (day, time_read) VALUES (?, ?) \
         ON CONFLICT(day) DO UPDATE SET time_read = time_read + excluded.time_read",
        params![day, time_read],
    )?;
    Ok(())
}

/// The local day (`yyyy-MM-dd`, this computer's time zone) of an instant: the key iOS keeps `reading_days` by.
fn day_of(ms: i64) -> String {
    use chrono::{Local, TimeZone};
    match Local.timestamp_millis_opt(ms) {
        chrono::LocalResult::Single(t) | chrono::LocalResult::Ambiguous(t, _) => t.format("%Y-%m-%d").to_string(),
        chrono::LocalResult::None => day_in(ms, chrono::FixedOffset::east_opt(0).expect("utc")),
    }
}

/// The day of an instant in the zone with this offset (what `day_of` does for the local one; testable).
pub fn day_in(ms: i64, zone: chrono::FixedOffset) -> String {
    use chrono::TimeZone;
    zone.timestamp_millis_opt(ms)
        .single()
        .map_or_else(String::new, |t| t.format("%Y-%m-%d").to_string())
}

/// Active reading time of a chapter, by local day (the reader splits time at midnight): added to the chapter's
/// history time and to each day in `reading_days`. Does not move the last read.
pub fn record_reading_time(conn: &Connection, chapter_id: i64, days: &[(String, i64)]) -> Result<()> {
    let total: i64 = days.iter().map(|(_, ms)| (*ms).max(0)).sum();
    if total == 0 {
        return Ok(());
    }
    conn.execute(
        "UPDATE history SET history_time_read = COALESCE(history_time_read, 0) + ? WHERE history_chapter_id = ?",
        params![total, chapter_id],
    )?;
    for (day, ms) in days.iter().filter(|(_, ms)| *ms > 0) {
        conn.execute(
            "INSERT INTO reading_days (day, time_read) VALUES (?, ?) \
             ON CONFLICT(day) DO UPDATE SET time_read = time_read + excluded.time_read",
            params![day, ms],
        )?;
    }
    Ok(())
}

/// The latest read chapter per manga, newest first (iOS `recentHistory`), optionally filtered by title.
pub fn history(conn: &Connection, limit: i64, offset: i64, query: &str) -> Result<Vec<HistoryEntry>> {
    // A search also finds series by their cached English title (`title_alias`).
    let english = if query.is_empty() {
        vec![]
    } else {
        crate::titles::titles_matching_english(conn, "manga", query)?
    };
    let also: String = (0..english.len()).map(|i| format!(", ?{}", i + 4)).collect();
    let mut stmt = conn.prepare(&format!(
        "SELECT c._id, m._id, m.title, m.thumbnail_url, c.name, c.chapter_number, c.last_page_read, h.history_last_read \
         FROM history h JOIN chapters c ON c._id = h.history_chapter_id JOIN mangas m ON m._id = c.manga_id \
         WHERE h.history_last_read = (SELECT MAX(h2.history_last_read) FROM history h2 \
            JOIN chapters c2 ON c2._id = h2.history_chapter_id WHERE c2.manga_id = c.manga_id) \
         AND h.history_last_read > 0 AND (?1 = '' OR m.title LIKE '%' || ?1 || '%' OR m.title IN (NULL{also})) \
         ORDER BY h.history_last_read DESC LIMIT ?2 OFFSET ?3",
    ))?;
    let mut args: Vec<rusqlite::types::Value> = vec![query.to_string().into(), limit.into(), offset.into()];
    args.extend(english.into_iter().map(rusqlite::types::Value::from));
    let rows = stmt.query_map(rusqlite::params_from_iter(args), |r| {
        Ok(HistoryEntry {
            chapter_id: r.get::<_, i64>(0)? as u32,
            manga_id: r.get::<_, i64>(1)? as u32,
            manga_title: r.get(2)?,
            thumbnail_url: r.get(3)?,
            chapter_name: r.get(4)?,
            chapter_number: r.get(5)?,
            last_page_read: r.get(6)?,
            last_read: r.get::<_, i64>(7)? as f64,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn delete_history(conn: &Connection, chapter_id: i64) -> Result<()> {
    conn.execute("DELETE FROM history WHERE history_chapter_id = ?", [chapter_id])?;
    Ok(())
}

pub fn clear_history(conn: &Connection) -> Result<()> {
    conn.execute("DELETE FROM history", [])?;
    Ok(())
}

/// One read chapter's time and pages, for the personal reading pace (iOS `ReadingPaceSample`).
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ReadingPaceSample {
    /// Milliseconds spent reading it (a float: the bindings have no 64-bit integers).
    pub time_read: f64,
    pub last_page_read: i32,
    pub pages_left: i32,
    pub read: bool,
}

/// The most recently read chapters that have reading time, newest first.
pub fn reading_pace_samples(conn: &Connection, limit: i64) -> Result<Vec<ReadingPaceSample>> {
    let mut stmt = conn.prepare(
        "SELECT h.history_time_read, c.last_page_read, c.pages_left, c.read \
         FROM history h JOIN chapters c ON c._id = h.history_chapter_id \
         WHERE COALESCE(h.history_time_read, 0) > 0 \
         ORDER BY h.history_last_read DESC LIMIT ?1",
    )?;
    let rows = stmt.query_map([limit], |r| {
        Ok(ReadingPaceSample {
            time_read: r.get::<_, i64>(0)? as f64,
            last_page_read: r.get(1)?,
            pages_left: r.get(2)?,
            read: r.get::<_, i64>(3)? != 0,
        })
    })?;
    Ok(rows.collect::<std::result::Result<Vec<_>, _>>()?)
}

// MARK: updates

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct UpdateEntry {
    pub chapter_id: u32,
    pub manga_id: u32,
    pub manga_title: String,
    pub thumbnail_url: Option<String>,
    pub chapter_name: String,
    pub scanlator: Option<String>,
    pub read: bool,
    pub bookmark: bool,
    pub last_page_read: i32,
    pub date_fetch: f64,
    pub date_upload: f64,
}

/// New chapters of library titles (fetched after the title was added), newest first (iOS `recentUpdates`).
pub fn updates(conn: &Connection, limit: i64, offset: i64) -> Result<Vec<UpdateEntry>> {
    let mut stmt = conn.prepare(
        "SELECT c._id, m._id, m.title, m.thumbnail_url, c.name, c.scanlator, c.read, c.bookmark, c.last_page_read, \
         c.date_fetch, c.date_upload FROM chapters c JOIN mangas m ON m._id = c.manga_id \
         WHERE m.favorite = 1 AND c.date_fetch > COALESCE(m.date_added, 0) \
         ORDER BY c.date_fetch DESC, c._id DESC LIMIT ? OFFSET ?",
    )?;
    let rows = stmt.query_map(params![limit, offset], |r| {
        Ok(UpdateEntry {
            chapter_id: r.get::<_, i64>(0)? as u32,
            manga_id: r.get::<_, i64>(1)? as u32,
            manga_title: r.get(2)?,
            thumbnail_url: r.get(3)?,
            chapter_name: r.get(4)?,
            scanlator: r.get(5)?,
            read: r.get(6)?,
            bookmark: r.get(7)?,
            last_page_read: r.get(8)?,
            date_fetch: r.get::<_, i64>(9)? as f64,
            date_upload: r.get::<_, i64>(10)? as f64,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

// MARK: sources, repos, extensions, preferences

pub fn remember_source(conn: &Connection, id: i64, name: &str, lang: &str) -> Result<()> {
    conn.execute(
        "INSERT INTO sources (_id, name, lang) VALUES (?, ?, ?) ON CONFLICT(_id) DO UPDATE SET name = excluded.name, lang = excluded.lang",
        params![id, name, lang],
    )?;
    Ok(())
}

pub fn source_name(conn: &Connection, id: i64) -> Result<Option<String>> {
    Ok(conn
        .query_row("SELECT name FROM sources WHERE _id = ?", [id], |r| r.get(0))
        .optional()?)
}

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RepoRow {
    pub url: String,
    pub name: String,
    pub added_at: f64,
}

pub fn repos(conn: &Connection) -> Result<Vec<RepoRow>> {
    let mut stmt = conn.prepare("SELECT url, name, added_at FROM desktop_repo ORDER BY added_at")?;
    let rows = stmt.query_map([], |r| {
        Ok(RepoRow {
            url: r.get(0)?,
            name: r.get(1)?,
            added_at: r.get::<_, i64>(2)? as f64,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// Adds a repo with its kind (`yorin-js` or `aidoku`) when known; an existing repo keeps its row, gets the new name,
/// and takes the kind only when it had none.
pub fn add_repo(conn: &Connection, url: &str, name: &str, kind: Option<&str>) -> Result<RepoRow> {
    let now = now_ms();
    conn.execute(
        "INSERT INTO desktop_repo (url, name, added_at, kind) VALUES (?, ?, ?, ?) \
         ON CONFLICT(url) DO UPDATE SET name = excluded.name, kind = COALESCE(desktop_repo.kind, excluded.kind)",
        params![url, name, now, kind],
    )?;
    Ok(RepoRow {
        url: url.into(),
        name: name.into(),
        added_at: now as f64,
    })
}

/// The kind stored for a repo (`yorin-js`, `aidoku`, or a shim format), when it has one.
pub fn repo_kind(conn: &Connection, url: &str) -> Option<String> {
    conn.query_row("SELECT kind FROM desktop_repo WHERE url = ?", [url], |r| {
        r.get::<_, Option<String>>(0)
    })
    .ok()
    .flatten()
}

pub fn remove_repo(conn: &Connection, url: &str) -> Result<()> {
    conn.execute("DELETE FROM desktop_repo WHERE url = ?", [url])?;
    Ok(())
}

/// The repos kept in `desktop_kept_repo` (backup rows of kinds that run only on the Yorin server's JVM host: Kotatsu
/// parsers files and Shosetsu repositories) with one of `kinds`: `(url, name, kind)`.
pub fn kept_repos(conn: &Connection, kinds: &[&str]) -> Result<Vec<(String, String, String)>> {
    let mut stmt = conn.prepare("SELECT url, name, kind FROM desktop_kept_repo ORDER BY added_at, url")?;
    let rows = stmt.query_map([], |r| {
        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?, r.get::<_, String>(2)?))
    })?;
    Ok(rows
        .collect::<rusqlite::Result<Vec<_>>>()?
        .into_iter()
        .filter(|(_, _, k)| kinds.contains(&k.as_str()))
        .collect())
}

/// Keeps a Kotatsu or Shosetsu repo for backups (`ShioriExtras.mangaRepos`); an existing row stays.
pub fn keep_repo(conn: &Connection, url: &str, name: &str, kind: &str) -> Result<()> {
    conn.execute(
        "INSERT OR IGNORE INTO desktop_kept_repo (url, name, kind, added_at) VALUES (?, ?, ?, ?)",
        params![url, name, kind, now_ms()],
    )?;
    Ok(())
}

pub fn drop_kept_repo(conn: &Connection, url: &str) -> Result<()> {
    conn.execute("DELETE FROM desktop_kept_repo WHERE url = ?", [url])?;
    Ok(())
}

/// An installed extension as recorded at install time.
#[derive(Debug, Clone, PartialEq)]
pub struct InstalledExtension {
    pub pkg: String,
    pub name: String,
    pub lang: String,
    pub nsfw: bool,
    pub version_code: i64,
    pub version_name: String,
    pub api: i64,
    pub repo_url: String,
    pub sha256: String,
    pub icon_url: Option<String>,
    pub sources_json: String,
}

pub fn installed_extensions(conn: &Connection) -> Result<Vec<InstalledExtension>> {
    let mut stmt = conn.prepare(
        "SELECT pkg, name, lang, nsfw, version_code, version_name, api, repo_url, sha256, icon_url, sources_json \
         FROM desktop_extension ORDER BY name",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok(InstalledExtension {
            pkg: r.get(0)?,
            name: r.get(1)?,
            lang: r.get(2)?,
            nsfw: r.get(3)?,
            version_code: r.get(4)?,
            version_name: r.get(5)?,
            api: r.get(6)?,
            repo_url: r.get(7)?,
            sha256: r.get(8)?,
            icon_url: r.get(9)?,
            sources_json: r.get(10)?,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn save_extension(conn: &Connection, e: &InstalledExtension) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO desktop_extension (pkg, name, lang, nsfw, version_code, version_name, api, repo_url, \
         sha256, icon_url, sources_json, installed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        params![
            e.pkg,
            e.name,
            e.lang,
            e.nsfw,
            e.version_code,
            e.version_name,
            e.api,
            e.repo_url,
            e.sha256,
            e.icon_url,
            e.sources_json,
            now_ms()
        ],
    )?;
    Ok(())
}

pub fn remove_extension(conn: &Connection, pkg: &str) -> Result<()> {
    conn.execute("DELETE FROM desktop_extension WHERE pkg = ?", [pkg])?;
    Ok(())
}

pub fn pref_get(conn: &Connection, source_id: i64, key: &str) -> Result<Option<String>> {
    Ok(conn
        .query_row(
            "SELECT value_json FROM desktop_source_pref WHERE source_id = ? AND key = ?",
            params![source_id, key],
            |r| r.get(0),
        )
        .optional()?)
}

pub fn pref_set(conn: &Connection, source_id: i64, key: &str, json: Option<&str>) -> Result<()> {
    match json {
        Some(v) => conn.execute(
            "INSERT OR REPLACE INTO desktop_source_pref (source_id, key, value_json) VALUES (?, ?, ?)",
            params![source_id, key, v],
        )?,
        None => conn.execute(
            "DELETE FROM desktop_source_pref WHERE source_id = ? AND key = ?",
            params![source_id, key],
        )?,
    };
    Ok(())
}

// MARK: library update rules (yorin_core::library_update, the Android app's rules)

/// What the library update's decision needs of a library title beyond [`library`].
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct UpdateInfo {
    pub update_strategy: i32,
    pub schedule: Schedule,
    /// Completed or dropped on one of its trackers (`manga_sync.status` 2, or 4 except on MangaUpdates (7), whose
    /// lists number differently).
    pub tracker_finished: bool,
}

/// [`UpdateInfo`] of every library title, by manga id.
pub fn update_info(conn: &Connection) -> Result<std::collections::HashMap<i64, UpdateInfo>> {
    let mut stmt = conn.prepare(
        "SELECT m._id, m.update_strategy, COALESCE(u.fetch_interval, 0), u.next_update, \
         EXISTS (SELECT 1 FROM manga_sync s WHERE s.manga_id = m._id AND (s.status = 2 OR (s.status = 4 AND s.sync_id != 7))) \
         FROM mangas m LEFT JOIN desktop_manga_update u ON u.manga_id = m._id WHERE m.favorite = 1",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok((
            r.get::<_, i64>(0)?,
            UpdateInfo {
                update_strategy: r.get(1)?,
                schedule: Schedule {
                    fetch_interval: r.get(2)?,
                    next_update: r.get(3)?,
                },
                tracker_finished: r.get(4)?,
            },
        ))
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// What one library update does: the titles it checks (in title order) and those it skips with why. Titles left
/// out by the category settings are in neither, as on the phone.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct UpdateQueue {
    pub check: Vec<LibraryEntry>,
    pub skipped: Vec<(LibraryEntry, yorin_core::library_update::SkipReason)>,
}

/// The phone's `LibraryUpdateJob.addMangaToQueue`: the library, or one category (`Some(0)` is the default one,
/// whose update ignores the category settings), through [`yorin_core::library_update::skip_reason`].
pub fn update_queue(
    conn: &Connection,
    category: Option<u32>,
    rules: &yorin_core::library_update::UpdateRules,
) -> Result<UpdateQueue> {
    use yorin_core::library_update::{skip_reason, Candidate};
    let info = update_info(conn)?;
    let mut rules = rules.clone();
    if category.is_some() {
        rules.included.clear();
        rules.excluded.clear();
    }
    let mut queue = UpdateQueue::default();
    for e in library(conn)? {
        if category.is_some_and(|c| !(e.category_ids.contains(&c) || (c == 0 && e.category_ids.is_empty()))) {
            continue;
        }
        let i = info.get(&(e.id as i64)).copied().unwrap_or_default();
        let c = Candidate {
            categories: e.category_ids.iter().map(|c| *c as i64).collect(),
            update_strategy: i.update_strategy,
            status: e.status,
            total_chapters: e.total,
            unread: e.unread,
            read: e.read_count,
            next_update: i.schedule.next_update,
            tracker_finished: i.tracker_finished,
        };
        match skip_reason(&c, &rules) {
            None => queue.check.push(e),
            Some(r) if r.by_category() => {}
            Some(r) => queue.skipped.push((e, r)),
        }
    }
    Ok(queue)
}

/// One library title in the update preview: whether a full update checks it, and if not, why. Titles the category
/// settings leave out are here too (the phone's preview lists them).
#[derive(Debug, Clone, PartialEq)]
pub struct PreviewRow {
    pub entry: LibraryEntry,
    /// Set to "never update this" (`update_strategy` = only fetch once).
    pub never: bool,
    pub reason: Option<yorin_core::library_update::SkipReason>,
}

/// The whole library through [`yorin_core::library_update::skip_reason`], in title order: "What gets updated".
pub fn update_preview(conn: &Connection, rules: &yorin_core::library_update::UpdateRules) -> Result<Vec<PreviewRow>> {
    use yorin_core::library_update::{skip_reason, Candidate, ONLY_FETCH_ONCE};
    let info = update_info(conn)?;
    let mut rows = vec![];
    for e in library(conn)? {
        let i = info.get(&(e.id as i64)).copied().unwrap_or_default();
        let c = Candidate {
            categories: e.category_ids.iter().map(|c| *c as i64).collect(),
            update_strategy: i.update_strategy,
            status: e.status,
            total_chapters: e.total,
            unread: e.unread,
            read: e.read_count,
            next_update: i.schedule.next_update,
            tracker_finished: i.tracker_finished,
        };
        rows.push(PreviewRow {
            reason: skip_reason(&c, rules),
            never: i.update_strategy == ONLY_FETCH_ONCE,
            entry: e,
        });
    }
    rows.sort_by_key(|r| r.entry.title.to_lowercase());
    Ok(rows)
}

/// "Never update this" / "Always update" on a title (`update_strategy`: 1 = only fetch once, 0 = always update).
pub fn set_never_update(conn: &Connection, manga_id: i64, never: bool) -> Result<()> {
    conn.execute(
        "UPDATE mangas SET update_strategy = ? WHERE _id = ?",
        params![i32::from(never), manga_id],
    )?;
    Ok(())
}

/// When each library title's chapters came out (upload time, else fetch time; scanlator filter applied), by manga id:
/// what the release rhythm and the upcoming week are worked out from.
pub fn library_release_dates(conn: &Connection) -> Result<std::collections::HashMap<i64, Vec<i64>>> {
    let mut stmt = conn.prepare(
        "SELECT c.manga_id, CASE WHEN c.date_upload > 0 THEN c.date_upload ELSE c.date_fetch END \
         FROM chapters c JOIN mangas m ON m._id = c.manga_id \
         WHERE m.favorite = 1 AND COALESCE(instr(m.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0",
    )?;
    let mut out: std::collections::HashMap<i64, Vec<i64>> = Default::default();
    for row in stmt.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)))? {
        let (id, at) = row?;
        if at > 0 {
            out.entry(id).or_default().push(at);
        }
    }
    Ok(out)
}

/// A title's stored schedule and when its chapter list last changed.
pub fn update_schedule(conn: &Connection, manga_id: i64) -> Result<(Schedule, Option<i64>)> {
    Ok(conn
        .query_row(
            "SELECT fetch_interval, next_update, last_changed FROM desktop_manga_update WHERE manga_id = ?",
            [manga_id],
            |r| {
                Ok((
                    Schedule {
                        fetch_interval: r.get(0)?,
                        next_update: r.get(1)?,
                    },
                    r.get(2)?,
                ))
            },
        )
        .optional()?
        .unwrap_or_default())
}

/// Stores a title's schedule; `last_changed` `None` keeps the stored one.
pub fn set_update_schedule(conn: &Connection, manga_id: i64, s: Schedule, last_changed: Option<i64>) -> Result<()> {
    conn.execute(
        "INSERT INTO desktop_manga_update(manga_id, fetch_interval, next_update, last_changed) VALUES (?, ?, ?, ?) \
         ON CONFLICT(manga_id) DO UPDATE SET fetch_interval = excluded.fetch_interval, \
         next_update = excluded.next_update, last_changed = COALESCE(excluded.last_changed, last_changed)",
        params![manga_id, s.fetch_interval, s.next_update, last_changed],
    )?;
    Ok(())
}

/// (upload, fetch) times of a title's chapters with its scanlator filter applied: what its release schedule is
/// estimated from.
pub fn release_times(conn: &Connection, manga_id: i64) -> Result<Vec<(i64, i64)>> {
    let mut stmt = conn.prepare(
        "SELECT c.date_upload, c.date_fetch FROM chapters c JOIN mangas m ON m._id = c.manga_id \
         WHERE c.manga_id = ? AND COALESCE(instr(m.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0",
    )?;
    let rows = stmt.query_map([manga_id], |r| Ok((r.get(0)?, r.get(1)?)))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// A first fetch's chapters "came with the title": their fetch time becomes the title's `date_added` (what the phones
/// give synced chapters), so Updates, which lists `date_fetch > date_added`, doesn't show them. Only chapters fetched
/// at or after `since` (this run's start) are touched.
pub fn came_with_title(conn: &Connection, manga_id: i64, since: i64) -> Result<usize> {
    Ok(conn.execute(
        "UPDATE chapters SET date_fetch = (SELECT COALESCE(date_added, 0) FROM mangas WHERE _id = ?1) \
         WHERE manga_id = ?1 AND date_fetch >= ?2",
        params![manga_id, since],
    )?)
}

/// Whether this install has fetched the title's full chapter list before.
pub fn chapters_listed(conn: &Connection, manga_id: i64) -> Result<bool> {
    Ok(conn
        .query_row(
            "SELECT 1 FROM desktop_manga_listed WHERE manga_id = ?",
            [manga_id],
            |_| Ok(()),
        )
        .optional()?
        .is_some())
}

/// Records that the title's full chapter list has been fetched.
pub fn mark_chapters_listed(conn: &Connection, manga_id: i64) -> Result<()> {
    conn.execute(
        "INSERT OR IGNORE INTO desktop_manga_listed(manga_id) VALUES (?)",
        [manga_id],
    )?;
    Ok(())
}

/// The number of chapters a title has.
pub fn chapter_count(conn: &Connection, manga_id: i64) -> Result<u32> {
    Ok(
        conn.query_row("SELECT COUNT(*) FROM chapters WHERE manga_id = ?", [manga_id], |r| {
            r.get(0)
        })?,
    )
}

// MARK: stats

/// One history entry (a chapter's last read and total reading time), as iOS `ReadingSessionEntry`.
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ReadingSession {
    pub manga_id: u32,
    pub last_read: f64,
    pub time_read: f64,
}

/// A chapter's first finish (`chapter_finishes`), as iOS `ChapterFinish`.
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ChapterFinishRow {
    pub chapter_id: u32,
    pub manga_id: u32,
    pub finished_at: f64,
    pub chapter_name: String,
    pub chapter_number: f64,
}

/// Active reading time of one day (`reading_days`).
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ReadingDayRow {
    pub day: String,
    pub time_read: f64,
}

/// A series the reading history mentions.
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct StatsSeries {
    pub id: u32,
    pub title: String,
    pub genre: Option<String>,
    pub status: i32,
    pub thumbnail_url: Option<String>,
    /// Every chapter read (at least one chapter).
    pub caught_up: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq, Default)]
#[serde(rename_all = "camelCase")]
pub struct ReadingStatsData {
    pub sessions: Vec<ReadingSession>,
    pub finishes: Vec<ChapterFinishRow>,
    pub days: Vec<ReadingDayRow>,
    pub series: Vec<StatsSeries>,
}

/// Everything the stats, habits, year in review and recaps are worked out from, from the same history tables as iOS.
pub fn reading_stats(conn: &Connection) -> Result<ReadingStatsData> {
    let sessions = conn
        .prepare(
            "SELECT c.manga_id, h.history_last_read, COALESCE(h.history_time_read, 0) FROM history h \
             JOIN chapters c ON c._id = h.history_chapter_id WHERE h.history_last_read >= 1 \
             ORDER BY h.history_last_read ASC",
        )?
        .query_map([], |r| {
            Ok(ReadingSession {
                manga_id: r.get::<_, i64>(0)? as u32,
                last_read: r.get::<_, i64>(1)? as f64,
                time_read: r.get::<_, i64>(2)? as f64,
            })
        })?
        .collect::<rusqlite::Result<_>>()?;
    let finishes = conn
        .prepare(
            "SELECT f.chapter_id, f.manga_id, f.finished_at, c.name, c.chapter_number FROM chapter_finishes f \
             JOIN chapters c ON c._id = f.chapter_id ORDER BY f.finished_at ASC",
        )?
        .query_map([], |r| {
            Ok(ChapterFinishRow {
                chapter_id: r.get::<_, i64>(0)? as u32,
                manga_id: r.get::<_, i64>(1)? as u32,
                finished_at: r.get::<_, i64>(2)? as f64,
                chapter_name: r.get(3)?,
                chapter_number: r.get::<_, Option<f64>>(4)?.unwrap_or(-1.0),
            })
        })?
        .collect::<rusqlite::Result<_>>()?;
    let days = conn
        .prepare("SELECT day, time_read FROM reading_days ORDER BY day")?
        .query_map([], |r| {
            Ok(ReadingDayRow {
                day: r.get(0)?,
                time_read: r.get::<_, i64>(1)? as f64,
            })
        })?
        .collect::<rusqlite::Result<_>>()?;
    let series = conn
        .prepare(
            "SELECT m._id, m.title, m.genre, m.status, m.thumbnail_url, \
             (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id), \
             (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m._id AND c.read = 0) \
             FROM mangas m WHERE m._id IN (SELECT manga_id FROM chapter_finishes \
               UNION SELECT c.manga_id FROM history h JOIN chapters c ON c._id = h.history_chapter_id)",
        )?
        .query_map([], |r| {
            let total: i64 = r.get(5)?;
            let unread: i64 = r.get(6)?;
            Ok(StatsSeries {
                id: r.get::<_, i64>(0)? as u32,
                title: r.get(1)?,
                genre: r.get(2)?,
                status: r.get(3)?,
                thumbnail_url: r.get(4)?,
                caught_up: total > 0 && unread == 0,
            })
        })?
        .collect::<rusqlite::Result<_>>()?;
    Ok(ReadingStatsData {
        sessions,
        finishes,
        days,
        series,
    })
}

// MARK: reading plan

/// One queued series for today's plan: where it is and where to read next.
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct PlanSeries {
    /// `source\nurl`, as the Binge queue names it.
    pub key: String,
    pub manga_id: u32,
    pub title: String,
    pub thumbnail_url: Option<String>,
    /// Unread chapters (hidden scanlators left out).
    pub unread: u32,
    /// The next unread chapter in reading order (oldest first), for "Next in your plan".
    pub next_chapter_id: Option<u32>,
}

/// The queue's series that are in the database, by `source\nurl`.
pub fn plan_series(conn: &Connection, keys: &[String]) -> Result<Vec<PlanSeries>> {
    let mut out = Vec::new();
    for key in keys {
        let Some((source, url)) = key.split_once('\n') else {
            continue;
        };
        let Ok(source) = source.parse::<i64>() else { continue };
        let Some(m) = manga_by_url(conn, source, url)? else {
            continue;
        };
        let unread: i64 = conn.query_row(
            "SELECT COUNT(*) FROM chapters c JOIN mangas m ON m._id = c.manga_id WHERE c.manga_id = ?1 AND c.read = 0 \
             AND COALESCE(instr(m.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0",
            [m.id],
            |r| r.get(0),
        )?;
        let next: Option<i64> = conn
            .query_row(
                "SELECT c._id FROM chapters c JOIN mangas m ON m._id = c.manga_id WHERE c.manga_id = ?1 AND c.read = 0 \
                 AND COALESCE(instr(m.filtered_scanlators, '[' || c.scanlator || ']'), 0) = 0 \
                 ORDER BY c.source_order DESC LIMIT 1",
                [m.id],
                |r| r.get(0),
            )
            .ok();
        out.push(PlanSeries {
            key: key.clone(),
            manga_id: m.id,
            title: m.title,
            thumbnail_url: m.thumbnail_url,
            unread: unread as u32,
            next_chapter_id: next.map(|n| n as u32),
        });
    }
    Ok(out)
}

/// A chapter first finished in a window, with its series key (iOS `planFinishes`).
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct PlanFinish {
    pub series: String,
    pub chapter: String,
}

pub fn plan_finishes(conn: &Connection, from: i64, to: i64) -> Result<Vec<PlanFinish>> {
    let mut stmt = conn.prepare(
        "SELECT m.source, m.url, c.url FROM chapter_finishes f JOIN chapters c ON c._id = f.chapter_id \
         JOIN mangas m ON m._id = c.manga_id WHERE f.finished_at >= ? AND f.finished_at < ?",
    )?;
    let rows = stmt.query_map(params![from, to], |r| {
        Ok(PlanFinish {
            series: format!("{}\n{}", r.get::<_, i64>(0)?, r.get::<_, String>(1)?),
            chapter: r.get(2)?,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// One series' reading record for its page (iOS `SeriesReadingRecord`).
#[derive(Debug, Clone, Serialize, Deserialize, Type, PartialEq, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeriesReading {
    /// Active reading time (ms) spent on its chapters.
    pub time_read: f64,
    /// When each chapter was first finished.
    pub finish_times: Vec<f64>,
    pub first_read: Option<f64>,
    pub last_read: Option<f64>,
}

pub fn series_reading(conn: &Connection, manga_id: i64) -> Result<SeriesReading> {
    let (time, first, last): (Option<i64>, Option<i64>, Option<i64>) = conn.query_row(
        "SELECT SUM(COALESCE(h.history_time_read, 0)), MIN(NULLIF(h.history_last_read, 0)), MAX(h.history_last_read) \
         FROM history h JOIN chapters c ON c._id = h.history_chapter_id WHERE c.manga_id = ?",
        [manga_id],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
    )?;
    let finish_times = conn
        .prepare("SELECT finished_at FROM chapter_finishes WHERE manga_id = ? ORDER BY finished_at")?
        .query_map([manga_id], |r| Ok(r.get::<_, i64>(0)? as f64))?
        .collect::<rusqlite::Result<_>>()?;
    Ok(SeriesReading {
        time_read: time.unwrap_or(0) as f64,
        finish_times,
        first_read: first.map(|v| v as f64),
        last_read: last.filter(|v| *v > 0).map(|v| v as f64),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_full_chapter_list_is_remembered_once_fetched() {
        let conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 42, &nm("/u", "Weekly")).unwrap();
        assert!(!chapters_listed(&conn, m.id as i64).unwrap());
        mark_chapters_listed(&conn, m.id as i64).unwrap();
        mark_chapters_listed(&conn, m.id as i64).unwrap();
        assert!(chapters_listed(&conn, m.id as i64).unwrap());
    }

    #[test]
    fn update_info_and_schedules() {
        let conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 42, &nm("/u", "Weekly")).unwrap();
        set_favorite(&conn, m.id as i64, true, &[]).unwrap();
        let info = update_info(&conn).unwrap();
        assert_eq!(info[&(m.id as i64)], UpdateInfo::default());
        let s = Schedule {
            fetch_interval: 7,
            next_update: Some(1_000),
        };
        set_update_schedule(&conn, m.id as i64, s, Some(500)).unwrap();
        set_update_schedule(&conn, m.id as i64, s, None).unwrap();
        assert_eq!(update_schedule(&conn, m.id as i64).unwrap(), (s, Some(500)));
        conn.execute(
            "INSERT INTO manga_sync(manga_id, sync_id, remote_id, title, last_chapter_read, total_chapters, status, \
             score, remote_url, start_date, finish_date) VALUES (?, 7, 1, 't', 0, 0, 4, 0, '', 0, 0)",
            [m.id],
        )
        .unwrap();
        // On MangaUpdates 4 is the "On hold" list.
        assert!(!update_info(&conn).unwrap()[&(m.id as i64)].tracker_finished);
        conn.execute("UPDATE manga_sync SET sync_id = 2", []).unwrap();
        let info = update_info(&conn).unwrap()[&(m.id as i64)];
        assert!(info.tracker_finished);
        assert_eq!(info.schedule, s);
        // The library row carries the genres and each tracker's own status (smart categories).
        conn.execute("UPDATE mangas SET genre = 'Action, , Romance ' WHERE _id = ?", [m.id])
            .unwrap();
        let lib = library(&conn).unwrap();
        assert_eq!(lib[0].genres, vec!["Action".to_string(), "Romance".to_string()]);
        assert_eq!(lib[0].tracks, vec![LibraryTrack { sync_id: 2, status: 4 }]);
    }

    #[test]
    fn update_queue_follows_the_rules() {
        use yorin_core::library_update::{Restrictions, SkipReason, UpdateRules};
        let mut conn = crate::open_in_memory().unwrap();
        let reading = create_category(&conn, "Reading").unwrap().id as i64;
        let paused = create_category(&conn, "Paused").unwrap().id as i64;
        // (title, status, chapters, read, category)
        let titles = [
            ("Caught up", 1, 3, 3, Some(reading)),
            ("Completed", 2, 3, 3, Some(reading)),
            ("Has unread", 1, 3, 1, Some(reading)),
            ("Not started", 1, 3, 0, None),
            ("No chapters yet", 1, 0, 0, None),
            ("Paused", 1, 3, 3, Some(paused)),
            ("Not due", 1, 3, 3, Some(reading)),
        ];
        for (i, (title, status, n, read, cat)) in titles.iter().enumerate() {
            let m = network_to_local(&conn, 1, &nm(&format!("/{i}"), title)).unwrap();
            conn.execute("UPDATE mangas SET status = ? WHERE _id = ?", params![status, m.id])
                .unwrap();
            set_favorite(&conn, m.id as i64, true, &cat.iter().copied().collect::<Vec<_>>()).unwrap();
            let row = manga(&conn, m.id as i64).unwrap().unwrap();
            let chapters: Vec<_> = (0..*n).map(|c| nc(&format!("/{i}/{c}"), "Ch.", 1000)).collect();
            sync_chapters(&mut conn, &row, &chapters, 10_000).unwrap();
            conn.execute(
                "UPDATE chapters SET read = 1 WHERE _id IN (SELECT _id FROM chapters WHERE manga_id = ? LIMIT ?)",
                params![m.id, read],
            )
            .unwrap();
            if *title == "Not due" {
                let s = Schedule {
                    fetch_interval: 7,
                    next_update: Some(9_000),
                };
                set_update_schedule(&conn, m.id as i64, s, None).unwrap();
            }
        }
        let names = |v: &[LibraryEntry]| v.iter().map(|e| e.title.clone()).collect::<Vec<_>>();
        let rules = UpdateRules {
            included: Default::default(),
            excluded: [paused].into(),
            restrictions: Restrictions::default(),
            window_end: 5_000,
        };
        let q = update_queue(&conn, None, &rules).unwrap();
        assert_eq!(names(&q.check), ["Caught up", "No chapters yet"]);
        let skipped: Vec<_> = q.skipped.iter().map(|(e, r)| (e.title.as_str(), *r)).collect();
        assert_eq!(
            skipped,
            [
                ("Completed", SkipReason::Completed),
                ("Has unread", SkipReason::HasUnread),
                ("Not due", SkipReason::OutsideReleasePeriod),
                // Unread chapters are checked first.
                ("Not started", SkipReason::HasUnread),
            ]
        );
        let mut only_started = rules.clone();
        only_started.restrictions.has_unread = false;
        let q = update_queue(&conn, None, &only_started).unwrap();
        assert_eq!(
            (q.skipped[2].0.title.as_str(), q.skipped[2].1),
            ("Not started", SkipReason::NotStarted)
        );
        assert_eq!(names(&q.check), ["Caught up", "Has unread", "No chapters yet"]);
        // One category ignores the category settings but keeps the restrictions.
        let q = update_queue(&conn, Some(paused as u32), &rules).unwrap();
        assert_eq!((names(&q.check), q.skipped.len()), (vec!["Paused".to_string()], 0));
        let q = update_queue(&conn, Some(0), &rules).unwrap();
        assert_eq!(names(&q.check), ["No chapters yet"]);
        // Update everything.
        let q = update_queue(&conn, None, &UpdateRules::everything()).unwrap();
        assert_eq!((q.check.len(), q.skipped.len()), (titles.len(), 0));
    }

    #[test]
    fn the_update_preview_lists_every_title_with_its_reason() {
        use yorin_core::library_update::{Restrictions, SkipReason, UpdateRules};
        let mut conn = crate::open_in_memory().unwrap();
        let paused = create_category(&conn, "Paused").unwrap().id as i64;
        let mut ids = vec![];
        for (i, (title, cat)) in [("Beta", None), ("Alpha", None), ("Gamma", Some(paused))]
            .iter()
            .enumerate()
        {
            let m = network_to_local(&conn, 1, &nm(&format!("/{i}"), title)).unwrap();
            set_favorite(&conn, m.id as i64, true, &cat.iter().copied().collect::<Vec<_>>()).unwrap();
            let row = manga(&conn, m.id as i64).unwrap().unwrap();
            sync_chapters(&mut conn, &row, &[nc(&format!("/{i}/0"), "Ch.", 1000)], 10_000).unwrap();
            ids.push(m.id as i64);
        }
        let rules = UpdateRules {
            included: Default::default(),
            excluded: [paused].into(),
            restrictions: Restrictions::NONE,
            window_end: i64::MAX,
        };
        let rows = update_preview(&conn, &rules).unwrap();
        let seen: Vec<_> = rows
            .iter()
            .map(|r| (r.entry.title.as_str(), r.reason, r.never))
            .collect();
        // Title order; titles the category settings leave out are listed too.
        assert_eq!(
            seen,
            [
                ("Alpha", None, false),
                ("Beta", None, false),
                ("Gamma", Some(SkipReason::ExcludedCategory), false)
            ]
        );
        // "Never update this" skips a title that has chapters; "Always update" takes it back.
        set_never_update(&conn, ids[0], true).unwrap();
        let rows = update_preview(&conn, &rules).unwrap();
        let beta = rows.iter().find(|r| r.entry.title == "Beta").unwrap();
        assert_eq!((beta.never, beta.reason), (true, Some(SkipReason::OnlyFetchOnce)));
        set_never_update(&conn, ids[0], false).unwrap();
        let rows = update_preview(&conn, &rules).unwrap();
        assert!(rows.iter().all(|r| !r.never));
    }

    #[test]
    fn stored_titles_outside_the_library_are_found_by_series_key() {
        let conn = crate::open_in_memory().unwrap();
        let kept = network_to_local(&conn, 7, &nm("/kept", "Kept")).unwrap();
        set_favorite(&conn, kept.id as i64, true, &[]).unwrap();
        network_to_local(&conn, 7, &nm("/browsed", "Browsed")).unwrap();
        let keys: Vec<String> = ["7\n/kept", "7\n/browsed", "7\n/never-seen", "bad", "x\n/y"]
            .map(String::from)
            .into();
        let found = stored_by_keys(&conn, &keys).unwrap();
        assert_eq!(
            found.len(),
            1,
            "library titles come from the library, unknown ones are left out"
        );
        assert_eq!(
            (found[0].title.as_str(), found[0].url.as_str()),
            ("Browsed", "/browsed")
        );
        assert!(stored_by_keys(&conn, &[]).unwrap().is_empty());
    }

    #[test]
    fn release_dates_come_from_upload_else_fetch_time() {
        let mut conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 1, &nm("/a", "Weekly")).unwrap();
        set_favorite(&conn, m.id as i64, true, &[]).unwrap();
        let row = manga(&conn, m.id as i64).unwrap().unwrap();
        sync_chapters(&mut conn, &row, &[nc("/a/1", "One", 1000), nc("/a/2", "Two", 0)], 7_000).unwrap();
        let other = network_to_local(&conn, 1, &nm("/b", "Not in library")).unwrap();
        let row = manga(&conn, other.id as i64).unwrap().unwrap();
        sync_chapters(&mut conn, &row, &[nc("/b/1", "One", 2000)], 7_000).unwrap();
        let dates = library_release_dates(&conn).unwrap();
        assert_eq!(dates.len(), 1);
        let mut mine = dates[&(m.id as i64)].clone();
        mine.sort();
        assert_eq!(mine.len(), 2);
        assert!(mine.contains(&1000));
        assert!(mine.iter().all(|d| *d > 0));
    }

    fn nm(url: &str, title: &str) -> NetworkManga {
        NetworkManga {
            url: url.into(),
            title: title.into(),
            ..Default::default()
        }
    }

    fn nc(url: &str, name: &str, upload: i64) -> NetworkChapter {
        NetworkChapter {
            url: url.into(),
            name: name.into(),
            date_upload: upload,
            chapter_number: -1.0,
            scanlator: None,
        }
    }

    #[test]
    fn migration_carries_chapters_categories_and_tracking() {
        let mut conn = crate::open_in_memory().unwrap();
        let cat = create_category(&conn, "Reading").unwrap().id as i64;
        let old = network_to_local(&conn, 1, &nm("/old", "Series")).unwrap();
        let oid = old.id as i64;
        set_favorite(&conn, oid, true, &[cat]).unwrap();
        let row = manga(&conn, oid).unwrap().unwrap();
        let chapters_old: Vec<_> = (1..=3)
            .rev()
            .map(|n| nc(&format!("/old/{n}"), &format!("Ch.{n}"), 0))
            .collect();
        sync_chapters(&mut conn, &row, &chapters_old, 1_000).unwrap();
        let of = chapters(&conn, oid).unwrap();
        let id_of = |n: f64| of.iter().find(|c| c.chapter_number == n).unwrap().id as i64;
        set_read(&conn, &[id_of(1.0), id_of(2.0)], true).unwrap();
        set_bookmark(&conn, &[id_of(1.0)], true).unwrap();
        record_read(&conn, id_of(2.0), 777, 9).unwrap();
        conn.execute(
            "INSERT INTO manga_sync(manga_id, sync_id, remote_id, title, last_chapter_read, total_chapters, status, \
             score, remote_url, start_date, finish_date) VALUES (?, 2, 5, 't', 0, 0, 1, 0, '', 0, 0)",
            [oid],
        )
        .unwrap();
        conn.execute(
            "UPDATE mangas SET chapter_flags = 6, viewer = 2, date_added = 42 WHERE _id = ?",
            [oid],
        )
        .unwrap();

        let new = network_to_local(&conn, 2, &nm("/new", "Series")).unwrap();
        let nid = new.id as i64;
        let new_chapters: Vec<_> = ["3", "2.5", "2", "1"]
            .iter()
            .map(|n| nc(&format!("/new/{n}"), &format!("Chapter {n}"), 0))
            .collect();
        sync_chapters(&mut conn, &new, &new_chapters, 2_000).unwrap();

        assert!(migrate(&mut conn, oid, nid, MIGRATE_ALL, true).unwrap());
        let nc_ = chapters(&conn, nid).unwrap();
        let ch = |n: f64| nc_.iter().find(|c| c.chapter_number == n).unwrap().clone();
        assert!(ch(1.0).read && ch(1.0).bookmark);
        assert!(ch(2.0).read);
        // 2.5 has no match and is above the highest chapter read (2): it stays unread.
        assert!(!ch(2.5).read && !ch(3.0).read);
        let lib: Vec<_> = library(&conn).unwrap().into_iter().map(|e| e.id).collect();
        assert_eq!(lib, vec![nid as u32]);
        assert_eq!(category_ids(&conn, nid).unwrap(), vec![cat as u32]);
        let remote: i64 = conn
            .query_row("SELECT remote_id FROM manga_sync WHERE manga_id = ?", [nid], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(remote, 5);
        let hist = history(&conn, 10, 0, "").unwrap();
        assert_eq!(hist[0].manga_id as i64, nid);
        assert_eq!(hist[0].last_read as i64, 777);
        let moved = manga(&conn, nid).unwrap().unwrap();
        assert_eq!(moved.date_added, Some(42.0));
        let flags: (i64, i64) = conn
            .query_row("SELECT chapter_flags, viewer FROM mangas WHERE _id = ?", [nid], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert_eq!(flags, (6, 2));
        assert!(!manga(&conn, oid).unwrap().unwrap().favorite);
    }

    #[test]
    fn copy_keeps_both_and_skips_what_is_off() {
        let mut conn = crate::open_in_memory().unwrap();
        let old = network_to_local(&conn, 1, &nm("/old", "Series")).unwrap();
        set_favorite(&conn, old.id as i64, true, &[]).unwrap();
        conn.execute(
            "INSERT INTO manga_sync(manga_id, sync_id, remote_id, title, last_chapter_read, total_chapters, status, \
             score, remote_url, start_date, finish_date) VALUES (?, 2, 5, 't', 0, 0, 1, 0, '', 0, 0)",
            [old.id],
        )
        .unwrap();
        let new = network_to_local(&conn, 2, &nm("/new", "Series")).unwrap();
        assert!(migrate(&mut conn, old.id as i64, new.id as i64, MIGRATE_CHAPTERS, false).unwrap());
        let mut lib: Vec<_> = library(&conn).unwrap().into_iter().map(|e| e.id).collect();
        lib.sort();
        assert_eq!(lib, vec![old.id, new.id]);
        let tracks: i64 = conn
            .query_row("SELECT COUNT(*) FROM manga_sync WHERE manga_id = ?", [new.id], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(tracks, 0);
        assert!(!migrate(&mut conn, old.id as i64, 9999, MIGRATE_ALL, true).unwrap());
    }

    #[test]
    fn a_first_fetch_stays_out_of_updates() {
        let mut conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 1, &nm("/series", "Series")).unwrap();
        set_favorite(&conn, m.id as i64, true, &[]).unwrap();
        conn.execute("UPDATE mangas SET date_added = 500 WHERE _id = ?", [m.id])
            .unwrap();
        let row = manga(&conn, m.id as i64).unwrap().unwrap();
        let chs: Vec<_> = (1..=3)
            .rev()
            .map(|n| nc(&format!("/series/{n}"), &format!("Ch.{n}"), 0))
            .collect();
        sync_chapters(&mut conn, &row, &chs, 1_000).unwrap();
        came_with_title(&conn, m.id as i64, 1_000).unwrap();
        assert!(chapters(&conn, m.id as i64)
            .unwrap()
            .iter()
            .all(|c| c.date_fetch == 500.0));
        // A later release is new.
        let mut more = chs.clone();
        more.insert(0, nc("/series/4", "Ch.4", 0));
        sync_chapters(&mut conn, &row, &more, 2_000).unwrap();
        let fresh = chapters(&conn, m.id as i64)
            .unwrap()
            .into_iter()
            .filter(|c| c.date_fetch > 500.0)
            .count();
        assert_eq!(fresh, 1);
    }

    #[test]
    fn unmatched_chapters_up_to_the_highest_read_are_read() {
        let mut conn = crate::open_in_memory().unwrap();
        let old = network_to_local(&conn, 1, &nm("/old", "Series")).unwrap();
        set_favorite(&conn, old.id as i64, true, &[]).unwrap();
        let row = manga(&conn, old.id as i64).unwrap().unwrap();
        let chs: Vec<_> = (1..=3)
            .rev()
            .map(|n| nc(&format!("/old/{n}"), &format!("Ch.{n}"), 0))
            .collect();
        sync_chapters(&mut conn, &row, &chs, 1_000).unwrap();
        let three = chapters(&conn, old.id as i64)
            .unwrap()
            .into_iter()
            .find(|c| c.chapter_number == 3.0)
            .unwrap();
        set_read(&conn, &[three.id as i64], true).unwrap();
        let new = network_to_local(&conn, 2, &nm("/new", "Series")).unwrap();
        let chs: Vec<_> = ["2.5", "2", "1"]
            .iter()
            .map(|n| nc(&format!("/new/{n}"), &format!("Chapter {n}"), 0))
            .collect();
        sync_chapters(&mut conn, &new, &chs, 2_000).unwrap();
        migrate(&mut conn, old.id as i64, new.id as i64, MIGRATE_ALL, true).unwrap();
        let got = chapters(&conn, new.id as i64).unwrap();
        assert!(got.iter().find(|c| c.chapter_number == 2.5).unwrap().read);
    }

    #[test]
    fn nothing_read_leaves_an_unmatched_chapter_zero_unread() {
        let mut conn = crate::open_in_memory().unwrap();
        let cat = create_category(&conn, "Reading").unwrap().id as i64;
        let old = network_to_local(&conn, 1, &nm("/old", "Series")).unwrap();
        set_favorite(&conn, old.id as i64, true, &[cat]).unwrap();
        let row = manga(&conn, old.id as i64).unwrap().unwrap();
        sync_chapters(&mut conn, &row, &[nc("/old/1", "Ch.1", 0)], 1_000).unwrap();
        let new = network_to_local(&conn, 2, &nm("/new", "Series")).unwrap();
        let chs: Vec<_> = ["1", "0"]
            .iter()
            .map(|n| nc(&format!("/new/{n}"), &format!("Chapter {n}"), 0))
            .collect();
        sync_chapters(&mut conn, &new, &chs, 2_000).unwrap();
        migrate(&mut conn, old.id as i64, new.id as i64, MIGRATE_ALL, true).unwrap();
        assert!(chapters(&conn, new.id as i64).unwrap().iter().all(|c| !c.read));
        // Leaving the library drops the old entry's category links, as `set_favorite(false)` does.
        assert!(category_ids(&conn, old.id as i64).unwrap().is_empty());
        assert_eq!(category_ids(&conn, new.id as i64).unwrap(), vec![cat as u32]);
    }

    #[test]
    fn library_flow() {
        let mut conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 42, &nm("/a", "Blue Moon Diaries")).unwrap();
        assert!(!m.favorite);
        let again = network_to_local(
            &conn,
            42,
            &NetworkManga {
                thumbnail_url: Some("x".into()),
                ..nm("/a", "")
            },
        )
        .unwrap();
        assert_eq!(again.id, m.id);
        assert_eq!(again.thumbnail_url.as_deref(), Some("x"));
        let cat = create_category(&conn, "Reading").unwrap();
        set_favorite(&conn, m.id as i64, true, &[cat.id as i64]).unwrap();
        let mr = manga(&conn, m.id as i64).unwrap().unwrap();
        let added = sync_chapters(
            &mut conn,
            &mr,
            &[
                nc("/c3", "Ch. 3", 3000),
                nc("/c2", "Ch. 2", 2000),
                nc("/c1", "Ch. 1", 1000),
            ],
            10_000,
        )
        .unwrap();
        assert_eq!(added, 3);
        let ch = chapters(&conn, m.id as i64).unwrap();
        assert_eq!(ch[0].chapter_number, 3.0);
        assert!(ch[2].date_fetch < ch[0].date_fetch);
        mark_previous_read(&conn, ch[0].id as i64).unwrap();
        let lib = library(&conn).unwrap();
        assert_eq!((lib[0].unread, lib[0].read_count, lib[0].total), (1, 2, 3));
        assert_eq!(lib[0].category_ids, vec![cat.id]);
        assert_eq!(search_library(&conn, "moon dia").unwrap(), vec![m.id]);
        assert!(search_library(&conn, "zzz").unwrap().is_empty());
        // A re-upload under a new URL keeps the read state; it isn't a "new" chapter.
        let mr = manga(&conn, m.id as i64).unwrap().unwrap();
        let added = sync_chapters(
            &mut conn,
            &mr,
            &[
                nc("/c3", "Ch. 3", 3000),
                nc("/c2", "Ch. 2", 2000),
                nc("/c1b", "Ch. 1", 1000),
            ],
            20_000,
        )
        .unwrap();
        assert_eq!(added, 0);
        assert!(chapters(&conn, m.id as i64).unwrap()[2].read);
        record_read(&conn, ch[1].id as i64, 5000, 60_000).unwrap();
        assert_eq!(history(&conn, 10, 0, "").unwrap()[0].chapter_id, ch[1].id);
        assert_eq!(
            updates(&conn, 10, 0).unwrap().len(),
            0,
            "fetched before date_added? no: date_added is now"
        );
        assert_eq!(day_in(0, chrono::FixedOffset::east_opt(0).unwrap()), "1970-01-01");
    }

    #[test]
    fn reading_stats_reads_the_history_tables() {
        let conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 42, &nm("/u", "Weekly")).unwrap();
        conn.execute(
            "INSERT INTO chapters (manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, source_order, date_fetch, date_upload) \
             VALUES (?, '/c1', 'Ch 1', 0, 0, 0, 0, 1, 0, 0, 0)",
            [m.id],
        )
        .unwrap();
        let cid: i64 = conn.query_row("SELECT _id FROM chapters", [], |r| r.get(0)).unwrap();
        set_progress(&conn, cid, 9, 0, true).unwrap();
        record_read(&conn, cid, 5_000, 1_000).unwrap();
        let data = reading_stats(&conn).unwrap();
        assert_eq!(data.sessions.len(), 1);
        assert_eq!(data.sessions[0].time_read, 1000.0);
        assert_eq!(data.finishes.len(), 1);
        assert_eq!(data.days[0].day, "1970-01-01");
        assert!(data.series[0].caught_up);
    }

    #[test]
    fn reading_days_follow_the_local_day_not_utc() {
        use chrono::FixedOffset;
        // 2026-12-09 23:30 in Berlin (UTC+1) is 22:30 UTC, and 07:30 the next day in Tokyo.
        let at = 1_796_855_400_000;
        let berlin = FixedOffset::east_opt(3600).unwrap();
        let tokyo = FixedOffset::east_opt(9 * 3600).unwrap();
        let new_york = FixedOffset::west_opt(5 * 3600).unwrap();
        assert_eq!(day_in(at, berlin), "2026-12-09");
        assert_eq!(day_in(at, tokyo), "2026-12-10");
        assert_eq!(day_in(at, new_york), "2026-12-09");
        // One minute past local midnight in Berlin is already the 10th, while UTC still says the 9th.
        assert_eq!(day_in(at + 31 * 60_000, berlin), "2026-12-10");
        assert_eq!(
            day_in(at + 31 * 60_000, FixedOffset::east_opt(0).unwrap()),
            "2026-12-09"
        );
        // The same shape as iOS `ReadingDay.key`.
        assert_eq!(day_of(at).len(), 10);
    }

    #[test]
    fn reading_time_is_added_per_day_and_the_plan_reads_its_series() {
        let conn = crate::open_in_memory().unwrap();
        let m = network_to_local(&conn, 42, &nm("/u", "Weekly")).unwrap();
        for (i, n) in ["/c1", "/c2"].iter().enumerate() {
            conn.execute(
                "INSERT INTO chapters (manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, \
                 source_order, date_fetch, date_upload) VALUES (?, ?, 'Ch', 0, 0, 0, 0, ?, ?, 0, 0)",
                params![m.id, n, (i + 1) as f64, 1 - i as i64],
            )
            .unwrap();
        }
        let ids: Vec<i64> = conn
            .prepare("SELECT _id FROM chapters ORDER BY source_order DESC")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<rusqlite::Result<_>>()
            .unwrap();
        set_progress(&conn, ids[0], 9, 0, true).unwrap();
        record_read(&conn, ids[0], 5_000, 1_000).unwrap();
        record_reading_time(
            &conn,
            ids[0],
            &[("2026-12-09".into(), 30_000), ("2026-12-10".into(), 15_000)],
        )
        .unwrap();
        let days = reading_stats(&conn).unwrap().days;
        assert_eq!(days.iter().find(|d| d.day == "2026-12-09").unwrap().time_read, 30_000.0);
        let r = series_reading(&conn, m.id as i64).unwrap();
        assert_eq!(r.time_read, 46_000.0);
        assert_eq!(r.finish_times.len(), 1);

        let key = "42\n/u".to_string();
        let rows = plan_series(&conn, &[key.clone(), "9\n/nope".into()]).unwrap();
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].unread, 1);
        assert_eq!(rows[0].next_chapter_id, Some(ids[1] as u32));
        let finishes = plan_finishes(&conn, 0, i64::MAX).unwrap();
        assert_eq!(
            finishes,
            vec![PlanFinish {
                series: key,
                chapter: "/c1".into()
            }]
        );
    }
}
