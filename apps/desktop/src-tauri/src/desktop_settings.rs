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
use serde_json::{json, Map, Value};
use tauri::{AppHandle, Emitter, Manager, Runtime};
use yorin_sync::model::{Stamped, SyncSettingValue};

use crate::commands::AppError;

/// Keys in backups and sync start with this; the phones ignore them.
pub const PREFIX: &str = "desktop.";
/// The synced setting this replaced, and the ledger entry that says it was carried over.
const OLD_PERSONAL: &str = "desktop.personal";
const MIGRATED: &str = "migrated.desktop.personal";

/// The phones' own settings keys desktop shares in folder sync: the reader's scores and notes, binge queue, top lists
/// and chapters a day, each a JSON string in the iOS format (`App/Personal/PersonalStore.swift`; the webview's
/// `personal` setting holds them as one object, `src/lib/manga/personal.ts`).
pub const PHONE_KEYS: [(&str, &str); 4] = [
    ("personal_ratings", "ratings"),
    ("personal_binge_queue", "queue"),
    ("personal_top_lists", "lists"),
    ("personal_binge_daily_counts", "dailyCounts"),
];

/// Keys sorted at every level, as Swift's `.sortedKeys` writes them.
fn sorted(v: &Value) -> Value {
    match v {
        Value::Object(o) => {
            let mut keys: Vec<_> = o.keys().collect();
            keys.sort();
            Value::Object(keys.into_iter().map(|k| (k.clone(), sorted(&o[k]))).collect())
        }
        Value::Array(a) => Value::Array(a.iter().map(sorted).collect()),
        other => other.clone(),
    }
}

fn is_empty(v: &Value) -> bool {
    v.as_object().is_some_and(Map::is_empty) || v.as_array().is_some_and(Vec::is_empty)
}

/// Scores without a score leave the field out (Swift omits nil); empty entries are dropped.
fn phone_value(field: &str, v: &Value) -> Value {
    if field != "ratings" {
        return sorted(v);
    }
    let Some(o) = v.as_object() else { return json!({}) };
    let mut out = Map::new();
    for (k, r) in o {
        let mut r = r.as_object().cloned().unwrap_or_default();
        if r.get("score").is_some_and(Value::is_null) {
            r.remove("score");
        }
        r.entry("note").or_insert(Value::String(String::new()));
        out.insert(k.clone(), Value::Object(r));
    }
    sorted(&Value::Object(out))
}

/// The phones' `personal_*` keys from the webview's `personal` setting. A key is written once it has content, or
/// when `known` says it was shared before (so emptying a list reaches the phones; a fresh desktop never wipes theirs).
pub fn phone_export(settings: &Value, known: impl Fn(&str) -> bool) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    let Some(p) = settings.get("personal").filter(|p| p.is_object()) else {
        return out;
    };
    for (key, field) in PHONE_KEYS {
        let Some(v) = p.get(field) else { continue };
        if is_empty(v) && !known(key) {
            continue;
        }
        out.insert(key.to_string(), phone_value(field, v).to_string());
    }
    out
}

/// Writes incoming `personal_*` values (iOS format) into the `personal` setting; unreadable ones are skipped.
/// Returns the fields that changed.
pub fn apply_phone(settings: &mut Value, incoming: &BTreeMap<String, String>) -> Vec<String> {
    if !settings.is_object() {
        *settings = Value::Object(Map::new());
    }
    let obj = settings.as_object_mut().expect("an object");
    let personal = obj.entry("personal").or_insert_with(|| json!({}));
    if !personal.is_object() {
        *personal = json!({});
    }
    let mut changed = vec![];
    if let Some(old) = incoming
        .get(OLD_PERSONAL)
        .and_then(|t| serde_json::from_str::<Value>(t).ok())
    {
        let p = personal.as_object_mut().expect("an object");
        for (_, field) in PHONE_KEYS {
            let (Some(v), true) = (old.get(field), p.get(field).is_none_or(is_empty)) else {
                continue;
            };
            if !is_empty(v) {
                p.insert(field.into(), v.clone());
                changed.push(field.to_string());
            }
        }
    }
    for (key, field) in PHONE_KEYS {
        let Some(text) = incoming.get(key) else { continue };
        let Ok(mut v) = serde_json::from_str::<Value>(text) else {
            continue;
        };
        let fits = match field {
            "queue" | "lists" => v.is_array(),
            _ => v.is_object(),
        };
        if !fits {
            continue;
        }
        if field == "ratings" {
            // Swift leaves a missing score out: the webview keeps it as null.
            if let Some(o) = v.as_object_mut() {
                for r in o.values_mut().filter_map(Value::as_object_mut) {
                    r.entry("score").or_insert(Value::Null);
                }
            }
        }
        let p = personal.as_object_mut().expect("an object");
        if p.get(field) != Some(&v) {
            p.insert(field.into(), v);
            changed.push(field.to_string());
        }
    }
    changed
}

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

// MARK: reading habits under the phones' keys

/// How a phone setting is stored: the type folder sync tags it with.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Kind {
    Bool,
    Int,
    Str,
    Strs,
}

/// The phones' settings desktop shares by the same name and format (`docs/reading-plan.md`, the contract in
/// `contracts/fixtures/reading-plan`): key, where it lives in `settings.json`, its type and its default (JSON; a
/// value still at its default is not published unless it was before, so a fresh desktop never overrides a phone).
const HABIT_KEYS: &[(&str, &[&str], Kind, &str)] = &[
    (
        "habits_daily_goal_enabled",
        &["habits", "goalEnabled"],
        Kind::Bool,
        "false",
    ),
    ("habits_daily_goal", &["habits", "dailyGoal"], Kind::Int, "5"),
    ("habits_reader_toast", &["habits", "readerToast"], Kind::Bool, "true"),
    ("habits_pick_up_again", &["habits", "pickUpAgain"], Kind::Bool, "true"),
    ("habits_reading_lock", &["habits", "readingLock"], Kind::Bool, "false"),
    ("habits_goal_mode", &["habits", "goalMode"], Kind::Str, "\"number\""),
    ("habits_met_days", &["habits", "metDays"], Kind::Strs, "[]"),
    // Source languages, in your order (`contracts/fixtures/sources/language-groups.json`); empty is never chosen.
    ("source_languages", &["sourceLanguages"], Kind::Strs, "[]"),
    // Source languages › Show every language (`contracts/fixtures/sources/language-groups.json`).
    (
        "sources_show_every_language",
        &["showEveryLanguage"],
        Kind::Bool,
        "false",
    ),
];

/// Lists of strings that only grow: every device's values merge as a union.
const UNION_KEYS: &[&str] = &["habits_met_days"];

fn habit(key: &str) -> Option<&'static (&'static str, &'static [&'static str], Kind, &'static str)> {
    HABIT_KEYS.iter().find(|(k, ..)| *k == key)
}

/// `v` with every object's keys sorted, so equal values have equal text.
fn canonical(v: &Value) -> Value {
    match v {
        Value::Object(m) => {
            let sorted: BTreeMap<_, _> = m.iter().map(|(k, v)| (k.clone(), canonical(v))).collect();
            Value::Object(sorted.into_iter().collect())
        }
        Value::Array(a) => Value::Array(a.iter().map(canonical).collect()),
        other => other.clone(),
    }
}

fn value_at<'a>(settings: &'a Value, path: &[&str]) -> Option<&'a Value> {
    path.iter().try_fold(settings, |v, p| v.get(*p))
}

/// The phones' keys this desktop holds, as key → JSON text. A value still at its default is left out unless the
/// ledger already has the key.
pub fn habit_export(settings: &Value, ledger: &Ledger) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    for (key, path, kind, default) in HABIT_KEYS {
        let Some(v) = value_at(settings, path) else { continue };
        let ok = match kind {
            Kind::Bool => v.is_boolean(),
            Kind::Int => v.is_i64() || v.is_u64(),
            Kind::Str => v.is_string(),
            Kind::Strs => v.as_array().is_some_and(|a| a.iter().all(Value::is_string)),
        };
        if !ok {
            continue;
        }
        let text = canonical(v).to_string();
        if text == *default && !ledger.0.contains_key(*key) {
            continue;
        }
        out.insert((*key).to_string(), text);
    }
    out
}

/// A ledger value as the phones' setting value (`None` when it does not parse as the key's type).
fn habit_typed(key: &str, text: &str) -> Option<SyncSettingValue> {
    let (_, _, kind, _) = habit(key)?;
    let v: Value = serde_json::from_str(text).ok()?;
    Some(match kind {
        Kind::Bool => SyncSettingValue::Bool(v.as_bool()?),
        Kind::Int => SyncSettingValue::Int(v.as_i64()?),
        Kind::Str => SyncSettingValue::String(v.as_str()?.to_string()),
        Kind::Strs => SyncSettingValue::Strings(
            v.as_array()?
                .iter()
                .map(|s| s.as_str().map(String::from))
                .collect::<Option<_>>()?,
        ),
    })
}

/// The other way: a remote value as the JSON text the ledger and `settings.json` keep.
fn habit_text(key: &str, value: &SyncSettingValue) -> Option<String> {
    let (_, _, kind, _) = habit(key)?;
    Some(match (kind, value) {
        (Kind::Bool, SyncSettingValue::Bool(b)) => b.to_string(),
        (Kind::Int, SyncSettingValue::Int(i)) => i.to_string(),
        (Kind::Str, SyncSettingValue::String(s)) => Value::String(s.clone()).to_string(),
        (Kind::Strs, SyncSettingValue::Strings(a)) => serde_json::to_string(a).ok()?,
        _ => return None,
    })
}

fn union_text(a: &str, b: &str) -> String {
    let parse = |t: &str| serde_json::from_str::<Vec<String>>(t).unwrap_or_default();
    let mut all = parse(a);
    all.extend(parse(b));
    all.sort();
    all.dedup();
    serde_json::to_string(&all).unwrap_or_else(|_| "[]".into())
}

/// Writes the phones' keys of `incoming` (key → JSON text) into `settings`; days met are unioned with ours.
/// Returns whether anything changed.
fn apply_habits(settings: &mut Value, incoming: &BTreeMap<String, String>) -> bool {
    if !settings.is_object() {
        *settings = Value::Object(Map::new());
    }
    let mut changed = false;
    for (key, text) in incoming {
        let Some((_, path, _, _)) = habit(key) else { continue };
        let Ok(mut v) = serde_json::from_str::<Value>(text) else {
            continue;
        };
        let (last, parents) = path.split_last().expect("a path");
        let mut node = settings.as_object_mut().expect("an object");
        for p in parents {
            let child = node
                .entry((*p).to_string())
                .or_insert_with(|| Value::Object(Map::new()));
            if !child.is_object() {
                *child = Value::Object(Map::new());
            }
            node = child.as_object_mut().expect("an object");
        }
        if UNION_KEYS.contains(&key.as_str()) {
            let own = node.get(*last).map(Value::to_string).unwrap_or_else(|| "[]".into());
            v = serde_json::from_str(&union_text(&own, text)).unwrap_or(v);
        }
        if node.get(*last) != Some(&v) {
            node.insert((*last).to_string(), v);
            changed = true;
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
            if habit(k).is_some() {
                let Some(text) = habit_text(k, &s.value) else { continue };
                let own = self.0.get(k.as_str());
                let (text, at) = if UNION_KEYS.contains(&k.as_str()) {
                    let merged = union_text(own.map_or("[]", |(t, _)| t.as_str()), &text);
                    (merged, own.map_or(s.updated_at, |(_, at)| (*at).max(s.updated_at)))
                } else {
                    (text, s.updated_at)
                };
                let newer = own.is_none_or(|(old, old_at)| {
                    if UNION_KEYS.contains(&k.as_str()) {
                        *old != text
                    } else {
                        at > *old_at && *old != text
                    }
                });
                if newer {
                    self.0.insert(k.clone(), (text.clone(), at));
                    take.insert(k.clone(), text);
                }
                continue;
            }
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

    /// Stamps the phones' `personal_*` keys whose content differs from the ledger's. Compared as JSON, not text: the
    /// phones write the same data with other spacing and escapes, which is no change.
    pub fn stamp_phone(&mut self, exported: &BTreeMap<String, String>, now: i64) -> bool {
        let mut changed = false;
        for (k, v) in exported {
            let same = self.0.get(k).is_some_and(|(old, _)| {
                matches!((serde_json::from_str::<Value>(old), serde_json::from_str::<Value>(v)), (Ok(a), Ok(b)) if a == b)
            });
            if !same {
                self.0.insert(k.clone(), (v.clone(), now));
                changed = true;
            }
        }
        changed
    }

    /// Takes the other devices' newer `personal_*` values.
    pub fn adopt_phone(&mut self, remote: &BTreeMap<String, Stamped<SyncSettingValue>>) -> BTreeMap<String, String> {
        let mut take = BTreeMap::new();
        // One time: the old synced `desktop.personal` (another desktop's data from before the phones' keys) is
        // carried into the local setting, filling what is empty there.
        if let Some(s) = remote.get(OLD_PERSONAL) {
            if let (SyncSettingValue::String(v), false) = (&s.value, self.0.contains_key(MIGRATED)) {
                self.0.insert(MIGRATED.into(), (String::new(), s.updated_at));
                take.insert(OLD_PERSONAL.to_string(), v.clone());
            }
        }
        for (k, s) in remote {
            if !PHONE_KEYS.iter().any(|(key, _)| key == k) {
                continue;
            }
            let SyncSettingValue::String(v) = &s.value else {
                continue;
            };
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
            keys: PHONE_KEYS
                .iter()
                .map(|(k, _)| k.to_string())
                .chain(HABIT_KEYS.iter().map(|(k, ..)| (*k).to_string()))
                .collect(),
            union_keys: UNION_KEYS.iter().map(|k| (*k).to_string()).collect(),
            own: self
                .0
                .iter()
                .filter_map(|(k, (v, at))| {
                    let value = if habit(k).is_some() {
                        habit_typed(k, v)?
                    } else {
                        SyncSettingValue::String(v.clone())
                    };
                    Some((k.clone(), Stamped::new(value, *at)))
                })
                .collect(),
            ..Default::default()
        }
    }
}

/// Stamps what changed in the shared desktop settings, the phones' personal keys and the habit keys.
fn stamp_all(ledger: &mut Ledger, settings: &Value, now: i64) -> bool {
    let habits = habit_export(settings, ledger);
    let desktop = ledger.stamp(&export(settings), now) | ledger.stamp(&habits, now);
    let known: Vec<String> = ledger.0.keys().cloned().collect();
    let phone = ledger.stamp_phone(&phone_export(settings, |k| known.iter().any(|x| x == k)), now);
    desktop || phone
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

/// The source languages (empty: never chosen) and "Show every language", as the settings hold them.
fn languages_of(settings: &Value) -> (Vec<String>, bool) {
    let codes = settings
        .get("sourceLanguages")
        .and_then(Value::as_array)
        .map(|a| a.iter().filter_map(|c| c.as_str().map(String::from)).collect())
        .unwrap_or_default();
    let every = settings.get("showEveryLanguage").and_then(Value::as_bool);
    (codes, every.unwrap_or(false))
}

pub fn source_languages<R: Runtime>(app: &AppHandle<R>) -> (Vec<String>, bool) {
    data_dir(app)
        .map(|d| languages_of(&read_json(&d.join("settings.json"))))
        .unwrap_or_default()
}

/// The account's `langs` row applied: written into the settings (stamped, so folder sync carries it too).
pub fn set_source_languages<R: Runtime>(app: &AppHandle<R>, codes: &[String], every: Option<bool>, now: i64) {
    let Ok(dir) = data_dir(app) else { return };
    let changed = {
        let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut incoming = BTreeMap::new();
        if !codes.is_empty() {
            incoming.insert("source_languages".to_string(), json!(codes).to_string());
        }
        if let Some(every) = every {
            incoming.insert("sources_show_every_language".to_string(), every.to_string());
        }
        let changed = write_into_settings(&dir, &incoming);
        let mut ledger = load_ledger(&dir);
        if changed && stamp_all(&mut ledger, &read_json(&dir.join("settings.json")), now) {
            let _ = save_ledger(&dir, &ledger);
        }
        changed
    };
    if changed {
        let _ = app.emit(EVENT_SETTINGS, ());
    }
}

/// After the webview saved its settings: stamps the shared keys that changed. A change of the source languages also
/// goes to the account.
pub fn on_saved<R: Runtime>(app: &AppHandle<R>, now: i64) {
    let Ok(dir) = data_dir(app) else { return };
    let languages_changed = {
        let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut ledger = load_ledger(&dir);
        let of = |l: &Ledger| {
            ["source_languages", "sources_show_every_language"].map(|k| l.0.get(k).map(|(v, _)| v.clone()))
        };
        let before = of(&ledger);
        if stamp_all(&mut ledger, &read_json(&dir.join("settings.json")), now) {
            let _ = save_ledger(&dir, &ledger);
        }
        before != of(&ledger)
    };
    if languages_changed {
        crate::account::nudge(app);
    }
}

/// This desktop's shared settings for a sync pass (stamping any change made while the app was closed).
pub fn shared<R: Runtime>(app: &AppHandle<R>, now: i64) -> yorin_sync::SharedSettings {
    let Ok(dir) = data_dir(app) else {
        return yorin_sync::SharedSettings::default();
    };
    let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut ledger = load_ledger(&dir);
    if stamp_all(&mut ledger, &read_json(&dir.join("settings.json")), now) {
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
        let mut take = ledger.adopt(remote);
        take.extend(ledger.adopt_phone(remote));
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
        if stamp_all(&mut ledger, &read_json(&dir.join("settings.json")), now) {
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
    let desktop = apply(&mut settings, incoming);
    let phone = apply_phone(&mut settings, incoming);
    let habits = apply_habits(&mut settings, incoming);
    if desktop.is_empty() && phone.is_empty() && !habits {
        return false;
    }
    serde_json::to_string(&settings)
        .ok()
        .is_some_and(|text| write_atomic(&path, &text).is_ok())
}

/// The settings for a backup's `ShioriExtras.settings`.
pub fn backup_settings<R: Runtime>(app: &AppHandle<R>) -> Vec<yorin_backup::BackupSetting> {
    let Ok(dir) = data_dir(app) else { return vec![] };
    let settings = read_json(&dir.join("settings.json"));
    let mut out: Vec<_> = export(&settings)
        .into_iter()
        .map(|(k, v)| yorin_backup::BackupSetting::new(k, yorin_backup::SettingValue::String(v)))
        .collect();
    out.extend(novels_export(&settings));
    out.extend(crate::translation::backup_settings(app));
    out
}

const NOVELS_PREFIX: &str = "novels.";

/// The `novels` reader group as `novels.*` keys (names, types and ranges in `docs/media-backup-format.md`), the
/// same ones Android writes, plus the old `novels.justify` and `novels.margin` for older builds. Empty when the
/// group was never saved.
pub fn novels_export(settings: &Value) -> Vec<yorin_backup::BackupSetting> {
    use yorin_backup::{BackupSetting, SettingValue};
    use yorin_novel::reader_prefs as prefs;
    let Some(group) = settings.get("novels").filter(|v| v.is_object()) else {
        return vec![];
    };
    let g = prefs::normalize_group(group);
    let mut out = Vec::new();
    let mut push = |key: &str, v: SettingValue| out.push(BackupSetting::new(format!("{NOVELS_PREFIX}{key}"), v));
    for (key, v) in &g {
        match v {
            Value::String(s) => push(key, SettingValue::String(s.clone())),
            Value::Bool(b) => push(key, SettingValue::Bool(*b)),
            Value::Number(n) if prefs::is_int_key(key) => {
                push(key, SettingValue::Int(n.as_f64().unwrap_or(0.0).round() as i64))
            }
            Value::Number(n) => push(key, SettingValue::Double(n.as_f64().unwrap_or(0.0))),
            Value::Array(_) if key == "profiles" => push(key, SettingValue::String(v.to_string())),
            _ => {}
        }
    }
    push("justify", SettingValue::Bool(g["align"] == "justify"));
    push(
        "margin",
        SettingValue::String(prefs::margin_preset(g["marginH"].as_f64().unwrap_or(32.0)).into()),
    );
    out
}

/// `current` (the `novels` group) with the valid `novels.*` keys of a backup applied: unknown, mistyped and
/// out-of-range values keep the current one (as Android does). None when nothing changed.
pub fn novels_from_backup(current: Option<&Value>, settings: &[yorin_backup::RestoredSetting]) -> Option<Value> {
    use yorin_novel::reader_prefs as prefs;
    let base = prefs::normalize_group(current.unwrap_or(&Value::Null));
    let mut input = Map::new();
    let mut profiles = None;
    for s in settings {
        let Some(key) = s.key.strip_prefix(NOVELS_PREFIX) else {
            continue;
        };
        let value = match s.value_type.as_str() {
            "string" => s.string_value.clone().map(Value::from),
            "bool" => s.bool_value.map(Value::from),
            "sint64" => s.int_value.map(Value::from),
            "double" => s.double_value.filter(|v| v.is_finite()).map(Value::from),
            _ => None,
        };
        let Some(value) = value else { continue };
        if key == "profiles" {
            profiles = Some(prefs::normalize_profiles(&value));
        } else {
            input.insert(key.to_string(), value);
        }
    }
    let mut group = prefs::normalize(&base, &input);
    if let Some(p) = profiles
        .filter(|p| !p.is_empty())
        .or_else(|| base.get("profiles").and_then(|p| p.as_array().cloned()))
    {
        group.insert("profiles".into(), Value::Array(p));
    }
    (group != base).then_some(Value::Object(group))
}

/// A restored backup's settings that are ours (`desktop.*` strings, then the `novels.*` keys on top of the
/// current reader settings).
pub fn from_backup<R: Runtime>(
    app: &AppHandle<R>,
    settings: &[yorin_backup::RestoredSetting],
) -> BTreeMap<String, String> {
    let current = data_dir(app)
        .map(|d| read_json(&d.join("settings.json")))
        .unwrap_or(Value::Null);
    from_backup_with(&current, settings)
}

fn from_backup_with(current: &Value, settings: &[yorin_backup::RestoredSetting]) -> BTreeMap<String, String> {
    let mut out: BTreeMap<String, String> = settings
        .iter()
        .filter(|s| s.key.starts_with(PREFIX))
        .filter_map(|s| Some((s.key.clone(), s.string_value.clone()?)))
        .collect();
    // A `desktop.novels` in the same backup is the base for the `novels.*` keys.
    let base = out
        .get("desktop.novels")
        .and_then(|j| serde_json::from_str::<Value>(j).ok())
        .or_else(|| current.get("novels").cloned());
    if let Some(v) = novels_from_backup(base.as_ref(), settings) {
        out.insert("desktop.novels".into(), v.to_string());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn personal_data_travels_as_the_phones_keys_in_ios_format() {
        let settings = json!({ "personal": {
            "ratings": { "7\n/a": { "score": null, "note": "hi" }, "7\n/b": { "score": 8, "note": "" } },
            "queue": ["7\n/b", "7\n/a"],
            "lists": [{ "id": "ABC", "name": "Top", "series": ["7\n/a"] }],
            "dailyCounts": {}
        }});
        let out = phone_export(&settings, |_| false);
        assert_eq!(
            out["personal_ratings"],
            r#"{"7\n/a":{"note":"hi"},"7\n/b":{"note":"","score":8}}"#
        );
        assert_eq!(out["personal_binge_queue"], r#"["7\n/b","7\n/a"]"#);
        assert_eq!(
            out["personal_top_lists"],
            r#"[{"id":"ABC","name":"Top","series":["7\n/a"]}]"#
        );
        // Nothing to say, and never shared: a fresh desktop doesn't wipe the phones' counts.
        assert!(!out.contains_key("personal_binge_daily_counts"));
        assert!(
            phone_export(&settings, |k| k == "personal_binge_daily_counts").contains_key("personal_binge_daily_counts")
        );
        assert!(phone_export(&json!({}), |_| true).is_empty());
    }

    #[test]
    fn the_phones_personal_values_come_back_into_the_setting() {
        let mut settings = json!({ "themeMode": "dark" });
        let incoming: BTreeMap<String, String> = [
            (
                "personal_ratings",
                r#"{"7\/a":{"note":"x"},"7\n/b":{"score":9,"note":""}}"#,
            ),
            ("personal_binge_queue", r#"["7\n/b"]"#),
            ("personal_top_lists", r#"[{"id":"ABC","name":"Top","series":[]}]"#),
            ("personal_binge_daily_counts", r#"{"7\n/b":3}"#),
            ("desktop.themeMode", "\"light\""),
        ]
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .into();
        assert_eq!(apply_phone(&mut settings, &incoming).len(), 4);
        assert_eq!(
            settings["personal"]["ratings"]["7\n/b"],
            json!({ "score": 9, "note": "" })
        );
        assert_eq!(settings["personal"]["queue"], json!(["7\n/b"]));
        assert_eq!(settings["personal"]["dailyCounts"], json!({ "7\n/b": 3 }));
        assert_eq!(settings["themeMode"], "dark");
        assert!(
            apply_phone(&mut settings, &incoming).is_empty(),
            "same values change nothing"
        );
        // A value of the wrong shape is skipped.
        let bad: BTreeMap<_, _> = [("personal_binge_queue".to_string(), "{}".to_string())].into();
        assert!(apply_phone(&mut settings, &bad).is_empty());
    }

    #[test]
    fn the_ledger_compares_phone_values_as_json_and_shares_their_keys() {
        let mut ledger = Ledger::default();
        let a: BTreeMap<_, _> = [("personal_binge_queue".to_string(), r#"["a\n/x"]"#.to_string())].into();
        assert!(ledger.stamp_phone(&a, 10));
        let spaced: BTreeMap<_, _> = [("personal_binge_queue".to_string(), "[ \"a\\n/x\" ]".to_string())].into();
        assert!(!ledger.stamp_phone(&spaced, 20), "same data, other spacing");
        let remote: BTreeMap<_, _> = [(
            "personal_binge_queue".to_string(),
            Stamped::new(SyncSettingValue::String(r#"["b\n/y"]"#.into()), 30),
        )]
        .into();
        assert_eq!(ledger.adopt_phone(&remote).len(), 1);
        // The old synced `desktop.personal` is carried over once, into empty fields only.
        let old: BTreeMap<_, _> = [(
            OLD_PERSONAL.to_string(),
            Stamped::new(
                SyncSettingValue::String(r#"{"queue":["7\n/o"],"ratings":{}}"#.into()),
                5,
            ),
        )]
        .into();
        let take = ledger.adopt_phone(&old);
        assert_eq!(take.len(), 1);
        assert!(ledger.adopt_phone(&old).is_empty(), "only once");
        let mut settings = json!({ "personal": { "queue": ["7\n/b"] } });
        assert_eq!(
            apply_phone(&mut settings, &take),
            Vec::<String>::new(),
            "the local queue stays"
        );
        let mut settings = json!({});
        assert_eq!(apply_phone(&mut settings, &take), ["queue"]);
        assert!(ledger.shared().keys.contains(&"personal_top_lists".to_string()));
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
        let ours = from_backup_with(&Value::Null, &restored);
        assert_eq!(ours.len(), 1);
        assert_eq!(ours["desktop.themeMode"], "\"dark\"");
    }

    fn restored(list: Vec<yorin_backup::BackupSetting>) -> Vec<yorin_backup::RestoredSetting> {
        list.iter().map(yorin_backup::RestoredSetting::from).collect()
    }

    #[test]
    fn novels_keys_round_trip_through_a_backup() {
        let settings = json!({ "novels": {
            "theme": "sepia", "font": "atkinson", "fontSize": 22, "lineSpacing": 1.75,
            "marginH": 56, "align": "justify", "mode": "scroll", "followSystem": false, "dim": 20,
            "profiles": [{ "name": "Night", "settings": { "theme": "black" } }]
        }});
        let keys = novels_export(&settings);
        let names: Vec<_> = keys.iter().map(|k| k.key.as_str()).collect();
        assert!(
            names.contains(&"novels.justify") && names.contains(&"novels.margin") && names.contains(&"novels.profiles")
        );
        let incoming = from_backup_with(&json!({}), &restored(keys));
        let back: Value = serde_json::from_str(&incoming["desktop.novels"]).unwrap();
        assert_eq!(back["theme"], "sepia");
        assert_eq!(back["fontSize"], 22);
        assert_eq!(back["lineSpacing"], 1.75);
        assert_eq!(back["marginH"], 56);
        assert_eq!(back["align"], "justify");
        assert_eq!(back["followSystem"], false);
        assert_eq!(back["dim"], 20);
        assert_eq!(back["profiles"][0]["name"], "Night");
        assert!(novels_export(&json!({})).is_empty());
    }

    #[test]
    fn novels_keys_built_like_androids_apply_over_the_current_values() {
        use yorin_backup::{BackupSetting as B, SettingValue as V};
        let current = json!({ "novels": { "theme": "black", "fontSize": 20, "justify": true } });
        let android = restored(vec![
            B::new("novels.theme", V::String("night".into())),
            B::new("novels.font", V::String("comic".into())),
            B::new("novels.fontSize", V::Int(99)),
            B::new("novels.lineSpacing", V::Double(1.62)),
            B::new("novels.margin", V::Bool(true)),
            B::new("novels.mode", V::String("scroll".into())),
            B::new("novels.unknown", V::Int(1)),
        ]);
        let incoming = from_backup_with(&current, &android);
        let got: Value = serde_json::from_str(&incoming["desktop.novels"]).unwrap();
        assert_eq!(got["theme"], "night");
        assert_eq!(got["font"], "newsreader");
        assert_eq!(got["fontSize"], 40);
        assert_eq!(got["align"], "justify");
        assert_eq!(got["lineSpacing"], 1.6);
        assert_eq!(got["mode"], "scroll");
        assert!(from_backup_with(&current, &restored(vec![B::new("novels.font", V::String("x".into()))])).is_empty());
    }

    #[test]
    fn an_old_justify_and_margin_restore_under_the_new_keys() {
        use yorin_backup::{BackupSetting as B, SettingValue as V};
        let old = restored(vec![
            B::new("novels.justify", V::Bool(true)),
            B::new("novels.margin", V::String("l".into())),
        ]);
        let got: Value = serde_json::from_str(&from_backup_with(&json!({}), &old)["desktop.novels"]).unwrap();
        assert_eq!(
            (got["align"].as_str(), got["marginH"].as_i64()),
            (Some("justify"), Some(56))
        );
        let new = restored(vec![
            B::new("novels.margin", V::String("l".into())),
            B::new("novels.marginH", V::Int(10)),
        ]);
        let got: Value = serde_json::from_str(&from_backup_with(&json!({}), &new)["desktop.novels"]).unwrap();
        assert_eq!(got["marginH"], 10);
    }

    #[test]
    fn habits_travel_under_the_phones_keys_and_defaults_stay_home() {
        let mut ledger = Ledger::default();
        // Untouched defaults are not published, so a fresh desktop never overrides a phone.
        let fresh = json!({ "habits": { "goalEnabled": false, "dailyGoal": 5, "goalMode": "number", "metDays": [] } });
        assert!(habit_export(&fresh, &ledger).is_empty());

        let settings = json!({
            "habits": { "goalEnabled": true, "dailyGoal": 8, "goalMode": "queue", "readingLock": true,
                "metDays": ["2026-12-02"], "unlockedUntil": 5 },
            "personal": { "queue": ["a\nu", "b\nu"] }
        });
        let out = habit_export(&settings, &ledger);
        assert_eq!(out["habits_daily_goal_enabled"], "true");
        assert_eq!(out["habits_daily_goal"], "8");
        assert_eq!(out["habits_goal_mode"], "\"queue\"");
        assert_eq!(out["habits_reading_lock"], "true");
        assert!(
            !out.keys().any(|k| k.starts_with("personal_")),
            "the personal keys are the phone export's"
        );
        assert!(
            !out.keys().any(|k| k.contains("unlocked")),
            "device-only fields never travel"
        );

        // The typed values folder sync carries.
        assert_eq!(habit_typed("habits_daily_goal", "8"), Some(SyncSettingValue::Int(8)));
        assert_eq!(
            habit_typed("habits_goal_mode", "\"queue\""),
            Some(SyncSettingValue::String("queue".into()))
        );
        assert_eq!(
            habit_typed("habits_met_days", "[\"2026-12-02\"]"),
            Some(SyncSettingValue::Strings(vec!["2026-12-02".into()]))
        );
        assert!(ledger.stamp(&out, 100));
        let shared = ledger.shared();
        assert_eq!(shared.own["habits_daily_goal"].value, SyncSettingValue::Int(8));
        assert!(shared.keys.contains(&"habits_met_days".to_string()));

        // A default that was published once keeps travelling (turning the goal back off must reach the phone).
        let off = json!({ "habits": { "goalEnabled": false } });
        assert_eq!(habit_export(&off, &ledger)["habits_daily_goal_enabled"], "false");
    }

    #[test]
    fn remote_habits_are_adopted_when_newer_and_met_days_union() {
        let mut ledger = Ledger::default();
        ledger.0.insert("habits_daily_goal".into(), ("5".into(), 100));
        ledger
            .0
            .insert("habits_met_days".into(), ("[\"2026-12-02\"]".into(), 100));
        let remote = BTreeMap::from([
            ("habits_daily_goal".into(), Stamped::new(SyncSettingValue::Int(9), 200)),
            (
                "habits_met_days".into(),
                Stamped::new(SyncSettingValue::Strings(vec!["2026-12-01".into()]), 50),
            ),
            (
                "habits_reading_lock".into(),
                Stamped::new(SyncSettingValue::Bool(true), 10),
            ),
            (
                "habits_goal_mode".into(),
                Stamped::new(SyncSettingValue::Bool(true), 10),
            ),
        ]);
        let take = ledger.adopt(&remote);
        assert_eq!(take["habits_daily_goal"], "9");
        assert_eq!(take["habits_met_days"], "[\"2026-12-01\",\"2026-12-02\"]");
        assert_eq!(take["habits_reading_lock"], "true");
        assert!(
            !take.contains_key("habits_goal_mode"),
            "a value of the wrong type is ignored"
        );
        assert!(ledger.adopt(&remote).is_empty(), "nothing newer the second time");

        let mut settings = json!({ "habits": { "metDays": ["2026-12-05"], "dailyGoal": 5 } });
        assert!(apply_habits(&mut settings, &take));
        assert_eq!(settings["habits"]["dailyGoal"], 9);
        assert_eq!(settings["habits"]["readingLock"], true);
        assert_eq!(
            settings["habits"]["metDays"],
            json!(["2026-12-01", "2026-12-02", "2026-12-05"])
        );
    }

    #[test]
    fn one_key_list_carries_the_habit_and_the_personal_keys() {
        let mut ledger = Ledger::default();
        let settings = json!({
            "habits": { "goalEnabled": true, "goalMode": "queue" },
            "personal": { "queue": ["a\nu"], "dailyCounts": { "a\nu": 3 } }
        });
        assert!(stamp_all(&mut ledger, &settings, 100));
        let shared = ledger.shared();
        for key in [
            "habits_daily_goal_enabled",
            "personal_binge_queue",
            "personal_binge_daily_counts",
        ] {
            assert!(shared.keys.contains(&key.to_string()), "{key} is shared");
            assert!(shared.own.contains_key(key), "{key} is published");
        }
        assert_eq!(shared.union_keys, ["habits_met_days"]);
    }
}
