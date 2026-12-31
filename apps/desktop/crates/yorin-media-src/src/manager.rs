//! Installed media sources and their repositories (`MediaSourceManager.swift`).
//!
//! Each installed source lives in `<dir>/<source id>/source.js` with `source.json` (the repo entry and the
//! script's SHA-256). Scripts are re-hashed at every launch; a changed or unloadable file lands in
//! [`Manager::broken`]. Our repos' scripts must match their `sha256`; Zangetsu scripts are trusted on first use
//! (a different script under the same version is refused).

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, RwLock},
    time::{SystemTime, UNIX_EPOCH},
};

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

use crate::{
    repo::{self, RepoEntry, RepoFormat, RepoIndex, SemVer},
    setting_values, sha256_hex,
    shims::Shim,
    HostEnv, LoadOptions, MediaError, MediaSource, SettingDef, SettingsStore, MEDIA_API,
};

/// A row of `media_source_repo`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepoRecord {
    pub url: String,
    pub name: String,
    /// `shiori` or `zangetsu`.
    pub kind: String,
}

/// Where repos and one-time flags are kept (the database in the app).
pub trait RepoStore: Send + Sync + 'static {
    fn repos(&self) -> Vec<RepoRecord>;
    fn save_repo(&self, repo: &RepoRecord);
    fn remove_repo(&self, url: &str);
    fn flag(&self, key: &str) -> bool;
    fn set_flag(&self, key: &str);
}

/// In-memory repo store (tests).
#[derive(Default)]
pub struct MemoryRepoStore {
    repos: RwLock<Vec<RepoRecord>>,
    flags: RwLock<Vec<String>>,
}

impl RepoStore for MemoryRepoStore {
    fn repos(&self) -> Vec<RepoRecord> {
        self.repos.read().map(|r| r.clone()).unwrap_or_default()
    }
    fn save_repo(&self, repo: &RepoRecord) {
        if let Ok(mut r) = self.repos.write() {
            r.retain(|x| x.url != repo.url);
            r.push(repo.clone());
        }
    }
    fn remove_repo(&self, url: &str) {
        if let Ok(mut r) = self.repos.write() {
            r.retain(|x| x.url != url);
        }
    }
    fn flag(&self, key: &str) -> bool {
        self.flags.read().map(|f| f.iter().any(|k| k == key)).unwrap_or(false)
    }
    fn set_flag(&self, key: &str) {
        if let Ok(mut f) = self.flags.write() {
            f.push(key.to_string());
        }
    }
}

pub struct Installed {
    pub entry: RepoEntry,
    pub sha256: String,
    pub source: MediaSource,
}

impl Installed {
    pub fn id(&self) -> i64 {
        self.entry.id()
    }

    pub fn settings(&self) -> &[SettingDef] {
        &self.source.description.settings
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Broken {
    pub id: i64,
    pub name: String,
    pub reason: String,
}

#[derive(Debug, Clone)]
pub struct Available {
    pub entry: RepoEntry,
    pub installed: Option<RepoEntry>,
}

impl Available {
    pub fn has_update(&self) -> bool {
        self.installed.as_ref().is_some_and(|i| self.entry.is_newer_than(i))
    }
}

#[derive(Debug, Clone, Default)]
pub struct Catalog {
    pub available: Vec<Available>,
    /// `(repository, message)` per repo that failed.
    pub failures: Vec<(String, String)>,
}

#[derive(Serialize, Deserialize)]
struct Manifest {
    entry: RepoEntry,
    sha256: String,
}

const SCRIPT_FILE: &str = "source.js";
const MANIFEST_FILE: &str = "source.json";

pub struct Manager {
    dir: PathBuf,
    store: Arc<dyn RepoStore>,
    settings: Arc<dyn SettingsStore>,
    env: HostEnv,
    installed: RwLock<HashMap<i64, Arc<Installed>>>,
    broken: RwLock<HashMap<i64, Broken>>,
    /// Each repo's last index (or why it failed) and when, so opening Sources doesn't download every index again.
    index_cache: std::sync::Mutex<HashMap<String, CachedIndex>>,
}

/// A repo index (or why fetching it failed) and when it was fetched.
type CachedIndex = (std::time::Instant, Result<RepoIndex, String>);

/// How long a fetched repo index is reused by [`Manager::catalog`] without `reload`.
const INDEX_TTL: std::time::Duration = std::time::Duration::from_secs(600);
/// How long a repo whose index failed is not asked again (an unreachable repo cost every listing its timeout).
const INDEX_FAILED_TTL: std::time::Duration = std::time::Duration::from_secs(300);

/// `url?v=<token>`, so a CDN can't hand back a stale file.
pub fn cache_busting(url: &str, token: &str) -> String {
    match url::Url::parse(url) {
        Ok(mut u) => {
            u.query_pairs_mut().append_pair("v", token);
            u.to_string()
        }
        Err(_) => url.to_string(),
    }
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

impl Manager {
    pub fn new(dir: PathBuf, store: Arc<dyn RepoStore>, settings: Arc<dyn SettingsStore>, env: HostEnv) -> Self {
        Self {
            dir,
            store,
            settings,
            env,
            installed: RwLock::new(HashMap::new()),
            broken: RwLock::new(HashMap::new()),
            index_cache: std::sync::Mutex::new(HashMap::new()),
        }
    }

    // ── Repositories ──────────────────────────────────────────────────────────────────────────

    pub fn repositories(&self) -> Vec<RepoRecord> {
        self.store.repos()
    }

    /// Fetches and detects the format, then saves the row.
    pub async fn add_repository(&self, url: &str) -> Result<RepoIndex, MediaError> {
        let index = self.fetch_index(url, true).await?;
        self.store.save_repo(&RepoRecord {
            url: url.to_string(),
            name: index.name.clone(),
            kind: index.format.as_str().into(),
        });
        Ok(index)
    }

    /// What a repository offers, without saving it: its name, format and the sources merged with what is installed.
    pub async fn preview_repository(&self, url: &str) -> Result<(String, String, Catalog), MediaError> {
        let index = self.fetch_index(url, true).await?;
        let (name, kind) = (index.name.clone(), index.format.as_str().to_string());
        let record = RepoRecord {
            url: url.to_string(),
            name: name.clone(),
            kind: kind.clone(),
        };
        Ok((name, kind, self.assemble(&[record], vec![Some(Ok(index))])))
    }

    /// Forgets the repo; its installed sources stay.
    pub fn remove_repository(&self, url: &str) {
        self.store.remove_repo(url);
    }

    pub async fn fetch_index(&self, url: &str, reload: bool) -> Result<RepoIndex, MediaError> {
        let target = if reload {
            cache_busting(url, &now_secs().to_string())
        } else {
            url.to_string()
        };
        let data = self.download(&target, url).await?;
        repo::parse(&data, url)
    }

    /// A repo's index for listing: the cached one while it's fresh (a failure is remembered too), else fetched.
    async fn listed_index(&self, url: &str, reload: bool) -> Result<RepoIndex, String> {
        if !reload {
            let cache = self.index_cache.lock().unwrap_or_else(|e| e.into_inner());
            if let Some((at, result)) = cache.get(url) {
                let ttl = if result.is_ok() { INDEX_TTL } else { INDEX_FAILED_TTL };
                if at.elapsed() < ttl {
                    return result.clone();
                }
            }
        }
        let result = self.fetch_index(url, reload).await.map_err(|e| e.to_string());
        self.index_cache
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(url.to_string(), (std::time::Instant::now(), result.clone()));
        result
    }

    /// Everything all repos offer, merged with what is installed. The repos are asked at the same time.
    pub async fn catalog(&self, reload: bool) -> Catalog {
        let repos = self.store.repos();
        let results =
            futures_util::future::join_all(repos.iter().map(|record| self.listed_index(&record.url, reload))).await;
        self.assemble(&repos, results.into_iter().map(Some).collect())
    }

    /// What the repos' last answers offer, without asking anyone (a repo not answered yet is left out): what Sources
    /// shows when a slow repo hasn't answered in time. The listing keeps loading in the background.
    pub fn catalog_cached(&self) -> Catalog {
        let repos = self.store.repos();
        let cache = self.index_cache.lock().unwrap_or_else(|e| e.into_inner());
        let results = repos
            .iter()
            .map(|r| cache.get(&r.url).map(|(_, v)| v.clone()))
            .collect();
        drop(cache);
        self.assemble(&repos, results)
    }

    fn assemble(&self, repos: &[RepoRecord], results: Vec<Option<Result<RepoIndex, String>>>) -> Catalog {
        let mut catalog = Catalog::default();
        let installed = self.installed.read().map(|m| m.clone()).unwrap_or_default();
        for (record, result) in repos.iter().zip(results) {
            let Some(result) = result else { continue };
            match result {
                Ok(index) => catalog
                    .available
                    .extend(index.entries.into_iter().map(|entry| Available {
                        installed: installed.get(&entry.id()).map(|i| i.entry.clone()),
                        entry,
                    })),
                Err(e) => catalog.failures.push((record.url.clone(), e)),
            }
        }
        catalog
    }

    async fn download(&self, url: &str, shown: &str) -> Result<Vec<u8>, MediaError> {
        let mut request = yorin_net::Request::get(url);
        request.timeout = Some(std::time::Duration::from_secs(30));
        let response = self
            .env
            .transport
            .send(request)
            .await
            .map_err(|e| MediaError::Repository(format!("{shown}: {e}")))?;
        if !(200..300).contains(&response.status) {
            return Err(MediaError::Repository(format!(
                "{shown} answered HTTP {}.",
                response.status
            )));
        }
        Ok(response.body.to_vec())
    }

    // ── Installed sources ─────────────────────────────────────────────────────────────────────

    /// Loads every installed source (blocking: each load runs the script). Call once at launch.
    pub fn load_installed(&self) {
        let mut installed = HashMap::new();
        let mut broken = HashMap::new();
        let folders = std::fs::read_dir(&self.dir)
            .map(|d| d.filter_map(Result::ok).collect::<Vec<_>>())
            .unwrap_or_default();
        for folder in folders {
            let Some(id) = folder.file_name().to_str().and_then(|n| n.parse::<i64>().ok()) else {
                continue;
            };
            let path = folder.path();
            let mut name = id.to_string();
            let result = (|| -> Result<Installed, MediaError> {
                let manifest: Manifest = serde_json::from_slice(
                    &std::fs::read(path.join(MANIFEST_FILE)).map_err(|e| MediaError::Load(e.to_string()))?,
                )
                .map_err(|e| MediaError::Load(e.to_string()))?;
                name = manifest.entry.name.clone();
                let data = std::fs::read(path.join(SCRIPT_FILE)).map_err(|e| MediaError::Load(e.to_string()))?;
                let digest = sha256_hex(&data);
                if digest != manifest.sha256 {
                    return Err(MediaError::Integrity {
                        expected: short(&manifest.sha256),
                        actual: short(&digest),
                    });
                }
                self.load(&data, manifest.entry, digest, &[])
            })();
            match result {
                Ok(i) => {
                    installed.insert(id, Arc::new(i));
                }
                Err(e) => {
                    broken.insert(
                        id,
                        Broken {
                            id,
                            name: name.clone(),
                            reason: e.to_string(),
                        },
                    );
                }
            }
        }
        if let Ok(mut m) = self.installed.write() {
            *m = installed;
        }
        if let Ok(mut m) = self.broken.write() {
            *m = broken;
        }
    }

    pub fn installed(&self) -> Vec<Arc<Installed>> {
        let mut list: Vec<_> = self
            .installed
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        list.sort_by_key(|i| i.entry.name.to_lowercase());
        list
    }

    pub fn broken(&self) -> Vec<Broken> {
        let mut list: Vec<_> = self
            .broken
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        list.sort_by(|a, b| a.name.cmp(&b.name));
        list
    }

    pub fn get(&self, id: i64) -> Option<Arc<Installed>> {
        self.installed.read().ok()?.get(&id).cloned()
    }

    /// Downloads (cache-busted by hash), verifies, loads and saves. Also used for updates.
    pub async fn install(&self, entry: &RepoEntry) -> Result<Arc<Installed>, MediaError> {
        if !entry.is_supported() {
            return Err(MediaError::UnsupportedApi {
                required: entry.media_api,
                available: MEDIA_API,
            });
        }
        let token = match &entry.sha256 {
            Some(s) => s.chars().take(16).collect(),
            None => format!("{}-{}", entry.version, now_secs()),
        };
        let data = self
            .download(&cache_busting(&entry.script_url, &token), &entry.script_url)
            .await?;
        self.install_script(&data, entry)
    }

    pub fn install_script(&self, data: &[u8], entry: &RepoEntry) -> Result<Arc<Installed>, MediaError> {
        if !entry.is_supported() {
            return Err(MediaError::UnsupportedApi {
                required: entry.media_api,
                available: MEDIA_API,
            });
        }
        let digest = sha256_hex(data);
        let id = entry.id();
        let current = self.get(id);
        match &entry.sha256 {
            Some(expected) if *expected != digest => {
                return Err(MediaError::Integrity {
                    expected: short(expected),
                    actual: short(&digest),
                })
            }
            Some(_) => {}
            None if entry.format == RepoFormat::Shiori => {
                return Err(MediaError::Integrity {
                    expected: String::new(),
                    actual: short(&digest),
                })
            }
            None => {
                if let Some(c) = &current {
                    if SemVer::parse(&c.entry.version) == SemVer::parse(&entry.version) && c.sha256 != digest {
                        return Err(MediaError::Integrity {
                            expected: short(&c.sha256),
                            actual: short(&digest),
                        });
                    }
                }
            }
        }
        let previous = current.map(|c| c.settings().to_vec()).unwrap_or_default();
        let loaded = self.load(data, entry.clone(), digest.clone(), &previous)?;
        let folder = self.dir.join(id.to_string());
        std::fs::create_dir_all(&folder).map_err(|e| MediaError::Load(e.to_string()))?;
        write_atomic(&folder.join(SCRIPT_FILE), data)?;
        let manifest = serde_json::to_vec_pretty(&Manifest {
            entry: entry.clone(),
            sha256: digest,
        })
        .map_err(|e| MediaError::Load(e.to_string()))?;
        write_atomic(&folder.join(MANIFEST_FILE), &manifest)?;
        let loaded = Arc::new(loaded);
        if let Ok(mut m) = self.installed.write() {
            m.insert(id, loaded.clone());
        }
        if let Ok(mut m) = self.broken.write() {
            m.remove(&id);
        }
        Ok(loaded)
    }

    /// Fetches the module JSON at `address` and installs it (the Add dialog's step for a Sora link).
    pub async fn add_sora_module(&self, address: &str) -> Result<Arc<Installed>, MediaError> {
        let json = self.download(address, address).await?;
        self.install_sora_module(&json, address).await
    }

    /// Installs one Sora module: reads its JSON (fetched from `address`), downloads its script, stores both. The shim is
    /// not stored: it is bundled and loaded with the script every time.
    pub async fn install_sora_module(&self, json: &[u8], address: &str) -> Result<Arc<Installed>, MediaError> {
        let module = crate::sora::SoraModule::parse(json, address)?;
        let script = self.download(&module.script_url, &module.script_url).await?;
        self.install_script(&module.bundle(&script)?, &module.entry)
    }

    /// Installs one Seanime online-streaming provider: its manifest (fetched from `address`) and its payload. The stored
    /// script only sets the two globals `__seanimeShim.load` takes; the shim is bundled and loads with it every time.
    pub async fn install_seanime_stream(
        &self,
        manifest: &str,
        address: &str,
        payload: Option<String>,
    ) -> Result<Arc<Installed>, MediaError> {
        let module = crate::seanime::SeanimeStream::parse(manifest, address, self.env.clone()).await?;
        let code = match payload.or_else(|| module.inline_payload.clone()) {
            Some(code) => code,
            None => match &module.payload_url {
                Some(url) => String::from_utf8_lossy(&self.download(url, url).await?).to_string(),
                None => String::new(),
            },
        };
        self.install_script(module.bundle(&code).as_bytes(), &module.entry)
    }

    /// Removes the files and the source's settings, secrets included.
    pub fn uninstall(&self, id: i64) -> Result<(), MediaError> {
        let definitions = self.get(id).map(|i| i.settings().to_vec()).unwrap_or_default();
        let folder = self.dir.join(id.to_string());
        if folder.exists() {
            std::fs::remove_dir_all(&folder).map_err(|e| MediaError::Load(e.to_string()))?;
        }
        for d in &definitions {
            self.settings.set(id, &d.key, d.is_secret(), None);
        }
        if let Ok(mut m) = self.installed.write() {
            m.remove(&id);
        }
        if let Ok(mut m) = self.broken.write() {
            m.remove(&id);
        }
        Ok(())
    }

    fn load(
        &self,
        data: &[u8],
        entry: RepoEntry,
        sha256: String,
        previous: &[SettingDef],
    ) -> Result<Installed, MediaError> {
        let script = std::str::from_utf8(data).map_err(|_| MediaError::Load("The script is not UTF-8".into()))?;
        let id = entry.id();
        // Secrets need the declared settings, known only once the script ran: load with what is known, then inject
        // the full set.
        let options = LoadOptions {
            shim: match entry.format {
                RepoFormat::Sora => Some(Shim::Sora.source()?.to_string()),
                RepoFormat::Seanime => Some(crate::shims::seanime_stream_shim_for(script)?),
                _ => None,
            },
            ..LoadOptions::default()
        };
        let source = MediaSource::load_with(
            script,
            entry.pkg.as_deref().unwrap_or(&entry.script_id),
            &entry.script_id,
            setting_values(self.settings.as_ref(), id, previous),
            self.env.clone(),
            options,
        )?;
        let values = setting_values(self.settings.as_ref(), id, &source.description.settings);
        if values != setting_values(self.settings.as_ref(), id, previous) {
            source.set_settings(values);
        }
        Ok(Installed { entry, sha256, source })
    }

    // ── Settings ──────────────────────────────────────────────────────────────────────────────

    pub fn setting_definitions(&self, id: i64) -> Vec<SettingDef> {
        self.get(id).map(|i| i.settings().to_vec()).unwrap_or_default()
    }

    pub fn setting_values(&self, id: i64) -> Map<String, Value> {
        setting_values(self.settings.as_ref(), id, &self.setting_definitions(id))
    }

    /// Stores a value (`None` clears it) and hands the script the new `__settings` immediately.
    pub fn set_setting(&self, id: i64, key: &str, value: Option<&Value>) -> Result<(), MediaError> {
        let source = self.get(id).ok_or(MediaError::NotInstalled(id))?;
        let secret = source
            .settings()
            .iter()
            .find(|d| d.key == key)
            .is_some_and(SettingDef::is_secret);
        self.settings.set(id, key, secret, value);
        source.source.set_settings(self.setting_values(id));
        Ok(())
    }
}

fn short(hash: &str) -> String {
    let head: String = hash.chars().take(12).collect();
    if head.is_empty() {
        head
    } else {
        format!("{head}…")
    }
}

fn write_atomic(path: &std::path::Path, data: &[u8]) -> Result<(), MediaError> {
    let tmp = path.with_extension("tmp");
    std::fs::write(&tmp, data).map_err(|e| MediaError::Load(e.to_string()))?;
    std::fs::rename(&tmp, path).map_err(|e| MediaError::Load(e.to_string()))
}
