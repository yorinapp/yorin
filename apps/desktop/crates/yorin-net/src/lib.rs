//! Yorin networking (plan §2.4): one HTTP client for all source traffic, with
//!
//! - **one cookie jar** shared by every source and by the challenge window (cookies are attached and stored
//!   here, also on redirect hops, like the iOS `HTTPClient`, so the behaviour is explicit and testable);
//! - the **network guard** (`guard.rs`): URL check, a resolver that drops non-public addresses, and a check on
//!   every redirect hop, which is why redirects are followed by hand;
//! - **rate limits** (`ratelimit.rs`), acquired by the caller (the JS host knows which rule applies);
//! - browser-like **fetch metadata** (`fetch.rs`) and a per-host User-Agent recorded when the user passes a
//!   challenge in the visible challenge window (Cloudflare ties `cf_clearance` to the User-Agent).
//!
//! A Cloudflare challenge is never bypassed: it becomes [`NetError::Challenge`], the UI offers the challenge
//! window, the user completes it, its cookies are copied into this jar ([`Net::import_cookies`]) and the call
//! is retried.

pub mod fetch;
pub mod guard;
pub mod proxy;
pub mod ratelimit;
pub mod resilience;
pub mod user;

use std::{
    collections::HashMap,
    future::Future,
    path::{Path, PathBuf},
    pin::Pin,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, RwLock,
    },
    time::Duration,
};

use bytes::Bytes;
use cookie_store::{CookieStore, RawCookie};
pub use fetch::FetchKind;
pub use guard::{is_blocked_host, is_public_ip};
pub use ratelimit::{RateLimitRule, RateLimiter};
use url::Url;

/// Largest body a source response may have (the iOS `URLSessionMediaTransport` cap).
pub const MAX_BODY: usize = 20 * 1024 * 1024;
const MAX_REDIRECTS: usize = 10;
pub const DEFAULT_TIMEOUT: Duration = Duration::from_secs(30);
pub const MAX_TIMEOUT: Duration = Duration::from_secs(60);
/// The cap for a [`Request::patient`] one.
pub const PATIENT_TIMEOUT: Duration = Duration::from_secs(300);

/// The browser this app passes for. Safari-like on macOS (the challenge window is WKWebView), Chrome-like
/// elsewhere (WebView2 / WebKitGTK windows get the same string, so clearance cookies stay valid).
pub fn default_user_agent() -> &'static str {
    if cfg!(target_os = "macos") {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    } else if cfg!(target_os = "windows") {
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36"
    } else {
        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36"
    }
}

#[derive(Debug, thiserror::Error, Clone, PartialEq, Eq)]
pub enum NetError {
    #[error("Invalid URL: {0}")]
    InvalidUrl(String),
    /// The guard refused the target (local network, loopback, odd scheme).
    #[error("{0} is not reachable for sources (local or private address)")]
    Blocked(String),
    /// A bot check the app does not get past by itself. The user opens the challenge window.
    #[error("{host} is showing a Cloudflare check. Open it in the browser window to pass it.")]
    Challenge { host: String, url: String },
    /// A check the user dismissed (or that did not pass) less than 5 minutes ago: fails fast, no new window.
    #[error("{host} wants a site check. Open it in WebView to continue.")]
    ChallengeDismissed { host: String, url: String },
    /// The site refuses this network with its own block page; no check passes it.
    #[error("This site blocks the app on your network. Try DNS over HTTPS or another network.")]
    BlockedNetwork { host: String, url: String },
    /// 429 (or 503 with `Retry-After`): the host is paused for `seconds` more.
    #[error("Too many requests. Try again in {seconds} s.")]
    RateLimited { host: String, seconds: u64 },
    #[error("HTTP {status} from {host}")]
    Status { status: u16, host: String, url: String },
    #[error("The request timed out")]
    Timeout,
    #[error("The response is larger than 20 MB")]
    TooLarge,
    #[error("Too many redirects")]
    Redirects,
    #[error("{0}")]
    Network(String),
}

/// One request. Header names keep their case; lookups are case-insensitive.
#[derive(Debug, Clone)]
pub struct Request {
    pub url: String,
    pub method: String,
    pub headers: Vec<(String, String)>,
    pub body: Option<Vec<u8>>,
    pub fetch: Option<FetchKind>,
    /// The page the request is made from (Sec-Fetch-Site, Origin).
    pub initiator: Option<String>,
    /// The source's base URL, the default initiator.
    pub site: Option<String>,
    /// Cookies that override stored ones for this request and are stored for its host (keiyoushi `addCookie`).
    pub cookies: Vec<(String, String)>,
    pub follow_redirects: bool,
    pub timeout: Option<Duration>,
    /// Fail on a status outside 200–299.
    pub ensure_success: bool,
    /// Redirects followed at most (default 10).
    pub max_redirects: Option<usize>,
    /// When set, stored cookies are sent only to this host and its subdomains (a book file's site).
    pub cookie_scope: Option<String>,
    /// Slow work of a server of the user's (installing and converting an extension): `timeout` may reach
    /// [`PATIENT_TIMEOUT`].
    pub patient: bool,
}

impl Request {
    /// How long this request may take: what it asks for, within its cap.
    pub(crate) fn wait(&self) -> Duration {
        let cap = if self.patient { PATIENT_TIMEOUT } else { MAX_TIMEOUT };
        self.timeout.unwrap_or(DEFAULT_TIMEOUT).min(cap)
    }

    pub fn get(url: impl Into<String>) -> Self {
        Self {
            url: url.into(),
            method: "GET".into(),
            headers: vec![],
            body: None,
            fetch: None,
            initiator: None,
            site: None,
            cookies: vec![],
            follow_redirects: true,
            timeout: None,
            ensure_success: false,
            max_redirects: None,
            cookie_scope: None,
            patient: false,
        }
    }

    pub fn header(mut self, name: &str, value: &str) -> Self {
        self.headers.push((name.into(), value.into()));
        self
    }
}

#[derive(Debug, Clone)]
pub struct Response {
    pub status: u16,
    /// The final URL after redirects.
    pub url: String,
    /// Lower-cased names; repeated headers joined with ", " (Set-Cookie kept separately).
    pub headers: Vec<(String, String)>,
    pub set_cookie: Vec<String>,
    pub body: Bytes,
}

impl Response {
    pub fn header(&self, name: &str) -> Option<&str> {
        let name = name.to_ascii_lowercase();
        self.headers.iter().find(|(k, _)| *k == name).map(|(_, v)| v.as_str())
    }

    /// The body decoded with the declared charset, then UTF-8, then Latin-1 (never fails), as iOS does.
    pub fn text(&self) -> String {
        decode_text(&self.body, self.header("content-type"))
    }
}

pub fn decode_text(body: &[u8], content_type: Option<&str>) -> String {
    if let Some(label) = content_type.and_then(charset_of) {
        if let Some(enc) = encoding_rs::Encoding::for_label(label.as_bytes()) {
            let (text, _, had_errors) = enc.decode(body);
            if !had_errors || enc != encoding_rs::UTF_8 {
                return text.into_owned();
            }
        }
    }
    match std::str::from_utf8(body) {
        Ok(s) => s.to_string(),
        Err(_) => encoding_rs::WINDOWS_1252.decode(body).0.into_owned(),
    }
}

fn charset_of(content_type: &str) -> Option<String> {
    content_type.split(';').skip(1).find_map(|p| {
        let (k, v) = p.split_once('=')?;
        (k.trim().eq_ignore_ascii_case("charset")).then(|| v.trim().trim_matches('"').to_string())
    })
}

/// The iOS `CloudflareChallenge.isChallenge`: 403/503 with `cf-mitigated: challenge` or a Cloudflare server.
pub fn is_challenge(status: u16, headers: &[(String, String)]) -> bool {
    if status != 403 && status != 503 {
        return false;
    }
    let get = |n: &str| {
        headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(n))
            .map(|(_, v)| v.to_ascii_lowercase())
    };
    get("cf-mitigated").as_deref() == Some("challenge")
        || matches!(get("server").as_deref(), Some("cloudflare") | Some("cloudflare-nginx"))
}

/// Cloudflare's refusal page ("Sorry, you have been blocked", error 1020): a 403 from a Cloudflare server titled
/// "Attention Required!" like a check, but nothing passes it. Never with `cf-mitigated: challenge` or a check's marks
/// (iOS `CloudflareChallenge.isBlockPage`, `isBlockPage` in the novel runtime, contracts/fixtures/novels/cloudflare).
pub fn is_block_page(headers: &[(String, String)], body: &[u8]) -> bool {
    let mitigated = headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("cf-mitigated"))
        .map(|(_, v)| v.to_ascii_lowercase());
    if mitigated.as_deref() == Some("challenge") {
        return false;
    }
    let head = String::from_utf8_lossy(&body[..body.len().min(16384)]).to_lowercase();
    const CHECK: &[&str] = &["just a moment", "cf-chl", "challenge-platform", "turnstile"];
    const BLOCK: &[&str] = &[
        "sorry, you have been blocked",
        "you are unable to access",
        "cf-error-details",
        "error code: 1020",
        "access denied | ",
    ];
    !CHECK.iter().any(|m| head.contains(m)) && BLOCK.iter().any(|m| head.contains(m))
}

/// A cookie as the challenge window reports it.
#[derive(Debug, Clone)]
pub struct WebCookie {
    pub name: String,
    pub value: String,
    pub domain: Option<String>,
    pub path: Option<String>,
    pub secure: bool,
    pub http_only: bool,
    /// Unix seconds; `None` = session cookie.
    pub expires: Option<i64>,
}

/// The shared cookie jar, persisted as JSON in the app data folder.
pub struct Jar {
    store: Mutex<CookieStore>,
    path: Option<PathBuf>,
    dirty: AtomicBool,
}

impl Jar {
    pub fn in_memory() -> Self {
        Self {
            store: Mutex::new(CookieStore::default()),
            path: None,
            dirty: AtomicBool::new(false),
        }
    }

    /// Loads the jar at `path` (a missing or unreadable file starts empty).
    pub fn load(path: impl AsRef<Path>) -> Self {
        let path = path.as_ref().to_path_buf();
        let store = std::fs::File::open(&path)
            .ok()
            .and_then(|f| cookie_store::serde::json::load(std::io::BufReader::new(f)).ok())
            .unwrap_or_default();
        Self {
            store: Mutex::new(store),
            path: Some(path),
            dirty: AtomicBool::new(false),
        }
    }

    /// Writes the jar if it changed since the last save (atomically: temp file, then rename).
    pub fn save(&self) -> std::io::Result<()> {
        let Some(path) = &self.path else { return Ok(()) };
        if !self.dirty.swap(false, Ordering::AcqRel) {
            return Ok(());
        }
        let tmp = path.with_extension("tmp");
        {
            let mut file = std::io::BufWriter::new(std::fs::File::create(&tmp)?);
            let store = self.store.lock().unwrap_or_else(|e| e.into_inner());
            cookie_store::serde::json::save(&store, &mut file).map_err(std::io::Error::other)?;
        }
        std::fs::rename(tmp, path)
    }

    fn store_set_cookies(&self, url: &Url, set_cookie: &[String]) {
        if set_cookie.is_empty() {
            return;
        }
        let cookies: Vec<RawCookie<'static>> = set_cookie
            .iter()
            .filter_map(|s| RawCookie::parse(s.clone()).ok())
            .collect();
        let mut store = self.store.lock().unwrap_or_else(|e| e.into_inner());
        store.store_response_cookies(cookies.into_iter(), url);
        self.dirty.store(true, Ordering::Release);
    }

    fn store_pairs(&self, url: &Url, pairs: &[(String, String)]) {
        if pairs.is_empty() {
            return;
        }
        let mut store = self.store.lock().unwrap_or_else(|e| e.into_inner());
        for (name, value) in pairs {
            let mut c = RawCookie::new(name.clone(), value.clone());
            c.set_path("/");
            let _ = store.insert_raw(&c, url);
        }
        self.dirty.store(true, Ordering::Release);
    }

    /// The `Cookie` header for `url`: stored cookies, then `overrides` replacing same-named ones.
    pub fn header_for(&self, url: &Url, overrides: &[(String, String)]) -> Option<String> {
        let mut pairs = self.cookies_for(url);
        for (n, v) in overrides {
            match pairs.iter_mut().find(|(k, _)| k == n) {
                Some(p) => p.1 = v.clone(),
                None => pairs.push((n.clone(), v.clone())),
            }
        }
        (!pairs.is_empty()).then(|| {
            pairs
                .iter()
                .map(|(n, v)| format!("{n}={v}"))
                .collect::<Vec<_>>()
                .join("; ")
        })
    }

    /// Cookies stored for `url` (name → value) in a stable order: longer paths first (RFC 6265 §5.4), then by name.
    /// The store keeps them in hash maps, so its own order changes from run to run.
    pub fn cookies_for(&self, url: &Url) -> Vec<(String, String)> {
        let store = self.store.lock().unwrap_or_else(|e| e.into_inner());
        let mut found: Vec<(usize, String, String)> = store
            .matches(url)
            .into_iter()
            .map(|c| {
                (
                    String::from(c.path.clone()).len(),
                    c.name().to_string(),
                    c.value().to_string(),
                )
            })
            .collect();
        found.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        found.into_iter().map(|(_, n, v)| (n, v)).collect()
    }

    pub fn remove(&self, url: &Url, name: &str) {
        let mut store = self.store.lock().unwrap_or_else(|e| e.into_inner());
        let domain = url.host_str().unwrap_or_default().to_string();
        let found: Vec<(String, String)> = store
            .matches(url)
            .into_iter()
            .filter(|c| c.name() == name)
            .map(|c| {
                let d = match &c.domain {
                    cookie_store::CookieDomain::HostOnly(d) | cookie_store::CookieDomain::Suffix(d) => d.clone(),
                    _ => domain.clone(),
                };
                (d, String::from(c.path.clone()))
            })
            .collect();
        for (d, p) in found {
            store.remove(&d, &p, name);
        }
        self.dirty.store(true, Ordering::Release);
    }

    pub fn import(&self, url: &Url, cookies: &[WebCookie]) {
        let mut store = self.store.lock().unwrap_or_else(|e| e.into_inner());
        for wc in cookies {
            let mut c = RawCookie::new(wc.name.clone(), wc.value.clone());
            if let Some(d) = &wc.domain {
                c.set_domain(d.clone());
            }
            c.set_path(wc.path.clone().unwrap_or_else(|| "/".into()));
            c.set_secure(wc.secure);
            c.set_http_only(wc.http_only);
            if let Some(exp) = wc
                .expires
                .and_then(|e| cookie::time::OffsetDateTime::from_unix_timestamp(e).ok())
            {
                c.set_expires(exp);
            }
            let _ = store.insert_raw(&c, url);
        }
        self.dirty.store(true, Ordering::Release);
    }
}

/// The guarded client every source request goes through.
pub struct Net {
    http: reqwest::Client,
    pub jar: Arc<Jar>,
    /// User-Agent per host, recorded when the user passed a check in the challenge window.
    user_agents: RwLock<HashMap<String, String>>,
    pub default_user_agent: String,
    pub accept_language: String,
    flow: Mutex<Flow>,
    allow_local: AtomicBool,
    solver: RwLock<Option<Arc<dyn ChallengeSolver>>>,
    started: std::time::Instant,
    next_id: std::sync::atomic::AtomicU64,
}

/// Per-host challenge gate, rate-limit pause and the requests waiting on a solve.
#[derive(Default)]
struct Flow {
    gate: resilience::Gate,
    pause: resilience::RatePause,
    waiters: HashMap<String, tokio::sync::oneshot::Sender<bool>>,
}

/// How far a solve got.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SolveOutcome {
    /// A new `cf_clearance` for the host arrived and was imported into the jar.
    Cleared,
    /// The page still shows a check (or looped without a clearance).
    Unsolved,
    /// The user closed the sheet.
    Dismissed,
}

/// Which window a solve uses.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SolvePhase {
    /// A hidden web view for up to this many seconds.
    Hidden(u64),
    /// The visible sheet; closes itself when the clearance arrives.
    Visible,
}

/// The app's challenge windows (src-tauri). Cookies and the web view's User-Agent go back through
/// [`Net::import_cookies`] before it answers `Cleared`.
pub trait ChallengeSolver: Send + Sync {
    fn solve(
        &self,
        url: String,
        user_agent: String,
        phase: SolvePhase,
    ) -> Pin<Box<dyn Future<Output = SolveOutcome> + Send>>;
}

pub(crate) fn unix_now() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

/// Installs ring as rustls' provider (idempotent); for other reqwest clients in the app.
pub fn install_crypto_provider() {
    install_crypto();
}

fn install_crypto() {
    // reqwest is built without a default provider (as Tauri's updater does); ring it is. Ignore "already set".
    let _ = rustls::crypto::ring::default_provider().install_default();
}

impl Net {
    pub fn new(jar: Arc<Jar>) -> Result<Self, NetError> {
        install_crypto();
        let http = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .dns_resolver(Arc::new(guard::GuardedResolver))
            .no_proxy()
            .connect_timeout(Duration::from_secs(15))
            .pool_idle_timeout(Duration::from_secs(60))
            .build()
            .map_err(|e| NetError::Network(e.to_string()))?;
        Ok(Self {
            http,
            jar,
            user_agents: RwLock::new(HashMap::new()),
            default_user_agent: default_user_agent().to_string(),
            accept_language: "en-US,en;q=0.9".into(),
            flow: Mutex::new(Flow::default()),
            allow_local: AtomicBool::new(false),
            solver: RwLock::new(None),
            started: std::time::Instant::now(),
            next_id: std::sync::atomic::AtomicU64::new(1),
        })
    }

    /// Lets requests reach 127.0.0.1 (integration tests with a local server only; never called by the app).
    #[doc(hidden)]
    pub fn allow_local_for_tests(&self) {
        self.allow_local.store(true, Ordering::Relaxed);
    }

    /// Installs the challenge windows; without one a check is returned as [`NetError::Challenge`] for the UI.
    pub fn set_solver(&self, solver: Arc<dyn ChallengeSolver>) {
        if let Ok(mut s) = self.solver.write() {
            *s = Some(solver);
        }
    }

    fn now(&self) -> f64 {
        self.started.elapsed().as_secs_f64()
    }

    fn unix_now() -> f64 {
        unix_now()
    }

    /// Seconds a host is paused for after a 429, if it is.
    pub fn paused_for(&self, host: &str) -> Option<u64> {
        let t = self.now();
        self.flow.lock().ok()?.pause.remaining(host, t)
    }

    /// The user's own web view cleared the check for `host`: waiting requests go on, a cooldown ends.
    pub fn challenge_cleared(&self, host: &str) {
        let t = self.now();
        let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
        let ans = f.gate.cleared(host, t);
        Self::wake(&mut f, &ans);
    }

    /// The user opened the check on purpose: no cooldown for it.
    pub fn challenge_reset(&self, host: &str) {
        if let Ok(mut f) = self.flow.lock() {
            f.gate.reset(host);
        }
    }

    fn wake(f: &mut Flow, ans: &resilience::GateAnswer) {
        use resilience::GateAnswer as G;
        let (ids, ok) = match ans {
            G::Retry { ids } => (ids, true),
            G::FailQueued { ids, .. } => (ids, false),
            _ => return,
        };
        for id in ids {
            if let Some(tx) = f.waiters.remove(id) {
                let _ = tx.send(ok);
            }
        }
    }

    /// Runs `attempt` under the host's rate-limit pause and challenge gate (resilience contract): requests wait
    /// while a check is solved, fail fast in a cooldown or a pause, and downloads retry once after a pause.
    async fn guarded<T, F, Fut>(&self, req: Request, kind: resilience::RequestKind, attempt: F) -> Result<T, NetError>
    where
        F: Fn(Request) -> Fut,
        Fut: Future<Output = Result<T, NetError>>,
    {
        use resilience::{GateAnswer as G, PauseAnswer as P};
        let host = Url::parse(&req.url)
            .ok()
            .and_then(|u| u.host_str().map(str::to_ascii_lowercase))
            .unwrap_or_default();
        let id = format!("r{}", self.next_id.fetch_add(1, Ordering::Relaxed));
        let mut retried = false;
        let mut tries = 1u32;
        // Enough laps for: pause, solve, retry, one download retry.
        for _ in 0..8 {
            enum Gate {
                Go,
                Sleep(f64),
                Paused(u64),
                Wait(tokio::sync::oneshot::Receiver<bool>),
                Fail,
            }
            let step = {
                let t = self.now();
                let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
                match f.pause.request(&host, kind, t) {
                    P::Send => match f.gate.request(&host, &id, t) {
                        G::Send => Gate::Go,
                        G::Wait => {
                            let (tx, rx) = tokio::sync::oneshot::channel();
                            f.waiters.insert(id.clone(), tx);
                            Gate::Wait(rx)
                        }
                        _ => Gate::Fail,
                    },
                    P::WaitUntil { until } => Gate::Sleep((until - t).max(0.0)),
                    _ => Gate::Paused(f.pause.remaining(&host, t).unwrap_or(1)),
                }
            };
            match step {
                Gate::Sleep(secs) => {
                    tokio::time::sleep(Duration::from_secs_f64(secs)).await;
                    continue;
                }
                Gate::Paused(seconds) => return Err(NetError::RateLimited { host, seconds }),
                Gate::Fail => {
                    return Err(NetError::ChallengeDismissed {
                        url: format!("https://{host}/"),
                        host,
                    })
                }
                Gate::Wait(rx) => {
                    if rx.await.unwrap_or(false) {
                        retried = true;
                        continue;
                    }
                    return Err(NetError::ChallengeDismissed {
                        url: format!("https://{host}/"),
                        host,
                    });
                }
                Gate::Go => {}
            }
            match attempt(req.clone()).await {
                Err(NetError::RateLimited { seconds, .. })
                    if kind == resilience::RequestKind::Download
                        && tries <= resilience::DOWNLOAD_RETRIES_AFTER_PAUSE =>
                {
                    tries += 1;
                    tokio::time::sleep(Duration::from_secs(seconds)).await;
                }
                Err(NetError::Challenge { host: h, url }) => {
                    let solver = self.solver.read().ok().and_then(|s| s.clone());
                    let solver = solver.filter(|_| !is_media_request(&req));
                    let Some(solver) = solver else {
                        return Err(NetError::Challenge { host: h, url });
                    };
                    let ans = {
                        let t = self.now();
                        let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
                        let ans = f.gate.challenge(&host, &id, retried, t);
                        Self::wake(&mut f, &ans);
                        if matches!(ans, G::Wait) {
                            let (tx, rx) = tokio::sync::oneshot::channel();
                            f.waiters.insert(id.clone(), tx);
                            Err(rx)
                        } else {
                            Ok(ans)
                        }
                    };
                    match ans {
                        Err(rx) => {
                            if rx.await.unwrap_or(false) {
                                retried = true;
                                continue;
                            }
                            return Err(NetError::ChallengeDismissed { host: h, url });
                        }
                        Ok(G::StartHidden) => {
                            let ua = self.user_agent_for(&host);
                            let out = solver
                                .solve(
                                    url.clone(),
                                    ua.clone(),
                                    SolvePhase::Hidden(resilience::HIDDEN_ATTEMPT_SECONDS as u64),
                                )
                                .await;
                            // The visible window never opens by itself: background work (library updates, Home
                            // shelves, suggestions) kept popping it up. The request fails with the check, the screen
                            // shows its "Open check" banner, and the host cools down so nothing else retries it.
                            if out != SolveOutcome::Cleared {
                                let t = self.now();
                                self.flow
                                    .lock()
                                    .unwrap_or_else(|e| e.into_inner())
                                    .gate
                                    .show_sheet_now(&host, t);
                            }
                            let t = self.now();
                            let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
                            if out == SolveOutcome::Cleared {
                                let ans = f.gate.cleared(&host, t);
                                Self::wake(&mut f, &ans);
                                retried = true;
                                continue;
                            }
                            let ans = f.gate.dismissed(&host, t);
                            Self::wake(&mut f, &ans);
                            return Err(NetError::ChallengeDismissed { host: h, url });
                        }
                        // A retried request met the check again: the clearance does not replay. The cooldown has
                        // begun; this caller still gets the check itself (the novel runtime switches to browser mode).
                        Ok(_) => return Err(NetError::Challenge { host: h, url }),
                    }
                }
                other => return other,
            }
        }
        Err(NetError::Network("The site kept asking for a check.".into()))
    }

    /// Runs `attempt` for a site whose requests another process makes (the Yorin server's extension host) under the
    /// same host gate: a check opens the hidden window, then the sheet; the attempt runs again once it is solved.
    /// `attempt` answers [`NetError::Challenge`] (see [`Net::judge_remote`]) when the site showed a check.
    pub async fn guard_site<T, F, Fut>(&self, site_url: &str, attempt: F) -> Result<T, NetError>
    where
        F: Fn() -> Fut,
        Fut: Future<Output = Result<T, NetError>>,
    {
        self.guarded(Request::get(site_url), resilience::RequestKind::Browse, |_| attempt())
            .await
    }

    /// What a site's answer, seen second hand (status, key headers, a body snippet), means: a check, a block page,
    /// a rate limit (the host is paused) or nothing special. `cloudflare` is the other side's own verdict.
    pub fn judge_remote(
        &self,
        site_url: &str,
        status: u16,
        headers: &[(String, String)],
        body: &[u8],
        cloudflare: bool,
    ) -> Result<(), NetError> {
        use resilience::Outcome;
        let host = Url::parse(site_url)
            .ok()
            .and_then(|u| u.host_str().map(str::to_ascii_lowercase))
            .unwrap_or_default();
        let mut outcome = resilience::classify(status, headers, body, Self::unix_now());
        if cloudflare && matches!(status, 403 | 503) && matches!(outcome, Outcome::Ok | Outcome::HttpError { .. }) {
            outcome = Outcome::Challenge;
        }
        match outcome {
            Outcome::Challenge => Err(NetError::Challenge {
                host,
                url: site_url.to_string(),
            }),
            Outcome::Blocked => Err(NetError::BlockedNetwork {
                host,
                url: site_url.to_string(),
            }),
            Outcome::RateLimited { .. } => {
                let t = self.now();
                let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
                f.pause.response(&host, resilience::RequestKind::Browse, 1, &outcome, t);
                let seconds = f.pause.remaining(&host, t).unwrap_or(1);
                Err(NetError::RateLimited { host, seconds })
            }
            Outcome::Ok | Outcome::HttpError { .. } => Ok(()),
        }
    }

    pub fn user_agent_for(&self, host: &str) -> String {
        self.user_agents
            .read()
            .ok()
            .and_then(|m| m.get(host).cloned())
            .unwrap_or_else(|| self.default_user_agent.clone())
    }

    /// After the user passed a check in the challenge window: keep its cookies and User-Agent for the host.
    pub fn import_cookies(&self, url: &Url, cookies: &[WebCookie], user_agent: Option<&str>) {
        self.jar.import(url, cookies);
        if let (Some(ua), Some(host)) = (user_agent, url.host_str()) {
            if let Ok(mut m) = self.user_agents.write() {
                m.insert(host.to_string(), ua.to_string());
            }
        }
    }

    /// Sends `req`, following redirects by hand (guard check, cookies stored and re-attached on every hop).
    pub async fn send(&self, req: Request) -> Result<Response, NetError> {
        self.guarded(req, resilience::RequestKind::Browse, |r| self.send_once(r))
            .await
    }

    async fn send_once(&self, req: Request) -> Result<Response, NetError> {
        let mut ex = self.exchange(&req, false).await?;
        let bytes = read_capped(&mut ex.resp).await?;
        self.judge(&ex, &req, Some(&bytes))?;
        Ok(Response {
            status: ex.status,
            url: ex.url.to_string(),
            headers: ex.headers,
            set_cookie: ex.set_cookie,
            body: bytes,
        })
    }

    /// Like [`Net::send`] but the body is streamed (downloads of any size): no 20 MB cap and no whole-request
    /// timeout; each chunk must arrive within [`STREAM_IDLE_TIMEOUT`].
    pub async fn open(&self, req: Request) -> Result<Streaming, NetError> {
        self.guarded(req, resilience::RequestKind::Download, |r| self.open_once(r))
            .await
    }

    async fn open_once(&self, req: Request) -> Result<Streaming, NetError> {
        let mut ex = self.exchange(&req, true).await?;
        // An error page may be a check or a block page: its first chunk tells, and is kept for the reader.
        let mut first = None;
        if peeks_body(ex.status, &ex.headers) {
            first = tokio::time::timeout(STREAM_IDLE_TIMEOUT, ex.resp.chunk())
                .await
                .map_err(|_| NetError::Timeout)?
                .map_err(map_reqwest)?;
        }
        self.judge(&ex, &req, first.as_deref())?;
        Ok(Streaming {
            status: ex.status,
            url: ex.url.to_string(),
            headers: ex.headers,
            resp: ex.resp,
            first,
        })
    }

    async fn exchange(&self, req: &Request, streaming: bool) -> Result<Exchange, NetError> {
        let mut url = Url::parse(&req.url).map_err(|_| NetError::InvalidUrl(req.url.clone()))?;
        let site = req.site.as_deref().and_then(|s| Url::parse(s).ok());
        let initiator = req.initiator.as_deref().and_then(|s| Url::parse(s).ok());
        let timeout = req.wait();
        if let Some(host) = url.host_str() {
            if !req.cookies.is_empty() {
                let _ = host;
                self.jar.store_pairs(&url, &req.cookies);
            }
        }
        let mut method = req.method.to_ascii_uppercase();
        let mut body = req.body.clone();
        let mut overrides = req.cookies.clone();
        let max_redirects = req.max_redirects.unwrap_or(MAX_REDIRECTS);
        let first_origin = url.origin();
        for _ in 0..=max_redirects {
            if !self.allow_local.load(Ordering::Relaxed) {
                guard::check_url(&url)?;
            }
            let mut headers = req.headers.clone();
            // `Authorization` belongs to the origin it was meant for, never to a redirect target elsewhere.
            if url.origin() != first_origin {
                headers.retain(|(k, _)| !k.eq_ignore_ascii_case("authorization"));
            }
            if let Some(kind) = req.fetch {
                fetch::apply(
                    kind,
                    &mut headers,
                    &url,
                    &method,
                    initiator.as_ref(),
                    site.as_ref(),
                    &self.accept_language,
                );
            }
            let host = url.host_str().unwrap_or_default().to_string();
            let mut rb = self.http.request(
                reqwest::Method::from_bytes(method.as_bytes()).map_err(|_| NetError::InvalidUrl(method.clone()))?,
                url.clone(),
            );
            // A host whose browser check the user passed keeps that window's User-Agent: the clearance cookie is
            // tied to it, so a caller's own User-Agent header would only bring the check back.
            let solved_ua = self.user_agents.read().ok().and_then(|m| m.get(&host).cloned());
            let mut has_ua = false;
            for (k, v) in &headers {
                if k.eq_ignore_ascii_case("cookie") {
                    continue;
                }
                if k.eq_ignore_ascii_case("user-agent") {
                    if solved_ua.is_some() {
                        continue;
                    }
                    has_ua = true;
                }
                rb = rb.header(k.as_str(), v.as_str());
            }
            if let Some(ua) = &solved_ua {
                rb = rb.header("User-Agent", ua.as_str());
            } else if !has_ua {
                rb = rb.header("User-Agent", self.user_agent_for(&host));
            }
            let explicit_cookie = headers
                .iter()
                .find(|(k, _)| k.eq_ignore_ascii_case("cookie"))
                .map(|(_, v)| v.clone());
            let jar_cookie = if cookie_allowed(req.cookie_scope.as_deref(), &host) {
                self.jar.header_for(&url, &overrides)
            } else {
                None
            };
            let cookie = match (explicit_cookie, jar_cookie) {
                (Some(a), Some(b)) => Some(format!("{b}; {a}")),
                (a, b) => a.or(b),
            };
            if let Some(c) = cookie {
                rb = rb.header("Cookie", c);
            }
            if let Some(b) = &body {
                rb = rb.body(b.clone());
            }
            let resp = if streaming {
                tokio::time::timeout(timeout, rb.send())
                    .await
                    .map_err(|_| NetError::Timeout)?
                    .map_err(map_reqwest)?
            } else {
                rb.timeout(timeout).send().await.map_err(map_reqwest)?
            };
            let status = resp.status().as_u16();
            let mut headers_out: Vec<(String, String)> = Vec::new();
            let mut set_cookie = Vec::new();
            for (k, v) in resp.headers() {
                let name = k.as_str().to_ascii_lowercase();
                let value = String::from_utf8_lossy(v.as_bytes()).into_owned();
                if name == "set-cookie" {
                    set_cookie.push(value);
                    continue;
                }
                match headers_out.iter_mut().find(|(n, _)| *n == name) {
                    Some(h) => {
                        h.1.push_str(", ");
                        h.1.push_str(&value);
                    }
                    None => headers_out.push((name, value)),
                }
            }
            self.jar.store_set_cookies(&url, &set_cookie);
            let location = headers_out
                .iter()
                .find(|(k, _)| k == "location")
                .map(|(_, v)| v.clone());
            if req.follow_redirects && matches!(status, 301 | 302 | 303 | 307 | 308) {
                if let Some(loc) = location {
                    let next = url.join(&loc).map_err(|_| NetError::InvalidUrl(loc.clone()))?;
                    if status == 303 || ((status == 301 || status == 302) && method == "POST") {
                        method = "GET".into();
                        body = None;
                    }
                    // Overrides were for the first host only (iOS re-prepares the redirect from the jar).
                    if next.host_str() != url.host_str() {
                        overrides.clear();
                    }
                    url = next;
                    continue;
                }
            }
            return Ok(Exchange {
                resp,
                status,
                url,
                host,
                headers: headers_out,
                set_cookie,
            });
        }
        Err(NetError::Redirects)
    }
}

/// Whether stored cookies may go to `host` under `scope` (none: anywhere): the scope host or a subdomain of it.
/// Whether stored cookies may go to `host` under a request's `cookie_scope` (its host or a subdomain; no scope = any).
pub fn cookie_allowed(scope: Option<&str>, host: &str) -> bool {
    let Some(scope) = scope else { return true };
    let (scope, host) = (scope.to_ascii_lowercase(), host.to_ascii_lowercase());
    host == scope || host.ends_with(&format!(".{scope}"))
}

struct Exchange {
    resp: reqwest::Response,
    status: u16,
    url: Url,
    host: String,
    headers: Vec<(String, String)>,
    set_cookie: Vec<String>,
}

impl Net {
    /// What the response means (resilience contract `classify`): a check, a block page, a rate limit (the host is
    /// paused) or a plain status.
    fn judge(&self, ex: &Exchange, req: &Request, body: Option<&[u8]>) -> Result<(), NetError> {
        use resilience::Outcome;
        let outcome = resilience::classify(ex.status, &ex.headers, body.unwrap_or(&[]), Self::unix_now());
        match outcome {
            Outcome::Challenge => {
                return Err(NetError::Challenge {
                    host: ex.host.clone(),
                    url: ex.url.to_string(),
                })
            }
            Outcome::Blocked => {
                return Err(NetError::BlockedNetwork {
                    host: ex.host.clone(),
                    url: ex.url.to_string(),
                })
            }
            Outcome::RateLimited { .. } => {
                let t = self.now();
                let mut f = self.flow.lock().unwrap_or_else(|e| e.into_inner());
                f.pause
                    .response(&ex.host, resilience::RequestKind::Browse, 1, &outcome, t);
                let seconds = f.pause.remaining(&ex.host, t).unwrap_or(1);
                return Err(NetError::RateLimited {
                    host: ex.host.clone(),
                    seconds,
                });
            }
            Outcome::Ok | Outcome::HttpError { .. } => {}
        }
        if req.ensure_success && !(200..300).contains(&ex.status) {
            return Err(NetError::Status {
                status: ex.status,
                host: ex.host.clone(),
                url: ex.url.to_string(),
            });
        }
        Ok(())
    }
}

/// A streamed response's first chunk is read ahead only for a possible check or block page: 403, 429 or 503 with
/// `text/html` or no content type. Media, JSON and everything else streams untouched.
pub(crate) fn peeks_body(status: u16, headers: &[(String, String)]) -> bool {
    if !matches!(status, 403 | 429 | 503) {
        return false;
    }
    match headers.iter().find(|(k, _)| k.eq_ignore_ascii_case("content-type")) {
        None => true,
        Some((_, v)) => v.to_ascii_lowercase().contains("text/html"),
    }
}

/// Segment, Range and media requests (player, torrent, HLS) never open a challenge window: they fail with the
/// classified error and the player shows it.
pub(crate) fn is_media_request(req: &Request) -> bool {
    let h = |n: &str| {
        req.headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(n))
            .map(|(_, v)| v.to_ascii_lowercase())
    };
    if h("range").is_some() {
        return true;
    }
    if h("accept").is_some_and(|a| a.starts_with("video/") || a.starts_with("audio/")) {
        return true;
    }
    let path = Url::parse(&req.url)
        .map(|u| u.path().to_ascii_lowercase())
        .unwrap_or_default();
    [
        ".m3u8", ".mpd", ".ts", ".m4s", ".mp4", ".mkv", ".webm", ".mp3", ".m4a", ".aac", ".flac",
    ]
    .iter()
    .any(|e| path.ends_with(e))
}

/// How long a streamed body may stall before the download fails (and is retried or resumed).
pub const STREAM_IDLE_TIMEOUT: Duration = Duration::from_secs(30);

/// A response whose body is read chunk by chunk ([`Net::open`]).
pub struct Streaming {
    pub status: u16,
    /// The final URL after redirects.
    pub url: String,
    /// Lower-cased names, as in [`Response::headers`].
    pub headers: Vec<(String, String)>,
    resp: reqwest::Response,
    /// A chunk read ahead (to tell a block page from a check), returned first by [`Streaming::chunk`].
    first: Option<Bytes>,
}

impl Streaming {
    pub fn header(&self, name: &str) -> Option<&str> {
        let name = name.to_ascii_lowercase();
        self.headers.iter().find(|(k, _)| *k == name).map(|(_, v)| v.as_str())
    }

    /// The next chunk, or `None` at the end.
    pub async fn chunk(&mut self) -> Result<Option<Bytes>, NetError> {
        if let Some(first) = self.first.take() {
            return Ok(Some(first));
        }
        tokio::time::timeout(STREAM_IDLE_TIMEOUT, self.resp.chunk())
            .await
            .map_err(|_| NetError::Timeout)?
            .map_err(map_reqwest)
    }
}

async fn read_capped(resp: &mut reqwest::Response) -> Result<Bytes, NetError> {
    if resp.content_length().is_some_and(|n| n as usize > MAX_BODY) {
        return Err(NetError::TooLarge);
    }
    let mut out = bytes::BytesMut::new();
    while let Some(chunk) = resp.chunk().await.map_err(map_reqwest)? {
        if out.len() + chunk.len() > MAX_BODY {
            return Err(NetError::TooLarge);
        }
        out.extend_from_slice(&chunk);
    }
    Ok(out.freeze())
}

fn map_reqwest(e: reqwest::Error) -> NetError {
    if e.is_timeout() {
        return NetError::Timeout;
    }
    // Surface the guard's refusal instead of a generic connect error.
    let mut source: Option<&dyn std::error::Error> = Some(&e);
    while let Some(s) = source {
        if let Some(n) = s.downcast_ref::<NetError>() {
            return n.clone();
        }
        source = s.source();
    }
    let mut msg = e.to_string();
    if let Some(s) = std::error::Error::source(&e) {
        msg = format!("{msg}: {s}");
    }
    NetError::Network(msg)
}

#[cfg(test)]
mod scope_tests {
    use super::cookie_allowed;

    #[test]
    fn cookies_stay_on_the_scope_host_and_its_subdomains() {
        assert!(cookie_allowed(None, "anything.example"));
        assert!(cookie_allowed(Some("novels.example"), "novels.example"));
        assert!(cookie_allowed(Some("novels.example"), "cdn.novels.example"));
        assert!(!cookie_allowed(Some("novels.example"), "files.example.org"));
        assert!(!cookie_allowed(Some("novels.example"), "evilnovels.example"));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn challenge_detection() {
        let h = |k: &str, v: &str| vec![(k.to_string(), v.to_string())];
        assert!(is_challenge(403, &h("cf-mitigated", "challenge")));
        assert!(is_challenge(503, &h("Server", "cloudflare")));
        assert!(!is_challenge(200, &h("server", "cloudflare")));
        assert!(!is_challenge(403, &h("server", "nginx")));
    }

    /// contracts/fixtures/novels/cloudflare/check-cases.json: a block page is never a challenge to open.
    #[test]
    fn cloudflare_check_cases() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/novels/cloudflare/check-cases.json"
        );
        let fixture: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for case in fixture["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let status = case["status"].as_u64().unwrap() as u16;
            let headers: Vec<(String, String)> = case["headers"]
                .as_object()
                .unwrap()
                .iter()
                .map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string()))
                .collect();
            let body = case["body"].as_str().unwrap().as_bytes();
            let expected = case["expected"].as_str().unwrap();
            // A 520–527 (the site is down) is a plain error even though its page carries `cf-error-details`.
            let down = (520..=527).contains(&status);
            assert_eq!(is_block_page(&headers, body) && !down, expected == "blocked", "{name}");
            let challenge = is_challenge(status, &headers) && !is_block_page(&headers, body);
            assert_eq!(challenge, expected == "challenge", "{name}");
        }
    }

    #[test]
    fn decodes_declared_charset() {
        let latin = [0x63, 0x61, 0x66, 0xe9];
        assert_eq!(decode_text(&latin, Some("text/html; charset=ISO-8859-1")), "café");
        assert_eq!(decode_text("café".as_bytes(), Some("text/html")), "café");
        assert_eq!(decode_text(&latin, None), "café");
    }

    #[test]
    fn jar_overrides_and_import() {
        let jar = Jar::in_memory();
        let url = Url::parse("https://example.org/x").unwrap();
        jar.store_set_cookies(&url, &["a=1; Path=/".into(), "b=2; Path=/".into()]);
        assert_eq!(jar.header_for(&url, &[("b".into(), "3".into())]).unwrap(), "a=1; b=3");
        jar.import(
            &url,
            &[WebCookie {
                name: "cf_clearance".into(),
                value: "ok".into(),
                domain: Some(".example.org".into()),
                path: Some("/".into()),
                secure: true,
                http_only: true,
                expires: None,
            }],
        );
        let sub = Url::parse("https://www.example.org/").unwrap();
        assert!(jar.cookies_for(&sub).iter().any(|(n, _)| n == "cf_clearance"));
        jar.remove(&url, "cf_clearance");
        assert!(!jar.cookies_for(&url).iter().any(|(n, _)| n == "cf_clearance"));
    }

    #[tokio::test]
    async fn guard_refuses_loopback_before_connecting() {
        let net = Net::new(Arc::new(Jar::in_memory())).unwrap();
        let err = net.send(Request::get("http://127.0.0.1:9/")).await.unwrap_err();
        assert!(matches!(err, NetError::Blocked(_)), "{err:?}");
        let err = net.send(Request::get("http://localhost:9/")).await.unwrap_err();
        assert!(matches!(err, NetError::Blocked(_)), "{err:?}");
    }
}

#[cfg(test)]
mod patient_tests {
    use super::*;

    #[test]
    fn only_a_patient_request_waits_past_a_minute() {
        let mut req = Request::get("http://127.0.0.1/mihon/call");
        req.timeout = Some(PATIENT_TIMEOUT);
        assert_eq!(req.wait(), MAX_TIMEOUT);
        req.patient = true;
        assert_eq!(req.wait(), PATIENT_TIMEOUT);
    }
}
