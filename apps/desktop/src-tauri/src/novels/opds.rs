//! OPDS servers in Novels (`docs/NOVELS_PLAN.md`, Phase 3): the servers the user adds (Calibre-Web, Kavita, Komga,
//! Standard Ebooks, any OPDS 1.2 or 2.0 catalog), browsing them and downloading a book into the library.
//!
//! - A server is `{name, url, user}` (`desktop_novel_plugin_storage`, plugin id `@yorin/opds-servers`) and its
//!   password sits in the OS keychain under `opds/<source id>`. Neither goes into a backup, a log or an error.
//! - Requests use the user-server client (`yorin_net::user`: LAN addresses allowed, redirects only on the same
//!   origin). `Authorization: Basic` goes to the server's own origin and nowhere else.
//! - The webview never fetches: covers come through the `yorin-book://…/img/<source id>?u=` route, which signs
//!   them for a server, and "Add to library" downloads here and imports with the OPDS source id and the entry's
//!   Atom `id` as the url.

use std::{
    path::{Path, PathBuf},
    sync::Arc,
    time::Duration,
};

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Runtime, State};
use tokio::io::AsyncWriteExt;
use yorin_db::{manga::now_ms, novels as db};
use yorin_net::{user, Request, Streaming};
use yorin_novel::{
    ids::opds_source_id,
    opds::{self, Feed, Publication},
    service::{self, Origin},
};

use super::{
    commands::{changed, get_novel, sid, Novel},
    NovelsState,
};
use crate::commands::AppError;

type St<'a> = State<'a, Arc<NovelsState>>;

const STORE_ID: &str = "@yorin/opds-servers";
const STORE_KEY: &str = "servers";
const ACCEPT: &str = "application/atom+xml, application/opds+json;q=0.9, application/xml;q=0.5, */*;q=0.1";
const USER_AGENT: &str = "Yorin (https://yorin.app)";
/// What a sign-in failure's message starts with: the UI offers "Edit server" for it.
pub const AUTH_PREFIX: &str = "Sign-in needed";
/// The largest book taken from a catalog.
const MAX_BOOK: u64 = 1024 * 1024 * 1024;

// ── Shapes ────────────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ServerRecord {
    pub name: String,
    /// The catalog's start page, as saved: trimmed, no trailing slash.
    pub url: String,
    #[serde(default)]
    pub user: String,
}

impl ServerRecord {
    pub fn source_id(&self) -> i64 {
        opds_source_id(&self.url, &self.user)
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelOpdsServer {
    pub source_id: String,
    pub name: String,
    pub url: String,
    pub host: String,
    pub user: String,
    pub has_password: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelOpdsSaved {
    pub server: NovelOpdsServer,
    /// Set when the server did not answer as a catalog (it is saved anyway, to be edited).
    pub warning: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelNavLink {
    pub title: String,
    pub href: String,
    pub summary: Option<String>,
}

/// A book in a catalog (OPDS server or Project Gutenberg).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelPublication {
    /// The entry's id: the library url once added (Gutenberg: the ebook number).
    pub id: String,
    pub title: String,
    pub authors: Vec<String>,
    pub summary: Option<String>,
    pub language: Option<String>,
    /// Through the app's image route; `None` without a cover.
    pub cover_url: Option<String>,
    /// What can be downloaded: `EPUB`, `PDF`.
    pub formats: Vec<String>,
    pub can_download: bool,
    pub in_library: bool,
    pub novel_id: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelOpdsGroup {
    pub title: String,
    pub href: Option<String>,
    pub navigation: Vec<NovelNavLink>,
    pub publications: Vec<NovelPublication>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelOpdsFeed {
    /// The page's address (what `novel_opds_add` names the page by).
    pub url: String,
    pub title: String,
    pub navigation: Vec<NovelNavLink>,
    pub publications: Vec<NovelPublication>,
    pub groups: Vec<NovelOpdsGroup>,
    pub next: Option<String>,
    pub previous: Option<String>,
    pub can_search: bool,
}

// ── Servers and secrets ───────────────────────────────────────────────────────────────────────

fn account(source_id: i64) -> String {
    format!("opds/{source_id}")
}

fn host_of(url: &str) -> String {
    url::Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_default()
}

fn same_origin(a: &str, b: &str) -> bool {
    match (url::Url::parse(a), url::Url::parse(b)) {
        (Ok(a), Ok(b)) => user::origin_of(&a) == user::origin_of(&b),
        _ => false,
    }
}

/// The address as saved: trimmed, without a trailing slash, http or https.
pub fn clean_url(raw: &str) -> Result<String, AppError> {
    let url = raw.trim().trim_end_matches('/').to_string();
    let parsed = url::Url::parse(&url).map_err(|_| AppError::Settings("That doesn’t look like an address.".into()))?;
    if parsed.scheme() != "http" && parsed.scheme() != "https" {
        return Err(AppError::Settings(
            "A server address starts with https:// or http://.".into(),
        ));
    }
    if parsed.host_str().is_none() {
        return Err(AppError::Settings("That address has no host.".into()));
    }
    Ok(url)
}

/// The saved server list, read once when the app starts (afterwards [`NovelsState::opds_records`] is in memory).
/// Account sync learns their source ids here, so a novel it creates from one of them is a book.
pub(super) fn load_records(db: &yorin_novel::service::Db) -> Vec<ServerRecord> {
    let conn = db.lock().unwrap_or_else(|e| e.into_inner());
    let list: Vec<ServerRecord> = db::storage_get(&conn, STORE_ID, STORE_KEY)
        .ok()
        .flatten()
        .and_then(|j| serde_json::from_str(&j).ok())
        .unwrap_or_default();
    yorin_account::book_sources::set_opds_servers(list.iter().map(ServerRecord::source_id));
    list
}

impl NovelsState {
    /// Never touches the database, so it is safe while the caller holds the connection.
    pub fn opds_records(&self) -> Vec<ServerRecord> {
        self.opds.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn save_opds_records(&self, list: &[ServerRecord]) -> Result<(), AppError> {
        let json = serde_json::to_string(list).map_err(|e| AppError::Db(e.to_string()))?;
        db::storage_set(&self.conn(), STORE_ID, STORE_KEY, &json)?;
        *self.opds.lock().unwrap_or_else(|e| e.into_inner()) = list.to_vec();
        yorin_account::book_sources::set_opds_servers(list.iter().map(ServerRecord::source_id));
        Ok(())
    }

    pub fn opds_server(&self, source_id: i64) -> Option<ServerRecord> {
        self.opds_records().into_iter().find(|r| r.source_id() == source_id)
    }

    fn server_dto(&self, r: &ServerRecord) -> NovelOpdsServer {
        let id = r.source_id();
        NovelOpdsServer {
            source_id: id.to_string(),
            name: r.name.clone(),
            url: r.url.clone(),
            host: host_of(&r.url),
            user: r.user.clone(),
            has_password: self.secrets.get(&account(id)).is_some_and(|p| !p.is_empty()),
        }
    }

    /// `Authorization` for a request to `target`: only the server's own origin gets it.
    pub fn opds_auth(&self, server: &ServerRecord, target: &str) -> Option<String> {
        if !same_origin(&server.url, target) {
            return None;
        }
        let password = self.secrets.get(&account(server.source_id())).unwrap_or_default();
        opds::basic_auth_header(&server.user, &password)
    }

    /// A page of a server's catalog, from the small cache or the server.
    pub(super) async fn server_feed(&self, source_id: i64, url: &str) -> Result<Arc<Feed>, AppError> {
        if let Some(hit) = self.cached_feed(source_id, url) {
            return Ok(hit);
        }
        let server = self
            .opds_server(source_id)
            .ok_or_else(|| AppError::NotFound("This server was removed.".into()))?;
        let auth = self.opds_auth(&server, url);
        let response = user_send(url, auth, ACCEPT).await?;
        let feed = Arc::new(read_feed(&response)?);
        if let Some(search) = feed.search.clone() {
            self.learn_search(source_id, search);
        }
        self.remember_feed(source_id, url, feed.clone());
        Ok(feed)
    }

    /// The server's search template: the one a page gave, or the OpenSearch description it points to.
    pub(super) async fn search_template(&self, server: &ServerRecord) -> Result<String, AppError> {
        let source_id = server.source_id();
        if self.search_of(source_id).is_none() {
            self.server_feed(source_id, &server.url).await?;
        }
        let search = self
            .search_of(source_id)
            .ok_or_else(|| AppError::Source("This server doesn’t offer search.".into()))?;
        if let Some(template) = search.template {
            return Ok(template);
        }
        let description = search
            .description
            .ok_or_else(|| AppError::Source("This server doesn’t offer search.".into()))?;
        let auth = self.opds_auth(server, &description);
        let response = user_send(&description, auth, "application/opensearchdescription+xml, */*").await?;
        let template =
            opds::parse_opensearch(&response.body, &response.url).map_err(|e| AppError::Source(e.to_string()))?;
        self.learn_search(
            source_id,
            opds::Search {
                description: Some(description),
                template: Some(template.clone()),
            },
        );
        Ok(template)
    }

    pub(super) fn publication_dto(&self, source_id: i64, p: &Publication) -> NovelPublication {
        let url = library_url(p);
        let row = db::novel_by_url(&self.conn(), source_id, &url).ok().flatten();
        let mut formats: Vec<String> = vec![];
        for a in &p.acquisitions {
            let label = match a.media_type.split(';').next().unwrap_or("").trim() {
                "application/epub+zip" => "EPUB",
                "application/pdf" => "PDF",
                _ => continue,
            };
            if !formats.iter().any(|f| f == label) {
                formats.push(label.to_string());
            }
        }
        NovelPublication {
            id: url,
            title: p.title.clone(),
            authors: p.authors.clone(),
            summary: p.summary.clone(),
            language: p.language.clone(),
            cover_url: NovelsState::image_url(source_id, p.cover.as_deref().or(p.thumbnail.as_deref())),
            formats,
            can_download: opds::pick_acquisition(&p.acquisitions).is_some(),
            in_library: row.as_ref().is_some_and(|n| n.favorite),
            novel_id: row.map(|n| n.id as u32),
        }
    }

    pub(super) fn feed_dto(&self, source_id: i64, url: &str, feed: &Feed) -> NovelOpdsFeed {
        let nav = |list: &[opds::NavLink]| {
            list.iter()
                .map(|n| NovelNavLink {
                    title: n.title.clone(),
                    href: n.href.clone(),
                    summary: n.summary.clone(),
                })
                .collect::<Vec<_>>()
        };
        let pubs = |list: &[Publication]| {
            list.iter()
                .map(|p| self.publication_dto(source_id, p))
                .collect::<Vec<_>>()
        };
        NovelOpdsFeed {
            url: url.to_string(),
            title: feed.title.clone(),
            navigation: nav(&feed.navigation),
            publications: pubs(&feed.publications),
            groups: feed
                .groups
                .iter()
                .map(|g| NovelOpdsGroup {
                    title: g.title.clone(),
                    href: g.href.clone(),
                    navigation: nav(&g.navigation),
                    publications: pubs(&g.publications),
                })
                .collect(),
            next: feed.next.clone(),
            previous: feed.previous.clone(),
            can_search: self.search_of(source_id).is_some(),
        }
    }

    /// Saves a streamed download into the scratch folder (never more than [`MAX_BOOK`]); `key` names the file.
    pub async fn fetch_part(&self, key: &str, stream: Streaming) -> Result<PathBuf, AppError> {
        let tmp = self.tmp_dir();
        tokio::fs::create_dir_all(&tmp).await?;
        let part = tmp.join(format!(
            "{}.part",
            &yorin_novel::sha256_hex(format!("{key}{}", now_ms()).as_bytes())[..16]
        ));
        if let Err(e) = save_stream(stream, &part).await {
            let _ = tokio::fs::remove_file(&part).await;
            return Err(e);
        }
        Ok(part)
    }

    /// Imports a downloaded file with `origin`; the scratch file is removed whatever happens.
    pub async fn import_part(&self, origin: Origin, part: PathBuf) -> Result<service::Imported, AppError> {
        let (db, books, file) = (self.db.clone(), self.books_dir(), part.clone());
        let result = tauri::async_runtime::spawn_blocking(move || {
            service::import_with(&db, &books, &file, now_ms(), Some(&origin))
        })
        .await
        .map_err(|e| AppError::Io(e.to_string()));
        let _ = tokio::fs::remove_file(&part).await;
        result?.map_err(AppError::from)
    }
}

/// A book's library url: its entry id, else its first download's address.
pub fn library_url(p: &Publication) -> String {
    p.id.clone()
        .or_else(|| p.acquisitions.first().map(|a| a.href.clone()))
        .unwrap_or_default()
}

// ── Requests ──────────────────────────────────────────────────────────────────────────────────

fn request(url: &str, auth: Option<String>, accept: &str) -> Request {
    let mut r = Request::get(url)
        .header("Accept", accept)
        .header("User-Agent", USER_AGENT);
    if let Some(a) = auth {
        r = r.header("Authorization", &a);
    }
    r.timeout = Some(Duration::from_secs(30));
    r
}

/// Turns an answer's status into the error a person can act on. `host` is only the host name.
pub fn check_status(status: u16, host: &str) -> Result<(), AppError> {
    match status {
        200..=299 => Ok(()),
        401 | 403 => Err(AppError::Source(format!(
            "{AUTH_PREFIX}: {host} asked for a username and password, or did not accept the ones saved."
        ))),
        404 => Err(AppError::NotFound(format!("{host} has no catalog at this address."))),
        s => Err(AppError::Source(format!("{host} answered with HTTP {s}."))),
    }
}

fn user_net() -> Result<Arc<user::UserNet>, AppError> {
    user::shared().ok_or_else(|| AppError::Network("The network client didn't start".into()))
}

async fn user_send(url: &str, auth: Option<String>, accept: &str) -> Result<yorin_net::Response, AppError> {
    let response = user_net()?.send(request(url, auth, accept)).await?;
    check_status(response.status, &host_of(&response.url))?;
    Ok(response)
}

fn read_feed(response: &yorin_net::Response) -> Result<Feed, AppError> {
    opds::parse_feed(&response.body, &response.url).map_err(|e| AppError::Source(e.to_string()))
}

/// Writes a streamed body to `path`, refusing anything over [`MAX_BOOK`].
pub async fn save_stream(mut stream: Streaming, path: &Path) -> Result<(), AppError> {
    check_status(stream.status, &host_of(&stream.url))?;
    if stream
        .header("content-length")
        .and_then(|l| l.parse::<u64>().ok())
        .is_some_and(|n| n > MAX_BOOK)
    {
        return Err(AppError::Source("That file is larger than 1 GB.".into()));
    }
    let mut file = tokio::fs::File::create(path).await?;
    let mut written = 0u64;
    while let Some(chunk) = stream.chunk().await? {
        written += chunk.len() as u64;
        if written > MAX_BOOK {
            return Err(AppError::Source("That file is larger than 1 GB.".into()));
        }
        file.write_all(&chunk).await?;
    }
    file.flush().await?;
    Ok(())
}

/// A cover or other image from a server: signed for the server's origin, through the public client elsewhere.
pub async fn server_image(state: &NovelsState, server: &ServerRecord, url: &str) -> Result<Vec<u8>, AppError> {
    let body = if same_origin(&server.url, url) {
        let auth = state.opds_auth(server, url);
        let response = user_net()?.send(request(url, auth, "image/*")).await?;
        check_status(response.status, &host_of(url))?;
        response.body.to_vec()
    } else {
        let response = state
            .net
            .send(Request {
                ensure_success: true,
                ..request(url, None, "image/*")
            })
            .await?;
        response.body.to_vec()
    };
    if !crate::manga::protocol::looks_like_image(&body) {
        return Err(AppError::NotFound(format!("not an image: {}", host_of(url))));
    }
    Ok(body)
}

// ── Commands ──────────────────────────────────────────────────────────────────────────────────

#[tauri::command]
#[specta::specta]
pub async fn novel_opds_servers(state: St<'_>) -> Result<Vec<NovelOpdsServer>, AppError> {
    Ok(state.opds_records().iter().map(|r| state.server_dto(r)).collect())
}

/// Adds a server, or (with `source_id`) edits it. The source id follows the address and the user, so changing
/// either makes it a new server: its saved password moves along unless a new one is given. `password` `None` keeps
/// the saved one, `Some("")` clears it. The server is asked once; a catalog that does not answer is saved all the
/// same, with a `warning`.
#[tauri::command]
#[specta::specta]
pub async fn novel_opds_server_save<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    source_id: Option<String>,
    name: String,
    url: String,
    user: String,
    password: Option<String>,
) -> Result<NovelOpdsSaved, AppError> {
    let url = clean_url(&url)?;
    let user = user.trim().to_string();
    let host = host_of(&url);
    let name = match name.trim() {
        "" => host.clone(),
        n => n.to_string(),
    };
    let old = source_id.as_deref().map(sid).transpose()?;
    let record = ServerRecord { name, url, user };
    let id = record.source_id();
    let mut list = state.opds_records();
    if list.iter().any(|r| r.source_id() == id && Some(id) != old) {
        return Err(AppError::Settings("That server is already added.".into()));
    }
    // The password: a new one, the old one moved to the new account, or none.
    let kept = old.and_then(|o| state.secrets.get(&account(o)));
    match (&password, kept) {
        (Some(p), _) if !p.is_empty() => state.secrets.set(&account(id), Some(p)),
        (Some(_), _) => state.secrets.set(&account(id), None),
        (None, Some(k)) => state.secrets.set(&account(id), Some(&k)),
        (None, None) => {}
    }
    if let Some(o) = old.filter(|o| *o != id) {
        state.secrets.set(&account(o), None);
        state.forget_feeds(o);
        list.retain(|r| r.source_id() != o);
    }
    state.forget_feeds(id);
    match list.iter_mut().find(|r| r.source_id() == id) {
        Some(existing) => *existing = record.clone(),
        None => list.push(record.clone()),
    }
    state.save_opds_records(&list)?;
    let warning = match state.server_feed(id, &record.url).await {
        Ok(_) => None,
        Err(e) => Some(e.to_string()),
    };
    changed(&app);
    Ok(NovelOpdsSaved {
        server: state.server_dto(&record),
        warning,
    })
}

/// Removes a server and its password. Books already added stay in the library (they are files on this computer).
#[tauri::command]
#[specta::specta]
pub async fn novel_opds_server_remove<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    source_id: String,
) -> Result<(), AppError> {
    let id = sid(&source_id)?;
    let mut list = state.opds_records();
    list.retain(|r| r.source_id() != id);
    state.save_opds_records(&list)?;
    state.secrets.set(&account(id), None);
    state.forget_feeds(id);
    changed(&app);
    Ok(())
}

/// A page of a server's catalog; `url` `None` is the start page.
#[tauri::command]
#[specta::specta]
pub async fn novel_opds_feed(state: St<'_>, source_id: String, url: Option<String>) -> Result<NovelOpdsFeed, AppError> {
    let id = sid(&source_id)?;
    let server = state
        .opds_server(id)
        .ok_or_else(|| AppError::NotFound("This server was removed.".into()))?;
    let url = url.unwrap_or_else(|| server.url.clone());
    let feed = state.server_feed(id, &url).await?;
    Ok(state.feed_dto(id, &url, &feed))
}

/// Searches a server's catalog (its OpenSearch template, first page).
#[tauri::command]
#[specta::specta]
pub async fn novel_opds_search(state: St<'_>, source_id: String, query: String) -> Result<NovelOpdsFeed, AppError> {
    let id = sid(&source_id)?;
    let server = state
        .opds_server(id)
        .ok_or_else(|| AppError::NotFound("This server was removed.".into()))?;
    let template = state.search_template(&server).await?;
    let url = opds::expand_template(&template, query.trim(), 1);
    let feed = state.server_feed(id, &url).await?;
    Ok(state.feed_dto(id, &url, &feed))
}

/// Downloads the book `entry_id` of the catalog page `feed_url` (an EPUB, else a PDF) and adds it to the library
/// as a book with this server's source id and the entry's id as its url. A book already added comes back as it is.
#[tauri::command]
#[specta::specta]
pub async fn novel_opds_add<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    source_id: String,
    feed_url: String,
    entry_id: String,
) -> Result<Novel, AppError> {
    let id = sid(&source_id)?;
    let server = state
        .opds_server(id)
        .ok_or_else(|| AppError::NotFound("This server was removed.".into()))?;
    // Bound first: an `if let` keeps its temporaries (the connection guard) for the whole block.
    let existing = db::novel_by_url(&state.conn(), id, &entry_id)?;
    if let Some(row) = existing {
        if row.favorite && !NovelsState::file_missing(&row) {
            return get_novel(&state, row.id);
        }
    }
    let feed = state.server_feed(id, &feed_url).await?;
    let publication = feed
        .publications
        .iter()
        .chain(feed.groups.iter().flat_map(|g| g.publications.iter()))
        .find(|p| library_url(p) == entry_id)
        .ok_or_else(|| AppError::NotFound("That book is no longer on the page. Reload it.".into()))?;
    let (acquisition, _) = opds::pick_acquisition(&publication.acquisitions)
        .ok_or_else(|| AppError::Source("This book has no EPUB or PDF to download.".into()))?;
    let entry_id_for_key = entry_id.clone();
    let origin = Origin {
        source_id: id,
        url: entry_id,
        title: Some(publication.title.clone()),
        author: (!publication.authors.is_empty()).then(|| publication.authors.join(", ")),
        description: publication.summary.clone(),
        cover_url: publication.cover.clone().or_else(|| publication.thumbnail.clone()),
        own_entry: false,
    };
    let href = acquisition.href.clone();
    let auth = state.opds_auth(&server, &href);
    let stream = if same_origin(&server.url, &href) {
        user_net()?.open(request(&href, auth, "*/*")).await?
    } else {
        state
            .net
            .open(Request {
                ensure_success: true,
                ..request(&href, None, "*/*")
            })
            .await?
    };
    let part = state.fetch_part(&entry_id_for_key, stream).await?;
    let imported = state.import_part(origin, part).await?;
    changed(&app);
    get_novel(&state, imported.novel.id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn addresses_are_cleaned_and_checked() {
        assert_eq!(
            clean_url(" https://books.example/opds/ ").unwrap(),
            "https://books.example/opds"
        );
        assert_eq!(
            clean_url("http://192.168.1.5:8083/opds").unwrap(),
            "http://192.168.1.5:8083/opds"
        );
        assert!(clean_url("books.example").is_err());
        assert!(clean_url("ftp://books.example/opds").is_err());
        assert!(clean_url("").is_err());
    }

    #[test]
    fn the_source_id_follows_the_address_and_the_user() {
        let a = ServerRecord {
            name: "A".into(),
            url: "https://books.example/opds".into(),
            user: "reader".into(),
        };
        let b = ServerRecord {
            name: "Other name".into(),
            ..a.clone()
        };
        assert_eq!(a.source_id(), b.source_id());
        assert_ne!(
            a.source_id(),
            ServerRecord {
                user: String::new(),
                ..a.clone()
            }
            .source_id()
        );
        assert_eq!(a.source_id(), opds_source_id("https://books.example/opds/", "reader"));
    }

    #[test]
    fn the_origin_decides_who_gets_the_password() {
        assert!(same_origin(
            "https://books.example/opds",
            "https://books.example/books/1.epub"
        ));
        assert!(!same_origin(
            "https://books.example/opds",
            "https://files.books.example/1.epub"
        ));
        assert!(!same_origin(
            "https://books.example/opds",
            "http://books.example/1.epub"
        ));
        assert!(!same_origin(
            "https://books.example:8443/opds",
            "https://books.example/1.epub"
        ));
    }

    #[test]
    fn statuses_say_what_to_do() {
        assert!(check_status(200, "h").is_ok());
        let auth = check_status(401, "books.example").unwrap_err().to_string();
        assert!(auth.starts_with(AUTH_PREFIX), "{auth}");
        assert!(check_status(403, "h").unwrap_err().to_string().starts_with(AUTH_PREFIX));
        assert!(matches!(check_status(404, "h"), Err(AppError::NotFound(_))));
        assert!(check_status(500, "h").unwrap_err().to_string().contains("500"));
    }

    #[test]
    fn a_book_without_an_id_is_named_by_its_download() {
        let p = Publication {
            id: None,
            title: "T".into(),
            authors: vec![],
            summary: None,
            language: None,
            cover: None,
            thumbnail: None,
            acquisitions: vec![opds::Acquisition {
                href: "https://books.example/files/303.pdf".into(),
                media_type: "application/pdf".into(),
            }],
        };
        assert_eq!(library_url(&p), "https://books.example/files/303.pdf");
    }
}
