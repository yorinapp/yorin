//! `contracts/fixtures/stremio-import`: the Stremio import's pure rules against the shared golden cases, with the
//! same case counts as Android (30 library items, 16 bitfield, 25 merge + 4 watermarks, 8 add-ons).

use std::{collections::BTreeSet, path::PathBuf};

use serde_json::{json, Value};
use yorin_stremio::import::{
    self, addons, classify, decode_watched, merge, sort_videos, watermark, Action, AddonSkip, Imported, InstalledAddon,
    Item, Kind, Local, LocalResume, Options, Resume, SkipReason, Summary, Video,
};

fn fixture(name: &str) -> Value {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../contracts/fixtures/stremio-import")
        .join(name);
    serde_json::from_str(&std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))).unwrap()
}

fn cases(f: &Value) -> &Vec<Value> {
    f["cases"].as_array().unwrap()
}

fn name(c: &Value) -> &str {
    c["name"].as_str().unwrap()
}

fn str_or_none(v: &Value) -> Option<String> {
    v.as_str().map(str::to_string)
}

#[test]
fn library_items() {
    let f = fixture("library-items.json");
    let cases = cases(&f);
    assert_eq!(cases.len(), 30);
    let items: Vec<Item> = cases
        .iter()
        .map(|c| {
            let got = classify(&c["item"]);
            let expect = &c["expect"];
            let n = name(c);
            match expect["class"].as_str().unwrap() {
                "skip" => match &got {
                    Item::Skipped(r) => assert_eq!(r.code(), expect["reason"], "{n}"),
                    other => panic!("{n}: {other:?}"),
                },
                class @ ("library" | "history") => {
                    let entry = match (&got, class) {
                        (Item::Library(e), "library") | (Item::History(e), "history") => e,
                        other => panic!("{n}: {other:?}"),
                    };
                    assert_eq!(serde_json::to_value(entry).unwrap(), expect["entry"], "{n}");
                }
                other => panic!("unknown class {other}"),
            }
            got
        })
        .collect();
    let summary = &f["summary"];
    let s = Summary::new(&items);
    assert_eq!(s.library as u64, summary["library"]);
    assert_eq!(s.history as u64, summary["history"]);
    let skipped: Value = s
        .skipped
        .iter()
        .map(|(r, n)| (r.code().to_string(), json!(n)))
        .collect::<serde_json::Map<_, _>>()
        .into();
    assert_eq!(skipped, summary["skip"]);
    assert_eq!(s.kind(Kind::Movie) as u64, summary["movie"]);
    assert_eq!(s.kind(Kind::Series) as u64, summary["series"]);
    assert_eq!(s.kind(Kind::Anime) as u64, summary["anime"]);
    assert_eq!(s.in_progress as u64, summary["inProgress"]);
    // What the preview calls "can't place".
    assert_eq!(s.cant_place(), 3 + 1 + 3);
    assert_eq!(s.skipped[&SkipReason::NoProgress], 2);
}

fn videos(v: &Value) -> Vec<Video> {
    v.as_array()
        .unwrap()
        .iter()
        .map(|v| Video {
            id: v["id"].as_str().unwrap().into(),
            season: v["season"].as_i64(),
            episode: v["episode"].as_i64(),
            released: str_or_none(&v["released"]),
        })
        .collect()
}

#[test]
fn watched_bitfield() {
    let f = fixture("watched-bitfield.json");
    let cases = cases(&f);
    assert_eq!(cases.len(), 16);
    for c in cases {
        let v = videos(&c["videos"]);
        if let Some(sorted) = c.get("expectSorted") {
            let got: Vec<String> = sort_videos(&v).into_iter().map(|v| v.id).collect();
            let expect: Vec<String> = sorted
                .as_array()
                .unwrap()
                .iter()
                .map(|s| s.as_str().unwrap().into())
                .collect();
            assert_eq!(got, expect, "{} (sorted)", name(c));
        }
        let expect: Option<Vec<String>> = c["expectWatched"]
            .as_array()
            .map(|a| a.iter().map(|s| s.as_str().unwrap().into()).collect());
        assert_eq!(
            decode_watched(c["watched"].as_str().unwrap(), &v),
            expect,
            "{}",
            name(c)
        );
    }
}

fn set(v: &Value) -> BTreeSet<String> {
    v.as_array()
        .unwrap()
        .iter()
        .map(|s| s.as_str().unwrap().into())
        .collect()
}

fn local(v: &Value) -> Option<Local> {
    let o = v.as_object()?;
    Some(Local {
        in_library: o["inLibrary"].as_bool().unwrap(),
        categories: o["categories"]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c.as_str().unwrap().into())
            .collect(),
        watched: o["watched"].as_bool().unwrap(),
        watched_video_ids: set(&o["watchedVideoIds"]),
        resume: o.get("resume").and_then(Value::as_object).map(|r| LocalResume {
            video_id: r["videoId"].as_str().unwrap().into(),
            position_ms: r["positionMs"].as_i64().unwrap(),
            duration_ms: r["durationMs"].as_i64(),
            last_watched: r["lastWatched"].as_i64(),
        }),
    })
}

#[test]
fn merge_rules() {
    let f = fixture("merge.json");
    let cases = cases(&f);
    assert_eq!(cases.len(), 25);
    for c in cases {
        let i = &c["imported"];
        let imported = Imported {
            in_library: i["inLibrary"].as_bool().unwrap(),
            watched: i["watched"].as_bool(),
            watched_video_ids: set(&i["watchedVideoIds"]),
            resume: i["resume"].as_object().map(|r| Resume {
                video_id: r["videoId"].as_str().unwrap().into(),
                position_ms: r["positionMs"].as_i64().unwrap(),
                duration_ms: r["durationMs"].as_i64(),
            }),
            last_watched: i["lastWatched"].as_i64(),
            mtime: i["mtime"].as_i64().unwrap(),
        };
        let o = &c["options"];
        let options = Options {
            library: o["library"].as_bool().unwrap(),
            progress: o["progress"].as_bool().unwrap(),
        };
        let got = merge(
            local(&c["local"]).as_ref(),
            &imported,
            c["lastImportMtime"].as_i64(),
            options,
        );
        let expect = &c["expect"];
        let action = match expect["action"].as_str().unwrap() {
            "added" => Action::Added,
            "updated" => Action::Updated,
            "alreadyThere" => Action::AlreadyThere,
            "notChanged" => Action::NotChanged,
            "nothingToImport" => Action::NothingToImport,
            other => panic!("unknown action {other}"),
        };
        assert_eq!(got.action, action, "{}", name(c));
        assert_eq!(got.result, local(&expect["result"]), "{}", name(c));
    }
    let marks = f["watermarks"].as_array().unwrap();
    assert_eq!(marks.len(), 4);
    for c in marks {
        let mtimes: Vec<i64> = c["mtimes"]
            .as_array()
            .unwrap()
            .iter()
            .map(|m| m.as_i64().unwrap())
            .collect();
        assert_eq!(
            watermark(c["previous"].as_i64(), &mtimes),
            c["expect"].as_i64(),
            "{}",
            name(c)
        );
    }
}

#[test]
fn addon_plan() {
    let f = fixture("addons.json");
    let cases = cases(&f);
    assert_eq!(cases.len(), 8);
    for c in cases {
        let installed: Vec<InstalledAddon> = c["installed"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| InstalledAddon {
                url: i["url"].as_str().unwrap().into(),
                manifest_id: i["manifestId"].as_str().unwrap().into(),
            })
            .collect();
        let plan = addons(&c["collection"], &installed);
        let add: Vec<Value> = plan
            .add
            .iter()
            .map(|a| json!({ "url": a.url, "manifestId": a.manifest_id, "name": a.name, "secret": a.secret }))
            .collect();
        let skip: Vec<Value> = plan
            .skip
            .iter()
            .map(|s| json!({ "url": s.url, "manifestId": s.manifest_id, "reason": s.reason.code() }))
            .collect();
        assert_eq!(Value::Array(add), c["expect"]["add"], "{} (add)", name(c));
        assert_eq!(Value::Array(skip), c["expect"]["skip"], "{} (skip)", name(c));
    }
    let _ = (AddonSkip::Malformed, import::CINEMETA_ID);
}
