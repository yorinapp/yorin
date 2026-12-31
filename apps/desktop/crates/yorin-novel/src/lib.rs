#![recursion_limit = "256"]
//! Yorin's Novels logic (`docs/NOVELS_PLAN.md`), with no Tauri in it:
//!
//! - **Engine** (`engine.rs`): one QuickJS runtime per installed LNReader plugin on its own thread, running the shared
//!   host shim `shared/novel-runtime/dist` (`__novelHost` / `__novelRuntime`).
//! - **Repos** (`repo.rs`): the LNReader `plugins.json` index; trust on first use (no signatures exist).
//! - **Manager** (`manager.rs`): installed plugins on disk, re-hashed at launch, repo list, catalog.
//! - **EPUB** (`epub.rs`): zip, OPF, nav or NCX, chapter list, resources.
//! - **Service** (`service.rs`): what the app does with them over the database: browse cards, details refresh,
//!   chapter text (download, plugin or EPUB), downloads on disk, EPUB import.
//! - **Books** (`books.rs`): Open Library and Google Books search and trending, the merged book, and the "Find a copy"
//!   matching rules.
//! - **Details** (`details.rs`): details from catalogs for the title page (auto-match scoring, the stored link, the
//!   parsers of the recorded catalog answers, the cache rules; `contracts/fixtures/novels/details/`).
//! - **Place** (`place.rs`): a downloaded book file takes its files-only entry's place in the library
//!   (`contracts/fixtures/novels/download/replace-cases.json`).
//! - **Ids** (`ids.rs`): source ids and keys (`contracts/fixtures/novels/ids.json`).

pub mod bookfile;
pub mod books;
pub mod browser;
pub mod contents;
pub mod details;
pub mod engine;
pub mod epub;
pub mod font;
pub mod gutenberg;
pub mod ids;
pub mod ireader;
pub mod mana;
pub mod manager;
pub mod opds;
pub mod place;
pub mod reader_prefs;
pub mod repo;
pub mod service;
pub mod settings;
pub mod trace;

use std::{
    collections::HashMap,
    future::Future,
    pin::Pin,
    sync::{Arc, Mutex},
    time::Duration,
};

use serde::{Deserialize, Deserializer, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};

pub use engine::NovelEngine;
pub use ids::{item_key, lnreader_source_id, local_book_url, local_source_id, unit_key};
pub use manager::Manager;

/// The shim files, byte copies of `shared/novel-runtime/dist` (never edited here).
pub const PRELUDE: &str = include_str!("../../../../../shared/novel-runtime/dist/prelude.js");
pub const VENDOR: &str = include_str!("../../../../../shared/novel-runtime/dist/vendor.js");
pub const RUNTIME: &str = include_str!("../../../../../shared/novel-runtime/dist/runtime.js");
/// Their pins (`dist/SHA256SUMS`, `shasum -a 256` format).
pub const SHA256SUMS: &str = include_str!("../../../../../shared/novel-runtime/dist/SHA256SUMS");

pub type BoxFuture<T> = Pin<Box<dyn Future<Output = T> + Send>>;

/// Where a plugin's HTTP requests go. The app gives the guarded `yorin_net::Net`; tests give recorded fixtures.
pub trait Transport: Send + Sync + 'static {
    fn send(&self, request: yorin_net::Request) -> BoxFuture<Result<yorin_net::Response, yorin_net::NetError>>;
    /// The same for a request a plugin made (its id lets the app list the hosts a plugin uses).
    fn send_for(
        &self,
        _plugin_id: &str,
        request: yorin_net::Request,
    ) -> BoxFuture<Result<yorin_net::Response, yorin_net::NetError>> {
        self.send(request)
    }
}

impl Transport for Arc<yorin_net::Net> {
    fn send(&self, request: yorin_net::Request) -> BoxFuture<Result<yorin_net::Response, yorin_net::NetError>> {
        let net = self.clone();
        Box::pin(async move { yorin_net::Net::send(&net, request).await })
    }
}

/// A plugin's key-value storage (`@libs/storage`): JSON strings per key, kept per plugin id. Called on the plugin's
/// thread, so keep it quick.
pub trait PluginStorage: Send + Sync + 'static {
    fn get(&self, plugin_id: &str, key: &str) -> Option<String>;
    fn set(&self, plugin_id: &str, key: &str, json: &str);
    fn remove(&self, plugin_id: &str, key: &str);
    fn keys(&self, plugin_id: &str) -> Vec<String>;
    fn clear(&self, plugin_id: &str);
}

#[derive(Default)]
pub struct MemoryStorage(Mutex<HashMap<(String, String), String>>);

impl MemoryStorage {
    fn lock(&self) -> std::sync::MutexGuard<'_, HashMap<(String, String), String>> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl PluginStorage for MemoryStorage {
    fn get(&self, plugin_id: &str, key: &str) -> Option<String> {
        self.lock().get(&(plugin_id.to_string(), key.to_string())).cloned()
    }
    fn set(&self, plugin_id: &str, key: &str, json: &str) {
        self.lock()
            .insert((plugin_id.to_string(), key.to_string()), json.to_string());
    }
    fn remove(&self, plugin_id: &str, key: &str) {
        self.lock().remove(&(plugin_id.to_string(), key.to_string()));
    }
    fn keys(&self, plugin_id: &str) -> Vec<String> {
        let mut keys: Vec<String> = self
            .lock()
            .keys()
            .filter(|(p, _)| p == plugin_id)
            .map(|(_, k)| k.clone())
            .collect();
        keys.sort();
        keys
    }
    fn clear(&self, plugin_id: &str) {
        self.lock().retain(|(p, _), _| p != plugin_id);
    }
}

/// What a plugin's `resolveBookFile` reports through `@libs/progress` (already sanitised and clamped by the runtime;
/// `phase` is one of preparing, checking, waiting, resolving, downloading).
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolveProgress {
    pub phase: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub remaining_seconds: Option<u32>,
}

/// Receives a running `resolveBookFile`'s progress (called on the plugin's thread: keep it quick).
pub type ProgressSink = Arc<dyn Fn(ResolveProgress) + Send + Sync>;

/// Per-call limits.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Limits {
    pub memory_bytes: usize,
    /// One `invoke` (network included); synchronous script time is cut by an interrupt at the same limit.
    pub call_timeout: Duration,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            memory_bytes: 128 * 1024 * 1024,
            call_timeout: Duration::from_secs(60),
        }
    }
}

pub type LogFn = Arc<dyn Fn(&str, &str, &str) + Send + Sync>;

/// What a plugin needs from the app.
#[derive(Clone)]
pub struct HostEnv {
    pub transport: Arc<dyn Transport>,
    pub storage: Arc<dyn PluginStorage>,
    pub runtime: tokio::runtime::Handle,
    pub limits: Limits,
    /// `(plugin id, level, message)`.
    pub log: LogFn,
}

impl HostEnv {
    pub fn new(
        transport: Arc<dyn Transport>,
        storage: Arc<dyn PluginStorage>,
        runtime: tokio::runtime::Handle,
    ) -> Self {
        Self {
            transport,
            storage,
            runtime,
            limits: Limits::default(),
            log: Arc::new(|id, level, message| {
                if level == "error" || level == "warn" {
                    eprintln!("[novel.{id}] {level}: {message}");
                }
            }),
        }
    }
}

/// The `kind` of a failure the runtime reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ErrorKind {
    /// The plugin `require`d a module the shim does not provide.
    MissingModule,
    /// A browser check (Cloudflare) was seen. Never bypassed: the user solves it in a web view.
    Challenge,
    /// The site refused with its own block page (Cloudflare's "Sorry, you have been blocked"): no check passes it,
    /// so the app offers Try again and the system browser, never the challenge window.
    Blocked,
    /// Network failure or a non-2xx status through `fetchText`.
    Http,
    /// Anything else the plugin threw.
    Plugin,
}

#[derive(Debug, thiserror::Error, Clone, PartialEq, Eq)]
pub enum NovelError {
    #[error("{message}")]
    /// `url`: for a challenge, the address that showed the check (the challenge window opens there).
    Call {
        kind: ErrorKind,
        message: String,
        url: Option<String>,
    },
    #[error("The plugin did not load: {0}")]
    Load(String),
    #[error("{method} did not finish in {seconds} s")]
    Timeout { method: String, seconds: u64 },
    #[error("{method} returned unexpected data: {reason}")]
    InvalidResult { method: String, reason: String },
    #[error("The plugin stopped")]
    Closed,
    /// The caller stopped the call (a download cancelled while its file was being resolved).
    #[error("Download cancelled.")]
    Cancelled,
    #[error("{0}")]
    Repository(String),
    #[error("The file changed since it was installed (expected {expected}, found {actual})")]
    Integrity { expected: String, actual: String },
    #[error("{0}")]
    Io(String),
    #[error("Not an EPUB: {0}")]
    Epub(String),
    /// A source, novel or chapter that is not there (a plugin that is not installed, a removed row).
    #[error("{0}")]
    NotFound(String),
}

impl NovelError {
    /// The error kind of a failed call, if it was one.
    pub fn kind(&self) -> Option<ErrorKind> {
        match self {
            NovelError::Call { kind, .. } => Some(*kind),
            _ => None,
        }
    }
}

/// `{"error":{"message","kind"}}` as the runtime writes it, if `value` is one.
pub(crate) fn error_of(value: &Value) -> Option<NovelError> {
    let error = value.as_object()?.get("error")?.as_object()?;
    let kind = match error.get("kind").and_then(Value::as_str) {
        Some("missingModule") => ErrorKind::MissingModule,
        Some("challenge") => ErrorKind::Challenge,
        Some("blocked") => ErrorKind::Blocked,
        Some("http") => ErrorKind::Http,
        _ => ErrorKind::Plugin,
    };
    let message = error
        .get("message")
        .and_then(Value::as_str)
        .unwrap_or("Unknown plugin error")
        .to_string();
    let url = error
        .get("url")
        .and_then(Value::as_str)
        .filter(|u| u.starts_with("https://") || u.starts_with("http://"))
        .map(str::to_string);
    Some(NovelError::Call { kind, message, url })
}

pub fn sha256_hex(data: &[u8]) -> String {
    ids::hex(&Sha256::digest(data))
}

/// `dist` files against `SHA256SUMS`; the engine refuses to start on a mismatch.
pub fn check_runtime_pins() -> Result<(), String> {
    for (name, text) in [("prelude.js", PRELUDE), ("vendor.js", VENDOR), ("runtime.js", RUNTIME)] {
        let expected = SHA256SUMS
            .lines()
            .filter_map(|l| l.split_once(char::is_whitespace))
            .find(|(_, file)| file.trim().trim_start_matches('*') == name)
            .map(|(hash, _)| hash.trim())
            .ok_or_else(|| format!("{name} is not in SHA256SUMS"))?;
        let actual = sha256_hex(text.as_bytes());
        if actual != expected {
            return Err(format!("{name} does not match SHA256SUMS ({actual} != {expected})"));
        }
    }
    Ok(())
}

// ── Typed results (LNReader's `NovelItem`, `SourceNovel`, `ChapterItem`, `SourcePage`) ────────────────────────────

/// A novel in a list.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NovelItem {
    pub name: String,
    pub path: String,
    #[serde(default, deserialize_with = "lenient_string")]
    pub cover: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChapterItem {
    pub name: String,
    pub path: String,
    #[serde(default, deserialize_with = "lenient_string")]
    pub release_time: Option<String>,
    #[serde(default, deserialize_with = "lenient_f64")]
    pub chapter_number: Option<f64>,
    /// The page of a paged plugin this chapter came from.
    #[serde(default, deserialize_with = "lenient_string")]
    pub page: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceNovel {
    pub path: String,
    pub name: String,
    #[serde(default, deserialize_with = "lenient_string")]
    pub cover: Option<String>,
    /// Comma separated, as plugins write it.
    #[serde(default, deserialize_with = "lenient_string")]
    pub genres: Option<String>,
    #[serde(default, deserialize_with = "lenient_string")]
    pub summary: Option<String>,
    #[serde(default, deserialize_with = "lenient_string")]
    pub author: Option<String>,
    #[serde(default, deserialize_with = "lenient_string")]
    pub artist: Option<String>,
    #[serde(default, deserialize_with = "lenient_string")]
    pub status: Option<String>,
    #[serde(default, deserialize_with = "lenient_f64")]
    pub rating: Option<f64>,
    #[serde(default, deserialize_with = "null_default")]
    pub chapters: Vec<ChapterItem>,
    /// Set by paged plugins: the chapters of the other pages come from `parsePage`.
    #[serde(default, deserialize_with = "lenient_u32")]
    pub total_pages: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourcePage {
    #[serde(default, deserialize_with = "null_default")]
    pub chapters: Vec<ChapterItem>,
}

/// `describe()`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Describe {
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub site: String,
    /// The filters as the plugin declares them (`{key: {type, label, value, options?}}`), or `{}`.
    #[serde(default)]
    pub filters: Value,
    #[serde(default)]
    pub plugin_settings: Value,
    #[serde(default)]
    pub has_pages: bool,
    /// How the plugin's images are fetched (`{method?, headers?, body?}`), when it declares it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub image_request_init: Option<Value>,
    /// The plugin implements `getBookFiles` (the key is absent otherwise).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub book_files: Option<bool>,
    /// The plugin implements `resolveBookFile` (the key is absent otherwise).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub resolve_book_file: Option<bool>,
}

fn null_default<'de, D, T>(d: D) -> Result<T, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de> + Default,
{
    Ok(Option::<T>::deserialize(d)?.unwrap_or_default())
}

/// Plugins are loose about types: accept a number where a string is declared.
fn lenient_string<'de, D: Deserializer<'de>>(d: D) -> Result<Option<String>, D::Error> {
    Ok(match Value::deserialize(d)? {
        Value::String(s) => Some(s),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    })
}

fn lenient_f64<'de, D: Deserializer<'de>>(d: D) -> Result<Option<f64>, D::Error> {
    Ok(match Value::deserialize(d)? {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.trim().parse().ok(),
        _ => None,
    })
}

fn lenient_u32<'de, D: Deserializer<'de>>(d: D) -> Result<Option<u32>, D::Error> {
    Ok(lenient_f64(d)?.filter(|n| *n >= 0.0 && n.is_finite()).map(|n| n as u32))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn runtime_files_match_their_pins() {
        check_runtime_pins().unwrap();
    }

    #[test]
    fn lenient_types() {
        let item: ChapterItem =
            serde_json::from_str(r#"{"name":"a","path":"p","chapterNumber":"12.5","page":3,"releaseTime":null}"#)
                .unwrap();
        assert_eq!(item.chapter_number, Some(12.5));
        assert_eq!(item.page.as_deref(), Some("3"));
        assert_eq!(item.release_time, None);
    }
}
