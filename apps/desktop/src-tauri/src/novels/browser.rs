//! Browser mode windows (`docs/NOVELS_PLAN.md`, "Browser mode"): one hidden web view per host, labelled
//! `browser-<hash>`, with the check window's User-Agent and the shared cookie store. A plugin request runs in it as
//! `fetch()` and the page answers through the `yorin-browser-bridge` plugin's one command, for a one-shot token.
//! The same window passes checks that resolve by themselves (the site's own script runs; nothing is clicked or
//! solved) and downloads book files with the web view's own download handling.

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

use tauri::{webview::DownloadEvent, AppHandle, Manager, Runtime, WebviewUrl, WebviewWindow, WebviewWindowBuilder};
use tokio::sync::oneshot;
use yorin_net::{Net, NetError, Request, Response};
use yorin_novel::browser::{
    decode_result, guard_url, page_script, probe_is_check, probe_script, PageFetcher, Registry, IDLE_CLOSE,
    PAGE_TIMEOUT,
};

/// How long a check may take to pass by itself.
pub const SELF_PASS: Duration = Duration::from_secs(15);
/// A page that has not loaded after this long is given up on.
const LOAD_TIMEOUT: Duration = Duration::from_secs(30);

struct Download {
    dest: PathBuf,
    done: oneshot::Sender<Result<(), String>>,
}

struct HostWin {
    /// One request at a time per host.
    gate: tokio::sync::Mutex<()>,
    last_used: Mutex<Instant>,
    download: Arc<Mutex<Option<Download>>>,
    loaded: Arc<AtomicBool>,
}

pub struct WebFetcher<R: Runtime> {
    app: AppHandle<R>,
    net: Arc<Net>,
    registry: Arc<Registry>,
    hosts: Mutex<HashMap<String, Arc<HostWin>>>,
}

fn label_of(host: &str) -> String {
    format!(
        "browser-{}",
        &yorin_novel::sha256_hex(host.to_ascii_lowercase().as_bytes())[..12]
    )
}

fn host_of(url: &str) -> Option<String> {
    url::Url::parse(url).ok()?.host_str().map(str::to_ascii_lowercase)
}

fn origin_of(url: &str) -> Option<url::Url> {
    let u = url::Url::parse(url).ok()?;
    url::Url::parse(&format!(
        "{}://{}/",
        u.scheme(),
        u.host_str()?.to_string() + &u.port().map(|p| format!(":{p}")).unwrap_or_default()
    ))
    .ok()
}

impl<R: Runtime> WebFetcher<R> {
    pub fn new(app: AppHandle<R>, net: Arc<Net>, registry: Arc<Registry>) -> Arc<Self> {
        Arc::new(Self {
            app,
            net,
            registry,
            hosts: Mutex::new(HashMap::new()),
        })
    }

    fn host_win(&self, host: &str) -> Arc<HostWin> {
        self.hosts
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .entry(host.to_string())
            .or_insert_with(|| {
                Arc::new(HostWin {
                    gate: tokio::sync::Mutex::new(()),
                    last_used: Mutex::new(Instant::now()),
                    download: Arc::new(Mutex::new(None)),
                    loaded: Arc::new(AtomicBool::new(false)),
                })
            })
            .clone()
    }

    /// Closes a host's hidden window (after a check was solved, or when the switch goes off).
    pub fn close_host(&self, host: &str) {
        if let Some(w) = self.app.get_webview_window(&label_of(host)) {
            let _ = w.destroy();
        }
    }

    /// The host's hidden window, created on its origin when it is not open (waits for the first load).
    async fn window(&self, host: &str, hw: &Arc<HostWin>, at: url::Url) -> Result<WebviewWindow<R>, NetError> {
        let label = label_of(host);
        *hw.last_used.lock().unwrap_or_else(|e| e.into_inner()) = Instant::now();
        if let Some(w) = self.app.get_webview_window(&label) {
            return Ok(w);
        }
        hw.loaded.store(false, Ordering::SeqCst);
        let ua = self.net.user_agent_for(host);
        let loaded = hw.loaded.clone();
        let slot = hw.download.clone();
        let window = WebviewWindowBuilder::new(&self.app, &label, WebviewUrl::External(at))
            .title(format!("{host} (background)"))
            .visible(false)
            .user_agent(&ua)
            // Redirects and links stay on public addresses.
            .on_navigation(|url| yorin_net::guard::check_url(url).is_ok())
            .on_page_load(move |_, payload| {
                if matches!(payload.event(), tauri::webview::PageLoadEvent::Finished) {
                    loaded.store(true, Ordering::SeqCst);
                }
            })
            .on_download(move |_, event| match event {
                // Only the download this app asked for; a page cannot start another.
                DownloadEvent::Requested { url, destination } => {
                    if yorin_net::guard::check_url(&url).is_err() {
                        return false;
                    }
                    match slot.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
                        Some(d) => {
                            *destination = d.dest.clone();
                            true
                        }
                        None => false,
                    }
                }
                DownloadEvent::Finished { success, .. } => {
                    let taken = slot.lock().unwrap_or_else(|e| e.into_inner()).take();
                    if let Some(d) = taken {
                        let _ = d.done.send(if success {
                            Ok(())
                        } else {
                            Err("The download failed.".into())
                        });
                    }
                    true
                }
                _ => true,
            })
            .build()
            .map_err(|e| NetError::Network(e.to_string()))?;
        self.spawn_idle_close(host.to_string(), hw.clone());
        let started = Instant::now();
        while !hw.loaded.load(Ordering::SeqCst) && started.elapsed() < LOAD_TIMEOUT {
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        Ok(window)
    }

    fn spawn_idle_close(&self, host: String, hw: Arc<HostWin>) {
        let app = self.app.clone();
        tauri::async_runtime::spawn(async move {
            loop {
                tokio::time::sleep(Duration::from_secs(20)).await;
                let label = label_of(&host);
                let Some(w) = app.get_webview_window(&label) else { break };
                let idle = hw.last_used.lock().unwrap_or_else(|e| e.into_inner()).elapsed();
                let busy = hw.gate.try_lock().is_err();
                if !busy && idle >= IDLE_CLOSE {
                    let _ = w.destroy();
                    break;
                }
            }
        });
    }

    async fn ask(&self, window: &WebviewWindow<R>, script: impl FnOnce(&str) -> String) -> Result<String, NetError> {
        let (token, rx) = self
            .registry
            .begin()
            .ok_or_else(|| NetError::Network("No system randomness for the browser bridge.".into()))?;
        if let Err(e) = window.eval(script(&token)) {
            self.registry.cancel(&token);
            return Err(NetError::Network(e.to_string()));
        }
        match tokio::time::timeout(PAGE_TIMEOUT, rx).await {
            Ok(Ok(payload)) => Ok(payload),
            Ok(Err(_)) => Err(NetError::Network("The browser window closed.".into())),
            Err(_) => {
                self.registry.cancel(&token);
                Err(NetError::Timeout)
            }
        }
    }

    pub async fn fetch_page(&self, request: Request) -> Result<Response, NetError> {
        guard_url(&request.url).await?;
        let host = host_of(&request.url).ok_or_else(|| NetError::InvalidUrl(request.url.clone()))?;
        let origin = origin_of(&request.url).ok_or_else(|| NetError::InvalidUrl(request.url.clone()))?;
        let hw = self.host_win(&host);
        let _one_at_a_time = hw.gate.lock().await;
        let window = self.window(&host, &hw, origin).await?;
        let payload = self
            .ask(&window, |token| {
                page_script(token, &request, yorin_browser_bridge::COMMAND)
            })
            .await?;
        *hw.last_used.lock().unwrap_or_else(|e| e.into_inner()) = Instant::now();
        decode_result(&payload)
    }

    /// Checks that pass by themselves: loads `url` in the hidden web view and waits up to [`SELF_PASS`] for a page
    /// that is no longer a check (or a new cookie for the host). True when it passed: its cookies and User-Agent are
    /// kept for the host and the caller retries. Nothing is clicked, typed or solved here.
    pub async fn pass_check(&self, url: &str) -> bool {
        let Ok(at) = guard_url(url).await else { return false };
        let Some(host) = host_of(url) else { return false };
        let Some(site) = origin_of(url) else { return false };
        let hw = self.host_win(&host);
        let _one_at_a_time = hw.gate.lock().await;
        self.close_host(&host);
        // From the app's jar, not the web view (see `cookies`).
        let before: Vec<(String, String)> = self.net.jar.cookies_for(&site);
        let Ok(window) = self.window(&host, &hw, at).await else {
            return false;
        };
        let started = Instant::now();
        let mut passed = false;
        while started.elapsed() < SELF_PASS {
            tokio::time::sleep(Duration::from_millis(700)).await;
            if hw.loaded.load(Ordering::SeqCst) {
                let probe = tokio::time::timeout(
                    Duration::from_secs(3),
                    self.ask(&window, |token| probe_script(token, yorin_browser_bridge::COMMAND)),
                )
                .await;
                if let Ok(Ok(p)) = probe {
                    if !probe_is_check(&p) {
                        passed = true;
                        break;
                    }
                }
            }
            if hw.loaded.load(Ordering::SeqCst) && self.cookies(&host, &site).iter().any(|c| !before.contains(c)) {
                passed = true;
                break;
            }
        }
        if passed {
            // Let the site's script finish setting its cookie, then keep what the page has.
            tokio::time::sleep(Duration::from_millis(500)).await;
            let web: Vec<yorin_net::WebCookie> = window
                .cookies_for_url(site.clone())
                .unwrap_or_default()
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
            let ua = self.net.user_agent_for(&host);
            self.net.import_cookies(&site, &web, Some(&ua));
            let _ = self.net.jar.save();
            yorin_novel::trace::event(
                "check-imported",
                &[
                    ("via", "hidden".into()),
                    ("cookies", web.len().to_string()),
                    ("user_agent_stored", yorin_novel::trace::yn(!ua.is_empty())),
                ],
            );
        }
        yorin_novel::trace::event("hidden-check", &[("passed", yorin_novel::trace::yn(passed))]);
        let _ = window.destroy();
        passed
    }

    /// The web view's cookies for `site`. Only call it once the page has loaded: before the web view is registered
    /// with the event loop, the runtime's reply channel is dropped and `cookies_for_url` panics.
    fn cookies(&self, host: &str, site: &url::Url) -> Vec<(String, String)> {
        self.app
            .get_webview_window(&label_of(host))
            .and_then(|w| w.cookies_for_url(site.clone()).ok())
            .unwrap_or_default()
            .iter()
            .map(|c| (c.name().to_string(), c.value().to_string()))
            .collect()
    }

    /// Downloads `url` to `dest` with the web view's own download handling (its cookies and User-Agent): the page
    /// clicks a download link for it. `progress` gets the bytes so far; more than `cap` bytes stops it.
    pub async fn download(
        &self,
        url: &str,
        dest: PathBuf,
        cap: u64,
        cancel: &mut oneshot::Receiver<()>,
        progress: &(dyn Fn(u64) + Sync),
    ) -> Result<(), String> {
        let parsed = guard_url(url).await.map_err(|e| e.to_string())?;
        let host = host_of(url).ok_or("Invalid address.")?;
        let origin = origin_of(url).ok_or("Invalid address.")?;
        let hw = self.host_win(&host);
        let _one_at_a_time = hw.gate.lock().await;
        let window = self.window(&host, &hw, origin).await.map_err(|e| e.to_string())?;
        let (done_tx, mut done_rx) = oneshot::channel();
        *hw.download.lock().unwrap_or_else(|e| e.into_inner()) = Some(Download {
            dest: dest.clone(),
            done: done_tx,
        });
        // A same-origin link with `download` saves instead of navigating; another origin falls back to navigating,
        // which downloads anything a web view does not show itself.
        let target = serde_json::to_string(parsed.as_str()).unwrap_or_default();
        let script = format!(
            "(function(){{const a=document.createElement('a');a.href={target};a.download='';a.rel='noopener';\
             (document.body||document.documentElement).appendChild(a);a.click();a.remove();}})();"
        );
        window.eval(script).map_err(|e| e.to_string())?;
        let (mut last_size, mut last_change) = (0u64, Instant::now());
        let result = loop {
            tokio::select! {
                _ = &mut *cancel => break Err("Download cancelled.".to_string()),
                r = &mut done_rx => break r.unwrap_or_else(|_| Err("The download was interrupted.".into())),
                _ = tokio::time::sleep(Duration::from_millis(250)) => {
                    let size = std::fs::metadata(&dest).map(|m| m.len()).unwrap_or(0);
                    if size != last_size {
                        last_size = size;
                        last_change = Instant::now();
                        progress(size);
                    }
                    if size > cap {
                        break Err("too big".to_string());
                    }
                    if last_change.elapsed() > Duration::from_secs(90) {
                        break Err("The site stopped sending the file.".to_string());
                    }
                }
            }
        };
        *hw.download.lock().unwrap_or_else(|e| e.into_inner()) = None;
        if result.is_err() {
            // The only way to stop a download in the web view; the window is made again for the next request.
            let _ = window.destroy();
        }
        result
    }
}

/// The handle plugins' transport holds.
pub struct Fetcher<R: Runtime>(pub Arc<WebFetcher<R>>);

impl<R: Runtime> PageFetcher for Fetcher<R> {
    fn fetch(&self, request: Request) -> yorin_novel::BoxFuture<Result<Response, NetError>> {
        let this = self.0.clone();
        Box::pin(async move { this.fetch_page(request).await })
    }
}
