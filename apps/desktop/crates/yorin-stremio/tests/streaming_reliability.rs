//! `docs/streaming-reliability.md`: routes keep the manifest query, manifest answers over every entry, the stream
//! fields players need (`contracts/fixtures/stremio/{routes,manifest-answers,stream-fields}.json`).

use std::{collections::BTreeMap, path::PathBuf};

use serde_json::Value;
use yorin_stremio::{models::parse_streams, routes, Manifest};

fn fixture(name: &str) -> Value {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../contracts/fixtures/stremio")
        .join(name);
    serde_json::from_slice(&std::fs::read(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))).unwrap()
}

fn s(v: &Value) -> &str {
    v.as_str().unwrap_or("")
}

#[test]
fn routes_keep_the_manifest_query() {
    let f = fixture("routes.json");
    let cases = f["cases"].as_array().unwrap();
    assert!(!cases.is_empty());
    for case in cases {
        let manifest = s(&case["manifestUrl"]);
        let name = s(&case["_case"]);
        let extras: Vec<(&str, &str)> = case["extras"]
            .as_array()
            .unwrap()
            .iter()
            .map(|p| (s(&p[0]), s(&p[1])))
            .collect();
        assert_eq!(routes::transport_base(manifest), s(&case["base"]), "{name}");
        assert_eq!(
            routes::url(
                manifest,
                s(&case["resource"]),
                s(&case["type"]),
                s(&case["id"]),
                &extras
            ),
            s(&case["url"]),
            "{name}"
        );
    }
}

#[test]
fn manifest_answers_over_every_entry() {
    let f = fixture("manifest-answers.json");
    for case in f["cases"].as_array().unwrap() {
        let manifest = Manifest::parse(case["manifest"].to_string().as_bytes()).unwrap();
        for q in case["queries"].as_array().unwrap() {
            assert_eq!(
                manifest.answers(s(&q["resource"]), s(&q["type"]), q["id"].as_str()),
                q["answers"].as_bool().unwrap(),
                "{} {q}",
                s(&case["_case"])
            );
        }
    }
}

#[test]
fn stream_fields() {
    let f = fixture("stream-fields.json");
    let streams = parse_streams(f["response"].to_string().as_bytes());
    let expected = f["expected"].as_array().unwrap();
    assert_eq!(streams.len(), expected.len());
    let map = |v: &Value| -> BTreeMap<String, String> {
        v.as_object()
            .unwrap()
            .iter()
            .map(|(k, v)| (k.clone(), s(v).to_string()))
            .collect()
    };
    for (stream, want) in streams.iter().zip(expected) {
        assert_eq!(stream.headers, map(&want["requestHeaders"]));
        assert_eq!(stream.response_headers, map(&want["responseHeaders"]));
        let subs = want["subtitles"].as_array().unwrap();
        assert_eq!(stream.subtitles.len(), subs.len());
        for (sub, w) in stream.subtitles.iter().zip(subs) {
            assert_eq!(sub.url, s(&w["url"]));
            assert_eq!(sub.lang.as_deref(), w["lang"].as_str(), "{}", sub.url);
            assert_eq!(sub.label.as_deref(), w["label"].as_str(), "{}", sub.url);
        }
    }
}
