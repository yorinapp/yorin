//! The step 3 formats on this computer (docs/sources-everywhere.md): Paperback, Mana, Suwatte and Seanime manga
//! providers run in the manga JS host through the bundled shims, Seanime streaming providers and torrent providers in
//! the media host, IReader JS sources in the novel host. This file holds what is shared: the hidden web view the shims'
//! `__host.webview` uses, the keychain behind their secure keys, the Add dialog's preview and install commands and the
//! settings form of a shim source (shown by the Aidoku settings sheet).

use std::{
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, OnceLock,
    },
    time::Duration,
};

use serde::Serialize;
use serde_json::{json, Value};
use specta::Type;
use tauri::{AppHandle, Manager, State, WebviewUrl, WebviewWindowBuilder, Wry};
use yorin_db::manga::{self as db};
use yorin_js::{
    repo::{self, ShimRepoEntry},
    shims::{ShimBundle, ShimFormat},
    BoxFuture, Prefs, WebViewRunner,
};
use yorin_net::Request;

use super::{sha256_hex, MangaState};
use crate::commands::AppError;
use crate::media::{Keychain, MediaState, Secrets};
use crate::novels::NovelsState;

type St<'a> = State<'a, Arc<MangaState>>;

/// The app, set once at launch: the web view runner opens its windows through it.
pub static APP: OnceLock<AppHandle<Wry>> = OnceLock::new();

// MARK: keychain

/// `shim.pbsecure.*` and the other secure keys of the shims, in the OS keychain (one entry per source and key).
pub struct KeychainPrefs;

fn account(source_id: i64, key: &str) -> String {
    format!("shim.secure/{source_id}/{key}")
}

impl Prefs for KeychainPrefs {
    fn get(&self, source_id: i64, key: &str) -> Option<String> {
        Keychain.get(&account(source_id, key))
    }

    fn set(&self, source_id: i64, key: &str, json: Option<&str>) {
        Keychain.set(&account(source_id, key), json);
    }
}

// MARK: web view

static NEXT_WINDOW: AtomicU64 = AtomicU64::new(1);

/// `__host.webview` for the shims: a window of its own (hidden unless the request is `visible`) that loads `url`, or
/// `html` at `url`'s address, with the request's `script` injected first; ends when the poll script answers, the page
/// calls `__tachiyomi.done()`, the time is up or a visible window is closed. Answers travel as the page's title
/// (`document.title`), the one channel a web view lets the host read without a custom protocol.
pub struct TauriWebView;

const PREFIX: &str = "__yorin:";

fn literal(text: &str) -> String {
    serde_json::to_string(text).unwrap_or_else(|_| "\"\"".into())
}

impl WebViewRunner for TauriWebView {
    fn run(&self, payload_json: String) -> BoxFuture<Result<String, String>> {
        Box::pin(async move {
            let app = APP.get().ok_or("The app is not ready for web views yet.")?.clone();
            let payload: Value = serde_json::from_str(&payload_json).map_err(|e| e.to_string())?;
            let url = payload["url"].as_str().unwrap_or_default().to_string();
            let parsed = url::Url::parse(&url).map_err(|_| format!("{url} is not a link"))?;
            let visible = payload["visible"].as_bool().unwrap_or(false);
            let html = payload["html"].as_str().map(str::to_string);
            let poll = payload["pollScript"].as_str().map(str::to_string);
            let timeout = Duration::from_millis(payload["timeoutMs"].as_u64().unwrap_or(30_000));
            let mut init = String::from(
                "window.__yp = []; window.__tachiyomi = { post: function (t) { window.__yp.push(String(t)); }, \
                 done: function () { try { document.title = '__yorin:done:' + Date.now(); } catch (e) {} } };\n",
            );
            if let Some(script) = payload["script"].as_str() {
                init.push_str(script);
            }
            let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<String>();
            let loaded = Arc::new(AtomicBool::new(false));
            let label = format!("shim-web-{}", NEXT_WINDOW.fetch_add(1, Ordering::Relaxed));
            let loaded_w = loaded.clone();
            let tx_title = tx.clone();
            let mut builder = WebviewWindowBuilder::new(&app, &label, WebviewUrl::External(parsed.clone()))
                .title(format!(
                    "{} · close this window when you are done",
                    parsed.host_str().unwrap_or("page")
                ))
                .visible(visible)
                .inner_size(980.0, 760.0)
                .initialization_script(init)
                .on_page_load(move |_, p| {
                    if matches!(p.event(), tauri::webview::PageLoadEvent::Finished) {
                        loaded_w.store(true, Ordering::SeqCst);
                    }
                })
                .on_document_title_changed(move |_, title| {
                    if title.starts_with(PREFIX) {
                        let _ = tx_title.send(title);
                    }
                });
            if let Some(agent) = payload["userAgent"].as_str() {
                builder = builder.user_agent(agent);
            }
            // On Windows `focused(false)` shows a window built invisible, so focus is only ever asked for.
            if visible {
                builder = builder.focused(true);
            }
            let window = builder.build().map_err(|e| e.to_string())?;
            if !visible {
                let _ = window.hide();
            }
            let tx_close = tx.clone();
            window.on_window_event(move |event| {
                if matches!(event, tauri::WindowEvent::CloseRequested { .. }) {
                    let _ = tx_close.send(format!("{PREFIX}done:closed"));
                }
            });
            let started = tokio::time::Instant::now();
            let mut result: Option<String> = None;
            let mut timed_out = false;
            let mut wrote = html.is_none();
            loop {
                if started.elapsed() >= timeout {
                    timed_out = true;
                    break;
                }
                tokio::select! {
                    message = rx.recv() => {
                        let Some(message) = message else { break };
                        let rest = &message[PREFIX.len()..];
                        if let Some(value) = rest.strip_prefix("poll:") {
                            result = Some(urlencoding_decode(value));
                            break;
                        }
                        if rest.starts_with("done:") {
                            break;
                        }
                    }
                    () = tokio::time::sleep(Duration::from_millis(500)) => {
                        if !loaded.load(Ordering::SeqCst) {
                            continue;
                        }
                        if !wrote {
                            // The source's own page: its HTML at the address it names.
                            wrote = true;
                            let script = format!("document.open(); document.write({}); document.close();", literal(html.as_deref().unwrap_or_default()));
                            let _ = window.eval(&script);
                            continue;
                        }
                        if let Some(poll) = &poll {
                            let script = format!(
                                "try {{ var __r = eval({}); if (typeof __r === 'string' && __r) {{ document.title = '{PREFIX}poll:' + encodeURIComponent(__r); }} }} catch (e) {{}}",
                                literal(poll)
                            );
                            let _ = window.eval(&script);
                        }
                    }
                }
            }
            // The page as it ended, then its cookies go to the shared jar (the site's clearance, a login).
            let _ = window.eval(
                "document.title = '__yorin:final:' + encodeURIComponent(JSON.stringify({ posts: window.__yp || [], html: document.documentElement.outerHTML, url: location.href }));",
            );
            let mut posts: Vec<String> = vec![];
            let mut html_out = String::new();
            let mut url_out = url.clone();
            if let Ok(Some(message)) = tokio::time::timeout(Duration::from_secs(3), async {
                while let Some(m) = rx.recv().await {
                    if m[PREFIX.len()..].starts_with("final:") {
                        return Some(m);
                    }
                }
                None
            })
            .await
            {
                if let Ok(v) = serde_json::from_str::<Value>(&urlencoding_decode(&message[PREFIX.len() + 6..])) {
                    posts = v["posts"]
                        .as_array()
                        .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
                        .unwrap_or_default();
                    html_out = v["html"].as_str().unwrap_or_default().to_string();
                    url_out = v["url"].as_str().unwrap_or(&url).to_string();
                }
            }
            if loaded.load(Ordering::SeqCst) {
                if let (Some(manga), Ok(site)) = (
                    app.try_state::<Arc<MangaState>>(),
                    url::Url::parse(&format!(
                        "{}://{}/",
                        parsed.scheme(),
                        parsed.host_str().unwrap_or_default()
                    )),
                ) {
                    if let Ok(cookies) = window.cookies_for_url(site.clone()) {
                        let web: Vec<yorin_net::WebCookie> = cookies
                            .iter()
                            .map(|c| yorin_net::WebCookie {
                                name: c.name().to_string(),
                                value: c.value().to_string(),
                                domain: c.domain().map(String::from),
                                path: c.path().map(String::from),
                                secure: c.secure().unwrap_or(false),
                                http_only: c.http_only().unwrap_or(false),
                                expires: c.expires_datetime().map(|d| d.unix_timestamp()),
                            })
                            .collect();
                        if !web.is_empty() {
                            manga.net.import_cookies(&site, &web, None);
                            let _ = manga.net.jar.save();
                        }
                    }
                }
            }
            let _ = window.destroy();
            Ok(
                json!({ "payloads": posts, "result": result, "html": html_out, "url": url_out, "timedOut": timed_out })
                    .to_string(),
            )
        })
    }
}

/// `decodeURIComponent` for the title channel.
fn urlencoding_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(v) = u8::from_str_radix(&text[i + 1..i + 3], 16) {
                out.push(v);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

// MARK: install

fn nsfw_flag(e: &ShimRepoEntry) -> bool {
    e.nsfw
}

/// A dotted version as one number (`1.2.3` is 1_002_003), to compare what is installed with what a repository offers.
pub fn version_code(version: &str) -> i64 {
    let mut parts: Vec<i64> = version
        .split(|c: char| !c.is_ascii_digit())
        .filter(|p| !p.is_empty())
        .take(3)
        .map(|p| p.parse().unwrap_or(0))
        .collect();
    parts.resize(3, 0);
    parts.iter().fold(0, |n, p| n * 1000 + p)
}

/// Whether `pkg` is a shim source's package name.
pub fn is_package(pkg: &str) -> bool {
    ShimFormat::ALL.iter().any(|f| pkg.starts_with(&format!("{}.", f.id())))
}

/// The address a stored repository is fetched from (a Paperback folder holds `versioning.json`).
fn fetch_url(format: ShimFormat, url: &str) -> String {
    if format == ShimFormat::Paperback && !url.to_lowercase().ends_with("versioning.json") {
        format!("{}/versioning.json", url.trim_end_matches('/'))
    } else {
        url.to_string()
    }
}

/// The repository as the extension list's index: the sources Yorin can run as packages (`format.id`) with the version
/// the repository offers. Seanime streams and torrent providers install in the media hosts, so they are left out.
pub async fn fetch_index(
    state: &MangaState,
    format: ShimFormat,
    url: &str,
) -> Result<Vec<super::IndexEntry>, AppError> {
    let body = fetch(state, &fetch_url(format, url)).await?;
    let repository = repo::parse(format, &body, &fetch_url(format, url)).map_err(AppError::Source)?;
    let entries: Vec<ShimRepoEntry> = repository
        .entries
        .into_iter()
        .filter(|e| e.supported && matches!(e.seanime_kind.as_deref(), None | Some("manga")))
        .collect();
    let index: Vec<super::IndexEntry> = entries
        .iter()
        .map(|e| super::IndexEntry {
            name: e.name.clone(),
            pkg: e.pkg(),
            version_code: version_code(&e.version),
            version_name: e.version.clone(),
            lang: e.lang.clone(),
            nsfw: json!(e.nsfw),
            api: Some(yorin_js::HOST_API_LEVEL as i64),
            file: e.code_url.clone().unwrap_or_default(),
            sha256: String::new(),
            icon: e.icon_url.clone(),
            sources: vec![],
        })
        .collect();
    state
        .shim_entries
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .insert(url.to_string(), entries);
    state
        .indexes
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .insert(url.to_string(), index.clone());
    Ok(index)
}

/// Installs (or updates in place) one source of a shim repository. Settings and Keychain values stay: they are keyed by
/// the source id, which an update does not change.
pub async fn install(state: &MangaState, pkg: &str, repo_url: &str) -> Result<(), AppError> {
    let entry = state
        .shim_entries
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .get(repo_url)
        .and_then(|list| list.iter().find(|e| e.pkg() == pkg).cloned())
        .ok_or_else(|| AppError::NotFound(format!("{pkg} is not in {repo_url}")))?;
    let (entry, _, _) = complete(state, &entry).await?;
    let code = match (&entry.inline_code, &entry.code_url) {
        (Some(code), _) => code.clone(),
        (None, Some(url)) => fetch(state, url).await?,
        (None, None) => return Err(AppError::Source(format!("{} has no code to download", entry.name))),
    };
    let format = ShimFormat::parse(&entry.format).ok_or_else(|| AppError::NotFound(entry.format.clone()))?;
    state.install_shim(format, &entry, &code)
}

impl MangaState {
    /// Installs one shim manga source: the bundle (entry and code) is stored as the extension script.
    pub fn install_shim(&self, format: ShimFormat, entry: &ShimRepoEntry, code: &str) -> Result<(), AppError> {
        let bundle = ShimBundle::new(format, entry.entry_json.clone(), code);
        let script = bundle.script();
        let pkg = entry.pkg();
        let digest = sha256_hex(script.as_bytes());
        let version_code = version_code(&entry.version);
        let info = db::InstalledExtension {
            pkg: pkg.clone(),
            name: entry.name.clone(),
            lang: entry.lang.clone(),
            nsfw: nsfw_flag(entry),
            version_code,
            version_name: entry.version.clone(),
            api: yorin_js::HOST_API_LEVEL as i64,
            repo_url: entry.repository.clone(),
            sha256: digest,
            icon_url: entry.icon_url.clone(),
            sources_json: "[]".into(),
        };
        // An update that does not load leaves the installed version as it was.
        let previous = std::fs::read(self.script_path(&pkg)).ok();
        std::fs::write(self.script_path(&pkg), script.as_bytes()).map_err(|e| AppError::Io(e.to_string()))?;
        if let Err(e) = self.load_extension(info.clone()) {
            match previous {
                Some(old) => {
                    let _ = std::fs::write(self.script_path(&pkg), old);
                }
                None => {
                    let _ = std::fs::remove_file(self.script_path(&pkg));
                }
            }
            return Err(AppError::Source(e));
        }
        db::save_extension(&self.conn(), &info)?;
        Ok(())
    }
}

// MARK: Add dialog

/// One source of a repository (or a Seanime manifest) offered by the Add dialog.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ShimEntryView {
    pub source_id: String,
    pub name: String,
    pub version: String,
    pub lang: String,
    pub nsfw: bool,
    pub icon_url: Option<String>,
    pub supported: bool,
    /// Why it cannot run, in words.
    pub reason: Option<String>,
    /// `manga`, `anime`, `torrent`, `novel`, or for Seanime what the manifest is (`plugin` ...).
    pub kind: String,
    pub installed: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ShimPreview {
    pub format: String,
    pub url: String,
    pub name: String,
    pub entries: Vec<ShimEntryView>,
}

async fn fetch(state: &MangaState, url: &str) -> Result<String, AppError> {
    let resp = state
        .net
        .send(Request {
            ensure_success: true,
            timeout: Some(Duration::from_secs(30)),
            ..Request::get(url)
        })
        .await?;
    Ok(String::from_utf8_lossy(&resp.body).into_owned())
}

/// A Seanime source with its manifest read: the entry with its code, the manifest's text and its address. A
/// marketplace row names only the manifest, which holds where the code is.
async fn complete(state: &MangaState, e: &ShimRepoEntry) -> Result<(ShimRepoEntry, String, String), AppError> {
    if let Some(address) = repo::seanime_manifest_address(e) {
        let body = fetch(state, &address).await?;
        let full = repo::seanime_from_manifest(e, &body, &address).map_err(AppError::Source)?;
        return Ok((full, body, address));
    }
    let stored: Value = serde_json::from_str(&e.entry_json).unwrap_or(Value::Null);
    let address = stored["manifestUrl"].as_str().unwrap_or_default().to_string();
    Ok((e.clone(), stored["manifest"].to_string(), address))
}

fn kind_of(e: &ShimRepoEntry) -> String {
    match (e.format.as_str(), e.seanime_kind.as_deref()) {
        ("seanime", Some("stream")) => "anime".into(),
        ("seanime", Some("torrent")) => "torrent".into(),
        ("seanime", Some(other)) => other.into(),
        ("ireader", _) => "novel".into(),
        _ => "manga".into(),
    }
}

fn view(e: &ShimRepoEntry, installed: bool) -> ShimEntryView {
    ShimEntryView {
        source_id: e.source_id.clone(),
        name: e.name.clone(),
        version: e.version.clone(),
        lang: e.lang.clone(),
        nsfw: e.nsfw,
        icon_url: e.icon_url.clone(),
        supported: e.supported,
        reason: e.reason.clone(),
        kind: kind_of(e),
        installed,
    }
}

async fn read(state: &MangaState, format: &str, url: &str) -> Result<(String, Vec<ShimRepoEntry>), AppError> {
    let body = fetch(state, url).await?;
    if format == "ireader" {
        let (index, _) =
            yorin_novel::ireader::parse_index(body.as_bytes(), url).map_err(|e| AppError::Source(e.to_string()))?;
        let entries = index
            .entries
            .into_iter()
            .map(|p| ShimRepoEntry {
                format: "ireader".into(),
                source_id: p.id.clone(),
                name: p.name.clone(),
                version: p.version.clone(),
                lang: p.lang.clone(),
                nsfw: false,
                icon_url: p.icon_url.clone(),
                website: None,
                code_url: Some(p.url.clone()),
                inline_code: None,
                entry_json: serde_json::to_string(&p).unwrap_or_default(),
                supported: true,
                reason: None,
                repository: url.to_string(),
                seanime_kind: None,
            })
            .collect();
        return Ok((index.name, entries));
    }
    let shim = ShimFormat::parse(format).ok_or_else(|| AppError::NotFound(format!("{format} is not a shim format")))?;
    let repository = repo::parse(shim, &body, url).map_err(AppError::Source)?;
    Ok((repository.name, repository.entries))
}

fn is_installed(state: &MangaState, media: &MediaState, e: &ShimRepoEntry, novels: &NovelsState) -> bool {
    match e.seanime_kind.as_deref() {
        Some("stream") => media
            .sources
            .installed()
            .iter()
            .any(|i| i.entry.script_id == format!("seanime.{}", e.source_id)),
        Some("torrent") => media
            .hayase
            .installed()
            .iter()
            .any(|i| i.entry.id == e.source_id && i.entry.origin == "seanime"),
        _ if e.format == "ireader" => novels.manager.installed().iter().any(|i| i.entry.id == e.source_id),
        // A Mana book source is installed in Novels as `mana.<id>`.
        _ if e.format == "mana" && novels.manager.installed().iter().any(|i| i.entry.id == e.pkg()) => true,
        _ => state
            .extensions
            .read()
            .unwrap_or_else(|x| x.into_inner())
            .contains_key(&e.pkg()),
    }
}

/// What a Paperback, Mana, Suwatte, Seanime or IReader address offers, before adding it.
#[tauri::command]
#[specta::specta]
pub async fn shim_preview(
    state: St<'_>,
    media: State<'_, Arc<MediaState>>,
    novels: State<'_, Arc<NovelsState>>,
    format: String,
    url: String,
) -> Result<ShimPreview, AppError> {
    let url = url.trim().to_string();
    let (name, entries) = read(&state, &format, &url).await?;
    Ok(ShimPreview {
        entries: entries
            .iter()
            .map(|e| view(e, is_installed(&state, &media, e, &novels)))
            .collect(),
        format,
        url,
        name,
    })
}

/// Installs the sources of an address (`source_ids` empty: every one Yorin can run). A refused source is listed with its
/// reason in the preview and never installed.
#[tauri::command]
#[specta::specta]
pub async fn shim_add(
    state: St<'_>,
    media: State<'_, Arc<MediaState>>,
    novels: State<'_, Arc<NovelsState>>,
    format: String,
    url: String,
    source_ids: Vec<String>,
) -> Result<ShimPreview, AppError> {
    let url = url.trim().to_string();
    let (name, entries) = read(&state, &format, &url).await?;
    // A marketplace stays as a repository, so its other sources can be got later.
    if format == "seanime" {
        keep_marketplace(&state, &url)?;
    }
    let mut failed = vec![];
    if format == "ireader" {
        novels
            .manager
            .add_repository(&url)
            .await
            .map_err(|e| AppError::Source(e.to_string()))?;
    }
    for e in entries.iter().filter(|e| e.supported && picked(e, &source_ids)) {
        let result: Result<(), AppError> = async {
            match (e.format.as_str(), e.seanime_kind.as_deref()) {
                ("ireader", _) => {
                    let plugin: yorin_novel::repo::PluginEntry =
                        serde_json::from_str(&e.entry_json).map_err(|x| AppError::Source(x.to_string()))?;
                    novels
                        .manager
                        .install(&plugin)
                        .await
                        .map(|_| ())
                        .map_err(|x| AppError::Source(x.to_string()))
                }
                ("seanime", Some("stream")) => {
                    let (_, body, address) = complete(&state, e).await?;
                    media
                        .sources
                        .install_seanime_stream(&body, &address, None)
                        .await
                        .map(|_| ())
                        .map_err(|x| AppError::Source(x.to_string()))
                }
                ("seanime", Some("torrent")) => {
                    let (_, body, address) = complete(&state, e).await?;
                    media
                        .hayase
                        .install_seanime_torrent(&body, &address, None)
                        .await
                        .map(|_| ())
                        .map_err(|x| AppError::Source(x.to_string()))
                }
                (_, _) => {
                    let (e, _, _) = complete(&state, e).await?;
                    let code = match (&e.inline_code, &e.code_url) {
                        (Some(code), _) => code.clone(),
                        (None, Some(code_url)) => fetch(&state, code_url).await?,
                        (None, None) => return Err(AppError::Source(format!("{} has no code to download", e.name))),
                    };
                    if e.format == "mana" && yorin_novel::mana::is_document_source(&code) {
                        // A Mana book source (chapters sent as documents) reads in Novels.
                        let plugin = yorin_novel::mana::plugin_entry(
                            &e.entry_json,
                            e.code_url.as_deref().unwrap_or_default(),
                            e.icon_url.clone(),
                        );
                        let bundle = yorin_novel::mana::ManaBundle {
                            entry_json: e.entry_json.clone(),
                            code,
                        };
                        return novels
                            .manager
                            .install_script(bundle.script().as_bytes(), &plugin)
                            .map(|_| ())
                            .map_err(|x| AppError::Source(x.to_string()));
                    }
                    let shim = ShimFormat::parse(&e.format).ok_or_else(|| AppError::NotFound(e.format.clone()))?;
                    state.install_shim(shim, &e, &code)
                }
            }
        }
        .await;
        if let Err(x) = result {
            failed.push(format!("{}: {x}", e.name));
        }
    }
    if !failed.is_empty() {
        return Err(AppError::Source(failed.join("\n")));
    }
    Ok(ShimPreview {
        entries: entries
            .iter()
            .map(|e| view(e, is_installed(&state, &media, e, &novels)))
            .collect(),
        format,
        url,
        name,
    })
}

/// Whether `ids` (empty: all) names the entry, as its id or `kind:id` (a marketplace may use one id for a manga and
/// an anime provider).
fn picked(e: &ShimRepoEntry, ids: &[String]) -> bool {
    let full = format!("{}:{}", kind_of(e), e.source_id);
    ids.is_empty() || ids.iter().any(|id| *id == e.source_id || *id == full)
}

/// Saves a Seanime address with the manga repos: they list its manga providers, [`seanime_repos`] the anime ones.
fn keep_marketplace(state: &MangaState, url: &str) -> Result<(), AppError> {
    db::add_repo(
        &state.conn(),
        url,
        &super::commands::repo_name(url),
        Some(ShimFormat::Seanime.id()),
    )?;
    state.forget_index(url);
    Ok(())
}

/// Adds a Seanime marketplace without installing anything.
#[tauri::command]
#[specta::specta]
pub async fn seanime_repo_add(state: St<'_>, url: String) -> Result<(), AppError> {
    let url = url.trim().to_string();
    read(&state, "seanime", &url).await?;
    keep_marketplace(&state, &url)
}

/// What the added Seanime marketplaces offer. One that can't be read is left out.
#[tauri::command]
#[specta::specta]
pub async fn seanime_repos(
    state: St<'_>,
    media: State<'_, Arc<MediaState>>,
    novels: State<'_, Arc<NovelsState>>,
) -> Result<Vec<ShimPreview>, AppError> {
    let repos = db::repos(&state.conn())?;
    let urls: Vec<String> = repos
        .into_iter()
        .map(|r| r.url)
        .filter(|u| db::repo_kind(&state.conn(), u).as_deref() == Some(ShimFormat::Seanime.id()))
        .collect();
    let state_ref: &MangaState = &state;
    let read_all = futures_util::future::join_all(urls.iter().map(|u| read(state_ref, "seanime", u))).await;
    Ok(urls
        .into_iter()
        .zip(read_all)
        .filter_map(|(url, found)| {
            let (name, entries) = found.ok()?;
            Some(ShimPreview {
                entries: entries
                    .iter()
                    .map(|e| view(e, is_installed(state_ref, &media, e, &novels)))
                    .collect(),
                format: ShimFormat::Seanime.id().into(),
                url,
                name,
            })
        })
        .collect())
}

// MARK: settings

/// A shim source's settings form in the shape the Aidoku settings sheet shows: `[{key, title, kind, value, ...}]`.
fn form_view(form: &Value) -> Vec<Value> {
    let mut out = vec![];
    for section in form["sections"].as_array().into_iter().flatten() {
        for row in section["rows"].as_array().into_iter().flatten() {
            let kind = match row["type"].as_str().unwrap_or("unsupported") {
                "select" => "select",
                "multiSelect" => "multi-select",
                "toggle" => "toggle",
                "text" => "text",
                "stepper" => "stepper",
                _ => "unsupported",
            };
            let options: Vec<Value> = row["options"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|o| json!({ "value": o["value"], "title": o["label"] }))
                .collect();
            out.push(json!({
                "key": row["key"], "title": row["title"], "kind": kind, "value": row["value"],
                "options": options, "subtitle": row["subtitle"], "placeholder": row["placeholder"],
                "secure": row["secret"], "min": row["min"], "max": row["max"], "step": row["step"],
            }));
        }
    }
    out
}

/// The settings of a shim source, or `None` when the source is not one.
pub async fn settings(state: &MangaState, id: i64) -> Result<Option<String>, AppError> {
    let Ok((ext, index)) = state.source(id) else {
        return Ok(None);
    };
    if ext.ext.sources[index].info.shim.is_none() {
        return Ok(None);
    }
    let raw = ext.ext.invoke(index, "getSettingsForm", &json!([])).await?;
    let form: Value = serde_json::from_str(&raw).unwrap_or(Value::Null);
    Ok(Some(Value::Array(form_view(&form)).to_string()))
}

/// Stores one setting of a shim source; `false` when the source is not one.
pub async fn set_setting(state: &MangaState, id: i64, key: &str, value: &Value) -> Result<bool, AppError> {
    let Ok((ext, index)) = state.source(id) else {
        return Ok(false);
    };
    if ext.ext.sources[index].info.shim.is_none() {
        return Ok(false);
    }
    ext.ext.invoke(index, "setSetting", &json!([key, value])).await?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_marketplace_id_shared_by_two_kinds_installs_the_one_named() {
        let list = r#"[{"id":"demo","type":"manga-provider","manifestURI":"https://example.test/a.json"},
                       {"id":"demo","type":"onlinestream-provider","manifestURI":"https://example.test/b.json"}]"#;
        let repo = repo::parse(ShimFormat::Seanime, list, "https://example.test/list.json").unwrap();
        let ids = |wanted: &str| -> Vec<String> {
            let wanted = [wanted.to_string()];
            repo.entries
                .iter()
                .filter(|e| picked(e, &wanted))
                .map(kind_of)
                .collect()
        };
        assert_eq!(ids("anime:demo"), ["anime"]);
        assert_eq!(ids("manga:demo"), ["manga"]);
        assert_eq!(ids("demo"), ["manga", "anime"]);
    }
}
