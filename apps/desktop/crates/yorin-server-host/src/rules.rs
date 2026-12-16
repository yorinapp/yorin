//! The client side of Yorin Server, pure: what the user scanned or typed, what `GET /yorin.json` says, the URLs and ids
//! built from `{ baseUrl, token }`, the state a connection check ends in, and whether a pasted link is a repository
//! for the server. The rules are `contracts/fixtures/yorin-server` (every app passes them); the reference is
//! Android's `YorinServerRules.kt`. The token is never part of an id or a key.

use serde_json::Value;
use yorin_shares::id_of_key;

pub const DEFAULT_PORT: u16 = 4610;
pub const SUPPORTED_API_VERSION: u64 = 1;
pub const DEFAULT_NAME: &str = "Yorin Server";
pub const ADDON_KEY_SCHEME: &str = "yorin-server://";

pub const MIHON: &str = "mihon";
pub const SUWAYOMI: &str = "suwayomi";
pub const CLOUDSTREAM: &str = "cloudstream";
/// Engines this client knows, in display order.
pub const ENGINES: [&str; 3] = [MIHON, SUWAYOMI, CLOUDSTREAM];
/// The engine whose request checks the token: the first usable in this order.
const PROBE_ORDER: [&str; 3] = [CLOUDSTREAM, SUWAYOMI, MIHON];
const STATUSES: [&str; 5] = ["off", "downloading", "starting", "running", "failed"];

// MARK: pairing

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PairingError {
    Empty,
    NotServerLink,
    MissingUrl,
    MissingToken,
    BadToken,
    BadScheme,
    BadUrl,
    BadPort,
}

impl PairingError {
    pub fn code(self) -> &'static str {
        match self {
            Self::Empty => "empty",
            Self::NotServerLink => "notServerLink",
            Self::MissingUrl => "missingUrl",
            Self::MissingToken => "missingToken",
            Self::BadToken => "badToken",
            Self::BadScheme => "badScheme",
            Self::BadUrl => "badUrl",
            Self::BadPort => "badPort",
        }
    }
}

/// `token` None: the access key is typed next. `remote_id`: the server's own id from a QR link.
#[derive(Clone, PartialEq, Eq)]
pub struct Address {
    pub base_url: String,
    pub token: Option<String>,
    pub remote_id: Option<String>,
}

impl std::fmt::Debug for Address {
    // Never prints the token.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Address")
            .field("base_url", &self.base_url)
            .field("remote_id", &self.remote_id)
            .finish_non_exhaustive()
    }
}

impl Address {
    pub fn server_id(&self) -> i64 {
        server_id(&self.base_url)
    }
}

pub fn server_id_key(base_url: &str) -> String {
    format!("yorin/{base_url}")
}

/// The client's id for a server record: `md5("yorin/<baseUrl>")`.
pub fn server_id(base_url: &str) -> i64 {
    id_of_key(&server_id_key(base_url))
}

/// 43 characters of `A-Z a-z 0-9 _ -` (32 random bytes, URL-safe base64 without padding).
pub fn is_token(s: &str) -> bool {
    s.len() == 43 && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// The trimmed access key, or None when the text isn't one.
pub fn token(input: &str) -> Option<String> {
    let t = input.trim();
    is_token(t).then(|| t.to_string())
}

/// What the user scanned (`yorin://server?url=…&token=…&id=…`), pasted or typed.
pub fn parse_pairing(input: &str) -> Result<Address, PairingError> {
    let raw = input.trim();
    if raw.is_empty() {
        return Err(PairingError::Empty);
    }
    if raw.to_lowercase().starts_with("yorin://") {
        let rest = raw["yorin://".len()..].split('#').next().unwrap_or("");
        let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
        if !path.trim_end_matches('/').eq_ignore_ascii_case("server") {
            return Err(PairingError::NotServerLink);
        }
        let params = query_params(query);
        let get = |k: &str| params.iter().find(|(n, _)| n == k).map(|(_, v)| v.trim().to_string());
        let url = get("url").unwrap_or_default();
        if url.is_empty() {
            return Err(PairingError::MissingUrl);
        }
        let (base, _) = address(&url, false)?;
        let token = get("token").unwrap_or_default();
        if token.is_empty() {
            return Err(PairingError::MissingToken);
        }
        if !is_token(&token) {
            return Err(PairingError::BadToken);
        }
        return Ok(Address {
            base_url: base,
            token: Some(token),
            remote_id: get("id").filter(|s| !s.is_empty()),
        });
    }
    let (base, segments) = address(raw, true)?;
    let token = match segments.first().map(String::as_str) {
        None | Some("yorin.json") => None,
        Some(first) if is_token(first) => Some(first.to_string()),
        Some(_) => return Err(PairingError::BadToken),
    };
    Ok(Address {
        base_url: base,
        token,
        remote_id: None,
    })
}

fn is_host_name(s: &str) -> bool {
    !s.is_empty()
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'.' || b == b'-')
}

fn is_ipv6(s: &str) -> bool {
    !s.is_empty()
        && s.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b) || b == b':' || b == b'.')
}

fn is_port(s: &str) -> bool {
    (1..=5).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit())
}

/// `scheme://host[:port]` and the path's non-empty segments.
fn address(raw: &str, allow_path: bool) -> Result<(String, Vec<String>), PairingError> {
    let mut scheme: Option<String> = None;
    let mut rest = raw;
    if let Some(i) = raw.find("://") {
        let s = raw[..i].to_lowercase();
        rest = &raw[i + 3..];
        if s != "http" && s != "https" {
            return Err(PairingError::BadScheme);
        }
        scheme = Some(s);
    }
    let rest = rest.split(['?', '#']).next().unwrap_or("");
    let (authority, path) = match rest.find('/') {
        Some(i) => (&rest[..i], &rest[i..]),
        None => (rest, ""),
    };
    let authority = authority.rsplit('@').next().unwrap_or("");
    if authority.is_empty() || authority.chars().any(char::is_whitespace) || path.chars().any(char::is_whitespace) {
        return Err(PairingError::BadUrl);
    }
    let host;
    let port: Option<&str>;
    if authority.starts_with('[') {
        let end = authority.find(']').ok_or(PairingError::BadUrl)?;
        let literal = authority[1..end].to_lowercase();
        if literal.is_empty() || !is_ipv6(&literal) || !literal.contains(':') {
            return Err(PairingError::BadUrl);
        }
        let after = &authority[end + 1..];
        port = if after.is_empty() {
            None
        } else if let Some(p) = after.strip_prefix(':') {
            Some(p)
        } else {
            return Err(PairingError::BadUrl);
        };
        host = format!("[{literal}]");
    } else if authority.matches(':').count() >= 2 {
        let literal = authority.to_lowercase();
        if !is_ipv6(&literal) {
            return Err(PairingError::BadUrl);
        }
        port = None;
        host = format!("[{literal}]");
    } else {
        let name = authority.split(':').next().unwrap_or("").to_lowercase();
        port = authority.split_once(':').map(|(_, p)| p);
        if !is_host_name(&name) || name.starts_with('.') || name.starts_with('-') {
            return Err(PairingError::BadUrl);
        }
        host = name;
    }
    let port_number = match port {
        Some(p) => Some(
            p.parse::<u32>()
                .ok()
                .filter(|_| is_port(p))
                .filter(|n| (1..=65535).contains(n))
                .ok_or(PairingError::BadPort)?,
        ),
        None => (scheme.is_none()).then_some(DEFAULT_PORT as u32),
    };
    let base = format!(
        "{}://{host}{}",
        scheme.as_deref().unwrap_or("http"),
        port_number.map(|n| format!(":{n}")).unwrap_or_default()
    );
    let segments: Vec<String> = path.split('/').filter(|s| !s.is_empty()).map(String::from).collect();
    if !allow_path && !segments.is_empty() {
        return Err(PairingError::BadUrl);
    }
    Ok((base, segments))
}

/// Query parameters, percent-decoded (`+` stays `+`); the first of a repeated name wins.
fn query_params(query: &str) -> Vec<(String, String)> {
    let mut out: Vec<(String, String)> = vec![];
    for part in query.split('&').filter(|p| !p.is_empty()) {
        let (k, v) = part.split_once('=').unwrap_or((part, ""));
        let (k, v) = (percent_decode(k), percent_decode(v));
        if !out.iter().any(|(n, _)| *n == k) {
            out.push((k, v));
        }
    }
    out
}

fn percent_decode(s: &str) -> String {
    if !s.contains('%') {
        return s.to_string();
    }
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        let hex = |x: u8| (x as char).to_digit(16);
        if b[i] == b'%' && i + 2 < b.len() {
            if let (Some(h), Some(l)) = (hex(b[i + 1]), hex(b[i + 2])) {
                out.push((h * 16 + l) as u8);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

// MARK: yorin.json

/// One engine of `yorin.json`, as the clients show it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Engine {
    pub id: String,
    pub status: String,
    pub extensions: Option<u64>,
    pub version: Option<String>,
    pub download_bytes: Option<u64>,
    pub error: Option<String>,
}

impl Engine {
    pub fn usable(&self) -> bool {
        self.status == "running"
    }

    pub fn label(&self) -> &'static str {
        if self.id == CLOUDSTREAM {
            "CloudStream"
        } else {
            "Mihon"
        }
    }

    pub fn message_key(&self) -> String {
        if !self.usable() {
            format!("yorinServer.engine.{}", self.status)
        } else if self.id == CLOUDSTREAM {
            "yorinServer.engine.extensions".into()
        } else if self.id == SUWAYOMI {
            "yorinServer.engine.suwayomiVersion".into()
        } else {
            "yorinServer.engine.running".into()
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InfoRead {
    pub remote_id: Option<String>,
    pub name: String,
    pub version: Option<String>,
    pub api_version: u64,
    /// Empty when [`InfoRead::needs_update`].
    pub engines: Vec<Engine>,
}

impl InfoRead {
    pub fn needs_update(&self) -> bool {
        self.api_version > SUPPORTED_API_VERSION
    }

    pub fn engine_labels(&self) -> Vec<&'static str> {
        let mut out: Vec<&'static str> = vec![];
        for e in &self.engines {
            if !out.contains(&e.label()) {
                out.push(e.label());
            }
        }
        out
    }
}

fn string(v: &Value, key: &str) -> Option<String> {
    v.get(key).and_then(Value::as_str).map(String::from)
}

/// A whole number >= 0 (a JSON number, not a string).
fn count(v: &Value, key: &str) -> Option<u64> {
    match v.get(key)? {
        Value::Number(n) => n.as_u64(),
        _ => None,
    }
}

/// The body of `GET /yorin.json` answered with 200; None when it isn't a Yorin server's.
pub fn parse_info(body: &str) -> Option<InfoRead> {
    let root: Value = serde_json::from_str(body).ok()?;
    root.as_object()?;
    let api_version = count(&root, "apiVersion").filter(|n| *n >= 1)?;
    let remote_id = string(&root, "serverId")
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let name = string(&root, "name")
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| DEFAULT_NAME.into());
    let version = string(&root, "version");
    let mut read = InfoRead {
        remote_id,
        name,
        version,
        api_version,
        engines: vec![],
    };
    if read.needs_update() {
        return Some(read);
    }
    let mut by_id: Vec<Engine> = vec![];
    for e in root.get("engines").and_then(Value::as_array).into_iter().flatten() {
        if !e.is_object() {
            continue;
        }
        let Some(id) =
            string(e, "id").filter(|id| ENGINES.contains(&id.as_str()) && !by_id.iter().any(|x| x.id == *id))
        else {
            continue;
        };
        by_id.push(Engine {
            status: string(e, "status")
                .filter(|s| STATUSES.contains(&s.as_str()))
                .unwrap_or_else(|| "unknown".into()),
            extensions: if id == CLOUDSTREAM {
                count(e, "extensions")
            } else {
                None
            },
            version: if id == SUWAYOMI { string(e, "version") } else { None },
            download_bytes: if id == SUWAYOMI {
                count(e, "downloadBytes")
            } else {
                None
            },
            error: string(e, "error"),
            id,
        });
    }
    read.engines = ENGINES
        .iter()
        .filter_map(|id| by_id.iter().find(|e| e.id == *id).cloned())
        .collect();
    Some(read)
}

// MARK: URLs and ids

/// The URLs and ids of a server at `base_url` reached with `token`.
pub struct Urls {
    pub base_url: String,
    token: String,
}

impl Urls {
    pub fn new(base_url: &str, token: &str) -> Self {
        Self {
            base_url: base_url.trim_end_matches('/').to_string(),
            token: token.to_string(),
        }
    }

    fn token_base(&self) -> String {
        format!("{}/{}", self.base_url, self.token)
    }

    pub fn server_id(&self) -> i64 {
        server_id(&self.base_url)
    }

    pub fn info(&self) -> String {
        format!("{}/yorin.json", self.base_url)
    }

    pub fn bridge_status(&self) -> String {
        format!("{}/status", self.token_base())
    }

    pub fn bridge_repos(&self) -> String {
        format!("{}/repos", self.token_base())
    }

    pub fn bridge_addons(&self) -> String {
        format!("{}/addons", self.token_base())
    }

    pub fn suwayomi_base(&self) -> String {
        format!("{}/suwayomi", self.token_base())
    }

    pub fn suwayomi_graphql(&self) -> String {
        format!("{}/api/graphql", self.suwayomi_base())
    }

    pub fn mihon_call(&self) -> String {
        format!("{}/mihon/call", self.token_base())
    }

    /// The Suwayomi record's id, from the token-free base, so a token reset keeps its source ids.
    pub fn suwayomi_server_id_key(&self) -> String {
        format!("suwayomi/{}/suwayomi/", self.base_url)
    }

    pub fn suwayomi_server_id(&self) -> i64 {
        id_of_key(&self.suwayomi_server_id_key())
    }

    pub fn manifest_url(&self, internal_name: &str) -> String {
        format!("{}/x/{}/manifest.json", self.token_base(), path_segment(internal_name))
    }

    pub fn addon_key(&self, internal_name: &str) -> String {
        addon_key(self.server_id(), internal_name)
    }
}

/// `yorin-server://<serverId>/<internalName>`.
pub fn addon_key(server_id: i64, internal_name: &str) -> String {
    format!("{ADDON_KEY_SCHEME}{server_id}/{internal_name}")
}

fn path_segment(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

// MARK: the state of a connection

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum State {
    Connected,
    Unreachable,
    NotYorinServer,
    UpdateYorin,
    DifferentServer,
    NeedsToken,
    WrongToken,
    EngineOff,
    Starting,
    ServerError,
}

impl State {
    pub fn code(self) -> &'static str {
        match self {
            Self::Connected => "connected",
            Self::Unreachable => "unreachable",
            Self::NotYorinServer => "notYorinServer",
            Self::UpdateYorin => "updateYorin",
            Self::DifferentServer => "differentServer",
            Self::NeedsToken => "needsToken",
            Self::WrongToken => "wrongToken",
            Self::EngineOff => "engineOff",
            Self::Starting => "starting",
            Self::ServerError => "serverError",
        }
    }

    pub fn message_key(self) -> String {
        format!("yorinServer.state.{}", self.code())
    }

    /// The server's sources and add-ons stay and show as Paused.
    pub fn paused(self) -> bool {
        self != Self::Connected
    }
}

/// An HTTP answer, or `status: None` when none came (refused, timeout, no route).
#[derive(Debug, Clone, Default)]
pub struct Answer {
    pub status: Option<u16>,
    pub body: String,
}

/// The engine whose request checks the token, or None when none is usable.
pub fn probe_engine(info: &InfoRead) -> Option<&'static str> {
    PROBE_ORDER
        .iter()
        .copied()
        .find(|id| info.engines.iter().any(|e| e.id == *id && e.usable()))
}

/// The engines usable once connected, in server-info order.
pub fn ready_engines(info: &InfoRead) -> Vec<String> {
    info.engines
        .iter()
        .filter(|e| e.usable())
        .map(|e| e.id.clone())
        .collect()
}

/// Where the check of `GET /yorin.json` and, when one was sent, the token probe end.
pub fn state(saved_remote_id: Option<&str>, has_token: bool, info: &Answer, probe: Option<&Answer>) -> State {
    let Some(status) = info.status else {
        return State::Unreachable;
    };
    if status != 200 {
        return State::NotYorinServer;
    }
    let Some(read) = parse_info(&info.body) else {
        return State::NotYorinServer;
    };
    if read.needs_update() {
        return State::UpdateYorin;
    }
    if let (Some(saved), Some(remote)) = (saved_remote_id, read.remote_id.as_deref()) {
        if saved != remote {
            return State::DifferentServer;
        }
    }
    if !has_token {
        return State::NeedsToken;
    }
    if probe_engine(&read).is_none() {
        return if read
            .engines
            .iter()
            .any(|e| e.status == "downloading" || e.status == "starting")
        {
            State::Starting
        } else {
            State::EngineOff
        };
    }
    let Some(status) = probe.and_then(|p| p.status) else {
        return State::Unreachable;
    };
    match status {
        200..=299 => State::Connected,
        404 => State::WrongToken,
        503 => State::EngineOff,
        _ => State::ServerError,
    }
}

// MARK: pasted repository links

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RepoKind {
    Mihon,
    CloudStream,
    NeedsBody,
    NeedsPluginList,
    None,
}

impl RepoKind {
    pub fn code(self) -> &'static str {
        match self {
            Self::Mihon => "mihon",
            Self::CloudStream => "cloudstream",
            Self::NeedsBody => "needsBody",
            Self::NeedsPluginList => "needsPluginList",
            Self::None => "none",
        }
    }
}

const MIHON_LINKS: [&str; 2] = ["tachiyomi://add-repo", "mihon://extension-store"];

/// What a pasted link is for the server, from its text alone: the kind and the repository URL.
pub fn classify_link(link: &str) -> (RepoKind, Option<String>) {
    let raw = link.trim();
    let lower = raw.to_lowercase();
    if lower.starts_with("cloudstreamrepo://") {
        let rest = &raw["cloudstreamrepo://".len()..];
        let l = rest.to_lowercase();
        let url = if l.starts_with("http://") || l.starts_with("https://") {
            rest.to_string()
        } else {
            format!("https://{rest}")
        };
        return (RepoKind::CloudStream, Some(url));
    }
    for prefix in MIHON_LINKS {
        if lower.starts_with(prefix)
            && lower[prefix.len()..]
                .chars()
                .next()
                .is_none_or(|c| c == '/' || c == '?')
        {
            let query = raw.split_once('?').map(|(_, q)| q).unwrap_or("");
            let url = query_params(query)
                .into_iter()
                .find(|(k, _)| k == "url")
                .map(|(_, v)| v.trim().to_string())
                .unwrap_or_default();
            return if url.is_empty() {
                (RepoKind::None, None)
            } else {
                (RepoKind::Mihon, Some(url))
            };
        }
    }
    let l = raw.to_lowercase();
    if (l.starts_with("http://") || l.starts_with("https://"))
        && l.split("://").nth(1).is_some_and(|r| !r.is_empty())
        && !raw.chars().any(char::is_whitespace)
    {
        return (RepoKind::NeedsBody, Some(raw.to_string()));
    }
    (RepoKind::None, None)
}

fn is_cloudstream_entry(e: &Value) -> bool {
    let Some(o) = e.as_object() else { return false };
    if o.contains_key("internalName") {
        return true;
    }
    let Some(url) = o.get("url").and_then(Value::as_str) else {
        return false;
    };
    url.split(['?', '#'])
        .next()
        .unwrap_or("")
        .to_lowercase()
        .ends_with(".cs3")
}

/// What `url` answered (`body`); for a `repo.json` with plugin lists, `plugin_list` is its first list once read.
/// [`RepoKind::NeedsPluginList`] comes with the list's URL.
pub fn classify_body(url: &str, body: &str, plugin_list: Option<&str>) -> (RepoKind, Option<String>) {
    let none = (RepoKind::None, None);
    let Ok(root) = serde_json::from_str::<Value>(body) else {
        return none;
    };
    match &root {
        Value::Array(list) => {
            let objects: Vec<&Value> = list.iter().filter(|v| v.is_object()).collect();
            if objects.iter().any(|o| o.get("pkg").is_some() && o.get("apk").is_some()) {
                (RepoKind::Mihon, None)
            } else if objects.iter().any(|o| is_cloudstream_entry(o)) {
                (RepoKind::CloudStream, None)
            } else {
                none
            }
        }
        Value::Object(o) => {
            let legacy = o
                .get("meta")
                .and_then(|m| m.get("signingKeyFingerprint"))
                .is_some_and(Value::is_string);
            let store = o.get("signingKey").is_some_and(Value::is_string)
                && (o.contains_key("extensionList") || o.contains_key("extensionListUrl"));
            if legacy || store {
                return (RepoKind::Mihon, None);
            }
            let Some(lists) = o.get("pluginLists").and_then(Value::as_array) else {
                return none;
            };
            let Some(first) = lists
                .iter()
                .filter_map(|e| e.as_str())
                .map(str::trim)
                .find(|s| !s.is_empty())
            else {
                return none;
            };
            match plugin_list {
                None => {
                    let resolved = url::Url::parse(url)
                        .ok()
                        .and_then(|u| u.join(first).ok())
                        .map(|u| u.to_string())
                        .unwrap_or_else(|| first.to_string());
                    (RepoKind::NeedsPluginList, Some(resolved))
                }
                Some(text) => match serde_json::from_str::<Value>(text) {
                    Ok(Value::Array(list)) if list.iter().any(is_cloudstream_entry) => (RepoKind::CloudStream, None),
                    _ => none,
                },
            }
        }
        _ => none,
    }
}
