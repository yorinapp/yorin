//! Novels (`docs/NOVELS_PLAN.md`): LNReader plugins (`yorin-novel`), the novel tables of the shared database
//! (`yorin_db::novels`), local EPUB books, chapter downloads and the `yorin-book://` protocol the reader runs on.
//! The logic is in `crates/yorin-novel/src/service.rs` and `crates/yorin-db/src/novels.rs`; this is the thin shell.
//! Commands are in `commands.rs`, the protocol in `protocol.rs`.
//!
//! The webview never talks to a site: plugin requests go through the guarded `Net` (a Cloudflare check becomes
//! `AppError::Challenge`, solved by the user in the `challenge_open` window), and images and covers through the
//! protocol, which fetches them with the plugin's site as referer.

pub mod annotations;
pub mod bookfiles;
pub mod books;
pub mod browser;
pub mod commands;
pub mod details;
pub mod fonts;
pub mod gutenberg;
pub mod opds;
pub mod protocol;

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use yorin_db::novels::{self as db, NovelRow};
use yorin_net::Net;
use yorin_novel::{
    epub::EpubFile,
    manager::Manager,
    opds::{Feed, Search},
    service::{self, Db, DbRepoStore, DbStorage},
    HostEnv, NovelError,
};

use crate::{
    commands::AppError,
    media::{Keychain, Secrets},
};

pub const EVENT_NOVELS_CHANGED: &str = "novels-changed";

/// The site a source is used at, one answer for everything that shows or uses it (Open in browser, the source's
/// subtitle, check windows, a download's Referer and cookie scope): the declared `site` unless that is a placeholder (a
/// plugin whose base URL is a setting declares e.g. `https://example.invalid`); else the origin of the first real
/// absolute address in `known` (the novel's, the candidate's, the file's, in that order); else the first real host the
/// plugin has requested (`used_hosts`); else the declared one.
pub(super) fn effective_site_from(declared: &str, known: &[&str], used_hosts: &[String]) -> String {
    let real = |u: &url::Url| u.host_str().is_some_and(|h| !placeholder_host(&h.to_ascii_lowercase()));
    if url::Url::parse(declared).is_ok_and(|u| real(&u)) {
        return declared.to_string();
    }
    for address in known {
        if let Ok(u) = url::Url::parse(address) {
            if matches!(u.scheme(), "http" | "https") && real(&u) {
                return u.origin().ascii_serialization();
            }
        }
    }
    match used_hosts.iter().find(|h| !placeholder_host(&h.to_ascii_lowercase())) {
        Some(h) => format!("https://{h}"),
        None => declared.to_string(),
    }
}

/// A host that never resolves (`*.invalid`, `*.example`, `*.test`, `*.localhost`): what a plugin declares as its `site`
/// when the real base URL is a setting.
pub(super) fn placeholder_host(h: &str) -> bool {
    [".invalid", ".example", ".test", ".localhost"]
        .iter()
        .any(|t| h.ends_with(t))
        || ["invalid", "example", "test", "localhost"].contains(&h)
}

impl From<NovelError> for AppError {
    fn from(e: NovelError) -> Self {
        match e {
            NovelError::Call {
                kind: yorin_novel::ErrorKind::Challenge,
                url,
                ..
            } => {
                let url = url.unwrap_or_default();
                let host = url::Url::parse(&url)
                    .ok()
                    .and_then(|u| u.host_str().map(str::to_string))
                    .unwrap_or_default();
                AppError::Challenge { host, url }
            }
            NovelError::Call {
                kind: yorin_novel::ErrorKind::Blocked,
                url,
                ..
            } => {
                let url = url.unwrap_or_default();
                let host = url::Url::parse(&url)
                    .ok()
                    .and_then(|u| u.host_str().map(str::to_string))
                    .unwrap_or_default();
                AppError::Blocked { host, url }
            }
            NovelError::Timeout { .. } => AppError::Timeout(e.to_string()),
            NovelError::Integrity { .. } => AppError::Integrity(e.to_string()),
            NovelError::NotFound(_) => AppError::NotFound(e.to_string()),
            NovelError::Io(_) => AppError::Io(e.to_string()),
            other => AppError::Source(other.to_string()),
        }
    }
}

/// How many opened books are kept for the protocol (a zip's directory is parsed once).
const OPEN_BOOKS: usize = 4;

/// One cached catalog page: (server source id, page url) and its parsed feed.
type FeedEntry = ((i64, String), Arc<Feed>);

pub struct NovelsState {
    pub db: Db,
    pub net: Arc<Net>,
    pub manager: Manager,
    /// `<app data>/novels`: `plugins/`, `books/`, `downloads/`.
    pub root: PathBuf,
    /// Covers and images fetched for the protocol.
    pub cache_dir: PathBuf,
    books: Mutex<Vec<(PathBuf, Arc<EpubFile>)>>,
    /// OPDS server passwords (`opds/<source id>`), in the OS keychain.
    pub secrets: Arc<dyn Secrets>,
    /// Project Gutenberg's robot policy: one request at a time, two seconds apart.
    pub gutenberg: yorin_novel::gutenberg::Pacer,
    /// The last catalog pages read (source id, url), so a Back or an Add to library asks nothing again.
    feeds: Mutex<Vec<FeedEntry>>,
    /// Where each server can be searched, learned from its pages.
    searches: Mutex<std::collections::HashMap<i64, Search>>,
    /// The OPDS server list, kept in memory: a source name is looked up while a caller holds the database
    /// connection, and the connection's mutex is not reentrant (reading it there again deadlocked every command).
    opds: Mutex<Vec<opds::ServerRecord>>,
    /// Plugin book files: the lists and the downloads in progress.
    pub book_files: bookfiles::BookFileState,
    /// Plugin requests: the guarded client, or a hidden web view for hosts in browser mode.
    pub transport: yorin_novel::browser::RoutingTransport,
    /// The hidden web views (set once the app exists).
    pub web: std::sync::OnceLock<Arc<browser::WebFetcher<tauri::Wry>>>,
    /// The manga side, which holds the Yorin server's host sources (Shosetsu, IReader and Tsundoku run there).
    pub hosted: std::sync::OnceLock<Arc<crate::manga::MangaState>>,
}

/// How many catalog pages are kept.
const OPEN_FEEDS: usize = 16;

impl NovelsState {
    pub fn new(db: Db, net: Arc<Net>, data_dir: PathBuf, cache_dir: PathBuf) -> Self {
        let root = data_dir.join("novels");
        let router = Arc::new(yorin_novel::browser::Router::new(Some(root.join("browser-hosts.json"))));
        let transport = yorin_novel::browser::RoutingTransport::new(net.clone(), router);
        let env = HostEnv::new(
            Arc::new(transport.clone()),
            Arc::new(DbStorage(db.clone())),
            tauri::async_runtime::handle().inner().clone(),
        );
        let manager = Manager::new(root.join("plugins"), Arc::new(DbRepoStore(db.clone())), env);
        let opds = Mutex::new(opds::load_records(&db));
        Self {
            db,
            net,
            manager,
            root,
            cache_dir: cache_dir.join("novels"),
            books: Mutex::new(Vec::new()),
            secrets: Arc::new(Keychain),
            gutenberg: yorin_novel::gutenberg::Pacer::default(),
            feeds: Mutex::new(Vec::new()),
            searches: Mutex::new(std::collections::HashMap::new()),
            opds,
            book_files: bookfiles::BookFileState::default(),
            transport,
            web: std::sync::OnceLock::new(),
            hosted: std::sync::OnceLock::new(),
        }
    }

    /// Gives plugin requests their hidden web views (browser mode, checks that pass by themselves).
    pub fn attach_browser(&self, app: tauri::AppHandle<tauri::Wry>, registry: Arc<yorin_novel::browser::Registry>) {
        let web = browser::WebFetcher::new(app, self.net.clone(), registry);
        self.transport.set_fetcher(Arc::new(browser::Fetcher(web.clone())));
        let _ = self.web.set(web);
    }

    pub fn router(&self) -> &Arc<yorin_novel::browser::Router> {
        self.transport.router()
    }

    pub fn cached_feed(&self, source_id: i64, url: &str) -> Option<Arc<Feed>> {
        let feeds = self.feeds.lock().unwrap_or_else(|e| e.into_inner());
        feeds
            .iter()
            .find(|((s, u), _)| *s == source_id && u == url)
            .map(|(_, f)| f.clone())
    }

    pub fn remember_feed(&self, source_id: i64, url: &str, feed: Arc<Feed>) {
        let mut feeds = self.feeds.lock().unwrap_or_else(|e| e.into_inner());
        feeds.retain(|((s, u), _)| !(*s == source_id && u == url));
        feeds.insert(0, ((source_id, url.to_string()), feed));
        feeds.truncate(OPEN_FEEDS);
    }

    pub fn forget_feeds(&self, source_id: i64) {
        self.feeds
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .retain(|((s, _), _)| *s != source_id);
        self.searches
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&source_id);
    }

    pub fn search_of(&self, source_id: i64) -> Option<Search> {
        self.searches
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(&source_id)
            .cloned()
    }

    pub fn learn_search(&self, source_id: i64, search: Search) {
        self.searches
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(source_id, search);
    }

    /// A scratch folder for downloads in progress.
    pub fn tmp_dir(&self) -> PathBuf {
        self.root.join("tmp")
    }

    pub fn conn(&self) -> std::sync::MutexGuard<'_, yorin_db::rusqlite::Connection> {
        self.db.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn books_dir(&self) -> PathBuf {
        self.root.join("books")
    }

    pub fn downloads_dir(&self) -> PathBuf {
        self.root.join("downloads")
    }

    /// Launch work: the installed plugins (blocking: each load runs the plugin script).
    pub fn start(&self) {
        let _ = std::fs::create_dir_all(self.books_dir());
        let _ = std::fs::create_dir_all(self.downloads_dir());
        let _ = std::fs::create_dir_all(&self.cache_dir);
        // Downloads in progress when the app last quit are not resumed.
        let _ = std::fs::remove_dir_all(self.tmp_dir());
        self.place_books_once();
        self.manager.load_installed();
    }

    /// Once per device: books downloaded before a book took its files-only entry's place get it now
    /// (`yorin_novel::place::cleanup_in`). The flag is a file next to the plugins, written only after the pass worked.
    fn place_books_once(&self) {
        let flag = self.root.join("book-place-v1.done");
        if flag.exists() {
            return;
        }
        let _ = std::fs::create_dir_all(&self.root);
        let done = {
            let mut conn = self.conn();
            yorin_novel::place::cleanup_in(&mut conn)
        };
        match done {
            Ok(_) => {
                let _ = std::fs::write(&flag, b"1\n");
            }
            Err(e) => eprintln!("novels: book place cleanup failed: {e}"),
        }
    }

    /// The URL prefix the webview loads protocol resources from.
    pub fn asset_base() -> &'static str {
        if cfg!(windows) {
            "http://yorin-book.localhost/"
        } else {
            "yorin-book://localhost/"
        }
    }

    /// A novel's cover through the protocol (`None` without one); `v` changes with the stored cover URL.
    pub fn cover_url(novel_id: i64, cover: Option<&str>) -> Option<String> {
        let cover = cover.filter(|c| !c.is_empty())?;
        let v = &yorin_novel::sha256_hex(cover.as_bytes())[..10];
        Some(format!("{}cover/{novel_id}?v={v}", Self::asset_base()))
    }

    /// A remote image through the protocol, fetched with the plugin's site as referer.
    pub fn image_url(source_id: i64, remote: Option<&str>) -> Option<String> {
        let remote = remote.filter(|u| !u.is_empty())?;
        if !(remote.starts_with("http://") || remote.starts_with("https://")) {
            return Some(remote.to_string());
        }
        Some(format!(
            "{}img/{source_id}?u={}",
            Self::asset_base(),
            url::form_urlencoded::byte_serialize(remote.as_bytes()).collect::<String>()
        ))
    }

    /// A plugin icon through the protocol.
    pub fn icon_url(remote: Option<&str>) -> Option<String> {
        let remote = remote.filter(|u| u.starts_with("http://") || u.starts_with("https://"))?;
        Some(format!(
            "{}icon?u={}",
            Self::asset_base(),
            url::form_urlencoded::byte_serialize(remote.as_bytes()).collect::<String>()
        ))
    }

    /// The `AppError` of a failed call to a source: a Cloudflare check carries the plugin's site for the challenge
    /// window.
    pub fn error(&self, source_id: i64, e: NovelError) -> AppError {
        if let NovelError::Call {
            kind: yorin_novel::ErrorKind::Challenge,
            url: Some(_),
            ..
        } = &e
        {
            // The runtime names the address that showed the check (it may differ from the plugin's `site`, e.g.
            // a configurable base URL): the challenge window opens there.
            return e.into();
        }
        if e.kind() == Some(yorin_novel::ErrorKind::Challenge) {
            if let Some(site) = self.manager.get(source_id).map(|p| p.entry.site.clone()) {
                // A placeholder site (`*.invalid`, `*.example`, `*.test`) never resolves: prefer a real host the
                // plugin has requested (e.g. its configured base URL).
                let real = self.effective_site(source_id, &[]);
                let host = url::Url::parse(&real)
                    .ok()
                    .and_then(|u| u.host_str().map(str::to_string))
                    .unwrap_or_default();
                let url = if real == site { site } else { format!("{real}/") };
                return AppError::Challenge { host, url };
            }
        }
        e.into()
    }

    /// [`effective_site_from`] for an installed source (its declared site and the hosts it has requested).
    /// The manga side when `source_id` is a novel source of the Yorin server's host.
    pub(super) fn host_of(&self, source_id: i64) -> Option<&Arc<crate::manga::MangaState>> {
        self.hosted
            .get()
            .filter(|m| crate::manga::mihon::is_novel_source(m, source_id))
    }

    pub(super) fn effective_site(&self, source_id: i64, known: &[&str]) -> String {
        if let Some(host) = self.host_of(source_id) {
            return host.mihon.get(source_id).and_then(|s| s.base_url).unwrap_or_default();
        }
        let Some(p) = self.manager.get(source_id) else {
            return String::new();
        };
        let used: Vec<String> = self
            .router()
            .hosts_of(&p.entry.id, &[])
            .into_iter()
            .map(|(h, _)| h)
            .collect();
        effective_site_from(&p.entry.site, known, &used)
    }

    /// The name a source is shown with.
    pub fn source_name(&self, source_id: i64) -> Option<String> {
        if source_id == yorin_novel::local_source_id() {
            return Some("Books".into());
        }
        if source_id == yorin_novel::ids::gutenberg_source_id() {
            return Some("Project Gutenberg".into());
        }
        if let Some(server) = self.opds_server(source_id) {
            return Some(server.name);
        }
        if let Some(host) = self.host_of(source_id) {
            return host.mihon.get(source_id).map(|s| s.name);
        }
        self.manager.get(source_id).map(|p| p.entry.name.clone())
    }

    /// An open book, from the small cache.
    pub fn book(&self, path: &Path) -> Result<Arc<EpubFile>, NovelError> {
        {
            let books = self.books.lock().unwrap_or_else(|e| e.into_inner());
            if let Some((_, b)) = books.iter().find(|(p, _)| p == path) {
                return Ok(b.clone());
            }
        }
        let book = Arc::new(EpubFile::open(path)?);
        let mut books = self.books.lock().unwrap_or_else(|e| e.into_inner());
        books.retain(|(p, _)| p != path);
        books.insert(0, (path.to_path_buf(), book.clone()));
        books.truncate(OPEN_BOOKS);
        Ok(book)
    }

    /// Whether a book's file is gone (its row says "File missing: import it again").
    pub fn file_missing(novel: &NovelRow) -> bool {
        service::is_local(novel) && !novel.file_path.as_deref().is_some_and(|p| Path::new(p).is_file())
    }

    /// The library update's queue for novels (plugin novels only).
    pub fn update_queue(
        &self,
        category: Option<u32>,
        rules: &yorin_core::library_update::UpdateRules,
    ) -> Result<db::UpdateQueue, AppError> {
        Ok(db::update_queue(
            &self.conn(),
            category,
            rules,
            yorin_novel::local_source_id(),
        )?)
    }

    /// Re-fetches one novel for the library update; returns how many chapters are new.
    pub async fn update_one(&self, novel_id: i64) -> Result<usize, AppError> {
        let source = db::novel(&self.conn(), novel_id)?
            .map(|n| n.source_id)
            .unwrap_or_default();
        self.refresh(novel_id, yorin_db::manga::now_ms())
            .await
            .map(|r| r.added)
            .map_err(|e| match e {
                RefreshError::Plugin(e) => self.error(source, e),
                RefreshError::App(e) => e,
            })
    }

    /// [`service::refresh`], or the Yorin server's host for a novel of one of its sources.
    pub async fn refresh(&self, novel_id: i64, now: i64) -> Result<service::Refreshed, RefreshError> {
        let novel = db::novel(&self.conn(), novel_id)
            .map_err(|e| RefreshError::App(e.into()))?
            .ok_or_else(|| RefreshError::App(AppError::NotFound("This novel is not in the database.".into())))?;
        let Some(host) = self.host_of(novel.source_id) else {
            return service::refresh(&self.db, &self.manager, novel_id, now)
                .await
                .map_err(RefreshError::Plugin);
        };
        let (details, chapters) = crate::manga::mihon::novel_update(host, novel.source_id, &novel.url, &novel.title)
            .await
            .map_err(RefreshError::App)?;
        let genres = db::split_genres(details.genre.as_deref());
        let text = |s: &Option<String>| s.as_ref().map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        let details = db::NovelDetails {
            title: text(&details.title),
            author: text(&details.author),
            artist: text(&details.artist),
            description: text(&details.description),
            genres: (!genres.is_empty()).then_some(genres),
            status: Some(i64::from(details.status)).filter(|s| *s != 0),
            cover_url: text(&details.thumbnail_url),
        };
        let rows: Vec<db::NewChapter> = chapters
            .iter()
            .map(|c| db::NewChapter {
                url: c.url.clone(),
                name: c.name.clone(),
                number: if c.chapter_number > 0.0 {
                    f64::from(c.chapter_number)
                } else {
                    -1.0
                },
                volume: -1.0,
                date_upload: c.date_upload,
            })
            .collect();
        let mut conn = self.conn();
        let updated = db::update_details(&conn, novel_id, &details, now)
            .map_err(|e| RefreshError::App(e.into()))?
            .unwrap_or(novel);
        let added = db::sync_chapters(&mut conn, novel_id, &rows, now).map_err(|e| RefreshError::App(e.into()))?;
        Ok(service::Refreshed { novel: updated, added })
    }

    /// A hosted novel chapter's text (the pages' texts joined).
    pub async fn hosted_text(
        &self,
        source_id: i64,
        chapter_url: &str,
        name: &str,
    ) -> Result<service::ChapterText, AppError> {
        let host = self
            .host_of(source_id)
            .ok_or_else(|| AppError::NotFound("This source is not installed.".into()))?;
        let chapter = yorin_server_host::mihon::HostChapter {
            url: chapter_url.to_string(),
            name: name.to_string(),
            ..Default::default()
        };
        let html = crate::manga::mihon::novel_chapter_html(host, source_id, &chapter).await?;
        Ok(service::ChapterText {
            html,
            source: service::TextSource::Plugin,
            page_url: None,
            css: String::new(),
        })
    }
}

/// What a refresh can fail with: a plugin's error (kept for [`NovelsState::error`]) or the app's.
pub enum RefreshError {
    Plugin(NovelError),
    App(AppError),
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Regression: a novel's page asked for its source name while holding the connection, and the name lookup
    /// read the OPDS servers through the same (non-reentrant) mutex, which hung every later command.
    #[test]
    fn source_name_does_not_lock_the_database() {
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let db: Db = Arc::new(Mutex::new(yorin_db::open_in_memory().unwrap()));
            let dir = std::env::temp_dir().join(format!("yorin-novels-test-{}", std::process::id()));
            let state = NovelsState::new(
                db,
                Arc::new(Net::new(Arc::new(yorin_net::Jar::in_memory())).unwrap()),
                dir.clone(),
                dir.join("cache"),
            );
            let conn = state.conn();
            let name = state.source_name(12345);
            drop(conn);
            tx.send(name).unwrap();
        });
        let name = rx
            .recv_timeout(std::time::Duration::from_secs(10))
            .expect("source_name blocked on the database lock");
        assert_eq!(name, None);
    }

    #[test]
    fn a_placeholder_site_gives_way_to_a_real_address_or_a_used_host() {
        let used = vec!["files.real.net".to_string()];
        // A real declared site is kept.
        assert_eq!(
            effective_site_from("https://novels.real.org", &["https://other.org/x"], &used),
            "https://novels.real.org"
        );
        // A placeholder: the novel's absolute address first, then the candidate's, the file's, then a used host.
        let declared = "https://example.invalid";
        assert_eq!(
            effective_site_from(
                declared,
                &["/novel/a", "https://books.real.org/book/9?x=1", "https://f.real.net/a"],
                &used
            ),
            "https://books.real.org"
        );
        assert_eq!(
            effective_site_from(declared, &["novel/a", "http://files.real.net:8080/a.epub"], &[]),
            "http://files.real.net:8080"
        );
        assert_eq!(
            effective_site_from(declared, &["novel/a"], &used),
            "https://files.real.net"
        );
        assert_eq!(
            effective_site_from(declared, &["novel/a", "ftp://x.real.org/a"], &[]),
            declared
        );
        // A relative novel path joins onto it, so "Open in browser" never opens the placeholder.
        let site = effective_site_from(declared, &["novel/a"], &used);
        assert_eq!(
            yorin_novel::service::absolute(&site, "novel/a").as_deref(),
            Some("https://files.real.net/novel/a")
        );
    }
}
