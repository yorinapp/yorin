//! Pinned library titles and media category sections (`contracts/fixtures/library/README.md`): the columns
//! `mangas.pinned_at`, `media.pinned_at`, `novel.pinned_at` (ms, 0 = not pinned) and `media_category.section`
//! (`anime`, `movies`, NULL = shared), from the iOS migration `v113-library-pins`. The pure rules mirror iOS
//! `LibraryPins` / `MediaCategorySection` and Android `LibraryPins`; the library screens sort with
//! `src/lib/library/pins.ts` (`pinnedFirst`), which runs the same cases.

use std::collections::HashMap;

use rusqlite::{params, Connection, OptionalExtension};

use crate::Result;

/// Which library table a pin lives in.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PinKind {
    Manga,
    Media,
    Novel,
}

impl PinKind {
    pub const ALL: [PinKind; 3] = [PinKind::Manga, PinKind::Media, PinKind::Novel];

    pub fn table(self) -> &'static str {
        match self {
            PinKind::Manga => "mangas",
            PinKind::Media => "media",
            PinKind::Novel => "novel",
        }
    }
}

// ── rules ─────────────────────────────────────────────────────────────────────────────────────

/// A stored or received pin time: negatives count as not pinned (0).
pub fn pinned_at(raw: i64) -> i64 {
    raw.max(0)
}

/// An item with its place in the active order and its pin time.
type Ranked<T> = (usize, i64, T);

/// `items` in the order the active sort and filters produced, with pinned titles first: most recently pinned first,
/// equal pin times in their active order; unpinned titles keep their order.
pub fn pinned_first<T>(items: Vec<T>, pin: impl Fn(&T) -> i64) -> Vec<T> {
    let (mut pinned, rest): (Vec<Ranked<T>>, Vec<Ranked<T>>) = items
        .into_iter()
        .enumerate()
        .map(|(i, item)| {
            let at = pinned_at(pin(&item));
            (i, at, item)
        })
        .partition(|(_, at, _)| *at > 0);
    pinned.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    pinned.into_iter().chain(rest).map(|(_, _, item)| item).collect()
}

/// A media category's section: exactly `anime` or `movies`; anything else is shared (`None`).
pub fn section(raw: Option<&str>) -> Option<&'static str> {
    match raw {
        Some("anime") => Some("anime"),
        Some("movies") => Some("movies"),
        _ => None,
    }
}

/// Whether a category with this stored section shows in `library` (`anime` or `movies`).
pub fn shows_in(raw: Option<&str>, library: &str) -> bool {
    section(raw).is_none_or(|s| s == library)
}

/// A restore's pin: the later of the device's (`None` for a title the restore creates) and the backup's.
pub fn restored_pinned_at(local: Option<i64>, backup: i64) -> i64 {
    pinned_at(local.unwrap_or(0)).max(pinned_at(backup))
}

/// A restore's section: a new or shared category takes the backup's; one with a section keeps it.
pub fn restored_section(local: Option<&str>, is_new: bool, backup: Option<&str>) -> Option<&'static str> {
    match section(local) {
        Some(own) if !is_new => Some(own),
        _ => section(backup),
    }
}

// ── database ──────────────────────────────────────────────────────────────────────────────────

/// Pin times of the pinned library titles of one kind, by row id (unpinned titles are absent).
pub fn pins(conn: &Connection, kind: PinKind) -> Result<HashMap<i64, i64>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT _id, pinned_at FROM {} WHERE favorite = 1 AND pinned_at > 0",
        kind.table()
    ))?;
    let rows = stmt
        .query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)))?
        .collect::<rusqlite::Result<HashMap<_, _>>>()?;
    Ok(rows)
}

/// One title's pin (0 when not pinned or missing).
pub fn pin_of(conn: &Connection, kind: PinKind, id: i64) -> Result<i64> {
    let at: Option<i64> = conn
        .query_row(
            &format!("SELECT pinned_at FROM {} WHERE _id = ?", kind.table()),
            [id],
            |r| r.get(0),
        )
        .optional()?;
    Ok(pinned_at(at.unwrap_or(0)))
}

/// Writes a pin time as is (negatives as 0); unchanged values write nothing, so no change is stamped.
pub fn set_pin(conn: &Connection, kind: PinKind, id: i64, at: i64) -> Result<()> {
    conn.execute(
        &format!(
            "UPDATE {} SET pinned_at = ?1 WHERE _id = ?2 AND pinned_at IS NOT ?1",
            kind.table()
        ),
        params![pinned_at(at), id],
    )?;
    Ok(())
}

/// Pins (at `at`, ms on the sync clock) or unpins library titles. Titles not in the library are never pinned.
pub fn set_pinned(conn: &Connection, kind: PinKind, ids: &[i64], pinned: bool, at: i64) -> Result<()> {
    for &id in ids {
        let favorite: bool = conn
            .query_row(
                &format!("SELECT favorite FROM {} WHERE _id = ?", kind.table()),
                [id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(false);
        set_pin(conn, kind, id, if pinned && favorite { at.max(1) } else { 0 })?;
    }
    Ok(())
}

/// A restore's pin for a favorite: the later of the device's and the backup's.
pub fn restore_pin(conn: &Connection, kind: PinKind, id: i64, is_new: bool, backup: i64) -> Result<()> {
    let local = pin_of(conn, kind, id)?;
    let pin = restored_pinned_at(if is_new { None } else { Some(local) }, backup);
    if pin != local {
        set_pin(conn, kind, id, pin)?;
    }
    Ok(())
}

/// A media category's stored section.
pub fn category_section(conn: &Connection, id: i64) -> Result<Option<&'static str>> {
    let raw: Option<Option<String>> = conn
        .query_row("SELECT section FROM media_category WHERE _id = ?", [id], |r| r.get(0))
        .optional()?;
    Ok(section(raw.flatten().as_deref()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn db() -> Connection {
        crate::open_in_memory().unwrap()
    }

    #[test]
    fn unpinned_when_leaving_the_library() {
        let conn = db();
        conn.execute(
            "INSERT INTO mangas(source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags) \
             VALUES (1, '/m/1', 'A', 0, 1, 1, 0, 0, 0)",
            [],
        )
        .unwrap();
        let id = conn.last_insert_rowid();
        set_pinned(&conn, PinKind::Manga, &[id], true, 50).unwrap();
        assert_eq!(pins(&conn, PinKind::Manga).unwrap(), HashMap::from([(id, 50)]));
        conn.execute("UPDATE mangas SET favorite = 0 WHERE _id = ?", [id])
            .unwrap();
        assert_eq!(pin_of(&conn, PinKind::Manga, id).unwrap(), 0);
        set_pinned(&conn, PinKind::Manga, &[id], true, 60).unwrap();
        assert_eq!(pin_of(&conn, PinKind::Manga, id).unwrap(), 0);
    }

    #[test]
    fn a_pin_is_a_sync_change() {
        let conn = db();
        conn.execute("UPDATE sync_flags SET clock = 777", []).unwrap();
        conn.execute(
            "INSERT INTO media(source_id, url, title, favorite) VALUES (7, '/a', 'A', 1)",
            [],
        )
        .unwrap();
        let id = conn.last_insert_rowid();
        set_pinned(&conn, PinKind::Media, &[id], true, 5).unwrap();
        let stamp: i64 = conn
            .query_row(
                "SELECT updated_at FROM media_sync_changes WHERE entity = 'media' AND field = 'pinned'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(stamp, 777);
    }

    /// v913 moves the old local sections into the column and drops the side table.
    #[test]
    fn side_table_sections_move_into_the_column() {
        let mut conn = Connection::open_in_memory().unwrap();
        conn.pragma_update(None, "foreign_keys", true).unwrap();
        conn.execute_batch("CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)")
            .unwrap();
        let cut = crate::MIGRATIONS
            .iter()
            .position(|m| m.id == "v913-desktop-media-category-section-column")
            .unwrap();
        for m in &crate::MIGRATIONS[..cut] {
            conn.execute_batch(m.sql).unwrap();
            conn.execute("INSERT INTO grdb_migrations VALUES (?1)", [m.id]).unwrap();
        }
        conn.execute_batch(
            "INSERT INTO media_category(_id, name, sort) VALUES (1, 'Seasonal', 0), (2, 'Noir', 1), (3, 'Both', 2), \
             (4, 'Synced', 3); \
             UPDATE media_category SET section = 'anime' WHERE _id = 4; \
             INSERT INTO desktop_media_category_section(category_id, section) VALUES (1, 'anime'), (2, 'movies'), \
             (4, 'movies');",
        )
        .unwrap();
        let ran = crate::migrate(&mut conn).unwrap();
        assert!(ran.contains(&"v913-desktop-media-category-section-column"));
        let sections: Vec<Option<String>> = conn
            .prepare("SELECT section FROM media_category ORDER BY _id")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<rusqlite::Result<_>>()
            .unwrap();
        assert_eq!(
            sections,
            [Some("anime".into()), Some("movies".into()), None, Some("anime".into())]
        );
        let side: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE name = 'desktop_media_category_section'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(side, 0);
    }
}
