//! `cloudstream_small.tachibk`, made by Android: the manga of `manga_repos_small` plus top-level 7705 (CloudStream
//! repositories, Android only). Desktop has no CloudStream: it reads the backup without error, skips 7705 and never
//! writes it, like Mihon's extension repos (106).

mod common;

use common::{fixture_dir, raw, sha256, top_level_fields};
use serde_json::Value;
use yorin_backup::model::top;
use yorin_backup::*;

fn expected() -> Value {
    let text = std::fs::read_to_string(fixture_dir().join("cloudstream_expected.json")).unwrap();
    serde_json::from_str::<Value>(&text).unwrap()["cloudstream_small"].clone()
}

#[test]
fn reads_the_backup_and_skips_7705() {
    let bytes = raw("cloudstream_small");
    let expected = expected();
    assert_eq!(sha256(&bytes), expected["protobufSha256"].as_str().unwrap());
    assert!(top_level_fields(&bytes).contains(&top::CLOUDSTREAM_REPOS));
    let backup = Backup::from_protobuf(&bytes).unwrap();
    let titles: Vec<&str> = backup.manga.iter().map(|m| m.title.as_str()).collect();
    let want: Vec<&str> = expected["mangaTitles"]
        .as_array()
        .unwrap()
        .iter()
        .map(|t| t.as_str().unwrap())
        .collect();
    assert_eq!(titles, want);
    assert!(backup.extras.is_none());
    assert_eq!(
        sha256(&backup.manga_protobuf()),
        expected["mangaOnlySha256"].as_str().unwrap()
    );
}

#[test]
fn writes_the_manga_back_unchanged_without_7705() {
    let bytes = raw("cloudstream_small");
    let backup = Backup::from_protobuf(&bytes).unwrap();
    let rewritten = backup.to_protobuf();
    assert!(!top_level_fields(&rewritten).contains(&top::CLOUDSTREAM_REPOS));
    // The same manga records as the fixture, which Android copied from `manga_repos_small` (made by iOS).
    let manga_repos = Backup::from_protobuf(&raw("manga_repos_small")).unwrap();
    assert_eq!(rewritten, manga_repos.manga_protobuf());
}

#[test]
fn never_written_here() {
    let conn = yorin_db::open_in_memory().unwrap();
    let backup = build_backup(&conn, &ExportOptions::default(), &ExportContext::default()).unwrap();
    assert!(!top_level_fields(&backup.to_protobuf()).contains(&top::CLOUDSTREAM_REPOS));
}
