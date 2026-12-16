//! Library items as `datastoreGet` returns them: classified (library, history only, skipped) and mapped.

use std::collections::BTreeMap;

use serde::Serialize;
use serde_json::Value;

use crate::json::date_ms;

pub const CINEMETA_ID: &str = "com.linvo.cinemeta";

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Movie,
    Series,
    Anime,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum SkipReason {
    Malformed,
    OtherType,
    Removed,
    UnknownId,
    UnsupportedType,
    NoProgress,
}

impl SkipReason {
    pub fn code(self) -> &'static str {
        match self {
            Self::Malformed => "malformed",
            Self::OtherType => "otherType",
            Self::Removed => "removed",
            Self::UnknownId => "unknownId",
            Self::UnsupportedType => "unsupportedType",
            Self::NoProgress => "noProgress",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Resume {
    pub video_id: String,
    pub position_ms: i64,
    pub duration_ms: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Entry {
    pub kind: Kind,
    pub stremio_type: String,
    pub imdb_id: Option<String>,
    pub kitsu_id: Option<i64>,
    /// `movie/tt…` or `series/tt…`; `None` for Kitsu ids, which go through the Kitsu mapping.
    pub stremio_url: Option<String>,
    pub title: String,
    pub year: Option<i64>,
    pub poster: Option<String>,
    pub added_at: i64,
    pub mtime: i64,
    pub last_watched: Option<i64>,
    /// Movies only.
    pub watched: Option<bool>,
    /// Series only: the raw watched bitfield, decoded with [`crate::import::decode_watched`].
    pub watched_field: Option<String>,
    pub resume: Option<Resume>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Item {
    Library(Entry),
    /// Only in Continue watching: its progress comes over, the title does not go into the library.
    History(Entry),
    Skipped(SkipReason),
}

impl Item {
    pub fn entry(&self) -> Option<&Entry> {
        match self {
            Self::Library(e) | Self::History(e) => Some(e),
            Self::Skipped(_) => None,
        }
    }
}

// MARK: lenient readers (strings must be strings, numbers numbers)

fn string(v: Option<&Value>) -> Option<&str> {
    v.and_then(Value::as_str)
}

fn non_empty(v: Option<&Value>) -> Option<String> {
    string(v).filter(|s| !s.is_empty()).map(str::to_string)
}

fn boolean(v: Option<&Value>) -> bool {
    match v {
        Some(Value::Bool(b)) => *b,
        Some(Value::String(s)) => s == "true",
        _ => false,
    }
}

fn long(v: Option<&Value>) -> i64 {
    match v {
        Some(Value::Number(n)) => n.as_i64().or_else(|| n.as_f64().map(|f| f as i64)).unwrap_or(0),
        Some(Value::String(s)) => s
            .parse::<i64>()
            .ok()
            .or_else(|| s.parse::<f64>().ok().map(|f| f as i64))
            .unwrap_or(0),
        _ => 0,
    }
}

fn year(v: Option<&Value>) -> Option<i64> {
    match v {
        Some(Value::Number(n)) => n.as_i64().or_else(|| n.as_f64().map(|f| f as i64)),
        Some(Value::String(s)) => {
            let t = s.trim_start();
            let digits: String = t.chars().take(4).collect();
            (digits.len() == 4 && digits.bytes().all(|b| b.is_ascii_digit()))
                .then(|| digits.parse().ok())
                .flatten()
        }
        _ => None,
    }
}

fn time(v: Option<&Value>) -> Option<i64> {
    date_ms(string(v))
}

fn all_digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

/// One `datastoreGet` library item. The order of the checks is part of the contract.
pub fn classify(element: &Value) -> Item {
    let Some(item) = element.as_object() else {
        return Item::Skipped(SkipReason::Malformed);
    };
    let (Some(id), Some(kind), Some(mtime)) = (
        non_empty(item.get("_id")),
        non_empty(item.get("type")),
        time(item.get("_mtime")),
    ) else {
        return Item::Skipped(SkipReason::Malformed);
    };
    if kind == "other" {
        return Item::Skipped(SkipReason::OtherType);
    }
    let removed = boolean(item.get("removed"));
    let temp = boolean(item.get("temp"));
    if removed && !temp {
        return Item::Skipped(SkipReason::Removed);
    }
    let imdb_id = id.strip_prefix("tt").filter(|d| all_digits(d)).map(|_| id.clone());
    let kitsu_id = id
        .strip_prefix("kitsu:")
        .filter(|d| all_digits(d))
        .and_then(|d| d.parse::<i64>().ok());
    if imdb_id.is_none() && kitsu_id.is_none() {
        return Item::Skipped(SkipReason::UnknownId);
    }
    if kind != "movie" && kind != "series" {
        return Item::Skipped(SkipReason::UnsupportedType);
    }
    let (entry, progress) = entry(item, &id, &kind, imdb_id, kitsu_id, mtime);
    if !removed {
        Item::Library(entry)
    } else if progress {
        Item::History(entry)
    } else {
        Item::Skipped(SkipReason::NoProgress)
    }
}

fn entry(
    item: &serde_json::Map<String, Value>,
    id: &str,
    kind: &str,
    imdb_id: Option<String>,
    kitsu_id: Option<i64>,
    mtime: i64,
) -> (Entry, bool) {
    let empty = serde_json::Map::new();
    let state = item.get("state").and_then(Value::as_object).unwrap_or(&empty);
    let times_watched = long(state.get("timesWatched"));
    let flagged = long(state.get("flaggedWatched"));
    let time_offset = long(state.get("timeOffset"));
    let watched_text = non_empty(state.get("watched"));
    let video_id = non_empty(state.get("video_id"));
    let movie = kind == "movie";
    let duration = long(state.get("duration"));
    let name = string(item.get("name"))
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let resume = match (time_offset > 0, video_id) {
        (true, Some(video_id)) => Some(Resume {
            video_id,
            position_ms: time_offset,
            duration_ms: (duration > 0).then_some(duration),
        }),
        _ => None,
    };
    let progress = times_watched > 0 || flagged == 1 || time_offset > 0 || watched_text.is_some();
    let entry = Entry {
        kind: if kitsu_id.is_some() {
            Kind::Anime
        } else if movie {
            Kind::Movie
        } else {
            Kind::Series
        },
        stremio_type: kind.to_string(),
        stremio_url: imdb_id.as_ref().map(|i| format!("{kind}/{i}")),
        imdb_id,
        kitsu_id,
        title: name.unwrap_or_else(|| id.to_string()),
        year: year(item.get("year")),
        poster: non_empty(item.get("poster")),
        added_at: time(item.get("_ctime")).unwrap_or(mtime),
        mtime,
        last_watched: time(state.get("lastWatched")),
        watched: movie.then_some(times_watched > 0 || flagged == 1),
        watched_field: if movie { None } else { watched_text },
        resume,
    };
    (entry, progress)
}

/// What the preview counts for a set of items.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Summary {
    pub library: usize,
    pub history: usize,
    pub skipped: BTreeMap<SkipReason, usize>,
    pub kinds: BTreeMap<Kind, usize>,
    pub in_progress: usize,
}

impl Summary {
    pub fn new<'a>(items: impl IntoIterator<Item = &'a Item>) -> Self {
        let mut s = Self::default();
        for item in items {
            match item {
                Item::Library(_) => s.library += 1,
                Item::History(_) => s.history += 1,
                Item::Skipped(r) => *s.skipped.entry(*r).or_default() += 1,
            }
            if let Some(e) = item.entry() {
                *s.kinds.entry(e.kind).or_default() += 1;
                if e.resume.is_some() {
                    s.in_progress += 1;
                }
            }
        }
        s
    }

    pub fn kind(&self, kind: Kind) -> usize {
        self.kinds.get(&kind).copied().unwrap_or(0)
    }

    /// Titles Stremio has that Yorin can't place: an id it doesn't know, or a type it has no place for.
    pub fn cant_place(&self) -> usize {
        [
            SkipReason::UnknownId,
            SkipReason::UnsupportedType,
            SkipReason::Malformed,
        ]
        .iter()
        .map(|r| self.skipped.get(r).copied().unwrap_or(0))
        .sum()
    }
}

/// The "last import" time kept after an import that read items changed at `mtimes`; never goes back.
pub fn watermark(previous: Option<i64>, mtimes: &[i64]) -> Option<i64> {
    previous.into_iter().chain(mtimes.iter().copied()).max()
}
