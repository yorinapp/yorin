//! On-device translation models: Mozilla's Bergamot models (the ones Firefox Translations uses), about 20 to 60 MB a
//! language pair, run on the CPU in a web worker of the app (`src/lib/translation/device`). This file lists the pairs
//! Mozilla publishes (Remote Settings, `translations-models`), downloads one with a SHA-256 check into
//! `<app data>/translation-models/<from>-<to>/`, deletes it, and hands its files to the web view as bytes.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, State};
use yorin_translate::language;

use super::TranslationState;
use crate::commands::AppError;

pub const RECORDS_URL: &str =
    "https://firefox.settings.services.mozilla.com/v1/buckets/main/collections/translations-models/records";
pub const ATTACHMENTS: &str = "https://firefox-settings-attachments.cdn.mozilla.net/";
pub const EVENT_PROGRESS: &str = "translation://device-progress";
const RECORDS_MAX_AGE_SECS: u64 = 24 * 3600;

/// Mozilla's language code for ours, and back (Mozilla's `zh` is Simplified).
pub fn to_mozilla(code: &str) -> &str {
    match code {
        "zh-Hans" => "zh",
        c => c,
    }
}

pub fn from_mozilla(code: &str) -> &str {
    match code {
        "zh" => "zh-Hans",
        c => c,
    }
}

/// One published file of a model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Rec {
    pub from: String,
    pub to: String,
    pub version: String,
    /// `model`, `lex`, `vocab`, `srcvocab` or `trgvocab`.
    pub kind: String,
    pub filename: String,
    pub hash: String,
    pub size: u64,
    pub location: String,
}

/// `2.1` > `2.0` > `2.0a1`: numbers by part, a letter suffix (a prerelease) sorts lower.
fn version_key(v: &str) -> (Vec<u64>, bool) {
    let pre = v.chars().any(|c| c.is_ascii_alphabetic());
    let nums = v
        .split('.')
        .map(|p| {
            p.chars()
                .take_while(char::is_ascii_digit)
                .collect::<String>()
                .parse()
                .unwrap_or(0)
        })
        .collect();
    (nums, !pre)
}

pub fn parse_records(json: &str) -> Vec<Rec> {
    let Ok(v) = serde_json::from_str::<serde_json::Value>(json) else {
        return vec![];
    };
    let s = |r: &serde_json::Value, k: &str| r.get(k).and_then(|x| x.as_str()).map(str::to_string);
    v.get("data")
        .and_then(|d| d.as_array())
        .map(|a| {
            a.iter()
                .filter_map(|r| {
                    let att = r.get("attachment")?;
                    Some(Rec {
                        from: s(r, "fromLang")?,
                        to: s(r, "toLang")?,
                        version: s(r, "version")?,
                        kind: s(r, "fileType")?,
                        filename: s(att, "filename")?,
                        hash: s(att, "hash")?,
                        size: att.get("size")?.as_u64()?,
                        location: s(att, "location")?,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

/// The files to download for `from` → `to`: the newest stable version that has a model, a word list and its
/// vocabulary (one shared, or one per side).
pub fn pick_files(recs: &[Rec], from: &str, to: &str) -> Vec<Rec> {
    let of: Vec<&Rec> = recs.iter().filter(|r| r.from == from && r.to == to).collect();
    let mut versions: Vec<&str> = of
        .iter()
        .filter(|r| r.kind == "model")
        .map(|r| r.version.as_str())
        .collect();
    versions.sort_by_key(|v| std::cmp::Reverse(version_key(v)));
    for v in versions {
        let at: Vec<&&Rec> = of.iter().filter(|r| r.version == v).collect();
        let get = |k: &str| at.iter().find(|r| r.kind == k).map(|r| (***r).clone());
        let (Some(model), Some(lex)) = (get("model"), get("lex")) else {
            continue;
        };
        let mut out = vec![model, lex];
        if let Some(vocab) = get("vocab") {
            out.push(vocab);
        } else if let (Some(a), Some(b)) = (get("srcvocab"), get("trgvocab")) {
            out.extend([a, b]);
        } else {
            continue;
        }
        return out;
    }
    vec![]
}

/// Every pair that has a usable model, with its total size.
pub fn pairs(recs: &[Rec]) -> Vec<(String, String, u64, String)> {
    let mut keys: BTreeMap<(String, String), ()> = BTreeMap::new();
    for r in recs.iter().filter(|r| r.kind == "model") {
        keys.insert((r.from.clone(), r.to.clone()), ());
    }
    keys.into_keys()
        .filter_map(|(f, t)| {
            let files = pick_files(recs, &f, &t);
            (!files.is_empty()).then(|| {
                let bytes = files.iter().map(|r| r.size).sum();
                let v = files[0].version.clone();
                (f, t, bytes, v)
            })
        })
        .collect()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Manifest {
    version: String,
    bytes: u64,
    /// kind → file name.
    files: BTreeMap<String, String>,
}

fn models_dir(app: &AppHandle) -> Result<PathBuf, AppError> {
    Ok(app
        .path()
        .app_data_dir()
        .map_err(|e| AppError::Io(e.to_string()))?
        .join("translation-models"))
}

fn pair_dir(root: &Path, from: &str, to: &str) -> PathBuf {
    root.join(format!("{}-{}", to_mozilla(from), to_mozilla(to)))
}

fn manifest(root: &Path, from: &str, to: &str) -> Option<Manifest> {
    serde_json::from_str(&std::fs::read_to_string(pair_dir(root, from, to).join("manifest.json")).ok()?).ok()
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct DevicePair {
    pub from: String,
    pub to: String,
    pub from_name: String,
    pub to_name: String,
    pub bytes: f64,
    pub installed: bool,
    pub version: String,
}

fn name_of(code: &str) -> String {
    language(code).map_or_else(|| code.to_string(), |l| l.name.to_string())
}

/// The published records, from the cache file when it is fresh, else from Mozilla (and then cached).
async fn records(state: &TranslationState, root: &Path, refresh: bool) -> Vec<Rec> {
    let file = root.join("records.json");
    let fresh = std::fs::metadata(&file)
        .and_then(|m| m.modified())
        .ok()
        .and_then(|t| t.elapsed().ok())
        .is_some_and(|age| age.as_secs() < RECORDS_MAX_AGE_SECS);
    if fresh && !refresh {
        if let Ok(text) = std::fs::read_to_string(&file) {
            let r = parse_records(&text);
            if !r.is_empty() {
                return r;
            }
        }
    }
    let got = state
        .engine
        .get(RECORDS_URL.to_string(), vec![], std::time::Duration::from_secs(30))
        .await;
    if let Ok(reply) = got {
        if reply.status == 200 {
            let r = parse_records(&reply.body);
            if !r.is_empty() {
                let _ = std::fs::create_dir_all(root);
                let _ = std::fs::write(&file, &reply.body);
                return r;
            }
        }
    }
    // Offline: whatever was cached, however old.
    std::fs::read_to_string(&file)
        .map(|t| parse_records(&t))
        .unwrap_or_default()
}

/// Published pairs and the ones downloaded (those work offline).
#[tauri::command]
#[specta::specta]
pub async fn translation_device_pairs(
    app: AppHandle,
    state: State<'_, Arc<TranslationState>>,
    refresh: bool,
) -> Result<Vec<DevicePair>, AppError> {
    let root = models_dir(&app)?;
    let recs = records(&state, &root, refresh).await;
    let mut out: Vec<DevicePair> = pairs(&recs)
        .into_iter()
        .map(|(f, t, bytes, version)| {
            let (f, t) = (from_mozilla(&f).to_string(), from_mozilla(&t).to_string());
            DevicePair {
                installed: manifest(&root, &f, &t).is_some(),
                from_name: name_of(&f),
                to_name: name_of(&t),
                from: f,
                to: t,
                bytes: bytes as f64,
                version,
            }
        })
        .collect();
    // Installed pairs that the (offline, empty) list lacks.
    if let Ok(rd) = std::fs::read_dir(&root) {
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            let Some((f, t)) = n.split_once('-') else { continue };
            let (f, t) = (from_mozilla(f).to_string(), from_mozilla(t).to_string());
            if out.iter().any(|p| p.from == f && p.to == t) {
                continue;
            }
            if let Some(m) = manifest(&root, &f, &t) {
                out.push(DevicePair {
                    from_name: name_of(&f),
                    to_name: name_of(&t),
                    from: f,
                    to: t,
                    bytes: m.bytes as f64,
                    installed: true,
                    version: m.version,
                });
            }
        }
    }
    out.sort_by(|a, b| (a.from_name.as_str(), a.to_name.as_str()).cmp(&(b.from_name.as_str(), b.to_name.as_str())));
    Ok(out)
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct DeviceProgress {
    pub from: String,
    pub to: String,
    pub done: f64,
    pub total: f64,
}

#[tauri::command]
#[specta::specta]
pub async fn translation_device_download(
    app: AppHandle,
    state: State<'_, Arc<TranslationState>>,
    from: String,
    to: String,
) -> Result<(), AppError> {
    let root = models_dir(&app)?;
    if manifest(&root, &from, &to).is_some() {
        return Ok(());
    }
    let recs = records(&state, &root, false).await;
    let files = pick_files(&recs, to_mozilla(&from), to_mozilla(&to));
    if files.is_empty() {
        return Err(AppError::NotFound("Mozilla has no model for this language pair".into()));
    }
    let net = yorin_net::user::shared().ok_or_else(|| AppError::Network("No network".into()))?;
    let dir = pair_dir(&root, &from, &to);
    tokio::fs::create_dir_all(&dir).await?;
    let total: f64 = files.iter().map(|f| f.size as f64).sum();
    let mut done = 0.0;
    let mut names = BTreeMap::new();
    let emit = |done: f64| {
        let _ = app.emit(
            EVENT_PROGRESS,
            DeviceProgress {
                from: from.clone(),
                to: to.clone(),
                done,
                total,
            },
        );
    };
    let result: Result<(), AppError> = async {
        for f in &files {
            let target = dir.join(&f.filename);
            let mut stream = net
                .open(yorin_net::Request::get(format!("{ATTACHMENTS}{}", f.location)))
                .await?;
            if stream.status != 200 {
                return Err(AppError::Network(format!(
                    "The model download failed ({}).",
                    stream.status
                )));
            }
            let mut hash = Sha256::new();
            let part = target.with_extension("part");
            let mut out = tokio::fs::File::create(&part).await?;
            while let Some(chunk) = stream.chunk().await? {
                hash.update(&chunk);
                tokio::io::AsyncWriteExt::write_all(&mut out, &chunk).await?;
                done += chunk.len() as f64;
                emit(done);
            }
            tokio::io::AsyncWriteExt::flush(&mut out).await?;
            drop(out);
            let got: String = hash.finalize().iter().map(|b| format!("{b:02x}")).collect();
            if got != f.hash {
                let _ = tokio::fs::remove_file(&part).await;
                return Err(AppError::Integrity(format!(
                    "The downloaded model {} did not match its checksum.",
                    f.filename
                )));
            }
            tokio::fs::rename(&part, &target).await?;
            names.insert(f.kind.clone(), f.filename.clone());
        }
        let m = Manifest {
            version: files[0].version.clone(),
            bytes: files.iter().map(|f| f.size).sum(),
            files: names,
        };
        tokio::fs::write(dir.join("manifest.json"), serde_json::to_vec(&m).unwrap_or_default()).await?;
        Ok(())
    }
    .await;
    if result.is_err() {
        // Nothing half-downloaded stays (no manifest means "not installed", but the files are 50 MB).
        let _ = tokio::fs::remove_dir_all(&dir).await;
    }
    result
}

#[tauri::command]
#[specta::specta]
pub async fn translation_device_delete(app: AppHandle, from: String, to: String) -> Result<(), AppError> {
    let dir = pair_dir(&models_dir(&app)?, &from, &to);
    if dir.is_dir() {
        tokio::fs::remove_dir_all(dir).await?;
    }
    Ok(())
}

/// One file of an installed pair as raw bytes (`model`, `lex`, and `vocab` when both sides share one, else `srcvocab` and `trgvocab`).
#[tauri::command]
#[specta::specta]
pub async fn translation_device_file(
    app: AppHandle,
    from: String,
    to: String,
    kind: String,
) -> Result<tauri::ipc::Response, AppError> {
    let root = models_dir(&app)?;
    let m =
        manifest(&root, &from, &to).ok_or_else(|| AppError::NotFound("This language pair is not downloaded".into()))?;
    let name = m
        .files
        .get(&kind)
        .ok_or_else(|| AppError::NotFound("No such model file".into()))?;
    let bytes = tokio::fs::read(pair_dir(&root, &from, &to).join(name)).await?;
    Ok(tauri::ipc::Response::new(bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"{"data":[
      {"fromLang":"ja","toLang":"en","version":"2.0a1","fileType":"model","attachment":{"filename":"m1","hash":"h1","size":10,"location":"l1"}},
      {"fromLang":"ja","toLang":"en","version":"2.0a1","fileType":"lex","attachment":{"filename":"x1","hash":"h2","size":2,"location":"l2"}},
      {"fromLang":"ja","toLang":"en","version":"2.0a1","fileType":"vocab","attachment":{"filename":"v1","hash":"h3","size":1,"location":"l3"}},
      {"fromLang":"ja","toLang":"en","version":"2.1","fileType":"model","attachment":{"filename":"m2","hash":"h4","size":20,"location":"l4"}},
      {"fromLang":"ja","toLang":"en","version":"2.1","fileType":"lex","attachment":{"filename":"x2","hash":"h5","size":4,"location":"l5"}},
      {"fromLang":"ja","toLang":"en","version":"2.1","fileType":"vocab","attachment":{"filename":"v2","hash":"h6","size":2,"location":"l6"}},
      {"fromLang":"en","toLang":"ja","version":"2.3","fileType":"model","attachment":{"filename":"m3","hash":"h7","size":30,"location":"l7"}},
      {"fromLang":"en","toLang":"ja","version":"2.3","fileType":"lex","attachment":{"filename":"x3","hash":"h8","size":6,"location":"l8"}},
      {"fromLang":"en","toLang":"ja","version":"2.3","fileType":"srcvocab","attachment":{"filename":"s3","hash":"h9","size":3,"location":"l9"}},
      {"fromLang":"en","toLang":"ja","version":"2.3","fileType":"trgvocab","attachment":{"filename":"t3","hash":"h10","size":3,"location":"l10"}},
      {"fromLang":"en","toLang":"fr","version":"1.0","fileType":"model","attachment":{"filename":"m4","hash":"h11","size":1,"location":"l11"}}
    ]}"#;

    #[test]
    fn picks_newest_stable_files_and_skips_incomplete_pairs() {
        let recs = parse_records(SAMPLE);
        assert_eq!(recs.len(), 11);
        let ja = pick_files(&recs, "ja", "en");
        assert_eq!(
            ja.iter().map(|r| r.filename.as_str()).collect::<Vec<_>>(),
            ["m2", "x2", "v2"]
        );
        let en = pick_files(&recs, "en", "ja");
        assert_eq!(
            en.iter().map(|r| r.filename.as_str()).collect::<Vec<_>>(),
            ["m3", "x3", "s3", "t3"]
        );
        assert!(pick_files(&recs, "en", "fr").is_empty(), "no lex or vocab");
        let p = pairs(&recs);
        assert_eq!(p.len(), 2);
        assert_eq!((p[0].0.as_str(), p[0].1.as_str(), p[0].2), ("en", "ja", 42));
        assert_eq!((p[1].0.as_str(), p[1].2), ("ja", 26));
    }

    #[test]
    fn version_order() {
        assert!(version_key("2.1") > version_key("2.0"));
        assert!(version_key("2.0") > version_key("2.0a1"));
        assert!(version_key("10.0") > version_key("9.9"));
    }

    #[test]
    fn mozilla_codes() {
        assert_eq!(to_mozilla("zh-Hans"), "zh");
        assert_eq!(from_mozilla("zh"), "zh-Hans");
        assert_eq!(from_mozilla("ja"), "ja");
    }
}
