//! The library row's `pinned_at` and the media category row's `section` (`contracts/fixtures/library/README.md`,
//! "Sync"; cases `syncPinnedAt`, `syncSection`, `rowFields`). Same rules as iOS `CloudLibraryFields` and Android
//! `LibraryPins`.

use serde_json::{json, Map, Value};
use yorin_db::library_pins;

pub const PINNED_AT: &str = "pinned_at";
pub const SECTION: &str = "section";

/// What a library row says about the pin: `pinned_at` for a favorite, else 0.
pub fn pinned_at_value(pinned_at: i64, favorite: bool) -> Value {
    json!(if favorite {
        library_pins::pinned_at(pinned_at)
    } else {
        0
    })
}

/// What a media category row says about its library: `anime`, `movies` or `""` (shared).
pub fn section_value(section: Option<&str>) -> Value {
    json!(library_pins::section(section).unwrap_or(""))
}

/// The pin after applying a winning library row: the row's value when it has the field (a JSON number; anything
/// else or a negative is 0), the local one when it doesn't; never pinned when the row is out of the library.
pub fn pinned_at(data: &Map<String, Value>, local: Option<i64>, favorite: bool) -> i64 {
    if !favorite {
        return 0;
    }
    match data.get(PINNED_AT) {
        None => library_pins::pinned_at(local.unwrap_or(0)),
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().filter(|f| f.is_finite() && *f < 9.2e18).map(|f| f as i64))
            .map(library_pins::pinned_at)
            .unwrap_or(0),
        Some(_) => 0,
    }
}

/// A media category's section after applying a winning category row: the row's when it has the field, else the
/// local one.
pub fn section(data: &Map<String, Value>, local: Option<&str>) -> Option<&'static str> {
    match data.get(SECTION) {
        None => library_pins::section(local),
        Some(v) => library_pins::section(v.as_str()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cases() -> Value {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/library/cases.json"
        );
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    #[test]
    fn sync_pinned_at_cases() {
        for case in cases()["syncPinnedAt"].as_array().unwrap() {
            let out = pinned_at(
                case["data"].as_object().unwrap(),
                case["local"].as_i64(),
                case["favorite"].as_bool().unwrap(),
            );
            assert_eq!(out, case["expect"].as_i64().unwrap(), "{}", case["name"]);
        }
    }

    #[test]
    fn sync_section_cases() {
        for case in cases()["syncSection"].as_array().unwrap() {
            let out = section(case["data"].as_object().unwrap(), case["local"].as_str());
            assert_eq!(out, case["expect"].as_str(), "{}", case["name"]);
        }
    }

    #[test]
    fn row_field_cases() {
        for case in cases()["rowFields"].as_array().unwrap() {
            let expect = case["expect"].as_object().unwrap();
            if let Some(pin) = case["pinnedAt"].as_i64() {
                let favorite = case["favorite"].as_bool().unwrap_or(true);
                assert_eq!(expect[PINNED_AT], pinned_at_value(pin, favorite), "{}", case["name"]);
            } else {
                assert_eq!(
                    expect[SECTION],
                    section_value(case["section"].as_str()),
                    "{}",
                    case["name"]
                );
            }
        }
    }
}
