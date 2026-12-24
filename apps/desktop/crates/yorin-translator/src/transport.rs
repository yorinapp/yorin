//! The HTTP the engine needs, behind a trait so tests can script it.

use std::future::Future;
use std::pin::Pin;
use std::time::Duration;

const USER_AGENT: &str = "Yorin (https://yorin.app)";

pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

/// One request. The body is bytes already encoded for its content type.
#[derive(Debug, Clone)]
pub struct Call {
    pub method: &'static str,
    pub url: String,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
    pub timeout: Duration,
}

#[derive(Debug, Clone)]
pub struct Reply {
    pub status: u16,
    pub body: String,
}

/// Sends a request. `Err` is a failure to get an answer (offline, refused, timed out); any HTTP status is a `Reply`.
pub trait Transport: Send + Sync {
    fn send(&self, call: Call) -> BoxFuture<'_, Result<Reply, String>>;
}

/// reqwest, no proxy tricks, no cookies. Local servers (Ollama, LM Studio) are the user's own, so there is no
/// source guard here: nothing this client fetches comes from a source.
pub struct NetTransport {
    http: reqwest::Client,
    /// The platform's TLS (Google's free endpoint refuses rustls' handshake, see Cargo.toml).
    native: reqwest_native::Client,
}

impl NetTransport {
    pub fn new() -> Result<Self, String> {
        yorin_net::install_crypto_provider();
        let http = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .pool_idle_timeout(Duration::from_secs(60))
            .user_agent(USER_AGENT)
            .build()
            .map_err(|e| e.to_string())?;
        let native = reqwest_native::Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .user_agent(USER_AGENT)
            .build()
            .map_err(|e| e.to_string())?;
        Ok(Self { http, native })
    }
}

impl Transport for NetTransport {
    fn send(&self, call: Call) -> BoxFuture<'_, Result<Reply, String>> {
        Box::pin(async move {
            if is_google(&call.url) {
                return self.send_native(call).await;
            }
            let method = reqwest::Method::from_bytes(call.method.as_bytes()).map_err(|e| e.to_string())?;
            let mut rb = self.http.request(method, &call.url).timeout(call.timeout);
            for (k, v) in &call.headers {
                rb = rb.header(k.as_str(), v.as_str());
            }
            if !call.body.is_empty() {
                rb = rb.body(call.body);
            }
            let resp = rb.send().await.map_err(describe)?;
            let status = resp.status().as_u16();
            let body = resp.text().await.map_err(describe)?;
            Ok(Reply { status, body })
        })
    }
}

impl NetTransport {
    async fn send_native(&self, call: Call) -> Result<Reply, String> {
        let method = reqwest_native::Method::from_bytes(call.method.as_bytes()).map_err(|e| e.to_string())?;
        let mut rb = self.native.request(method, &call.url).timeout(call.timeout);
        for (k, v) in &call.headers {
            rb = rb.header(k.as_str(), v.as_str());
        }
        if !call.body.is_empty() {
            rb = rb.body(call.body);
        }
        let resp = rb.send().await.map_err(|e| describe_native(&e))?;
        let status = resp.status().as_u16();
        let body = resp.text().await.map_err(|e| describe_native(&e))?;
        Ok(Reply { status, body })
    }
}

fn is_google(url: &str) -> bool {
    url.starts_with("https://translate.googleapis.com/")
}

fn describe_native(e: &reqwest_native::Error) -> String {
    if e.is_timeout() {
        "The request timed out".into()
    } else if e.is_connect() {
        "Could not connect".into()
    } else {
        "The request failed".into()
    }
}

/// A reqwest error without the URL (it can hold a key in a query string).
fn describe(e: reqwest::Error) -> String {
    let e = e.without_url();
    if e.is_timeout() {
        "The request timed out".into()
    } else if e.is_connect() {
        "Could not connect".into()
    } else {
        e.to_string()
    }
}
