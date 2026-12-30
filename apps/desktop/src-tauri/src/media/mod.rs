//! The anime / Movies & TV side of the app (M2): media sources (`yorin-media-src`), Stremio add-ons
//! (`yorin-stremio`), the media library over the shared database, stream resolution for "Where to watch", playback
//! sessions on the loopback proxy, and progress writes with the watched rule (`yorin-media-core`).
//! Commands are in `commands.rs`.

pub mod anilist;
pub mod anime_detect;
pub mod commands;
pub mod jellyfin;
pub mod nuvio;
pub mod people;
pub mod quick;
pub mod shares;
pub mod stremio_import;
pub mod subfiles;
pub mod subtitlecat;
pub mod torbox;

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Duration,
};

use serde_json::Value;
use yorin_db::media as db;
use yorin_media_src::{
    manager::{Manager, RepoRecord, RepoStore},
    HostEnv, MediaError, SettingsStore,
};
use yorin_net::{Net, Request};
use yorin_stremio::{addons, defaults, AddonRef, Fetch, Manifest, StremioClient};

use crate::{commands::AppError, manga::Db};

/// The keychain service for media secrets (source `secret` settings, configured add-on URLs). Debug builds use their
/// own so dev runs never touch the release app's items.
pub fn keychain_service() -> &'static str {
    if cfg!(debug_assertions) {
        "app.yorin.desktop.dev"
    } else {
        "app.yorin.desktop"
    }
}

/// Secrets in the OS keychain (macOS Keychain, Windows Credential Manager, Linux kernel keyring).
pub trait Secrets: Send + Sync + 'static {
    fn get(&self, account: &str) -> Option<String>;
    fn set(&self, account: &str, value: Option<&str>);
}

pub struct Keychain;

/// One credential slot. Windows Credential Manager holds at most 2560 bytes per credential, and `keyring` writes the
/// password as UTF-16, so about 1280 characters: a session (two JWTs) is longer and the write failed silently, which
/// signed the user out on every restart. Longer values are split over several slots.
trait Slots {
    fn read(&self, name: &str) -> Option<String>;
    fn write(&self, name: &str, value: &str) -> bool;
    fn remove(&self, name: &str);
}

struct OsSlots;

impl Slots for OsSlots {
    fn read(&self, name: &str) -> Option<String> {
        keyring::Entry::new(keychain_service(), name).ok()?.get_password().ok()
    }
    fn write(&self, name: &str, value: &str) -> bool {
        keyring::Entry::new(keychain_service(), name)
            .and_then(|e| e.set_password(value))
            .is_ok()
    }
    fn remove(&self, name: &str) {
        if let Ok(e) = keyring::Entry::new(keychain_service(), name) {
            let _ = e.delete_credential();
        }
    }
}

/// UTF-16 units per slot: Windows stores at most 2560 bytes (1280 units) and keyring writes UTF-16, so this leaves
/// room for the terminating null. Counted in units, not chars: a non-BMP char is two.
const SLOT_UNITS: usize = 1200;
/// Marker of a chunked value: `\u{1}yorin-chunks\u{1}<generation>\u{1}<count>`. A secret does not start with a
/// control character, and values that do (or that look like the old marker) are chunked too, so a plain value is
/// never mistaken for a marker.
const MARK: &str = "\u{1}yorin-chunks\u{1}";
/// The marker commit 3d33e5a3e wrote (`yorin-chunked:N`, chunks `name#1..N`); still read.
const LEGACY: &str = "yorin-chunked:";

/// What the main slot holds.
#[derive(Debug, PartialEq)]
enum Head<'a> {
    Plain(&'a str),
    /// Generation (0 for the legacy format) and number of chunks.
    Chunked(u64, usize),
}

fn parse_head(head: &str) -> Head<'_> {
    let digits = |t: &str| !t.is_empty() && t.len() <= 9 && t.bytes().all(|b| b.is_ascii_digit());
    if let Some(rest) = head.strip_prefix(MARK) {
        if let Some((g, n)) = rest.split_once('\u{1}') {
            if digits(g) && digits(n) {
                if let (Ok(g), Ok(n)) = (g.parse(), n.parse()) {
                    return Head::Chunked(g, n);
                }
            }
        }
    } else if let Some(n) = head.strip_prefix(LEGACY) {
        if digits(n) {
            if let Ok(n) = n.parse() {
                return Head::Chunked(0, n);
            }
        }
    }
    Head::Plain(head)
}

fn chunk_name(name: &str, gen: u64, i: usize) -> String {
    if gen == 0 {
        format!("{name}#{i}")
    } else {
        format!("{name}#g{gen}#{i}")
    }
}

fn units(s: &str) -> usize {
    s.encode_utf16().count()
}

/// Splits on char boundaries into parts of at most `SLOT_UNITS` UTF-16 units.
fn split_value(value: &str) -> Vec<&str> {
    let mut parts = vec![];
    let (mut start, mut used) = (0, 0);
    for (i, c) in value.char_indices() {
        let u = c.len_utf16();
        if used + u > SLOT_UNITS {
            parts.push(&value[start..i]);
            start = i;
            used = 0;
        }
        used += u;
    }
    parts.push(&value[start..]);
    parts
}

/// A short value stays a plain credential (what older builds wrote); a long one is a marker plus chunks.
fn slots_get(s: &dyn Slots, name: &str) -> Option<String> {
    let head = s.read(name)?;
    let Head::Chunked(gen, n) = parse_head(&head) else {
        return Some(head);
    };
    let mut out = String::new();
    for i in 1..=n {
        match s.read(&chunk_name(name, gen, i)) {
            Some(part) => out.push_str(&part),
            // Old format with chunks gone: it was a plain value that looked like a marker.
            None if gen == 0 => return Some(head),
            None => return None,
        }
    }
    Some(out)
}

fn remove_chunks(s: &dyn Slots, name: &str, old: Option<(u64, usize)>) {
    if let Some((gen, n)) = old {
        for i in 1..=n {
            s.remove(&chunk_name(name, gen, i));
        }
    }
}

/// Writes `value` without ever damaging the old one: new chunks get fresh names (next generation), the main slot
/// switches last, and only then are the old generation's chunks deleted. A failed write leaves the old value intact.
fn slots_set(s: &dyn Slots, name: &str, value: Option<&str>) -> Result<(), String> {
    let old = s.read(name).and_then(|h| match parse_head(&h) {
        Head::Chunked(g, n) => Some((g, n)),
        Head::Plain(_) => None,
    });
    let Some(value) = value else {
        s.remove(name);
        remove_chunks(s, name, old);
        return Ok(());
    };
    let ambiguous = value.starts_with(MARK) || matches!(parse_head(value), Head::Chunked(..));
    if units(value) <= SLOT_UNITS && !ambiguous {
        if !s.write(name, value) {
            return Err(format!("the keychain refused to store {name}"));
        }
        remove_chunks(s, name, old);
        return Ok(());
    }
    let gen = old.map_or(0, |(g, _)| g) + 1;
    let parts = split_value(value);
    for (i, part) in parts.iter().enumerate() {
        if !s.write(&chunk_name(name, gen, i + 1), part) {
            remove_chunks(s, name, Some((gen, i)));
            return Err(format!("the keychain refused chunk {} of {}", i + 1, name));
        }
    }
    if !s.write(name, &format!("{MARK}{gen}\u{1}{}", parts.len())) {
        remove_chunks(s, name, Some((gen, parts.len())));
        return Err(format!("the keychain refused the marker of {name}"));
    }
    remove_chunks(s, name, old);
    Ok(())
}

impl Secrets for Keychain {
    fn get(&self, account: &str) -> Option<String> {
        slots_get(&OsSlots, account)
    }

    fn set(&self, account: &str, value: Option<&str>) {
        if let Err(e) = slots_set(&OsSlots, account, value) {
            tracing::warn!("keychain write failed: {e}");
        }
    }
}

impl From<MediaError> for AppError {
    fn from(e: MediaError) -> Self {
        match e {
            MediaError::Challenge { host, url } => AppError::Challenge { host, url },
            MediaError::Timeout { .. } => AppError::Timeout(e.to_string()),
            MediaError::Integrity { .. } => AppError::Integrity(e.to_string()),
            MediaError::NotInstalled(_) => AppError::NotFound(e.to_string()),
            other => AppError::Source(other.to_string()),
        }
    }
}

/// `media_source_repo` + flags in the database for the source manager.
struct DbRepoStore(Db);

impl DbRepoStore {
    fn conn(&self) -> std::sync::MutexGuard<'_, yorin_db::rusqlite::Connection> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl RepoStore for DbRepoStore {
    fn repos(&self) -> Vec<RepoRecord> {
        db::source_repos(&self.conn())
            .unwrap_or_default()
            .into_iter()
            .map(|r| RepoRecord {
                url: r.url,
                name: r.name,
                kind: r.kind,
            })
            .collect()
    }
    fn save_repo(&self, repo: &RepoRecord) {
        let _ = db::save_source_repo(
            &self.conn(),
            &db::SourceRepoRow {
                url: repo.url.clone(),
                name: repo.name.clone(),
                kind: repo.kind.clone(),
            },
        );
    }
    fn remove_repo(&self, url: &str) {
        let _ = db::remove_source_repo(&self.conn(), url);
    }
    fn flag(&self, key: &str) -> bool {
        db::flag(&self.conn(), key).unwrap_or(false)
    }
    fn set_flag(&self, key: &str) {
        let _ = db::set_flag(&self.conn(), key);
    }
}

/// Plain values in the database, secrets in the keychain (`media-source/<id>/<key>`).
struct DbSettings {
    db: Db,
    secrets: Arc<dyn Secrets>,
}

impl SettingsStore for DbSettings {
    fn get(&self, source_id: i64, key: &str, secret: bool) -> Option<Value> {
        if secret {
            return self
                .secrets
                .get(&format!("media-source/{source_id}/{key}"))
                .map(Value::String);
        }
        let conn = self.db.lock().unwrap_or_else(|e| e.into_inner());
        db::setting(&conn, source_id, key)
            .ok()
            .flatten()
            .and_then(|j| serde_json::from_str(&j).ok())
    }

    fn set(&self, source_id: i64, key: &str, secret: bool, value: Option<&Value>) {
        if secret {
            let text = value.and_then(|v| v.as_str().map(str::to_string));
            self.secrets.set(
                &format!("media-source/{source_id}/{key}"),
                text.as_deref().filter(|t| !t.is_empty()),
            );
            return;
        }
        let conn = self.db.lock().unwrap_or_else(|e| e.into_inner());
        let _ = db::set_setting(&conn, source_id, key, value.map(|v| v.to_string()).as_deref());
    }
}

/// Stremio's HTTP over the guarded client.
struct NetFetch(Arc<Net>);

impl Fetch for NetFetch {
    fn get(&self, url: &str, timeout: Duration) -> yorin_stremio::BoxFuture<Result<(u16, Vec<u8>), String>> {
        self.get_accepting(url, timeout, "application/json")
    }

    fn get_accepting(
        &self,
        url: &str,
        timeout: Duration,
        accept: &'static str,
    ) -> yorin_stremio::BoxFuture<Result<(u16, Vec<u8>), String>> {
        let net = self.0.clone();
        // Add-ons see which app asks ("Yorin/<version>"), as on iOS.
        let mut request = Request::get(url)
            .header("Accept", accept)
            .header("User-Agent", concat!("Yorin/", env!("CARGO_PKG_VERSION")));
        request.timeout = Some(timeout);
        // The add-ons of the Yorin server this app runs (its origin is trusted while it runs) live on this computer,
        // where the source guard doesn't go; they get the client for servers the user added.
        let trusted = yorin_net::user::is_trusted(url).then(yorin_net::user::shared).flatten();
        Box::pin(async move {
            if let Some(user) = trusted {
                return user
                    .send(request)
                    .await
                    .map(|r| (r.status, r.body.to_vec()))
                    .map_err(|e| e.to_string());
            }
            net.send(request)
                .await
                .map(|r| (r.status, r.body.to_vec()))
                .map_err(|e| e.to_string())
        })
    }
}

/// A stream the user can pick, resolved and kept in the core (the UI only sees its opaque id).
#[derive(Clone)]
pub struct Resolved {
    pub episode_id: i64,
    pub provider_id: String,
    pub provider_name: String,
    pub stream: yorin_media_core::MediaStream,
    pub binge_group: Option<String>,
    pub hints: Option<yorin_stremio::routes::FileHints>,
    /// The provider's own text (Stremio: `name` + `title`), shown under the chips.
    pub raw: Option<String>,
    /// What that text says: quality, size, debrid, codec, audio and subtitle languages.
    pub info: yorin_media_core::release::ReleaseInfo,
    /// A stream that starts only when it plays (a torrent); `stream.url` is then a `magnet:` id.
    pub offer: Option<Offer>,
}

/// A torrent the list offers and `media_play` starts: peer to peer on the torrent engine (only listed when torrent
/// streaming is on), or cached on TorBox, whose HTTPS link is fetched when it plays (`docs/TORBOX.md`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Offer {
    Torrent(yorin_stremio::streams::TorrentRef),
    TorBox(yorin_stremio::streams::TorrentRef),
}

impl Offer {
    /// The torrent behind it either way.
    pub fn torrent(&self) -> &yorin_stremio::streams::TorrentRef {
        match self {
            Offer::Torrent(t) | Offer::TorBox(t) => t,
        }
    }
}

impl Resolved {
    pub fn is_p2p(&self) -> bool {
        matches!(self.offer, Some(Offer::Torrent(_)))
    }

    /// A debrid stream the service doesn't hold yet: the list shows it, Play and failover never pick it.
    pub fn is_uncached_debrid(&self) -> bool {
        self.stream.is_uncached_debrid() || (self.info.debrid.is_some() && self.info.cached == Some(false))
    }

    /// A Nuvio or SkyStream plugin's stream (`plugin:…`): plugins scrape by title and can return the wrong video,
    /// so Play never picks one by itself while an add-on, source or server stream is there.
    pub fn is_plugin(&self) -> bool {
        self.provider_id.starts_with("plugin:")
    }

    /// The torrent behind a P2P or TorBox stream.
    pub fn torrent(&self) -> Option<&yorin_stremio::streams::TorrentRef> {
        self.offer.as_ref().map(Offer::torrent)
    }
}

/// A playback session: its proxy token and what progress writes need.
#[derive(Clone)]
pub struct Session {
    pub media_id: i64,
    pub episode_id: i64,
    pub token: String,
    pub ending_start_ms: Option<i64>,
    /// Stremio video to ask subtitle add-ons for.
    pub video: Option<(String, String)>,
    pub hints: Option<yorin_stremio::routes::FileHints>,
    pub last_written_ms: i64,
    pub seen: bool,
    /// The torrent this session plays (`TorrentService` id); closed with the session.
    pub torrent: Option<u64>,
    /// A title on the user's own server: what playback reports to it.
    pub jellyfin: Option<jellyfin::JellyfinPlay>,
}

pub struct MediaState {
    pub db: Db,
    pub net: Arc<Net>,
    pub cache_dir: PathBuf,
    pub sources: Manager,
    /// Hayase torrent and subtitle extensions (docs/sources-everywhere.md, step 2).
    pub hayase: yorin_media_src::hayase::HayaseManager,
    pub stremio: StremioClient,
    /// Nuvio-format plugins (Sources › Plugins).
    pub plugins: nuvio::Plugins,
    pub secrets: Arc<dyn Secrets>,
    proxy: tokio::sync::OnceCell<yorin_net::proxy::Proxy>,
    pub resolved: Mutex<HashMap<String, Resolved>>,
    /// The stream picked in "Download from…" for an episode: its download plans with it first.
    pub download_picks: Mutex<HashMap<i64, Resolved>>,
    pub sessions: Mutex<HashMap<String, Session>>,
    /// The audio language preference the webview last sent (Settings › Anime, Movies & TV); downloads use it.
    pub audio: Mutex<yorin_media_core::audio::AudioPrefs>,
    /// Settings › Preferred quality, as the webview last sent it.
    pub quality: Mutex<quick::QualityPref>,
    /// Media servers' play session ids by item id, from the last stream lookup.
    pub jellyfin_sessions: Mutex<HashMap<String, String>>,
    /// The TorBox client for the stored key: `None` until read from the keychain, `Some(None)` without a key.
    pub torbox: Mutex<Option<Option<Arc<yorin_torbox::TorBoxClient>>>>,
}

const DEFAULT_ADDONS_SEEDED: &str = "stremio.defaultsSeeded";

impl MediaState {
    pub fn new(db: Db, net: Arc<Net>, data_dir: PathBuf, cache_dir: PathBuf) -> Self {
        let secrets: Arc<dyn Secrets> = Arc::new(Keychain);
        let env = HostEnv::new(Arc::new(net.clone()), tauri::async_runtime::handle().inner().clone());
        let settings = Arc::new(DbSettings {
            db: db.clone(),
            secrets: secrets.clone(),
        });
        let hayase =
            yorin_media_src::hayase::HayaseManager::new(data_dir.join("hayase"), settings.clone(), env.clone());
        let sources = Manager::new(
            data_dir.join("media-sources"),
            Arc::new(DbRepoStore(db.clone())),
            settings,
            env,
        );
        let fetch: Arc<dyn Fetch> = Arc::new(NetFetch(net.clone()));
        #[cfg(debug_assertions)]
        let fetch: Arc<dyn Fetch> = Arc::new(yorin_stremio::fixture::FixtureFetch(fetch));
        let stremio = StremioClient::new(fetch, Some(cache_dir.join("stremio")));
        let plugins = nuvio::Plugins::new(net.clone(), tauri::async_runtime::handle().inner().clone());
        let state = Self {
            db,
            net,
            cache_dir,
            sources,
            hayase,
            stremio,
            plugins,
            secrets,
            proxy: tokio::sync::OnceCell::new(),
            resolved: Mutex::new(HashMap::new()),
            download_picks: Mutex::new(HashMap::new()),
            sessions: Mutex::new(HashMap::new()),
            audio: Mutex::new(Default::default()),
            quality: Mutex::new(Default::default()),
            jellyfin_sessions: Mutex::new(HashMap::new()),
            torbox: Mutex::new(None),
        };
        nuvio::heal_repos(&state);
        state
    }

    pub fn conn(&self) -> std::sync::MutexGuard<'_, yorin_db::rusqlite::Connection> {
        self.db.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Launch work: the default add-ons once per install, then the installed sources. No repo is built in.
    pub fn start(&self) {
        let _ = std::fs::create_dir_all(self.cache_dir.join("stremio"));
        self.seed_default_addons();
        self.sources.load_installed();
        tauri::async_runtime::block_on(self.hayase.load_installed());
        jellyfin::start(self);
        shares::start(self);
    }

    fn seed_default_addons(&self) {
        let conn = self.conn();
        if db::flag(&conn, DEFAULT_ADDONS_SEEDED).unwrap_or(true) {
            return;
        }
        let existing = db::addons(&conn).unwrap_or_default();
        for snapshot in defaults::SNAPSHOTS.iter() {
            if existing.iter().any(|a| a.transport_url == snapshot.manifest_url) {
                continue;
            }
            let _ = db::save_addon(
                &conn,
                &db::AddonRow {
                    transport_url: snapshot.manifest_url.to_string(),
                    manifest_json: snapshot.manifest_json.to_string(),
                    position: snapshot.position,
                    enabled: true,
                    added_at: yorin_db::manga::now_ms(),
                },
            );
        }
        let _ = db::set_flag(&conn, DEFAULT_ADDONS_SEEDED);
        // Debug builds also get the in-process "Test Streams" add-on (docs/media-stremio.md, Debug fixture).
        #[cfg(debug_assertions)]
        if !existing
            .iter()
            .any(|a| a.transport_url == yorin_stremio::fixture::MANIFEST_URL)
        {
            let _ = db::save_addon(
                &conn,
                &db::AddonRow {
                    transport_url: yorin_stremio::fixture::MANIFEST_URL.into(),
                    manifest_json: yorin_stremio::fixture::MANIFEST_JSON.into(),
                    position: 2,
                    enabled: true,
                    added_at: yorin_db::manga::now_ms(),
                },
            );
        }
    }

    /// Installed add-ons with their real URLs (secrets read from the keychain; a missing secret → needs setup).
    pub fn addons(&self) -> Vec<AddonRef> {
        let rows = db::addons(&self.conn()).unwrap_or_default();
        rows.into_iter()
            .filter_map(|row| {
                let manifest = Manifest::parse_str(&row.manifest_json)?;
                let url = if addons::is_placeholder(&row.transport_url) {
                    self.secrets
                        .get(&format!("stremio/{}", row.transport_url))
                        .unwrap_or(row.transport_url.clone())
                } else {
                    row.transport_url.clone()
                };
                Some(AddonRef::new(url, manifest, row.enabled, row.position))
            })
            .collect()
    }

    /// The proxy, started on first use.
    pub async fn proxy(&self) -> Result<&yorin_net::proxy::Proxy, AppError> {
        self.proxy
            .get_or_try_init(|| async {
                let proxy = yorin_net::proxy::Proxy::start().await?;
                proxy.add_converter(
                    "vtt",
                    Arc::new(|body, query| {
                        let delay = query.get("delay").and_then(|d| d.parse().ok()).unwrap_or(0);
                        (
                            yorin_media_core::subtitles::to_webvtt(body, delay).into_bytes(),
                            "text/vtt; charset=utf-8".into(),
                        )
                    }),
                );
                Ok::<_, std::io::Error>(proxy)
            })
            .await
            .map_err(|e| AppError::Io(e.to_string()))
    }
}

#[cfg(test)]
mod keychain_tests {
    use super::*;
    use std::{collections::HashMap, sync::Mutex};

    /// Refuses what Windows refuses: more than 1280 characters in a slot.
    #[derive(Default)]
    struct Fake(Mutex<HashMap<String, String>>);
    impl Slots for Fake {
        fn read(&self, n: &str) -> Option<String> {
            self.0.lock().unwrap().get(n).cloned()
        }
        fn write(&self, n: &str, v: &str) -> bool {
            if v.encode_utf16().count() * 2 > 2560 {
                return false;
            }
            self.0.lock().unwrap().insert(n.into(), v.into());
            true
        }
        fn remove(&self, n: &str) {
            self.0.lock().unwrap().remove(n);
        }
    }

    fn set(f: &Fake, n: &str, v: Option<&str>) {
        slots_set(f, n, v).unwrap();
    }

    #[test]
    fn short_value_round_trips_as_plain_credential() {
        let f = Fake::default();
        set(&f, "k", Some("abc"));
        assert_eq!(f.read("k").as_deref(), Some("abc"));
        assert_eq!(slots_get(&f, "k").as_deref(), Some("abc"));
    }

    #[test]
    fn session_sized_value_round_trips_and_clears() {
        let f = Fake::default();
        let big: String = (0..6000).map(|i| char::from(b'a' + (i % 26) as u8)).collect();
        set(&f, "session", Some(&big));
        assert_eq!(slots_get(&f, "session").as_deref(), Some(big.as_str()));
        // A shorter value replaces it and leaves no stale chunks.
        set(&f, "session", Some(&big[..2000]));
        assert_eq!(slots_get(&f, "session").as_deref(), Some(&big[..2000]));
        set(&f, "session", Some("tiny"));
        assert_eq!(f.0.lock().unwrap().len(), 1);
        set(&f, "session", Some(&big));
        set(&f, "session", None);
        assert!(f.0.lock().unwrap().is_empty());
        assert_eq!(slots_get(&f, "session"), None);
    }

    #[test]
    fn rewrite_leaves_no_stale_chunks() {
        let f = Fake::default();
        let big: String = "x".repeat(6000);
        set(&f, "s", Some(&big));
        let n = f.0.lock().unwrap().len();
        for _ in 0..3 {
            set(&f, "s", Some(&big));
        }
        assert_eq!(f.0.lock().unwrap().len(), n);
        assert_eq!(slots_get(&f, "s").as_deref(), Some(big.as_str()));
    }

    #[test]
    fn a_failed_chunk_write_keeps_the_old_value() {
        /// Fails the k-th write.
        struct Flaky(Fake, Mutex<usize>);
        impl Slots for Flaky {
            fn read(&self, n: &str) -> Option<String> {
                self.0.read(n)
            }
            fn write(&self, n: &str, v: &str) -> bool {
                let mut left = self.1.lock().unwrap();
                if *left == 0 {
                    return false;
                }
                *left -= 1;
                self.0.write(n, v)
            }
            fn remove(&self, n: &str) {
                self.0.remove(n)
            }
        }
        let old: String = "a".repeat(5000);
        let new: String = "b".repeat(7000);
        for k in 0..7 {
            let f = Flaky(Fake::default(), Mutex::new(usize::MAX));
            slots_set(&f, "s", Some(&old)).unwrap();
            let before = f.0 .0.lock().unwrap().len();
            *f.1.lock().unwrap() = k;
            assert!(slots_set(&f, "s", Some(&new)).is_err());
            assert_eq!(slots_get(&f, "s").as_deref(), Some(old.as_str()), "fail at write {k}");
            assert_eq!(f.0 .0.lock().unwrap().len(), before, "no orphans after fail at {k}");
            // And a plain short value failing keeps it too.
            *f.1.lock().unwrap() = 0;
            assert!(slots_set(&f, "s", Some("short")).is_err());
            assert_eq!(slots_get(&f, "s").as_deref(), Some(old.as_str()));
        }
    }

    #[test]
    fn non_bmp_values_stay_under_the_limit() {
        let f = Fake::default();
        // Plain path: 700 emoji are 1400 units, over a slot.
        let emoji: String = "😀".repeat(700);
        set(&f, "e", Some(&emoji));
        assert_eq!(slots_get(&f, "e").as_deref(), Some(emoji.as_str()));
        let mixed: String = "a😀é".repeat(2000);
        set(&f, "m", Some(&mixed));
        assert_eq!(slots_get(&f, "m").as_deref(), Some(mixed.as_str()));
        assert!(split_value(&mixed).iter().all(|p| units(p) <= SLOT_UNITS));
    }

    #[test]
    fn a_value_that_looks_like_a_marker_is_not_misread() {
        let f = Fake::default();
        for v in [
            "yorin-chunked:3",
            "yorin-chunked:1",
            "\u{1}yorin-chunks\u{1}1\u{1}2",
            "yorin-chunked:abc",
        ] {
            set(&f, "k", Some(v));
            assert_eq!(slots_get(&f, "k").as_deref(), Some(v), "{v:?}");
        }
        // A raw head that does not parse is plain, and a legacy head without chunks is its own value.
        f.write("raw", "yorin-chunked:x7");
        assert_eq!(slots_get(&f, "raw").as_deref(), Some("yorin-chunked:x7"));
        f.write("lost", "yorin-chunked:2");
        assert_eq!(slots_get(&f, "lost").as_deref(), Some("yorin-chunked:2"));
    }

    #[test]
    fn the_old_marker_format_is_still_read_and_replaced() {
        let f = Fake::default();
        f.write("s#1", "hello ");
        f.write("s#2", "world");
        f.write("s", "yorin-chunked:2");
        assert_eq!(slots_get(&f, "s").as_deref(), Some("hello world"));
        let big = "z".repeat(3000);
        set(&f, "s", Some(&big));
        assert_eq!(slots_get(&f, "s").as_deref(), Some(big.as_str()));
        assert!(f.read("s#1").is_none() && f.read("s#2").is_none());
    }
}
