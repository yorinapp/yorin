//! The app's side of what the Yorin server offers for extension repositories: the CloudStream Bridge v1
//! (`GET|POST|DELETE repos`, `POST extensions/install|update`, `DELETE extensions/<internalName>`, `GET addons`) and,
//! for Aniyomi anime extensions, the server's extension host (`POST mihon/call`: `repo`, `install`, `installed`,
//! `uninstall`). Both come out as the same [`ServerRepo`] / [`ServerExtension`] rows, so one page lists either.
//!
//! Parsing is pure (tests below, on made-up bodies); [`Bridge`] only sends the requests through the app's network
//! client, whose trusted origin the caller has set for the server.

use std::sync::Arc;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use specta::Type;
use yorin_net::{user::UserNet, Net, NetError, Request};

pub const FAMILY_CLOUDSTREAM: &str = "cloudstream";
pub const FAMILY_ANIYOMI: &str = "aniyomi";
pub const FAMILY_MIHON: &str = "mihon";
/// Hosted formats the JVM host runs (`hosted.repo` / `hosted.install`): a Kotatsu parsers file, a Shosetsu repository
/// and the APK/JAR entries of an IReader index.
pub const FAMILY_KOTATSU: &str = "kotatsu";
pub const FAMILY_SHOSETSU: &str = "shosetsu";
pub const FAMILY_IREADER: &str = "ireader";

/// Whether `family` is one of the hosted formats.
pub fn is_hosted(family: &str) -> bool {
    matches!(family, FAMILY_KOTATSU | FAMILY_SHOSETSU | FAMILY_IREADER)
}

/// What can go wrong talking to the server about extensions. Messages are for the user.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum BridgeError {
    /// The server can't be reached.
    #[error("{0}")]
    Network(String),
    /// The server answered with an error (its own message).
    #[error("{0}")]
    Server(String),
    /// A site's own answer through the extension host (`error.http`): it may be a check to solve.
    #[error("{message}")]
    Http { message: String, http: HttpInfo },
    /// An answer the app can't read.
    #[error("The Yorin server's answer couldn't be read: {0}")]
    Unreadable(String),
}

/// What the server saw of a site's answer: status, key headers and a snippet of the body (at most 2 KB).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HttpInfo {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub snippet: String,
    /// The server's own verdict: a Cloudflare check.
    pub cloudflare: bool,
}

/// `error.http` of an extension host error.
pub fn parse_http(http: &Value) -> Option<HttpInfo> {
    let status = http.get("status").and_then(Value::as_u64)? as u16;
    let headers = match http.get("headers") {
        Some(Value::Object(m)) => m
            .iter()
            .filter_map(|(k, v)| Some((k.clone(), v.as_str()?.to_string())))
            .collect(),
        Some(Value::Array(a)) => a
            .iter()
            .filter_map(|p| {
                let p = p.as_array()?;
                Some((p.first()?.as_str()?.to_string(), p.get(1)?.as_str()?.to_string()))
            })
            .collect(),
        _ => vec![],
    };
    Some(HttpInfo {
        status,
        headers,
        snippet: http
            .get("snippet")
            .or_else(|| http.get("body"))
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
        cloudflare: http.get("cloudflare").and_then(Value::as_bool) == Some(true),
    })
}

/// One extension of a repository, as the page shows it.
#[derive(Debug, Clone, PartialEq, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ServerExtension {
    /// CloudStream: the internal name. Aniyomi: the package name.
    pub id: String,
    pub name: String,
    pub version: String,
    pub installed: bool,
    pub has_update: bool,
    pub language: Option<String>,
    pub icon_url: Option<String>,
    pub description: Option<String>,
    /// What it offers (CloudStream's TV types: Movie, TvSeries, Anime, ...).
    pub kinds: Vec<String>,
    /// The extension's site is down (CloudStream's status 0).
    pub down: bool,
    /// Why an installed extension didn't load.
    pub error: Option<String>,
    pub has_settings: bool,
    /// CloudStream: the extension also looks for streams of regular titles (IMDb ids) from search and other
    /// sources. `None` when the server doesn't say (an older engine, or not a CloudStream extension).
    pub use_for_other_titles: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ServerRepo {
    /// `cloudstream`, `aniyomi` or `mihon`.
    pub family: String,
    pub url: String,
    pub name: String,
    pub description: Option<String>,
    pub extensions: Vec<ServerExtension>,
}

/// An installed CloudStream extension's settings (`GET|POST extensions/<name>/settings`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ExtensionSettings {
    pub internal_name: String,
    /// Whether it looks for streams of regular titles too.
    pub use_for_other_titles: bool,
    /// What it is when never set (on for extensions that list films or series and can search).
    pub use_for_other_titles_default: bool,
}

/// `GET|POST extensions/<name>/settings`.
pub fn parse_settings(body: &[u8]) -> Result<ExtensionSettings, BridgeError> {
    serde_json::from_slice(body).map_err(unreadable)
}

/// An add-on the server lists (`GET addons`).
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerAddon {
    pub internal_name: String,
    pub manifest_url: String,
}

// MARK: parsing

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawExtension {
    internal_name: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    version: i64,
    installed_version: Option<i64>,
    #[serde(default)]
    tv_types: Vec<String>,
    language: Option<String>,
    icon_url: Option<String>,
    description: Option<String>,
    #[serde(default)]
    status: i64,
    #[serde(default)]
    has_settings: bool,
    error: Option<String>,
    use_for_other_titles: Option<bool>,
}

#[derive(Deserialize)]
struct RawRepo {
    url: String,
    #[serde(default)]
    name: String,
    description: Option<String>,
    #[serde(default)]
    extensions: Vec<RawExtension>,
}

impl From<RawExtension> for ServerExtension {
    fn from(e: RawExtension) -> Self {
        ServerExtension {
            has_update: e.installed_version.is_some_and(|v| v < e.version),
            installed: e.installed_version.is_some(),
            version: e.version.to_string(),
            name: if e.name.is_empty() {
                e.internal_name.clone()
            } else {
                e.name
            },
            id: e.internal_name,
            language: e.language.filter(|l| !l.is_empty()),
            icon_url: e.icon_url.filter(|u| !u.is_empty()),
            description: e.description.filter(|d| !d.is_empty()),
            kinds: e.tv_types,
            down: e.status == 0,
            error: e.error.filter(|m| !m.is_empty()),
            has_settings: e.has_settings,
            use_for_other_titles: e.use_for_other_titles,
        }
    }
}

impl From<RawRepo> for ServerRepo {
    fn from(r: RawRepo) -> Self {
        ServerRepo {
            family: FAMILY_CLOUDSTREAM.into(),
            name: if r.name.is_empty() { r.url.clone() } else { r.name },
            url: r.url,
            description: r.description.filter(|d| !d.is_empty()),
            extensions: r.extensions.into_iter().map(Into::into).collect(),
        }
    }
}

fn unreadable(e: serde_json::Error) -> BridgeError {
    BridgeError::Unreadable(e.to_string())
}

/// `GET repos`: the server's CloudStream repositories.
pub fn parse_repos(body: &[u8]) -> Result<Vec<ServerRepo>, BridgeError> {
    let list: Vec<RawRepo> = serde_json::from_slice(body).map_err(unreadable)?;
    Ok(list.into_iter().map(Into::into).collect())
}

/// `POST repos`: the repository just added.
pub fn parse_repo(body: &[u8]) -> Result<ServerRepo, BridgeError> {
    let raw: RawRepo = serde_json::from_slice(body).map_err(unreadable)?;
    Ok(raw.into())
}

/// `POST extensions/install|update`: the extension afterwards.
pub fn parse_extension(body: &[u8]) -> Result<ServerExtension, BridgeError> {
    let raw: RawExtension = serde_json::from_slice(body).map_err(unreadable)?;
    Ok(raw.into())
}

/// The message in a `{"error": "..."}` body (Bridge) or `{"error": {"message": "..."}}` (the extension host).
pub fn error_message(body: &[u8]) -> Option<String> {
    let v: Value = serde_json::from_slice(body).ok()?;
    let e = v.get("error")?;
    e.as_str()
        .or_else(|| e.get("message").and_then(Value::as_str))
        .map(str::to_string)
}

/// The `result` of an extension host answer, or its error. An `error.http` (a site's answer) puts its status in the
/// message, and a Cloudflare one says so.
pub fn parse_call(body: &[u8]) -> Result<Value, BridgeError> {
    let v: Value = serde_json::from_slice(body).map_err(unreadable)?;
    if let Some(e) = v.get("error") {
        let mut msg = e
            .get("message")
            .and_then(Value::as_str)
            .or_else(|| e.as_str())
            .unwrap_or("The extension host refused the request")
            .to_string();
        if let Some(http) = e.get("http") {
            if let Some(status) = http.get("status").and_then(Value::as_i64) {
                msg = format!("{msg} (HTTP {status})");
            }
            if http.get("cloudflare").and_then(Value::as_bool) == Some(true) {
                msg.push_str(": the site asks for a Cloudflare check");
            }
        }
        return Err(match e.get("http").and_then(parse_http) {
            Some(http) => BridgeError::Http { message: msg, http },
            None => BridgeError::Server(msg),
        });
    }
    v.get("result")
        .cloned()
        .ok_or_else(|| BridgeError::Unreadable("no result".into()))
}

fn s(v: &Value, k: &str) -> Option<String> {
    v.get(k)
        .and_then(Value::as_str)
        .filter(|x| !x.is_empty())
        .map(String::from)
}

/// Mihon's extensions-lib versions the host runs (`ExtensionSupport.SUPPORTED_LIB_VERSIONS`).
const MIHON_LIB_VERSIONS: [f64; 2] = [1.4, 1.6];

/// An Aniyomi repository: the `repo` answer (`{store, extensions}`) with the host's `installed` list. Only anime
/// extensions are listed.
pub fn aniyomi_repo(url: &str, repo: &Value, installed: &Value) -> ServerRepo {
    host_repo(FAMILY_ANIYOMI, "anime", url, repo, installed)
}

/// A Mihon repository (any index format the host reads: index_v2 `index.pb`, `repo.json`, `index.min.json`): only
/// manga extensions are listed, and one built for an extensions library the host doesn't run is marked "Not
/// supported" (its `error`).
pub fn mihon_repo(url: &str, repo: &Value, installed: &Value) -> ServerRepo {
    host_repo(FAMILY_MIHON, "manga", url, repo, installed)
}

fn host_repo(family: &str, code: &str, url: &str, repo: &Value, installed: &Value) -> ServerRepo {
    let have: Vec<(&str, i64)> = installed
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|e| {
                    Some((
                        e.get("pkgName")?.as_str()?,
                        e.get("versionCode").and_then(Value::as_i64)?,
                    ))
                })
                .collect()
        })
        .unwrap_or_default();
    let store = repo.get("store").cloned().unwrap_or(Value::Null);
    let extensions = repo
        .get("extensions")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .filter(|e| e.get("family").and_then(Value::as_str) == Some(code))
                .filter_map(|e| {
                    let pkg = s(e, "pkg")?;
                    let version_code = e.get("versionCode").and_then(Value::as_i64).unwrap_or(0);
                    let mine = have.iter().find(|(p, _)| *p == pkg).map(|(_, c)| *c);
                    let lib = e.get("libVersion").and_then(Value::as_f64);
                    let error = (family == FAMILY_MIHON
                        && lib.is_some_and(|l| !MIHON_LIB_VERSIONS.iter().any(|v| (v - l).abs() < 1e-6)))
                    .then(|| {
                        format!(
                            "Built for extension library {}; this server runs 1.4 and 1.6",
                            lib.unwrap_or_default()
                        )
                    });
                    Some(ServerExtension {
                        name: s(e, "name").unwrap_or_else(|| pkg.clone()),
                        id: pkg,
                        version: s(e, "versionName").unwrap_or_else(|| version_code.to_string()),
                        installed: mine.is_some(),
                        has_update: mine.is_some_and(|c| c < version_code),
                        language: s(e, "lang"),
                        icon_url: s(e, "iconUrl"),
                        description: None,
                        kinds: vec![],
                        down: false,
                        error,
                        has_settings: false,
                        use_for_other_titles: None,
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    ServerRepo {
        family: family.into(),
        url: url.to_string(),
        name: s(&store, "name").unwrap_or_else(|| url.to_string()),
        description: s(&store, "website"),
        extensions,
    }
}

/// A hosted repository (`hosted.repo` answer `{name, url, entries}`) as the repository page lists it. An IReader
/// entry's id is its package; a Shosetsu one's its own id.
pub fn hosted_repo(family: &str, url: &str, repo: &Value) -> ServerRepo {
    let extensions = repo
        .get("entries")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .filter_map(|e| {
                    let id = if family == FAMILY_IREADER {
                        s(e, "pkg").or_else(|| s(e, "id"))
                    } else {
                        s(e, "id")
                    }?;
                    let installed = e.get("installed").and_then(Value::as_bool).unwrap_or(false);
                    let latest = s(e, "version").unwrap_or_default();
                    let mine = s(e, "installedVersion");
                    // An IReader entry with neither an APK nor a JAR is a JS source: the novel host runs it.
                    let hostable = family != FAMILY_IREADER || s(e, "apkUrl").is_some() || s(e, "jarUrl").is_some();
                    if !hostable {
                        return None;
                    }
                    Some(ServerExtension {
                        name: s(e, "name").unwrap_or_else(|| id.clone()),
                        id,
                        version: latest.clone(),
                        installed,
                        has_update: installed && mine.as_deref().is_some_and(|m| m != latest),
                        language: s(e, "lang"),
                        icon_url: s(e, "iconUrl"),
                        description: None,
                        kinds: vec![],
                        down: false,
                        error: None,
                        has_settings: false,
                        use_for_other_titles: None,
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    ServerRepo {
        family: family.into(),
        url: s(repo, "url").unwrap_or_else(|| url.to_string()),
        name: s(repo, "name").unwrap_or_else(|| url.to_string()),
        description: None,
        extensions,
    }
}

/// The `hosted.install` arguments for the entry `id` of a `hosted.repo` answer, or None when it isn't listed.
pub fn hosted_install_args(family: &str, url: &str, repo: &Value, id: &str) -> Option<Value> {
    match family {
        FAMILY_SHOSETSU => {
            let listed = repo
                .get("entries")?
                .as_array()?
                .iter()
                .any(|e| s(e, "id").as_deref() == Some(id));
            listed.then(|| json!({ "format": family, "repoUrl": url, "id": id }))
        }
        FAMILY_IREADER => {
            let e = repo
                .get("entries")?
                .as_array()?
                .iter()
                .find(|e| s(e, "pkg").or_else(|| s(e, "id")).as_deref() == Some(id))?;
            let mut args = json!({ "format": family, "pkg": id });
            if let Some(jar) = s(e, "jarUrl") {
                args["jarUrl"] = json!(jar);
            } else {
                args["apkUrl"] = json!(s(e, "apkUrl")?);
            }
            Some(args)
        }
        _ => None,
    }
}

/// A Kotatsu parsers file's stem (`name.jar` gives `name`), the host's `kotatsu:<stem>` package.
pub fn kotatsu_stem(url: &str) -> String {
    let path = url.split(['?', '#']).next().unwrap_or(url);
    let file = path.rsplit('/').next().unwrap_or(path);
    file.strip_suffix(".jar")
        .or_else(|| file.strip_suffix(".JAR"))
        .unwrap_or(file)
        .to_string()
}

/// The page of a Kotatsu parsers file: the one extension its address installs.
pub fn kotatsu_repo(url: &str, installed: &Value) -> ServerRepo {
    let pkg = format!("kotatsu:{}", kotatsu_stem(url));
    let found = installed
        .as_array()
        .and_then(|a| a.iter().find(|e| s(e, "pkgName").as_deref() == Some(pkg.as_str())));
    let name = found.and_then(|e| s(e, "name")).unwrap_or_else(|| kotatsu_stem(url));
    ServerRepo {
        family: FAMILY_KOTATSU.into(),
        url: url.to_string(),
        name: name.clone(),
        description: None,
        extensions: vec![ServerExtension {
            id: pkg,
            name,
            version: found.and_then(|e| s(e, "versionName")).unwrap_or_default(),
            installed: found.is_some(),
            has_update: false,
            language: None,
            icon_url: None,
            description: None,
            kinds: vec![],
            down: false,
            error: None,
            has_settings: false,
            use_for_other_titles: None,
        }],
    }
}

/// The `install` arguments for the Aniyomi extension `pkg` of a `repo` answer, or None when it isn't listed.
pub fn aniyomi_install_args(repo: &Value, pkg: &str) -> Option<Value> {
    let e = repo
        .get("extensions")?
        .as_array()?
        .iter()
        .find(|e| e.get("pkg").and_then(Value::as_str) == Some(pkg))?;
    let keys: Vec<String> = s(repo.get("store")?, "signingKey").into_iter().collect();
    Some(json!({ "apkUrl": s(e, "apkUrl")?, "signingKeys": keys, "pkgName": pkg }))
}

/// The server's add-on list without the Aniyomi ones, which `GET addons` appends (`internalName` `aniyomi:<pkg>`).
pub fn aniyomi_addon(internal_name: &str) -> bool {
    internal_name.starts_with("aniyomi:")
}

// MARK: requests

/// The server's extension endpoints, at `http://<host>:<port>/<token>`.
pub struct Bridge {
    net: Arc<UserNet>,
    base: String,
    /// The source client and the site address of the source the calls are for: a check the site shows is solved
    /// there (hidden window, then the sheet) and the call goes again once.
    site: Option<(Arc<Net>, String)>,
}

/// Calls that never open a check: not a site's page (images are many and follow the page calls that did).
fn opens_check(method: &str) -> bool {
    !matches!(
        method,
        "image"
            | "installed"
            | "repo"
            | "install"
            | "uninstall"
            | "cookies"
            | "userAgent"
            | "hosted.repo"
            | "hosted.install"
    )
}

/// Placeholder error between the gate and the real one kept on the side.
const KEPT: &str = "\u{0}kept";

/// The cookies the jar holds for `site`, as the `Cookie` pairs the server's `cookies` call takes.
fn clearance_pairs(net: &Net, site: &str) -> Vec<(String, String)> {
    url::Url::parse(site)
        .map(|u| net.jar.cookies_for(&u))
        .unwrap_or_default()
}

static PUSHED: std::sync::Mutex<Vec<(String, String)>> = std::sync::Mutex::new(Vec::new());

fn net_error(e: NetError) -> BridgeError {
    BridgeError::Network(e.to_string())
}

fn encode(s: &str) -> String {
    url::form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

impl Bridge {
    pub fn new(net: Arc<UserNet>, base: impl Into<String>) -> Self {
        Self {
            net,
            base: base.into().trim_end_matches('/').to_string(),
            site: None,
        }
    }

    /// Calls for the source at `site_url`, with its checks handled through `net`.
    pub fn with_site(mut self, net: Arc<Net>, site_url: impl Into<String>) -> Self {
        self.site = Some((net, site_url.into()));
        self
    }

    /// Hands the cookies the app holds for the site (a solved check's, HttpOnly ones too) and the User-Agent of the
    /// web view that solved it to the server, when they changed since the last time.
    async fn push_clearance(&self, net: &Net, site: &str) {
        let pairs = clearance_pairs(net, site);
        if !pairs.iter().any(|(n, _)| n == "cf_clearance") {
            return;
        }
        let host = url::Url::parse(site)
            .ok()
            .and_then(|u| u.host_str().map(str::to_ascii_lowercase))
            .unwrap_or_default();
        let agent = net.user_agent_for(&host);
        let key = format!("{}|{host}", self.base);
        let print = format!(
            "{agent}|{}",
            pairs
                .iter()
                .map(|(n, v)| format!("{n}={v}"))
                .collect::<Vec<_>>()
                .join(";")
        );
        {
            let pushed = PUSHED.lock().unwrap_or_else(|e| e.into_inner());
            if pushed.iter().any(|(k, p)| *k == key && *p == print) {
                return;
            }
        }
        let set: Vec<Value> = pairs.iter().map(|(n, v)| json!([n, v])).collect();
        if self
            .call_once("cookies", json!({ "url": site, "set": set }))
            .await
            .is_err()
        {
            return;
        }
        let _ = self.call_once("userAgent", json!({ "set": agent })).await;
        let mut pushed = PUSHED.lock().unwrap_or_else(|e| e.into_inner());
        pushed.retain(|(k, _)| *k != key);
        pushed.push((key, print));
    }

    async fn send(&self, method: &str, path: &str, body: Option<Value>) -> Result<Vec<u8>, BridgeError> {
        let mut req = Request::get(format!("{}/{path}", self.base));
        req.method = method.into();
        req.timeout = Some(std::time::Duration::from_secs(60));
        if let Some(b) = body {
            // A large library (Kotatsu parsers) takes over a minute to convert and load the first time.
            if matches!(b["method"].as_str(), Some("install" | "hosted.install")) {
                req.timeout = Some(yorin_net::PATIENT_TIMEOUT);
                req.patient = true;
            }
            req = req.header("Content-Type", "application/json");
            req.body = Some(b.to_string().into_bytes());
        }
        let resp = self.net.send(req).await.map_err(net_error)?;
        if (200..300).contains(&resp.status) {
            return Ok(resp.body.to_vec());
        }
        if let Ok(v) = serde_json::from_slice::<Value>(&resp.body) {
            if v.get("error").is_some_and(|e| e.get("http").is_some()) {
                parse_call(&resp.body)?;
            }
        }
        Err(BridgeError::Server(error_message(&resp.body).unwrap_or_else(
            || match resp.status {
                404 => "The Yorin server doesn't have that (or its engine is off).".to_string(),
                503 => "That part of the Yorin server isn't running.".to_string(),
                n => format!("The Yorin server answered HTTP {n}."),
            },
        )))
    }

    // CloudStream (Bridge v1)

    pub async fn repos(&self, refresh: bool) -> Result<Vec<ServerRepo>, BridgeError> {
        let path = if refresh { "repos?refresh=1" } else { "repos" };
        parse_repos(&self.send("GET", path, None).await?)
    }

    pub async fn add_repo(&self, url: &str) -> Result<ServerRepo, BridgeError> {
        parse_repo(&self.send("POST", "repos", Some(json!({ "url": url }))).await?)
    }

    pub async fn remove_repo(&self, url: &str) -> Result<(), BridgeError> {
        self.send("DELETE", &format!("repos?url={}", encode(url)), None).await?;
        Ok(())
    }

    /// `action` is `install` or `update`.
    pub async fn extension(&self, action: &str, repo_url: &str, name: &str) -> Result<ServerExtension, BridgeError> {
        let body = json!({ "repoUrl": repo_url, "internalName": name });
        parse_extension(&self.send("POST", &format!("extensions/{action}"), Some(body)).await?)
    }

    pub async fn uninstall(&self, name: &str) -> Result<(), BridgeError> {
        self.send("DELETE", &format!("extensions/{}", encode(name)), None)
            .await?;
        Ok(())
    }

    pub async fn extension_settings(&self, name: &str) -> Result<ExtensionSettings, BridgeError> {
        parse_settings(
            &self
                .send("GET", &format!("extensions/{}/settings", encode(name)), None)
                .await?,
        )
    }

    /// `Some(on)` sets "Use for other titles"; `None` goes back to the extension's default.
    pub async fn set_extension_settings(
        &self,
        name: &str,
        use_for_other_titles: Option<bool>,
    ) -> Result<ExtensionSettings, BridgeError> {
        let body = json!({ "useForOtherTitles": use_for_other_titles });
        parse_settings(
            &self
                .send("POST", &format!("extensions/{}/settings", encode(name)), Some(body))
                .await?,
        )
    }

    pub async fn addons(&self) -> Result<Vec<ServerAddon>, BridgeError> {
        serde_json::from_slice(&self.send("GET", "addons", None).await?).map_err(unreadable)
    }

    // Aniyomi (the extension host)

    pub(crate) async fn call(&self, method: &str, args: Value) -> Result<Value, BridgeError> {
        let Some((net, site)) = self.site.as_ref().filter(|_| opens_check(method)) else {
            return self.call_once(method, args).await;
        };
        let kept: std::sync::Mutex<Option<BridgeError>> = std::sync::Mutex::new(None);
        let outcome = net
            .guard_site(site, || async {
                self.push_clearance(net, site).await;
                match self.call_once(method, args.clone()).await {
                    Ok(v) => Ok(v),
                    Err(e) => {
                        let verdict = match &e {
                            BridgeError::Http { http, .. } => net.judge_remote(
                                site,
                                http.status,
                                &http.headers,
                                http.snippet.as_bytes(),
                                http.cloudflare,
                            ),
                            _ => Ok(()),
                        };
                        *kept.lock().unwrap_or_else(|p| p.into_inner()) = Some(e);
                        Err(verdict.err().unwrap_or_else(|| NetError::Network(KEPT.into())))
                    }
                }
            })
            .await;
        match outcome {
            Ok(v) => Ok(v),
            Err(NetError::Network(m)) if m == KEPT => Err(kept
                .lock()
                .unwrap_or_else(|p| p.into_inner())
                .take()
                .unwrap_or_else(|| BridgeError::Server("The call failed".into()))),
            Err(e) => Err(BridgeError::Server(e.to_string())),
        }
    }

    async fn call_once(&self, method: &str, args: Value) -> Result<Value, BridgeError> {
        parse_call(
            &self
                .send("POST", "mihon/call", Some(json!({ "method": method, "args": args })))
                .await?,
        )
    }

    pub async fn aniyomi_repo(&self, url: &str) -> Result<ServerRepo, BridgeError> {
        let repo = self.call("repo", json!({ "url": url })).await?;
        let installed = self.call("installed", json!({})).await?;
        Ok(aniyomi_repo(url, &repo, &installed))
    }

    /// A Mihon repository through the host (`repo` resolves index_v2 and follows redirects).
    pub async fn mihon_repo(&self, url: &str) -> Result<ServerRepo, BridgeError> {
        let repo = self.call("repo", json!({ "url": url })).await?;
        let installed = self.call("installed", json!({})).await?;
        Ok(mihon_repo(url, &repo, &installed))
    }

    /// Installs or updates `pkg` from the repository at `url`. Returns the extension's icon address, when it has one.
    pub async fn host_install(&self, url: &str, pkg: &str) -> Result<Option<String>, BridgeError> {
        let repo = self.call("repo", json!({ "url": url })).await?;
        let args = aniyomi_install_args(&repo, pkg)
            .ok_or_else(|| BridgeError::Server("That extension isn't in the repository any more.".into()))?;
        let icon = repo
            .get("extensions")
            .and_then(Value::as_array)
            .and_then(|l| l.iter().find(|e| e.get("pkg").and_then(Value::as_str) == Some(pkg)))
            .and_then(|e| s(e, "iconUrl"));
        self.call("install", args).await?;
        Ok(icon)
    }

    /// A Shosetsu repository or an IReader index through the host (`hosted.repo`), with what is installed marked.
    pub async fn hosted_repo(&self, family: &str, url: &str) -> Result<ServerRepo, BridgeError> {
        if family == FAMILY_KOTATSU {
            let installed = self.call("installed", json!({})).await?;
            return Ok(kotatsu_repo(url, &installed));
        }
        let repo = self
            .call("hosted.repo", json!({ "format": family, "url": url }))
            .await?;
        Ok(hosted_repo(family, url, &repo))
    }

    /// Installs a hosted extension: a Kotatsu parsers file (`id` ignored), or entry `id` of the repository at `url`.
    /// Returns the icon address, when the entry has one.
    pub async fn hosted_install(&self, family: &str, url: &str, id: &str) -> Result<Option<String>, BridgeError> {
        if family == FAMILY_KOTATSU {
            self.call("hosted.install", json!({ "format": family, "url": url }))
                .await?;
            return Ok(None);
        }
        let repo = self
            .call("hosted.repo", json!({ "format": family, "url": url }))
            .await?;
        let args = hosted_install_args(family, url, &repo, id)
            .ok_or_else(|| BridgeError::Server("That extension isn't in the repository any more.".into()))?;
        let icon = repo
            .get("entries")
            .and_then(Value::as_array)
            .and_then(|l| {
                l.iter().find(|e| {
                    s(e, "pkg").or_else(|| s(e, "id")).as_deref() == Some(id) || s(e, "id").as_deref() == Some(id)
                })
            })
            .and_then(|e| s(e, "iconUrl"));
        self.call("hosted.install", args).await?;
        Ok(icon)
    }

    pub async fn aniyomi_install(&self, url: &str, pkg: &str) -> Result<(), BridgeError> {
        self.host_install(url, pkg).await.map(|_| ())
    }

    pub async fn host_uninstall(&self, pkg: &str) -> Result<(), BridgeError> {
        self.call("uninstall", json!({ "pkgName": pkg })).await?;
        Ok(())
    }

    pub async fn aniyomi_uninstall(&self, pkg: &str) -> Result<(), BridgeError> {
        self.host_uninstall(pkg).await
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const REPOS: &str = r#"[{"url":"https://repo.example.org/repo.json","name":"Example repo","description":"",
      "extensions":[
        {"internalName":"ExampleProvider","name":"Example","version":3,"installedVersion":2,"tvTypes":["Movie"],
         "language":"en","iconUrl":null,"description":"Made up","status":1,"hasSettings":false,"error":null},
        {"internalName":"Other","name":"","version":1,"installedVersion":null,"tvTypes":[],"status":0},
        {"internalName":"Done","name":"Done","version":4,"installedVersion":4,"tvTypes":["Anime"],"status":1,
         "error":"needs Android resources"}]}]"#;

    #[test]
    fn reads_the_repository_list() {
        let repos = parse_repos(REPOS.as_bytes()).unwrap();
        assert_eq!(repos.len(), 1);
        let r = &repos[0];
        assert_eq!(
            (r.family.as_str(), r.name.as_str(), r.description.as_deref()),
            ("cloudstream", "Example repo", None)
        );
        let e = &r.extensions;
        assert!(e[0].installed && e[0].has_update && !e[0].down);
        assert_eq!((e[0].version.as_str(), e[0].language.as_deref()), ("3", Some("en")));
        assert!(!e[1].installed && !e[1].has_update && e[1].down);
        assert_eq!(e[1].name, "Other");
        assert!(e[2].installed && !e[2].has_update);
        assert_eq!(e[2].error.as_deref(), Some("needs Android resources"));
    }

    #[test]
    fn reads_use_for_other_titles_when_the_engine_says() {
        let body = r#"[{"url":"https://repo.example.org/repo.json","name":"R","extensions":[
          {"internalName":"A","version":1,"installedVersion":1,"useForOtherTitles":true},
          {"internalName":"B","version":1,"installedVersion":1,"useForOtherTitles":false},
          {"internalName":"C","version":1,"installedVersion":1}]}]"#;
        let e = &parse_repos(body.as_bytes()).unwrap()[0].extensions;
        assert_eq!(
            e.iter().map(|x| x.use_for_other_titles).collect::<Vec<_>>(),
            [Some(true), Some(false), None]
        );
    }

    #[test]
    fn reads_an_extension_settings_answer() {
        let s = parse_settings(br#"{"internalName":"A","useForOtherTitles":false,"useForOtherTitlesDefault":true}"#)
            .unwrap();
        assert_eq!(
            s,
            ExtensionSettings {
                internal_name: "A".into(),
                use_for_other_titles: false,
                use_for_other_titles_default: true
            }
        );
        assert!(parse_settings(b"nope").is_err());
    }

    #[test]
    fn an_unreadable_answer_is_an_error() {
        assert!(matches!(parse_repos(b"<html>"), Err(BridgeError::Unreadable(_))));
    }

    #[test]
    fn error_bodies_have_their_message() {
        assert_eq!(
            error_message(br#"{"error":"unknown repository"}"#).as_deref(),
            Some("unknown repository")
        );
        assert_eq!(
            error_message(br#"{"error":{"code":"untrusted","message":"signer is not trusted"}}"#).as_deref(),
            Some("signer is not trusted")
        );
        assert_eq!(error_message(b"nope"), None);
        assert_eq!(
            parse_call(br#"{"error":{"code":"x","message":"bad"}}"#),
            Err(BridgeError::Server("bad".into()))
        );
        assert_eq!(parse_call(br#"{"result":[1]}"#).unwrap(), json!([1]));
    }

    fn aniyomi_body() -> Value {
        json!({
          "store": {"name": "Anime store", "signingKey": "ab12", "website": "https://store.example.org"},
          "extensions": [
            {"name": "Aniyomi: One", "pkg": "eu.kanade.tachiyomi.animeextension.en.one", "family": "anime",
             "apkUrl": "https://store.example.org/one.apk", "versionCode": 5, "versionName": "14.5", "lang": "en"},
            {"name": "Tachiyomi: Manga", "pkg": "eu.kanade.tachiyomi.extension.en.m", "family": "manga",
             "apkUrl": "https://store.example.org/m.apk", "versionCode": 1, "versionName": "1.4.1", "lang": "en"},
            {"name": "Aniyomi: Two", "pkg": "eu.kanade.tachiyomi.animeextension.all.two", "family": "anime",
             "apkUrl": "https://store.example.org/two.apk", "versionCode": 2, "versionName": "14.2", "lang": "all"}]
        })
    }

    #[test]
    fn aniyomi_lists_anime_with_install_state() {
        let installed = json!([{"pkgName": "eu.kanade.tachiyomi.animeextension.en.one", "versionCode": 4}]);
        let r = aniyomi_repo("https://store.example.org/index.min.json", &aniyomi_body(), &installed);
        assert_eq!((r.family.as_str(), r.name.as_str()), ("aniyomi", "Anime store"));
        assert_eq!(r.extensions.len(), 2);
        assert!(r.extensions[0].installed && r.extensions[0].has_update);
        assert_eq!(r.extensions[0].version, "14.5");
        assert!(!r.extensions[1].installed);
    }

    #[test]
    fn aniyomi_installs_trust_the_repositorys_key() {
        let args = aniyomi_install_args(&aniyomi_body(), "eu.kanade.tachiyomi.animeextension.all.two").unwrap();
        assert_eq!(args["apkUrl"], "https://store.example.org/two.apk");
        assert_eq!(args["signingKeys"], json!(["ab12"]));
        assert_eq!(aniyomi_install_args(&aniyomi_body(), "nope"), None);
    }

    #[test]
    fn mihon_lists_manga_and_marks_unsupported_libraries() {
        let repo = json!({
          "store": {"name": "Manga store", "signingKey": "ab12"},
          "extensions": [
            {"name": "Tachiyomi: One", "pkg": "eu.kanade.tachiyomi.extension.en.one", "family": "manga",
             "apkUrl": "https://s.example.org/one.apk", "versionCode": 5, "versionName": "1.4.5", "lang": "en",
             "libVersion": 1.4, "iconUrl": "https://s.example.org/one.png"},
            {"name": "Tachiyomi: Old", "pkg": "eu.kanade.tachiyomi.extension.en.old", "family": "manga",
             "apkUrl": "https://s.example.org/old.apk", "versionCode": 1, "versionName": "1.2.1", "lang": "en",
             "libVersion": 1.2},
            {"name": "Aniyomi: A", "pkg": "eu.kanade.tachiyomi.animeextension.en.a", "family": "anime",
             "apkUrl": "https://s.example.org/a.apk", "versionCode": 1, "versionName": "14.1", "lang": "en"}]
        });
        let installed = json!([{"pkgName": "eu.kanade.tachiyomi.extension.en.one", "versionCode": 4}]);
        let r = mihon_repo("https://s.example.org/index.pb", &repo, &installed);
        assert_eq!((r.family.as_str(), r.name.as_str()), ("mihon", "Manga store"));
        assert_eq!(r.extensions.len(), 2);
        assert!(r.extensions[0].installed && r.extensions[0].has_update && r.extensions[0].error.is_none());
        assert_eq!(
            r.extensions[0].icon_url.as_deref(),
            Some("https://s.example.org/one.png")
        );
        assert!(r.extensions[1].error.as_deref().unwrap().contains("1.2"));
    }

    #[test]
    fn urls_in_a_query_are_encoded() {
        assert_eq!(encode("https://a.b/c?d=e"), "https%3A%2F%2Fa.b%2Fc%3Fd%3De");
    }

    #[test]
    fn a_shosetsu_repository_lists_its_entries_and_installs_by_id() {
        let repo = json!({"name":"Example","url":"https://r.example.org/","entries":[
            {"id":"a1","pkg":"a1","name":"A","lang":"en","version":"2","installed":true,"installedVersion":"1"},
            {"id":"b2","name":"B","version":"1","installed":false}]});
        let r = hosted_repo(FAMILY_SHOSETSU, "https://r.example.org/", &repo);
        assert_eq!(r.extensions.len(), 2);
        assert!(r.extensions[0].installed && r.extensions[0].has_update && !r.extensions[1].installed);
        let args = hosted_install_args(FAMILY_SHOSETSU, "https://r.example.org/", &repo, "b2").unwrap();
        assert_eq!(
            args,
            json!({"format":"shosetsu","repoUrl":"https://r.example.org/","id":"b2"})
        );
        assert!(hosted_install_args(FAMILY_SHOSETSU, "u", &repo, "zz").is_none());
    }

    #[test]
    fn an_ireader_repository_lists_only_its_jvm_entries() {
        let repo = json!({"entries":[
            {"id":"x","pkg":"org.example.x","name":"X","version":"1","jarUrl":"https://r.example.org/x.jar"},
            {"id":"y","pkg":"org.example.y","name":"Y","version":"1","apkUrl":"https://r.example.org/y.apk"},
            {"id":"z","pkg":"org.example.z","name":"Z","version":"1"}]});
        let r = hosted_repo(FAMILY_IREADER, "https://r.example.org/", &repo);
        assert_eq!(
            r.extensions.iter().map(|e| e.id.as_str()).collect::<Vec<_>>(),
            ["org.example.x", "org.example.y"]
        );
        let jar = hosted_install_args(FAMILY_IREADER, "u", &repo, "org.example.x").unwrap();
        assert_eq!(jar["jarUrl"], "https://r.example.org/x.jar");
        let apk = hosted_install_args(FAMILY_IREADER, "u", &repo, "org.example.y").unwrap();
        assert_eq!(apk["apkUrl"], "https://r.example.org/y.apk");
    }

    #[test]
    fn a_kotatsu_file_is_its_own_page() {
        assert_eq!(kotatsu_stem("https://p.example.org/dl/parsers.jar?x=1"), "parsers");
        let installed = json!([{"pkgName":"kotatsu:parsers","name":"Parsers","versionName":"3"}]);
        let r = kotatsu_repo("https://p.example.org/dl/parsers.jar", &installed);
        assert!(r.extensions[0].installed);
        assert_eq!(r.extensions[0].id, "kotatsu:parsers");
        assert!(!kotatsu_repo("https://p.example.org/dl/other.jar", &installed).extensions[0].installed);
    }

    #[test]
    fn an_http_error_keeps_its_status_and_the_cloudflare_flag() {
        let body = br#"{"error":{"code":"http","message":"Request failed","http":{"status":403,"cloudflare":true}}}"#;
        let e = parse_call(body).unwrap_err();
        assert_eq!(
            e.to_string(),
            "Request failed (HTTP 403): the site asks for a Cloudflare check"
        );
    }

    // MARK: the site check through the host

    use std::{
        future::Future,
        pin::Pin,
        sync::{Mutex, Weak},
    };
    use tokio::{
        io::{AsyncReadExt, AsyncWriteExt},
        net::TcpListener,
    };
    use yorin_net::{resilience::HIDDEN_ATTEMPT_SECONDS, ChallengeSolver, Jar, SolveOutcome, SolvePhase, WebCookie};

    struct Solved(Weak<Net>, Mutex<Vec<SolvePhase>>);

    impl ChallengeSolver for Solved {
        fn solve(
            &self,
            url: String,
            _agent: String,
            phase: SolvePhase,
        ) -> Pin<Box<dyn Future<Output = SolveOutcome> + Send>> {
            self.1.lock().unwrap().push(phase);
            let net = self.0.upgrade().unwrap();
            let cookie = WebCookie {
                name: "cf_clearance".into(),
                value: "clear".into(),
                domain: Some("site.example.org".into()),
                path: Some("/".into()),
                secure: true,
                http_only: true,
                expires: None,
            };
            net.import_cookies(&url::Url::parse(&url).unwrap(), &[cookie], Some("Web view UA"));
            Box::pin(async { SolveOutcome::Cleared })
        }
    }

    /// A server that answers a check to the first `page` call, then the page; it logs every call's method and args.
    async fn host_server(log: Arc<Mutex<Vec<(String, Value)>>>) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move {
            let mut checks = 0;
            loop {
                let Ok((mut sock, _)) = listener.accept().await else {
                    return;
                };
                let mut buf = vec![0u8; 16384];
                let mut got = 0;
                let body = loop {
                    let n = sock.read(&mut buf[got..]).await.unwrap_or(0);
                    if n == 0 {
                        break String::new();
                    }
                    got += n;
                    let text = String::from_utf8_lossy(&buf[..got]).to_string();
                    if let Some((head, rest)) = text.split_once("\r\n\r\n") {
                        let len = head
                            .lines()
                            .find_map(|l| {
                                l.to_ascii_lowercase()
                                    .strip_prefix("content-length:")
                                    .map(|v| v.trim().parse::<usize>().unwrap())
                            })
                            .unwrap_or(0);
                        if rest.len() >= len {
                            break rest.to_string();
                        }
                    }
                };
                let call: Value = serde_json::from_str(&body).unwrap_or_default();
                let method = call["method"].as_str().unwrap_or_default().to_string();
                log.lock().unwrap().push((method.clone(), call["args"].clone()));
                let answer = if method == "popular" && checks == 0 {
                    checks += 1;
                    json!({"error": {"code": "http", "message": "Request failed",
                        "http": {"status": 403, "cloudflare": true, "headers": {"server": "cloudflare"}, "snippet": "Just a moment..."}}})
                } else {
                    json!({"result": {"mangas": [], "hasNextPage": false}})
                };
                let text = answer.to_string();
                let _ = sock
                    .write_all(
                        format!(
                            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{text}",
                            text.len()
                        )
                        .as_bytes(),
                    )
                    .await;
            }
        });
        format!("http://127.0.0.1:{port}/token")
    }

    #[tokio::test]
    async fn a_check_is_solved_then_the_cookies_and_agent_go_to_the_server_and_the_call_repeats() {
        let log = Arc::new(Mutex::new(vec![]));
        let base = host_server(log.clone()).await;
        let dir = tempfile::tempdir().unwrap();
        let net = Arc::new(Net::new(Arc::new(Jar::load(dir.path().join("cookies.json")))).unwrap());
        let solver = Arc::new(Solved(Arc::downgrade(&net), Mutex::new(vec![])));
        net.set_solver(solver.clone());
        let bridge = Bridge::new(yorin_net::user::shared().unwrap(), base).with_site(net, "https://site.example.org/");
        bridge.call("popular", json!({"source": "1"})).await.unwrap();
        let seen: Vec<String> = log.lock().unwrap().iter().map(|(m, _)| m.clone()).collect();
        assert_eq!(seen, ["popular", "cookies", "userAgent", "popular"]);
        let cookies = log.lock().unwrap()[1].1.clone();
        assert_eq!(cookies["set"], json!([["cf_clearance", "clear"]]));
        assert_eq!(log.lock().unwrap()[2].1["set"], "Web view UA");
        assert_eq!(
            *solver.1.lock().unwrap(),
            vec![SolvePhase::Hidden(HIDDEN_ATTEMPT_SECONDS as u64)]
        );
    }

    #[test]
    fn an_http_error_carries_its_headers_and_snippet() {
        let body =
            br#"{"error":{"message":"x","http":{"status":503,"headers":{"server":"cloudflare"},"snippet":"hi"}}}"#;
        let BridgeError::Http { http, .. } = parse_call(body).unwrap_err() else {
            panic!()
        };
        assert_eq!(http.status, 503);
        assert_eq!(http.headers, vec![("server".to_string(), "cloudflare".to_string())]);
        assert_eq!(http.snippet, "hi");
        assert!(!http.cloudflare);
    }
}
