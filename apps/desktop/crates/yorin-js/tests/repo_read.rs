//! `contracts/fixtures/sources/repo-read-cases.json`. The Shosetsu rows run in the server's Kotlin host.

use serde_json::{json, Value};
use yorin_js::{
    repo::{parse, seanime_manifest_address},
    shims::ShimFormat,
};

fn rows(key: &str) -> Vec<Value> {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/sources/repo-read-cases.json"
    );
    let spec: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    spec[key].as_array().unwrap().clone()
}

fn text(value: &Value) -> &str {
    value.as_str().unwrap()
}

#[test]
fn paperback_code_files_and_trackers() {
    for row in rows("paperback") {
        let repo = parse(ShimFormat::Paperback, &row["body"].to_string(), text(&row["url"])).unwrap();
        let actual: Vec<Value> = repo
            .entries
            .iter()
            .map(|e| json!({ "id": e.source_id, "code": e.code_url, "supported": e.supported }))
            .collect();
        assert_eq!(Value::Array(actual), row["expect"], "{}", row["name"]);
    }
}

#[test]
fn a_mixed_rating_is_not_nsfw() {
    for row in rows("ratings") {
        let format = ShimFormat::parse(text(&row["format"])).unwrap();
        let repo = parse(format, &row["body"].to_string(), text(&row["url"])).unwrap();
        let actual: Vec<bool> = repo.entries.iter().map(|e| e.nsfw).collect();
        assert_eq!(json!(actual), row["expect"], "{}", row["name"]);
    }
}

#[test]
fn seanime_marketplace_rows() {
    for row in rows("seanimeLists") {
        let repo = parse(ShimFormat::Seanime, &row["body"].to_string(), text(&row["url"])).unwrap();
        let ids: Vec<&Value> = row["expect"].as_array().unwrap().iter().collect();
        assert_eq!(repo.entries.len(), ids.len(), "{}", row["name"]);
    }
    for row in rows("seanimeManifests") {
        let list = json!([row["item"]]).to_string();
        let repo = parse(ShimFormat::Seanime, &list, text(&row["address"])).unwrap();
        let own = seanime_manifest_address(&repo.entries[0]);
        assert_eq!(own.as_deref(), row["expect"].as_str(), "{}", row["name"]);
    }
}

#[test]
fn escapes_already_in_an_address_stay() {
    for row in rows("urls") {
        assert_eq!(url::Url::parse(text(&row["in"])).unwrap().as_str(), text(&row["out"]));
    }
}
