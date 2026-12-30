//! The manga side of the app (M1): the database, the guarded network client, installed extensions and their
//! sources, the Local source, and the library update job. Commands are in `commands.rs`, images in `protocol.rs`.

pub mod aidoku;
pub mod commands;
pub mod custom_covers;
pub mod local;
pub mod mihon;
pub mod protocol;
pub mod shims;
pub mod suwayomi;

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, Mutex, RwLock},
};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use specta::Type;
use yorin_db::{manga as db, rusqlite::Connection};
use yorin_js::{Extension, HostEnv, Prefs};
use yorin_net::{Jar, Net, Request};

use crate::commands::AppError;

/// The Local source's id (Tachiyomi's `LocalSource.ID`).
pub const LOCAL_SOURCE_ID: i64 = 0;

pub type Db = Arc<Mutex<Connection>>;

pub struct LoadedExtension {
    pub ext: Extension,
    pub info: db::InstalledExtension,
}

/// How long a repo whose index couldn't be fetched is skipped when listing extensions.
pub const INDEX_RETRY: std::time::Duration = std::time::Duration::from_secs(300);

/// One entry of a repo's `index.json` (Tachiyomi `index.min.json` shape).
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IndexEntry {
    pub name: String,
    pub pkg: String,
    pub version_code: i64,
    pub version_name: String,
    pub lang: String,
    #[serde(default)]
    pub nsfw: serde_json::Value,
    #[serde(default)]
    pub api: Option<i64>,
    pub file: String,
    pub sha256: String,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub sources: Vec<IndexSource>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct IndexSource {
    pub name: String,
    pub lang: String,
    pub id: String,
    #[serde(default)]
    pub base_url: String,
}

impl IndexEntry {
    fn nsfw(&self) -> bool {
        self.nsfw.as_bool().unwrap_or(self.nsfw.as_i64() == Some(1))
    }
}

#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct LibraryUpdateError {
    pub manga_id: u32,
    pub title: String,
    pub message: String,
}

#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct LibraryUpdateProgress {
    pub running: bool,
    pub done: u32,
    pub total: u32,
    pub current: Option<String>,
    pub new_chapters: u32,
    /// Library titles the update rules left out (not due, unread, completed…).
    pub skipped: u32,
    pub errors: Vec<LibraryUpdateError>,
    pub finished_at: Option<f64>,
}

pub struct MangaState {
    pub db: Db,
    pub net: Arc<Net>,
    pub data_dir: PathBuf,
    pub cache_dir: PathBuf,
    pub extensions: RwLock<HashMap<String, Arc<LoadedExtension>>>,
    /// Source id → (extension, source index).
    pub sources: RwLock<HashMap<i64, (Arc<LoadedExtension>, usize)>>,
    pub broken: RwLock<HashMap<String, String>>,
    pub indexes: RwLock<HashMap<String, Vec<IndexEntry>>>,
    /// When fetching a repo's index last failed: listing extensions doesn't wait for it again until a refresh or
    /// [INDEX_RETRY] later (an unreachable repo made every Sources page load and action wait for its timeout).
    pub index_failed: RwLock<HashMap<String, std::time::Instant>>,
    /// Page lists of opened chapters, for the page protocol.
    pub pages: Mutex<HashMap<i64, Vec<yorin_js::models::Page>>>,
    /// Title pages the sources reported (`web_url`) while the app ran: (source id, title url) → page.
    pub web_links: Mutex<HashMap<(i64, String), String>>,
    pub update: Mutex<LibraryUpdateProgress>,
    /// Suwayomi servers and their sources (`suwayomi.rs`).
    pub suwayomi: suwayomi::Servers,
    /// Installed Aidoku sources (`aidoku.rs`).
    pub aidoku: aidoku::Sources,
    /// Mihon sources on the Yorin server's extension host (`mihon.rs`).
    pub mihon: mihon::Hosts,
    /// Aidoku source lists by repo URL, as last fetched.
    pub aidoku_lists: RwLock<HashMap<String, yorin_aidoku::SourceList>>,
    /// Paperback, Mana, Suwatte and Seanime repositories by address, as last read: what installing an entry needs.
    pub shim_entries: RwLock<HashMap<String, Vec<yorin_js::repo::ShimRepoEntry>>>,
}

struct DbPrefs(Db);

impl Prefs for DbPrefs {
    fn get(&self, source_id: i64, key: &str) -> Option<String> {
        let conn = self.0.lock().ok()?;
        db::pref_get(&conn, source_id, key).ok().flatten()
    }

    fn set(&self, source_id: i64, key: &str, json: Option<&str>) {
        if let Ok(conn) = self.0.lock() {
            let _ = db::pref_set(&conn, source_id, key, json);
        }
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect()
}

/// Base URL of a repo (the folder its index.json lives in).
pub fn repo_base(url: &str) -> String {
    match url.rfind('/') {
        Some(i) => url[..=i].to_string(),
        None => format!("{url}/"),
    }
}

impl MangaState {
    pub fn open(data_dir: PathBuf, cache_dir: PathBuf) -> Result<Self, AppError> {
        std::fs::create_dir_all(data_dir.join("extensions"))?;
        std::fs::create_dir_all(&cache_dir)?;
        let conn = yorin_db::open(data_dir.join("yorin.db"))?;
        custom_covers::init(&data_dir);
        let suwayomi = suwayomi::Servers::load(&conn);
        let mihon = mihon::Hosts::load(&conn);
        let jar = Arc::new(Jar::load(data_dir.join("cookies.json")));
        let net = Arc::new(Net::new(jar)?);
        Ok(Self {
            db: Arc::new(Mutex::new(conn)),
            net,
            data_dir,
            cache_dir,
            extensions: RwLock::new(HashMap::new()),
            sources: RwLock::new(HashMap::new()),
            broken: RwLock::new(HashMap::new()),
            indexes: RwLock::new(HashMap::new()),
            index_failed: RwLock::new(HashMap::new()),
            pages: Mutex::new(HashMap::new()),
            web_links: Mutex::new(HashMap::new()),
            update: Mutex::new(LibraryUpdateProgress::default()),
            suwayomi,
            aidoku: aidoku::Sources::default(),
            mihon,
            aidoku_lists: RwLock::new(HashMap::new()),
            shim_entries: RwLock::new(HashMap::new()),
        })
    }

    pub fn conn(&self) -> std::sync::MutexGuard<'_, Connection> {
        self.db.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn script_path(&self, pkg: &str) -> PathBuf {
        self.data_dir.join("extensions").join(format!("{pkg}.js"))
    }

    fn env(&self) -> HostEnv {
        let mut env = HostEnv::new(
            Arc::new(self.net.clone()),
            tauri::async_runtime::handle().inner().clone(),
        );
        env.prefs = Arc::new(DbPrefs(self.db.clone()));
        env.secure_prefs = Some(Arc::new(shims::KeychainPrefs));
        env.webview = Some(Arc::new(shims::TauriWebView));
        env
    }

    /// Loads one installed extension (re-hashing the script first: a changed file lands in "broken").
    fn load_extension(&self, info: db::InstalledExtension) -> Result<(), String> {
        let script = std::fs::read(self.script_path(&info.pkg)).map_err(|e| format!("script missing: {e}"))?;
        let hash = sha256_hex(&script);
        if hash != info.sha256 {
            return Err("The script changed on disk since it was installed".into());
        }
        let text = String::from_utf8(script).map_err(|_| "The script is not UTF-8".to_string())?;
        let ext = Extension::load(&text, &info.pkg, self.env()).map_err(|e| e.to_string())?;
        {
            let conn = self.conn();
            for s in &ext.sources {
                let _ = db::remember_source(&conn, s.id, &s.info.name, &s.info.lang);
            }
        }
        let loaded = Arc::new(LoadedExtension { ext, info });
        let mut sources = self.sources.write().unwrap_or_else(|e| e.into_inner());
        sources.retain(|_, (e, _)| e.info.pkg != loaded.info.pkg);
        for s in &loaded.ext.sources {
            sources.insert(s.id, (loaded.clone(), s.index));
        }
        self.extensions
            .write()
            .unwrap_or_else(|e| e.into_inner())
            .insert(loaded.info.pkg.clone(), loaded.clone());
        self.broken
            .write()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&loaded.info.pkg);
        Ok(())
    }

    /// Loads every installed extension (at launch, off the main thread).
    pub fn load_installed(&self) {
        let installed = db::installed_extensions(&self.conn()).unwrap_or_default();
        aidoku::load_installed(self, &installed);
        for info in installed.into_iter().filter(|i| !aidoku::is_package(&i.pkg)) {
            let pkg = info.pkg.clone();
            if let Err(e) = self.load_extension(info) {
                eprintln!("extension {pkg} is broken: {e}");
                self.broken.write().unwrap_or_else(|e| e.into_inner()).insert(pkg, e);
            }
        }
    }

    pub fn source(&self, id: i64) -> Result<(Arc<LoadedExtension>, usize), AppError> {
        self.sources
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .get(&id)
            .cloned()
            .ok_or_else(|| AppError::NotFound(format!("Source {id} is not installed")))
    }

    /// An installed extension's source or a Suwayomi server's source.
    pub fn knows_source(&self, id: i64) -> bool {
        self.source(id).is_ok() || self.suwayomi.is_source(id) || self.aidoku.is_source(id) || self.mihon.is_source(id)
    }

    /// Every source's name by id (extensions and Suwayomi servers), for backups.
    pub fn source_names(&self) -> Vec<(i64, String)> {
        let mut names: Vec<(i64, String)> = self
            .sources
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .iter()
            .map(|(id, (e, i))| (*id, e.ext.sources[*i].info.name.clone()))
            .collect();
        for r in self.suwayomi.records() {
            for s in &r.sources {
                names.push((yorin_suwayomi::source_id(r.server_id, &s.id), s.name.clone()));
            }
        }
        names.extend(self.aidoku.all().iter().map(|s| (s.id, s.name.clone())));
        names.extend(mihon::names(self));
        names
    }

    pub async fn fetch_index(&self, url: &str) -> Result<Vec<IndexEntry>, AppError> {
        let result = self.fetch_index_inner(url).await;
        let mut failed = self.index_failed.write().unwrap_or_else(|e| e.into_inner());
        match result {
            Ok(_) => failed.remove(url),
            Err(_) => failed.insert(url.to_string(), std::time::Instant::now()),
        };
        result
    }

    /// Drops what reading an index kept in memory.
    pub fn forget_index(&self, url: &str) {
        self.indexes.write().unwrap_or_else(|e| e.into_inner()).remove(url);
        self.aidoku_lists.write().unwrap_or_else(|e| e.into_inner()).remove(url);
        self.index_failed.write().unwrap_or_else(|e| e.into_inner()).remove(url);
    }

    /// Whether listing extensions should fetch this repo's index now: never fetched (or a refresh), and not one
    /// that failed in the last [INDEX_RETRY].
    /// The kind (`aidoku` or `yorin-js`) of each repo whose index was read this session, for backups
    /// (`ShioriExtras.mangaRepos`); repos not read yet take their kind from the installed extensions there.
    pub fn repo_kinds(&self) -> Vec<(String, String)> {
        let indexes = self.indexes.read().unwrap_or_else(|e| e.into_inner());
        indexes
            .keys()
            .filter_map(|url| self.repo_kind(url).map(|kind| (url.clone(), kind.to_string())))
            .collect()
    }

    /// The kind of one repo whose index was read this session, `None` when it wasn't.
    pub fn repo_kind(&self, url: &str) -> Option<&'static str> {
        if let Some(format) = db::repo_kind(&self.conn(), url).and_then(|k| yorin_js::shims::ShimFormat::parse(&k)) {
            return Some(format.id());
        }
        let lists = self.aidoku_lists.read().unwrap_or_else(|e| e.into_inner());
        let indexes = self.indexes.read().unwrap_or_else(|e| e.into_inner());
        let entries = indexes.get(url)?;
        let aidoku = lists.contains_key(url) || entries.iter().any(|e| aidoku::is_package(&e.pkg));
        Some(if aidoku {
            yorin_backup::manga_repos::AIDOKU
        } else {
            yorin_backup::manga_repos::YORIN_JS
        })
    }

    pub fn needs_index(&self, url: &str, refresh: bool) -> bool {
        if refresh {
            return true;
        }
        if self.indexes.read().unwrap_or_else(|e| e.into_inner()).contains_key(url) {
            return false;
        }
        self.index_failed
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .get(url)
            .is_none_or(|at| at.elapsed() >= INDEX_RETRY)
    }

    async fn fetch_index_inner(&self, url: &str) -> Result<Vec<IndexEntry>, AppError> {
        // A Paperback, Mana, Suwatte or Seanime repository: its sources list like any other repo's, and the
        // version they offer is what the update check compares.
        let shim = db::repo_kind(&self.conn(), url).and_then(|k| yorin_js::shims::ShimFormat::parse(&k));
        if let Some(format) = shim {
            return shims::fetch_index(self, format, url).await;
        }
        let resp = self
            .net
            .send(Request {
                ensure_success: true,
                ..Request::get(url)
            })
            .await?;
        // An Aidoku source list (an object with sources) or a Yorin extension index (an array).
        let entries: Vec<IndexEntry> = if yorin_aidoku::SourceList::is_aidoku_list(&resp.body) {
            let list = yorin_aidoku::SourceList::parse(&resp.body)?;
            let entries = aidoku::index_entries(&list, url);
            self.aidoku_lists
                .write()
                .unwrap_or_else(|e| e.into_inner())
                .insert(url.to_string(), list);
            entries
        } else {
            serde_json::from_slice(&resp.body)
                .map_err(|e| AppError::Integrity(format!("Not an extension repo (index.json): {e}")))?
        };
        self.indexes
            .write()
            .unwrap_or_else(|e| e.into_inner())
            .insert(url.to_string(), entries.clone());
        Ok(entries)
    }

    /// Downloads, verifies (sha256 from the index) and loads an extension.
    pub async fn install(&self, pkg: &str, repo_url: &str) -> Result<(), AppError> {
        let known = self
            .indexes
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .get(repo_url)
            .cloned();
        let index = match known {
            Some(i) => i,
            None => self.fetch_index(repo_url).await?,
        };
        let entry = index
            .into_iter()
            .find(|e| e.pkg == pkg)
            .ok_or_else(|| AppError::NotFound(format!("{pkg} is not in {repo_url}")))?;
        if aidoku::is_package(pkg) {
            return aidoku::install(self, &entry, repo_url).await;
        }
        if shims::is_package(pkg) {
            return shims::install(self, pkg, repo_url).await;
        }
        if entry.api.unwrap_or(1) > yorin_js::HOST_API_LEVEL as i64 {
            return Err(AppError::Integrity(format!(
                "{} needs host API {}; this app provides {}. Update the app.",
                entry.name,
                entry.api.unwrap_or(1),
                yorin_js::HOST_API_LEVEL
            )));
        }
        let base = repo_base(repo_url);
        let resp = self
            .net
            .send(Request {
                ensure_success: true,
                ..Request::get(format!("{base}{}", entry.file))
            })
            .await?;
        let actual = sha256_hex(&resp.body);
        if !actual.eq_ignore_ascii_case(&entry.sha256) {
            return Err(AppError::Integrity(format!(
                "The downloaded extension does not match the repository (expected {}, got {actual}).",
                entry.sha256
            )));
        }
        tokio::fs::write(self.script_path(pkg), &resp.body).await?;
        let info = db::InstalledExtension {
            pkg: entry.pkg.clone(),
            name: entry.name.clone(),
            lang: entry.lang.clone(),
            nsfw: entry.nsfw(),
            version_code: entry.version_code,
            version_name: entry.version_name.clone(),
            api: entry.api.unwrap_or(1),
            repo_url: repo_url.to_string(),
            sha256: actual,
            icon_url: entry.icon.as_ref().map(|i| format!("{base}{i}")),
            sources_json: serde_json::to_string(&entry.sources).unwrap_or_else(|_| "[]".into()),
        };
        // Evaluating the script takes a few milliseconds; the extension then lives on its own thread.
        let loaded = self.load_extension(info.clone());
        loaded.map_err(AppError::Source)?;
        db::save_extension(&self.conn(), &info)?;
        Ok(())
    }

    pub fn uninstall(&self, pkg: &str) -> Result<(), AppError> {
        db::remove_extension(&self.conn(), pkg)?;
        self.extensions.write().unwrap_or_else(|e| e.into_inner()).remove(pkg);
        self.sources
            .write()
            .unwrap_or_else(|e| e.into_inner())
            .retain(|_, (e, _)| e.info.pkg != pkg);
        self.broken.write().unwrap_or_else(|e| e.into_inner()).remove(pkg);
        if aidoku::is_package(pkg) {
            aidoku::uninstall(self, pkg);
        } else {
            let _ = std::fs::remove_file(self.script_path(pkg));
        }
        Ok(())
    }

    /// The URL prefix the webview loads custom-scheme resources from.
    pub fn asset_base() -> &'static str {
        if cfg!(windows) {
            "http://yorin.localhost/"
        } else {
            "yorin://localhost/"
        }
    }

    pub fn cover_url(manga_id: u32, thumbnail: Option<&str>) -> Option<String> {
        if let Some(custom) = custom_covers::version(manga_id) {
            return Some(format!("{}cover/{manga_id}?c={custom}", Self::asset_base()));
        }
        let t = thumbnail?;
        let v = &sha256_hex(t.as_bytes())[..10];
        Some(format!("{}cover/{manga_id}?v={v}", Self::asset_base()))
    }
}
