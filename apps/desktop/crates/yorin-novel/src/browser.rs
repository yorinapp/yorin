//! Browser mode (`docs/NOVELS_PLAN.md`, "Browser mode"): some protections tie the passed check to the browser itself,
//! so the cookies and User-Agent copied into the app's HTTP client loop back to the check. For those hosts a plugin's
//! requests run inside a real web view as `fetch()`. This module is the logic without any window: which host goes
//! which way, the one-shot tokens the page answers with, the script it runs and the decoding of its answer. The
//! windows are in `src-tauri/src/novels/browser.rs`. Nothing here solves or bypasses a check: the user passes it
//! in the visible window, as always.

use std::{
    collections::{BTreeSet, HashMap},
    path::PathBuf,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

use base64::Engine as _;
use serde_json::{json, Value};
use tokio::sync::oneshot;
use url::Url;
use yorin_net::{NetError, Request, Response};

use crate::{trace, BoxFuture, Transport};

/// Largest response taken from a page (the same cap as the native client).
pub const MAX_RESULT: usize = yorin_net::MAX_BODY;
/// One request in the page (the plugin call limit).
pub const PAGE_TIMEOUT: Duration = Duration::from_secs(60);
/// A host's hidden web view is closed after this long without a request.
pub const IDLE_CLOSE: Duration = Duration::from_secs(5 * 60);
/// A solved check window counts as "just solved" for this long.
const SOLVED_FOR: Duration = Duration::from_secs(15 * 60);

/// Who is asking: OPDS servers are never in browser mode.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Plugin,
    Opds,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Route {
    Native,
    Browser,
}

#[derive(Default)]
struct RouterState {
    /// Hosts in browser mode (kept on the device, never in a backup).
    modes: BTreeSet<String>,
    /// When the user last closed the check window with a new cookie, per host; consumed by the next request.
    solved: HashMap<String, Instant>,
    /// Hosts each plugin asked for, so its settings can list them.
    used: HashMap<String, BTreeSet<String>>,
}

/// Which hosts are in browser mode, and the bookkeeping that puts a host there.
pub struct Router {
    path: Option<PathBuf>,
    state: Mutex<RouterState>,
}

fn norm(host: &str) -> String {
    host.trim().trim_end_matches('.').to_ascii_lowercase()
}

impl Router {
    /// A router persisted in `path` (a JSON list of hosts); `None` keeps it in memory (tests).
    pub fn new(path: Option<PathBuf>) -> Self {
        let modes = path
            .as_ref()
            .and_then(|p| std::fs::read_to_string(p).ok())
            .and_then(|t| serde_json::from_str::<Vec<String>>(&t).ok())
            .map(|v| v.iter().map(|h| norm(h)).filter(|h| !h.is_empty()).collect())
            .unwrap_or_default();
        Self {
            path,
            state: Mutex::new(RouterState {
                modes,
                ..Default::default()
            }),
        }
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, RouterState> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn save(&self, modes: &BTreeSet<String>) {
        if let Some(path) = &self.path {
            if let Some(dir) = path.parent() {
                let _ = std::fs::create_dir_all(dir);
            }
            let list: Vec<&String> = modes.iter().collect();
            let _ = std::fs::write(path, serde_json::to_string(&list).unwrap_or_default());
        }
    }

    /// Which way a request to `host` goes. OPDS never goes through the browser.
    pub fn route(&self, host: &str, kind: Kind) -> Route {
        if kind == Kind::Opds {
            return Route::Native;
        }
        if self.lock().modes.contains(&norm(host)) {
            Route::Browser
        } else {
            Route::Native
        }
    }

    pub fn in_browser_mode(&self, host: &str) -> bool {
        self.route(host, Kind::Plugin) == Route::Browser
    }

    /// The switch in the source's settings.
    pub fn set_mode(&self, host: &str, on: bool) {
        let mut s = self.lock();
        let changed = if on {
            s.modes.insert(norm(host))
        } else {
            s.solved.remove(&norm(host));
            s.modes.remove(&norm(host))
        };
        if changed {
            let modes = s.modes.clone();
            drop(s);
            self.save(&modes);
        }
    }

    /// A plugin requested `host` (hosts are only ever those a plugin asked for).
    pub fn note_used(&self, plugin_id: &str, host: &str) {
        let host = norm(host);
        if host.is_empty() {
            return;
        }
        let mut s = self.lock();
        let set = s.used.entry(plugin_id.to_string()).or_default();
        if !set.contains(&host) {
            set.insert(host);
        }
    }

    /// The hosts a plugin asked for (plus `extra`, e.g. its site) and whether each is in browser mode.
    pub fn hosts_of(&self, plugin_id: &str, extra: &[String]) -> Vec<(String, bool)> {
        let s = self.lock();
        let mut hosts: BTreeSet<String> = s.used.get(plugin_id).cloned().unwrap_or_default();
        hosts.extend(extra.iter().map(|h| norm(h)).filter(|h| !h.is_empty()));
        hosts
            .into_iter()
            .map(|h| {
                let on = s.modes.contains(&h);
                (h, on)
            })
            .collect()
    }

    /// The user closed the check window for `host` with a new cookie.
    pub fn note_solved(&self, host: &str) {
        self.lock().solved.insert(norm(host), Instant::now());
    }

    /// A native request to `host` showed the check. True when that was right after a solved check window (the cookie
    /// replay failed): the host enters browser mode and the request is repeated through the page.
    pub fn after_native_challenge(&self, host: &str, kind: Kind) -> bool {
        if kind == Kind::Opds {
            return false;
        }
        let host = norm(host);
        let mut s = self.lock();
        let fresh = s.solved.remove(&host).is_some_and(|at| at.elapsed() <= SOLVED_FOR);
        if fresh {
            s.modes.insert(host);
            let modes = s.modes.clone();
            drop(s);
            self.save(&modes);
        }
        fresh
    }

    /// A native request to `host` went through: the cookie replay works, nothing to switch.
    pub fn after_native_ok(&self, host: &str) {
        self.lock().solved.remove(&norm(host));
    }
}

/// The one-shot tokens of requests waiting for their page. A page can answer only a token it was given, once.
#[derive(Default)]
pub struct Registry {
    pending: Mutex<HashMap<String, oneshot::Sender<String>>>,
}

impl Registry {
    /// A fresh token and the receiver of its answer; `None` when the system has no randomness (no safe token).
    pub fn begin(&self) -> Option<(String, oneshot::Receiver<String>)> {
        let mut raw = [0u8; 24];
        getrandom::fill(&mut raw).ok()?;
        let token: String = raw.iter().map(|b| format!("{b:02x}")).collect();
        let (tx, rx) = oneshot::channel();
        self.pending
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(token.clone(), tx);
        Some((token, rx))
    }

    /// Drops a token (timeout, cancel).
    pub fn cancel(&self, token: &str) {
        self.pending.lock().unwrap_or_else(|e| e.into_inner()).remove(token);
    }

    /// Hands a page's answer to the request that owns `token`. False for an unknown or already used token.
    pub fn accept(&self, token: &str, payload: String) -> bool {
        let tx = self.pending.lock().unwrap_or_else(|e| e.into_inner()).remove(token);
        match tx {
            Some(tx) => tx.send(payload).is_ok(),
            None => false,
        }
    }

    pub fn pending(&self) -> usize {
        self.pending.lock().unwrap_or_else(|e| e.into_inner()).len()
    }
}

/// Headers the browser owns.
fn browser_owned(name: &str) -> bool {
    matches!(
        name.to_ascii_lowercase().as_str(),
        "cookie" | "host" | "content-length" | "user-agent" | "connection" | "accept-encoding" | "origin" | "referer"
    )
}

/// The script run in the page: `fetch` with the browser's own cookies, answered once to `token`. The token and the
/// request are JSON literals, so nothing from a plugin can break out of them.
pub fn page_script(token: &str, request: &Request, bridge_command: &str) -> String {
    let headers: serde_json::Map<String, Value> = request
        .headers
        .iter()
        .filter(|(k, _)| !browser_owned(k))
        .map(|(k, v)| (k.clone(), Value::String(v.clone())))
        .collect();
    let body = request
        .body
        .as_ref()
        .map(|b| base64::engine::general_purpose::STANDARD.encode(b));
    let spec = json!({
        "token": token,
        "url": request.url,
        "method": request.method,
        "headers": headers,
        "body": body,
        "cap": MAX_RESULT,
        "command": bridge_command,
    });
    format!(
        r#"(function(){{
const S={spec};
const send=(p)=>window.__TAURI_INTERNALS__.invoke(S.command,{{token:S.token,payload:JSON.stringify(p)}});
(async()=>{{
try{{
const init={{method:S.method,headers:S.headers,credentials:"include",redirect:"follow"}};
if(S.body!==null&&S.method!=="GET"&&S.method!=="HEAD"){{const bin=atob(S.body);const u=new Uint8Array(bin.length);for(let i=0;i<bin.length;i++)u[i]=bin.charCodeAt(i);init.body=u;}}
const res=await fetch(S.url,init);
const buf=new Uint8Array(await res.arrayBuffer());
if(buf.length>S.cap){{await send({{error:"too large"}});return;}}
let s="";for(let i=0;i<buf.length;i+=32768){{s+=String.fromCharCode.apply(null,buf.subarray(i,i+32768));}}
const headers={{}};res.headers.forEach((v,k)=>{{headers[k]=v;}});
await send({{status:res.status,url:res.url,headers:headers,bodyBase64:btoa(s)}});
}}catch(e){{try{{await send({{error:String(e&&e.message||e)}});}}catch(_){{}}}}
}})();
}})();"#
    )
}

/// The script that reports what a page shows right now (title and the start of its text), answered once to `token`.
pub fn probe_script(token: &str, bridge_command: &str) -> String {
    let spec = json!({ "token": token, "command": bridge_command });
    format!(
        r#"(function(){{
const S={spec};
try{{
const text=((document.body&&document.body.innerText)||"").slice(0,3000);
window.__TAURI_INTERNALS__.invoke(S.command,{{token:S.token,payload:JSON.stringify({{title:document.title||"",text:text}})}});
}}catch(e){{}}
}})();"#
    )
}

/// Whether a page's title and text are still a browser check (the site's script has not finished). Used only to
/// know when to stop waiting; nothing is clicked or solved.
pub fn looks_like_check(title: &str, text: &str) -> bool {
    const MARKERS: &[&str] = &[
        "just a moment",
        "attention required",
        "checking your browser",
        "checking if the site connection is secure",
        "verify you are human",
        "verifying you are human",
        "ddos-guard",
        "ddos protection by",
        "enable javascript and cookies to continue",
        "one more step",
    ];
    let title = title.to_ascii_lowercase();
    let head: String = text.chars().take(1500).collect::<String>().to_ascii_lowercase();
    if yorin_net::is_block_page(&[], format!("{title} {head}").as_bytes()) {
        return false;
    }
    MARKERS.iter().any(|m| title.contains(m) || head.contains(m))
}

/// The runtime's test for a refused answer that is a browser check (`looksLikeChallenge` in
/// `shared/novel-runtime/src/runtime.js`), on the status, headers and the start of the body: a 403/429/503 that
/// carries `cf-mitigated`, a Cloudflare server (not for 429), a known check marker, or (403/503 only) any web page, so
/// that protections other than Cloudflare count too. The host uses it to tell "the cookie replay failed" from a
/// plain answer; the plugin still decides what its own answer means.
pub fn is_check_page(status: u16, headers: &[(String, String)], body_start: &str) -> bool {
    if !matches!(status, 403 | 429 | 503) {
        return false;
    }
    let header = |n: &str| {
        headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(n))
            .map(|(_, v)| v.to_ascii_lowercase())
    };
    if header("cf-mitigated").is_some_and(|v| !v.is_empty()) {
        return true;
    }
    // Cloudflare's refusal page says "attention required" too, but nothing passes it.
    if yorin_net::is_block_page(headers, body_start.as_bytes()) {
        return false;
    }
    let head: String = body_start.chars().take(4000).collect::<String>().to_lowercase();
    let marked = [
        "just a moment",
        "cf-chl",
        "challenge-platform",
        "attention required",
        "captcha",
        "ddos-guard",
        "enable javascript and cookies",
    ]
    .iter()
    .any(|m| head.contains(m));
    let cloudflare = header("server").is_some_and(|v| v.contains("cloudflare")) && status != 429;
    if marked || cloudflare {
        return true;
    }
    if status == 429 {
        return false;
    }
    let html_type = header("content-type").is_some_and(|v| v.contains("text/html"));
    let t = head.trim_start();
    html_type || t.starts_with("<!doctype html") || t.starts_with("<html")
}

/// What to do with a native answer: it is a normal answer, or a check page.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Native {
    /// Nothing to switch (the cookie replay works, or the answer is no check).
    Answer,
    /// A check page right after a solved window: the host enters browser mode, repeat through the page.
    RepeatInPage,
    /// A check page nobody just solved: the plugin gets it unchanged and reports the challenge.
    CheckPage,
}

/// Decides what a native answer means for the router. A check page that is not a Cloudflare error (so the client does
/// not report it as a challenge) is handled like one.
pub fn judge_native(router: &Router, request_host: &str, response: &Response) -> Native {
    let start = String::from_utf8_lossy(&response.body[..response.body.len().min(4000)]).into_owned();
    if !is_check_page(response.status, &response.headers, &start) {
        router.after_native_ok(request_host);
        return Native::Answer;
    }
    let answered = Url::parse(&response.url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_default();
    if router.after_native_challenge(request_host, Kind::Plugin)
        || router.after_native_challenge(&answered, Kind::Plugin)
    {
        Native::RepeatInPage
    } else {
        Native::CheckPage
    }
}

/// `{title, text}` from [`probe_script`].
pub fn probe_is_check(payload: &str) -> bool {
    let v: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
    let title = v.get("title").and_then(Value::as_str).unwrap_or_default();
    let text = v.get("text").and_then(Value::as_str).unwrap_or_default();
    looks_like_check(title, text)
}

/// The page's answer as a normal response. Refuses more than [`MAX_RESULT`] bytes before decoding them.
pub fn decode_result(payload: &str) -> Result<Response, NetError> {
    let v: Value = serde_json::from_str(payload).map_err(|e| NetError::Network(format!("browser answer: {e}")))?;
    if let Some(err) = v.get("error").and_then(Value::as_str) {
        return Err(if err == "too large" {
            NetError::TooLarge
        } else {
            NetError::Network(format!("The browser could not load the page: {err}"))
        });
    }
    let status = v
        .get("status")
        .and_then(Value::as_u64)
        .filter(|s| (100..600).contains(s))
        .ok_or_else(|| NetError::Network("browser answer without a status".into()))? as u16;
    let url = v.get("url").and_then(Value::as_str).unwrap_or_default().to_string();
    let b64 = v.get("bodyBase64").and_then(Value::as_str).unwrap_or_default();
    if b64.len() / 4 * 3 > MAX_RESULT + 3 {
        return Err(NetError::TooLarge);
    }
    let body = base64::engine::general_purpose::STANDARD
        .decode(b64)
        .map_err(|_| NetError::Network("browser answer: bad body".into()))?;
    if body.len() > MAX_RESULT {
        return Err(NetError::TooLarge);
    }
    let headers = v
        .get("headers")
        .and_then(Value::as_object)
        .map(|m| {
            m.iter()
                .filter_map(|(k, v)| v.as_str().map(|v| (k.to_ascii_lowercase(), v.to_string())))
                .collect()
        })
        .unwrap_or_default();
    Ok(Response {
        status,
        url,
        headers,
        set_cookie: vec![],
        body: body.into(),
    })
}

/// The network guard for a page request: http(s), no blocked names or literal addresses, and the name must resolve
/// only to public addresses. The same check runs on the final URL of the answer. (Redirect hops inside the page are
/// not visible to the app; the final address is.)
pub async fn guard_url(url: &str) -> Result<Url, NetError> {
    let parsed = Url::parse(url).map_err(|_| NetError::InvalidUrl(url.to_string()))?;
    yorin_net::guard::check_url(&parsed)?;
    let host = parsed.host_str().unwrap_or_default().to_string();
    if host
        .trim_start_matches('[')
        .trim_end_matches(']')
        .parse::<std::net::IpAddr>()
        .is_ok()
    {
        return Ok(parsed);
    }
    let port = parsed.port_or_known_default().unwrap_or(443);
    let lookup = host.clone();
    let addrs = tokio::task::spawn_blocking(move || {
        std::net::ToSocketAddrs::to_socket_addrs(&(lookup.as_str(), port)).map(|i| i.collect::<Vec<_>>())
    })
    .await
    .map_err(|e| NetError::Network(e.to_string()))?
    .map_err(|e| NetError::Network(e.to_string()))?;
    if addrs.is_empty() || addrs.iter().any(|a| !yorin_net::is_public_ip(a.ip())) {
        return Err(NetError::Blocked(host));
    }
    Ok(parsed)
}

/// Runs a request in a host's web view (the app's windows implement it).
pub trait PageFetcher: Send + Sync + 'static {
    fn fetch(&self, request: Request) -> BoxFuture<Result<Response, NetError>>;
}

struct Inner {
    net: Arc<yorin_net::Net>,
    router: Arc<Router>,
    fetcher: std::sync::OnceLock<Arc<dyn PageFetcher>>,
}

/// The plugins' transport: the guarded client, or the page for hosts in browser mode.
#[derive(Clone)]
pub struct RoutingTransport {
    inner: Arc<Inner>,
}

impl RoutingTransport {
    pub fn new(net: Arc<yorin_net::Net>, router: Arc<Router>) -> Self {
        Self {
            inner: Arc::new(Inner {
                net,
                router,
                fetcher: std::sync::OnceLock::new(),
            }),
        }
    }

    pub fn router(&self) -> &Arc<Router> {
        &self.inner.router
    }

    /// Set once the app has windows to give.
    pub fn set_fetcher(&self, fetcher: Arc<dyn PageFetcher>) {
        let _ = self.inner.fetcher.set(fetcher);
    }
}

impl Inner {
    async fn through_page(&self, request: Request) -> Result<Response, NetError> {
        let Some(fetcher) = self.fetcher.get().cloned() else {
            return Err(NetError::Network("Browser mode is not available.".into()));
        };
        let response = fetcher.fetch(request).await?;
        guard_url(&response.url).await?;
        Ok(response)
    }

    async fn route(&self, plugin_id: &str, request: Request) -> Result<Response, NetError> {
        if !trace::enabled() {
            return self.route_inner(plugin_id, request).await;
        }
        let (method, address) = (request.method.clone(), request.url.clone());
        let host = Url::parse(&address)
            .ok()
            .and_then(|u| u.host_str().map(str::to_string))
            .unwrap_or_default();
        let mode = self.router.route(&host, Kind::Plugin) == Route::Browser;
        let result = self.route_inner(plugin_id, request).await;
        let mut fields = vec![
            ("plugin", plugin_id.to_string()),
            ("method", method),
            ("url", trace::url(&address)),
            ("browser_mode", trace::yn(mode)),
        ];
        match &result {
            Ok(r) => {
                let ctype = r.header("content-type");
                let head = String::from_utf8_lossy(&r.body[..r.body.len().min(4000)]).into_owned();
                fields.push(("status", r.status.to_string()));
                fields.push(("content_type", trace::mime(ctype)));
                fields.push(("html", trace::yn(ctype.is_some_and(|c| c.contains("html")))));
                fields.push(("check_page", trace::yn(is_check_page(r.status, &r.headers, &head))));
                fields.push(("final", trace::url(&r.url)));
            }
            Err(e) => fields.push((
                "error",
                match e {
                    NetError::Challenge { .. } => "challenge",
                    NetError::Timeout => "timeout",
                    NetError::Blocked(_) => "blocked",
                    _ => "network",
                }
                .into(),
            )),
        }
        trace::event("request", &fields);
        result
    }

    async fn route_inner(&self, plugin_id: &str, request: Request) -> Result<Response, NetError> {
        let host = Url::parse(&request.url)
            .ok()
            .and_then(|u| u.host_str().map(str::to_string))
            .unwrap_or_default();
        if !plugin_id.is_empty() {
            self.router.note_used(plugin_id, &host);
        }
        if self.router.route(&host, Kind::Plugin) == Route::Browser {
            return self.through_page(request).await;
        }
        match self.net.send(request.clone()).await {
            Ok(r) => match judge_native(&self.router, &host, &r) {
                Native::RepeatInPage => {
                    trace::event(
                        "router",
                        &[
                            ("native", format!("check-page-{}", r.status)),
                            ("browser_mode_on", "yes".into()),
                        ],
                    );
                    self.through_page(request).await
                }
                Native::CheckPage | Native::Answer => Ok(r),
            },
            Err(NetError::Challenge { host: h, url }) => {
                let at = Url::parse(&url)
                    .ok()
                    .and_then(|u| u.host_str().map(str::to_string))
                    .unwrap_or_else(|| h.clone());
                if self.router.after_native_challenge(&host, Kind::Plugin)
                    || self.router.after_native_challenge(&at, Kind::Plugin)
                {
                    return self.through_page(request).await;
                }
                Err(NetError::Challenge { host: h, url })
            }
            Err(e) => Err(e),
        }
    }
}

impl Transport for RoutingTransport {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        self.send_for("", request)
    }

    fn send_for(&self, plugin_id: &str, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let inner = self.inner.clone();
        let plugin_id = plugin_id.to_string();
        Box::pin(async move { inner.route(&plugin_id, request).await })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// contracts/fixtures/novels/cloudflare/check-cases.json: the runtime's check test and the page probe.
    #[test]
    fn cloudflare_check_cases() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/novels/cloudflare/check-cases.json"
        );
        let fixture: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for case in fixture["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let status = case["status"].as_u64().unwrap() as u16;
            let headers: Vec<(String, String)> = case["headers"]
                .as_object()
                .unwrap()
                .iter()
                .map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string()))
                .collect();
            let body = case["body"].as_str().unwrap();
            let expected = case["expected"].as_str().unwrap();
            assert_eq!(is_check_page(status, &headers, body), expected == "challenge", "{name}");
            let refusal = crate::bookfile::classify_refusal(status, &headers, body);
            let want = match expected {
                "challenge" => crate::bookfile::Refusal::Challenge,
                "blocked" => crate::bookfile::Refusal::Blocked,
                _ => crate::bookfile::Refusal::Http,
            };
            assert_eq!(refusal, want, "{name}");
        }
        assert!(!looks_like_check(
            "Attention Required! | Cloudflare",
            "Sorry, you have been blocked"
        ));
        assert!(looks_like_check("Just a moment...", ""));
    }

    fn b64(bytes: &[u8]) -> String {
        base64::engine::general_purpose::STANDARD.encode(bytes)
    }

    #[test]
    fn a_host_goes_native_until_it_is_switched_on_by_hand() {
        let r = Router::new(None);
        assert_eq!(r.route("novels.example", Kind::Plugin), Route::Native);
        r.set_mode("Novels.Example", true);
        assert_eq!(r.route("novels.example", Kind::Plugin), Route::Browser);
        assert_eq!(r.route("other.example", Kind::Plugin), Route::Native);
        r.set_mode("novels.example", false);
        assert_eq!(r.route("novels.example", Kind::Plugin), Route::Native);
    }

    #[test]
    fn a_check_right_after_a_solved_window_enters_browser_mode() {
        let r = Router::new(None);
        // A check nobody solved yet is the usual challenge, not a failed replay.
        assert!(!r.after_native_challenge("novels.example", Kind::Plugin));
        r.note_solved("novels.example");
        assert!(r.after_native_challenge("novels.example", Kind::Plugin));
        assert!(r.in_browser_mode("novels.example"));
        // Only that host.
        assert!(!r.in_browser_mode("cdn.novels.example"));
    }

    #[test]
    fn a_working_replay_clears_the_solved_marker() {
        let r = Router::new(None);
        r.note_solved("novels.example");
        r.after_native_ok("novels.example");
        // A later, unrelated check does not count as a failed replay.
        assert!(!r.after_native_challenge("novels.example", Kind::Plugin));
        assert!(!r.in_browser_mode("novels.example"));
    }

    #[test]
    fn the_solved_marker_is_used_once() {
        let r = Router::new(None);
        r.note_solved("novels.example");
        assert!(r.after_native_challenge("novels.example", Kind::Plugin));
        r.set_mode("novels.example", false);
        assert!(!r.after_native_challenge("novels.example", Kind::Plugin));
    }

    fn page(status: u16, headers: &[(&str, &str)], body: &str) -> Response {
        Response {
            status,
            url: "https://novels.example/dl/new".into(),
            headers: headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
            set_cookie: vec![],
            body: body.as_bytes().to_vec().into(),
        }
    }

    #[test]
    fn a_check_page_of_any_protection_is_told_from_an_api_error() {
        let check = |status: u16, headers: &[(&str, &str)], body: &str| {
            let h: Vec<(String, String)> = headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
            is_check_page(status, &h, body)
        };
        let html = [("content-type", "text/html; charset=utf-8")];
        // Not Cloudflare: a plain web page behind a 503 or 403, a marked page, an unmarked page without a type.
        assert!(check(503, &html, "<html><title>One moment</title>"));
        assert!(check(403, &[], "<!DOCTYPE html><title>x</title>"));
        assert!(check(403, &[], "Checking... DDoS-Guard"));
        assert!(check(429, &[], "please solve the captcha"));
        assert!(check(503, &[("cf-mitigated", "challenge")], ""));
        assert!(check(503, &[("server", "cloudflare")], "{}"));
        // An API's JSON or text error, a rate limit page, a normal answer or a missing file are no check.
        assert!(!check(
            503,
            &[("content-type", "application/json")],
            r#"{"error":"maintenance"}"#
        ));
        assert!(!check(429, &html, "<html>slow down</html>"));
        assert!(!check(404, &html, "<html>gone</html>"));
        assert!(!check(200, &html, "Just a moment..."));
    }

    #[test]
    fn a_native_check_page_after_a_solved_window_enters_browser_mode() {
        let r = Router::new(None);
        let html = [("content-type", "text/html")];
        // A check nobody solved: the plugin reports it as it is.
        assert_eq!(
            judge_native(&r, "novels.example", &page(503, &html, "<html>wait</html>")),
            Native::CheckPage
        );
        assert!(!r.in_browser_mode("novels.example"));
        // Right after a solved window the cookies do not replay: the host goes through the browser from now on.
        r.note_solved("novels.example");
        assert_eq!(
            judge_native(&r, "novels.example", &page(503, &html, "<html>wait</html>")),
            Native::RepeatInPage
        );
        assert!(r.in_browser_mode("novels.example"));
    }

    #[test]
    fn a_normal_answer_keeps_the_solved_marker_clean() {
        let r = Router::new(None);
        r.note_solved("novels.example");
        assert_eq!(
            judge_native(&r, "novels.example", &page(200, &[], "<html>ok</html>")),
            Native::Answer
        );
        // The replay worked, so a later unrelated check does not switch the host.
        assert_eq!(
            judge_native(&r, "novels.example", &page(503, &[], "<html>wait</html>")),
            Native::CheckPage
        );
        assert!(!r.in_browser_mode("novels.example"));
    }

    #[test]
    fn opds_never_uses_browser_mode() {
        let r = Router::new(None);
        r.set_mode("opds.example", true);
        assert_eq!(r.route("opds.example", Kind::Opds), Route::Native);
        r.note_solved("opds.example");
        assert!(!r.after_native_challenge("opds.example", Kind::Opds));
    }

    #[test]
    fn modes_are_kept_on_the_device() {
        let dir = std::env::temp_dir().join(format!("yorin-browser-router-{}", std::process::id()));
        let path = dir.join("browser-hosts.json");
        let _ = std::fs::remove_dir_all(&dir);
        let r = Router::new(Some(path.clone()));
        r.set_mode("novels.example", true);
        let again = Router::new(Some(path));
        assert!(again.in_browser_mode("novels.example"));
        again.set_mode("novels.example", false);
        assert!(!Router::new(Some(dir.join("browser-hosts.json"))).in_browser_mode("novels.example"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_plugin_lists_only_the_hosts_it_asked_for() {
        let r = Router::new(None);
        r.note_used("p1", "novels.example");
        r.note_used("p2", "other.example");
        r.set_mode("novels.example", true);
        assert_eq!(r.hosts_of("p1", &[]), vec![("novels.example".to_string(), true)]);
        assert_eq!(
            r.hosts_of("p2", &["site.example".into()]),
            vec![
                ("other.example".to_string(), false),
                ("site.example".to_string(), false)
            ]
        );
    }

    #[test]
    fn a_token_answers_once_and_only_when_issued() {
        let reg = Registry::default();
        let (token, mut rx) = reg.begin().unwrap();
        assert_eq!(token.len(), 48);
        assert!(!reg.accept("0000", "x".into()));
        assert!(!reg.accept(&token.to_uppercase(), "x".into()));
        assert!(reg.accept(&token, "first".into()));
        assert!(!reg.accept(&token, "second".into()));
        assert_eq!(rx.try_recv().unwrap(), "first");
        assert_eq!(reg.pending(), 0);
        let (t2, _rx2) = reg.begin().unwrap();
        assert_ne!(t2, token);
        reg.cancel(&t2);
        assert!(!reg.accept(&t2, "late".into()));
    }

    #[test]
    fn an_answer_decodes_to_a_response() {
        let payload = json!({
            "status": 200, "url": "https://novels.example/a",
            "headers": { "Content-Type": "text/html" }, "bodyBase64": b64(b"<p>hi</p>")
        })
        .to_string();
        let r = decode_result(&payload).unwrap();
        assert_eq!(r.status, 200);
        assert_eq!(r.url, "https://novels.example/a");
        assert_eq!(r.header("content-type"), Some("text/html"));
        assert_eq!(&r.body[..], b"<p>hi</p>");
    }

    #[test]
    fn a_page_error_or_a_broken_answer_is_a_network_error() {
        assert!(matches!(
            decode_result(r#"{"error":"Failed to fetch"}"#),
            Err(NetError::Network(m)) if m.contains("Failed to fetch")
        ));
        assert_eq!(
            decode_result(r#"{"error":"too large"}"#).err(),
            Some(NetError::TooLarge)
        );
        assert!(decode_result("not json").is_err());
        assert!(decode_result(r#"{"status":200,"bodyBase64":"!!!"}"#).is_err());
        assert!(decode_result(r#"{"url":"https://novels.example/"}"#).is_err());
    }

    #[test]
    fn an_answer_over_the_cap_is_refused() {
        let big = vec![b'a'; MAX_RESULT + 1];
        let payload = json!({ "status": 200, "url": "https://novels.example/", "bodyBase64": b64(&big) }).to_string();
        assert_eq!(decode_result(&payload).err(), Some(NetError::TooLarge));
        let ok = vec![b'a'; MAX_RESULT];
        let payload = json!({ "status": 200, "url": "https://novels.example/", "bodyBase64": b64(&ok) }).to_string();
        assert_eq!(decode_result(&payload).unwrap().body.len(), MAX_RESULT);
    }

    #[test]
    fn the_script_leaves_the_cookie_and_host_headers_to_the_browser() {
        let mut request = Request::get("https://novels.example/a?q=\"</script>");
        request.method = "POST".into();
        request.headers = vec![
            ("Cookie".into(), "a=b".into()),
            ("Host".into(), "evil".into()),
            ("Content-Length".into(), "3".into()),
            ("X-Token".into(), "t".into()),
        ];
        request.body = Some(b"abc".to_vec());
        let script = page_script("tok123", &request, "plugin:bridge|result");
        assert!(script.contains("\"token\":\"tok123\""));
        assert!(script.contains("X-Token"));
        assert!(!script.contains("a=b") && !script.contains("evil") && !script.contains("Content-Length"));
        assert!(script.contains(&b64(b"abc")));
        assert!(script.contains("credentials:\"include\""));
    }

    #[test]
    fn a_check_page_is_told_from_a_real_one() {
        assert!(looks_like_check("Just a moment...", ""));
        assert!(looks_like_check(
            "novels.example",
            "Checking your browser before accessing the site"
        ));
        assert!(!looks_like_check(
            "Popular novels",
            "A list of novels and their latest chapters"
        ));
        assert!(probe_is_check(r#"{"title":"Attention Required!","text":""}"#));
        assert!(!probe_is_check(r#"{"title":"Home","text":"Welcome"}"#));
    }

    #[tokio::test]
    async fn the_guard_refuses_local_addresses_for_the_page() {
        assert!(guard_url("http://127.0.0.1/a").await.is_err());
        assert!(guard_url("http://192.168.1.5/").await.is_err());
        assert!(guard_url("ftp://novels.example/").await.is_err());
        assert!(guard_url("http://localhost/").await.is_err());
        assert!(guard_url("https://93.184.216.34/").await.is_ok());
    }
}
