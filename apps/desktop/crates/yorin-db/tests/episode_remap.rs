//! `contracts/fixtures/episode-remap/cases.json` (iOS `MediaMoveTests` and Android `MediaSyncTest` check the same
//! cases): which stored row each episode of a title's new source takes over.

use serde_json::Value;
use yorin_db::media::{remap_episodes, EpisodeRow, NetworkEpisode};

fn cases() -> Value {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/episode-remap/cases.json"
    );
    serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
}

#[test]
fn every_case() {
    let cases = cases()["cases"].as_array().unwrap().clone();
    assert!(cases.len() >= 10);
    for case in cases {
        let name = case["name"].as_str().unwrap();
        let stored: Vec<EpisodeRow> = case["stored"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| EpisodeRow {
                id: s["id"].as_u64().unwrap() as u32,
                media_id: 1,
                url: format!("/a/{}", s["id"]),
                name: String::new(),
                number: s["number"].as_f64().unwrap(),
                season: s["season"].as_f64().unwrap(),
                seen: s["seen"].as_bool().unwrap(),
                bookmark: false,
                filler: false,
                position_ms: s["positionMs"].as_f64().unwrap(),
                duration_ms: 0.0,
                summary: None,
                preview_url: None,
                date_upload: 0.0,
                rating: None,
            })
            .collect();
        let incoming: Vec<NetworkEpisode> = case["incoming"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| NetworkEpisode {
                url: e["url"].as_str().unwrap().to_string(),
                name: String::new(),
                number: e["number"].as_f64().unwrap(),
                season: e["season"].as_f64().unwrap(),
                date_upload: 0,
                filler: false,
                summary: None,
                preview_url: None,
            })
            .collect();
        let (pairs, deletes) = remap_episodes(&stored, &incoming);
        let expect: Vec<Option<i64>> = case["pairs"].as_array().unwrap().iter().map(Value::as_i64).collect();
        let expect_deletes: Vec<i64> = case["deletes"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_i64().unwrap())
            .collect();
        assert_eq!((name, pairs), (name, expect));
        assert_eq!((name, deletes), (name, expect_deletes));
    }
}
