//! `contracts/fixtures/translation` against its answer keys (iOS and Android check the same).

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;

use serde_json::Value;
use yorin_translate::*;

fn json(name: &str) -> Value {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../contracts/fixtures/translation")
        .join(name);
    let raw = std::fs::read(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    serde_json::from_slice(&raw).unwrap()
}

fn s(v: &Value) -> &str {
    v.as_str().unwrap_or_else(|| panic!("not a string: {v}"))
}

fn arr(v: &Value) -> &Vec<Value> {
    v.as_array().unwrap_or_else(|| panic!("not an array: {v}"))
}

fn strings(v: &Value) -> Vec<String> {
    arr(v).iter().map(|x| s(x).to_string()).collect()
}

fn segment_of(v: &Value) -> Segment {
    Segment {
        text: s(&v["text"]).into(),
        prefix: s(&v["prefix"]).into(),
        suffix: s(&v["suffix"]).into(),
        tags: strings(&v["tags"]),
    }
}

fn close(a: f64, b: f64) -> bool {
    (a - b).abs() <= 1e-9
}

#[test]
fn languages_match_the_table() {
    let f = json("languages.json");
    let list = arr(&f["languages"]);
    assert_eq!(list.len(), LANGUAGES.len());
    for (j, l) in list.iter().zip(LANGUAGES) {
        assert_eq!(s(&j["code"]), l.code);
        assert_eq!(s(&j["name"]), l.name);
        assert_eq!(s(&j["google"]), l.google);
        assert_eq!(j["deeplSource"].as_str(), l.deepl_source, "{}", l.code);
        assert_eq!(j["deeplTarget"].as_str(), l.deepl_target, "{}", l.code);
        assert_eq!(j["rtl"].as_bool().unwrap(), l.rtl);
        assert_eq!(j["promptName"].as_str(), l.prompt_name, "{}", l.code);
        assert_eq!(j["script"].as_str(), l.script, "{}", l.code);
    }
    assert_eq!(s(&f["auto"]["promptName"]), languages::AUTO_SOURCE_NAME);
    for c in arr(&f["appLanguage"]["cases"]) {
        assert_eq!(app_target(s(&c["locale"])), s(&c["target"]), "{c}");
    }
}

#[test]
fn serbian_latin_cases() {
    let f = json("serbian-latin.json");
    let cases = arr(&f["cases"]);
    assert!(!cases.is_empty());
    for c in cases {
        assert_eq!(serbian_latin(s(&c["text"])), s(&c["latin"]), "{c}");
    }
    for c in arr(&f["scriptOutput"]) {
        assert_eq!(script_output(s(&c["text"]), s(&c["target"])), s(&c["result"]), "{c}");
    }
    assert_eq!(base_code("sr-Latn"), "sr");
    assert_eq!(base_code("zh-Hans"), "zh-Hans");
}

#[test]
fn protect_restore_and_round_trip() {
    let f = json("segment.json");
    for c in arr(&f["protect"]) {
        let fmt = Format::parse(s(&c["format"])).unwrap();
        let seg = protect(s(&c["raw"]), fmt);
        assert_eq!(seg, segment_of(&c["segment"]), "{c}");
        assert_eq!(restore(&seg, &seg.text, fmt), s(&c["roundTrip"]), "{c}");
    }
    for c in arr(&f["restore"]) {
        let fmt = Format::parse(s(&c["format"])).unwrap();
        assert_eq!(
            restore(&segment_of(&c["segment"]), s(&c["translated"]), fmt),
            s(&c["raw"]),
            "{c}"
        );
    }
    for (k, v) in f["breaks"].as_object().unwrap() {
        assert_eq!(Format::parse(k).unwrap().line_break(), s(v));
    }
}

#[test]
fn subtitle_files() {
    let f = json("segment.json");
    for c in arr(&f["files"]) {
        let fmt = Format::parse(s(&c["format"])).unwrap();
        let file = SubtitleFile::parse(s(&c["input"]), fmt);
        let cues = file.cues();
        assert_eq!(cues, strings(&c["cues"]), "{}", c["name"]);
        let segs: Vec<Segment> = cues.iter().map(|r| protect(r, fmt)).collect();
        let texts: Vec<String> = segs.iter().map(|x| x.text.clone()).collect();
        assert_eq!(texts, strings(&c["segments"]), "{}", c["name"]);
        let identity: Vec<String> = segs.iter().map(|x| restore(x, &x.text, fmt)).collect();
        assert_eq!(file.write(&identity), s(&c["identityOutput"]), "{}", c["name"]);
        let tr = c["translations"].as_object().unwrap();
        let out: Vec<String> = segs
            .iter()
            .enumerate()
            .map(|(i, x)| {
                restore(
                    x,
                    tr.get(&i.to_string()).and_then(Value::as_str).unwrap_or(&x.text),
                    fmt,
                )
            })
            .collect();
        assert_eq!(file.write(&out), s(&c["output"]), "{}", c["name"]);
    }
}

fn segs(v: &Value) -> Vec<SegmentText> {
    arr(v)
        .iter()
        .map(|x| SegmentText {
            id: x["id"].as_i64().unwrap(),
            text: s(&x["text"]).into(),
        })
        .collect()
}

fn options(v: &Value) -> BatchOptions {
    if let Some(name) = v.as_str() {
        return BatchOptions::preset(name).unwrap();
    }
    let u = |k: &str| v[k].as_u64().unwrap() as usize;
    BatchOptions {
        max_chars: u("maxChars"),
        max_segments: u("maxSegments"),
        context_lines: u("contextLines"),
        separator_cost: u("separatorCost"),
    }
}

#[test]
fn batches() {
    let f = json("batch.json");
    for (name, p) in f["presets"].as_object().unwrap() {
        assert_eq!(BatchOptions::preset(name).unwrap(), options(p), "{name}");
    }
    let ids = |v: &Value| arr(v).iter().map(|x| x.as_i64().unwrap()).collect::<Vec<_>>();
    for c in arr(&f["cases"]) {
        let got = batch(&segs(&c["segments"]), options(&c["options"]));
        let want: Vec<Batch> = arr(&c["batches"])
            .iter()
            .map(|b| Batch {
                ids: ids(&b["ids"]),
                chars: b["chars"].as_u64().unwrap() as usize,
                context_ids: ids(&b["contextIds"]),
            })
            .collect();
        assert_eq!(got, want, "{}", c["name"]);
    }
    for c in arr(&f["assemble"]) {
        let tr: HashMap<i64, String> = c["translated"]
            .as_object()
            .unwrap()
            .iter()
            .map(|(k, v)| (k.parse().unwrap(), s(v).to_string()))
            .collect();
        assert_eq!(assemble(&segs(&c["segments"]), &tr), strings(&c["texts"]));
    }
}

#[test]
fn llm_prompt_and_replies() {
    let f = json("llm.json");
    assert_eq!(s(&f["systemTemplate"]), llm::SYSTEM_TEMPLATE);
    for (k, v) in f["kinds"].as_object().unwrap() {
        assert_eq!(ContentKind::parse(k).unwrap().description(), s(v));
    }
    for c in arr(&f["prompts"]) {
        let kind = ContentKind::parse(s(&c["kind"])).unwrap();
        assert_eq!(
            system_prompt(kind, s(&c["source"]), s(&c["target"])),
            s(&c["system"]),
            "{c}"
        );
    }
    for c in arr(&f["userMessages"]) {
        assert_eq!(
            user_message(&strings(&c["texts"]), &strings(&c["context"])),
            s(&c["user"])
        );
    }
    for c in arr(&f["parseReply"]) {
        let got = parse_llm_reply(s(&c["reply"]), c["count"].as_u64().unwrap() as usize);
        match c.get("error").and_then(Value::as_str) {
            Some(e) => assert_eq!(got.map_err(|x| x.code()), Err(e), "{}", c["name"]),
            None => assert_eq!(got, Ok(strings(&c["texts"])), "{}", c["name"]),
        }
    }
}

#[test]
fn google_free() {
    let f = json("google-free.json");
    assert_eq!(s(&f["urlTemplate"]), google::URL_TEMPLATE);
    assert_eq!(s(&f["separator"]), google::SEPARATOR);
    for c in arr(&f["requests"]) {
        let r = google_request(&strings(&c["texts"]), s(&c["sl"]), s(&c["tl"]));
        let w = &c["request"];
        assert_eq!(r.method, s(&w["method"]));
        assert_eq!(r.url, s(&w["url"]));
        assert_eq!(r.content_type, s(&w["contentType"]));
        assert_eq!(r.body, s(&w["body"]));
    }
    for c in arr(&f["parse"]) {
        let got = google_parse(s(&c["body"]), c["count"].as_u64().unwrap() as usize);
        match c.get("error").and_then(Value::as_str) {
            Some(e) => assert_eq!(got.map_err(|x| x.code()), Err(e), "{}", c["name"]),
            None => {
                let g = got.unwrap();
                assert_eq!(g.texts, strings(&c["texts"]), "{}", c["name"]);
                assert_eq!(g.detected.as_deref(), c["detected"].as_str(), "{}", c["name"]);
            }
        }
    }
    for c in arr(&f["split"]) {
        assert_eq!(split_separated(s(&c["text"])), strings(&c["parts"]), "{c}");
    }
}

#[test]
fn cache_keys() {
    for c in arr(&json("cache-key.json")["cases"]) {
        let k = cache_key(
            s(&c["text"]),
            s(&c["source"]),
            s(&c["target"]),
            s(&c["engine"]),
            s(&c["model"]),
        );
        assert_eq!(k, s(&c["key"]), "{c}");
    }
}

#[test]
fn books() {
    let f = json("books.json");
    let blocks: Vec<BookBlock> = arr(&f["blocks"])
        .iter()
        .map(|b| BookBlock {
            index: b["index"].as_i64().unwrap(),
            tag: s(&b["tag"]).into(),
            text: s(&b["text"]).into(),
            html: s(&b["html"]).into(),
        })
        .collect();
    let got = book_segments(&blocks);
    let want = arr(&f["segments"]);
    assert_eq!(got.len(), want.len());
    for (g, w) in got.iter().zip(want) {
        assert_eq!(g.index, w["index"].as_i64().unwrap());
        if w["skip"].as_bool().unwrap() {
            assert!(g.segment.is_none(), "{w}");
        } else {
            assert_eq!(g.segment.as_ref().unwrap(), &segment_of(w), "{w}");
        }
    }
    for r in arr(&f["restore"]) {
        let g = got.iter().find(|x| x.index == r["index"].as_i64().unwrap()).unwrap();
        assert_eq!(
            restore(g.segment.as_ref().unwrap(), s(&r["translated"]), Format::Html),
            s(&r["html"])
        );
    }
    for w in arr(&f["window"]) {
        let done: HashSet<i64> = arr(&w["done"]).iter().map(|x| x.as_i64().unwrap()).collect();
        let got = ahead_window(
            &blocks,
            w["position"].as_i64().unwrap(),
            &done,
            w["k"].as_u64().unwrap() as usize,
        );
        let want: Vec<i64> = arr(&w["translate"]).iter().map(|x| x.as_i64().unwrap()).collect();
        assert_eq!(got, want, "{w}");
    }
}

#[test]
fn manga() {
    let f = json("manga.json");
    let n = |v: &Value| v.as_f64().unwrap();
    for c in arr(&f["pages"]) {
        let p = &c["page"];
        let page = Page {
            width: n(&p["width"]),
            height: n(&p["height"]),
            lines: arr(&p["lines"])
                .iter()
                .map(|l| OcrLine {
                    x: n(&l["x"]),
                    y: n(&l["y"]),
                    w: n(&l["w"]),
                    h: n(&l["h"]),
                    text: s(&l["text"]).into(),
                    confidence: n(&l["confidence"]),
                })
                .collect(),
        };
        let mode = ReadingMode::parse(s(&c["mode"])).unwrap();
        let got = balloons(&page, mode, n(&c["minConfidence"]), n(&c["gapFactor"]));
        let want = arr(&c["balloons"]);
        assert_eq!(got.len(), want.len(), "{}", c["name"]);
        for (g, w) in got.iter().zip(want) {
            assert_eq!(g.id as u64, w["id"].as_u64().unwrap(), "{}", c["name"]);
            assert_eq!(g.text, s(&w["text"]), "{}", c["name"]);
            assert_eq!(g.vertical, w["vertical"].as_bool().unwrap(), "{}", c["name"]);
            let lines: Vec<usize> = arr(&w["lines"]).iter().map(|x| x.as_u64().unwrap() as usize).collect();
            assert_eq!(g.lines, lines, "{}", c["name"]);
            for (a, b) in [(g.x, &w["x"]), (g.y, &w["y"]), (g.w, &w["w"]), (g.h, &w["h"])] {
                assert!(close(a, n(b)), "{} {a} {b}", c["name"]);
            }
        }
    }
    for c in arr(&f["fit"]) {
        let input = FitInput {
            width: n(&c["width"]),
            height: n(&c["height"]),
            text: s(&c["text"]).into(),
            char_width_ratio: n(&c["charWidthRatio"]),
            line_height: n(&c["lineHeight"]),
            padding: n(&c["padding"]),
            min_size: c["minSize"].as_i64().unwrap(),
            max_size: c["maxSize"].as_i64().unwrap(),
        };
        let r = &c["result"];
        let want = FitResult {
            font_size: r["fontSize"].as_i64().unwrap(),
            lines: strings(&r["lines"]),
            overflow: r["overflow"].as_bool().unwrap(),
            rtl: r["rtl"].as_bool().unwrap(),
        };
        assert_eq!(fit_text(&input), want, "{c}");
    }
}

fn headers_map(h: &[(String, String)]) -> Value {
    Value::Object(h.iter().map(|(k, v)| (k.clone(), Value::String(v.clone()))).collect())
}

#[test]
fn providers() {
    let f = json("providers.json");
    assert_eq!(s(&f["deeplFreeBaseUrl"]), providers::DEEPL_FREE_BASE_URL);
    let list = arr(&f["providers"]);
    assert_eq!(list.len(), PROVIDERS.len());
    for (j, p) in list.iter().zip(PROVIDERS) {
        assert_eq!(s(&j["id"]), p.id);
        assert_eq!(s(&j["name"]), p.name);
        assert_eq!(s(&j["mode"]), p.mode);
        assert_eq!(s(&j["family"]), p.family.as_str());
        assert_eq!(s(&j["baseUrl"]), p.base_url);
        assert_eq!(j["baseUrlEditable"].as_bool().unwrap(), p.base_url_editable);
        assert_eq!(s(&j["key"]), p.key.as_str());
        assert_eq!(s(&j["defaultModel"]), p.default_model);
        assert_eq!(j["modelsPath"].as_str(), p.models_path);
        assert_eq!(j["jsonMode"].as_bool().unwrap(), p.json_mode);
        assert_eq!(j["freeTier"].as_bool().unwrap(), p.free_tier);
        assert_eq!(j["keyUrl"].as_str(), p.key_url);
        assert_eq!(s(&j["batch"]), p.batch);
    }
    for c in arr(&f["requests"]) {
        let p = provider(s(&c["provider"])).unwrap();
        let r = llm_request(
            p,
            s(&c["baseUrl"]),
            s(&c["model"]),
            s(&c["key"]),
            s(&c["system"]),
            s(&c["user"]),
        )
        .unwrap();
        let w = &c["request"];
        assert_eq!(r.method, s(&w["method"]), "{c}");
        assert_eq!(r.url, s(&w["url"]), "{c}");
        assert_eq!(headers_map(&r.headers), w["headers"], "{c}");
        assert_eq!(r.body, w["body"], "{c}");
    }
    for c in arr(&f["deeplRequests"]) {
        let r = deepl_request(s(&c["key"]), &strings(&c["texts"]), s(&c["source"]), s(&c["target"])).unwrap();
        let w = &c["request"];
        assert_eq!(r.url, s(&w["url"]), "{c}");
        assert_eq!(headers_map(&r.headers), w["headers"], "{c}");
        assert_eq!(r.body, w["body"], "{c}");
    }
    for c in arr(&f["extract"]) {
        let fam = Family::parse(s(&c["family"])).unwrap();
        let got = extract_reply(fam, &c["response"]);
        let want = match &c["result"] {
            Value::Null => None,
            Value::String(t) => Some(Extracted::Text(t.clone())),
            v => Some(Extracted::Texts(strings(v))),
        };
        assert_eq!(got, want, "{c}");
    }
}

#[test]
fn backup_settings() {
    let f = json("backup-keys.json");
    let keys = arr(&f["keys"]);
    assert_eq!(keys.len(), SETTINGS.len());
    for (j, k) in keys.iter().zip(SETTINGS) {
        assert_eq!(s(&j["key"]), k.key);
        let d = &j["default"];
        match k.kind {
            settings::SettingType::Bool(b) => assert_eq!(d.as_bool(), Some(b)),
            settings::SettingType::Int { min, max, default } => {
                assert_eq!(
                    (j["min"].as_i64(), j["max"].as_i64(), d.as_i64()),
                    (Some(min), Some(max), Some(default))
                )
            }
            settings::SettingType::Double {
                min,
                max,
                step,
                default,
            } => {
                assert!(close(j["min"].as_f64().unwrap(), min) && close(j["max"].as_f64().unwrap(), max));
                assert!(close(j["step"].as_f64().unwrap(), step) && close(d.as_f64().unwrap(), default));
            }
            settings::SettingType::Enum { values, default } => {
                assert_eq!(
                    strings(&j["values"]),
                    values.iter().map(|x| x.to_string()).collect::<Vec<_>>()
                );
                assert_eq!(s(d), default);
            }
            settings::SettingType::Text { default } => assert_eq!(s(d), default),
        }
    }
    let val = |v: &Value| match v {
        Value::Bool(b) => SettingValue::Bool(*b),
        Value::Number(n) if n.is_i64() => SettingValue::Int(n.as_i64().unwrap()),
        Value::Number(n) => SettingValue::Double(n.as_f64().unwrap()),
        Value::String(t) => SettingValue::String(t.clone()),
        _ => SettingValue::String(String::new()),
    };
    for c in arr(&f["normalize"]) {
        let got = normalize_setting(s(&c["key"]), &val(&c["value"]), &val(&c["current"]));
        if c.get("skip").and_then(Value::as_bool) == Some(true) {
            assert!(got.is_none(), "{c}");
            continue;
        }
        match (got.unwrap(), val(&c["result"])) {
            (SettingValue::Double(a), SettingValue::Double(b)) => assert!(close(a, b), "{c}"),
            (a, b) => assert_eq!(a, b, "{c}"),
        }
    }
}
