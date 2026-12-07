//! The desktop settings that travel: the webview's `settings.json` as `desktop.<key>` entries (each value a JSON
//! string) in backups (`ShioriExtras.settings`) and in this device's folder sync extras (`x.st`). Which keys travel
//! and which stay on this computer is `src/lib/settings/portable.json`, shared with the webview's tests.
//!
//! Folder sync needs to know when each key last changed (latest wins per key): `settings-sync.json` beside
//! `settings.json` keeps each shared key's last value and time. A save from the webview stamps the keys whose value
//! changed; a newer value from another desktop is written into `settings.json` with that desktop's time and the
//! webview reloads (`settings-changed`).

use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
    sync::{LazyLock, Mutex},
};

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use tauri::{AppHandle, Emitter, Manager, Runtime};
use yorin_sync::model::{Stamped, SyncSettingValue};

use crate::commands::AppError;

/// Keys in backups and sync start with this; the phones ignore them.
pub const PREFIX: &str = "desktop.";
/// Tells the webview to reload its settings (a restore or another desktop changed them).
pub const EVENT_SETTINGS: &str = "settings-changed";

#[derive(Debug, Deserialize)]
struct Portable {
    synced: Vec<String>,
    /// Never exported; listed so the tests can prove every key is in one list.
    #[cfg_attr(not(test), allow(dead_code))]
    local: Vec<String>,
    #[serde(rename = "localFields")]
    local_fields: BTreeMap<String, Vec<String>>,
}

static PORTABLE: LazyLock<Portable> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../../src/lib/settings/portable.json")).expect("portable.json is valid")
});

/// Serialises the ledger with the settings file so a save and a sync never interleave.
static LOCK: Mutex<()> = Mutex::new(());

fn is_synced(key: &str) -> bool {
    PORTABLE.synced.iter().any(|k| k == key)
}

/// The device-only fields under `key`: (path below the key, field names). `library` → `([], [category])`,
/// `videoLibrary.anime` under `videoLibrary` → `([anime], [category])`.
fn local_fields(key: &str) -> Vec<(Vec<&'static str>, &'static [String])> {
    PORTABLE
        .local_fields
        .iter()
        .filter_map(|(path, fields)| {
            let mut parts = path.split('.');
            (parts.next() == Some(key)).then(|| (parts.collect(), fields.as_slice()))
        })
        .collect()
}

fn at_mut<'a>(value: &'a mut Value, path: &[&str]) -> Option<&'a mut Map<String, Value>> {
    let mut v = value;
    for p in path {
        v = v.get_mut(*p)?;
    }
    v.as_object_mut()
}

fn at<'a>(value: &'a Value, path: &[&str]) -> Option<&'a Map<String, Value>> {
    let mut v = value;
    for p in path {
        v = v.get(*p)?;
    }
    v.as_object()
}

/// The settings that travel, as `desktop.<key>` → JSON, without device-only fields.
pub fn export(settings: &Value) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    for key in &PORTABLE.synced {
        let Some(v) = settings.get(key) else { continue };
        let mut v = v.clone();
        for (path, fields) in local_fields(key) {
            if let Some(obj) = at_mut(&mut v, &path) {
                for f in fields {
                    obj.remove(f);
                }
            }
        }
        if let Ok(json) = serde_json::to_string(&v) {
            out.insert(format!("{PREFIX}{key}"), json);
        }
    }
    out
}

/// `settings` with the incoming `desktop.*` values written in (unknown, local and unreadable entries skipped); this
/// device's own device-only fields are kept. Returns the keys that changed.
pub fn apply(settings: &mut Value, incoming: &BTreeMap<String, String>) -> Vec<String> {
    if !settings.is_object() {
        *settings = Value::Object(Map::new());
    }
    let mut changed = Vec::new();
    for (full, json) in incoming {
        let Some(key) = full.strip_prefix(PREFIX) else { continue };
        if !is_synced(key) {
            continue;
        }
        let Ok(mut v) = serde_json::from_str::<Value>(json) else {
            continue;
        };
        if let Some(current) = settings.get(key) {
            for (path, fields) in local_fields(key) {
                let kept: Vec<(String, Value)> = at(current, &path)
                    .map(|o| {
                        fields
                            .iter()
                            .filter_map(|f| Some((f.clone(), o.get(f)?.clone())))
                            .collect()
                    })
                    .unwrap_or_default();
                if let Some(obj) = at_mut(&mut v, &path) {
                    for f in fields {
                        obj.remove(f);
                    }
                    obj.extend(kept);
                }
            }
        }
        let obj = settings.as_object_mut().expect("an object");
        if obj.get(key) != Some(&v) {
            obj.insert(key.to_string(), v);
            changed.push(key.to_string());
        }
    }
    changed
}

/// Each shared key's last value (JSON) and when it changed (ms).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Ledger(pub BTreeMap<String, (String, i64)>);

impl Ledger {
    /// Stamps the keys whose value differs from the ledger's with `now`. Returns whether anything changed.
    pub fn stamp(&mut self, exported: &BTreeMap<String, String>, now: i64) -> bool {
        let mut changed = false;
        for (k, v) in exported {
            if self.0.get(k).map(|(old, _)| old) != Some(v) {
                self.0.insert(k.clone(), (v.clone(), now));
                changed = true;
            }
        }
        changed
    }

    /// Takes the other desktops' newer `desktop.*` values: returns them to write into the settings.
    pub fn adopt(&mut self, remote: &BTreeMap<String, Stamped<SyncSettingValue>>) -> BTreeMap<String, String> {
        let mut take = BTreeMap::new();
        for (k, s) in remote {
            let Some(key) = k.strip_prefix(PREFIX) else { continue };
            let SyncSettingValue::String(v) = &s.value else {
                continue;
            };
            if !is_synced(key) {
                continue;
            }
            let newer = self.0.get(k).is_none_or(|(old, at)| s.updated_at > *at && old != v);
            if newer {
                self.0.insert(k.clone(), (v.clone(), s.updated_at));
                take.insert(k.clone(), v.clone());
            }
        }
        take
    }

    pub fn shared(&self) -> yorin_sync::SharedSettings {
        yorin_sync::SharedSettings {
            prefix: PREFIX.into(),
            own: self
                .0
                .iter()
                .map(|(k, (v, at))| (k.clone(), Stamped::new(SyncSettingValue::String(v.clone()), *at)))
                .collect(),
        }
    }
}

fn data_dir<R: Runtime>(app: &AppHandle<R>) -> Result<PathBuf, AppError> {
    app.path().app_data_dir().map_err(|e| AppError::Io(e.to_string()))
}

fn read_json(path: &Path) -> Value {
    fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or(Value::Null)
}

fn write_atomic(path: &Path, text: &str) -> Result<(), AppError> {
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, text)?;
    fs::rename(tmp, path)?;
    Ok(())
}

fn load_ledger(dir: &Path) -> Ledger {
    serde_json::from_value(read_json(&dir.join("settings-sync.json"))).unwrap_or_default()
}

fn save_ledger(dir: &Path, ledger: &Ledger) -> Result<(), AppError> {
    let text = serde_json::to_string(ledger).map_err(|e| AppError::Settings(e.to_string()))?;
    write_atomic(&dir.join("settings-sync.json"), &text)
}

/// After the webview saved its settings: stamps the shared keys that changed.
pub fn on_saved<R: Runtime>(app: &AppHandle<R>, now: i64) {
    let Ok(dir) = data_dir(app) else { return };
    let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut ledger = load_ledger(&dir);
    if ledger.stamp(&export(&read_json(&dir.join("settings.json"))), now) {
        let _ = save_ledger(&dir, &ledger);
    }
}

/// This desktop's shared settings for a sync pass (stamping any change made while the app was closed).
pub fn shared<R: Runtime>(app: &AppHandle<R>, now: i64) -> yorin_sync::SharedSettings {
    let Ok(dir) = data_dir(app) else {
        return yorin_sync::SharedSettings::default();
    };
    let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut ledger = load_ledger(&dir);
    if ledger.stamp(&export(&read_json(&dir.join("settings.json"))), now) {
        let _ = save_ledger(&dir, &ledger);
    }
    ledger.shared()
}

/// After a sync pass: writes the other desktops' newer settings here and tells the webview.
pub fn adopt_remote<R: Runtime>(app: &AppHandle<R>, remote: &BTreeMap<String, Stamped<SyncSettingValue>>) {
    let Ok(dir) = data_dir(app) else { return };
    let changed = {
        let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut ledger = load_ledger(&dir);
        let take = ledger.adopt(remote);
        if take.is_empty() {
            return;
        }
        let _ = save_ledger(&dir, &ledger);
        write_into_settings(&dir, &take)
    };
    if changed {
        let _ = app.emit(EVENT_SETTINGS, ());
    }
}

/// A restored backup's `desktop.*` settings: written here (stamped now, so they also reach the other desktops).
pub fn restore<R: Runtime>(app: &AppHandle<R>, incoming: &BTreeMap<String, String>, now: i64) {
    let Ok(dir) = data_dir(app) else { return };
    let changed = {
        let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let changed = write_into_settings(&dir, incoming);
        let mut ledger = load_ledger(&dir);
        if ledger.stamp(&export(&read_json(&dir.join("settings.json"))), now) {
            let _ = save_ledger(&dir, &ledger);
        }
        changed
    };
    if changed {
        let _ = app.emit(EVENT_SETTINGS, ());
    }
}

fn write_into_settings(dir: &Path, incoming: &BTreeMap<String, String>) -> bool {
    let path = dir.join("settings.json");
    let mut settings = read_json(&path);
    if apply(&mut settings, incoming).is_empty() {
        return false;
    }
    serde_json::to_string(&settings)
        .ok()
        .is_some_and(|text| write_atomic(&path, &text).is_ok())
}

/// The settings for a backup's `ShioriExtras.settings`.
pub fn backup_settings<R: Runtime>(app: &AppHandle<R>) -> Vec<yorin_backup::BackupSetting> {
    let Ok(dir) = data_dir(app) else { return vec![] };
    export(&read_json(&dir.join("settings.json")))
        .into_iter()
        .map(|(k, v)| yorin_backup::BackupSetting::new(k, yorin_backup::SettingValue::String(v)))
        .collect()
}

/// A restored backup's settings that are ours (`desktop.*` strings).
pub fn from_backup(settings: &[yorin_backup::RestoredSetting]) -> BTreeMap<String, String> {
    settings
        .iter()
        .filter(|s| s.key.starts_with(PREFIX))
        .filter_map(|s| Some((s.key.clone(), s.string_value.clone()?)))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn sample() -> Value {
        json!({
            "version": 1,
            "themeMode": "dark",
            "sidebarCollapsed": true,
            "mode": "anime",
            "library": { "display": "list", "category": 4 },
            "videoLibrary": { "anime": { "sort": "title", "category": "7" }, "movies": { "category": "all" } },
            "player": { "autoplay": true, "audioOutput": { "id": "usb", "name": "USB" } },
            "layout": { "homeRows": [{ "id": "trending", "on": true }] }
        })
    }

    #[test]
    fn every_key_is_synced_or_local_once() {
        for k in &PORTABLE.synced {
            assert!(!PORTABLE.local.contains(k), "{k} is in both lists");
        }
        for k in [
            "sidebarCollapsed",
            "mode",
            "onboarded",
            "seenRelease",
            "updateChannel",
            "librarySource",
        ] {
            assert!(PORTABLE.local.iter().any(|l| l == k), "{k} must stay local");
        }
        assert!(is_synced("layout") && is_synced("themeMode"));
    }

    #[test]
    fn export_namespaces_and_leaves_device_only_settings_out() {
        let out = export(&sample());
        assert_eq!(out["desktop.themeMode"], "\"dark\"");
        assert!(!out.contains_key("desktop.sidebarCollapsed"));
        assert!(!out.contains_key("desktop.mode"));
        assert!(!out.contains_key("desktop.version"));
        let lib: Value = serde_json::from_str(&out["desktop.library"]).unwrap();
        assert_eq!(lib, json!({ "display": "list" }));
        let video: Value = serde_json::from_str(&out["desktop.videoLibrary"]).unwrap();
        assert_eq!(video, json!({ "anime": { "sort": "title" }, "movies": {} }));
        let player: Value = serde_json::from_str(&out["desktop.player"]).unwrap();
        assert_eq!(player, json!({ "autoplay": true }));
        assert!(out.contains_key("desktop.layout"));
    }

    #[test]
    fn apply_keeps_this_devices_own_fields_and_skips_strangers() {
        let mut here = sample();
        let mut incoming = BTreeMap::new();
        incoming.insert("desktop.themeMode".into(), "\"light\"".into());
        incoming.insert(
            "desktop.library".into(),
            r#"{"display":"compact","category":99}"#.into(),
        );
        incoming.insert("desktop.player".into(), r#"{"autoplay":false}"#.into());
        incoming.insert("desktop.sidebarCollapsed".into(), "false".into());
        incoming.insert("desktop.unknown".into(), "1".into());
        incoming.insert("watching.autoplay".into(), "true".into());
        incoming.insert("desktop.density".into(), "not json".into());
        let changed = apply(&mut here, &incoming);
        assert_eq!(changed, ["library", "player", "themeMode"]);
        assert_eq!(here["themeMode"], "light");
        assert_eq!(here["library"], json!({ "display": "compact", "category": 4 }));
        assert_eq!(here["player"]["audioOutput"]["id"], "usb");
        assert_eq!(here["player"]["autoplay"], false);
        assert_eq!(here["sidebarCollapsed"], true);
        assert!(here.get("unknown").is_none());
        // The same again changes nothing.
        assert!(apply(&mut here, &incoming).is_empty());
        // A first run (no settings file) takes them too.
        let mut empty = Value::Null;
        assert_eq!(apply(&mut empty, &incoming), ["library", "player", "themeMode"]);
    }

    #[test]
    fn ledger_stamps_changes_and_adopts_only_newer_values() {
        let mut ledger = Ledger::default();
        let mut exported = BTreeMap::new();
        exported.insert("desktop.themeMode".to_string(), "\"dark\"".to_string());
        assert!(ledger.stamp(&exported, 100));
        assert!(!ledger.stamp(&exported, 200), "unchanged keys keep their time");
        assert_eq!(ledger.0["desktop.themeMode"].1, 100);

        let mut remote = BTreeMap::new();
        remote.insert(
            "desktop.themeMode".to_string(),
            Stamped::new(SyncSettingValue::String("\"light\"".into()), 50),
        );
        assert!(ledger.adopt(&remote).is_empty(), "older loses");
        remote.insert(
            "desktop.themeMode".to_string(),
            Stamped::new(SyncSettingValue::String("\"light\"".into()), 150),
        );
        remote.insert(
            "watching.autoplay".to_string(),
            Stamped::new(SyncSettingValue::Bool(true), 900),
        );
        remote.insert(
            "desktop.sidebarCollapsed".to_string(),
            Stamped::new(SyncSettingValue::String("true".into()), 900),
        );
        let take = ledger.adopt(&remote);
        assert_eq!(take.len(), 1);
        assert_eq!(take["desktop.themeMode"], "\"light\"");
        assert_eq!(ledger.0["desktop.themeMode"], ("\"light\"".to_string(), 150));
        let shared = ledger.shared();
        assert_eq!(shared.prefix, PREFIX);
        assert_eq!(shared.own["desktop.themeMode"].updated_at, 150);
    }

    #[test]
    fn backups_carry_only_our_strings() {
        let restored = vec![
            yorin_backup::RestoredSetting {
                key: "desktop.themeMode".into(),
                value_type: "string".into(),
                string_value: Some("\"dark\"".into()),
                ..Default::default()
            },
            yorin_backup::RestoredSetting {
                key: "watching.autoplay".into(),
                value_type: "bool".into(),
                bool_value: Some(true),
                ..Default::default()
            },
        ];
        let ours = from_backup(&restored);
        assert_eq!(ours.len(), 1);
        assert_eq!(ours["desktop.themeMode"], "\"dark\"");
    }
}
