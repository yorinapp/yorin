//! "Continue on", the data side: the now-playing rows on the server (`now_playing_set`, `now_playing_clear`, the
//! read), and this device's database mapped to and from the records (`contracts/fixtures/sync/README.md`, "Now
//! playing"). The choice rules are in [`crate::continue_on`], the live socket's wire format in [`crate::realtime`].

use serde::Serialize;
use serde_json::{json, Value};
use yorin_db::rusqlite::{params, Connection, OptionalExtension};

use crate::{
    continue_on::{LocalProgress, NowPlayingKind, NowPlayingOrigin, NowPlayingRecord, NowPlayingState},
    keys::{self, Owner},
    time, Client, Result,
};

/// A record's `data` without the device (what `now_playing_set` stores).
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingData {
    pub kind: NowPlayingKind,
    pub item_key: String,
    pub title: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cover: Option<String>,
    pub unit_key: String,
    pub unit_label: String,
    pub position: i64,
    pub length: i64,
    pub source: NowPlayingOrigin,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub provider: Option<NowPlayingOrigin>,
    pub state: NowPlayingState,
    pub at: i64,
}

/// A server row: the device, its `data` and the server's stamp.
#[derive(Debug, Clone, PartialEq)]
pub struct Row {
    pub device_id: String,
    pub data: Value,
    pub at: i64,
}

/// The record a row makes (unknown fields ignored); `None` for a row this app can't read.
pub fn record_from_row(row: &Row, device_name: &str) -> Option<NowPlayingRecord> {
    let mut data = row.data.as_object()?.clone();
    data.insert("deviceId".into(), json!(row.device_id));
    data.insert("deviceName".into(), json!(device_name));
    if !data.get("at").is_some_and(Value::is_number) {
        data.insert("at".into(), json!(row.at));
    }
    for k in ["position", "length"] {
        data.entry(k).or_insert(json!(0));
    }
    serde_json::from_value(Value::Object(data)).ok()
}

impl Client {
    /// Publishes this device's record.
    pub async fn now_playing_set(&self, token: &str, device_id: &str, data: &NowPlayingData) -> Result<()> {
        let req = self
            .request("POST", "/rest/v1/rpc/now_playing_set")
            .json(&json!({ "p_device": device_id.to_lowercase(), "p_data": data }));
        self.send(req, Some(token)).await.map(|_| ())
    }

    /// Deletes this device's record.
    pub async fn now_playing_clear(&self, token: &str, device_id: &str) -> Result<()> {
        let req = self
            .request("POST", "/rest/v1/rpc/now_playing_clear")
            .json(&json!({ "p_device": device_id.to_lowercase() }));
        self.send(req, Some(token)).await.map(|_| ())
    }

    /// Every device's row of this account.
    pub async fn now_playing_rows(&self, token: &str) -> Result<Vec<Row>> {
        let v = self
            .send(
                self.request("GET", "/rest/v1/now_playing?select=device_id,data,at"),
                Some(token),
            )
            .await?;
        Ok(v.as_array()
            .into_iter()
            .flatten()
            .filter_map(|r| {
                Some(Row {
                    device_id: r.get("device_id")?.as_str()?.to_lowercase(),
                    data: r.get("data")?.clone(),
                    at: r
                        .get("at")
                        .and_then(Value::as_str)
                        .and_then(time::parse_iso)
                        .unwrap_or(0),
                })
            })
            .collect())
    }
}

// ── this device's database ──────────────────────────────────────────────────────────────────

/// A chapter or episode as a record describes it.
#[derive(Debug, Clone, PartialEq)]
pub struct Unit {
    pub kind: NowPlayingKind,
    pub item_key: String,
    pub unit_key: String,
    pub unit_label: String,
    pub title: String,
    pub cover: Option<String>,
    pub source_id: i64,
    /// Media: the runtime in ms when known.
    pub length: i64,
}

fn http_only(cover: Option<String>) -> Option<String> {
    cover.filter(|c| c.starts_with("http"))
}

pub fn describe_chapter(conn: &Connection, chapter_id: i64) -> Result<Option<Unit>> {
    Ok(conn
        .query_row(
            "SELECT c.url, c.name, c.chapter_number, m.source, m.url, m.title, m.thumbnail_url \
             FROM chapters c JOIN mangas m ON m._id = c.manga_id WHERE c._id = ?",
            [chapter_id],
            |r| {
                let (url, name, number): (String, String, f64) = (r.get(0)?, r.get(1)?, r.get(2)?);
                let source: i64 = r.get(3)?;
                let label = if number >= 0.0 {
                    format!("Ch. {}", keys::number(number))
                } else {
                    name
                };
                Ok(Unit {
                    kind: NowPlayingKind::Manga,
                    item_key: keys::manga_item(source, &r.get::<_, String>(4)?),
                    unit_key: keys::chapter_unit(&url),
                    unit_label: label,
                    title: r.get(5)?,
                    cover: http_only(r.get(6)?),
                    source_id: source,
                    length: 0,
                })
            },
        )
        .optional()?)
}

pub fn describe_episode(conn: &Connection, episode_id: i64) -> Result<Option<Unit>> {
    Ok(conn
        .query_row(
            "SELECT e.name, e.episode_number, e.season_number, e.duration_ms, m.source_id, m.url, m.title, \
             m.thumbnail_url, m.kind FROM media_episode e JOIN media m ON m._id = e.media_id WHERE e._id = ?",
            [episode_id],
            |r| {
                let (name, number, season, duration): (String, f64, f64, i64) =
                    (r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?);
                let source: i64 = r.get(4)?;
                let movie = r.get::<_, i64>(8)? == 2;
                let unit = if movie {
                    Some(keys::MOVIE_UNIT.to_string())
                } else {
                    keys::episode_unit(season, number)
                };
                let Some(unit_key) = unit else { return Ok(None) };
                let label = if movie {
                    "Movie".to_string()
                } else if number >= 0.0 {
                    let s = if season >= 0.0 { season.trunc() } else { 1.0 };
                    format!("S{} E{}", keys::number(s), keys::number(number))
                } else {
                    name
                };
                Ok(Some(Unit {
                    kind: NowPlayingKind::Media,
                    item_key: keys::media_item(source, &r.get::<_, String>(5)?),
                    unit_key,
                    unit_label: label,
                    title: r.get(6)?,
                    cover: http_only(r.get(7)?),
                    source_id: source,
                    length: duration,
                }))
            },
        )
        .optional()?
        .flatten())
}

/// Whether `chapter_id` is the newest chapter of its title (source order 0 is the newest).
pub fn is_last_chapter(conn: &Connection, chapter_id: i64) -> Result<bool> {
    Ok(conn
        .query_row(
            "SELECT NOT EXISTS (SELECT 1 FROM chapters o WHERE o.manga_id = c.manga_id AND o.source_order < c.source_order) \
             FROM chapters c WHERE c._id = ?",
            [chapter_id],
            |r| r.get::<_, bool>(0),
        )
        .optional()?
        .unwrap_or(false))
}

/// Whether the episode is the title's last one (a movie is its own last).
pub fn is_last_episode(conn: &Connection, episode_id: i64) -> Result<bool> {
    Ok(conn
        .query_row(
            "SELECT m.kind = 2 OR NOT EXISTS (SELECT 1 FROM media_episode o WHERE o.media_id = e.media_id AND \
             (o.season_number > e.season_number OR (o.season_number = e.season_number AND o.episode_number > e.episode_number))) \
             FROM media_episode e JOIN media m ON m._id = e.media_id WHERE e._id = ?",
            [episode_id],
            |r| r.get::<_, bool>(0),
        )
        .optional()?
        .unwrap_or(false))
}

/// This device's own progress on the units the records name (device milliseconds in `updated_at`; the caller moves
/// them onto the server clock).
pub fn local_progress(conn: &Connection, records: &[NowPlayingRecord]) -> Result<Vec<LocalProgress>> {
    let mut out = vec![];
    for rec in records {
        let Some((owner, source, url)) = keys::parse_item(&rec.item_key) else {
            continue;
        };
        match owner {
            Owner::Manga => {
                let Some(chapter_url) = rec.unit_key.strip_prefix("ch:") else {
                    continue;
                };
                let row = conn
                    .query_row(
                        "SELECT c.last_page_read, COALESCE(h.history_last_read, 0) FROM chapters c \
                         JOIN mangas m ON m._id = c.manga_id LEFT JOIN history h ON h.history_chapter_id = c._id \
                         WHERE m.source = ? AND m.url = ? AND c.url = ?",
                        params![source, url, chapter_url],
                        |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)),
                    )
                    .optional()?;
                if let Some((position, updated_at)) = row.filter(|(_, at)| *at > 0) {
                    out.push(LocalProgress {
                        item_key: rec.item_key.clone(),
                        unit_key: rec.unit_key.clone(),
                        position,
                        updated_at,
                    });
                }
            }
            Owner::Media => {
                let Some(ep) = find_episode(conn, source, url, &rec.unit_key)? else {
                    continue;
                };
                let row = conn
                    .query_row(
                        "SELECT CASE WHEN e.seen = 1 THEN MAX(e.position_ms, e.duration_ms) ELSE e.position_ms END, \
                         COALESCE(h.last_seen, 0) FROM media_episode e \
                         LEFT JOIN media_history h ON h.episode_id = e._id WHERE e._id = ?",
                        [ep],
                        |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)),
                    )
                    .optional()?;
                if let Some((position, updated_at)) = row.filter(|(_, at)| *at > 0) {
                    out.push(LocalProgress {
                        item_key: rec.item_key.clone(),
                        unit_key: rec.unit_key.clone(),
                        position,
                        updated_at,
                    });
                }
            }
            // Continue on does not carry novels yet.
            Owner::Novel => {}
        }
    }
    Ok(out)
}

/// The local episode of `unit_key` (`ep:<season>:<number>`) of a title; the most recently seen copy when sub and
/// dub both exist.
fn find_episode(conn: &Connection, source: i64, url: &str, unit_key: &str) -> Result<Option<i64>> {
    let Some(media) = conn
        .query_row(
            "SELECT _id FROM media WHERE source_id = ? AND url = ?",
            params![source, url],
            |r| r.get::<_, i64>(0),
        )
        .optional()?
    else {
        return Ok(None);
    };
    episode_in(conn, media, unit_key)
}

/// The episode of media `media_id` for `unit_key`.
pub fn episode_in(conn: &Connection, media_id: i64, unit_key: &str) -> Result<Option<i64>> {
    let Some(rest) = unit_key.strip_prefix("ep:") else {
        return Ok(None);
    };
    let Some((season, number)) = rest.split_once(':') else {
        return Ok(None);
    };
    let (Ok(season), Ok(number)) = (season.parse::<f64>(), number.parse::<f64>()) else {
        return Ok(None);
    };
    let movie = unit_key == keys::MOVIE_UNIT;
    let sql = if movie {
        "SELECT e._id FROM media_episode e WHERE e.media_id = ?1 ORDER BY e.source_order, e._id LIMIT 1"
    } else {
        "SELECT e._id FROM media_episode e LEFT JOIN media_history h ON h.episode_id = e._id \
         WHERE e.media_id = ?1 AND e.episode_number = ?3 AND (CASE WHEN e.season_number < 0 THEN 1 ELSE e.season_number END) = ?2 \
         ORDER BY COALESCE(h.last_seen, 0) DESC, e._id LIMIT 1"
    };
    let found = if movie {
        conn.query_row(sql, [media_id], |r| r.get(0)).optional()?
    } else {
        conn.query_row(sql, params![media_id, season, number], |r| r.get(0))
            .optional()?
    };
    Ok(found)
}

/// Where a record points on this device.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Resolved {
    Chapter {
        manga_id: i64,
        chapter_id: i64,
    },
    Episode {
        media_id: i64,
        episode_id: i64,
    },
    /// The title is here but not that chapter or episode.
    Title {
        owner: Owner,
        id: i64,
    },
    /// Nothing for it here.
    Missing,
}

/// The exact title and unit of a record on this device.
pub fn resolve(conn: &Connection, rec: &NowPlayingRecord) -> Result<Resolved> {
    let Some((owner, source, url)) = keys::parse_item(&rec.item_key) else {
        return Ok(Resolved::Missing);
    };
    match owner {
        Owner::Manga => {
            let Some(manga_id) = conn
                .query_row(
                    "SELECT _id FROM mangas WHERE source = ? AND url = ?",
                    params![source, url],
                    |r| r.get::<_, i64>(0),
                )
                .optional()?
            else {
                return Ok(Resolved::Missing);
            };
            let chapter = rec.unit_key.strip_prefix("ch:").and_then(|u| {
                conn.query_row(
                    "SELECT _id FROM chapters WHERE manga_id = ? AND url = ?",
                    params![manga_id, u],
                    |r| r.get::<_, i64>(0),
                )
                .optional()
                .ok()
                .flatten()
            });
            Ok(match chapter {
                Some(chapter_id) => Resolved::Chapter { manga_id, chapter_id },
                None => Resolved::Title { owner, id: manga_id },
            })
        }
        Owner::Media => {
            let Some(media_id) = conn
                .query_row(
                    "SELECT _id FROM media WHERE source_id = ? AND url = ?",
                    params![source, url],
                    |r| r.get::<_, i64>(0),
                )
                .optional()?
            else {
                return Ok(Resolved::Missing);
            };
            Ok(match episode_in(conn, media_id, &rec.unit_key)? {
                Some(episode_id) => Resolved::Episode { media_id, episode_id },
                None => Resolved::Title { owner, id: media_id },
            })
        }
        // Continue on does not carry novels yet.
        Owner::Novel => Ok(Resolved::Missing),
    }
}

/// A media title of the same name on another provider (installed here), with the record's unit when it has it.
pub fn resolve_media_elsewhere(conn: &Connection, rec: &NowPlayingRecord) -> Result<Resolved> {
    let Some(title) = rec.title.as_deref().map(str::trim).filter(|t| !t.is_empty()) else {
        return Ok(Resolved::Missing);
    };
    let mut stmt = conn
        .prepare("SELECT _id FROM media WHERE lower(title) = lower(?) ORDER BY favorite DESC, last_update DESC, _id")?;
    let ids: Vec<i64> = stmt
        .query_map([title], |r| r.get(0))?
        .collect::<yorin_db::rusqlite::Result<_>>()?;
    for media_id in &ids {
        if let Some(episode_id) = episode_in(conn, *media_id, &rec.unit_key)? {
            return Ok(Resolved::Episode {
                media_id: *media_id,
                episode_id,
            });
        }
    }
    Ok(ids
        .first()
        .map(|id| Resolved::Title {
            owner: Owner::Media,
            id: *id,
        })
        .unwrap_or(Resolved::Missing))
}

/// Continue here at the record's position: the reader opens on that page, the player at that time.
pub fn apply_position(conn: &Connection, target: &Resolved, rec: &NowPlayingRecord) -> Result<()> {
    match target {
        Resolved::Chapter { chapter_id, .. } => {
            let page = rec.position.clamp(0, i32::MAX as i64);
            let left = if rec.length > 0 {
                (rec.length - 1 - page).max(0)
            } else {
                0
            };
            conn.execute(
                "UPDATE chapters SET last_page_read = ?, pages_left = ? WHERE _id = ? AND read = 0",
                params![page, left, chapter_id],
            )?;
        }
        Resolved::Episode { episode_id, .. } => {
            conn.execute(
                "UPDATE media_episode SET position_ms = ?, seen = 0 WHERE _id = ?",
                params![rec.position.max(0), episode_id],
            )?;
        }
        _ => {}
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(item: &str, unit: &str, kind: NowPlayingKind, position: i64) -> NowPlayingRecord {
        NowPlayingRecord {
            device_id: "d".into(),
            device_name: "iPad".into(),
            kind,
            item_key: item.into(),
            title: Some("Title".into()),
            cover: None,
            unit_key: unit.into(),
            unit_label: None,
            position,
            length: 30,
            source: None,
            provider: None,
            state: NowPlayingState::Paused,
            at: 1,
        }
    }

    #[test]
    fn records_resolve_to_local_units_and_apply_the_position() {
        let conn = yorin_db::open_in_memory().unwrap();
        conn.execute_batch(
            "INSERT INTO mangas(_id, source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, date_added) VALUES (1, 7, '/m', 'Dungeon', 0, 1, 0, 0, 0, 0, 0);
             INSERT INTO chapters(_id, manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, source_order, date_fetch, date_upload) VALUES (10, 1, '/m/42', 'Chapter 42', 0, 0, 0, 0, 42, 0, 0, 0), (11, 1, '/m/41', 'Chapter 41', 0, 0, 0, 0, 41, 1, 0, 0);
             INSERT INTO media(_id, kind, source_id, url, title, favorite) VALUES (5, 0, 9, 'series/a', 'Frieren', 1);
             INSERT INTO media_episode(_id, media_id, url, name, episode_number, season_number, source_order) VALUES (50, 5, 'e4', 'Four', 4, 1, 0), (51, 5, 'e5', 'Five', 5, 1, 1);",
        )
        .unwrap();
        let ch = describe_chapter(&conn, 10).unwrap().unwrap();
        assert_eq!(
            (ch.item_key.as_str(), ch.unit_key.as_str(), ch.unit_label.as_str()),
            ("manga:7:/m", "ch:/m/42", "Ch. 42")
        );
        assert!(is_last_chapter(&conn, 10).unwrap());
        assert!(!is_last_chapter(&conn, 11).unwrap());
        let ep = describe_episode(&conn, 50).unwrap().unwrap();
        assert_eq!(
            (ep.item_key.as_str(), ep.unit_key.as_str(), ep.unit_label.as_str()),
            ("media:9:series/a", "ep:1:4", "S1 E4")
        );
        assert!(!is_last_episode(&conn, 50).unwrap());
        assert!(is_last_episode(&conn, 51).unwrap());

        let manga = record("manga:7:/m", "ch:/m/42", NowPlayingKind::Manga, 13);
        let target = resolve(&conn, &manga).unwrap();
        assert_eq!(
            target,
            Resolved::Chapter {
                manga_id: 1,
                chapter_id: 10
            }
        );
        apply_position(&conn, &target, &manga).unwrap();
        let page: i64 = conn
            .query_row("SELECT last_page_read FROM chapters WHERE _id = 10", [], |r| r.get(0))
            .unwrap();
        assert_eq!(page, 13);
        assert_eq!(
            resolve(&conn, &record("manga:7:/m", "ch:/gone", NowPlayingKind::Manga, 0)).unwrap(),
            Resolved::Title {
                owner: Owner::Manga,
                id: 1
            }
        );
        assert_eq!(
            resolve(&conn, &record("manga:8:/m", "ch:/m/42", NowPlayingKind::Manga, 0)).unwrap(),
            Resolved::Missing
        );

        let media = record("media:9:series/a", "ep:1:4", NowPlayingKind::Media, 90_000);
        let target = resolve(&conn, &media).unwrap();
        assert_eq!(
            target,
            Resolved::Episode {
                media_id: 5,
                episode_id: 50
            }
        );
        apply_position(&conn, &target, &media).unwrap();
        let ms: i64 = conn
            .query_row("SELECT position_ms FROM media_episode WHERE _id = 50", [], |r| r.get(0))
            .unwrap();
        assert_eq!(ms, 90_000);
        // The same show on another provider.
        let other = record("media:99:series/a", "ep:1:5", NowPlayingKind::Media, 1);
        assert_eq!(resolve(&conn, &other).unwrap(), Resolved::Missing);
        assert_eq!(
            resolve_media_elsewhere(
                &conn,
                &NowPlayingRecord {
                    title: Some("frieren".into()),
                    ..other
                }
            )
            .unwrap(),
            Resolved::Episode {
                media_id: 5,
                episode_id: 51
            }
        );

        // Local progress needs a history time.
        assert!(local_progress(&conn, std::slice::from_ref(&manga)).unwrap().is_empty());
        conn.execute(
            "INSERT INTO history(history_chapter_id, history_last_read, history_time_read) VALUES (10, 500, 0)",
            [],
        )
        .unwrap();
        let lp = local_progress(&conn, &[manga]).unwrap();
        assert_eq!((lp[0].position, lp[0].updated_at), (13, 500));
    }

    #[test]
    fn rows_become_records() {
        let row = Row {
            device_id: "d-1".into(),
            at: 5,
            data: json!({
                "kind": "media", "itemKey": "media:1:/a", "title": "A", "unitKey": "ep:1:4", "unitLabel": "S1 E4",
                "position": 1000, "length": 2000, "state": "playing", "source": {"id": "1", "name": "S"},
                "extra": true
            }),
        };
        let rec = record_from_row(&row, "iPhone").unwrap();
        assert_eq!((rec.device_name.as_str(), rec.at, rec.position), ("iPhone", 5, 1000));
        assert_eq!(rec.state, NowPlayingState::Playing);
        let bad = Row {
            data: json!("x"),
            ..row.clone()
        };
        assert!(record_from_row(&bad, "x").is_none());
        let data = NowPlayingData {
            kind: NowPlayingKind::Manga,
            item_key: "manga:1:/m".into(),
            title: "M".into(),
            cover: None,
            unit_key: "ch:/c".into(),
            unit_label: "Ch. 1".into(),
            position: 3,
            length: 20,
            source: NowPlayingOrigin {
                id: "1".into(),
                name: "S".into(),
            },
            provider: None,
            state: NowPlayingState::Paused,
            at: 9,
        };
        let v = serde_json::to_value(&data).unwrap();
        assert_eq!(v["itemKey"], "manga:1:/m");
        assert_eq!(v["state"], "paused");
        assert!(v.get("cover").is_none());
    }
}
