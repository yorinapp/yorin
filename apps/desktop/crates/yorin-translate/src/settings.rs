//! Translation settings in backups (`translation.*` in `ShioriExtras` field 5). README, "Backup".

use crate::languages::{language, AUTO};
use crate::providers::PROVIDERS;
use crate::text::{len, trim};

/// A backed-up setting value, as `ShioriExtras.Setting` carries it.
#[derive(Debug, Clone, PartialEq)]
pub enum SettingValue {
    Bool(bool),
    Int(i64),
    Double(f64),
    String(String),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum SettingType {
    Bool(bool),
    Int {
        min: i64,
        max: i64,
        default: i64,
    },
    Double {
        min: f64,
        max: f64,
        step: f64,
        default: f64,
    },
    Enum {
        values: &'static [&'static str],
        default: &'static str,
    },
    /// Free text with a rule (`check`) and a default.
    Text {
        default: &'static str,
    },
}

pub struct SettingKey {
    pub key: &'static str,
    pub kind: SettingType,
}

pub const SETTINGS: &[SettingKey] = &[
    SettingKey {
        key: "translation.mode",
        kind: SettingType::Enum {
            values: &["online", "device", "key"],
            default: "online",
        },
    },
    SettingKey {
        key: "translation.source",
        kind: SettingType::Text { default: "auto" },
    },
    SettingKey {
        key: "translation.target",
        kind: SettingType::Text { default: "" },
    },
    SettingKey {
        key: "translation.provider",
        kind: SettingType::Text { default: "openai" },
    },
    SettingKey {
        key: "translation.model",
        kind: SettingType::Text { default: "" },
    },
    SettingKey {
        key: "translation.baseUrl",
        kind: SettingType::Text { default: "" },
    },
    SettingKey {
        key: "translation.deviceModel",
        kind: SettingType::Text { default: "" },
    },
    SettingKey {
        key: "translation.subtitles.selectWhenReady",
        kind: SettingType::Bool(true),
    },
    SettingKey {
        key: "translation.subtitles.saveWithDownloads",
        kind: SettingType::Bool(true),
    },
    SettingKey {
        key: "translation.books.show",
        kind: SettingType::Enum {
            values: &["translated", "original", "both"],
            default: "translated",
        },
    },
    SettingKey {
        key: "translation.books.ahead",
        kind: SettingType::Int {
            min: 1,
            max: 10,
            default: 3,
        },
    },
    SettingKey {
        key: "translation.manga.ocr",
        kind: SettingType::Enum {
            values: &["fast", "accurate"],
            default: "accurate",
        },
    },
    SettingKey {
        key: "translation.manga.minConfidence",
        kind: SettingType::Double {
            min: 0.0,
            max: 1.0,
            step: 0.05,
            default: 0.5,
        },
    },
    SettingKey {
        key: "translation.manga.font",
        kind: SettingType::Text { default: "" },
    },
    SettingKey {
        key: "translation.manga.textCase",
        kind: SettingType::Enum {
            values: &["auto", "upper", "normal"],
            default: "auto",
        },
    },
    SettingKey {
        key: "translation.manga.ahead",
        kind: SettingType::Int {
            min: 0,
            max: 5,
            default: 2,
        },
    },
    SettingKey {
        key: "translation.manga.showOriginal",
        kind: SettingType::Bool(false),
    },
];

pub fn setting(key: &str) -> Option<&'static SettingKey> {
    SETTINGS.iter().find(|s| s.key == key)
}

fn text_ok(key: &str, v: &str) -> bool {
    match key {
        "translation.source" => v == AUTO || language(v).is_some(),
        "translation.target" => v.is_empty() || language(v).is_some(),
        "translation.provider" => PROVIDERS.iter().any(|p| p.mode == "key" && p.id == v),
        "translation.baseUrl" => {
            let l = v.to_lowercase();
            v.is_empty() || ((l.starts_with("http://") || l.starts_with("https://")) && len(v) <= 500)
        }
        "translation.manga.font" => len(v) <= 100,
        _ => len(v) <= 200,
    }
}

/// The value to apply after a restore; `None` when the key isn't a translation setting (skip it).
pub fn normalize_setting(key: &str, value: &SettingValue, current: &SettingValue) -> Option<SettingValue> {
    let s = setting(key)?;
    let keep = || current.clone();
    Some(match (s.kind, value) {
        (SettingType::Bool(_), SettingValue::Bool(b)) => SettingValue::Bool(*b),
        (SettingType::Int { min, max, .. }, SettingValue::Int(i)) => SettingValue::Int((*i).clamp(min, max)),
        (SettingType::Double { min, max, step, .. }, SettingValue::Double(_) | SettingValue::Int(_)) => {
            let v = match value {
                SettingValue::Double(d) => *d,
                SettingValue::Int(i) => *i as f64,
                _ => unreachable!(),
            };
            let v = v.clamp(min, max);
            SettingValue::Double(min + ((v - min) / step + 0.5).floor() * step)
        }
        (SettingType::Enum { values, .. }, SettingValue::String(v)) => {
            let v = trim(v);
            if values.contains(&v) {
                SettingValue::String(v.to_string())
            } else {
                keep()
            }
        }
        (SettingType::Text { .. }, SettingValue::String(v)) => {
            let v = trim(v);
            if text_ok(key, v) {
                SettingValue::String(v.to_string())
            } else {
                keep()
            }
        }
        _ => keep(),
    })
}
