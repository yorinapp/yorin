//! The client for servers the user adds themselves (Jellyfin, Emby): they usually live on the home network, so it
//! skips the source guard. It only ever talks to the server the user typed in: a redirect is followed only when it
//! stays on the same origin, and it keeps no cookies.

use std::{sync::Arc, time::Duration};

use url::Url;

use crate::{map_reqwest, read_capped, NetError, Request, Response};

pub struct UserNet {
    http: reqwest::Client,
    /// Per-host rate-limit pause (resilience contract): the Mihon host and other servers answer 429 too.
    pause: std::sync::Mutex<crate::resilience::RatePause>,
    started: std::time::Instant,
}

impl UserNet {
    fn host_of(req: &Request) -> String {
        Url::parse(&req.url)
            .ok()
            .and_then(|u| u.host_str().map(str::to_ascii_lowercase))
            .unwrap_or_default()
    }

    fn now(&self) -> f64 {
        self.started.elapsed().as_secs_f64()
    }

    /// Fails fast while the host is paused after a 429.
    fn check_pause(&self, host: &str) -> Result<(), NetError> {
        let p = self.pause.lock().unwrap_or_else(|e| e.into_inner());
        match p.remaining(host, self.now()) {
            Some(seconds) => Err(NetError::RateLimited {
                host: host.to_string(),
                seconds,
            }),
            None => Ok(()),
        }
    }

    /// A 429 pauses the host; a block page is its own error.
    fn judge(
        &self,
        host: &str,
        url: &str,
        status: u16,
        headers: &[(String, String)],
        body: &[u8],
    ) -> Result<(), NetError> {
        use crate::resilience::{classify, Outcome};
        let outcome = classify(status, headers, body, crate::unix_now());
        match outcome {
            Outcome::RateLimited { .. } => {
                let t = self.now();
                let mut p = self.pause.lock().unwrap_or_else(|e| e.into_inner());
                p.response(host, crate::resilience::RequestKind::Browse, 1, &outcome, t);
                Err(NetError::RateLimited {
                    host: host.to_string(),
                    seconds: p.remaining(host, t).unwrap_or(1),
                })
            }
            Outcome::Blocked => Err(NetError::BlockedNetwork {
                host: host.to_string(),
                url: url.to_string(),
            }),
            _ => Ok(()),
        }
    }
}

/// `scheme://host:port` of a URL.
pub fn origin_of(url: &Url) -> String {
    url.origin().ascii_serialization()
}

impl UserNet {
    pub fn new() -> Result<Self, NetError> {
        crate::install_crypto_provider();
        let http = reqwest::Client::builder()
            .no_proxy()
            .connect_timeout(Duration::from_secs(10))
            .pool_idle_timeout(Duration::from_secs(60))
            .redirect(same_origin_redirects())
            .build()
            .map_err(|e| NetError::Network(e.to_string()))?;
        Ok(Self {
            http,
            pause: std::sync::Mutex::new(Default::default()),
            started: std::time::Instant::now(),
        })
    }

    fn builder(&self, req: &Request) -> Result<reqwest::RequestBuilder, NetError> {
        let url = Url::parse(&req.url).map_err(|_| NetError::InvalidUrl(req.url.clone()))?;
        if url.scheme() != "http" && url.scheme() != "https" {
            return Err(NetError::InvalidUrl(req.url.clone()));
        }
        let method =
            reqwest::Method::from_bytes(req.method.as_bytes()).map_err(|_| NetError::InvalidUrl(req.method.clone()))?;
        let mut rb = self.http.request(method, url);
        for (k, v) in &req.headers {
            rb = rb.header(k.as_str(), v.as_str());
        }
        if let Some(body) = &req.body {
            rb = rb.body(body.clone());
        }
        Ok(rb)
    }

    /// Like [`UserNet::send`] but the body is read chunk by chunk, with no 20 MB cap (a book from the user's own
    /// server). Each chunk must arrive within [`crate::STREAM_IDLE_TIMEOUT`].
    pub async fn open(&self, req: Request) -> Result<crate::Streaming, NetError> {
        let host = Self::host_of(&req);
        self.check_pause(&host)?;
        let rb = self.builder(&req)?;
        let resp = tokio::time::timeout(req.wait(), rb.send())
            .await
            .map_err(|_| NetError::Timeout)?
            .map_err(map_reqwest)?;
        let headers = resp
            .headers()
            .iter()
            .filter_map(|(k, v)| Some((k.as_str().to_ascii_lowercase(), v.to_str().ok()?.to_string())))
            .collect::<Vec<(String, String)>>();
        if resp.status().as_u16() == 429 || resp.status().as_u16() == 503 {
            self.judge(&host, resp.url().as_str(), resp.status().as_u16(), &headers, b"")?;
        }
        Ok(crate::Streaming {
            status: resp.status().as_u16(),
            url: resp.url().to_string(),
            headers,
            resp,
            first: None,
        })
    }

    /// Sends `req` (http or https only), capped at 20 MB.
    pub async fn send(&self, req: Request) -> Result<Response, NetError> {
        let host = Self::host_of(&req);
        self.check_pause(&host)?;
        let rb = self.builder(&req)?.timeout(req.wait());
        let mut resp = rb.send().await.map_err(map_reqwest)?;
        let status = resp.status().as_u16();
        let final_url = resp.url().to_string();
        let headers = resp
            .headers()
            .iter()
            .filter_map(|(k, v)| Some((k.as_str().to_ascii_lowercase(), v.to_str().ok()?.to_string())))
            .collect::<Vec<(String, String)>>();
        let body = read_capped(&mut resp).await?;
        self.judge(&host, &final_url, status, &headers, &body)?;
        Ok(Response {
            status,
            url: final_url,
            headers,
            set_cookie: vec![],
            body,
        })
    }
}

/// Follows at most 5 redirects, each on the original origin.
pub(crate) fn same_origin_redirects() -> reqwest::redirect::Policy {
    reqwest::redirect::Policy::custom(|attempt| {
        let first = attempt.previous().first().map(origin_of);
        if attempt.previous().len() > 5 || first.as_deref() != Some(origin_of(attempt.url()).as_str()) {
            attempt.stop()
        } else {
            attempt.follow()
        }
    })
}

/// A shared [`UserNet`], built once.
pub fn shared() -> Option<Arc<UserNet>> {
    static NET: std::sync::OnceLock<Option<Arc<UserNet>>> = std::sync::OnceLock::new();
    NET.get_or_init(|| UserNet::new().ok().map(Arc::new)).clone()
}

static TRUSTED: std::sync::RwLock<Vec<String>> = std::sync::RwLock::new(Vec::new());

/// Remembers a server the user added (its origin), so its artwork loads through [`UserNet`].
pub fn trust_origin(origin: &str) {
    if let Ok(mut t) = TRUSTED.write() {
        if !t.iter().any(|o| o == origin) {
            t.push(origin.to_string());
        }
    }
}

pub fn forget_origin(origin: &str) {
    if let Ok(mut t) = TRUSTED.write() {
        t.retain(|o| o != origin);
    }
}

/// Is `url` on a server the user added?
pub fn is_trusted(url: &str) -> bool {
    let Ok(u) = Url::parse(url) else {
        return false;
    };
    let origin = origin_of(&u);
    TRUSTED.read().map(|t| t.contains(&origin)).unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trusted_origins() {
        trust_origin("http://192.168.1.20:8096");
        assert!(is_trusted("http://192.168.1.20:8096/Items/x/Images/Primary?tag=1"));
        assert!(!is_trusted("http://192.168.1.20:8097/Items/x"));
        assert!(!is_trusted("https://192.168.1.20:8096/Items/x"));
        forget_origin("http://192.168.1.20:8096");
        assert!(!is_trusted("http://192.168.1.20:8096/Items/x"));
    }
}
