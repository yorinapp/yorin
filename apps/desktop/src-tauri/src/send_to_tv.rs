//! Settings › Send to TV: the Yorin Android TV app shows a code `yorin-transfer://<ip>:<port>?t=<token>&k=<base64url
//! key>&v=1`; this posts one payload to `http://<ip>:<port>/transfer`, sealed with AES-256-GCM (`nonce || ciphertext
//! || tag`, the token as associated data) with the token in `X-Yorin-Token`. A port of iOS `TVTransfer.swift` and
//! `SendToTVView.swift` (`TVTransferSender`); the Android side is `mihon.feature.transfer`. The names in the JSON are
//! the Android app's `TransferPayload` (fields only get added). Tokens only ever go into the sealed body, and the
//! webview never sees them: it passes the code's text and the switches, nothing else.

use std::sync::Arc;
use std::time::Duration;

use aes_gcm::aead::{rand_core::RngCore, Aead, KeyInit, OsRng, Payload};
use aes_gcm::{Aes256Gcm, Nonce};
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use base64::Engine;
use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::State;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use yorin_track::model::{now_ms, Session, TrackerId};

use crate::commands::AppError;
use crate::manga::MangaState;
use crate::media::MediaState;
use crate::tracking::TrackingState;

pub const VERSION: &str = "1";
pub const TOKEN_HEADER: &str = "X-Yorin-Token";
const SCHEME: &str = "yorin-transfer";

/// A parsed transfer code.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Invite {
    pub host: String,
    pub port: u16,
    pub token: String,
    pub key: [u8; 32],
}

impl Invite {
    /// None for anything that isn't a version-1 Yorin transfer code.
    pub fn parse(text: &str) -> Option<Invite> {
        let url = url::Url::parse(text.trim()).ok()?;
        if url.scheme() != SCHEME {
            return None;
        }
        let host = url.host_str().filter(|h| !h.is_empty())?.to_owned();
        let port = url.port().filter(|p| *p != 0)?;
        let query: std::collections::HashMap<String, String> = url
            .query_pairs()
            .map(|(k, v)| (k.into_owned(), v.into_owned()))
            .collect();
        if query.get("v").map(String::as_str) != Some(VERSION) {
            return None;
        }
        let token = query.get("t").filter(|t| !t.is_empty())?.clone();
        let key = URL_SAFE_NO_PAD.decode(query.get("k")?.trim_end_matches('=')).ok()?;
        Some(Invite {
            host,
            port,
            token,
            key: key.try_into().ok()?,
        })
    }

    fn aad(&self) -> Vec<u8> {
        format!("yorin-transfer/v1:{}", self.token).into_bytes()
    }

    /// `nonce || ciphertext || tag`, as CryptoKit's `combined`.
    pub fn seal_with(&self, plain: &[u8], nonce: [u8; 12]) -> Result<Vec<u8>, AppError> {
        let cipher = Aes256Gcm::new_from_slice(&self.key).map_err(|e| AppError::Backup(e.to_string()))?;
        let aad = self.aad();
        let sealed = cipher
            .encrypt(Nonce::from_slice(&nonce), Payload { msg: plain, aad: &aad })
            .map_err(|_| AppError::Backup("could not seal the transfer".into()))?;
        let mut out = nonce.to_vec();
        out.extend(sealed);
        Ok(out)
    }

    pub fn seal(&self, plain: &[u8]) -> Result<Vec<u8>, AppError> {
        let mut nonce = [0u8; 12];
        OsRng.fill_bytes(&mut nonce);
        self.seal_with(plain, nonce)
    }
}

// MARK: payload (the Android app's `TransferPayload`)

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
struct Tracker {
    id: &'static str,
    access_token: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    refresh_token: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    expires_at: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    created_at: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    expires_in: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    token_type: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    user_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    user_name: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
struct Addon {
    url: String,
    manifest: String,
    enabled: bool,
}

#[derive(Debug, Clone, Serialize)]
struct MangaSource {
    id: i64,
    name: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct MediaRepo {
    url: String,
    name: String,
    kind: String,
}

#[derive(Debug, Clone, Serialize)]
struct Setting {
    key: String,
    value: String,
    secret: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct MediaSource {
    source_id: i64,
    key: String,
    name: String,
    repo_url: String,
    settings: Vec<Setting>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct TransferPayload {
    v: u32,
    from: &'static str,
    device: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    backup: Option<String>,
    /// Desktop backups carry `desktop.*` settings only, no Android app settings.
    settings: bool,
    trackers: Vec<Tracker>,
    addons: Vec<Addon>,
    need_login: Vec<String>,
    manga_sources: Vec<MangaSource>,
    media_source_repos: Vec<MediaRepo>,
    media_sources: Vec<MediaSource>,
    skipped: Vec<String>,
}

/// AniList, Kitsu, MangaUpdates, Trakt and Simkl logins work on Android as they are. MyAnimeList's tokens belong to
/// this app's client id, which Android can't refresh with, so it is left to log in on the TV.
fn tracker_logins(tracking: &TrackingState) -> (Vec<Tracker>, Vec<String>) {
    let mut out = Vec::new();
    let mut need_login = Vec::new();
    let take = |id: TrackerId| tracking.session(id).filter(|s| !s.access_token.is_empty());
    let named = |s: &Session| Some(s.username.clone()).filter(|n| !n.is_empty());
    let user = |s: &Session| Some(s.user_id.clone()).filter(|n| !n.is_empty());
    let refresh = |s: &Session| Some(s.refresh_token.clone()).filter(|n| !n.is_empty());
    if let Some(s) = take(TrackerId::AniList) {
        out.push(Tracker {
            id: "anilist",
            user_id: user(&s),
            access_token: s.access_token,
            ..Default::default()
        });
    }
    if let Some(s) = take(TrackerId::Kitsu) {
        let now = now_ms();
        out.push(Tracker {
            id: "kitsu",
            created_at: Some(now / 1000),
            expires_in: (s.expires_at > now).then_some((s.expires_at - now) / 1000),
            token_type: Some("Bearer".into()),
            user_id: user(&s),
            user_name: named(&s),
            refresh_token: refresh(&s),
            access_token: s.access_token,
            ..Default::default()
        });
    }
    if let Some(s) = take(TrackerId::MangaUpdates) {
        out.push(Tracker {
            id: "mangaupdates",
            user_name: named(&s),
            access_token: s.access_token,
            ..Default::default()
        });
    }
    if tracking.logged_in(TrackerId::MyAnimeList) {
        need_login.push("MyAnimeList".to_owned());
    }
    if let Some(s) = take(TrackerId::Trakt) {
        out.push(Tracker {
            id: "trakt",
            expires_at: (s.expires_at > 0).then_some(s.expires_at),
            user_name: named(&s),
            refresh_token: refresh(&s),
            access_token: s.access_token,
            ..Default::default()
        });
    }
    if let Some(s) = take(TrackerId::Simkl) {
        out.push(Tracker {
            id: "simkl",
            user_name: named(&s),
            access_token: s.access_token,
            ..Default::default()
        });
    }
    (out, need_login)
}

// MARK: commands

/// What the sheet shows once a code is read: where it sends to, and whether MyAnimeList stays behind.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct TvInvite {
    pub host: String,
    pub mal_logged_in: bool,
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct TvSendOptions {
    pub library: bool,
    pub trackers: bool,
    pub addons: bool,
    pub media_sources: bool,
    pub manga_sources: bool,
}

/// Reads a pasted code; fails with the message the sheet shows when it isn't a Yorin TV code.
#[tauri::command]
#[specta::specta]
pub async fn tv_invite(text: String, tracking: State<'_, Arc<TrackingState>>) -> Result<TvInvite, AppError> {
    let invite = Invite::parse(&text).ok_or_else(|| AppError::NotFound("That isn't a Yorin TV code.".into()))?;
    Ok(TvInvite {
        host: invite.host,
        mal_logged_in: tracking.logged_in(TrackerId::MyAnimeList),
    })
}

#[tauri::command]
#[specta::specta]
pub async fn tv_send(
    text: String,
    options: TvSendOptions,
    manga: State<'_, Arc<MangaState>>,
    media: State<'_, Arc<MediaState>>,
    tracking: State<'_, Arc<TrackingState>>,
) -> Result<(), AppError> {
    let invite = Invite::parse(&text).ok_or_else(|| AppError::NotFound("That isn't a Yorin TV code.".into()))?;
    let mut payload = TransferPayload {
        v: 1,
        from: "desktop",
        device: device_name(),
        backup: None,
        settings: false,
        trackers: vec![],
        addons: vec![],
        need_login: vec![],
        manga_sources: vec![],
        media_source_repos: vec![],
        media_sources: vec![],
        skipped: vec![],
    };
    if options.library {
        let db = manga.db.clone();
        let names = manga.source_names();
        let bytes = tauri::async_runtime::spawn_blocking(move || -> Result<Vec<u8>, AppError> {
            let conn = db.lock().unwrap_or_else(|e| e.into_inner());
            let ctx = yorin_backup::ExportContext {
                source_names: names,
                ..Default::default()
            };
            Ok(yorin_backup::export_with(
                &conn,
                &yorin_backup::ExportOptions::default(),
                &ctx,
            )?)
        })
        .await
        .map_err(|e| AppError::Backup(e.to_string()))??;
        payload.backup = Some(STANDARD.encode(bytes));
    }
    if options.trackers {
        (payload.trackers, payload.need_login) = tracker_logins(&tracking);
    }
    if options.addons {
        payload.addons = media
            .addons()
            .into_iter()
            .filter(|a| !a.needs_setup)
            .map(|a| Addon {
                url: a.manifest_url,
                manifest: a.manifest.raw,
                enabled: a.enabled,
            })
            .collect();
    }
    if options.media_sources {
        payload.media_source_repos = media
            .sources
            .repositories()
            .into_iter()
            .map(|r| MediaRepo {
                url: r.url,
                name: r.name,
                kind: r.kind,
            })
            .collect();
        for installed in media.sources.installed() {
            let secret: std::collections::HashSet<String> = media
                .sources
                .setting_definitions(installed.id())
                .into_iter()
                .filter(|d| d.kind == "secret")
                .map(|d| d.key)
                .collect();
            let settings = media
                .sources
                .setting_values(installed.id())
                .into_iter()
                .map(|(key, value)| Setting {
                    secret: secret.contains(&key),
                    value: value.to_string(),
                    key,
                })
                .collect();
            payload.media_sources.push(MediaSource {
                source_id: installed.id(),
                key: installed.entry.script_id.clone(),
                name: installed.entry.name.clone(),
                repo_url: installed.entry.repository.clone(),
                settings,
            });
        }
    }
    if options.manga_sources {
        payload.manga_sources = manga
            .source_names()
            .into_iter()
            .map(|(id, name)| MangaSource { id, name })
            .collect();
    }
    let json = serde_json::to_vec(&payload).map_err(|e| AppError::Backup(e.to_string()))?;
    let body = invite.seal(&json)?;
    post(&invite, &body).await
}

fn device_name() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .or_else(|_| std::env::var("HOST"))
        .ok()
        .filter(|n| !n.is_empty())
        .unwrap_or_else(|| "Yorin desktop".into())
}

/// A bare HTTP/1.1 POST to the TV on the local network (a private address, which the source network guard of the
/// app's HTTP client refuses on purpose).
async fn post(invite: &Invite, body: &[u8]) -> Result<(), AppError> {
    let work = async {
        let mut stream = tokio::net::TcpStream::connect((invite.host.as_str(), invite.port)).await?;
        let head = format!(
            "POST /transfer HTTP/1.1\r\nHost: {}:{}\r\n{TOKEN_HEADER}: {}\r\nContent-Type: application/octet-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            invite.host,
            invite.port,
            invite.token,
            body.len()
        );
        stream.write_all(head.as_bytes()).await?;
        stream.write_all(body).await?;
        stream.flush().await?;
        let mut reply = Vec::new();
        stream.take(16 * 1024).read_to_end(&mut reply).await?;
        Ok::<_, std::io::Error>(reply)
    };
    let reply = tokio::time::timeout(Duration::from_secs(120), work)
        .await
        .map_err(|_| AppError::Timeout("The TV didn't answer. Open a new code on the TV.".into()))?
        .map_err(|e| AppError::Network(format!("Couldn't reach the TV: {e}")))?;
    let status = std::str::from_utf8(&reply)
        .ok()
        .and_then(|t| t.lines().next())
        .and_then(|l| l.split_whitespace().nth(1))
        .and_then(|s| s.parse::<u16>().ok())
        .unwrap_or(0);
    if status == 200 {
        Ok(())
    } else {
        Err(AppError::Network(format!(
            "The TV refused the transfer ({status}). Open a new code on the TV."
        )))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const CODE: &str = "yorin-transfer://192.168.1.20:41234?t=abc_-1&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&v=1";

    fn key() -> [u8; 32] {
        std::array::from_fn(|i| i as u8)
    }

    #[test]
    fn parses_the_tvs_code() {
        let invite = Invite::parse(CODE).unwrap();
        assert_eq!(
            invite,
            Invite {
                host: "192.168.1.20".into(),
                port: 41234,
                token: "abc_-1".into(),
                key: key()
            }
        );
        assert!(Invite::parse(&CODE.replace("v=1", "v=2")).is_none());
        assert!(Invite::parse("https://example.com").is_none());
        assert!(Invite::parse("yorin-transfer://1.2.3.4:80?t=a&k=AAEC&v=1").is_none());
        assert!(Invite::parse("  ").is_none());
    }

    /// The vector the iOS `TVTransferTests` and the Android `TransferTest` open.
    #[test]
    fn seals_like_the_phones() {
        let invite = Invite {
            host: "h".into(),
            port: 1,
            token: "test-token".into(),
            key: key(),
        };
        let nonce: [u8; 12] = std::array::from_fn(|i| 100 + i as u8);
        let sealed = invite.seal_with(br#"{"v":1,"from":"ios"}"#, nonce).unwrap();
        assert_eq!(
            STANDARD.encode(sealed),
            "ZGVmZ2hpamtsbW5vMzmoREPYerxYEDCF+F9IlC2xJHeyvJSh66cNKmm923MxH5cq"
        );
    }

    #[test]
    fn a_fresh_nonce_each_time() {
        let invite = Invite::parse(CODE).unwrap();
        assert_ne!(invite.seal(b"x").unwrap(), invite.seal(b"x").unwrap());
    }
}
