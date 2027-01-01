//! The challenge windows behind the source gate (`yorin_net::resilience`, contracts/fixtures/sources/resilience).
//!
//! A check is tried in a hidden web view first (up to 10 s, with the request's User-Agent); the visible sheet shows
//! only if the page still has a check. Either window closes itself as soon as a new `cf_clearance` for the host
//! arrives, and gives up after three page loads without one (a redirect loop). Cookies and the web view's
//! User-Agent go back to the shared HTTP client before the answer.

use std::{
    future::Future,
    pin::Pin,
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering},
        Arc, Weak,
    },
    time::{Duration, Instant},
};

use tauri::{AppHandle, Manager, Wry};
use yorin_net::{resilience, ChallengeSolver, Net, SolveOutcome, SolvePhase, WebCookie};

/// Page loads without a clearance before a window gives up (a redirect loop).
const LOOP_LOADS: u32 = 3;
/// How long the visible sheet may stay open.
const SHEET_TIMEOUT: Duration = Duration::from_secs(300);
const POLL: Duration = Duration::from_millis(400);

pub struct WindowSolver {
    app: AppHandle<Wry>,
    net: Weak<Net>,
}

impl WindowSolver {
    pub fn install(app: AppHandle<Wry>, net: &Arc<Net>) {
        net.set_solver(Arc::new(WindowSolver {
            app,
            net: Arc::downgrade(net),
        }));
    }
}

impl ChallengeSolver for WindowSolver {
    fn solve(
        &self,
        url: String,
        user_agent: String,
        phase: SolvePhase,
    ) -> Pin<Box<dyn Future<Output = SolveOutcome> + Send>> {
        let app = self.app.clone();
        let net = self.net.upgrade();
        Box::pin(async move {
            match net {
                Some(net) => run(&app, &net, &url, &user_agent, phase, false).await,
                None => SolveOutcome::Unsolved,
            }
        })
    }
}

fn web_cookies(w: &tauri::WebviewWindow<Wry>, site: &url::Url) -> Vec<WebCookie> {
    w.cookies_for_url(site.clone())
        .unwrap_or_default()
        .iter()
        .map(|c| WebCookie {
            name: c.name().to_string(),
            value: c.value().to_string(),
            domain: c.domain().map(String::from),
            path: c.path().map(String::from),
            secure: c.secure().unwrap_or(false),
            http_only: c.http_only().unwrap_or(false),
            expires: c.expires_datetime().map(|d| d.unix_timestamp()),
        })
        .collect()
}

fn unix_now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// One window for `url`'s site. `loose`: the user opened it themselves, so closing it with any cookie counts
/// (a check that is not Cloudflare's sets no `cf_clearance`).
pub async fn run(
    app: &AppHandle<Wry>,
    net: &Arc<Net>,
    url: &str,
    user_agent: &str,
    phase: SolvePhase,
    loose: bool,
) -> SolveOutcome {
    let Ok(parsed) = url::Url::parse(url) else {
        return SolveOutcome::Unsolved;
    };
    let host = parsed.host_str().unwrap_or_default().to_string();
    let Ok(site) = url::Url::parse(&format!("{}://{}/", parsed.scheme(), host)) else {
        return SolveOutcome::Unsolved;
    };
    let hidden = matches!(phase, SolvePhase::Hidden(_));
    let label = format!("challenge-{}", yorin_db::manga::now_ms());
    let loaded = Arc::new(AtomicBool::new(false));
    let loads = Arc::new(AtomicU32::new(0));
    let closed = Arc::new(AtomicBool::new(false));
    let (loaded_w, loads_w) = (loaded.clone(), loads.clone());
    let builder = tauri::WebviewWindowBuilder::new(app, &label, tauri::WebviewUrl::External(parsed.clone()))
        .title(format!("{host} · this window closes when the check passes"))
        .inner_size(980.0, 760.0)
        .visible(!hidden);
    // On Windows `focused(false)` shows a window built invisible, so focus is only ever asked for.
    let builder = if hidden { builder } else { builder.focused(true) };
    let built = builder
        .user_agent(user_agent)
        .on_page_load(move |_, payload| {
            if matches!(payload.event(), tauri::webview::PageLoadEvent::Finished) {
                loaded_w.store(true, Ordering::SeqCst);
                loads_w.fetch_add(1, Ordering::SeqCst);
            }
        })
        .build();
    let Ok(window) = built else {
        return SolveOutcome::Unsolved;
    };
    if hidden {
        let _ = window.hide();
    }
    let closed_w = closed.clone();
    let w = window.clone();
    window.on_window_event(move |event| {
        if let tauri::WindowEvent::CloseRequested { api, .. } = event {
            // The poll below reads the cookies one last time, then destroys the window.
            api.prevent_close();
            closed_w.store(true, Ordering::SeqCst);
            let _ = &w;
        }
    });
    // The clearance the app already holds, to tell a new one apart. From the app's jar, never from the new web
    // view: asking a web view for cookies before it is registered panics inside the runtime.
    let before: Option<String> = net
        .jar
        .cookies_for(&site)
        .into_iter()
        .find(|(n, _)| n == "cf_clearance")
        .map(|(_, v)| v);
    let limit = match phase {
        SolvePhase::Hidden(s) => Duration::from_secs(s),
        SolvePhase::Visible => SHEET_TIMEOUT,
    };
    let started = Instant::now();
    let finish = |w: &tauri::WebviewWindow<Wry>, cookies: &[WebCookie]| {
        net.import_cookies(&site, cookies, Some(user_agent));
        let _ = net.jar.save();
        let _ = w.destroy();
        // A host the plugins use: remember the solve and let its hidden web view start fresh.
        if let Some(novels) = app.try_state::<Arc<crate::novels::NovelsState>>() {
            novels.router().note_solved(&host);
            if let Some(web) = novels.web.get() {
                web.close_host(&host);
            }
        }
        yorin_novel::trace::event(
            "check-imported",
            &[
                ("via", (if hidden { "hidden" } else { "visible" }).into()),
                ("cookies", cookies.len().to_string()),
            ],
        );
    };
    let outcome = loop {
        tokio::time::sleep(POLL).await;
        let user_closed = closed.load(Ordering::SeqCst);
        if loaded.load(Ordering::SeqCst) || user_closed {
            let cookies = if loaded.load(Ordering::SeqCst) {
                web_cookies(&window, &site)
            } else {
                Vec::new()
            };
            if resilience::challenge_solved(&cookies, &host, before.as_deref(), unix_now()) {
                finish(&window, &cookies);
                break SolveOutcome::Cleared;
            }
            if user_closed {
                if loose && !cookies.is_empty() {
                    finish(&window, &cookies);
                    break SolveOutcome::Cleared;
                }
                let _ = window.destroy();
                break SolveOutcome::Dismissed;
            }
            if loads.load(Ordering::SeqCst) >= LOOP_LOADS {
                let _ = window.destroy();
                break SolveOutcome::Unsolved;
            }
        }
        if started.elapsed() >= limit {
            let _ = window.destroy();
            break SolveOutcome::Unsolved;
        }
    };
    outcome
}
