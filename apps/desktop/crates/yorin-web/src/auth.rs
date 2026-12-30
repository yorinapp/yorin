//! One password, a signed HTTP-only cookie. Without a password the server is on localhost only and checks `Host`, so
//! a web page can't reach it through a rebound DNS name.

use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::{
    extract::{Request, State},
    http::{header, HeaderMap, StatusCode},
    middleware::Next,
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;
use serde_json::json;

use crate::{sign::Signer, App};

const COOKIE: &str = "yorin_web";
const LIFETIME: Duration = Duration::from_secs(60 * 60 * 24 * 30);

pub struct Auth {
    password: Option<String>,
    signer: Signer,
    /// Logins take turns here, which limits guessing.
    attempts: tokio::sync::Mutex<()>,
}

impl Auth {
    pub fn new(password: Option<String>, signer: Signer) -> Self {
        Self {
            password: password.filter(|p| !p.is_empty()),
            signer,
            attempts: Default::default(),
        }
    }

    pub fn required(&self) -> bool {
        self.password.is_some()
    }

    /// The password is part of the signature, so changing it ends every session.
    fn payload(&self, expires: u64) -> String {
        format!("session|{expires}|{}", self.password.as_deref().unwrap_or(""))
    }

    fn issue(&self, now: u64) -> String {
        let expires = now + LIFETIME.as_secs();
        format!("{expires}.{}", self.signer.sign(&self.payload(expires)))
    }

    fn valid(&self, headers: &HeaderMap, now: u64) -> bool {
        headers
            .get_all(header::COOKIE)
            .iter()
            .filter_map(|v| v.to_str().ok())
            .flat_map(|v| v.split(';'))
            .filter_map(|c| c.trim().split_once('='))
            .filter(|(name, _)| *name == COOKIE)
            .any(|(_, value)| {
                value.split_once('.').is_some_and(|(expires, sig)| {
                    expires
                        .parse::<u64>()
                        .is_ok_and(|e| e > now && self.signer.verify(&self.payload(e), sig))
                })
            })
    }
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn local_host(headers: &HeaderMap) -> bool {
    let host = headers.get(header::HOST).and_then(|v| v.to_str().ok()).unwrap_or("");
    let name = match host.strip_prefix('[') {
        Some(v6) => v6.split(']').next().unwrap_or(""),
        None => host.split(':').next().unwrap_or(""),
    };
    matches!(name, "localhost" | "127.0.0.1" | "::1")
}

/// Guards `/api` (but the login routes) and `/proxy`.
pub async fn guard(State(app): State<App>, request: Request, next: Next) -> Response {
    let ok = match app.auth.required() {
        true => app.auth.valid(request.headers(), now()),
        false => local_host(request.headers()),
    };
    if ok {
        next.run(request).await
    } else {
        (StatusCode::UNAUTHORIZED, Json(json!({ "error": "Sign in first" }))).into_response()
    }
}

pub async fn me(State(app): State<App>, headers: HeaderMap) -> Json<serde_json::Value> {
    let signed_in = !app.auth.required() || app.auth.valid(&headers, now());
    Json(json!({ "passwordSet": app.auth.required(), "signedIn": signed_in }))
}

#[derive(Deserialize)]
pub struct Login {
    password: String,
}

fn cookie(value: &str, max_age: u64, headers: &HeaderMap) -> String {
    // Behind a TLS proxy (Coolify) the cookie is kept to HTTPS.
    let secure = headers
        .get("x-forwarded-proto")
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.split(',').next() == Some("https"));
    let secure = if secure { "; Secure" } else { "" };
    format!("{COOKIE}={value}; Path=/; HttpOnly; SameSite=Strict; Max-Age={max_age}{secure}")
}

pub async fn login(State(app): State<App>, headers: HeaderMap, Json(body): Json<Login>) -> Response {
    let Some(password) = app.auth.password.as_deref() else {
        return StatusCode::NO_CONTENT.into_response();
    };
    // One try at a time, and a wrong one holds the queue for a second, so guessing in parallel is no faster.
    let _turn = app.auth.attempts.lock().await;
    // Compared as signatures, so the time taken says nothing about the password.
    if !app.auth.signer.verify(password, &app.auth.signer.sign(&body.password)) {
        tokio::time::sleep(Duration::from_secs(1)).await;
        return (StatusCode::UNAUTHORIZED, Json(json!({ "error": "Wrong password" }))).into_response();
    }
    let value = app.auth.issue(now());
    (
        StatusCode::NO_CONTENT,
        [(header::SET_COOKIE, cookie(&value, LIFETIME.as_secs(), &headers))],
    )
        .into_response()
}

pub async fn logout(headers: HeaderMap) -> Response {
    (StatusCode::NO_CONTENT, [(header::SET_COOKIE, cookie("", 0, &headers))]).into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn with_cookie(value: &str) -> HeaderMap {
        let mut h = HeaderMap::new();
        h.insert(
            header::COOKIE,
            format!("a=1; {COOKIE}={value}").parse().expect("header"),
        );
        h
    }

    #[test]
    fn a_session_ends_with_time_or_a_new_password() {
        let signer = Signer::random();
        let auth = Auth::new(Some("demo".into()), signer.clone());
        let cookie = auth.issue(100);
        assert!(auth.valid(&with_cookie(&cookie), 101));
        assert!(!auth.valid(&with_cookie(&cookie), 101 + LIFETIME.as_secs()));
        assert!(!Auth::new(Some("other".into()), signer).valid(&with_cookie(&cookie), 101));
        assert!(!auth.valid(&HeaderMap::new(), 101));
    }

    #[test]
    fn only_local_names_pass_without_a_password() {
        for (host, local) in [
            ("localhost:5180", true),
            ("127.0.0.1", true),
            ("[::1]:5180", true),
            ("evil.example.test", false),
        ] {
            let mut h = HeaderMap::new();
            h.insert(header::HOST, host.parse().expect("header"));
            assert_eq!(local_host(&h), local, "{host}");
        }
    }
}
