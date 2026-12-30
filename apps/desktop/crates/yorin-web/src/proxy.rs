//! `/proxy/…`: the public face of the loopback header proxy (`yorin_net::proxy`), which adds each stream's headers,
//! rewrites playlists, converts subtitles and honours `Range`. A link is served only with the signature the server
//! gave it, so nothing can be fetched that the server did not hand out.

use std::{
    collections::{HashMap, VecDeque},
    sync::{Arc, Mutex},
};

use axum::{
    body::Body,
    extract::{Path, Query, State},
    http::{header, HeaderMap, Method, StatusCode},
    response::{IntoResponse, Response},
};
use yorin_net::proxy::Proxy;

use crate::{sign::Signer, App};

/// Stream tokens kept alive; the oldest is revoked past this.
const MAX_TOKENS: usize = 500;
const MAX_PLAYLIST: usize = 8 * 1024 * 1024;

pub struct Links {
    proxy: Proxy,
    signer: Signer,
    /// The loopback proxy's `http://127.0.0.1:<port>/s/`.
    prefix: String,
    http: reqwest::Client,
    tokens: Mutex<VecDeque<String>>,
    /// One token per header set, so listing covers doesn't mint a token per image.
    shared: Mutex<HashMap<Vec<(String, String)>, String>>,
}

impl Links {
    pub async fn start(signer: Signer) -> std::io::Result<Self> {
        let proxy = Proxy::start().await?;
        proxy.add_converter(
            "vtt",
            Arc::new(|body, query| {
                let delay = query.get("delay").and_then(|d| d.parse().ok()).unwrap_or(0);
                (
                    yorin_media_core::subtitles::to_webvtt(body, delay).into_bytes(),
                    "text/vtt; charset=utf-8".into(),
                )
            }),
        );
        let prefix = format!("http://127.0.0.1:{}/s/", proxy.port());
        let http = reqwest::Client::builder()
            .no_proxy()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(std::io::Error::other)?;
        Ok(Self {
            proxy,
            signer,
            prefix,
            http,
            tokens: Mutex::default(),
            shared: Mutex::default(),
        })
    }

    /// A token holding one stream's headers.
    pub fn token(&self, headers: Vec<(String, String)>) -> String {
        let token = self.proxy.register(headers);
        let mut tokens = self.tokens.lock().unwrap_or_else(|e| e.into_inner());
        tokens.push_back(token.clone());
        while tokens.len() > MAX_TOKENS {
            if let Some(old) = tokens.pop_front() {
                self.proxy.revoke(&old);
                self.shared
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .retain(|_, t| *t != old);
            }
        }
        token
    }

    fn shared_token(&self, headers: Vec<(String, String)>) -> String {
        if let Some(t) = self.shared.lock().unwrap_or_else(|e| e.into_inner()).get(&headers) {
            return t.clone();
        }
        let token = self.token(headers.clone());
        self.shared
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(headers, token.clone());
        token
    }

    /// The signed link for `target` under `token`.
    pub fn link(&self, token: &str, target: &str, convert: Option<&str>) -> String {
        self.public(&self.proxy.url_for(token, target, convert))
    }

    /// A cover or still.
    pub fn image(&self, target: &str) -> Option<String> {
        let url = url::Url::parse(target).ok()?;
        matches!(url.scheme(), "http" | "https").then(|| self.link(&self.shared_token(vec![]), target, None))
    }

    /// A loopback proxy URL as the signed `/proxy/…` path the browser may ask for.
    fn public(&self, loopback: &str) -> String {
        let Some(rest) = loopback.strip_prefix(&self.prefix) else {
            return loopback.to_string();
        };
        let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
        let convert = query.strip_prefix("as=").unwrap_or("");
        let sig = self.signer.sign(&format!("{path}?{convert}"));
        let mut out = format!("/proxy/{path}?sig={sig}");
        if !convert.is_empty() {
            out.push_str("&as=");
            out.push_str(convert);
        }
        out
    }

    /// Signs every loopback link a rewritten playlist holds.
    fn sign_playlist(&self, text: &str) -> String {
        let mut out = String::with_capacity(text.len() * 2);
        let mut rest = text;
        while let Some(at) = rest.find(&self.prefix) {
            out.push_str(&rest[..at]);
            let tail = &rest[at..];
            let end = tail.find(|c: char| c == '"' || c.is_whitespace()).unwrap_or(tail.len());
            out.push_str(&self.public(&tail[..end]));
            rest = &tail[end..];
        }
        out.push_str(rest);
        out
    }
}

pub async fn serve(
    State(app): State<App>,
    method: Method,
    Path((token, target)): Path<(String, String)>,
    Query(query): Query<HashMap<String, String>>,
    headers: HeaderMap,
) -> Response {
    let links = &app.links;
    let convert = query.get("as").map(String::as_str).unwrap_or("");
    let signature = query.get("sig").map(String::as_str).unwrap_or("");
    let known_converter = convert.is_empty() || convert == "vtt";
    if !known_converter || !links.signer.verify(&format!("{token}/{target}?{convert}"), signature) {
        return StatusCode::FORBIDDEN.into_response();
    }
    let mut url = format!("{}{token}/{target}", links.prefix);
    if !convert.is_empty() {
        url.push_str("?as=");
        url.push_str(convert);
    }
    let mut request = links.http.request(method, url);
    if let Some(range) = headers.get(header::RANGE).and_then(|v| v.to_str().ok()) {
        request = request.header("range", range);
    }
    let upstream = match request.send().await {
        Ok(r) => r,
        Err(_) => return StatusCode::BAD_GATEWAY.into_response(),
    };
    let status = StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let mut out = Response::builder().status(status);
    for name in ["content-type", "content-length", "content-range", "accept-ranges"] {
        if let Some(v) = upstream.headers().get(name) {
            out = out.header(name, v.as_bytes());
        }
    }
    // Whatever a source serves, the browser must not run it as a page of this site.
    out = out
        .header("x-content-type-options", "nosniff")
        .header("content-security-policy", "default-src 'none'; sandbox");
    let playlist = upstream
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.contains("mpegurl"));
    if playlist && status.is_success() {
        let Ok(body) = upstream.bytes().await else {
            return StatusCode::BAD_GATEWAY.into_response();
        };
        if body.len() > MAX_PLAYLIST {
            return StatusCode::BAD_GATEWAY.into_response();
        }
        let text = links.sign_playlist(&String::from_utf8_lossy(&body));
        let length = text.len();
        let mut response = out
            .header("cache-control", "no-store")
            .body(Body::from(text))
            .unwrap_or_default();
        response.headers_mut().insert(header::CONTENT_LENGTH, length.into());
        return response;
    }
    out.body(Body::from_stream(upstream.bytes_stream())).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn playlist_links_are_all_signed() {
        let links = Links::start(Signer::random()).await.expect("proxy");
        let token = links.token(vec![]);
        let segment = links.proxy.url_for(&token, "https://cdn.example.test/1.ts", None);
        let key = links.proxy.url_for(&token, "https://cdn.example.test/k", None);
        let text = format!("#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"{key}\"\n#EXTINF:4,\n{segment}\n");
        let out = links.sign_playlist(&text);
        assert!(!out.contains("127.0.0.1"));
        assert_eq!(out.matches("/proxy/").count(), 2);
        assert_eq!(out.matches("?sig=").count(), 2);
        assert!(out.contains("\"\n#EXTINF:4,\n/proxy/"));
    }

    #[tokio::test]
    async fn images_take_web_links_only() {
        let links = Links::start(Signer::random()).await.expect("proxy");
        assert!(links.image("file:///etc/passwd").is_none());
        let a = links.image("https://cdn.example.test/a.jpg").expect("link");
        assert!(a.starts_with("/proxy/") && a.contains("?sig="));
        assert_eq!(links.tokens.lock().expect("tokens").len(), 1);
        links.image("https://cdn.example.test/b.jpg");
        assert_eq!(links.tokens.lock().expect("tokens").len(), 1);
    }
}
