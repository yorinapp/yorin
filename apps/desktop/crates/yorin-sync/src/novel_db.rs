//! The novels side of sync against the database: this device's novels snapshot and writing a merge result back,
//! with the triggers suppressed (`sync_flags` is shared). The same shape as `media_db.rs`; the differences are the
//! locator (with its progress, and the device that set it) and the chapter details.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use serde::Serialize;
use yorin_db::rusqlite::{params, Connection, OptionalExtension, TransactionBehavior};

use crate::media_model::{MediaSyncTrack, MediaSyncTrackLink};
use crate::merge::{self, NovelSyncMergeResult};
use crate::model::{Millis, Stamped, SyncCategory, SyncLibraryState, SyncPositionDevice};
use crate::novel_model::{
    NovelLocator, NovelSyncChapter, NovelSyncChapterInfo, NovelSyncEntry, NovelSyncKey, NovelSyncSnapshot,
};
use crate::stamps::{self, PositionEntry, Stamps};
use crate::SyncError;

const CHANGES: &str = "novel_sync_changes";
const POSITIONS: &str = "novel_sync_position_devices";

/// What applying other devices' novel changes did here.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
pub struct NovelSyncApplyReport {
    /// Novels in another device's library that were not on this one.
    pub novels_added: u32,
    /// Library membership, categories and flags.
    pub novels_changed: u32,
    pub chapters_changed: u32,
    pub categories_changed: u32,
    pub tracks_changed: u32,
}

impl NovelSyncApplyReport {
    pub fn total(&self) -> u32 {
        self.novels_added + self.novels_changed + self.chapters_changed + self.categories_changed + self.tracks_changed
    }
}

/// `novel_chapter.volume` (a number, -1 for none) as the volume name sync carries.
fn volume_name(volume: f64) -> String {
    if volume < 0.0 {
        String::new()
    } else if volume.fract() == 0.0 {
        format!("{}", volume as i64)
    } else {
        format!("{volume}")
    }
}

/// The first number in a volume name ("2", "Volume 2", "Vol. 2.5"); -1 when there is none.
fn volume_number(name: &str) -> f64 {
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

/// This device's novels state, as it would be published.
pub fn novel_snapshot(conn: &Connection, device: Option<&SyncPositionDevice>) -> Result<NovelSyncSnapshot, SyncError> {
    Ok(LocalState::read(conn, device)?.snapshot)
}

/// Merges other devices' novel snapshots into the database in one transaction and returns the merged state to
/// publish.
pub fn apply_novels(
    conn: &mut Connection,
    remotes: &[&NovelSyncSnapshot],
    device: Option<&SyncPositionDevice>,
) -> Result<(NovelSyncApplyReport, NovelSyncSnapshot), SyncError> {
    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    let local = LocalState::read(&tx, device)?;
    let mut all = vec![&local.snapshot];
    all.extend_from_slice(remotes);
    let merged = merge::merge_novels(&all);
    stamps::set_suppressed(&tx, true)?;
    let mut applier = Applier {
        db: &tx,
        local,
        report: NovelSyncApplyReport::default(),
    };
    applier.apply(&merged)?;
    let report = applier.report;
    stamps::set_suppressed(&tx, false)?;
    let snapshot = LocalState::read(&tx, device)?.snapshot;
    tx.commit()?;
    Ok((report, snapshot))
}

struct LocalState {
    snapshot: NovelSyncSnapshot,
    novel_ids: HashMap<NovelSyncKey, i64>,
    category_ids: HashMap<String, i64>,
    stamps: Stamps,
    positions: HashMap<String, PositionEntry>,
}

/// A `novel_track` row as sync sees it.
struct TrackRow {
    tracker_id: i64,
    link: MediaSyncTrackLink,
    status: i64,
    score: f64,
    progress: f64,
    dates: Vec<i64>,
}

impl LocalState {
    fn read(conn: &Connection, device: Option<&SyncPositionDevice>) -> Result<Self, SyncError> {
        let mut state = LocalState {
            snapshot: NovelSyncSnapshot::default(),
            novel_ids: HashMap::new(),
            category_ids: HashMap::new(),
            stamps: Stamps::read(conn, CHANGES)?,
            positions: stamps::read_positions(conn, POSITIONS)?,
        };
        state.snapshot.categories = state.read_categories(conn)?;
        state.snapshot.novels = state.read_novels(conn, device)?;
        Ok(state)
    }

    fn read_categories(&mut self, conn: &Connection) -> Result<Vec<SyncCategory>, SyncError> {
        let mut categories = Vec::new();
        let mut stmt = conn.prepare("SELECT _id, name, sort, flags, sync_uuid FROM novel_category")?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, i64>(2)?,
                r.get::<_, i64>(3)?,
                r.get::<_, String>(4)?,
            ))
        })?;
        let s = &self.stamps;
        for row in rows {
            let (row_id, name, order, flags, id) = row?;
            let mut category = SyncCategory::new(&id, Stamped::new(name, s.get("category", &id, "name")));
            category.order = Stamped::new(order, s.get("category", &id, "order"));
            category.flags = Stamped::new(flags, s.get("category", &id, "flags"));
            category.deleted = Stamped::new(false, s.get("category", &id, "deleted"));
            categories.push(category);
            self.category_ids.insert(id, row_id);
        }
        for (id, fields) in self.stamps.entries.get("category").into_iter().flatten() {
            if self.category_ids.contains_key(id) {
                continue;
            }
            let Some(&deleted) = fields.get("deleted") else {
                continue;
            };
            let mut tombstone = SyncCategory::new(id, Stamped::unset(String::new()));
            tombstone.deleted = Stamped::new(true, deleted);
            categories.push(tombstone);
        }
        categories.sort_by(|a, b| a.id.cmp(&b.id));
        Ok(categories)
    }

    fn read_novels(
        &mut self,
        conn: &Connection,
        device: Option<&SyncPositionDevice>,
    ) -> Result<Vec<NovelSyncEntry>, SyncError> {
        let mut memberships: HashMap<i64, Vec<String>> = HashMap::new();
        {
            let mut stmt = conn.prepare(
                "SELECT nc.novel_id, c.sync_uuid FROM novel_categories nc \
                 JOIN novel_category c ON c._id = nc.category_id",
            )?;
            for row in stmt.query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))? {
                let (novel, uuid) = row?;
                memberships.entry(novel).or_default().push(uuid);
            }
        }
        let mut external_ids: HashMap<i64, BTreeMap<String, String>> = HashMap::new();
        {
            let mut stmt = conn.prepare("SELECT novel_id, provider, value FROM novel_external_id")?;
            for row in stmt.query_map([], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?, r.get::<_, String>(2)?))
            })? {
                let (novel, provider, value) = row?;
                external_ids.entry(novel).or_default().insert(provider, value);
            }
        }
        let tracks = read_tracks(conn)?;
        let chapters = self.read_chapters(conn, device)?;
        let tombstones = self.stamps.track_tombstones();

        let mut stmt = conn.prepare(
            "SELECT n._id, n.source_id, n.url, n.kind, n.title, n.author, n.cover_url, n.favorite, n.date_added, \
                n.chapter_flags, n.viewer_flags \
             FROM novel n \
             WHERE n.favorite = 1 \
                OR EXISTS (SELECT 1 FROM novel_chapter c JOIN novel_history h ON h.chapter_id = c._id \
                    WHERE c.novel_id = n._id) \
                OR (n.source_id || char(10) || n.url) IN (SELECT key FROM novel_sync_changes WHERE entity = 'novel')",
        )?;
        let mut rows = stmt.query([])?;
        let s = &self.stamps;
        let mut novels = Vec::new();
        while let Some(row) = rows.next()? {
            let id: i64 = row.get("_id")?;
            let key = NovelSyncKey {
                source: row.get("source_id")?,
                url: row.get("url")?,
            };
            let stored = key.stored();
            let mut entry = NovelSyncEntry::new(key.clone());
            entry.kind = row.get("kind")?;
            entry.title = row.get("title")?;
            entry.author = row.get::<_, Option<String>>("author")?.filter(|a| !a.is_empty());
            entry.thumbnail_url = remote_cover(row.get("cover_url")?);
            entry.external_ids = external_ids.remove(&id).unwrap_or_default();
            entry.library = Stamped::new(
                SyncLibraryState {
                    favorite: row.get("favorite")?,
                    date_added: row.get("date_added")?,
                },
                s.get("novel", &stored, "favorite"),
            );
            entry.chapter_flags = Stamped::new(row.get("chapter_flags")?, s.get("novel", &stored, "chapterFlags"));
            entry.viewer_flags = Stamped::new(row.get("viewer_flags")?, s.get("novel", &stored, "viewerFlags"));
            let mut ids = memberships.get(&id).cloned().unwrap_or_default();
            ids.sort();
            entry.categories = Stamped::new(ids, s.get("novel", &stored, "categories"));
            entry.tracks = self.tracks(
                tracks.get(&id).map(Vec::as_slice).unwrap_or_default(),
                tombstones.get(&stored),
                &stored,
            );
            entry.chapters = chapters.get(&id).cloned().unwrap_or_default();
            self.novel_ids.insert(key, id);
            novels.push(entry);
        }
        novels.sort_by(|a, b| a.key.cmp(&b.key));
        Ok(novels)
    }

    fn tracks(&self, records: &[TrackRow], removed: Option<&HashMap<i64, Millis>>, key: &str) -> Vec<MediaSyncTrack> {
        let s = &self.stamps;
        let mut tracks: Vec<MediaSyncTrack> = records
            .iter()
            .map(|r| {
                let stored = format!("{key}\n{}", r.tracker_id);
                MediaSyncTrack {
                    tracker_id: r.tracker_id,
                    link: Stamped::new(r.link.clone(), s.get("track", &stored, "link")),
                    status: Stamped::new(r.status, s.get("track", &stored, "status")),
                    score: Stamped::new(r.score, s.get("track", &stored, "score")),
                    progress: Stamped::new(r.progress, s.get("track", &stored, "progress")),
                    dates: Stamped::new(r.dates.clone(), s.get("track", &stored, "dates")),
                    deleted: Stamped::new(false, s.get("track", &stored, "deleted")),
                }
            })
            .collect();
        for (&tracker_id, &deleted) in removed.into_iter().flatten() {
            if tracks.iter().any(|t| t.tracker_id == tracker_id) {
                continue;
            }
            tracks.push(MediaSyncTrack {
                tracker_id,
                link: Stamped::unset(MediaSyncTrackLink::empty()),
                status: Stamped::unset(0),
                score: Stamped::unset(0.0),
                progress: Stamped::unset(0.0),
                dates: Stamped::unset(vec![0, 0]),
                deleted: Stamped::new(true, deleted),
            });
        }
        tracks.sort_by_key(|t| t.tracker_id);
        tracks
    }

    /// Chapters with any state worth syncing: read, bookmarked, started, in history, or changed.
    fn read_chapters(
        &self,
        conn: &Connection,
        device: Option<&SyncPositionDevice>,
    ) -> Result<HashMap<i64, Vec<NovelSyncChapter>>, SyncError> {
        let mut stmt = conn.prepare(
            "SELECT c.novel_id, c.url, c.name, c.number, c.volume, c.date_upload, c.read, c.bookmark, c.locator, \
                c.progress, n.source_id, n.url AS novel_url, h.last_read, h.read_duration_ms \
             FROM novel_chapter c \
             JOIN novel n ON n._id = c.novel_id \
             LEFT JOIN novel_history h ON h.chapter_id = c._id \
             WHERE c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0 OR h._id IS NOT NULL \
                OR EXISTS (SELECT 1 FROM novel_sync_changes s WHERE s.entity = 'chapter' \
                    AND s.key = n.source_id || char(10) || n.url || char(10) || c.url)",
        )?;
        let mut rows = stmt.query([])?;
        let s = &self.stamps;
        let mut result: HashMap<i64, Vec<NovelSyncChapter>> = HashMap::new();
        while let Some(row) = rows.next()? {
            let url: String = row.get("url")?;
            let source: i64 = row.get("source_id")?;
            let novel_url: String = row.get("novel_url")?;
            let key = format!("{source}\n{novel_url}\n{url}");
            let mut chapter = NovelSyncChapter::new(&url);
            chapter.info = Some(NovelSyncChapterInfo {
                name: row.get("name")?,
                number: row.get("number")?,
                volume: volume_name(row.get("volume")?),
                date_upload: row.get("date_upload")?,
            });
            chapter.read = Stamped::new(row.get("read")?, s.get("chapter", &key, "read"));
            chapter.bookmark = Stamped::new(row.get("bookmark")?, s.get("chapter", &key, "bookmark"));
            let locator: Option<String> = row.get("locator")?;
            chapter.locator = Stamped::new(
                NovelLocator {
                    locator: locator.unwrap_or_default(),
                    progress: row.get("progress")?,
                },
                s.get("chapter", &key, "locator"),
            );
            chapter.locator_device =
                stamps::position_device(self.positions.get(&key), chapter.locator.updated_at, device);
            chapter.last_read = row.get::<_, Option<i64>>("last_read")?.unwrap_or(0);
            chapter.read_ms = row.get::<_, Option<i64>>("read_duration_ms")?.unwrap_or(0);
            chapter.history_cleared = s.get("chapter", &key, "historyCleared");
            result.entry(row.get("novel_id")?).or_default().push(chapter);
        }
        for chapters in result.values_mut() {
            chapters.sort_by(|a, b| a.url.cmp(&b.url));
        }
        Ok(result)
    }
}

/// A cover that is a web address; a local file path never syncs.
fn remote_cover(url: Option<String>) -> Option<String> {
    url.filter(|u| {
        let u = u.trim();
        !u.is_empty()
            && !u.starts_with('/')
            && !u.starts_with("file:")
            && !u.starts_with('~')
            && !(u.as_bytes().get(1) == Some(&b':') && u.as_bytes()[0].is_ascii_alphabetic())
    })
}

fn read_tracks(conn: &Connection) -> Result<HashMap<i64, Vec<TrackRow>>, SyncError> {
    let mut stmt = conn.prepare(
        "SELECT novel_id, tracker_id, remote_id, library_id, title, remote_url, total_chapters, private, status, \
            score, last_chapter_read, start_date, finish_date FROM novel_track",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok((
            r.get::<_, i64>(0)?,
            TrackRow {
                tracker_id: r.get(1)?,
                link: MediaSyncTrackLink {
                    remote_id: r.get(2)?,
                    library_id: r.get(3)?,
                    title: r.get(4)?,
                    url: r.get(5)?,
                    total_episodes: r.get(6)?,
                    is_private: r.get(7)?,
                },
                status: r.get(8)?,
                score: r.get(9)?,
                progress: r.get(10)?,
                dates: vec![r.get(11)?, r.get(12)?],
            },
        ))
    })?;
    let mut result: HashMap<i64, Vec<TrackRow>> = HashMap::new();
    for row in rows {
        let (novel, track) = row?;
        result.entry(novel).or_default().push(track);
    }
    Ok(result)
}

struct Applier<'a> {
    db: &'a Connection,
    local: LocalState,
    report: NovelSyncApplyReport,
}

impl Applier<'_> {
    fn apply(&mut self, result: &NovelSyncMergeResult) -> Result<(), SyncError> {
        self.apply_aliases(&result.category_aliases)?;
        for category in &result.snapshot.categories {
            self.apply_category(category)?;
        }
        let local_novels: HashMap<NovelSyncKey, NovelSyncEntry> = self
            .local
            .snapshot
            .novels
            .iter()
            .map(|n| (n.key.clone(), n.clone()))
            .collect();
        for entry in &result.snapshot.novels {
            self.apply_entry(entry, local_novels.get(&entry.key))?;
        }
        Ok(())
    }

    fn stamp(&self, time: Millis, entity: &str, key: &str, field: &str) -> Result<(), SyncError> {
        Ok(stamps::stamp(
            self.db,
            CHANGES,
            &self.local.stamps,
            time,
            entity,
            key,
            field,
        )?)
    }

    // MARK: Categories

    fn apply_aliases(&mut self, aliases: &BTreeMap<String, String>) -> Result<(), SyncError> {
        for (alias, canonical) in aliases {
            let Some(&id) = self.local.category_ids.get(alias) else {
                continue;
            };
            if self.local.category_ids.contains_key(canonical) {
                continue;
            }
            self.db.execute(
                "UPDATE novel_category SET sync_uuid = ? WHERE _id = ?",
                params![canonical, id],
            )?;
            self.db.execute(
                "DELETE FROM novel_sync_changes WHERE entity = 'category' AND key = ?",
                [canonical],
            )?;
            self.db.execute(
                "UPDATE novel_sync_changes SET key = ? WHERE entity = 'category' AND key = ?",
                params![canonical, alias],
            )?;
            self.local.category_ids.insert(canonical.clone(), id);
            self.local.category_ids.remove(alias);
        }
        Ok(())
    }

    fn apply_category(&mut self, category: &SyncCategory) -> Result<(), SyncError> {
        let id = &category.id;
        if category.deleted.value {
            if let Some(row_id) = self.local.category_ids.remove(id) {
                self.db.execute("DELETE FROM novel_category WHERE _id = ?", [row_id])?;
                self.report.categories_changed += 1;
            }
            return self.stamp(category.deleted.updated_at, "category", id, "deleted");
        }
        if let Some(&row_id) = self.local.category_ids.get(id) {
            let row: Option<(String, i64, i64)> = self
                .db
                .query_row(
                    "SELECT name, sort, flags FROM novel_category WHERE _id = ?",
                    [row_id],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?;
            if row.as_ref().is_none_or(|(name, order, flags)| {
                *name != category.name.value || *order != category.order.value || *flags != category.flags.value
            }) {
                self.db.execute(
                    "UPDATE novel_category SET name = ?, sort = ?, flags = ? WHERE _id = ?",
                    params![category.name.value, category.order.value, category.flags.value, row_id],
                )?;
                self.report.categories_changed += 1;
            }
        } else {
            self.db.execute(
                "INSERT INTO novel_category (name, sort, flags, sync_uuid) VALUES (?, ?, ?, ?)",
                params![category.name.value, category.order.value, category.flags.value, id],
            )?;
            self.local.category_ids.insert(id.clone(), self.db.last_insert_rowid());
            self.report.categories_changed += 1;
        }
        self.stamp(category.name.updated_at, "category", id, "name")?;
        self.stamp(category.order.updated_at, "category", id, "order")?;
        self.stamp(category.flags.updated_at, "category", id, "flags")?;
        self.stamp(category.deleted.updated_at, "category", id, "deleted")
    }

    // MARK: Entries

    fn apply_entry(&mut self, entry: &NovelSyncEntry, current: Option<&NovelSyncEntry>) -> Result<(), SyncError> {
        let key = entry.key.stored();
        let Some((novel_id, everything)) = self.local_id(entry)? else {
            return Ok(());
        };
        if !everything {
            return self.apply_chapters(&entry.chapters, novel_id, &key);
        }
        let mut changed = false;
        let library = &entry.library.value;
        if current.map(|c| &c.library.value) != Some(library)
            || current.map(|c| c.chapter_flags.value) != Some(entry.chapter_flags.value)
            || current.map(|c| c.viewer_flags.value) != Some(entry.viewer_flags.value)
        {
            self.db.execute(
                "UPDATE novel SET favorite = ?, date_added = ?, chapter_flags = ?, viewer_flags = ? WHERE _id = ?",
                params![
                    library.favorite,
                    library.date_added,
                    entry.chapter_flags.value,
                    entry.viewer_flags.value,
                    novel_id
                ],
            )?;
            changed = current.is_some();
        }
        self.stamp(entry.library.updated_at, "novel", &key, "favorite")?;
        self.stamp(entry.chapter_flags.updated_at, "novel", &key, "chapterFlags")?;
        self.stamp(entry.viewer_flags.updated_at, "novel", &key, "viewerFlags")?;
        if self.apply_categories(&entry.categories.value, novel_id)? && current.is_some() {
            changed = true;
        }
        self.stamp(entry.categories.updated_at, "novel", &key, "categories")?;
        // External ids this device doesn't know yet are added; ids it has are kept.
        for (provider, value) in entry.external_ids.iter().filter(|(_, v)| !v.is_empty()) {
            self.db.execute(
                "INSERT OR IGNORE INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)",
                params![novel_id, provider, value],
            )?;
        }
        if changed {
            self.report.novels_changed += 1;
        }
        for track in &entry.tracks {
            let local = current.and_then(|c| c.tracks.iter().find(|t| t.tracker_id == track.tracker_id));
            self.apply_track(track, novel_id, &key, local)?;
        }
        self.apply_chapters(&entry.chapters, novel_id, &key)
    }

    /// The novel's row here, and whether to take everything about it or only reading state. A novel missing here
    /// is created (a stub, not initialized) only if another device has it in its library. A local book comes
    /// without its file: its hash (the url) is kept so importing the same file again finds it.
    fn local_id(&mut self, entry: &NovelSyncEntry) -> Result<Option<(i64, bool)>, SyncError> {
        if let Some(&id) = self.local.novel_ids.get(&entry.key) {
            return Ok(Some((id, true)));
        }
        let existing: Option<i64> = self
            .db
            .query_row(
                "SELECT _id FROM novel WHERE source_id = ? AND url = ?",
                params![entry.key.source, entry.key.url],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(id) = existing {
            return Ok(Some((id, entry.library.value.favorite)));
        }
        if !entry.library.value.favorite {
            return Ok(None);
        }
        let kind = if (0..=2).contains(&entry.kind) { entry.kind } else { 0 };
        let title = if entry.title.is_empty() {
            &entry.key.url
        } else {
            &entry.title
        };
        let sha = (kind == 2).then(|| entry.key.url.strip_prefix("sha256:")).flatten();
        self.db.execute(
            "INSERT INTO novel (source_id, url, title, author, cover_url, kind, favorite, date_added, chapter_flags, \
             viewer_flags, file_sha256) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)",
            params![
                entry.key.source,
                entry.key.url,
                title,
                entry.author,
                entry.thumbnail_url,
                kind,
                entry.library.value.date_added,
                entry.chapter_flags.value,
                entry.viewer_flags.value,
                sha
            ],
        )?;
        self.report.novels_added += 1;
        Ok(Some((self.db.last_insert_rowid(), true)))
    }

    fn apply_categories(&self, ids: &[String], novel_id: i64) -> Result<bool, SyncError> {
        let wanted: BTreeSet<i64> = ids
            .iter()
            .filter_map(|id| self.local.category_ids.get(id).copied())
            .collect();
        let current: BTreeSet<i64> = self
            .db
            .prepare("SELECT category_id FROM novel_categories WHERE novel_id = ?")?
            .query_map([novel_id], |r| r.get(0))?
            .collect::<yorin_db::rusqlite::Result<_>>()?;
        if wanted == current {
            return Ok(false);
        }
        self.db
            .execute("DELETE FROM novel_categories WHERE novel_id = ?", [novel_id])?;
        for category in wanted {
            self.db.execute(
                "INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)",
                params![novel_id, category],
            )?;
        }
        Ok(true)
    }

    // MARK: Tracking

    fn apply_track(
        &mut self,
        track: &MediaSyncTrack,
        novel_id: i64,
        key: &str,
        entry: Option<&MediaSyncTrack>,
    ) -> Result<(), SyncError> {
        let track_key = format!("{key}\n{}", track.tracker_id);
        if track.deleted.value {
            let removed = self.db.execute(
                "DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?",
                params![novel_id, track.tracker_id],
            )?;
            if removed > 0 {
                self.report.tracks_changed += 1;
            }
        } else if entry.is_none_or(|e| {
            e.deleted.value
                || e.link.value != track.link.value
                || e.status.value != track.status.value
                || e.score.value != track.score.value
                || e.progress.value != track.progress.value
                || e.dates.value != track.dates.value
        }) {
            let link = &track.link.value;
            let dates = &track.dates.value;
            // One record per tracker: the table's UNIQUE ... ON CONFLICT REPLACE replaces an existing one.
            self.db.execute(
                "INSERT INTO novel_track (novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, \
                 total_chapters, status, score, remote_url, start_date, finish_date, private) \
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                params![
                    novel_id,
                    track.tracker_id,
                    link.remote_id,
                    link.library_id,
                    link.title,
                    track.progress.value,
                    link.total_episodes,
                    track.status.value,
                    track.score.value,
                    link.url,
                    dates.first().copied().unwrap_or(0),
                    dates.get(1).copied().unwrap_or(0),
                    link.is_private
                ],
            )?;
            self.report.tracks_changed += 1;
        }
        self.stamp(track.link.updated_at, "track", &track_key, "link")?;
        self.stamp(track.status.updated_at, "track", &track_key, "status")?;
        self.stamp(track.score.updated_at, "track", &track_key, "score")?;
        self.stamp(track.progress.updated_at, "track", &track_key, "progress")?;
        self.stamp(track.dates.updated_at, "track", &track_key, "dates")?;
        self.stamp(track.deleted.updated_at, "track", &track_key, "deleted")
    }

    // MARK: Chapters

    /// A chapter not here yet is created from its synced details (`date_fetch` = 0: never new in Updates), at
    /// the end of the list until the source's next refresh orders it.
    fn apply_chapters(&mut self, chapters: &[NovelSyncChapter], novel_id: i64, key: &str) -> Result<(), SyncError> {
        if chapters.is_empty() {
            return Ok(());
        }
        self.create_missing_chapters(chapters, novel_id)?;
        struct ChapterRow {
            id: i64,
            read: bool,
            bookmark: bool,
            locator: Option<String>,
            progress: f64,
            history_id: Option<i64>,
            last_read: i64,
            read_ms: i64,
        }
        let mut by_url: HashMap<String, ChapterRow> = HashMap::new();
        {
            let mut stmt = self.db.prepare(
                "SELECT c._id, c.url, c.read, c.bookmark, c.locator, c.progress, h._id AS history_id, \
                    h.last_read, h.read_duration_ms \
                 FROM novel_chapter c LEFT JOIN novel_history h ON h.chapter_id = c._id WHERE c.novel_id = ?",
            )?;
            let rows = stmt.query_map([novel_id], |r| {
                Ok((
                    r.get::<_, String>(1)?,
                    ChapterRow {
                        id: r.get(0)?,
                        read: r.get(2)?,
                        bookmark: r.get(3)?,
                        locator: r.get(4)?,
                        progress: r.get(5)?,
                        history_id: r.get(6)?,
                        last_read: r.get::<_, Option<i64>>(7)?.unwrap_or(0),
                        read_ms: r.get::<_, Option<i64>>(8)?.unwrap_or(0),
                    },
                ))
            })?;
            for row in rows {
                let (url, row) = row?;
                by_url.entry(url).or_insert(row);
            }
        }
        for chapter in chapters {
            let Some(row) = by_url.get(&chapter.url) else { continue };
            let chapter_key = format!("{key}\n{}", chapter.url);
            let wanted = &chapter.locator.value;
            let wanted_locator = (!wanted.locator.is_empty()).then_some(wanted.locator.as_str());
            let state_differs = row.read != chapter.read.value
                || row.bookmark != chapter.bookmark.value
                || row.locator.as_deref() != wanted_locator
                || row.progress != wanted.progress;
            let mut changed = false;
            if state_differs {
                // The locator's time is the chapter's `last_read`: it decides which locator wins in a backup.
                let locator_changed = row.locator.as_deref() != wanted_locator || row.progress != wanted.progress;
                let last_read = if locator_changed { chapter.locator.updated_at } else { 0 };
                self.db.execute(
                    "UPDATE novel_chapter SET read = ?, bookmark = ?, locator = ?, progress = ?, \
                     last_read = MAX(last_read, ?) WHERE _id = ?",
                    params![
                        chapter.read.value,
                        chapter.bookmark.value,
                        wanted_locator,
                        wanted.progress,
                        last_read,
                        row.id
                    ],
                )?;
                changed = true;
            }
            if self.apply_history(chapter, row.history_id, row.last_read, row.read_ms, row.id)? {
                changed = true;
            }
            if changed {
                self.report.chapters_changed += 1;
            }
            // Another device's newer locator: remember which device, so this one can say so.
            if chapter.locator.updated_at > self.local.stamps.get("chapter", &chapter_key, "locator") {
                stamps::record_position(
                    self.db,
                    POSITIONS,
                    chapter.locator_device.as_ref(),
                    &chapter_key,
                    chapter.locator.updated_at,
                )?;
            }
            self.stamp(chapter.read.updated_at, "chapter", &chapter_key, "read")?;
            self.stamp(chapter.bookmark.updated_at, "chapter", &chapter_key, "bookmark")?;
            self.stamp(chapter.locator.updated_at, "chapter", &chapter_key, "locator")?;
            self.stamp(chapter.history_cleared, "chapter", &chapter_key, "historyCleared")?;
        }
        Ok(())
    }

    fn create_missing_chapters(&self, chapters: &[NovelSyncChapter], novel_id: i64) -> Result<(), SyncError> {
        let existing: BTreeSet<String> = self
            .db
            .prepare("SELECT url FROM novel_chapter WHERE novel_id = ?")?
            .query_map([novel_id], |r| r.get(0))?
            .collect::<yorin_db::rusqlite::Result<_>>()?;
        for chapter in chapters.iter().filter(|c| !existing.contains(&c.url)) {
            let Some(info) = &chapter.info else { continue };
            self.db.execute(
                "INSERT INTO novel_chapter (novel_id, url, name, number, volume, source_order, date_upload) \
                 VALUES (?1, ?2, ?3, ?4, ?5, \
                    (SELECT COALESCE(MAX(source_order) + 1, 0) FROM novel_chapter WHERE novel_id = ?1), ?6)",
                params![
                    novel_id,
                    chapter.url,
                    info.name,
                    info.number,
                    volume_number(&info.volume),
                    info.date_upload
                ],
            )?;
        }
        Ok(())
    }

    fn apply_history(
        &self,
        chapter: &NovelSyncChapter,
        history_id: Option<i64>,
        last_read: i64,
        read_ms: i64,
        chapter_id: i64,
    ) -> Result<bool, SyncError> {
        if !chapter.has_history() {
            if history_id.is_none() {
                return Ok(false);
            }
            self.db
                .execute("DELETE FROM novel_history WHERE chapter_id = ?", [chapter_id])?;
            return Ok(true);
        }
        if history_id.is_some() && last_read == chapter.last_read && read_ms == chapter.read_ms {
            return Ok(false);
        }
        self.db.execute(
            "INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?) \
             ON CONFLICT(chapter_id) DO UPDATE SET last_read = excluded.last_read, \
             read_duration_ms = excluded.read_duration_ms",
            params![chapter_id, chapter.last_read, chapter.read_ms],
        )?;
        Ok(true)
    }
}
