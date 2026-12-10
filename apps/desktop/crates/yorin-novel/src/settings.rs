//! Plugin settings (`pluginSettings`): the declared list in declared order and the saved record format.
//! Contract: `shared/novel-runtime/README.md`, "Plugin settings".

use serde_json::{json, Value};

/// One declared setting.
#[derive(Debug, Clone, PartialEq)]
pub struct Declared {
    pub key: String,
    pub label: String,
    /// `Text`, `Switch`, `Select` or `CheckboxGroup`; any other type is `Text`.
    pub kind: String,
    /// `(label, value)` pairs of `Select` and `CheckboxGroup`.
    pub options: Vec<(String, String)>,
    /// The declared `value`.
    pub default: Value,
}

/// The settings of a `describe().pluginSettings` object, in declared order.
pub fn declared(plugin_settings: &Value) -> Vec<Declared> {
    let Some(map) = plugin_settings.as_object() else {
        return Vec::new();
    };
    map.iter()
        .filter(|(_, v)| v.is_object())
        .map(|(key, v)| {
            let kind = match v["type"].as_str() {
                Some(k @ ("Text" | "Switch" | "Select" | "CheckboxGroup")) => k.to_string(),
                _ => "Text".to_string(),
            };
            let text = |v: &Value| match v {
                Value::String(s) => s.clone(),
                Value::Null => String::new(),
                other => other.to_string(),
            };
            let options = v["options"]
                .as_array()
                .map(|list| list.iter().map(|o| (text(&o["label"]), text(&o["value"]))).collect())
                .unwrap_or_default();
            Declared {
                key: key.clone(),
                label: v["label"].as_str().map_or_else(|| key.clone(), str::to_string),
                kind,
                options,
                default: v["value"].clone(),
            }
        })
        .collect()
}

/// The stored record for a saved value: `{"created": <ISO date>, "value": value}`.
pub fn record(value: &Value, now_ms: i64) -> Value {
    let created = chrono::DateTime::from_timestamp_millis(now_ms)
        .unwrap_or_default()
        .format("%Y-%m-%dT%H:%M:%S%.3fZ")
        .to_string();
    json!({ "created": created, "value": value })
}

/// The value inside a stored record, or `None` for text that is no record.
pub fn saved_value(stored: &str) -> Option<Value> {
    let record: Value = serde_json::from_str(stored).ok()?;
    record.as_object()?.get("value").cloned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lists_in_declared_order_and_defaults_unknown_types_to_text() {
        let settings = json!({
            "b": { "value": 1, "label": "B", "type": "Mystery" },
            "a": { "value": "x", "label": "A", "type": "Select", "options": [{ "label": "One", "value": "1" }] },
        });
        let list = declared(&settings);
        assert_eq!(list.iter().map(|d| d.key.as_str()).collect::<Vec<_>>(), ["b", "a"]);
        assert_eq!(list[0].kind, "Text");
        assert_eq!(list[1].options, [("One".to_string(), "1".to_string())]);
        assert!(declared(&json!({})).is_empty());
        assert!(declared(&Value::Null).is_empty());
    }

    #[test]
    fn records_round_trip() {
        let r = record(&json!(true), 1_796_688_000_000);
        assert_eq!(r["created"], "2026-12-08T00:00:00.000Z");
        assert_eq!(saved_value(&r.to_string()), Some(json!(true)));
        assert_eq!(saved_value("nope"), None);
    }
}
