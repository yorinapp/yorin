//! The failures of the last library update (manga with its novels, anime, movies & TV): what the "Update errors"
//! screen lists, kept across restarts (`desktop_update_error`, `desktop_update_run`). A scope's list is cleared when
//! its next update starts; a retry that works removes the row, one that fails replaces it.

use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use specta::Type;

use crate::Result;

/// Why a title could not be updated, as the screen groups them.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum Reason {
    /// The source took too long or refused (a Cloudflare check, a block page).
    NoResponse,
    /// The request never got through.
    Network,
    /// The source answered, but not with this title (it was removed or moved): migrate it.
    NotFound,
    /// The source the title came from is not installed any more.
    SourceMissing,
    /// Anything else; the message says what.
    Other,
}

impl Reason {
    pub fn as_str(self) -> &'static str {
        match self {
            Reason::NoResponse => "noResponse",
            Reason::Network => "network",
            Reason::NotFound => "notFound",
            Reason::SourceMissing => "sourceMissing",
            Reason::Other => "other",
        }
    }

    pub fn parse(raw: &str) -> Reason {
        match raw {
            "noResponse" => Reason::NoResponse,
            "network" => Reason::Network,
            "notFound" => Reason::NotFound,
            "sourceMissing" => Reason::SourceMissing,
            _ => Reason::Other,
        }
    }
}

/// How an error reached the screen: its class (`timeout`, `network`, `challenge`, `notFound`, `source`, ...) and
/// message, so the sorting is the same for every library.
pub fn classify(class: &str, message: &str) -> Reason {
    let text = message.to_lowercase();
    match class {
        "timeout" | "challenge" | "blocked" => Reason::NoResponse,
        "network" => Reason::Network,
        _ if text.contains("not installed") || text.contains("isn't installed") => Reason::SourceMissing,
        "notFound" => Reason::NotFound,
        _ if text.contains("404") || text.contains("not found") || text.contains("no longer exists") => {
            Reason::NotFound
        }
        _ => Reason::Other,
    }
}

/// Which library a failed title lives in.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum UpdateLibrary {
    Manga,
    Media,
    Novel,
}

impl UpdateLibrary {
    pub fn as_str(self) -> &'static str {
        match self {
            UpdateLibrary::Manga => "manga",
            UpdateLibrary::Media => "media",
            UpdateLibrary::Novel => "novel",
        }
    }

    pub fn parse(raw: &str) -> UpdateLibrary {
        match raw {
            "media" => UpdateLibrary::Media,
            "novel" => UpdateLibrary::Novel,
            _ => UpdateLibrary::Manga,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct UpdateError {
    pub library: UpdateLibrary,
    pub id: u32,
    pub title: String,
    pub cover_url: Option<String>,
    pub source_name: String,
    pub reason: Reason,
    /// The error's own text, for "Other" and for the details.
    pub message: String,
    /// When it failed (ms).
    pub at: f64,
}

/// A scope's last update starts: its earlier failures are gone.
pub fn begin(conn: &Connection, scope: &str) -> Result<()> {
    conn.execute("DELETE FROM desktop_update_error WHERE scope = ?", [scope])?;
    conn.execute("DELETE FROM desktop_update_run WHERE scope = ?", [scope])?;
    Ok(())
}

/// A scope's update finished at `at` (ms).
pub fn finish(conn: &Connection, scope: &str, at: i64) -> Result<()> {
    conn.execute(
        "INSERT INTO desktop_update_run(scope, finished_at) VALUES (?1, ?2) \
         ON CONFLICT(scope) DO UPDATE SET finished_at = excluded.finished_at",
        params![scope, at],
    )?;
    Ok(())
}

pub fn finished_at(conn: &Connection, scope: &str) -> Result<Option<i64>> {
    Ok(conn
        .query_row(
            "SELECT finished_at FROM desktop_update_run WHERE scope = ?",
            [scope],
            |r| r.get(0),
        )
        .optional()?)
}

/// Records (or replaces) one title's failure.
pub fn record(conn: &Connection, scope: &str, e: &UpdateError) -> Result<()> {
    conn.execute(
        "INSERT INTO desktop_update_error(scope, library, item_id, title, cover_url, source_name, reason, message, at) \
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9) \
         ON CONFLICT(scope, library, item_id) DO UPDATE SET title = excluded.title, cover_url = excluded.cover_url, \
         source_name = excluded.source_name, reason = excluded.reason, message = excluded.message, at = excluded.at",
        params![
            scope,
            e.library.as_str(),
            e.id,
            e.title,
            e.cover_url,
            e.source_name,
            e.reason.as_str(),
            e.message,
            e.at as i64
        ],
    )?;
    Ok(())
}

/// A title updated after all: its failure is gone.
pub fn clear(conn: &Connection, scope: &str, library: UpdateLibrary, id: u32) -> Result<()> {
    conn.execute(
        "DELETE FROM desktop_update_error WHERE scope = ?1 AND library = ?2 AND item_id = ?3",
        params![scope, library.as_str(), id],
    )?;
    Ok(())
}

/// A scope's failures, in the order they happened.
pub fn list(conn: &Connection, scope: &str) -> Result<Vec<UpdateError>> {
    let mut stmt = conn.prepare(
        "SELECT library, item_id, title, cover_url, source_name, reason, message, at FROM desktop_update_error \
         WHERE scope = ? ORDER BY at, library, item_id",
    )?;
    let rows = stmt
        .query_map([scope], |r| {
            Ok(UpdateError {
                library: UpdateLibrary::parse(&r.get::<_, String>(0)?),
                id: r.get(1)?,
                title: r.get(2)?,
                cover_url: r.get(3)?,
                source_name: r.get(4)?,
                reason: Reason::parse(&r.get::<_, String>(5)?),
                message: r.get(6)?,
                at: r.get::<_, i64>(7)? as f64,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn err(library: UpdateLibrary, id: u32, title: &str, reason: Reason, at: f64) -> UpdateError {
        UpdateError {
            library,
            id,
            title: title.into(),
            cover_url: None,
            source_name: "Example source".into(),
            reason,
            message: "boom".into(),
            at,
        }
    }

    #[test]
    fn classifies_by_class_then_message() {
        assert_eq!(classify("timeout", "timed out"), Reason::NoResponse);
        assert_eq!(classify("challenge", "Cloudflare"), Reason::NoResponse);
        assert_eq!(classify("network", "dns error"), Reason::Network);
        assert_eq!(
            classify("notFound", "This title's source is not installed"),
            Reason::SourceMissing
        );
        assert_eq!(classify("notFound", "manga 7"), Reason::NotFound);
        assert_eq!(classify("source", "HTTP 404 for /series/x"), Reason::NotFound);
        assert_eq!(classify("source", "unexpected token"), Reason::Other);
    }

    #[test]
    fn a_run_keeps_its_failures_until_the_next_one_starts() {
        let conn = crate::open_in_memory().unwrap();
        record(
            &conn,
            "manga",
            &err(UpdateLibrary::Manga, 1, "A", Reason::Network, 10.0),
        )
        .unwrap();
        record(
            &conn,
            "manga",
            &err(UpdateLibrary::Novel, 1, "B", Reason::NotFound, 20.0),
        )
        .unwrap();
        record(&conn, "anime", &err(UpdateLibrary::Media, 1, "C", Reason::Other, 30.0)).unwrap();
        finish(&conn, "manga", 99).unwrap();

        let list_manga = list(&conn, "manga").unwrap();
        assert_eq!(
            list_manga.iter().map(|e| e.title.as_str()).collect::<Vec<_>>(),
            ["A", "B"]
        );
        assert_eq!(finished_at(&conn, "manga").unwrap(), Some(99));
        assert_eq!(finished_at(&conn, "anime").unwrap(), None);

        // Another failure of the same title replaces its row; a retry that worked removes it.
        record(&conn, "manga", &err(UpdateLibrary::Manga, 1, "A", Reason::Other, 40.0)).unwrap();
        assert_eq!(list(&conn, "manga").unwrap().len(), 2);
        assert_eq!(list(&conn, "manga").unwrap()[1].reason, Reason::Other);
        clear(&conn, "manga", UpdateLibrary::Novel, 1).unwrap();
        assert_eq!(list(&conn, "manga").unwrap().len(), 1);

        // The next manga update clears only its own scope.
        begin(&conn, "manga").unwrap();
        assert!(list(&conn, "manga").unwrap().is_empty());
        assert_eq!(finished_at(&conn, "manga").unwrap(), None);
        assert_eq!(list(&conn, "anime").unwrap().len(), 1);
    }
}
