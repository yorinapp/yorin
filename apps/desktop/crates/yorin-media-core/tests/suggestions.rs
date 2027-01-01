//! `contracts/fixtures/suggestions/cases.json` (iOS `SuggestionsTests`, Android `SuggestionsTest` and Flutter
//! `suggestions_cases_test.dart` run the same cases).

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;

use serde_json::{json, Value};
use yorin_media_core::suggestions::{self as s, AniListCandidate, Provider, Recommendation, Row, SourceEntry};

fn fixture() -> Value {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../../contracts/fixtures/suggestions/cases.json");
    serde_json::from_slice(&std::fs::read(&path).expect("suggestions/cases.json")).unwrap()
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array()
        .map(|a| a.iter().filter_map(|x| x.as_str().map(str::to_string)).collect())
        .unwrap_or_default()
}

fn cases<'a>(f: &'a Value, section: &str) -> &'a Vec<Value> {
    let list = f[section].as_array().unwrap_or_else(|| panic!("{section}"));
    assert!(!list.is_empty(), "{section} has cases");
    list
}

fn text(v: &Value) -> String {
    v.as_str().unwrap_or_default().to_string()
}

#[test]
fn constants_match_the_fixture() {
    let f = fixture();
    let l = &f["limits"];
    assert_eq!(l["maxSearches"].as_u64(), Some(s::MAX_SEARCHES as u64));
    assert_eq!(l["maxConcurrent"].as_u64(), Some(s::MAX_CONCURRENT as u64));
    assert_eq!(l["rowCap"].as_u64(), Some(s::ROW_CAP as u64));
    assert_eq!(l["fullCap"].as_u64(), Some(s::FULL_CAP as u64));
    assert_eq!(l["fullPages"].as_u64(), Some(u64::from(s::FULL_PAGES)));
    assert_eq!(l["anilistThreshold"].as_f64(), Some(s::ANILIST_THRESHOLD));
    assert_eq!(l["agreeBonus"].as_i64(), Some(s::AGREE_BONUS));
    assert_eq!(l["rankWeightTop"].as_i64(), Some(s::RANK_WEIGHT_TOP));
    assert_eq!(
        strings(&f["stopwords"]),
        s::STOPWORDS.iter().map(|w| w.to_string()).collect::<Vec<_>>()
    );
}

#[test]
fn keywords() {
    let f = fixture();
    for c in cases(&f, "keywords") {
        let got = s::keywords(c["title"].as_str().unwrap_or_default(), &strings(&c["altTitles"]));
        assert_eq!(got, strings(&c["expect"]), "{}", c["name"]);
    }
}

fn entry(v: &Value) -> SourceEntry {
    SourceEntry {
        url: text(&v["url"]),
        title: text(&v["title"]),
    }
}

#[test]
fn merge_source_results() {
    let f = fixture();
    for c in cases(&f, "sourceMerge") {
        let searches: Vec<Vec<SourceEntry>> = c["searches"]
            .as_array()
            .unwrap()
            .iter()
            .map(|list| list.as_array().unwrap().iter().map(entry).collect())
            .collect();
        let library: HashSet<String> = strings(&c["library"]).into_iter().collect();
        let cap = cap_of(c);
        let got: Vec<Value> = s::merge_source_results(&entry(&c["self"]), &searches, &library, cap)
            .into_iter()
            .map(|r| json!({ "url": r.url, "title": r.title, "hits": r.hits, "inLibrary": r.in_library }))
            .collect();
        assert_eq!(Value::Array(got), c["expect"], "{}", c["name"]);
    }
}

/// A case with `"cap": "full"` is the full list.
fn cap_of(case: &Value) -> usize {
    if case["cap"] == "full" {
        s::FULL_CAP
    } else {
        s::ROW_CAP
    }
}

#[test]
fn full_search_pages() {
    let page = |urls: &[&str]| {
        Some(
            urls.iter()
                .map(|u| SourceEntry {
                    url: u.to_string(),
                    title: u.to_string(),
                })
                .collect::<Vec<_>>(),
        )
    };
    let mut full = s::FullSearch::new(vec!["a".into(), "b".into()]);
    assert_eq!(full.next_page().map(|(p, q)| (p, q.len())), Some((1, 2)));
    assert!(full.add_page(vec![(0, page(&["1"])), (1, page(&["2"]))]));
    // A repeated page ends its query; the other one goes on.
    assert!(full.add_page(vec![(0, page(&["3"])), (1, page(&["2"]))]));
    assert_eq!(full.next_page(), Some((3, vec![(0, "a".to_string())])));
    // Nothing answered: the page is asked again.
    assert!(!full.add_page(vec![(0, None)]));
    assert_eq!(full.next_page().map(|(p, _)| p), Some(3));
    for n in 3..=s::FULL_PAGES {
        assert!(full.add_page(vec![(0, page(&[&format!("p{n}")]))]));
    }
    assert_eq!(full.next_page(), None);

    let mut empty = s::FullSearch::new(vec!["a".into()]);
    assert!(empty.add_page(vec![(0, page(&[]))]));
    assert_eq!(empty.next_page(), None);
}

#[test]
fn match_anilist() {
    let f = fixture();
    for c in cases(&f, "anilistMatch") {
        let candidates: Vec<AniListCandidate> = c["candidates"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| AniListCandidate {
                id: v["id"].as_i64().unwrap_or(0),
                id_mal: v["idMal"].as_i64(),
                romaji: v["romaji"].as_str().map(str::to_string),
                english: v["english"].as_str().map(str::to_string),
                native: v["native"].as_str().map(str::to_string),
                synonyms: strings(&v["synonyms"]),
            })
            .collect();
        let got = s::match_anilist(
            &candidates,
            c["title"].as_str().unwrap_or_default(),
            &strings(&c["synonyms"]),
        );
        let want = &c["expect"];
        if want.is_null() {
            assert!(got.is_none(), "{} has no match", c["name"]);
        } else {
            let m = got.unwrap_or_else(|| panic!("{} matches", c["name"]));
            assert_eq!(Some(m.id), want["id"].as_i64(), "{}", c["name"]);
            assert_eq!(m.id_mal, want["idMal"].as_i64(), "{}", c["name"]);
            assert!(
                (m.score - want["score"].as_f64().unwrap()).abs() < 0.001,
                "{} score {}",
                c["name"],
                m.score
            );
        }
    }
}

#[test]
fn merge_recommendations() {
    let f = fixture();
    for c in cases(&f, "recommendations") {
        let mut providers: HashMap<Provider, Vec<Recommendation>> = HashMap::new();
        for p in Provider::ALL {
            if let Some(list) = c["providers"][p.key()].as_array() {
                let items = list
                    .iter()
                    .map(|v| Recommendation {
                        id: v["id"].as_i64().unwrap_or(0),
                        mal_id: v["malId"].as_i64(),
                        title: text(&v["title"]),
                        alt_titles: strings(&v["altTitles"]),
                        cover: v["cover"].as_str().map(str::to_string),
                        rating: v["rating"].as_i64(),
                    })
                    .collect();
                providers.insert(p, items);
            }
        }
        let got: Vec<Value> = s::merge_recommendations(&providers, cap_of(c))
            .into_iter()
            .map(|m| {
                json!({
                    "title": m.title,
                    "anilistId": m.id(Provider::AniList),
                    "mangaupdatesId": m.id(Provider::MangaUpdates),
                    "malId": m.mal_id,
                    "cover": m.cover,
                    "providers": m.providers.iter().map(|p| p.key()).collect::<Vec<_>>(),
                    "score": m.score,
                })
            })
            .collect();
        assert_eq!(Value::Array(got), c["expect"], "{}", c["name"]);
    }
}

#[test]
fn cache_keys_and_freshness() {
    let f = fixture();
    for c in cases(&f, "cacheKeys") {
        let got = if c["row"] == "recommended" {
            s::recommended_cache_key(
                c["kind"].as_str().unwrap_or_default(),
                c["anilistId"].as_i64(),
                c["malId"].as_i64(),
                c["mangaupdatesId"].as_i64(),
            )
        } else {
            Some(s::source_cache_key(&text(&c["sourceId"]), &text(&c["url"])))
        };
        assert_eq!(got.as_deref(), c["expect"].as_str(), "{}", c["name"]);
    }
    for c in cases(&f, "cacheFreshness") {
        let row = if c["row"] == "recommended" {
            Row::Recommended
        } else {
            Row::Source
        };
        let ttl = s::ttl(row, c["empty"].as_bool().unwrap_or(false));
        assert_eq!(Some(ttl), c["expect"]["ttlSeconds"].as_i64(), "{}", c["name"]);
        let fresh = s::is_fresh(c["storedAt"].as_i64().unwrap(), c["now"].as_i64().unwrap(), ttl);
        assert_eq!(Some(fresh), c["expect"]["fresh"].as_bool(), "{}", c["name"]);
    }
}
