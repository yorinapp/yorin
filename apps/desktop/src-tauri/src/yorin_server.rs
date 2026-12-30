//! Yorin Server hosted by the app (`docs/yorin-server.md`, "On desktop (built in)"): Settings › Yorin server is its
//! switch. The logic is `yorin-server-host` (download, checksum, the child process, status); this is the glue:
//! settings (`<app data>/yorin-server/host.json`), the access key in the OS keychain, the screen's view, and how the
//! app uses its own server.
//!
//! - **Mihon** runs through Suwayomi inside the server: the existing Suwayomi client points at
//!   `http://127.0.0.1:<port>/<token>/suwayomi` (the address stays in memory, `manga::suwayomi::MANAGED_URL`).
//! - **CloudStream** extensions appear as Stremio add-ons (their manifest URLs, kept as configured URLs in the
//!   keychain because they hold the access key). The ones the server stops listing are removed again.
//! - A Mihon repository link pasted in Sources is added to the server's Suwayomi (yorin-desktop#1).
//!
//! The server is a child process: it stops when the app quits or the switch goes off. Its token is made by the server
//! (`server.json` in its data folder, readable by the owner only); the app copies it into the keychain and never
//! sends it to the webview except as the pairing QR code the user asked to see.

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, RwLock,
    },
    time::Duration,
};

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, Runtime, State};
use yorin_db::media as db;
use yorin_net::Request;
use yorin_server_host::{
    bridge::{self, Bridge, BridgeError, ServerRepo},
    current_arch, current_os,
    fetch::{DefaultFetch, Fetch},
    identity::{self, Identity},
    install,
    manifest::{self, Manifest, MANIFEST_ENV},
    pairing, rules,
    supervisor::{EngineInfo, FailKind, LaunchConfig, Phase, ServerHost, Status},
    HostError,
};

use crate::{
    commands::AppError,
    manga::{mihon, suwayomi, MangaState},
    media::{self, Keychain, MediaState, Secrets},
};

pub const EVENT: &str = "yorin-server-changed";
const TOKEN_ACCOUNT: &str = "yorin-server/token";
const DEFAULT_PORT: u16 = 4610;
/// Engine ids as the server names them. The screen's optional "Suwayomi" row is the server's Suwayomi engine.
const ENGINE_CLOUDSTREAM: &str = "cloudstream";
const ENGINE_SUWAYOMI: &str = "suwayomi";
/// The server's own extension host: Aniyomi anime extensions (served as add-ons), and Mihon's.
const ENGINE_HOST: &str = "mihon";
const REPOS_FILE: &str = "repos.json";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum Access {
    /// Binds 127.0.0.1: only Yorin on this computer.
    Local,
    /// Binds every interface: phones, tablets and TVs on the same network, with the access key.
    Network,
}

/// Desktop's own settings for its server (port, engines, access): they live here, not in the webview's settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase", default)]
pub struct HostPrefs {
    pub enabled: bool,
    pub port: u16,
    pub access: Access,
    /// Suwayomi inside the server (optional; Mihon extensions run on the server's own extension host either way).
    pub mihon: bool,
    /// "CloudStream extensions".
    pub cloudstream: bool,
}

impl Default for HostPrefs {
    fn default() -> Self {
        Self {
            enabled: false,
            port: DEFAULT_PORT,
            access: Access::Local,
            mihon: false,
            cloudstream: true,
        }
    }
}

impl HostPrefs {
    fn engines(&self) -> Vec<String> {
        let mut e = vec![];
        if self.cloudstream {
            e.push(ENGINE_CLOUDSTREAM.to_string());
        }
        e.push(ENGINE_HOST.to_string());
        if self.mihon {
            e.push(ENGINE_SUWAYOMI.to_string());
        }
        e
    }

    fn host(&self) -> &'static str {
        match self.access {
            Access::Local => "127.0.0.1",
            Access::Network => "0.0.0.0",
        }
    }
}

#[derive(Debug, Clone, Default, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct HostPatch {
    pub port: Option<u16>,
    pub access: Option<Access>,
    pub mihon: Option<bool>,
    pub cloudstream: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct EngineView {
    /// `mihon` or `cloudstream`.
    pub id: String,
    pub name: String,
    pub detail: String,
    /// `off`, `starting`, `running`, `stopped` or `failed`.
    pub status: String,
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct PairingView {
    pub address: String,
    /// A short fingerprint of the access key, never the key.
    pub access_key: String,
    /// The QR code of the pairing link (it holds the key).
    pub qr_svg: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ServerView {
    pub prefs: HostPrefs,
    /// `off`, `downloading`, `starting`, `running` or `failed`.
    pub phase: String,
    /// What failed, in words for the screen.
    pub reason: Option<String>,
    /// `portInUse`, `download`, `spawn`, `crashed` or `timeout`.
    pub fail: Option<String>,
    pub downloaded: f64,
    pub total: Option<f64>,
    pub restarts: u32,
    pub version: Option<String>,
    pub installed: bool,
    pub engines: Vec<EngineView>,
    /// The address on this computer (`http://127.0.0.1:4610`).
    pub local_address: String,
    /// The address for other devices; only with "Share on my network", and `None` offline.
    pub pairing: Option<PairingView>,
    /// What switching on downloads: the server, plus Suwayomi when Mihon is on. 0 when unknown.
    pub download_bytes: f64,
    pub suwayomi_bytes: f64,
    /// The last lines of the log.
    pub log: Vec<String>,
}

/// What the app has connected for the current address and key, so each is done once per run (and again after a
/// reset or a port change).
#[derive(Debug, Clone, Serialize, Deserialize)]
struct StoredRepo {
    url: String,
    /// `aniyomi` or `mihon` (repositories stored before Mihon ran on the host are Aniyomi's).
    #[serde(default = "default_family")]
    family: String,
}

fn default_family() -> String {
    bridge::FAMILY_ANIYOMI.into()
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct RepoSummary {
    pub repositories: u32,
    /// Installed extensions across them.
    pub extensions: u32,
}

fn app_error(e: BridgeError) -> AppError {
    e.into()
}

#[derive(Default)]
struct Connected {
    suwayomi: Option<String>,
    host: Option<String>,
    addons: Option<String>,
    sources: Option<usize>,
}

pub struct YorinServerService {
    host: Arc<ServerHost>,
    root: PathBuf,
    prefs_path: PathBuf,
    prefs: RwLock<HostPrefs>,
    secrets: Arc<dyn Secrets>,
    fetch: Arc<dyn Fetch>,
    /// One start, stop or reset at a time.
    op: tokio::sync::Mutex<()>,
    connected: Mutex<Connected>,
    integrating: AtomicBool,
    sizes: Mutex<Option<(u64, u64)>>,
    qr: Mutex<Option<(String, PairingView)>>,
}

fn nonzero(n: u64) -> f64 {
    n as f64
}

impl YorinServerService {
    pub fn new(app_data: &std::path::Path) -> Result<Arc<Self>, HostError> {
        let root = app_data.join("yorin-server");
        let prefs_path = root.join("host.json");
        let prefs: HostPrefs = std::fs::read(&prefs_path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        Ok(Arc::new(Self {
            host: ServerHost::new(),
            root,
            prefs_path,
            prefs: RwLock::new(prefs),
            secrets: Arc::new(Keychain),
            fetch: Arc::new(DefaultFetch::new()?),
            op: tokio::sync::Mutex::new(()),
            connected: Mutex::new(Connected::default()),
            integrating: AtomicBool::new(false),
            sizes: Mutex::new(None),
            qr: Mutex::new(None),
        }))
    }

    fn data_dir(&self) -> PathBuf {
        self.root.join("data")
    }

    pub fn prefs(&self) -> HostPrefs {
        self.prefs.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn save_prefs(&self, p: HostPrefs) {
        let _ = std::fs::create_dir_all(&self.root);
        if let Ok(json) = serde_json::to_vec_pretty(&p) {
            let _ = std::fs::write(&self.prefs_path, json);
        }
        *self.prefs.write().unwrap_or_else(|e| e.into_inner()) = p;
    }

    /// The access key: the keychain's copy, else the server's own file.
    fn token(&self) -> Option<String> {
        self.secrets
            .get(TOKEN_ACCOUNT)
            .filter(|t| identity::plausible(t))
            .or_else(|| identity::read(&self.data_dir()).map(|i| i.token))
    }

    fn remember(&self, id: &Identity) {
        if self.secrets.get(TOKEN_ACCOUNT).as_deref() != Some(id.token.as_str()) {
            self.secrets.set(TOKEN_ACCOUNT, Some(&id.token));
        }
    }

    // MARK: the screen's view

    pub fn view(&self) -> ServerView {
        let prefs = self.prefs();
        let status = self.host.status();
        let (phase, reason, fail, downloaded, total) = match &status.phase {
            Phase::Off => ("off", None, None, 0, None),
            Phase::Downloading { done, total } => ("downloading", None, None, *done, *total),
            Phase::Starting => ("starting", None, None, 0, None),
            Phase::Running => ("running", None, None, 0, None),
            Phase::Failed { fail, reason } => (
                "failed",
                Some(reason.clone()),
                Some(
                    match fail {
                        FailKind::PortInUse => "portInUse",
                        FailKind::Download => "download",
                        FailKind::Spawn => "spawn",
                        FailKind::Crashed => "crashed",
                        FailKind::Timeout => "timeout",
                    }
                    .to_string(),
                ),
                0,
                None,
            ),
        };
        let installed = install::installed(&self.root);
        let sizes = *self.sizes.lock().unwrap_or_else(|e| e.into_inner());
        let sources = self.connected.lock().unwrap_or_else(|e| e.into_inner()).sources;
        let engines = self.engine_views(&prefs, &status, sources);
        let pairing = if status.phase == Phase::Running && prefs.access == Access::Network {
            self.pairing(&prefs)
        } else {
            None
        };
        ServerView {
            local_address: format!("http://127.0.0.1:{}", prefs.port),
            prefs,
            phase: phase.into(),
            reason,
            fail,
            downloaded: nonzero(downloaded),
            total: total.map(nonzero),
            restarts: status.restarts,
            version: status
                .info
                .as_ref()
                .map(|i| i.version.clone())
                .or_else(|| installed.as_ref().map(|i| i.version.clone())),
            installed: installed.is_some(),
            engines,
            pairing,
            download_bytes: sizes.map(|s| nonzero(s.0)).unwrap_or(0.0),
            suwayomi_bytes: sizes.map(|s| nonzero(s.1)).unwrap_or(0.0),
            log: self.host.log_lines(6),
        }
    }

    fn engine_views(&self, prefs: &HostPrefs, status: &Status, sources: Option<usize>) -> Vec<EngineView> {
        let info = status.info.as_ref();
        let find = |id: &str| info.and_then(|i| i.engines.iter().find(|e| e.id == id));
        let label = |on: bool, e: Option<&EngineInfo>| -> &'static str {
            if !on {
                return "off";
            }
            match (&status.phase, e) {
                (Phase::Running, Some(e)) => match e.status.as_str() {
                    "running" => "running",
                    "failed" => "failed",
                    _ => "starting",
                },
                (Phase::Running | Phase::Starting | Phase::Downloading { .. }, _) => "starting",
                (Phase::Failed { .. }, _) => "stopped",
                (Phase::Off, _) => "off",
            }
        };
        let mihon = find(ENGINE_SUWAYOMI);
        let mihon_status = label(prefs.mihon, mihon);
        let mihon_detail = match (mihon_status, mihon) {
            ("running", _) => match sources {
                Some(n) => format!("Through Suwayomi · {n} source{}", if n == 1 { "" } else { "s" }),
                None => "Through Suwayomi".into(),
            },
            ("failed", Some(e)) => e.error.clone().unwrap_or_else(|| "Suwayomi didn't start".into()),
            (_, Some(e)) if e.status == "downloading" => match (e.downloaded_bytes, e.download_bytes) {
                (Some(done), Some(total)) if total > 0 => {
                    format!("Downloading Suwayomi-Server · {}%", (done.min(total) * 100 / total))
                }
                (_, Some(b)) if b > 0 => format!("Downloading Suwayomi-Server (about {})", megabytes(b)),
                _ => "Downloading Suwayomi-Server".into(),
            },
            _ => "Optional: manga through Suwayomi-Server too (Mihon extensions run without it)".into(),
        };
        let cs = find(ENGINE_CLOUDSTREAM);
        let cs_status = label(prefs.cloudstream, cs);
        let cs_detail = match (cs_status, cs) {
            ("running", Some(e)) => match e.extensions {
                Some(n) => format!("{n} extension{}", if n == 1 { "" } else { "s" }),
                None => "Running".into(),
            },
            ("failed", Some(e)) => e.error.clone().unwrap_or_else(|| "The engine didn't start".into()),
            _ => "Movies, shows and anime".into(),
        };
        vec![
            EngineView {
                id: "mihon".into(),
                name: "Suwayomi".into(),
                detail: mihon_detail,
                status: mihon_status.into(),
                enabled: prefs.mihon,
            },
            EngineView {
                id: "cloudstream".into(),
                name: "CloudStream extensions".into(),
                detail: cs_detail,
                status: cs_status.into(),
                enabled: prefs.cloudstream,
            },
        ]
    }

    fn pairing(&self, prefs: &HostPrefs) -> Option<PairingView> {
        let ip = pairing::lan_address()?;
        let token = self.token()?;
        let server_id = identity::read(&self.data_dir())?.server_id;
        let address = format!("http://{ip}:{}", prefs.port);
        let key = format!("{address}/{token}");
        let mut cache = self.qr.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((k, v)) = cache.as_ref() {
            if *k == key {
                return Some(v.clone());
            }
        }
        let view = PairingView {
            access_key: pairing::fingerprint(&token),
            qr_svg: pairing::qr_svg(&pairing::link(&address, &token, &server_id))?,
            address,
        };
        *cache = Some((key, view.clone()));
        Some(view)
    }

    // MARK: repositories and extensions (CloudStream through the Bridge, Aniyomi through the extension host)

    fn bridge(&self) -> Result<Bridge, AppError> {
        let status = self.host.status();
        if status.phase != Phase::Running {
            return Err(AppError::NotFound(
                "The Yorin server is off. Turn it on in Settings › Yorin server.".into(),
            ));
        }
        let token = self
            .token()
            .ok_or_else(|| AppError::NotFound("The Yorin server's access key isn't ready yet.".into()))?;
        let origin = format!("http://127.0.0.1:{}", self.prefs().port);
        yorin_net::user::trust_origin(&origin);
        let net =
            yorin_net::user::shared().ok_or_else(|| AppError::Network("The network client didn't start".into()))?;
        Ok(Bridge::new(net, format!("{origin}/{token}")))
    }

    /// Repository links of the families the server doesn't list itself (Aniyomi), kept next to its settings.
    fn stored_repos(&self) -> Vec<StoredRepo> {
        std::fs::read(self.root.join(REPOS_FILE))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    fn save_repos(&self, list: &[StoredRepo]) {
        let _ = std::fs::create_dir_all(&self.root);
        if let Ok(json) = serde_json::to_vec_pretty(list) {
            let _ = std::fs::write(self.root.join(REPOS_FILE), json);
        }
    }

    pub async fn repos(&self, refresh: bool) -> Result<Vec<ServerRepo>, AppError> {
        let b = self.bridge()?;
        let mut out = if self.prefs().cloudstream {
            b.repos(refresh).await.map_err(app_error)?
        } else {
            vec![]
        };
        for s in self.stored_repos() {
            let read = if s.family == bridge::FAMILY_MIHON {
                b.mihon_repo(&s.url).await
            } else if bridge::is_hosted(&s.family) {
                b.hosted_repo(&s.family, &s.url).await
            } else {
                b.aniyomi_repo(&s.url).await
            };
            if let Ok(r) = read {
                out.push(r);
            }
        }
        Ok(out)
    }

    pub async fn repo(&self, family: &str, url: &str, refresh: bool) -> Result<ServerRepo, AppError> {
        let b = self.bridge()?;
        match family {
            bridge::FAMILY_CLOUDSTREAM => b
                .repos(refresh)
                .await
                .map_err(app_error)?
                .into_iter()
                .find(|r| r.url == url)
                .ok_or_else(|| AppError::NotFound("The server doesn't have that repository any more.".into())),
            bridge::FAMILY_ANIYOMI => b.aniyomi_repo(url).await.map_err(app_error),
            bridge::FAMILY_MIHON => b.mihon_repo(url).await.map_err(app_error),
            f if bridge::is_hosted(f) => b.hosted_repo(f, url).await.map_err(app_error),
            _ => Err(AppError::NotFound("Unknown repository kind".into())),
        }
    }

    /// Adds Kotatsu and Shosetsu repositories the backup restored (`desktop_kept_repo`) to the ones kept here.
    pub fn adopt(&self, rows: &[(String, String, String)]) {
        let mut list = self.stored_repos();
        let before = list.len();
        for (url, _, kind) in rows {
            if !list.iter().any(|s| &s.url == url && &s.family == kind) {
                list.push(StoredRepo {
                    url: url.clone(),
                    family: kind.clone(),
                });
            }
        }
        if list.len() != before {
            self.save_repos(&list);
        }
    }

    pub async fn add_repo(&self, family: &str, url: &str) -> Result<ServerRepo, AppError> {
        let b = self.bridge()?;
        match family {
            bridge::FAMILY_CLOUDSTREAM => {
                if !self.prefs().cloudstream {
                    return Err(AppError::NotFound(
                        "Turn on CloudStream extensions in Settings › Yorin server first.".into(),
                    ));
                }
                b.add_repo(url).await.map_err(app_error)
            }
            f if bridge::is_hosted(f) => {
                // A Kotatsu parsers file installs from its address; the others are read first, like Mihon's.
                if f == bridge::FAMILY_KOTATSU {
                    b.hosted_install(f, url, "").await.map_err(app_error)?;
                }
                let r = b.hosted_repo(f, url).await.map_err(app_error)?;
                let mut list = self.stored_repos();
                if !list.iter().any(|s| s.url == url && s.family == family) {
                    list.push(StoredRepo {
                        url: url.to_string(),
                        family: family.to_string(),
                    });
                    self.save_repos(&list);
                }
                Ok(r)
            }
            bridge::FAMILY_ANIYOMI | bridge::FAMILY_MIHON => {
                // Read first: a link the host can't resolve (index_v2, redirects) is never stored.
                let r = if family == bridge::FAMILY_MIHON {
                    b.mihon_repo(url).await
                } else {
                    b.aniyomi_repo(url).await
                }
                .map_err(app_error)?;
                let mut list = self.stored_repos();
                if !list.iter().any(|s| s.url == url && s.family == family) {
                    list.push(StoredRepo {
                        url: url.to_string(),
                        family: family.to_string(),
                    });
                    self.save_repos(&list);
                }
                Ok(r)
            }
            _ => Err(AppError::NotFound("Unknown repository kind".into())),
        }
    }

    pub async fn remove_repo(&self, family: &str, url: &str) -> Result<(), AppError> {
        match family {
            bridge::FAMILY_CLOUDSTREAM => self.bridge()?.remove_repo(url).await.map_err(app_error),
            _ => {
                let mut list = self.stored_repos();
                list.retain(|s| !(s.url == url && s.family == family));
                self.save_repos(&list);
                Ok(())
            }
        }
    }

    /// `action`: install, update or remove. Add-ons are synced right after, so the extension's add-on shows up (or
    /// goes) in Movies & TV and Anime at once.
    pub async fn extension<R: Runtime>(
        self: &Arc<Self>,
        app: &AppHandle<R>,
        action: &str,
        family: &str,
        repo_url: &str,
        id: &str,
    ) -> Result<(), AppError> {
        let b = self.bridge()?;
        match (family, action) {
            (bridge::FAMILY_CLOUDSTREAM, "install" | "update") => {
                b.extension(action, repo_url, id).await.map_err(app_error)?;
            }
            (bridge::FAMILY_CLOUDSTREAM, "remove") => b.uninstall(id).await.map_err(app_error)?,
            (bridge::FAMILY_ANIYOMI, "install" | "update") => {
                b.aniyomi_install(repo_url, id).await.map_err(app_error)?
            }
            (bridge::FAMILY_ANIYOMI, "remove") => b.aniyomi_uninstall(id).await.map_err(app_error)?,
            (bridge::FAMILY_MIHON, "install" | "update") => {
                let icon = b.host_install(repo_url, id).await.map_err(app_error)?;
                return self.sync_mihon(app, icon.as_deref().map(|i| (id, i))).await;
            }
            (bridge::FAMILY_MIHON, "remove") => {
                b.host_uninstall(id).await.map_err(app_error)?;
                return self.sync_mihon(app, None).await;
            }
            (f, "install" | "update") if bridge::is_hosted(f) => {
                let icon = b.hosted_install(f, repo_url, id).await.map_err(app_error)?;
                return self.sync_mihon(app, icon.as_deref().map(|i| (id, i))).await;
            }
            (f, "remove") if bridge::is_hosted(f) => {
                // The host names a Shosetsu extension `shosetsu:<id>`; Kotatsu's id is its package already.
                let pkg = if f == bridge::FAMILY_SHOSETSU {
                    format!("shosetsu:{id}")
                } else {
                    id.to_string()
                };
                b.host_uninstall(&pkg).await.map_err(app_error)?;
                return self.sync_mihon(app, None).await;
            }
            _ => return Err(AppError::NotFound("Unknown action".into())),
        }
        self.refresh_addons(app).await;
        Ok(())
    }

    /// "Use for other titles" for these CloudStream extensions (Settings › Yorin server): on or off. The add-ons are
    /// synced after, since an extension that answers regular titles lists a stream resource in its manifest.
    pub async fn set_other_titles<R: Runtime>(
        self: &Arc<Self>,
        app: &AppHandle<R>,
        names: &[String],
        on: bool,
    ) -> Result<Vec<bridge::ExtensionSettings>, AppError> {
        let b = self.bridge()?;
        let mut out = vec![];
        for name in names {
            out.push(b.set_extension_settings(name, Some(on)).await.map_err(app_error)?);
        }
        self.refresh_addons(app).await;
        Ok(out)
    }

    /// Reads the host's manga sources after a Mihon extension was installed or removed, so Browse has them at once.
    async fn sync_mihon<R: Runtime>(&self, app: &AppHandle<R>, icon: Option<(&str, &str)>) -> Result<(), AppError> {
        if let Some(manga) = app.try_state::<Arc<MangaState>>() {
            let n = mihon::refresh(app, &manga, icon).await?;
            self.host.note(&format!("Mihon sources in sync ({n})"));
        }
        Ok(())
    }

    /// Syncs the server's add-ons into the app now (not at the next 2 s round).
    pub async fn refresh_addons<R: Runtime>(&self, app: &AppHandle<R>) {
        let Some(id) = identity::read(&self.data_dir()) else {
            return;
        };
        let Some(media) = app.try_state::<Arc<MediaState>>() else {
            return;
        };
        let origin = format!("http://127.0.0.1:{}", self.prefs().port);
        let base = format!("{origin}/{}", id.token);
        match sync_addons(&media, &origin, &base).await {
            Ok(n) => self.host.note(&format!("Add-ons in sync ({n})")),
            Err(e) => self.host.note(&format!("Syncing add-ons: {e}")),
        }
        let _ = app.emit(crate::media::commands::EVENT_MEDIA_CHANGED, ());
    }

    /// "N repositories, M extensions" for Settings.
    pub async fn summary(&self) -> Result<RepoSummary, AppError> {
        let repos = self.repos(false).await?;
        Ok(RepoSummary {
            repositories: repos.len() as u32,
            extensions: repos
                .iter()
                .map(|r| r.extensions.iter().filter(|e| e.installed).count() as u32)
                .sum(),
        })
    }

    // MARK: the release

    fn manifest_source() -> String {
        manifest::manifest_source(std::env::var(MANIFEST_ENV).ok().as_deref())
    }

    /// The download sizes shown before switching on (the manifest's), fetched once while the server is off.
    pub async fn load_sizes(&self) {
        if self.sizes.lock().unwrap_or_else(|e| e.into_inner()).is_some() {
            return;
        }
        let source = Self::manifest_source();
        let read = tokio::time::timeout(Duration::from_secs(5), install::read_manifest(&*self.fetch, &source)).await;
        if let Ok(Ok(m)) = read {
            if let Ok(asset) = m.asset_for(current_os(), current_arch()) {
                *self.sizes.lock().unwrap_or_else(|e| e.into_inner()) = Some((
                    asset.size,
                    m.suwayomi_bytes.unwrap_or(manifest::SUWAYOMI_BYTES_FALLBACK),
                ));
            }
        }
    }

    /// The installed server, downloading the release first when there is none (or a newer one is listed and
    /// reachable). A failed update keeps the installed server; a failed first download is the failure the screen shows.
    async fn ensure_installed(&self) -> Result<install::Installed, HostError> {
        let installed = install::installed(&self.root);
        let source = Self::manifest_source();
        let manifest = install::read_manifest(&*self.fetch, &source).await;
        match (installed, manifest) {
            (Some(i), Ok(m)) if i.version == m.version => Ok(i),
            (Some(i), Err(e)) => {
                self.host
                    .note(&format!("Release list unavailable, using {}: {e}", i.version));
                Ok(i)
            }
            (previous, Ok(m)) => match self.download(&source, &m).await {
                Ok(i) => Ok(i),
                Err(e) => match previous {
                    Some(i) => {
                        self.host.note(&format!("Update failed, using {}: {e}", i.version));
                        Ok(i)
                    }
                    None => Err(e),
                },
            },
            (None, Err(e)) => Err(e),
        }
    }

    async fn download(&self, source: &str, m: &Manifest) -> Result<install::Installed, HostError> {
        let asset = m.asset_for(current_os(), current_arch())?.clone();
        *self.sizes.lock().unwrap_or_else(|e| e.into_inner()) = Some((
            asset.size,
            m.suwayomi_bytes.unwrap_or(manifest::SUWAYOMI_BYTES_FALLBACK),
        ));
        self.host.note(&format!("Downloading Yorin server {}", m.version));
        self.host.set_downloading(0, (asset.size > 0).then_some(asset.size));
        let host = self.host.clone();
        let progress = move |done: u64, total: Option<u64>| host.set_downloading(done, total);
        install::install(&*self.fetch, &self.root, source, m, &asset, &progress).await
    }

    // MARK: switching on and off

    /// Downloads if needed and starts the server with the current settings.
    pub async fn activate(self: &Arc<Self>, reset_token: bool) {
        let _op = self.op.lock().await;
        self.forget_connections();
        let prefs = self.prefs();
        let installed = match self.ensure_installed().await {
            Ok(i) => i,
            Err(e) => {
                self.host.set_failed(FailKind::Download, &e.to_string());
                return;
            }
        };
        let _ = std::fs::create_dir_all(self.data_dir());
        self.host
            .start(LaunchConfig {
                exe: installed.exe,
                data_dir: self.data_dir(),
                host: prefs.host().into(),
                port: prefs.port,
                engines: prefs.engines(),
                reset_token,
            })
            .await;
    }

    pub async fn deactivate<R: Runtime>(&self, app: &AppHandle<R>) {
        let _op = self.op.lock().await;
        self.host.reset().await;
        self.forget_connections();
        yorin_net::user::forget_origin(&format!("http://127.0.0.1:{}", self.prefs().port));
        if let Some(manga) = app.try_state::<Arc<MangaState>>() {
            manga.suwayomi.set_managed_base(None);
            manga.mihon.set_base(None);
        }
    }

    fn forget_connections(&self) {
        *self.connected.lock().unwrap_or_else(|e| e.into_inner()) = Connected::default();
    }

    pub async fn set_enabled<R: Runtime>(self: &Arc<Self>, app: &AppHandle<R>, on: bool) -> Result<(), AppError> {
        let mut p = self.prefs();
        p.enabled = on;
        self.save_prefs(p);
        if on {
            self.activate(false).await;
        } else {
            self.deactivate(app).await;
        }
        Ok(())
    }

    pub async fn configure<R: Runtime>(self: &Arc<Self>, app: &AppHandle<R>, patch: HostPatch) -> Result<(), AppError> {
        let old = self.prefs();
        let mut p = old.clone();
        if let Some(port) = patch.port {
            if port < 1024 {
                return Err(AppError::Settings("Pick a port from 1024 to 65535".into()));
            }
            p.port = port;
        }
        if let Some(a) = patch.access {
            p.access = a;
        }
        if let Some(m) = patch.mihon {
            p.mihon = m;
        }
        if let Some(c) = patch.cloudstream {
            p.cloudstream = c;
        }
        if p == old {
            return Ok(());
        }
        let restart = p.enabled && (p.port != old.port || p.access != old.access || p.engines() != old.engines());
        if p.port != old.port {
            yorin_net::user::forget_origin(&format!("http://127.0.0.1:{}", old.port));
        }
        self.save_prefs(p);
        if restart {
            self.activate(false).await;
        }
        let _ = app.emit(EVENT, self.view());
        Ok(())
    }

    /// Makes a new access key: the server restarts with `--reset-token`, the app picks the new key up, and the
    /// devices paired before stop working.
    pub async fn reset_token(self: &Arc<Self>) {
        if self.prefs().enabled {
            self.activate(true).await;
        }
    }

    /// Stops the server (the app is quitting) and returns once its process is gone. Callable from any thread,
    /// more than once, and from a signal task: it doesn't need the async runtime to be free.
    pub fn shutdown(&self) {
        self.host.stop_blocking();
    }

    // MARK: the app uses its own server

    /// Connects what the app uses from the running server, once per address and key: Suwayomi as a manga source
    /// server, and CloudStream extensions as Stremio add-ons.
    async fn integrate<R: Runtime>(self: &Arc<Self>, app: &AppHandle<R>) {
        let status = self.host.status();
        let (Phase::Running, Some(info)) = (&status.phase, &status.info) else {
            return;
        };
        let Some(id) = identity::read(&self.data_dir()) else {
            return;
        };
        self.remember(&id);
        let prefs = self.prefs();
        let origin = format!("http://127.0.0.1:{}", prefs.port);
        yorin_net::user::trust_origin(&origin);
        let base = format!("{origin}/{}", id.token);
        let key = format!("{}/{}/{}", prefs.port, id.server_id, id.token);
        let running = |name: &str| info.engines.iter().any(|e| e.id == name && e.status == "running");
        let (do_suwayomi, do_addons, do_host) = {
            let c = self.connected.lock().unwrap_or_else(|e| e.into_inner());
            (
                prefs.mihon && running(ENGINE_SUWAYOMI) && c.suwayomi.as_deref() != Some(key.as_str()),
                (prefs.cloudstream && running(ENGINE_CLOUDSTREAM) || running(ENGINE_HOST))
                    && c.addons.as_deref() != Some(key.as_str()),
                running(ENGINE_HOST) && c.host.as_deref() != Some(key.as_str()),
            )
        };
        if do_host {
            if let Some(manga) = app.try_state::<Arc<MangaState>>() {
                match mihon::connect(app, &manga, base.clone()).await {
                    Ok(n) => {
                        self.host.note(&format!("Mihon sources in sync ({n})"));
                        self.connected.lock().unwrap_or_else(|e| e.into_inner()).host = Some(key.clone());
                    }
                    Err(e) => self.host.note(&format!("Connecting Mihon sources: {e}")),
                }
            }
        }
        if do_suwayomi {
            if let Some(manga) = app.try_state::<Arc<MangaState>>() {
                // The pinned id (contracts/fixtures/yorin-server): from the token-free base, so it survives key resets.
                let stable = rules::Urls::new(&origin, "").suwayomi_server_id();
                match suwayomi::connect_managed(app, &manga, stable, format!("{base}/suwayomi")).await {
                    Ok(record) => {
                        let mut c = self.connected.lock().unwrap_or_else(|e| e.into_inner());
                        c.suwayomi = Some(key.clone());
                        c.sources = Some(record.sources.len());
                    }
                    Err(e) => self.host.note(&format!("Connecting Mihon sources: {e}")),
                }
            }
        }
        if do_addons {
            if let Some(media) = app.try_state::<Arc<MediaState>>() {
                match sync_addons(&media, &origin, &base).await {
                    Ok(n) => {
                        self.host.note(&format!("CloudStream add-ons in sync ({n})"));
                        self.connected.lock().unwrap_or_else(|e| e.into_inner()).addons = Some(key.clone());
                    }
                    Err(e) => self.host.note(&format!("Syncing CloudStream add-ons: {e}")),
                }
            }
        }
        let _ = app.emit(EVENT, self.view());
    }
}

fn megabytes(bytes: u64) -> String {
    format!("{} MB", (bytes as f64 / 1_048_576.0).round() as u64)
}

// MARK: CloudStream extensions as add-ons

#[derive(Debug, Clone, Serialize, Deserialize)]
struct ManagedAddon {
    /// `yorin-server://<serverId>/<internalName>` (contracts/fixtures/yorin-server): stable while the key changes.
    #[serde(default)]
    addon_key: String,
    manifest_id: String,
    key: String,
    /// The extension's `tvTypes` (Anime, Movie, ...): which Browse modes it lists under (`cloudstream_anime`).
    #[serde(default)]
    types: Vec<String>,
    /// The extension's icon from its repository (`iconUrl`), for "Watching from".
    #[serde(default)]
    icon_url: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ServerAddon {
    internal_name: String,
    manifest_url: String,
}

fn registry_id() -> i64 {
    yorin_shares::source_id("yorin-server", "addons", "")
}

/// An extension's `tvTypes` and icon from the server's repositories.
type ExtensionInfo = (Vec<String>, Option<String>);

const ADDONS_KEY: &str = "managedAddons";

fn managed_addons(media: &MediaState) -> Vec<ManagedAddon> {
    db::setting(&media.conn(), registry_id(), ADDONS_KEY)
        .ok()
        .flatten()
        .and_then(|j| serde_json::from_str(&j).ok())
        .unwrap_or_default()
}

/// Each CloudStream extension the server lists (`GET <base>/addons`) becomes an add-on; the ones that are gone from
/// the list are removed. A key that changed (new access key or port) replaces the old row and drops its stored URL.
async fn sync_addons(media: &MediaState, origin: &str, base: &str) -> Result<usize, AppError> {
    let net = yorin_net::user::shared().ok_or_else(|| AppError::Network("The network client didn't start".into()))?;
    let resp = net.send(Request::get(format!("{base}/addons"))).await?;
    if resp.status != 200 {
        return Err(AppError::Network(format!("The server answered HTTP {}", resp.status)));
    }
    let list: Vec<ServerAddon> =
        serde_json::from_slice(&resp.body).map_err(|e| AppError::Source(format!("addons: {e}")))?;
    let before = managed_addons(media);
    // The extensions' types from the server's repositories; kept from before when they can't be read now.
    let kinds: Option<HashMap<String, ExtensionInfo>> =
        Bridge::new(net.clone(), base).repos(false).await.ok().map(|repos| {
            repos
                .into_iter()
                .flat_map(|r| r.extensions)
                .map(|e| (e.id, (e.kinds, e.icon_url)))
                .collect()
        });
    let mut now: Vec<ManagedAddon> = vec![];
    for a in &list {
        let manifest = media
            .stremio
            .manifest(&a.manifest_url)
            .await
            .map_err(|e| AppError::Network(e.to_string()))?;
        let key = media::commands::install_addon(media, &a.manifest_url, &manifest)?;
        let addon_key = rules::Urls::new(origin, "").addon_key(&a.internal_name);
        let (types, icon_url) = match &kinds {
            Some(k) => k.get(&a.internal_name).cloned().unwrap_or_default(),
            None => before
                .iter()
                .find(|b| b.addon_key == addon_key)
                .map(|b| (b.types.clone(), b.icon_url.clone()))
                .unwrap_or_default(),
        };
        now.push(ManagedAddon {
            addon_key,
            manifest_id: manifest.id.clone(),
            key,
            types,
            icon_url,
        });
    }
    for old in &before {
        let kept = now
            .iter()
            .find(|n| n.addon_key == old.addon_key || n.manifest_id == old.manifest_id);
        match kept {
            Some(n) if n.key == old.key => {}
            Some(_) => forget_secret(media, &old.key),
            None => {
                forget_secret(media, &old.key);
                let _ = db::remove_addon(&media.conn(), &old.key);
            }
        }
    }
    let json = serde_json::to_string(&now).map_err(|e| AppError::Db(e.to_string()))?;
    db::set_setting(&media.conn(), registry_id(), ADDONS_KEY, Some(&json))?;
    Ok(now.len())
}

/// Whether the add-on row `key` is one the Yorin server serves (a CloudStream extension): its lookups get the engine's
/// longer stream timeout.
pub fn is_managed_addon(media: &MediaState, key: &str) -> bool {
    managed_addons(media).iter().any(|a| a.key == key)
}

static HOST: std::sync::OnceLock<Arc<ServerHost>> = std::sync::OnceLock::new();

/// Whether the Yorin server is on its way up (downloading or starting): a lane that finds it unreachable waits and
/// asks again. Off, failed or running: false.
pub fn engine_starting() -> bool {
    HOST.get()
        .is_some_and(|h| matches!(h.status().phase, Phase::Starting | Phase::Downloading { .. }))
}

/// The icons of the CloudStream extensions behind managed add-ons, by add-on row key.
pub fn addon_icons(media: &MediaState) -> HashMap<String, String> {
    managed_addons(media)
        .into_iter()
        .filter_map(|a| a.icon_url.filter(|u| !u.is_empty()).map(|u| (a.key, u)))
        .collect()
}

/// The `tvTypes` of the CloudStream extensions behind managed add-ons, by add-on row key (empty: unknown).
pub fn addon_types(media: &MediaState) -> HashMap<String, Vec<String>> {
    managed_addons(media)
        .into_iter()
        .filter(|a| !a.types.is_empty())
        .map(|a| (a.key, a.types))
        .collect()
}

fn forget_secret(media: &MediaState, key: &str) {
    if yorin_stremio::addons::is_placeholder(key) {
        media.secrets.set(&format!("stremio/{key}"), None);
    }
}

// MARK: IPC

type Svc<'a> = State<'a, Arc<YorinServerService>>;

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_status(svc: Svc<'_>) -> Result<ServerView, AppError> {
    if svc.host.status().phase == Phase::Off {
        svc.load_sizes().await;
    }
    Ok(svc.view())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_set_enabled<R: Runtime>(
    app: AppHandle<R>,
    svc: Svc<'_>,
    on: bool,
) -> Result<ServerView, AppError> {
    svc.set_enabled(&app, on).await?;
    Ok(svc.view())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_configure<R: Runtime>(
    app: AppHandle<R>,
    svc: Svc<'_>,
    patch: HostPatch,
) -> Result<ServerView, AppError> {
    svc.configure(&app, patch).await?;
    Ok(svc.view())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_retry(svc: Svc<'_>) -> Result<ServerView, AppError> {
    svc.activate(false).await;
    Ok(svc.view())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_reset_token(svc: Svc<'_>) -> Result<ServerView, AppError> {
    svc.reset_token().await;
    Ok(svc.view())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_log(svc: Svc<'_>, lines: u32) -> Result<Vec<String>, AppError> {
    Ok(svc.host.log_lines(lines.clamp(1, 400) as usize))
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_repos(
    svc: Svc<'_>,
    manga: State<'_, Arc<crate::manga::MangaState>>,
    refresh: bool,
) -> Result<Vec<ServerRepo>, AppError> {
    adopt_kept(&svc, &manga);
    svc.repos(refresh).await
}

/// Kotatsu and Shosetsu repositories a restored backup brought (kept in `desktop_kept_repo`) run on the server now.
fn adopt_kept(svc: &YorinServerService, manga: &crate::manga::MangaState) {
    if let Ok(rows) = yorin_db::manga::kept_repos(&manga.conn(), &["kotatsu", "shosetsu"]) {
        svc.adopt(&rows);
    }
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_repo(
    svc: Svc<'_>,
    family: String,
    url: String,
    refresh: bool,
) -> Result<ServerRepo, AppError> {
    svc.repo(&family, &url, refresh).await
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_add_repo(
    svc: Svc<'_>,
    manga: State<'_, Arc<crate::manga::MangaState>>,
    family: String,
    url: String,
) -> Result<ServerRepo, AppError> {
    let r = svc.add_repo(&family, &url).await?;
    // Backups write Kotatsu and Shosetsu repos as `mangaRepos` kinds (an IReader index is a novel repo already).
    if matches!(family.as_str(), "kotatsu" | "shosetsu") {
        let _ = yorin_db::manga::keep_repo(&manga.conn(), &url, &r.name, &family);
    }
    Ok(r)
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_remove_repo(
    svc: Svc<'_>,
    manga: State<'_, Arc<crate::manga::MangaState>>,
    family: String,
    url: String,
) -> Result<(), AppError> {
    svc.remove_repo(&family, &url).await?;
    if matches!(family.as_str(), "kotatsu" | "shosetsu") {
        let _ = yorin_db::manga::drop_kept_repo(&manga.conn(), &url);
    }
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_extension<R: Runtime>(
    app: AppHandle<R>,
    svc: Svc<'_>,
    action: String,
    family: String,
    repo_url: String,
    id: String,
) -> Result<(), AppError> {
    svc.extension(&app, &action, &family, &repo_url, &id).await
}

/// Turns "Use for other titles" on or off for installed CloudStream extensions (one, or all with the main switch).
#[tauri::command]
#[specta::specta]
pub async fn yorin_server_set_other_titles<R: Runtime>(
    app: AppHandle<R>,
    svc: Svc<'_>,
    names: Vec<String>,
    on: bool,
) -> Result<Vec<bridge::ExtensionSettings>, AppError> {
    svc.set_other_titles(&app, &names, on).await
}

#[tauri::command]
#[specta::specta]
pub async fn yorin_server_repo_summary(svc: Svc<'_>) -> Result<RepoSummary, AppError> {
    svc.summary().await
}

// MARK: start-up

/// Creates the service, starts the server when it was on, and keeps the UI and the app's connections current.
pub fn start<R: Runtime>(app: &AppHandle<R>) -> Result<(), Box<dyn std::error::Error>> {
    let svc = YorinServerService::new(&app.path().app_data_dir()?)?;
    app.manage(svc.clone());
    let _ = HOST.set(svc.host.clone());

    // Status changes reach the screen (coalesced: a download reports every chunk).
    let handle = app.clone();
    let s = svc.clone();
    tauri::async_runtime::spawn(async move {
        let mut rx = s.host.subscribe();
        while rx.changed().await.is_ok() {
            tokio::time::sleep(Duration::from_millis(150)).await;
            rx.borrow_and_update();
            let _ = handle.emit(EVENT, s.view());
        }
    });

    // Connects the app to its server once it answers (and again after a reset or a port change).
    let handle = app.clone();
    let s = svc.clone();
    tauri::async_runtime::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(2)).await;
            if s.integrating.swap(true, Ordering::AcqRel) {
                continue;
            }
            s.integrate(&handle).await;
            s.integrating.store(false, Ordering::Release);
        }
    });

    quit_signals(app, svc.clone());

    if svc.prefs().enabled {
        let s = svc.clone();
        tauri::async_runtime::spawn(async move { s.activate(false).await });
    }
    Ok(())
}

/// `tauri dev` stops the app with SIGTERM or SIGINT (a terminal's Ctrl+C, a closed terminal's SIGHUP), which skips
/// every `RunEvent`. Stop the server first, then leave through the normal exit (and force it if that stalls).
#[cfg(unix)]
fn quit_signals<R: Runtime>(app: &AppHandle<R>, svc: Arc<YorinServerService>) {
    use tokio::signal::unix::{signal, SignalKind};
    let handle = app.clone();
    tauri::async_runtime::spawn(async move {
        let (Ok(mut term), Ok(mut int), Ok(mut hup)) = (
            signal(SignalKind::terminate()),
            signal(SignalKind::interrupt()),
            signal(SignalKind::hangup()),
        ) else {
            return;
        };
        tokio::select! {
            _ = term.recv() => {}
            _ = int.recv() => {}
            _ = hup.recv() => {}
        }
        let _ = tokio::task::spawn_blocking(move || svc.shutdown()).await;
        handle.exit(0);
        tokio::time::sleep(Duration::from_secs(3)).await;
        std::process::exit(0);
    });
}

#[cfg(not(unix))]
fn quit_signals<R: Runtime>(_app: &AppHandle<R>, _svc: Arc<YorinServerService>) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn engines_map_to_the_servers_names() {
        let mut p = HostPrefs::default();
        // The extension host (`mihon`) always runs; Suwayomi is the optional extra.
        assert_eq!(p.engines(), ["cloudstream", "mihon"]);
        p.mihon = true;
        assert_eq!(p.engines(), ["cloudstream", "mihon", "suwayomi"]);
        p.cloudstream = false;
        assert_eq!(p.engines(), ["mihon", "suwayomi"]);
        assert_eq!(p.host(), "127.0.0.1");
        p.access = Access::Network;
        assert_eq!(p.host(), "0.0.0.0");
    }

    #[test]
    fn prefs_default_to_off_on_4610_for_this_computer() {
        let p = HostPrefs::default();
        assert!(!p.enabled);
        assert_eq!((p.port, p.access), (4610, Access::Local));
        assert!(!p.mihon, "Suwayomi is optional");
        let back: HostPrefs = serde_json::from_str("{}").unwrap();
        assert_eq!(back, p);
    }

    #[test]
    fn stored_repositories_without_a_family_are_aniyomi_ones() {
        let list: Vec<StoredRepo> = serde_json::from_str(
            r#"[{"url":"https://a.example/index.min.json"},{"url":"https://b.example/index.pb","family":"mihon"}]"#,
        )
        .unwrap();
        assert_eq!((list[0].family.as_str(), list[1].family.as_str()), ("aniyomi", "mihon"));
    }

    #[test]
    fn sizes_are_shown_in_megabytes() {
        assert_eq!(megabytes(191_889_408), "183 MB");
    }
}
