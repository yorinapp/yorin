//! Novel annotations: bookmarks with a location, highlights and notes (`docs/NOVELS_PLAN.md`, "Annotations"), the
//! iOS `v112-novel-annotations` table `novel_annotation` and the twin of iOS `MangaData/Novels/NovelAnnotations.swift`.
//! One row per (novel, chapter url, locator, kind). Backed up in `BackupNovel.19`; not in account sync yet.
//!
//! The restore merge rule lives here too, so the backup crate and the fixtures
//! (`contracts/fixtures/novels/annotations`) share one implementation.

use rusqlite::{params, Connection, OptionalExtension, Row};
use serde::{Deserialize, Serialize};
use specta::Type;

use crate::Result;

/// Highest colour index; the palette is the reader's.
pub const MAX_COLOR: i64 = 3;
/// `text` holds at most this many Unicode code points.
pub const MAX_TEXT_LEN: usize = 1000;

/// `novel_annotation.kind`: 0 bookmark, 1 highlight.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Type)]
#[serde(rename_all = "lowercase")]
pub enum AnnotationKind {
    Bookmark,
    Highlight,
}

impl AnnotationKind {
    /// `None` for a value this build does not know (skipped on restore).
    pub fn from_db(v: i64) -> Option<Self> {
        match v {
            0 => Some(AnnotationKind::Bookmark),
            1 => Some(AnnotationKind::Highlight),
            _ => None,
        }
    }

    pub fn to_db(self) -> i64 {
        match self {
            AnnotationKind::Bookmark => 0,
            AnnotationKind::Highlight => 1,
        }
    }
}

/// A row of `novel_annotation`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnnotationRow {
    pub id: i64,
    pub novel_id: i64,
    pub chapter_url: String,
    /// Opaque locator JSON from the shared reader.
    pub locator: String,
    pub kind: AnnotationKind,
    /// 0..=3.
    pub color: i64,
    /// The quoted text, at most 1000 code points.
    pub text: String,
    pub note: String,
    pub created_at: i64,
    pub updated_at: i64,
}

/// What a reader saves: `id` set updates that row; without it the row upserts on (novel, chapter, locator, kind).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnnotationInput {
    pub id: Option<i64>,
    pub novel_id: i64,
    pub chapter_url: String,
    pub locator: String,
    pub kind: AnnotationKind,
    pub color: i64,
    pub text: String,
    pub note: String,
}

/// An annotation as a backup carries it (`BackupNovelAnnotation`), with the raw kind so unknown ones can be skipped.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct BackupAnnotation {
    pub chapter_url: String,
    pub locator: String,
    pub kind: i64,
    pub color: i64,
    pub text: String,
    pub note: String,
    pub created_at: i64,
    pub updated_at: i64,
}

const COLS: &str = "_id, novel_id, chapter_url, locator, kind, color, text, note, created_at, updated_at";

fn row(r: &Row<'_>) -> rusqlite::Result<AnnotationRow> {
    Ok(AnnotationRow {
        id: r.get(0)?,
        novel_id: r.get(1)?,
        chapter_url: r.get(2)?,
        locator: r.get(3)?,
        kind: AnnotationKind::from_db(r.get(4)?).unwrap_or(AnnotationKind::Bookmark),
        color: r.get(5)?,
        text: r.get(6)?,
        note: r.get(7)?,
        created_at: r.get(8)?,
        updated_at: r.get(9)?,
    })
}

/// The text cut to `MAX_TEXT_LEN` code points (the same count on every platform).
pub fn clamp_text(text: &str) -> String {
    match text.char_indices().nth(MAX_TEXT_LEN) {
        Some((end, _)) => text[..end].to_string(),
        None => text.to_string(),
    }
}

/// A novel's annotations, oldest first; `chapter_url` narrows them to one chapter.
pub fn list(conn: &Connection, novel_id: i64, chapter_url: Option<&str>) -> Result<Vec<AnnotationRow>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT {COLS} FROM novel_annotation WHERE novel_id = ?1 AND (?2 IS NULL OR chapter_url = ?2) \
         ORDER BY created_at, _id"
    ))?;
    let rows = stmt
        .query_map(params![novel_id, chapter_url], row)?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

pub fn get(conn: &Connection, id: i64) -> Result<Option<AnnotationRow>> {
    Ok(conn
        .query_row(&format!("SELECT {COLS} FROM novel_annotation WHERE _id = ?"), [id], row)
        .optional()?)
}

fn by_key(
    conn: &Connection,
    novel_id: i64,
    chapter_url: &str,
    locator: &str,
    kind: AnnotationKind,
) -> rusqlite::Result<Option<AnnotationRow>> {
    conn.query_row(
        &format!(
            "SELECT {COLS} FROM novel_annotation \
                 WHERE novel_id = ? AND chapter_url = ? AND locator = ? AND kind = ?"
        ),
        params![novel_id, chapter_url, locator, kind.to_db()],
        row,
    )
    .optional()
}

/// Adds or updates an annotation and returns the stored row. Stamps `updated_at` (and `created_at` when new), clamps
/// the colour to 0..=3 and cuts the text to 1000 code points.
pub fn save(conn: &Connection, input: &AnnotationInput, now: i64) -> Result<AnnotationRow> {
    let color = input.color.clamp(0, MAX_COLOR);
    let text = clamp_text(&input.text);
    let existing = match input.id {
        Some(id) => get(conn, id)?,
        None => by_key(conn, input.novel_id, &input.chapter_url, &input.locator, input.kind)?,
    };
    let id = match existing {
        Some(stored) => {
            conn.execute(
                "UPDATE novel_annotation SET chapter_url = ?, locator = ?, kind = ?, color = ?, text = ?, note = ?, \
                 updated_at = ? WHERE _id = ?",
                params![
                    input.chapter_url,
                    input.locator,
                    input.kind.to_db(),
                    color,
                    text,
                    input.note,
                    now,
                    stored.id
                ],
            )?;
            stored.id
        }
        None => {
            conn.execute(
                "INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, \
                 updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                params![
                    input.novel_id,
                    input.chapter_url,
                    input.locator,
                    input.kind.to_db(),
                    color,
                    text,
                    input.note,
                    now,
                    now
                ],
            )?;
            conn.last_insert_rowid()
        }
    };
    Ok(get(conn, id)?.expect("the annotation just saved"))
}

pub fn delete(conn: &Connection, id: i64) -> Result<()> {
    conn.execute("DELETE FROM novel_annotation WHERE _id = ?", [id])?;
    Ok(())
}

/// A novel's annotations as a backup writes them, in insert order. Plain SQL errors, as the backup crate uses.
pub fn for_backup(conn: &Connection, novel_id: i64) -> rusqlite::Result<Vec<BackupAnnotation>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT {COLS} FROM novel_annotation WHERE novel_id = ? ORDER BY _id"
    ))?;
    let rows = stmt.query_map([novel_id], row)?.collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows
        .into_iter()
        .map(|a| BackupAnnotation {
            chapter_url: a.chapter_url,
            locator: a.locator,
            kind: a.kind.to_db(),
            color: a.color,
            text: a.text,
            note: a.note,
            created_at: a.created_at,
            updated_at: a.updated_at,
        })
        .collect())
}

fn earliest(a: i64, b: i64) -> i64 {
    match (a, b) {
        (0, b) => b,
        (a, 0) => a,
        (a, b) => a.min(b),
    }
}

/// Restore rule (shared with iOS and Android, `contracts/fixtures/novels/annotations`): entries with an unknown kind
/// or colour, an empty chapter url or locator are skipped; the rest merge by (chapter url, locator, kind), and the
/// side with the later `updated_at` wins colour, text, note and `updated_at` (a tie keeps the local row);
/// `created_at` keeps the earlier non-zero value. Returns how many rows were added.
pub fn restore(conn: &Connection, novel_id: i64, backups: &[BackupAnnotation]) -> rusqlite::Result<usize> {
    let mut added = 0;
    for b in backups {
        let Some(kind) = AnnotationKind::from_db(b.kind) else {
            continue;
        };
        if !(0..=MAX_COLOR).contains(&b.color) || b.chapter_url.is_empty() || b.locator.is_empty() {
            continue;
        }
        let text = clamp_text(&b.text);
        match by_key(conn, novel_id, &b.chapter_url, &b.locator, kind)? {
            Some(stored) => {
                let created = earliest(stored.created_at, b.created_at);
                if b.updated_at > stored.updated_at {
                    conn.execute(
                        "UPDATE novel_annotation SET color = ?, text = ?, note = ?, updated_at = ?, created_at = ? \
                         WHERE _id = ?",
                        params![b.color, text, b.note, b.updated_at, created, stored.id],
                    )?;
                } else {
                    conn.execute(
                        "UPDATE novel_annotation SET created_at = ? WHERE _id = ?",
                        params![created, stored.id],
                    )?;
                }
            }
            None => {
                conn.execute(
                    "INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, \
                     created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    params![
                        novel_id,
                        b.chapter_url,
                        b.locator,
                        kind.to_db(),
                        b.color,
                        text,
                        b.note,
                        b.created_at,
                        b.updated_at
                    ],
                )?;
                added += 1;
            }
        }
    }
    Ok(added)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn input(novel_id: i64, kind: AnnotationKind) -> AnnotationInput {
        AnnotationInput {
            id: None,
            novel_id,
            chapter_url: "/c/1".into(),
            locator: "{\"v\":1,\"b\":2,\"o\":0}".into(),
            kind,
            color: 1,
            text: "quiet".into(),
            note: String::new(),
        }
    }

    #[test]
    fn save_upserts_by_key_clamps_and_deletes() {
        let conn = crate::open_in_memory().unwrap();
        conn.execute("INSERT INTO novel (source_id, url, title) VALUES (1, '/n', 'N')", [])
            .unwrap();
        let novel = conn.last_insert_rowid();
        let first = save(&conn, &input(novel, AnnotationKind::Highlight), 100).unwrap();
        assert_eq!((first.created_at, first.updated_at, first.color), (100, 100, 1));

        let mut again = input(novel, AnnotationKind::Highlight);
        again.color = 9;
        again.note = "a note".into();
        again.text = "夜".repeat(MAX_TEXT_LEN + 5);
        let second = save(&conn, &again, 200).unwrap();
        assert_eq!(second.id, first.id);
        assert_eq!(
            (second.created_at, second.updated_at, second.color),
            (100, 200, MAX_COLOR)
        );
        assert_eq!(second.text.chars().count(), MAX_TEXT_LEN);

        let bookmark = save(&conn, &input(novel, AnnotationKind::Bookmark), 300).unwrap();
        assert_ne!(bookmark.id, first.id);
        let mut moved = input(novel, AnnotationKind::Bookmark);
        moved.id = Some(bookmark.id);
        moved.chapter_url = "/c/2".into();
        assert_eq!(save(&conn, &moved, 400).unwrap().chapter_url, "/c/2");

        assert_eq!(list(&conn, novel, None).unwrap().len(), 2);
        assert_eq!(list(&conn, novel, Some("/c/1")).unwrap(), vec![second.clone()]);
        delete(&conn, second.id).unwrap();
        assert_eq!(list(&conn, novel, Some("/c/1")).unwrap(), vec![]);
        conn.execute("DELETE FROM novel WHERE _id = ?", [novel]).unwrap();
        assert!(list(&conn, novel, None).unwrap().is_empty());
    }
}
