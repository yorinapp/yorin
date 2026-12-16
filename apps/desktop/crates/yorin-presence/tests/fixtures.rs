//! `discordPresence` in `contracts/fixtures/logic-cases.json`: every case, the same ones iOS and Android pass.

use serde_json::Value;
use yorin_presence::{discord_activity, Event, Settings};

#[test]
fn every_discord_presence_case() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/logic-cases.json"
    );
    let all: Value = serde_json::from_str(&std::fs::read_to_string(path).expect("fixture file")).unwrap();
    let cases = all["discordPresence"]["activity"]
        .as_array()
        .expect("discordPresence.activity");
    assert!(cases.len() >= 20);
    for case in cases {
        let name = case["name"].as_str().unwrap();
        let event: Event = serde_json::from_value(case["event"].clone()).unwrap_or_else(|e| panic!("{name}: {e}"));
        let settings: Settings = serde_json::from_value(case["settings"].clone()).unwrap();
        let now = case["now"].as_i64().unwrap();
        let got = serde_json::to_value(discord_activity(&event, &settings, now)).unwrap();
        assert_eq!(got, case["expect"], "{name}");
    }
}
