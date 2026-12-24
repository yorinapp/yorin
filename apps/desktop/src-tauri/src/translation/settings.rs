//! Translation settings: the contract's `translation.*` keys (`contracts/fixtures/translation/backup-keys.json`),
//! kept in `<app data>/translation.json`, normalised by `yorin_translate::normalize_setting`, written to and read
//! from backups under the same keys. API keys are not here (they live in the OS keyring).

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Mutex;

use serde::{Deserialize, Serialize};
use specta::Type;
use yorin_translate::settings::{setting, SettingType, SETTINGS};
use yorin_translate::{normalize_setting, SettingValue};

/// Every backed-up key, typed for the web view.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct TranslationSettings {
    /// `online`, `device` or `key`.
    pub mode: String,
    /// `auto` or a language code.
    pub source: String,
    /// `""` is the app language.
    pub target: String,
    pub provider: String,
    pub model: String,
    pub base_url: String,
    pub device_model: String,
    pub subtitles_select_when_ready: bool,
    pub subtitles_save_with_downloads: bool,
    pub books_show: String,
    pub books_ahead: i32,
    pub manga_ocr: String,
    pub manga_min_confidence: f64,
    pub manga_font: String,
    pub manga_text_case: String,
    pub manga_ahead: i32,
    pub manga_show_original: bool,
}

fn default_value(k: &SettingType) -> SettingValue {
    match *k {
        SettingType::Bool(d) => SettingValue::Bool(d),
        SettingType::Int { default, .. } => SettingValue::Int(default),
        SettingType::Double { default, .. } => SettingValue::Double(default),
        SettingType::Enum { default, .. } | SettingType::Text { default } => SettingValue::String(default.into()),
    }
}

fn json_of(v: &SettingValue) -> serde_json::Value {
    match v {
        SettingValue::Bool(b) => (*b).into(),
        SettingValue::Int(i) => (*i).into(),
        SettingValue::Double(d) => (*d).into(),
        SettingValue::String(s) => s.clone().into(),
    }
}

/// What a stored JSON value is, as the key's type reads it (a wrong type is "not there").
fn value_of(kind: &SettingType, v: &serde_json::Value) -> Option<SettingValue> {
    match kind {
        SettingType::Bool(_) => v.as_bool().map(SettingValue::Bool),
        SettingType::Int { .. } => v.as_i64().map(SettingValue::Int),
        SettingType::Double { .. } => v.as_f64().map(SettingValue::Double),
        SettingType::Enum { .. } | SettingType::Text { .. } => v.as_str().map(|s| SettingValue::String(s.into())),
    }
}

pub struct Store {
    path: PathBuf,
    map: Mutex<BTreeMap<String, serde_json::Value>>,
}

impl Store {
    pub fn load(path: PathBuf) -> Self {
        let map = std::fs::read_to_string(&path)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();
        Self {
            path,
            map: Mutex::new(map),
        }
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, BTreeMap<String, serde_json::Value>> {
        self.map.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn get(map: &BTreeMap<String, serde_json::Value>, key: &str) -> SettingValue {
        let kind = &setting(key).expect("known key").kind;
        map.get(key)
            .and_then(|v| value_of(kind, v))
            .and_then(|v| normalize_setting(key, &v, &default_value(kind)))
            .unwrap_or_else(|| default_value(kind))
    }

    pub fn all(&self) -> TranslationSettings {
        let m = self.lock();
        let s = |k: &str| match Self::get(&m, k) {
            SettingValue::String(s) => s,
            _ => String::new(),
        };
        let b = |k: &str| matches!(Self::get(&m, k), SettingValue::Bool(true));
        let i = |k: &str| match Self::get(&m, k) {
            SettingValue::Int(i) => i as i32,
            _ => 0,
        };
        let d = |k: &str| match Self::get(&m, k) {
            SettingValue::Double(d) => d,
            _ => 0.0,
        };
        TranslationSettings {
            mode: s("translation.mode"),
            source: s("translation.source"),
            target: s("translation.target"),
            provider: s("translation.provider"),
            model: s("translation.model"),
            base_url: s("translation.baseUrl"),
            device_model: Self::known_device_model(s("translation.deviceModel")),
            subtitles_select_when_ready: b("translation.subtitles.selectWhenReady"),
            subtitles_save_with_downloads: b("translation.subtitles.saveWithDownloads"),
            books_show: s("translation.books.show"),
            books_ahead: i("translation.books.ahead"),
            manga_ocr: s("translation.manga.ocr"),
            manga_min_confidence: d("translation.manga.minConfidence"),
            manga_font: s("translation.manga.font"),
            manga_text_case: s("translation.manga.textCase"),
            manga_ahead: i("translation.manga.ahead"),
            manga_show_original: b("translation.manga.showOriginal"),
        }
    }

    /// An AI model id that left the catalogue (the 270M and 0.6B models) is "" again, so the engine falls back to the
    /// language models instead of asking for a file that cannot be downloaded.
    fn known_device_model(id: String) -> String {
        let ai_like = id.starts_with("gemma-") || id.starts_with("qwen");
        if ai_like && yorin_llm::find(&id).is_none() {
            String::new()
        } else {
            id
        }
    }

    /// Applies one value (normalised against what is there) without saving. `false` for an unknown key.
    fn apply(map: &mut BTreeMap<String, serde_json::Value>, key: &str, value: &SettingValue) -> bool {
        let Some(k) = setting(key) else { return false };
        let current = Self::get(map, key);
        let Some(v) = normalize_setting(key, value, &current) else {
            return false;
        };
        let _ = k;
        map.insert(key.to_string(), json_of(&v));
        true
    }

    pub fn set_all(&self, s: &TranslationSettings) -> TranslationSettings {
        {
            let mut m = self.lock();
            let pairs: Vec<(&str, SettingValue)> = vec![
                ("translation.mode", SettingValue::String(s.mode.clone())),
                ("translation.source", SettingValue::String(s.source.clone())),
                ("translation.target", SettingValue::String(s.target.clone())),
                ("translation.provider", SettingValue::String(s.provider.clone())),
                ("translation.model", SettingValue::String(s.model.clone())),
                ("translation.baseUrl", SettingValue::String(s.base_url.clone())),
                ("translation.deviceModel", SettingValue::String(s.device_model.clone())),
                (
                    "translation.subtitles.selectWhenReady",
                    SettingValue::Bool(s.subtitles_select_when_ready),
                ),
                (
                    "translation.subtitles.saveWithDownloads",
                    SettingValue::Bool(s.subtitles_save_with_downloads),
                ),
                ("translation.books.show", SettingValue::String(s.books_show.clone())),
                ("translation.books.ahead", SettingValue::Int(s.books_ahead.into())),
                ("translation.manga.ocr", SettingValue::String(s.manga_ocr.clone())),
                (
                    "translation.manga.minConfidence",
                    SettingValue::Double(s.manga_min_confidence),
                ),
                ("translation.manga.font", SettingValue::String(s.manga_font.clone())),
                (
                    "translation.manga.textCase",
                    SettingValue::String(s.manga_text_case.clone()),
                ),
                ("translation.manga.ahead", SettingValue::Int(s.manga_ahead.into())),
                (
                    "translation.manga.showOriginal",
                    SettingValue::Bool(s.manga_show_original),
                ),
            ];
            for (k, v) in &pairs {
                Self::apply(&mut m, k, v);
            }
        }
        self.save();
        self.all()
    }

    fn save(&self) {
        let text = serde_json::to_string_pretty(&*self.lock()).unwrap_or_default();
        let tmp = self.path.with_extension("json.tmp");
        if std::fs::write(&tmp, text).is_ok() {
            let _ = std::fs::rename(tmp, &self.path);
        }
    }

    /// Every key as a backup writes it.
    pub fn export(&self) -> Vec<yorin_backup::BackupSetting> {
        let m = self.lock();
        SETTINGS
            .iter()
            .map(|k| {
                let v = match Self::get(&m, k.key) {
                    SettingValue::Bool(b) => yorin_backup::SettingValue::Bool(b),
                    SettingValue::Int(i) => yorin_backup::SettingValue::Int(i),
                    SettingValue::Double(d) => yorin_backup::SettingValue::Double(d),
                    SettingValue::String(s) => yorin_backup::SettingValue::String(s),
                };
                yorin_backup::BackupSetting::new(k.key.to_string(), v)
            })
            .collect()
    }

    /// The `translation.*` keys of a restored backup: unknown keys are skipped, wrong types and out-of-range values
    /// keep the current value. `true` when something changed.
    pub fn restore(&self, settings: &[yorin_backup::RestoredSetting]) -> bool {
        let mut changed = false;
        {
            let mut m = self.lock();
            for s in settings.iter().filter(|s| s.key.starts_with("translation.")) {
                let value = match s.value_type.as_str() {
                    "string" => s.string_value.clone().map(SettingValue::String),
                    "bool" => s.bool_value.map(SettingValue::Bool),
                    "sint64" => s.int_value.map(SettingValue::Int),
                    "double" => s.double_value.filter(|v| v.is_finite()).map(SettingValue::Double),
                    _ => None,
                };
                let Some(value) = value else { continue };
                let before = m.get(&s.key).cloned();
                if Self::apply(&mut m, &s.key, &value) && m.get(&s.key).cloned() != before {
                    changed = true;
                }
            }
        }
        if changed {
            self.save();
        }
        changed
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_model_that_left_the_catalogue_is_cleared() {
        assert_eq!(Store::known_device_model("gemma-3-1b".into()), "gemma-3-1b");
        assert_eq!(Store::known_device_model("qwen3-0.6b".into()), "");
        assert_eq!(Store::known_device_model("gemma-3-270m".into()), "");
        assert_eq!(Store::known_device_model("ja-en".into()), "ja-en");
        assert_eq!(Store::known_device_model(String::new()), "");
    }

    use super::*;

    fn temp(name: &str) -> PathBuf {
        std::env::temp_dir().join(format!("yorin-tr-settings-{}-{name}.json", std::process::id()))
    }

    #[test]
    fn defaults_set_normalise_and_round_trip() {
        let p = temp("a");
        let _ = std::fs::remove_file(&p);
        let store = Store::load(p.clone());
        let d = store.all();
        assert_eq!(
            (d.mode.as_str(), d.source.as_str(), d.target.as_str()),
            ("online", "auto", "")
        );
        assert_eq!(
            (d.books_ahead, d.manga_ahead, d.subtitles_select_when_ready),
            (3, 2, true)
        );
        let mut s = d.clone();
        s.mode = "device".into();
        s.target = "ar".into();
        s.books_ahead = 99; // clamps to 10
        s.manga_min_confidence = 0.52; // snaps to 0.5
        s.provider = "nope".into(); // not a provider: keeps the current one
        s.base_url = "ftp://x".into();
        let got = store.set_all(&s);
        assert_eq!(
            (got.mode.as_str(), got.target.as_str(), got.books_ahead),
            ("device", "ar", 10)
        );
        assert!((got.manga_min_confidence - 0.5).abs() < 1e-9);
        assert_eq!(got.provider, "openai");
        assert_eq!(got.base_url, "");
        // Saved, and read back by a new store.
        assert_eq!(Store::load(p.clone()).all(), got);
        let _ = std::fs::remove_file(p);
    }

    #[test]
    fn backup_export_and_restore() {
        let p = temp("b");
        let _ = std::fs::remove_file(&p);
        let store = Store::load(p.clone());
        let mut s = store.all();
        s.mode = "key".into();
        s.provider = "gemini".into();
        s.model = "gemini-2.5-flash".into();
        store.set_all(&s);
        let exported = store.export();
        assert_eq!(exported.len(), SETTINGS.len());
        assert!(exported.iter().all(|e| e.key.starts_with("translation.")));
        // A backup with a bad value, an unknown key and a good one.
        let q = temp("c");
        let _ = std::fs::remove_file(&q);
        let other = Store::load(q.clone());
        let rs = |key: &str, t: &str, string: Option<&str>, int: Option<i64>| yorin_backup::RestoredSetting {
            key: key.into(),
            value_type: t.into(),
            bool_value: None,
            int_value: int,
            double_value: None,
            string_value: string.map(Into::into),
            strings_value: None,
        };
        let changed = other.restore(&[
            rs("translation.mode", "string", Some("key"), None),
            rs("translation.provider", "string", Some("gemini"), None),
            rs("translation.target", "string", Some("xx-nope"), None),
            rs("translation.unknown", "string", Some("1"), None),
            rs("translation.books.ahead", "string", Some("7"), None), // wrong type
            rs("novels.size", "sint64", None, Some(3)),
        ]);
        assert!(changed);
        let got = other.all();
        assert_eq!(
            (got.mode.as_str(), got.provider.as_str(), got.target.as_str()),
            ("key", "gemini", "")
        );
        assert_eq!(got.books_ahead, 3);
        let _ = (std::fs::remove_file(p), std::fs::remove_file(q));
    }
}
