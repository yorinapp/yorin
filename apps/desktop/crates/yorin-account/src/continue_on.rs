//! "Continue on": which other devices' now-playing records become cards (`contracts/fixtures/sync/README.md`,
//! "Now playing (Continue on)"; cases in the `continueOn` group of `contracts/fixtures/logic-cases.json`).

use std::collections::{HashMap, HashSet};

use serde::{Deserialize, Serialize};

/// A playing record without a heartbeat for longer than this counts as paused.
pub const SILENT_AFTER_MS: i64 = 3 * 60 * 1000;
/// Paused records older than this are not shown.
pub const STALE_AFTER_MS: i64 = 7 * 24 * 60 * 60 * 1000;
pub const MAX_CARDS: usize = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, specta::Type)]
#[serde(rename_all = "lowercase")]
pub enum NowPlayingKind {
    Manga,
    Media,
    Novel,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, specta::Type)]
#[serde(rename_all = "lowercase")]
pub enum NowPlayingState {
    Playing,
    Paused,
    Finished,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, specta::Type)]
pub struct NowPlayingOrigin {
    pub id: String,
    pub name: String,
}

/// One device's now-playing record: the row's `data` plus its `deviceId` and the device's name.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, specta::Type)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingRecord {
    pub device_id: String,
    pub device_name: String,
    pub kind: NowPlayingKind,
    pub item_key: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cover: Option<String>,
    pub unit_key: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_label: Option<String>,
    /// Media: milliseconds; reading: the 0-based page index.
    pub position: i64,
    /// Media: duration in ms; reading: page count; 0 when unknown.
    pub length: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<NowPlayingOrigin>,
    /// Media only: the add-on or server that played it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub provider: Option<NowPlayingOrigin>,
    pub state: NowPlayingState,
    /// When the device wrote it, ms since epoch.
    pub at: i64,
}

/// This device's progress on a unit, to hide a card for something already continued here.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalProgress {
    pub item_key: String,
    pub unit_key: String,
    pub position: i64,
    pub updated_at: i64,
}

/// A dismissed card: hidden until that device publishes a newer record.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize, specta::Type)]
#[serde(rename_all = "camelCase")]
pub struct Dismissal {
    pub device_id: String,
    #[specta(type = f64)]
    pub at: i64,
}

/// A card; its record's state is `Paused` when a playing device went silent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Card {
    pub record: NowPlayingRecord,
}

impl Card {
    pub fn is_playing(&self) -> bool {
        self.record.state == NowPlayingState::Playing
    }

    /// The position to show at `now_ms` (the running clock for a playing video).
    pub fn position(&self, now_ms: i64) -> i64 {
        estimated_position(&self.record, now_ms)
    }
}

pub fn continue_on_pick(
    records: &[NowPlayingRecord],
    this_device_id: &str,
    now_ms: i64,
    local_progress: &[LocalProgress],
    dismissed: &HashSet<Dismissal>,
) -> Vec<Card> {
    let mut newest: HashMap<&str, &NowPlayingRecord> = HashMap::new();
    for record in records {
        match newest.get(record.device_id.as_str()) {
            Some(kept) if kept.at >= record.at => {}
            _ => {
                newest.insert(&record.device_id, record);
            }
        }
    }
    let mut cards: Vec<Card> = newest
        .into_values()
        .filter(|r| r.device_id != this_device_id && r.state != NowPlayingState::Finished)
        .map(|r| {
            let mut record = r.clone();
            if record.state == NowPlayingState::Playing && now_ms - record.at > SILENT_AFTER_MS {
                record.state = NowPlayingState::Paused;
            }
            record
        })
        .filter(|r| !(r.state == NowPlayingState::Paused && now_ms - r.at > STALE_AFTER_MS))
        .filter(|r| {
            !local_progress.iter().any(|p| {
                p.item_key == r.item_key && p.unit_key == r.unit_key && p.updated_at > r.at && p.position >= r.position
            })
        })
        .filter(|r| {
            !dismissed.contains(&Dismissal {
                device_id: r.device_id.clone(),
                at: r.at,
            })
        })
        .map(|record| Card { record })
        .collect();
    cards.sort_by(|a, b| {
        b.is_playing()
            .cmp(&a.is_playing())
            .then(b.record.at.cmp(&a.record.at))
            .then(a.record.device_id.cmp(&b.record.device_id))
    });
    cards.truncate(MAX_CARDS);
    cards
}

/// Where the other device is now: a playing video runs on from `at` (capped at its length when known); paused,
/// finished and reading records stay at their position.
pub fn estimated_position(record: &NowPlayingRecord, now_ms: i64) -> i64 {
    if record.state != NowPlayingState::Playing || record.kind != NowPlayingKind::Media {
        return record.position;
    }
    let running = record.position + (now_ms - record.at).max(0);
    if record.length > 0 {
        running.min(record.length)
    } else {
        running
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn group() -> Value {
        let text = include_str!("../../../../../contracts/fixtures/logic-cases.json");
        let file: Value = serde_json::from_str(text).unwrap();
        file["continueOn"].clone()
    }

    /// Every `pick` case in the `continueOn` group.
    #[test]
    fn pick_fixtures() {
        let group = group();
        let cases = group["pick"].as_array().unwrap();
        assert!(cases.len() >= 20);
        for case in cases {
            let name = case["name"].as_str().unwrap();
            let now = case["now"].as_i64().unwrap();
            let records: Vec<NowPlayingRecord> = serde_json::from_value(case["records"].clone()).unwrap();
            let local: Vec<LocalProgress> = serde_json::from_value(case["localProgress"].clone()).unwrap();
            let dismissed: HashSet<Dismissal> = serde_json::from_value(case["dismissed"].clone()).unwrap();
            let cards = continue_on_pick(&records, case["thisDevice"].as_str().unwrap(), now, &local, &dismissed);
            let got: Vec<Value> = cards
                .iter()
                .map(|c| {
                    serde_json::json!({
                        "deviceId": c.record.device_id,
                        "state": c.record.state,
                        "unitKey": c.record.unit_key,
                        "position": c.position(now),
                    })
                })
                .collect();
            assert_eq!(Value::Array(got), case["expect"], "{name}");
        }
    }

    /// Every `estimate` case in the `continueOn` group.
    #[test]
    fn estimate_fixtures() {
        let group = group();
        let cases = group["estimate"].as_array().unwrap();
        assert!(cases.len() >= 6);
        for case in cases {
            let record: NowPlayingRecord = serde_json::from_value(case["record"].clone()).unwrap();
            assert_eq!(
                estimated_position(&record, case["now"].as_i64().unwrap()),
                case["expect"].as_i64().unwrap(),
                "{}",
                case["name"].as_str().unwrap()
            );
        }
    }
}
