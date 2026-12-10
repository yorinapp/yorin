//! `yorin-book://localhost/…` (Windows: `http://yorin-book.localhost/…`): everything the reader's frame loads.
//!
//! - `reader/` (and `reader/<file>`): the shared reader bundle `shared/novel-reader/dist`, embedded in the binary,
//!   plus `desktop-bridge.js`, which relays the reader's bridge messages to the hosting page over `postMessage`
//!   (the frame is cross-origin, so the page cannot listen on its window).
//! - `fonts/<file>`: bundled fonts (none yet; the reader's `settings.fontFaces` may name them).
//! - `epub/<novel id>/<href>`: a resource of an imported book, by its zip path.
//! - `pdf/<novel id>`: an imported PDF's file, for pdf.js (the page fetches it, so it carries a CORS header).
//! - `cover/<novel id>`: a novel's cover (a book's own, or a plugin novel's through the plugin's site).
//! - `img/<source id>?u=<url>`: a remote image in a chapter, fetched the way the plugin says (`imageRequestInit`), else with its site as referer.
//! - `icon?u=<url>`: a plugin icon.
//!
//! Paths are checked before anything is looked up: percent-decoded, no empty, `.` or `..` segments, no separators or
//! NUL inside a segment. Reader files are matched against a fixed list, never joined onto a directory.

use std::{path::PathBuf, sync::Arc};

use tauri::http::{header, Response, StatusCode};
use yorin_db::novels as db;
use yorin_net::{FetchKind, Request};

use super::NovelsState;
use crate::{
    commands::AppError,
    manga::protocol::{looks_like_image, sniff},
};

type Bytes = Vec<u8>;

const READER_HTML: &str = include_str!("../../../../../shared/novel-reader/dist/reader.html");
const READER_JS: &[u8] = include_bytes!("../../../../../shared/novel-reader/dist/novel-reader.js");
const READER_CSS: &[u8] = include_bytes!("../../../../../shared/novel-reader/dist/novel-reader.css");

/// Relays the reader's bridge to the page that hosts the frame. Loaded before `novel-reader.js`, so its first
/// message (`ready`) is not lost.
///
/// - reader to page: `window.parent.postMessage({source: 'novel-reader', message}, '*')`
/// - page to reader: `frame.contentWindow.postMessage({target: 'novel-reader', message}, '*')`
const BRIDGE_JS: &str = r#"(function () {
  var host = window.parent;
  if (!host || host === window) return;
  window.addEventListener('novel-reader', function (e) {
    try { host.postMessage({ source: 'novel-reader', message: e.detail }, '*'); } catch (_) {}
  });
  window.addEventListener('message', function (e) {
    if (e.source !== host) return;
    var d = e.data;
    if (!d || d.target !== 'novel-reader') return;
    if (window.novelReader && typeof window.novelReader.receive === 'function') window.novelReader.receive(d.message);
  });
})();
"#;

/// Fonts bundled for the reader's `fontFaces`: `(file name, bytes)`. None are shipped yet.
const FONTS: &[(&str, &[u8])] = &[];

/// What the reader frame may load: only this protocol (and inline styles, data images and fonts).
const READER_CSP: &str = "default-src 'none'; script-src yorin-book: http://yorin-book.localhost; \
    style-src yorin-book: http://yorin-book.localhost 'unsafe-inline'; \
    img-src yorin-book: http://yorin-book.localhost data:; font-src yorin-book: http://yorin-book.localhost data:; \
    connect-src yorin-book: http://yorin-book.localhost; base-uri 'none'; form-action 'none'";

/// A book's own files are shown as images and styles only; nothing in them runs.
const RESOURCE_CSP: &str = "default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'; sandbox";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Route {
    /// A reader bundle file (already checked against the list).
    Reader(&'static str),
    Font(&'static str),
    Epub {
        novel: i64,
        href: String,
    },
    Pdf(i64),
    Cover(i64),
    Image(i64),
    Icon,
}

fn percent_decode(segment: &str) -> Option<String> {
    let bytes = segment.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let hex = segment.get(i + 1..i + 3)?;
            out.push(u8::from_str_radix(hex, 16).ok()?);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// The decoded segments of `path`, or `None` when any would escape or confuse a lookup (`.`, `..`, empty, a
/// separator or NUL after decoding). One trailing slash is allowed; the root gives no segments.
pub fn safe_segments(path: &str) -> Option<Vec<String>> {
    let trimmed = path.strip_prefix('/').unwrap_or(path);
    let trimmed = trimmed.strip_suffix('/').unwrap_or(trimmed);
    if trimmed.is_empty() {
        return Some(Vec::new());
    }
    trimmed
        .split('/')
        .map(|raw| {
            let s = percent_decode(raw)?;
            let bad = s.is_empty() || s == "." || s == ".." || s.contains(['/', '\\', '\0']);
            (!bad).then_some(s)
        })
        .collect()
}

pub fn route(path: &str) -> Option<Route> {
    let segments = safe_segments(path)?;
    let parts: Vec<&str> = segments.iter().map(String::as_str).collect();
    match parts.as_slice() {
        ["reader"] | ["reader", "reader.html"] => Some(Route::Reader("reader.html")),
        ["reader", "novel-reader.js"] => Some(Route::Reader("novel-reader.js")),
        ["reader", "novel-reader.css"] => Some(Route::Reader("novel-reader.css")),
        ["reader", "desktop-bridge.js"] => Some(Route::Reader("desktop-bridge.js")),
        ["fonts", name] => FONTS.iter().find(|(n, _)| n == name).map(|(n, _)| Route::Font(n)),
        ["epub", novel, href @ ..] if !href.is_empty() => Some(Route::Epub {
            novel: novel.parse().ok()?,
            href: href.join("/"),
        }),
        ["pdf", id] => Some(Route::Pdf(id.parse().ok()?)),
        ["cover", id] => Some(Route::Cover(id.parse().ok()?)),
        ["img", source] => Some(Route::Image(source.parse().ok()?)),
        ["icon"] => Some(Route::Icon),
        _ => None,
    }
}

pub fn mime_for(name: &str) -> &'static str {
    let ext = name
        .rsplit_once('.')
        .map(|(_, e)| e.to_ascii_lowercase())
        .unwrap_or_default();
    match ext.as_str() {
        "html" | "htm" => "text/html; charset=utf-8",
        "xhtml" => "application/xhtml+xml",
        "js" => "text/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "json" => "application/json",
        "pdf" => "application/pdf",
        "woff2" => "font/woff2",
        "woff" => "font/woff",
        "ttf" => "font/ttf",
        "otf" => "font/otf",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "avif" => "image/avif",
        "svg" => "image/svg+xml",
        _ => "application/octet-stream",
    }
}

/// `reader.html` with the bridge loaded first.
pub fn reader_html() -> String {
    const SCRIPT: &str = "<script src=\"novel-reader.js\"></script>";
    let tag = "<script src=\"desktop-bridge.js\"></script>\n";
    match READER_HTML.find(SCRIPT) {
        Some(at) => format!("{}{tag}{}", &READER_HTML[..at], &READER_HTML[at..]),
        None => READER_HTML.replace("</body>", &format!("{tag}</body>")),
    }
}

fn reader_file(name: &str) -> Option<(Bytes, &'static str)> {
    Some(match name {
        "reader.html" => (reader_html().into_bytes(), mime_for("a.html")),
        "novel-reader.js" => (READER_JS.to_vec(), mime_for("a.js")),
        "novel-reader.css" => (READER_CSS.to_vec(), mime_for("a.css")),
        "desktop-bridge.js" => (BRIDGE_JS.as_bytes().to_vec(), mime_for("a.js")),
        _ => return None,
    })
}

struct Reply {
    body: Bytes,
    mime: String,
    /// `max-age` for the response; reader files are not hashed, so they are always revalidated.
    cache: &'static str,
    csp: Option<&'static str>,
    /// The page reads this response itself (`fetch`), so any origin of the app may.
    cors: bool,
}

impl Reply {
    fn new(body: Bytes, mime: impl Into<String>) -> Self {
        Self {
            body,
            mime: mime.into(),
            cache: "max-age=31536000, immutable",
            csp: None,
            cors: false,
        }
    }
}

fn respond(result: Result<Reply, AppError>) -> Response<Bytes> {
    match result {
        Ok(r) => {
            let mut builder = Response::builder()
                .status(StatusCode::OK)
                .header(header::CONTENT_TYPE, r.mime)
                .header(header::CACHE_CONTROL, r.cache)
                .header("X-Content-Type-Options", "nosniff");
            if let Some(csp) = r.csp {
                builder = builder.header("Content-Security-Policy", csp);
            }
            if r.cors {
                builder = builder.header("Access-Control-Allow-Origin", "*");
            }
            builder.body(r.body).unwrap_or_default()
        }
        Err(e) => Response::builder()
            .status(match e {
                AppError::NotFound(_) => StatusCode::NOT_FOUND,
                _ => StatusCode::BAD_GATEWAY,
            })
            .header(header::CONTENT_TYPE, "text/plain")
            .body(e.to_string().into_bytes())
            .unwrap_or_default(),
    }
}

pub async fn handle(state: Arc<NovelsState>, path: String, query: String) -> Response<Bytes> {
    respond(serve(&state, &path, &query).await)
}

async fn serve(state: &Arc<NovelsState>, path: &str, query: &str) -> Result<Reply, AppError> {
    let route = route(path).ok_or_else(|| AppError::NotFound(path.to_string()))?;
    match route {
        Route::Reader(name) => {
            let (body, mime) = reader_file(name).ok_or_else(|| AppError::NotFound(name.into()))?;
            Ok(Reply {
                body,
                mime: mime.into(),
                cache: "no-cache",
                csp: (name == "reader.html").then_some(READER_CSP),
                cors: false,
            })
        }
        Route::Font(name) => {
            let (_, bytes) = FONTS
                .iter()
                .find(|(n, _)| *n == name)
                .ok_or_else(|| AppError::NotFound(name.into()))?;
            Ok(Reply::new(bytes.to_vec(), mime_for(name)))
        }
        Route::Epub { novel, href } => epub_resource(state, novel, href).await,
        Route::Pdf(id) => pdf(state, id).await,
        Route::Cover(id) => cover(state, id).await,
        Route::Image(source) => remote_image(state, source, &query_param(query, "u")?).await,
        Route::Icon => {
            let url = query_param(query, "u")?;
            let bytes = cached_or_fetch(state, "icons", &url, || fetch_image(state, &url, None, None)).await?;
            Ok(Reply::new(bytes.clone(), sniff(&bytes)))
        }
    }
}

fn query_param(query: &str, name: &str) -> Result<String, AppError> {
    url::form_urlencoded::parse(query.as_bytes())
        .find(|(k, _)| k == name)
        .map(|(_, v)| v.into_owned())
        .filter(|u| u.starts_with("https://") || u.starts_with("http://"))
        .ok_or_else(|| AppError::NotFound("image".into()))
}

async fn epub_resource(state: &Arc<NovelsState>, novel: i64, href: String) -> Result<Reply, AppError> {
    let row = db::novel(&state.conn(), novel)?.ok_or_else(|| AppError::NotFound(format!("novel {novel}")))?;
    let file = row
        .file_path
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .ok_or_else(|| AppError::NotFound("File missing: import it again.".into()))?;
    let state = state.clone();
    let (bytes, media) = tokio::task::spawn_blocking(move || state.book(&file)?.resource(&href))
        .await
        .map_err(|e| AppError::Io(e.to_string()))?
        .map_err(|_| AppError::NotFound("resource".into()))?;
    let mut reply = Reply::new(bytes, media);
    reply.csp = Some(RESOURCE_CSP);
    Ok(reply)
}

fn cache_path(state: &NovelsState, kind: &str, key: &str) -> PathBuf {
    let h = yorin_novel::sha256_hex(key.as_bytes());
    state.cache_dir.join(kind).join(&h[..2]).join(h)
}

async fn cached_or_fetch<F, Fut>(state: &NovelsState, kind: &str, key: &str, fetch: F) -> Result<Bytes, AppError>
where
    F: FnOnce() -> Fut,
    Fut: std::future::Future<Output = Result<Bytes, AppError>>,
{
    cached_image_at(cache_path(state, kind, key), fetch).await
}

/// The image cache entry at `path`, else the fetched one. Only an image is ever stored (the key is the whole URL, so a
/// changed cover is a new entry), a failed fetch stores nothing, and an earlier entry that is not an image (written by
/// an older build, or damaged) is deleted when read and fetched again.
async fn cached_image_at<F, Fut>(path: PathBuf, fetch: F) -> Result<Bytes, AppError>
where
    F: FnOnce() -> Fut,
    Fut: std::future::Future<Output = Result<Bytes, AppError>>,
{
    if let Ok(hit) = tokio::fs::read(&path).await {
        if looks_like_image(&hit) {
            return Ok(hit);
        }
        let _ = tokio::fs::remove_file(&path).await;
    }
    let bytes = fetch().await?;
    if !looks_like_image(&bytes) {
        return Err(AppError::NotFound("not an image".into()));
    }
    if let Some(dir) = path.parent() {
        let _ = tokio::fs::create_dir_all(dir).await;
    }
    let _ = tokio::fs::write(path, &bytes).await;
    Ok(bytes)
}

/// The request for a remote image: a plugin's `imageRequestInit` (or a plain GET), the effective site as `Referer`
/// unless the plugin set one, and stored cookies only for the site's own host and its subdomains (an external CDN
/// gets the Referer alone). Redirects are followed by the guarded client; a non-2xx answer is an error.
fn image_http_request(url: &str, site: Option<String>, init: Option<&serde_json::Value>) -> Request {
    let (method, mut headers, body) = image_request(init);
    let mut cookie_scope = None;
    if let Some(site) = &site {
        if !headers.iter().any(|(k, _)| k.eq_ignore_ascii_case("referer")) {
            headers.push(("Referer".to_string(), format!("{}/", site.trim_end_matches('/'))));
        }
        cookie_scope = url::Url::parse(site)
            .ok()
            .and_then(|u| u.host_str().map(str::to_ascii_lowercase));
    }
    Request {
        method,
        headers,
        body,
        fetch: Some(FetchKind::Image),
        site,
        ensure_success: true,
        // No site, no cookies: an image with no known owner gets none of the jar.
        cookie_scope: cookie_scope.or_else(|| Some(String::new())),
        ..Request::get(url)
    }
}

/// An image through the guarded client. A page that answers 200 with HTML (hotlink protection, a check) is not an
/// image.
async fn fetch_image(
    state: &NovelsState,
    url: &str,
    site: Option<String>,
    init: Option<serde_json::Value>,
) -> Result<Bytes, AppError> {
    let response = state.net.send(image_http_request(url, site, init.as_ref())).await?;
    let body = response.body.to_vec();
    if !looks_like_image(&body) {
        return Err(AppError::NotFound(format!("not an image: {url}")));
    }
    Ok(body)
}

/// The method, headers and body of a plugin's `imageRequestInit`; a plain GET when it declares none.
fn image_request(init: Option<&serde_json::Value>) -> (String, Vec<(String, String)>, Option<Vec<u8>>) {
    let Some(init) = init.and_then(|v| v.as_object()) else {
        return ("GET".into(), vec![], None);
    };
    let method = init
        .get("method")
        .and_then(|m| m.as_str())
        .filter(|m| matches!(m.to_ascii_uppercase().as_str(), "GET" | "POST"))
        .map_or_else(|| "GET".to_string(), str::to_ascii_uppercase);
    let headers = init
        .get("headers")
        .and_then(|h| h.as_object())
        .map(|h| {
            h.iter()
                .filter_map(|(k, v)| v.as_str().map(|v| (k.clone(), v.to_string())))
                .collect()
        })
        .unwrap_or_default();
    let body = if method == "POST" {
        init.get("body").and_then(|b| b.as_str()).map(|b| b.as_bytes().to_vec())
    } else {
        None
    };
    (method, headers, body)
}

async fn remote_image(state: &Arc<NovelsState>, source: i64, url: &str) -> Result<Reply, AppError> {
    let bytes = match state.opds_server(source) {
        // An OPDS server's artwork is signed for its own origin.
        Some(server) => cached_or_fetch(state, "img", url, || super::opds::server_image(state, &server, url)).await?,
        None => {
            let plugin = state.manager.get(source);
            // The site is the plugin's real base address, never the image's own host (an external CDN is not the site).
            let site = plugin.as_ref().map(|_| state.effective_site(source, &[]));
            let init = plugin.and_then(|p| p.engine.describe.image_request_init.clone());
            cached_or_fetch(state, "img", url, || fetch_image(state, url, site, init)).await?
        }
    };
    Ok(Reply::new(bytes.clone(), sniff(&bytes)))
}

/// A PDF book's file.
async fn pdf(state: &Arc<NovelsState>, id: i64) -> Result<Reply, AppError> {
    let row = db::novel(&state.conn(), id)?.ok_or_else(|| AppError::NotFound(format!("novel {id}")))?;
    if !yorin_novel::service::is_pdf(&row) {
        return Err(AppError::NotFound("not a PDF".into()));
    }
    let file = row
        .file_path
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .ok_or_else(|| AppError::NotFound("File missing: import it again.".into()))?;
    let bytes = tokio::fs::read(file).await?;
    let mut reply = Reply::new(bytes, "application/pdf");
    reply.cors = true;
    Ok(reply)
}

async fn cover(state: &Arc<NovelsState>, id: i64) -> Result<Reply, AppError> {
    let novel = db::novel(&state.conn(), id)?.ok_or_else(|| AppError::NotFound(format!("novel {id}")))?;
    let stored = novel
        .cover_url
        .clone()
        .ok_or_else(|| AppError::NotFound("no cover".into()))?;
    // A book's own cover, unless the stored cover is a listing's (a PDF has none of its own).
    if yorin_novel::service::is_local(&novel) && !(stored.starts_with("http://") || stored.starts_with("https://")) {
        let file = novel
            .file_path
            .map(PathBuf::from)
            .filter(|p| p.is_file())
            .ok_or_else(|| AppError::NotFound("File missing".into()))?;
        let state = state.clone();
        let (bytes, media) = tokio::task::spawn_blocking(move || state.book(&file).map(|b| b.cover()))
            .await
            .map_err(|e| AppError::Io(e.to_string()))??
            .ok_or_else(|| AppError::NotFound("no cover".into()))?;
        return Ok(Reply::new(bytes, media));
    }
    if !(stored.starts_with("http://") || stored.starts_with("https://")) {
        return Err(AppError::NotFound("no cover".into()));
    }
    remote_image(state, novel.source_id, &stored).await
}

#[cfg(test)]
mod tests {
    use super::*;

    fn png() -> Bytes {
        vec![0x89, b'P', b'N', b'G', 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]
    }

    #[test]
    fn an_external_cdn_image_gets_the_referer_and_cookies_only_for_the_sites_host() {
        let r = image_http_request(
            "https://img.cdn-host.org/c/1.jpg",
            Some("https://real-site.org".into()),
            None,
        );
        assert!(r
            .headers
            .contains(&("Referer".to_string(), "https://real-site.org/".to_string())));
        assert_eq!(r.cookie_scope.as_deref(), Some("real-site.org"));
        assert!(yorin_net::cookie_allowed(
            r.cookie_scope.as_deref(),
            "cdn.real-site.org"
        ));
        assert!(!yorin_net::cookie_allowed(
            r.cookie_scope.as_deref(),
            "img.cdn-host.org"
        ));
        assert!(r.ensure_success && r.follow_redirects);
        // The plugin's own Referer wins; with no site no cookie is sent anywhere.
        let init = serde_json::json!({ "headers": { "referer": "https://other.org/" } });
        let own = image_http_request("https://x.org/a.jpg", Some("https://real-site.org".into()), Some(&init));
        assert_eq!(
            own.headers
                .iter()
                .filter(|(k, _)| k.eq_ignore_ascii_case("referer"))
                .count(),
            1
        );
        let none = image_http_request("https://x.org/a.jpg", None, None);
        assert!(!yorin_net::cookie_allowed(none.cookie_scope.as_deref(), "x.org"));
    }

    #[tokio::test]
    async fn only_images_are_cached_and_a_stored_non_image_is_dropped() {
        let dir = std::env::temp_dir().join(format!("yorin-img-{}", std::process::id()));
        let at = |n: &str| dir.join(n);
        // HTML (a check page), a 403 and a 503 are errors and leave nothing behind.
        let html = cached_image_at(at("a"), || async { Ok(b"<html>Just a moment</html>".to_vec()) }).await;
        assert!(html.is_err() && !at("a").exists());
        for status in [403, 503] {
            let failed = cached_image_at(
                at("b"),
                || async move { Err(AppError::NotFound(format!("HTTP {status}"))) },
            )
            .await;
            assert!(failed.is_err() && !at("b").exists());
        }
        // An image is stored and served from the cache the second time.
        assert_eq!(cached_image_at(at("c"), || async { Ok(png()) }).await.unwrap(), png());
        let again = cached_image_at(at("c"), || async { Err(AppError::NotFound("offline".into())) }).await;
        assert_eq!(again.unwrap(), png());
        // An earlier non-image entry is deleted on read and fetched again.
        std::fs::write(at("d"), b"<html>old failure</html>").unwrap();
        assert_eq!(cached_image_at(at("d"), || async { Ok(png()) }).await.unwrap(), png());
        assert_eq!(std::fs::read(at("d")).unwrap(), png());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn image_request_uses_the_plugins_init() {
        assert_eq!(image_request(None), ("GET".to_string(), vec![], None));
        let init = serde_json::json!({ "method": "post", "headers": { "X-Token": "t", "n": 1 }, "body": "a=b" });
        let (m, h, b) = image_request(Some(&init));
        assert_eq!(m, "POST");
        assert_eq!(h, vec![("X-Token".to_string(), "t".to_string())]);
        assert_eq!(b, Some(b"a=b".to_vec()));
        let odd = serde_json::json!({ "method": "DELETE", "body": "x" });
        assert_eq!(image_request(Some(&odd)), ("GET".to_string(), vec![], None));
    }

    #[test]
    fn segments_are_decoded_and_checked() {
        assert_eq!(safe_segments("/"), Some(vec![]));
        assert_eq!(safe_segments("/reader/"), Some(vec!["reader".to_string()]));
        assert_eq!(
            safe_segments("/epub/3/OEBPS/a%20b.xhtml"),
            Some(vec!["epub".into(), "3".into(), "OEBPS".into(), "a b.xhtml".into()])
        );
        for bad in [
            "/reader/../secret",
            "/reader/./x",
            "/reader/%2e%2e/x",
            "/reader/%2E%2E",
            "/epub/1/..%2fsecret",
            "/epub/1/a%5cb",
            "/epub/1/a%2Fb",
            "/epub/1//x",
            "/epub/1/a%00b",
            "/epub/1/%zz",
            "/epub/1/%ff",
            "//reader",
        ] {
            assert_eq!(safe_segments(bad), None, "{bad}");
        }
    }

    #[test]
    fn routes() {
        assert_eq!(route("/reader"), Some(Route::Reader("reader.html")));
        assert_eq!(route("/reader/"), Some(Route::Reader("reader.html")));
        assert_eq!(route("/reader/novel-reader.js"), Some(Route::Reader("novel-reader.js")));
        assert_eq!(
            route("/reader/desktop-bridge.js"),
            Some(Route::Reader("desktop-bridge.js"))
        );
        assert_eq!(route("/reader/other.js"), None);
        assert_eq!(route("/reader/nested/reader.html"), None);
        assert_eq!(
            route("/epub/7/OEBPS/images/map%20one.png"),
            Some(Route::Epub {
                novel: 7,
                href: "OEBPS/images/map one.png".into()
            })
        );
        assert_eq!(route("/epub/7"), None);
        assert_eq!(route("/epub/x/a.png"), None);
        assert_eq!(route("/epub/7/../a.png"), None);
        assert_eq!(route("/pdf/5"), Some(Route::Pdf(5)));
        assert_eq!(route("/pdf/5/x"), None);
        assert_eq!(route("/pdf/x"), None);
        assert_eq!(route("/cover/12"), Some(Route::Cover(12)));
        assert_eq!(route("/cover/12/extra"), None);
        assert_eq!(route("/img/99"), Some(Route::Image(99)));
        assert_eq!(route("/icon"), Some(Route::Icon));
        assert_eq!(route("/fonts/missing.woff2"), None);
        assert_eq!(route("/"), None);
        assert_eq!(route("/etc/passwd"), None);
    }

    #[test]
    fn mime_types() {
        assert_eq!(mime_for("a.html"), "text/html; charset=utf-8");
        assert_eq!(mime_for("A.XHTML"), "application/xhtml+xml");
        assert_eq!(mime_for("x.js"), "text/javascript; charset=utf-8");
        assert_eq!(mime_for("x.css"), "text/css; charset=utf-8");
        assert_eq!(mime_for("x.woff2"), "font/woff2");
        assert_eq!(mime_for("x.JPG"), "image/jpeg");
        assert_eq!(mime_for("book.PDF"), "application/pdf");
        assert_eq!(mime_for("x.svg"), "image/svg+xml");
        assert_eq!(mime_for("noext"), "application/octet-stream");
    }

    #[test]
    fn the_bundle_is_embedded_and_the_bridge_loads_first() {
        for name in [
            "reader.html",
            "novel-reader.js",
            "novel-reader.css",
            "desktop-bridge.js",
        ] {
            let (body, _) = reader_file(name).unwrap();
            assert!(!body.is_empty(), "{name}");
        }
        assert!(reader_file("../reader.html").is_none());
        let html = reader_html();
        let bridge = html.find("desktop-bridge.js").unwrap();
        let reader = html.find("novel-reader.js").unwrap();
        assert!(bridge < reader);
        assert!(html.contains("novel-reader.css"));
    }
}
