//! What both halves of the live check share: the clients, one step's timeout, the picking of a source, and the checks
//! that an image is an image and a stream answers.

use std::{future::Future, path::PathBuf, sync::Arc, time::Duration};

use serde::Deserialize;

pub const STEP: Duration = Duration::from_secs(60);
/// Installing may convert an Android package, which takes longer than a request.
pub const INSTALL: Duration = Duration::from_secs(120);
/// Sources tried before a repository counts as failed.
pub const TRIES: usize = 4;

#[derive(Deserialize)]
pub struct Row {
    pub format: String,
    pub link: String,
    pub family: Option<String>,
    pub url: Option<String>,
    pub error: Option<String>,
}

#[derive(Debug, Clone)]
pub struct Failure {
    pub step: &'static str,
    pub error: String,
}

impl Failure {
    pub fn new(step: &'static str, error: impl Into<String>) -> Self {
        Self {
            step,
            error: error.into(),
        }
    }

    /// The site wants its check passed in a browser window first.
    pub fn needs_webview(&self) -> bool {
        let e = self.error.to_lowercase();
        [
            "cloudflare",
            "browser window",
            "web view",
            "webview",
            "browser check",
            "captcha",
        ]
        .iter()
        .any(|w| e.contains(w))
    }
}

pub type Check = Result<String, Failure>;

/// One step under its timeout, its error labelled.
pub async fn step<T, E: std::fmt::Display>(
    name: &'static str,
    limit: Duration,
    run: impl Future<Output = Result<T, E>>,
) -> Result<T, Failure> {
    match tokio::time::timeout(limit, run).await {
        Err(_) => Err(Failure::new(name, format!("no answer in {} s", limit.as_secs()))),
        Ok(Err(e)) => Err(Failure::new(name, e.to_string())),
        Ok(Ok(v)) => Ok(v),
    }
}

/// The failure to report of several candidates: the one that got furthest, a browser check over anything else.
pub fn worst(best: Option<Failure>, next: Failure) -> Option<Failure> {
    const ORDER: [&str; 10] = [
        "repo", "index", "install", "popular", "details", "chapters", "pages", "streams", "image", "stream",
    ];
    let rank =
        |f: &Failure| ORDER.iter().position(|s| *s == f.step).unwrap_or(0) + if f.needs_webview() { 100 } else { 0 };
    match best {
        Some(b) if rank(&b) >= rank(&next) => Some(b),
        _ => Some(next),
    }
}

/// English and safe first, then other safe sources, then the rest.
pub fn prefer<T>(mut list: Vec<T>, rank: impl Fn(&T) -> (bool, String)) -> Vec<T> {
    list.sort_by_key(|item| {
        let (nsfw, lang) = rank(item);
        let lang = lang.to_lowercase();
        let lang_rank = match lang.as_str() {
            "en" | "english" => 0,
            "all" | "multi" | "" => 1,
            _ if lang.starts_with("en") => 0,
            _ => 2,
        };
        (nsfw, lang_rank)
    });
    list
}

pub fn host_of(link: &str) -> String {
    url::Url::parse(link)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_else(|| "-".into())
}

pub fn is_image(body: &[u8]) -> bool {
    matches!(
        body,
        [0xFF, 0xD8, ..]
            | [0x89, b'P', b'N', b'G', ..]
            | [b'G', b'I', b'F', b'8', ..]
            | [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P', ..]
            | [b'B', b'M', ..]
            | [_, _, _, _, b'f', b't', b'y', b'p', ..]
            | [0xFF, 0x0A, ..]
    )
}

pub fn image(body: &[u8]) -> Result<(), Failure> {
    if is_image(body) {
        return Ok(());
    }
    let head: String = String::from_utf8_lossy(&body[..body.len().min(60)])
        .chars()
        .filter(|c| !c.is_control())
        .collect();
    Err(Failure::new(
        "image",
        format!("not an image ({} bytes: {head})", body.len()),
    ))
}

pub struct Ctx {
    pub dir: PathBuf,
    pub net: Arc<yorin_net::Net>,
    pub user: Arc<yorin_net::user::UserNet>,
}

impl Ctx {
    pub fn new(dir: PathBuf) -> Self {
        yorin_net::install_crypto_provider();
        std::fs::create_dir_all(&dir).expect("temp dir");
        let net = Arc::new(yorin_net::Net::new(Arc::new(yorin_net::Jar::in_memory())).expect("net"));
        let user = Arc::new(yorin_net::user::UserNet::new().expect("net"));
        Self { dir, net, user }
    }

    pub async fn text(&self, url: &str) -> Result<String, String> {
        let mut req = yorin_net::Request::get(url);
        req.ensure_success = true;
        req.timeout = Some(Duration::from_secs(30));
        let resp = self.net.send(req).await.map_err(|e| e.to_string())?;
        Ok(String::from_utf8_lossy(&resp.body).into_owned())
    }

    pub async fn bytes(
        &self,
        url: &str,
        headers: Vec<(String, String)>,
        site: Option<String>,
    ) -> Result<Vec<u8>, String> {
        let mut req = yorin_net::Request::get(url);
        req.headers = headers;
        req.site = site;
        req.fetch = Some(yorin_net::FetchKind::Image);
        req.ensure_success = true;
        req.timeout = Some(Duration::from_secs(45));
        let resp = self.net.send(req).await.map_err(|e| e.to_string())?;
        Ok(resp.body.to_vec())
    }

    /// The first bytes of a stream: 200 or 206 counts as answering. Nothing is played or kept.
    pub async fn answers(&self, url: &str, headers: Vec<(String, String)>) -> Result<(), Failure> {
        if url.starts_with("magnet:") {
            return Ok(());
        }
        let mut req = yorin_net::Request::get(url);
        req.headers = headers;
        req.headers.retain(|(k, _)| !k.eq_ignore_ascii_case("range"));
        req.headers.push(("Range".into(), "bytes=0-1023".into()));
        req.timeout = Some(Duration::from_secs(30));
        let trusted = url.starts_with("http://127.0.0.1");
        let status = step("stream", STEP, async {
            if trusted {
                self.user.open(req).await.map(|r| r.status)
            } else {
                self.net.open(req).await.map(|r| r.status)
            }
        })
        .await?;
        match status {
            200 | 206 => Ok(()),
            s => Err(Failure::new("stream", format!("{} answered HTTP {s}", host_of(url)))),
        }
    }
}
