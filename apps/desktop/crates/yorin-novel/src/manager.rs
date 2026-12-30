//! The installed plugins and the repo list. Each plugin lives in `<dir>/<source id>/{plugin.js,plugin.json}`;
//! `plugin.json` holds the repo entry and the sha256 of `plugin.js`, which is checked again at launch (a changed
//! file is *broken*, not run).

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, RwLock},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use serde::{Deserialize, Serialize};

use crate::{
    repo::{self, PluginEntry, RepoIndex},
    sha256_hex, ErrorKind, HostEnv, NovelEngine, NovelError,
};

const PLUGIN_FILE: &str = "plugin.js";
const MANIFEST_FILE: &str = "plugin.json";
/// How long a fetched repo index is reused by [`Manager::catalog`] without `reload`.
const INDEX_TTL: Duration = Duration::from_secs(600);
/// How long a repo whose index failed is not asked again.
const INDEX_FAILED_TTL: Duration = Duration::from_secs(300);

/// A saved repository.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepoRecord {
    pub url: String,
    pub name: String,
    /// `lnreader` (a `plugins.json`) or `ireader` (an IReader index); backups write an `ireader` one in `mangaRepos`.
    #[serde(default = "lnreader_kind")]
    pub kind: String,
}

fn lnreader_kind() -> String {
    "lnreader".to_string()
}

/// Where the repo list is kept (the app's database).
pub trait RepoStore: Send + Sync + 'static {
    fn repos(&self) -> Vec<RepoRecord>;
    fn save_repo(&self, record: &RepoRecord);
    fn remove_repo(&self, url: &str);
}

#[derive(Default)]
pub struct MemoryRepoStore(std::sync::Mutex<Vec<RepoRecord>>);

impl MemoryRepoStore {
    fn lock(&self) -> std::sync::MutexGuard<'_, Vec<RepoRecord>> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl RepoStore for MemoryRepoStore {
    fn repos(&self) -> Vec<RepoRecord> {
        self.lock().clone()
    }
    fn save_repo(&self, record: &RepoRecord) {
        let mut repos = self.lock();
        repos.retain(|r| r.url != record.url);
        repos.push(record.clone());
    }
    fn remove_repo(&self, url: &str) {
        self.lock().retain(|r| r.url != url);
    }
}

pub struct Installed {
    pub entry: PluginEntry,
    pub sha256: String,
    pub engine: NovelEngine,
}

impl Installed {
    pub fn id(&self) -> i64 {
        self.entry.source_id()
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
    pub entry: PluginEntry,
    pub installed: Option<PluginEntry>,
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
    /// The address of the browser check behind a failed repo, by repository address.
    pub checks: HashMap<String, String>,
}

#[derive(Serialize, Deserialize)]
struct Manifest {
    entry: PluginEntry,
    sha256: String,
}

/// A failed index: the message and, for a browser check, the address that showed it.
type IndexFailure = (String, Option<String>);
type CachedIndex = (Instant, Result<RepoIndex, IndexFailure>);

pub struct Manager {
    dir: PathBuf,
    store: Arc<dyn RepoStore>,
    env: HostEnv,
    installed: RwLock<HashMap<i64, Arc<Installed>>>,
    broken: RwLock<HashMap<i64, Broken>>,
    index_cache: std::sync::Mutex<HashMap<String, CachedIndex>>,
}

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

fn short(hash: &str) -> String {
    hash.chars().take(12).collect()
}

fn io(e: std::io::Error) -> NovelError {
    NovelError::Io(e.to_string())
}

impl Manager {
    pub fn new(dir: PathBuf, store: Arc<dyn RepoStore>, env: HostEnv) -> Self {
        Self {
            dir,
            store,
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

    /// Fetches the index, then saves the row.
    pub async fn add_repository(&self, url: &str) -> Result<RepoIndex, NovelError> {
        let index = match self.fetch_index(url, true).await {
            Ok(index) => index,
            Err(
                e @ NovelError::Call {
                    kind: ErrorKind::Challenge,
                    ..
                },
            ) => {
                // A repository behind a browser check is still added: its row offers the check, and the list
                // fills in once the user has passed it.
                self.store.save_repo(&RepoRecord {
                    url: url.to_string(),
                    name: String::new(),
                    kind: self.kind_of(url),
                });
                return Err(e);
            }
            Err(e) => return Err(e),
        };
        self.store.save_repo(&RepoRecord {
            url: url.to_string(),
            name: index.name.clone(),
            kind: if index.ireader {
                "ireader".to_string()
            } else {
                lnreader_kind()
            },
        });
        Ok(index)
    }

    /// What a repository offers, without saving it: its name and the plugins merged with what is installed.
    pub async fn preview_repository(&self, url: &str) -> Result<(String, Catalog), NovelError> {
        let index = self.fetch_index(url, true).await?;
        let name = index.name.clone();
        let record = RepoRecord {
            url: url.to_string(),
            name: name.clone(),
            kind: lnreader_kind(),
        };
        Ok((name, self.assemble(&[record], vec![Some(Ok(index))])))
    }

    /// The kind saved for `url`, or `lnreader` for a new one.
    fn kind_of(&self, url: &str) -> String {
        self.store
            .repos()
            .into_iter()
            .find(|r| r.url == url)
            .map_or_else(lnreader_kind, |r| r.kind)
    }

    /// Forgets the repo; its installed plugins stay.
    pub fn remove_repository(&self, url: &str) {
        self.store.remove_repo(url);
        self.index_cache.lock().unwrap_or_else(|e| e.into_inner()).remove(url);
    }

    pub async fn fetch_index(&self, url: &str, reload: bool) -> Result<RepoIndex, NovelError> {
        let target = if reload {
            cache_busting(url, &now_secs().to_string())
        } else {
            url.to_string()
        };
        let data = self.download(&target, url).await?;
        let index = repo::parse(&data, url)?;
        // An IReader index restored with the LNReader repos (an older backup's field 6) is kept as one from now on, so
        // the next backup writes it in `mangaRepos` (`contracts/fixtures/backup/repo_layout_cases.json`).
        if index.ireader {
            if let Some(mut saved) = self.store.repos().into_iter().find(|r| r.url == url) {
                if saved.kind != "ireader" {
                    saved.kind = "ireader".to_string();
                    self.store.save_repo(&saved);
                }
            }
        }
        Ok(index)
    }

    async fn listed_index(&self, url: &str, reload: bool) -> Result<RepoIndex, IndexFailure> {
        if !reload {
            let cache = self.index_cache.lock().unwrap_or_else(|e| e.into_inner());
            if let Some((at, result)) = cache.get(url) {
                let ttl = if result.is_ok() { INDEX_TTL } else { INDEX_FAILED_TTL };
                if at.elapsed() < ttl {
                    return result.clone();
                }
            }
        }
        let result = self.fetch_index(url, reload).await.map_err(|e| {
            let check = match &e {
                NovelError::Call {
                    kind: ErrorKind::Challenge,
                    url: shown,
                    ..
                } => Some(shown.clone().unwrap_or_else(|| url.to_string())),
                _ => None,
            };
            (e.to_string(), check)
        });
        self.index_cache
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(url.to_string(), (Instant::now(), result.clone()));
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

    fn assemble(&self, repos: &[RepoRecord], results: Vec<Option<Result<RepoIndex, IndexFailure>>>) -> Catalog {
        let mut catalog = Catalog::default();
        let installed = self.installed.read().map(|m| m.clone()).unwrap_or_default();
        for (record, result) in repos.iter().zip(results) {
            let Some(result) = result else { continue };
            match result {
                Ok(index) => catalog
                    .available
                    .extend(index.entries.into_iter().map(|entry| Available {
                        installed: installed.get(&entry.source_id()).map(|i| i.entry.clone()),
                        entry,
                    })),
                Err((message, check)) => {
                    if let Some(check) = check {
                        catalog.checks.insert(record.url.clone(), check);
                    }
                    catalog.failures.push((record.url.clone(), message));
                }
            }
        }
        catalog
    }

    async fn download(&self, url: &str, shown: &str) -> Result<Vec<u8>, NovelError> {
        let mut request = yorin_net::Request::get(url);
        request.timeout = Some(Duration::from_secs(30));
        let response = self.env.transport.send(request).await.map_err(|e| match e {
            // A browser check at the address: the app offers its window, then asks again.
            yorin_net::NetError::Challenge { url, .. } | yorin_net::NetError::ChallengeDismissed { url, .. } => {
                NovelError::Call {
                    kind: ErrorKind::Challenge,
                    message: format!("Blocked by a browser check at {url}"),
                    url: Some(url),
                }
            }
            e => NovelError::Repository(format!("{shown}: {e}")),
        })?;
        if !(200..300).contains(&response.status) {
            return Err(NovelError::Repository(format!(
                "{shown} answered HTTP {}.",
                response.status
            )));
        }
        Ok(response.body.to_vec())
    }

    // ── Installed plugins ─────────────────────────────────────────────────────────────────────

    /// Loads every installed plugin (blocking: each load runs the script). Call once at launch. A plugin whose file
    /// no longer hashes to what was stored is *broken* and is not run.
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
            let result = (|| -> Result<Installed, NovelError> {
                let manifest: Manifest = serde_json::from_slice(&std::fs::read(path.join(MANIFEST_FILE)).map_err(io)?)
                    .map_err(|e| NovelError::Io(e.to_string()))?;
                name = manifest.entry.name.clone();
                let data = std::fs::read(path.join(PLUGIN_FILE)).map_err(io)?;
                let digest = sha256_hex(&data);
                if digest != manifest.sha256 {
                    return Err(NovelError::Integrity {
                        expected: short(&manifest.sha256),
                        actual: short(&digest),
                    });
                }
                self.load(&data, manifest.entry, digest)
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
                            name,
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

    fn load(&self, data: &[u8], entry: PluginEntry, sha256: String) -> Result<Installed, NovelError> {
        let source = std::str::from_utf8(data).map_err(|_| NovelError::Load("the plugin is not UTF-8 text".into()))?;
        let engine = NovelEngine::load(source, &entry.id, self.env.clone())?;
        Ok(Installed { entry, sha256, engine })
    }

    pub fn installed(&self) -> Vec<Arc<Installed>> {
        let mut all: Vec<_> = self
            .installed
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        all.sort_by(|a: &Arc<Installed>, b| {
            a.entry
                .name
                .to_lowercase()
                .cmp(&b.entry.name.to_lowercase())
                .then(a.id().cmp(&b.id()))
        });
        all
    }

    pub fn broken(&self) -> Vec<Broken> {
        let mut all: Vec<_> = self
            .broken
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        all.sort_by_key(|b: &Broken| b.id);
        all
    }

    pub fn get(&self, id: i64) -> Option<Arc<Installed>> {
        self.installed.read().ok()?.get(&id).cloned()
    }

    /// Downloads the plugin file of `entry` and installs it (replacing an older version).
    pub async fn install(&self, entry: &PluginEntry) -> Result<Arc<Installed>, NovelError> {
        let data = self
            .download(&cache_busting(&entry.url, &entry.version), &entry.url)
            .await?;
        if let Some(entry_json) = &entry.ireader_entry {
            // An IReader JS source: the list's shared runtime comes with it, and one script is stored.
            let runtime = match &entry.runtime_url {
                Some(url) => {
                    String::from_utf8_lossy(&self.download(&cache_busting(url, &entry.version), url).await?).to_string()
                }
                None => String::new(),
            };
            let bundle = crate::ireader::IReaderBundle {
                entry_json: entry_json.clone(),
                runtime,
                code: String::from_utf8_lossy(&data).to_string(),
            };
            return self.install_script(bundle.script().as_bytes(), entry);
        }
        self.install_script(&data, entry)
    }

    /// Installs `data` as the plugin of `entry`: it must load and describe itself. Nothing is kept when it doesn't.
    pub fn install_script(&self, data: &[u8], entry: &PluginEntry) -> Result<Arc<Installed>, NovelError> {
        let digest = sha256_hex(data);
        let installed = self.load(data, entry.clone(), digest.clone())?;
        let id = installed.id();
        let folder = self.dir.join(id.to_string());
        std::fs::create_dir_all(&folder).map_err(io)?;
        let manifest = serde_json::to_vec_pretty(&Manifest {
            entry: entry.clone(),
            sha256: digest,
        })
        .map_err(|e| NovelError::Io(e.to_string()))?;
        std::fs::write(folder.join(PLUGIN_FILE), data).map_err(io)?;
        std::fs::write(folder.join(MANIFEST_FILE), manifest).map_err(io)?;
        let installed = Arc::new(installed);
        if let Ok(mut m) = self.installed.write() {
            m.insert(id, installed.clone());
        }
        if let Ok(mut m) = self.broken.write() {
            m.remove(&id);
        }
        Ok(installed)
    }

    /// Removes the plugin, its files and its stored data.
    pub fn uninstall(&self, id: i64) -> Result<(), NovelError> {
        let plugin_id = self.get(id).map(|i| i.entry.id.clone());
        if let Ok(mut m) = self.installed.write() {
            m.remove(&id);
        }
        if let Ok(mut m) = self.broken.write() {
            m.remove(&id);
        }
        let folder = self.dir.join(id.to_string());
        if folder.exists() {
            std::fs::remove_dir_all(folder).map_err(io)?;
        }
        if let Some(plugin_id) = plugin_id {
            self.env.storage.clear(&plugin_id);
        }
        Ok(())
    }
}
