//! Restoring novels (`docs/media-backup-format.md`, "Restore rules (novels)"):
//!
//! - entries match on (source, url); a new or never-initialized entry takes the backup's details, favorite is
//!   OR-ed, date added (when > 0), kind and viewer flags come from the backup;
//! - novel categories match by name, case-insensitively, among novel categories only; missing ones go at the end;
//! - chapters match on url: read and bookmark are OR-ed, the locator and progress come together from the side with
//!   the later `last_read` (a tie keeps the local ones, unless the chapter has none yet); new chapters take the
//!   backup's fetch time or `now`;
//! - history: the latest `last_read` and the longest read time win; tracks upsert per (novel, tracker);
//! - novel repos are a union;
//! - annotations merge by (chapter url, locator, kind), the later `updated_at` winning; unknown kinds and colours are
//!   skipped (`yorin_db::novel_annotations::restore`).
//!
//! A local book (url `sha256:<hex>`) comes back without its file: `file_sha256` is set from the url, so importing
//! the same file again finds the entry.

use std::collections::HashMap;

use yorin_db::rusqlite::{params, OptionalExtension, Transaction};

use crate::novel_model::BackupNovel;
use crate::restore::{in_savepoint, restore_categories, restore_history, SourceNames};
use crate::{Error, RestoreSummary};

#[derive(Default)]
struct Counts {
    chapters_added: u32,
    history: u32,
    tracks: u32,
}

pub(crate) fn restore_novels_part(
    tx: &Transaction,
    backup: &crate::Backup,
    now: i64,
    summary: &mut RestoreSummary,
) -> Result<(), Error> {
    let mut sources = SourceNames::default();
    for source in &backup.novel_sources {
        sources.set(source.source_id, &source.name);
    }
    let category_ids = restore_categories(
        tx,
        &backup.novel_categories,
        "novel_category",
        "INSERT INTO novel_category (name, sort, flags) VALUES (?1, ?2, ?3)",
        &mut summary.novel_categories_created,
    )?;
    for entry in &backup.novels {
        sources.set_if_missing(entry.source);
        let mut counts = Counts::default();
        match in_savepoint(tx, || restore_novel(tx, entry, &category_ids, now, &mut counts))? {
            Ok(()) => {
                summary.novels += 1;
                summary.novel_chapters_added += counts.chapters_added;
                summary.novel_history += counts.history;
                summary.novel_tracks += counts.tracks;
            }
            Err(message) => summary.errors.push(format!("{}: {message}", entry.title)),
        }
    }
    if let Some(extras) = &backup.extras {
        for repo in extras.novel_repos.iter().filter(|r| !r.url.is_empty()) {
            summary.novel_repos_added += tx.execute(
                "INSERT OR IGNORE INTO novel_source_repo (url, name, kind, added_at, position) \
                 VALUES (?1, ?2, 'lnreader', ?3, (SELECT COALESCE(MAX(position), -1) + 1 FROM novel_source_repo))",
                params![repo.url, repo.name, now],
            )? as u32;
        }
    }
    summary.novel_sources = sources.into_vec();
    Ok(())
}

struct StoredNovel {
    id: i64,
    title: String,
    cover_url: Option<String>,
    favorite: bool,
    initialized: bool,
    date_added: i64,
}

fn restore_novel(
    tx: &Transaction,
    entry: &BackupNovel,
    category_ids: &HashMap<i64, i64>,
    now: i64,
    counts: &mut Counts,
) -> Result<(), Error> {
    let stored = tx
        .prepare_cached(
            "SELECT _id, title, cover_url, favorite, initialized, date_added FROM novel \
             WHERE source_id = ?1 AND url = ?2",
        )?
        .query_row(params![entry.source, entry.url], |r| {
            Ok(StoredNovel {
                id: r.get(0)?,
                title: r.get(1)?,
                cover_url: r.get(2)?,
                favorite: r.get(3)?,
                initialized: r.get(4)?,
                date_added: r.get(5)?,
            })
        })
        .optional()?;
    let favorite = stored.as_ref().is_some_and(|s| s.favorite) || entry.favorite;
    let date_added = if entry.date_added > 0 {
        entry.date_added
    } else {
        stored.as_ref().map_or(0, |s| s.date_added)
    };
    let kind = if (0..=2).contains(&entry.kind) { entry.kind } else { 0 };
    let genre = (!entry.genres.is_empty()).then(|| entry.genres.join(", "));
    let sha = (kind == 2).then(|| entry.url.strip_prefix("sha256:")).flatten();

    let novel_id = match &stored {
        None => {
            tx.prepare_cached(
                "INSERT INTO novel (source_id, url, title, author, artist, description, genre, status, cover_url, \
                 kind, favorite, date_added, last_update, initialized, viewer_flags, chapter_flags, file_sha256) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, 0, ?13, ?14, 0, ?15)",
            )?
            .execute(params![
                entry.source,
                entry.url,
                entry.title,
                entry.author,
                entry.artist,
                entry.description,
                genre,
                entry.status,
                entry.cover_url,
                kind,
                favorite,
                date_added,
                entry.description.is_some(),
                entry.viewer_flags,
                sha,
            ])?;
            tx.last_insert_rowid()
        }
        Some(s) => {
            if !s.initialized {
                let title = if entry.title.is_empty() { &s.title } else { &entry.title };
                tx.prepare_cached(
                    "UPDATE novel SET title = ?2, author = ?3, artist = ?4, description = ?5, genre = ?6, \
                     status = ?7, cover_url = ?8, initialized = ?9 WHERE _id = ?1",
                )?
                .execute(params![
                    s.id,
                    title,
                    entry.author,
                    entry.artist,
                    entry.description,
                    genre,
                    entry.status,
                    entry.cover_url.as_ref().or(s.cover_url.as_ref()),
                    entry.description.is_some(),
                ])?;
            }
            tx.prepare_cached(
                "UPDATE novel SET favorite = ?2, date_added = ?3, kind = ?4, viewer_flags = ?5, \
                 file_sha256 = COALESCE(file_sha256, ?6) WHERE _id = ?1",
            )?
            .execute(params![s.id, favorite, date_added, kind, entry.viewer_flags, sha])?;
            s.id
        }
    };

    if favorite {
        yorin_db::library_pins::restore_pin(
            tx,
            yorin_db::library_pins::PinKind::Novel,
            novel_id,
            stored.is_none(),
            entry.pinned_at,
        )?;
    }
    // External ids: the last value per provider wins, replacing what is stored.
    for x in &entry.external_ids {
        tx.prepare_cached("INSERT OR REPLACE INTO novel_external_id (novel_id, provider, value) VALUES (?1, ?2, ?3)")?
            .execute(params![novel_id, x.provider, x.value])?;
    }

    let chapter_ids = restore_chapters(tx, entry, novel_id, now, counts)?;

    for order in &entry.categories {
        let Some(&category_id) = category_ids.get(order) else {
            continue;
        };
        tx.prepare_cached("INSERT OR IGNORE INTO novel_categories (novel_id, category_id) VALUES (?1, ?2)")?
            .execute([novel_id, category_id])?;
    }

    counts.history += restore_history(
        tx,
        &entry.history,
        &chapter_ids,
        "INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?1, ?2, ?3) \
         ON CONFLICT(chapter_id) DO UPDATE SET last_read = MAX(last_read, excluded.last_read), \
         read_duration_ms = MAX(read_duration_ms, excluded.read_duration_ms)",
    )?;

    for t in &entry.tracks {
        tx.prepare_cached(
            "INSERT INTO novel_track (novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, \
             total_chapters, status, score, remote_url, start_date, finish_date, private) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
        )?
        .execute(params![
            novel_id,
            t.sync_id,
            t.media_id,
            (t.library_id != 0).then_some(t.library_id),
            t.title,
            f64::from(t.last_chapter_read),
            t.total_chapters,
            t.status,
            f64::from(t.score),
            t.tracking_url,
            t.started_date,
            t.finished_date,
            t.is_private,
        ])?;
        counts.tracks += 1;
    }

    yorin_db::novel_annotations::restore(tx, novel_id, &entry.annotations)?;
    Ok(())
}

struct StoredChapter {
    id: i64,
    read: bool,
    bookmark: bool,
    locator: Option<String>,
    progress: f64,
    last_read: i64,
}

/// Merges chapters; returns chapter url → local id.
fn restore_chapters(
    tx: &Transaction,
    entry: &BackupNovel,
    novel_id: i64,
    now: i64,
    counts: &mut Counts,
) -> Result<HashMap<String, i64>, Error> {
    let mut by_url: HashMap<String, StoredChapter> = HashMap::new();
    {
        let mut stmt = tx.prepare_cached(
            "SELECT _id, url, read, bookmark, locator, progress, last_read FROM novel_chapter \
             WHERE novel_id = ?1 ORDER BY _id",
        )?;
        let mut rows = stmt.query([novel_id])?;
        while let Some(r) = rows.next()? {
            let url: String = r.get(1)?;
            by_url.entry(url).or_insert(StoredChapter {
                id: r.get(0)?,
                read: r.get(2)?,
                bookmark: r.get(3)?,
                locator: r.get(4)?,
                progress: r.get(5)?,
                last_read: r.get(6)?,
            });
        }
    }
    for (index, backup) in entry.chapters.iter().enumerate() {
        if let Some(c) = by_url.get_mut(&backup.url) {
            c.read = c.read || backup.read;
            c.bookmark = c.bookmark || backup.bookmark;
            let backup_has_position = backup.locator.is_some() || backup.progress > 0.0;
            let take_backup =
                backup_has_position && (backup.last_read > c.last_read || (c.locator.is_none() && c.progress <= 0.0));
            if take_backup {
                c.locator = backup.locator.clone();
                c.progress = backup.progress;
                c.last_read = c.last_read.max(backup.last_read);
            }
            tx.prepare_cached(
                "UPDATE novel_chapter SET read = ?2, bookmark = ?3, locator = ?4, progress = ?5, last_read = ?6 \
                 WHERE _id = ?1",
            )?
            .execute(params![c.id, c.read, c.bookmark, c.locator, c.progress, c.last_read])?;
        } else {
            let date_fetch = if backup.date_fetch > 0 { backup.date_fetch } else { now };
            tx.prepare_cached(
                "INSERT INTO novel_chapter (novel_id, url, name, number, volume, source_order, date_upload, \
                 date_fetch, read, bookmark, locator, progress, last_read) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
            )?
            .execute(params![
                novel_id,
                backup.url,
                backup.name,
                f64::from(backup.number),
                crate::export_novels::volume_number(&backup.volume),
                index as i64,
                backup.date_upload,
                date_fetch,
                backup.read,
                backup.bookmark,
                backup.locator,
                backup.progress,
                backup.last_read,
            ])?;
            let id = tx.last_insert_rowid();
            by_url.insert(
                backup.url.clone(),
                StoredChapter {
                    id,
                    read: backup.read,
                    bookmark: backup.bookmark,
                    locator: backup.locator.clone(),
                    progress: backup.progress,
                    last_read: backup.last_read,
                },
            );
            counts.chapters_added += 1;
        }
    }
    Ok(by_url.into_iter().map(|(url, c)| (url, c.id)).collect())
}
