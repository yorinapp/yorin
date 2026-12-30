//! Novels in a backup (`docs/media-backup-format.md`, "Novels"): the library (`novel.favorite = 1`) with the
//! chapters that have state, history, tracks and external ids, the novel categories (written with their local id),
//! the names of the sources the app passes in, and the LNReader repos (`ShioriExtras` 6).
//!
//! Never written: book files and their paths, OPDS credentials, downloaded chapter HTML.
//!
//! Row order is part of the bytes: entries by `_id`, chapters by `source_order, _id`, tracks by `tracker_id`,
//! external ids by `provider`, categories by `sort`, repos by `position, url`.

use std::collections::{HashMap, HashSet};

use yorin_db::rusqlite::Connection;

use crate::model::{
    Backup, BackupCategory, BackupExternalId, BackupHistory, BackupSource, BackupTracking, ShioriExtras,
};
use crate::novel_model::{BackupNovel, BackupNovelChapter, BackupNovelRepo};
use crate::{Error, ExportContext, ExportOptions, DESKTOP_APP_ID};

/// `novel_chapter.volume` (a number, -1 for none) as the backup's volume name.
pub(crate) fn volume_name(volume: f64) -> String {
    if volume < 0.0 {
        String::new()
    } else if volume.fract() == 0.0 {
        format!("{}", volume as i64)
    } else {
        format!("{volume}")
    }
}

/// The inverse: the first number in a volume name ("2", "Volume 2", "Vol. 2.5"), -1 when there is none.
pub(crate) fn volume_number(name: &str) -> f64 {
    let bytes = name.as_bytes();
    let Some(start) = bytes.iter().position(u8::is_ascii_digit) else {
        return -1.0;
    };
    let mut end = start;
    let mut dot = false;
    while end < bytes.len() {
        match bytes[end] {
            b'0'..=b'9' => end += 1,
            b'.' if !dot && bytes.get(end + 1).is_some_and(u8::is_ascii_digit) => {
                dot = true;
                end += 1;
            }
            _ => break,
        }
    }
    name[start..end].parse().unwrap_or(-1.0)
}

/// A cover that is a web address; a local file path never travels.
fn remote_cover(url: Option<String>) -> Option<String> {
    url.filter(|u| {
        let u = u.trim();
        !u.is_empty()
            && !u.starts_with('/')
            && !u.starts_with("file:")
            && !u.starts_with('~')
            && !u
                .as_bytes()
                .get(1)
                .is_some_and(|c| *c == b':' && u.as_bytes()[0].is_ascii_alphabetic())
    })
}

fn non_empty(text: Option<String>) -> Option<String> {
    text.filter(|t| !t.is_empty())
}

pub(crate) fn add_novels(
    conn: &Connection,
    backup: &mut Backup,
    options: &ExportOptions,
    context: &ExportContext,
) -> Result<(), Error> {
    let categories: Vec<BackupCategory> = {
        let mut stmt = conn.prepare("SELECT _id, name, sort, flags FROM novel_category ORDER BY sort, _id")?;
        let rows = stmt.query_map([], |r| {
            Ok(BackupCategory {
                id: r.get(0)?,
                name: r.get(1)?,
                order: r.get(2)?,
                flags: r.get(3)?,
                section: None,
            })
        })?;
        rows.collect::<Result<_, _>>()?
    };
    let mut order_by_id: HashMap<i64, i64> = HashMap::new();
    for c in &categories {
        order_by_id.entry(c.id).or_insert(c.order);
    }
    if options.categories {
        backup.novel_categories = categories;
    }

    let mut entries = Vec::new();
    {
        let mut stmt = conn.prepare(
            "SELECT _id, source_id, url, title, author, artist, description, genre, status, cover_url, kind, \
             date_added, favorite, viewer_flags, pinned_at FROM novel WHERE favorite = 1 ORDER BY _id",
        )?;
        let mut rows = stmt.query([])?;
        while let Some(r) = rows.next()? {
            let novel_id: i64 = r.get(0)?;
            let mut entry = BackupNovel::new(r.get(1)?, r.get::<_, String>(2)?);
            entry.title = r.get(3)?;
            entry.author = non_empty(r.get(4)?);
            entry.artist = non_empty(r.get(5)?);
            entry.description = non_empty(r.get(6)?);
            entry.genres = crate::export::genres(r.get(7)?);
            entry.status = r.get(8)?;
            entry.cover_url = remote_cover(r.get(9)?);
            entry.kind = r.get(10)?;
            entry.date_added = r.get(11)?;
            entry.favorite = r.get(12)?;
            entry.viewer_flags = r.get(13)?;
            entry.pinned_at = yorin_db::library_pins::pinned_at(r.get(14)?);
            add_children(conn, &mut entry, novel_id, &order_by_id, options)?;
            entries.push(entry);
        }
    }
    let mut source_ids: Vec<i64> = entries.iter().map(|e| e.source).collect();
    source_ids.sort_unstable();
    source_ids.dedup();
    let names: HashMap<i64, &String> = context.novel_source_names.iter().map(|(id, n)| (*id, n)).collect();
    backup.novel_sources = source_ids
        .into_iter()
        .map(|id| BackupSource {
            name: names.get(&id).map(|n| (*n).clone()).unwrap_or_default(),
            source_id: id,
        })
        .collect();
    backup.novels = entries;

    // IReader indexes go in `mangaRepos` (kind `ireader`, `manga_repos.rs`); field 6 is LNReader repos only.
    let repos: Vec<BackupNovelRepo> = {
        let mut stmt =
            conn.prepare("SELECT url, name FROM novel_source_repo WHERE kind != 'ireader' ORDER BY position, url")?;
        let rows = stmt.query_map([], |r| {
            Ok(BackupNovelRepo {
                url: r.get(0)?,
                name: r.get(1)?,
            })
        })?;
        rows.collect::<Result<_, _>>()?
    };
    if !repos.is_empty() {
        let extras = backup.extras.get_or_insert_with(|| ShioriExtras::new(DESKTOP_APP_ID));
        extras.novel_repos = repos;
    }
    Ok(())
}

fn add_children(
    conn: &Connection,
    entry: &mut BackupNovel,
    novel_id: i64,
    order_by_id: &HashMap<i64, i64>,
    options: &ExportOptions,
) -> Result<(), Error> {
    {
        let mut stmt =
            conn.prepare_cached("SELECT provider, value FROM novel_external_id WHERE novel_id = ?1 ORDER BY provider")?;
        let rows = stmt.query_map([novel_id], |r| {
            Ok(BackupExternalId {
                provider: r.get(0)?,
                value: r.get(1)?,
            })
        })?;
        entry.external_ids = rows.collect::<Result<_, _>>()?;
    }
    if options.categories {
        let mut stmt =
            conn.prepare_cached("SELECT category_id FROM novel_categories WHERE novel_id = ?1 ORDER BY category_id")?;
        let linked: Vec<i64> = stmt.query_map([novel_id], |r| r.get(0))?.collect::<Result<_, _>>()?;
        entry.categories = linked.iter().filter_map(|id| order_by_id.get(id).copied()).collect();
    }
    if options.tracking {
        let mut stmt = conn.prepare_cached(
            "SELECT tracker_id, library_id, remote_id, remote_url, title, last_chapter_read, total_chapters, score, \
             status, start_date, finish_date, private FROM novel_track WHERE novel_id = ?1 ORDER BY tracker_id, _id",
        )?;
        let rows = stmt.query_map([novel_id], |r| {
            Ok(BackupTracking {
                sync_id: r.get(0)?,
                library_id: r.get::<_, Option<i64>>(1)?.unwrap_or(0),
                media_id: r.get(2)?,
                tracking_url: r.get(3)?,
                title: r.get(4)?,
                last_chapter_read: r.get::<_, f64>(5)? as f32,
                total_chapters: r.get(6)?,
                score: r.get::<_, f64>(7)? as f32,
                status: r.get(8)?,
                started_date: r.get(9)?,
                finished_date: r.get(10)?,
                is_private: r.get(11)?,
            })
        })?;
        entry.tracks = rows.collect::<Result<_, _>>()?;
    }
    // History decides which chapters count as "with state" even when history itself is left out.
    let history: Vec<BackupHistory> = {
        let mut stmt = conn.prepare_cached(
            "SELECT c.url, h.last_read, h.read_duration_ms FROM novel_history h \
             JOIN novel_chapter c ON c._id = h.chapter_id WHERE c.novel_id = ?1 ORDER BY c.source_order, c._id",
        )?;
        let rows = stmt.query_map([novel_id], |r| {
            Ok(BackupHistory {
                url: r.get(0)?,
                last_read: r.get(1)?,
                read_duration: r.get(2)?,
            })
        })?;
        rows.collect::<Result<_, _>>()?
    };
    if options.chapters {
        let started: HashSet<&str> = history.iter().map(|h| h.url.as_str()).collect();
        let mut stmt = conn.prepare_cached(
            "SELECT url, name, number, volume, read, bookmark, locator, progress, date_fetch, date_upload, last_read \
             FROM novel_chapter WHERE novel_id = ?1 ORDER BY source_order, _id",
        )?;
        let mut rows = stmt.query([novel_id])?;
        let mut chapters = Vec::new();
        while let Some(r) = rows.next()? {
            let mut c = BackupNovelChapter::new(r.get::<_, String>(0)?, r.get::<_, String>(1)?);
            c.number = r.get::<_, f64>(2)? as f32;
            c.volume = volume_name(r.get(3)?);
            c.read = r.get(4)?;
            c.bookmark = r.get(5)?;
            c.locator = r.get(6)?;
            c.progress = r.get(7)?;
            c.date_fetch = r.get(8)?;
            c.date_upload = r.get(9)?;
            c.last_read = r.get(10)?;
            let has_state = c.read || c.bookmark || c.locator.is_some() || c.progress > 0.0;
            if options.full_chapter_lists || has_state || started.contains(c.url.as_str()) {
                chapters.push(c);
            }
        }
        entry.chapters = chapters;
    }
    if options.history {
        entry.history = history;
    }
    entry.annotations = yorin_db::novel_annotations::for_backup(conn, novel_id)?;
    Ok(())
}
