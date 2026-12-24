//! `contracts/fixtures/library/cases.json`: the pinned-first sort, media category sections and the restore rules.

use serde_json::Value;
use yorin_db::library_pins::{pinned_first, restored_pinned_at, restored_section, section, shows_in};

fn cases() -> Value {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/library/cases.json"
    );
    serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
}

fn opt_str(v: &Value) -> Option<&str> {
    v.as_str()
}

#[test]
fn pinned_first_cases() {
    for case in cases()["pinnedFirst"].as_array().unwrap() {
        let items: Vec<(String, i64)> = case["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| (i["id"].as_str().unwrap().to_string(), i["pinnedAt"].as_i64().unwrap()))
            .collect();
        let out: Vec<String> = pinned_first(items, |i| i.1).into_iter().map(|i| i.0).collect();
        let expect: Vec<String> = serde_json::from_value(case["expect"].clone()).unwrap();
        assert_eq!(out, expect, "{}", case["name"]);
    }
}

#[test]
fn section_cases() {
    for pair in cases()["section"].as_array().unwrap() {
        assert_eq!(section(opt_str(&pair[0])), opt_str(&pair[1]), "{}", pair[0]);
    }
}

#[test]
fn categories_in_cases() {
    for case in cases()["categoriesIn"].as_array().unwrap() {
        let categories = case["categories"].as_array().unwrap();
        for library in ["anime", "movies"] {
            let names: Vec<&str> = categories
                .iter()
                .filter(|c| shows_in(opt_str(&c["section"]), library))
                .map(|c| c["name"].as_str().unwrap())
                .collect();
            let expect: Vec<&str> = case["expect"][library]
                .as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_str().unwrap())
                .collect();
            assert_eq!(names, expect, "{} {library}", case["name"]);
        }
    }
}

#[test]
fn restore_cases() {
    let cases = cases();
    for case in cases["restorePinnedAt"].as_array().unwrap() {
        let out = restored_pinned_at(case["local"].as_i64(), case["backup"].as_i64().unwrap());
        assert_eq!(out, case["expect"].as_i64().unwrap(), "{}", case["name"]);
    }
    for case in cases["restoreSection"].as_array().unwrap() {
        let out = restored_section(
            opt_str(&case["local"]),
            case["isNew"].as_bool().unwrap(),
            opt_str(&case["backup"]),
        );
        assert_eq!(out, opt_str(&case["expect"]), "{}", case["name"]);
    }
}
