//! Plugin book files (`docs/NOVELS_PLAN.md`, "Book files"): list what a plugin offers for a novel, download one file
//! natively (guarded client, every redirect hop checked, at most 5, 500 MiB), detect its format from the content and
//! import it as its own book entry (EPUB and PDF read in Yorin, any other format opens in another app). The webview only names the file by its url; headers and cookies never reach it.

use std::{collections::HashMap, path::PathBuf, sync::Arc, time::Duration};

use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Emitter, Runtime, State};
use tokio::{io::AsyncWriteExt, sync::oneshot};
use yorin_db::{
    manga::now_ms,
    novels::{self as db, NovelKind},
};
use yorin_net::{NetError, Request};
use yorin_novel::bookfile::{self, BookFile, Failure, NovelFallback, Refusal, Reject, MAX_BOOK_FILE};
use yorin_novel::trace;

use super::{
    commands::{changed, get_novel, plugin_of, Novel},
    NovelsState,
};
use crate::commands::AppError;

type St<'a> = State<'a, Arc<NovelsState>>;

pub const EVENT_BOOKFILE_PROGRESS: &str = "novel-bookfile-progress";

/// Downloads in flight (by novel id and file url) and the last list each novel's plugin gave.
#[derive(Default)]
pub struct BookFileState {
    downloads: std::sync::Mutex<HashMap<String, oneshot::Sender<()>>>,
    lists: std::sync::Mutex<HashMap<i64, Vec<BookFile>>>,
}

fn key(novel_id: i64, url: &str) -> String {
    format!("{novel_id}|{url}")
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBookFile {
    pub url: String,
    /// The plugin's hint, else the url's extension; none when neither says (the UI shows "File").
    pub format: Option<String>,
    /// The plugin's name for it, else the last part of the url.
    pub name: String,
    #[specta(type = Option<f64>)]
    pub size: Option<u64>,
}

/// What the sheet shows for a download in flight: the phase (preparing, checking, waiting, resolving, downloading),
/// the plugin's own short message and countdown while it resolves the file, then the bytes.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Progress {
    novel_id: u32,
    url: String,
    phase: String,
    message: Option<String>,
    remaining_seconds: Option<u32>,
    received: f64,
    total: Option<f64>,
}

fn emit_phase<R: Runtime>(app: &AppHandle<R>, novel_id: i64, url: &str, p: yorin_novel::ResolveProgress) {
    let _ = app.emit(
        EVENT_BOOKFILE_PROGRESS,
        Progress {
            novel_id: novel_id as u32,
            url: url.to_string(),
            phase: p.phase,
            message: p.message,
            remaining_seconds: p.remaining_seconds,
            received: 0.0,
            total: None,
        },
    );
}

/// The hint, else the last path segment's extension (short, letters and digits only).
fn format_of(f: &BookFile) -> Option<String> {
    f.format.clone().or_else(|| {
        let url = url::Url::parse(&f.url).ok()?;
        let seg = url.path_segments()?.next_back()?.to_ascii_lowercase();
        let (_, ext) = seg.rsplit_once('.')?;
        (!ext.is_empty() && ext.len() <= 5 && ext.chars().all(|c| c.is_ascii_alphanumeric())).then(|| ext.to_string())
    })
}

fn name_of(f: &BookFile) -> String {
    f.name.clone().filter(|n| !n.is_empty()).unwrap_or_else(|| {
        url::Url::parse(&f.url)
            .ok()
            .and_then(|u| {
                u.path_segments()?
                    .rev()
                    .find(|s| !s.is_empty())
                    .map(yorin_novel::epub::percent_decode)
            })
            .unwrap_or_else(|| f.url.clone())
    })
}

/// The plugin novel behind a row: its source, path and what it knows. The lock is released before returning.
fn plugin_novel(state: &NovelsState, novel_id: i64) -> Result<yorin_db::novels::NovelRow, AppError> {
    let row = {
        let conn = state.conn();
        db::novel(&conn, novel_id)?
    };
    let row = row.ok_or_else(|| AppError::NotFound("That novel is gone.".into()))?;
    if row.kind == NovelKind::Book || row.source_id == yorin_novel::local_source_id() {
        return Err(AppError::NotFound("This book has no source.".into()));
    }
    Ok(row)
}

/// The book files the novel's plugin offers (needs `describe().bookFiles`).
#[tauri::command]
#[specta::specta]
pub async fn novel_book_files(state: St<'_>, novel_id: u32) -> Result<Vec<NovelBookFile>, AppError> {
    let row = plugin_novel(&state, i64::from(novel_id))?;
    let plugin = plugin_of(&state, row.source_id)?;
    let files = plugin
        .engine
        .book_files(&row.url)
        .await
        .map_err(|e| state.error(row.source_id, e))?;
    let out = files
        .iter()
        .map(|f| NovelBookFile {
            url: f.url.clone(),
            format: format_of(f),
            name: name_of(f),
            size: f.size,
        })
        .collect();
    state
        .book_files
        .lists
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(row.id, files);
    Ok(out)
}

/// Stops a download in progress (it leaves no entry and no file).
#[tauri::command]
#[specta::specta]
pub async fn novel_book_file_cancel(state: St<'_>, novel_id: u32, url: String) -> Result<(), AppError> {
    let tx = state
        .book_files
        .downloads
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&key(i64::from(novel_id), &url));
    if let Some(tx) = tx {
        let _ = tx.send(());
    }
    Ok(())
}

/// The stored file of a book the novel's page shows, for "Open in another app" and "Show in folder".
fn stored_file(state: &NovelsState, novel_id: u32) -> Result<PathBuf, AppError> {
    let row = {
        let conn = state.conn();
        db::novel(&conn, i64::from(novel_id))?
    }
    .ok_or_else(|| AppError::NotFound("That book is gone.".into()))?;
    let path = row
        .file_path
        .as_deref()
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .ok_or_else(|| AppError::NotFound("File missing: import it again.".into()))?;
    Ok(path)
}

/// Opens a book's file in the system's default app (a format Yorin does not read itself).
#[tauri::command]
#[specta::specta]
pub async fn novel_book_open_external<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    novel_id: u32,
) -> Result<(), AppError> {
    use tauri_plugin_opener::OpenerExt;
    let path = stored_file(&state, novel_id)?;
    app.opener()
        .open_path(path.to_string_lossy(), None::<&str>)
        .map_err(|e| AppError::Io(e.to_string()))
}

/// Shows a book's file in the system's file manager.
#[tauri::command]
#[specta::specta]
pub async fn novel_book_reveal<R: Runtime>(app: AppHandle<R>, state: St<'_>, novel_id: u32) -> Result<(), AppError> {
    use tauri_plugin_opener::OpenerExt;
    let path = stored_file(&state, novel_id)?;
    app.opener()
        .reveal_item_in_dir(path)
        .map_err(|e| AppError::Io(e.to_string()))
}

fn host_of(url: &str) -> Option<String> {
    url::Url::parse(url).ok()?.host_str().map(str::to_string)
}

/// The entry's headers plus the site as Referer when it names none.
fn entry_headers(file: &BookFile, site: &str) -> Vec<(String, String)> {
    let mut headers: Vec<(String, String)> = file.headers.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
    if !file.headers.keys().any(|k| k.eq_ignore_ascii_case("referer")) && !site.is_empty() {
        headers.push(("Referer".into(), site.to_string()));
    }
    headers
}

/// One hop of a download: stored cookies for the site's host and subdomains only; redirects are followed by
/// [`bookfile::follow`], not by the client.
fn request_for(url: &str, headers: &[(String, String)], site: &str) -> Request {
    let mut request = Request::get(url.to_string());
    for (k, v) in headers {
        request = request.header(k, v);
    }
    request.cookie_scope = host_of(site);
    request.follow_redirects = false;
    request.site = (!site.is_empty()).then(|| site.to_string());
    request
}

struct Part(PathBuf);

impl Drop for Part {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

/// A finished download: the book entry, and whether it took the novel's place (a files-only entry left the library
/// for it; the title page then opens the book in the entry's place in the history).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBookFileDownloaded {
    pub book: Novel,
    pub replaced: bool,
}

/// Downloads `url`, one of the files `novel_book_files` listed for the novel, and imports it as a book entry of the
/// plugin's source (url `<novel path>#file:<file url>`). The same file again replaces that entry's file. The book is
/// in the library afterwards, and takes a files-only entry's place (`yorin_novel::place`).
///
/// The download is registered (cancel handle, one at a time per file) before anything else happens, so a cancel and
/// a second press both reach it while the plugin is still resolving the file.
#[tauri::command]
#[specta::specta]
pub async fn novel_book_file_download<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    novel_id: u32,
    url: String,
) -> Result<NovelBookFileDownloaded, AppError> {
    let id = i64::from(novel_id);
    let row = plugin_novel(&state, id)?;
    let plugin = plugin_of(&state, row.source_id)?;
    let k = key(id, &url);
    let (cancel_tx, mut cancel_rx) = oneshot::channel();
    {
        let mut downloads = state.book_files.downloads.lock().unwrap_or_else(|e| e.into_inner());
        if downloads.contains_key(&k) {
            return Err(AppError::Source("That file is already downloading.".into()));
        }
        downloads.insert(k.clone(), cancel_tx);
    }
    let result = download(&app, &state, &row, &plugin, &url, &mut cancel_rx).await;
    state
        .book_files
        .downloads
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&k);
    if let Err(e) = &result {
        trace::event("download_failed", &[("error", error_kind(e).into())]);
    }
    let imported = result?;
    let navigate = {
        let mut conn = state.conn();
        yorin_novel::place::after_download_in(&mut conn, id, imported, now_ms())?
    };
    changed(&app);
    Ok(NovelBookFileDownloaded {
        book: get_novel(&state, imported)?,
        replaced: navigate == yorin_novel::place::Navigate::Replace,
    })
}

/// The short name of an error for the trace (never its message: that may hold an address).
fn error_kind(e: &AppError) -> &'static str {
    match e {
        AppError::Challenge { .. } => "challenge",
        AppError::Blocked { .. } => "blocked",
        AppError::Timeout(_) => "timeout",
        AppError::NotFound(_) => "not-found",
        AppError::Io(_) => "io",
        _ => "source",
    }
}

async fn download<R: Runtime>(
    app: &AppHandle<R>,
    state: &NovelsState,
    row: &yorin_db::novels::NovelRow,
    plugin: &Arc<yorin_novel::manager::Installed>,
    url: &str,
    cancel: &mut oneshot::Receiver<()>,
) -> Result<i64, AppError> {
    let id = row.id;
    let cached = state
        .book_files
        .lists
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&id)
        .and_then(|l| l.iter().find(|f| f.url == url).cloned());
    let resolves = plugin.engine.describe.resolve_book_file == Some(true);
    trace::event(
        "download",
        &[
            ("plugin", format!("{}@{}", plugin.entry.id, plugin.entry.version)),
            ("cached_candidate", trace::yn(cached.is_some())),
            ("candidate", trace::url(url)),
            ("resolver", trace::yn(resolves)),
        ],
    );
    let file = match cached {
        Some(f) => f,
        None => {
            // The list is fetched again (the sheet reloaded, or the cache is gone).
            emit_phase(app, id, url, phase("preparing", None));
            tokio::select! {
                _ = &mut *cancel => return Err(cancelled()),
                listed = plugin.engine.book_files(&row.url) => listed
                    .map_err(|e| state.error(row.source_id, e))?
                    .into_iter()
                    .find(|f| f.url == url)
                    .ok_or_else(|| AppError::NotFound("The source no longer offers that file.".into()))?,
            }
        }
    };
    if file.size.is_some_and(|s| s > MAX_BOOK_FILE) {
        return Err(too_big());
    }
    // A plugin that resolves candidates does it right before every download (the address may be one-time). It can
    // report what it is doing; a cancel stops the call, its timers and its requests.
    let listed = file.clone();
    let file = if resolves {
        emit_phase(app, id, url, phase("preparing", Some("Preparing the download")));
        let sink: yorin_novel::ProgressSink = {
            let (app, listed_url) = (app.clone(), listed.url.clone());
            Arc::new(move |p| emit_phase(&app, id, &listed_url, p))
        };
        let resolved = plugin
            .engine
            .resolve_book_file_with(&listed, &row.url, Some(sink), Some(&mut *cancel))
            .await;
        match &resolved {
            Ok(f) => trace::event(
                "resolved",
                &[("candidate", trace::url(&listed.url)), ("result", trace::url(&f.url))],
            ),
            Err(e) => trace::event(
                "resolve_failed",
                &[
                    (
                        "kind",
                        e.kind()
                            .map_or("other".to_string(), |k| format!("{k:?}").to_lowercase()),
                    ),
                    ("candidate", trace::url(&listed.url)),
                ],
            ),
        }
        match resolved {
            Err(yorin_novel::NovelError::Cancelled) => return Err(cancelled()),
            other => other.map_err(|e| state.error(row.source_id, e))?,
        }
    } else {
        listed.clone()
    };
    if file.size.is_some_and(|s| s > MAX_BOOK_FILE) {
        return Err(too_big());
    }
    let site = state.effective_site(row.source_id, &[&row.url, &listed.url, &file.url]);
    run(app, state, row, &site, &listed.url, &file, cancel).await
}

fn phase(name: &str, message: Option<&str>) -> yorin_novel::ResolveProgress {
    yorin_novel::ResolveProgress {
        phase: name.to_string(),
        message: message.map(str::to_string),
        remaining_seconds: None,
    }
}

/// Events the sheet may add to the trace (`YORIN_NOVEL_TRACE=1`): a fixed list, nothing free-form.
const UI_EVENTS: &[&str] = &[
    "hidden-check-started",
    "hidden-check-passed",
    "hidden-check-failed",
    "visible-check-opened",
    "visible-check-closed",
    "restart",
    "restart-skipped",
    "native-download",
    "stopped",
    "cancelled",
];

/// One step of the download sheet's flow for the diagnostics trace. A no-op unless the trace is on; unknown names are
/// dropped.
#[tauri::command]
#[specta::specta]
pub async fn novel_trace(event: String, ok: Option<bool>) -> Result<(), AppError> {
    if trace::enabled() && UI_EVENTS.contains(&event.as_str()) {
        let fields = ok.map(|v| vec![("ok", trace::yn(v))]).unwrap_or_default();
        trace::event(&format!("ui:{event}"), &fields);
    }
    Ok(())
}

fn too_big() -> AppError {
    AppError::Source("That file is larger than 500 MB.".into())
}

fn cancelled() -> AppError {
    AppError::Source("Download cancelled.".into())
}

async fn run<R: Runtime>(
    app: &AppHandle<R>,
    state: &NovelsState,
    row: &yorin_db::novels::NovelRow,
    site: &str,
    listed_url: &str,
    file: &BookFile,
    cancel: &mut oneshot::Receiver<()>,
) -> Result<i64, AppError> {
    let tmp = state.tmp_dir();
    tokio::fs::create_dir_all(&tmp).await?;
    let part = Part(tmp.join(format!(
        "bookfile-{}.part",
        &yorin_novel::sha256_hex(format!("{}{}{}", row.id, file.url, now_ms()).as_bytes())[..16]
    )));

    let file_host = host_of(&file.url).unwrap_or_default();
    let via_browser = state.router().in_browser_mode(&file_host);
    trace::event(
        "download_start",
        &[
            ("file", trace::url(&file.url)),
            ("browser_mode", trace::yn(via_browser)),
        ],
    );
    let mut stream = None;
    // The last answer's host and status, for the "web page instead of the book" message.
    let mut answered = (file_host.clone(), 200u16);
    if !via_browser {
        let headers = entry_headers(file, site);
        let (net, site_owned) = (state.net.clone(), site.to_string());
        let fetch = move |url: url::Url, sent: Vec<(String, String)>| {
            let (net, req) = (net.clone(), request_for(url.as_str(), &sent, &site_owned));
            async move {
                let hop_url = req.url.clone();
                let s = net.open(req).await?;
                if trace::enabled() {
                    trace::event(
                        "hop",
                        &[
                            ("url", trace::url(&hop_url)),
                            ("status", s.status.to_string()),
                            ("content_type", trace::mime(s.header("content-type"))),
                        ],
                    );
                }
                Ok(bookfile::Hop {
                    status: s.status,
                    headers: s.headers.clone(),
                    body: s,
                })
            }
        };
        let followed = tokio::select! {
            _ = &mut *cancel => return Err(cancelled()),
            s = bookfile::follow(&file.url, &headers, fetch) => s,
        };
        match followed {
            // A refusal without a recognisable check page (many file hosts answer 403 to anything that is not the
            // browser that visited the site): try once more through the browser view, which carries the site's
            // own cookies and browser. A real browser check still goes the challenge route above.
            Ok((_, hop)) if matches!(hop.status, 401 | 403 | 429) => {
                trace::event(
                    "fallback",
                    &[("to", "browser-download".into()), ("status", hop.status.to_string())],
                );
            }
            Ok((url, hop)) => {
                state.router().after_native_ok(&file_host);
                answered = (url.host_str().unwrap_or_default().to_string(), hop.status);
                stream = Some((url, hop));
            }
            // The check right after a solved window: the cookies do not replay, so this host goes through the
            // browser from now on.
            Err(Failure::Fetch(NetError::Challenge { .. }))
                if state
                    .router()
                    .after_native_challenge(&file_host, yorin_novel::browser::Kind::Plugin) =>
            {
                trace::event(
                    "fallback",
                    &[("to", "browser-download".into()), ("after", "solved-check".into())],
                );
            }
            Err(Failure::Fetch(e @ NetError::Challenge { .. })) => {
                trace::event("challenge", &[("where", "native-download".into())]);
                return Err(state_challenge(state, row.source_id, e));
            }
            Err(Failure::Fetch(other)) => return Err(other.into()),
            Err(Failure::PrivateAddress(host)) => {
                return Err(AppError::Source(format!(
                    "{host} is not reachable for sources (local or private address)."
                )))
            }
            Err(Failure::BadScheme(_)) => {
                return Err(AppError::Source(
                    "The file's address redirects somewhere that is not a web address.".into(),
                ))
            }
            Err(Failure::TooManyRedirects) => return Err(AppError::Source("Too many redirects.".into())),
        }
    }
    let total_hint = file.size;
    let progress = |received: u64, total: Option<u64>| {
        let _ = app.emit(
            EVENT_BOOKFILE_PROGRESS,
            Progress {
                novel_id: row.id as u32,
                url: listed_url.to_string(),
                phase: "downloading".into(),
                message: None,
                remaining_seconds: None,
                received: received as f64,
                total: total.map(|t| t as f64),
            },
        );
    };
    let received;
    if let Some((final_url, hop)) = stream.take() {
        let status = hop.status;
        let mut stream = hop.body;
        if !(200..300).contains(&status) {
            let host = final_url.host_str().unwrap_or_default().to_string();
            let text = match stream.chunk().await {
                Ok(Some(c)) => String::from_utf8_lossy(&c[..c.len().min(4000)]).into_owned(),
                _ => String::new(),
            };
            let refusal = bookfile::classify_refusal(status, &stream.headers, &text);
            trace::event(
                "refused",
                &[
                    ("url", trace::url(final_url.as_str())),
                    ("status", status.to_string()),
                    ("content_type", trace::mime(stream.header("content-type"))),
                    ("html", trace::yn(text.trim_start().starts_with('<'))),
                    (
                        "classified",
                        match refusal {
                            Refusal::Challenge => "challenge",
                            Refusal::Blocked => "blocked",
                            Refusal::Http => "http",
                        }
                        .into(),
                    ),
                ],
            );
            return Err(match refusal {
                Refusal::Challenge => state_challenge(
                    state,
                    row.source_id,
                    NetError::Challenge {
                        host,
                        url: final_url.to_string(),
                    },
                ),
                Refusal::Blocked => AppError::Blocked {
                    host,
                    url: final_url.to_string(),
                },
                Refusal::Http => AppError::Source(format!("{host} answered with HTTP {status}.")),
            });
        }
        let total = stream
            .header("content-length")
            .and_then(|l| l.parse::<u64>().ok())
            .or(total_hint);
        if total.is_some_and(|n| n > MAX_BOOK_FILE) {
            return Err(too_big());
        }
        let mut out = tokio::fs::File::create(&part.0).await?;
        let (mut got, mut last) = (0u64, std::time::Instant::now());
        progress(0, total);
        loop {
            let chunk = tokio::select! {
                _ = &mut *cancel => return Err(cancelled()),
                c = stream.chunk() => c?,
            };
            let Some(chunk) = chunk else { break };
            got += chunk.len() as u64;
            if got > MAX_BOOK_FILE {
                return Err(too_big());
            }
            out.write_all(&chunk).await?;
            if last.elapsed() >= Duration::from_millis(120) {
                last = std::time::Instant::now();
                progress(got, total);
            }
        }
        out.flush().await?;
        drop(out);
        received = got;
    } else {
        // Browser mode: the web view's own download (its cookies and User-Agent) to the temp file; the size cap,
        // signature check and import below are the same.
        let web = state
            .web
            .get()
            .cloned()
            .ok_or_else(|| AppError::Source("Browser mode is not available.".into()))?;
        progress(0, total_hint);
        web.download(&file.url, part.0.clone(), MAX_BOOK_FILE, cancel, &|n| {
            progress(n, total_hint)
        })
        .await
        .map_err(|e| match e.as_str() {
            "too big" => too_big(),
            "Download cancelled." => cancelled(),
            _ => AppError::Source(e),
        })?;
        received = tokio::fs::metadata(&part.0).await.map(|m| m.len())?;
        if received > MAX_BOOK_FILE {
            return Err(too_big());
        }
    }
    progress(received, total_hint);

    let (path, db_handle, books) = (part.0.clone(), state.db.clone(), state.books_dir());
    let fallback = NovelFallback {
        title: row.title.clone(),
        author: row.author.clone(),
        description: row.description.clone(),
        cover_url: row.cover_url.clone(),
    };
    let (source_id, novel_path, file_url) = (row.source_id, row.url.clone(), listed_url.to_string());
    let imported = tauri::async_runtime::spawn_blocking(move || {
        let format = bookfile::detect_book(&path).map_err(|r| match r {
            Reject::Html => AppError::Source(bookfile::html_message(&answered.0, answered.1)),
            other => AppError::Source(other.to_string()),
        })?;
        let origin = bookfile::origin_for(source_id, &novel_path, &file_url, &fallback, &path, format);
        if format.reads_in_app() {
            yorin_novel::service::import_with(&db_handle, &books, &path, now_ms(), Some(&origin))
        } else {
            yorin_novel::service::import_other(&db_handle, &books, &path, format.as_str(), now_ms(), &origin)
        }
        .map_err(AppError::from)
    })
    .await
    .map_err(|e| AppError::Io(e.to_string()))??;
    Ok(imported.novel.id)
}

/// A browser check on the file's host: the existing challenge window for the plugin's site.
fn state_challenge(state: &NovelsState, source_id: i64, e: NetError) -> AppError {
    // The address that showed the check wins: a file host or a configured base URL may differ from `site`.
    if let NetError::Challenge { host, url } = &e {
        if url.starts_with("https://") || url.starts_with("http://") {
            return AppError::Challenge {
                host: host.clone(),
                url: url.clone(),
            };
        }
    }
    if state.manager.get(source_id).is_some() {
        let site = state.effective_site(source_id, &[]);
        let host = host_of(&site).unwrap_or_default();
        return AppError::Challenge { host, url: site };
    }
    e.into()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn file(headers: &[(&str, &str)]) -> BookFile {
        BookFile {
            url: "https://files.example.org/books/a%20b.epub".into(),
            format: Some("epub".into()),
            name: None,
            size: None,
            headers: headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
        }
    }

    #[test]
    fn the_request_carries_the_entrys_headers_and_the_site_as_referer() {
        let h = entry_headers(&file(&[("x-token", "t")]), "https://novels.example");
        let r = request_for("https://files.example.org/a.epub", &h, "https://novels.example");
        assert!(r.headers.contains(&("x-token".into(), "t".into())));
        assert!(r.headers.contains(&("Referer".into(), "https://novels.example".into())));
        assert_eq!(r.cookie_scope.as_deref(), Some("novels.example"));
        assert!(!r.follow_redirects);
        let own = entry_headers(&file(&[("referer", "https://x.example/")]), "https://novels.example");
        assert_eq!(own.iter().filter(|(k, _)| k.eq_ignore_ascii_case("referer")).count(), 1);
    }

    #[test]
    fn a_download_for_a_placeholder_site_uses_the_real_one_for_referer_and_cookies() {
        let site =
            super::super::effective_site_from("https://example.invalid", &["https://books.real.org/book/9"], &[]);
        let h = entry_headers(&file(&[]), &site);
        let r = request_for("https://files.real.org/dl/new", &h, &site);
        assert!(r.headers.contains(&("Referer".into(), "https://books.real.org".into())));
        assert_eq!(r.cookie_scope.as_deref(), Some("books.real.org"));
        assert_eq!(r.site.as_deref(), Some("https://books.real.org"));
    }

    #[test]
    fn a_file_without_a_name_is_named_by_its_url() {
        assert_eq!(name_of(&file(&[])), "a b.epub");
    }

    #[test]
    fn the_format_is_the_hint_or_the_urls_extension() {
        let mut f = file(&[]);
        assert_eq!(format_of(&f).as_deref(), Some("epub"));
        f.format = None;
        assert_eq!(format_of(&f).as_deref(), Some("epub"));
        f.url = "https://x.example/get?id=1".into();
        assert_eq!(format_of(&f), None);
    }
}
