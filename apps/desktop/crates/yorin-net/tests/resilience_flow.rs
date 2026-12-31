//! The gate end to end against a local test server (invented host names never leave the machine): a mock solver
//! stands in for the app's windows. Hidden solve, a check that never clears, media requests, streaming peeks.

use std::{
    sync::{
        atomic::{AtomicU32, Ordering},
        Arc,
    },
    time::Duration,
};

use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpListener,
};
use yorin_net::{ChallengeSolver, Jar, Net, NetError, Request, SolveOutcome, SolvePhase, WebCookie};

/// Answers 403 `cf-mitigated: challenge` until the request carries `cf_clearance`, then 200.
/// `/media` answers 403 video/mp4 with a check-looking body; `/ratelimit` 429.
async fn serve() -> (u16, Arc<AtomicU32>) {
    let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = l.local_addr().unwrap().port();
    let hits = Arc::new(AtomicU32::new(0));
    let h = hits.clone();
    tokio::spawn(async move {
        loop {
            let (mut sock, _) = l.accept().await.unwrap();
            let h = h.clone();
            tokio::spawn(async move {
                let mut buf = vec![0u8; 8192];
                let n = sock.read(&mut buf).await.unwrap_or(0);
                let req = String::from_utf8_lossy(&buf[..n]).to_lowercase();
                h.fetch_add(1, Ordering::SeqCst);
                let (status, extra, body) = if req.starts_with("get /media") {
                    ("403 Forbidden", "content-type: video/mp4\r\n", "just a moment")
                } else if req.starts_with("get /ratelimit") {
                    (
                        "429 Too Many Requests",
                        "retry-after: 7\r\ncontent-type: text/plain\r\n",
                        "slow down",
                    )
                } else if req.contains("cf_clearance=ok") {
                    ("200 OK", "content-type: text/plain\r\n", "hello")
                } else {
                    (
                        "403 Forbidden",
                        "cf-mitigated: challenge\r\ncontent-type: text/html\r\n",
                        "<title>Just a moment...</title>",
                    )
                };
                let out = format!(
                    "HTTP/1.1 {status}\r\n{extra}content-length: {}\r\nconnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = sock.write_all(out.as_bytes()).await;
            });
        }
    });
    (port, hits)
}

struct Mock {
    net: Arc<Net>,
    hidden_clears: bool,
    visible: SolveOutcome,
    hidden_calls: AtomicU32,
    visible_calls: AtomicU32,
}

impl ChallengeSolver for Mock {
    fn solve(
        &self,
        url: String,
        ua: String,
        phase: SolvePhase,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = SolveOutcome> + Send>> {
        let clears = match phase {
            SolvePhase::Hidden(_) => {
                self.hidden_calls.fetch_add(1, Ordering::SeqCst);
                self.hidden_clears
            }
            SolvePhase::Visible => {
                self.visible_calls.fetch_add(1, Ordering::SeqCst);
                self.visible == SolveOutcome::Cleared
            }
        };
        let out = match phase {
            SolvePhase::Hidden(_) if !clears => SolveOutcome::Unsolved,
            SolvePhase::Hidden(_) => SolveOutcome::Cleared,
            SolvePhase::Visible => self.visible,
        };
        let net = self.net.clone();
        Box::pin(async move {
            tokio::time::sleep(Duration::from_millis(50)).await;
            if clears {
                let site = url::Url::parse(&url).unwrap();
                net.import_cookies(
                    &site,
                    &[WebCookie {
                        name: "cf_clearance".into(),
                        value: "ok".into(),
                        domain: None,
                        path: Some("/".into()),
                        secure: false,
                        http_only: false,
                        expires: None,
                    }],
                    Some(&ua),
                );
            }
            out
        })
    }
}

fn net_with(hidden_clears: bool, visible: SolveOutcome) -> (Arc<Net>, Arc<Mock>) {
    let net = Arc::new(Net::new(Arc::new(Jar::in_memory())).unwrap());
    net.allow_local_for_tests();
    let mock = Arc::new(Mock {
        net: net.clone(),
        hidden_clears,
        visible,
        hidden_calls: AtomicU32::new(0),
        visible_calls: AtomicU32::new(0),
    });
    net.set_solver(mock.clone());
    (net, mock)
}

#[tokio::test]
async fn a_hidden_solve_retries_the_request_and_queued_requests_wait() {
    let (port, _) = serve().await;
    let (net, mock) = net_with(true, SolveOutcome::Dismissed);
    let url = format!("http://127.0.0.1:{port}/page");
    let (a, b) = tokio::join!(net.send(Request::get(url.clone())), net.send(Request::get(url.clone())));
    assert_eq!(a.unwrap().body.as_ref(), b"hello");
    assert_eq!(b.unwrap().body.as_ref(), b"hello");
    assert_eq!(mock.hidden_calls.load(Ordering::SeqCst), 1, "one solve per host");
    assert_eq!(
        mock.visible_calls.load(Ordering::SeqCst),
        0,
        "no sheet when the hidden attempt passes"
    );
}

#[tokio::test]
async fn a_check_the_hidden_window_cannot_clear_fails_without_a_window_then_cools_down() {
    let (port, hits) = serve().await;
    let (net, mock) = net_with(false, SolveOutcome::Dismissed);
    let url = format!("http://127.0.0.1:{port}/page");
    let err = net.send(Request::get(url.clone())).await.unwrap_err();
    assert!(matches!(err, NetError::ChallengeDismissed { .. }), "{err:?}");
    assert_eq!(
        (
            mock.hidden_calls.load(Ordering::SeqCst),
            mock.visible_calls.load(Ordering::SeqCst)
        ),
        (1, 0),
        "the visible window only opens from the screen's Open check banner"
    );
    // Within the 5-minute cooldown the next request fails at once: no request, no window.
    let before = hits.load(Ordering::SeqCst);
    let err = net.send(Request::get(url)).await.unwrap_err();
    assert!(matches!(err, NetError::ChallengeDismissed { .. }), "{err:?}");
    assert_eq!(hits.load(Ordering::SeqCst), before);
    assert_eq!(mock.hidden_calls.load(Ordering::SeqCst), 1);
}

#[tokio::test]
async fn range_and_media_requests_never_open_a_window() {
    let (port, _) = serve().await;
    let (net, mock) = net_with(true, SolveOutcome::Cleared);
    let mut ranged = Request::get(format!("http://127.0.0.1:{port}/page"));
    ranged.headers.push(("Range".into(), "bytes=0-".into()));
    assert!(matches!(
        net.send(ranged).await.unwrap_err(),
        NetError::Challenge { .. }
    ));
    let seg = Request::get(format!("http://127.0.0.1:{port}/seg/1.ts"));
    assert!(matches!(net.send(seg).await.unwrap_err(), NetError::Challenge { .. }));
    assert_eq!(
        mock.hidden_calls.load(Ordering::SeqCst) + mock.visible_calls.load(Ordering::SeqCst),
        0
    );
}

#[tokio::test]
async fn a_media_error_page_is_not_peeked_or_classified_as_a_check() {
    let (port, _) = serve().await;
    let (net, mock) = net_with(true, SolveOutcome::Cleared);
    let s = net
        .open(Request::get(format!("http://127.0.0.1:{port}/media")))
        .await
        .unwrap();
    assert_eq!(s.status, 403);
    assert_eq!(mock.hidden_calls.load(Ordering::SeqCst), 0);
}

#[tokio::test]
async fn a_429_pauses_the_host() {
    let (port, hits) = serve().await;
    let (net, _) = net_with(true, SolveOutcome::Cleared);
    let url = format!("http://127.0.0.1:{port}/ratelimit");
    match net.send(Request::get(url.clone())).await.unwrap_err() {
        NetError::RateLimited { seconds, .. } => assert!((1..=7).contains(&seconds)),
        e => panic!("{e:?}"),
    }
    let n = hits.load(Ordering::SeqCst);
    assert!(matches!(
        net.send(Request::get(url)).await.unwrap_err(),
        NetError::RateLimited { .. }
    ));
    assert_eq!(hits.load(Ordering::SeqCst), n, "paused: no second request");
}
