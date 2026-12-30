//! Setup rows (contract `contracts/fixtures/sync/README.md`, Setup; design `docs/setup-sync.md`): the keys and URL
//! normalisation, the merge, and `plan(rows, local, platform)`. Pure, and the same as MangaKit's and Kotlin's
//! `yorin.account`.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use specta::Type;

// ── keys ────────────────────────────────────────────────────────────────────────────────────

/// One setup item as the contract names it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SetupItem {
    Repo {
        format: String,
        url: String,
    },
    Ext {
        format: String,
        pkg: String,
    },
    Media {
        repo_url: String,
        id: String,
    },
    Plugin {
        format: String,
        id: String,
    },
    Nuvio {
        repo_url: String,
        id: String,
    },
    Addon {
        format: String,
        url: String,
    },
    Server {
        server: String,
        url: String,
        user: String,
    },
    Source {
        source_id: String,
    },
    Langs,
    /// A kind this build doesn't know: kept, never applied.
    Unknown {
        kind: String,
    },
}

impl SetupItem {
    pub fn kind(&self) -> &str {
        match self {
            SetupItem::Repo { .. } => "repo",
            SetupItem::Ext { .. } => "ext",
            SetupItem::Media { .. } => "media",
            SetupItem::Plugin { .. } => "plugin",
            SetupItem::Nuvio { .. } => "nuvio",
            SetupItem::Addon { .. } => "addon",
            SetupItem::Server { .. } => "server",
            SetupItem::Source { .. } => "source",
            SetupItem::Langs => "langs",
            SetupItem::Unknown { kind } => kind,
        }
    }
}

/// The normalised URL, or `None` when `input` is not `<scheme>://<authority>…` (contract, URL normalisation).
pub fn normalize(input: &str) -> Option<String> {
    let text = input.trim();
    let split = text.find("://")?;
    if split == 0 {
        return None;
    }
    let scheme = &text[..split];
    let mut chars = scheme.chars();
    let first = chars.next()?;
    if !first.is_ascii_alphabetic() || !chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-')) {
        return None;
    }
    let rest = &text[split + 3..];
    let end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    let (authority, tail) = rest.split_at(end);
    let authority = authority.rsplit_once('@').map_or(authority, |(_, a)| a);
    if authority.is_empty() {
        return None;
    }
    let scheme = scheme.to_ascii_lowercase();
    let (host, port) = if authority.starts_with('[') {
        let close = authority.find(']')?;
        let (h, p) = authority.split_at(close + 1);
        (h, p.strip_prefix(':').unwrap_or(p))
    } else {
        match authority.rsplit_once(':') {
            Some((h, p)) => (h, p),
            None => (authority, ""),
        }
    };
    if host.is_empty() || host == "[]" {
        return None;
    }
    let port = if (scheme == "http" && port == "80") || (scheme == "https" && port == "443") {
        ""
    } else {
        port
    };
    let tail = tail.split('#').next().unwrap_or("");
    let (path, query) = match tail.split_once('?') {
        Some((p, q)) => (p, q),
        None => (tail, ""),
    };
    let mut out = format!("{scheme}://{}", host.to_lowercase());
    if !port.is_empty() {
        out.push(':');
        out.push_str(port);
    }
    out.push_str(path.trim_end_matches('/'));
    if !query.is_empty() {
        out.push('?');
        out.push_str(query);
    }
    Some(out)
}

/// `%`, `:` and `|` as `%25`, `%3A`, `%7C`.
pub fn escape(value: &str) -> String {
    value.replace('%', "%25").replace(':', "%3A").replace('|', "%7C")
}

pub fn unescape(value: &str) -> String {
    value.replace("%3A", ":").replace("%7C", "|").replace("%25", "%")
}

/// The key of `item`; URLs are normalised. `None` when a URL in the item isn't one.
pub fn key(item: &SetupItem) -> Option<String> {
    Some(match item {
        SetupItem::Repo { format, url } => format!("repo:{format}:{}", normalize(url)?),
        SetupItem::Ext { format, pkg } => format!("ext:{format}:{pkg}"),
        SetupItem::Media { repo_url, id } => format!("media:{}:{}", normalize(repo_url)?, escape(id)),
        SetupItem::Plugin { format, id } => format!("plugin:{format}:{id}"),
        SetupItem::Nuvio { repo_url, id } => format!("nuvio:{}:{}", normalize(repo_url)?, escape(id)),
        SetupItem::Addon { format, url } => format!("addon:{format}:{}", normalize(url)?),
        SetupItem::Server { server, url, user } => format!("server:{server}:{}|{}", normalize(url)?, escape(user)),
        SetupItem::Source { source_id } => format!("source:{source_id}"),
        SetupItem::Langs => "langs".to_string(),
        SetupItem::Unknown { kind } => kind.clone(),
    })
}

fn is_format(s: &str) -> bool {
    !s.is_empty()
        && s.chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-')
}

fn format_and_rest(rest: Option<&str>) -> Option<(&str, &str)> {
    let (format, tail) = rest?.split_once(':')?;
    (is_format(format) && !tail.is_empty()).then_some((format, tail))
}

fn url_and_id(rest: Option<&str>) -> Option<(String, String)> {
    let (url, id) = rest?.rsplit_once(':')?;
    let url = normalize(url)?;
    let id = unescape(id);
    (!id.is_empty()).then_some((url, id))
}

/// The item `key` names ([`SetupItem::Unknown`] for an unknown kind), `None` when the key is invalid.
pub fn parse(key: &str) -> Option<SetupItem> {
    if key.is_empty() {
        return None;
    }
    let (kind, rest) = match key.split_once(':') {
        Some((k, r)) => (k, Some(r)),
        None => (key, None),
    };
    if kind.is_empty() {
        return None;
    }
    let owned = |s: &str| s.to_string();
    match kind {
        "repo" => {
            let (format, url) = format_and_rest(rest)?;
            Some(SetupItem::Repo {
                format: owned(format),
                url: normalize(url)?,
            })
        }
        "ext" => {
            let (format, pkg) = format_and_rest(rest)?;
            Some(SetupItem::Ext {
                format: owned(format),
                pkg: owned(pkg),
            })
        }
        "plugin" => {
            let (format, id) = format_and_rest(rest)?;
            Some(SetupItem::Plugin {
                format: owned(format),
                id: owned(id),
            })
        }
        "addon" => {
            let (format, url) = format_and_rest(rest)?;
            Some(SetupItem::Addon {
                format: owned(format),
                url: normalize(url)?,
            })
        }
        "media" => url_and_id(rest).map(|(repo_url, id)| SetupItem::Media { repo_url, id }),
        "nuvio" => url_and_id(rest).map(|(repo_url, id)| SetupItem::Nuvio { repo_url, id }),
        "server" => {
            let (server, tail) = format_and_rest(rest)?;
            let (url, user) = tail.rsplit_once('|')?;
            Some(SetupItem::Server {
                server: owned(server),
                url: normalize(url)?,
                user: unescape(user),
            })
        }
        "source" => {
            let id = rest?;
            let digits = id.strip_prefix('-').unwrap_or(id);
            (!digits.is_empty() && digits.chars().all(|c| c.is_ascii_digit()))
                .then(|| SetupItem::Source { source_id: owned(id) })
        }
        "langs" => rest.is_none().then_some(SetupItem::Langs),
        other => Some(SetupItem::Unknown { kind: owned(other) }),
    }
}

// ── merge ───────────────────────────────────────────────────────────────────────────────────

/// What a device does with an incoming setup row.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Resolution {
    pub take_incoming: bool,
    /// Give the local row the current (server-offset) time and push it in this sync.
    pub restamp: bool,
}

/// The library rule, plus the first sign-in's: an incoming tombstone never removes a live local row, and when it is
/// as new as the row (or newer) the device re-stamps and pushes its row. Times are ms.
pub fn resolve(local: Option<(i64, bool)>, incoming_at: i64, incoming_deleted: bool, first_sync: bool) -> Resolution {
    if first_sync && incoming_deleted {
        if let Some((local_at, false)) = local {
            return Resolution {
                take_incoming: false,
                restamp: incoming_at >= local_at,
            };
        }
    }
    let take = match local {
        None => !incoming_deleted,
        Some((local_at, _)) => incoming_at > local_at,
    };
    Resolution {
        take_incoming: take,
        restamp: false,
    }
}

// ── plan ────────────────────────────────────────────────────────────────────────────────────

/// A setup row as the plan looks at it.
#[derive(Debug, Clone, PartialEq)]
pub struct PlanRow {
    pub key: String,
    pub kind: String,
    pub data: Value,
    pub deleted: bool,
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct PlanLocal {
    pub installed: BTreeSet<String>,
    pub sources: BTreeSet<String>,
}

/// `installer` (Android and TV) is `private`, `shizuku`, `packageinstaller` or `legacy`.
#[derive(Debug, Clone, PartialEq)]
pub struct PlanPlatform {
    pub os: String,
    pub installer: Option<String>,
}

impl PlanPlatform {
    pub fn desktop() -> Self {
        Self {
            os: "desktop".into(),
            installer: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Type)]
pub struct PlanReason {
    pub key: String,
    pub reason: String,
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct SetupPlan {
    pub install: Vec<String>,
    pub update: Vec<String>,
    pub remove: Vec<String>,
    pub needs_user: Vec<PlanReason>,
    pub unavailable: Vec<PlanReason>,
    pub failed: Vec<PlanReason>,
    pub later: Vec<String>,
}

const MANGA_FORMATS: [&str; 4] = ["mihon-apk", "aniyomi-apk", "yorin-js", "aidoku"];
const REPO_FORMATS: [&str; 8] = [
    "mihon-apk",
    "aniyomi-apk",
    "yorin-js",
    "aidoku",
    "shiori",
    "zangetsu",
    "lnreader",
    "nuvio",
];
const SERVERS: [&str; 3] = ["opds", "jellyfin", "suwayomi"];

fn runs(format: &str, os: &str) -> bool {
    match format {
        "mihon-apk" | "aniyomi-apk" => os == "android",
        "aidoku" => os != "android",
        _ => true,
    }
}

fn text<'a>(data: &'a Value, field: &str) -> &'a str {
    data.get(field).and_then(Value::as_str).unwrap_or("")
}

fn reason(key: &str, reason: &str) -> PlanReason {
    PlanReason {
        key: key.to_string(),
        reason: reason.to_string(),
    }
}

/// `plan(rows, local, platform)` of the contract (Apply plan).
pub fn plan(rows: &[PlanRow], local: &PlanLocal, platform: &PlanPlatform) -> SetupPlan {
    let mut out = SetupPlan::default();
    let silent_mihon = matches!(platform.installer.as_deref(), Some("private" | "shizuku"));
    let silent_aniyomi = platform.installer.as_deref() == Some("shizuku");
    for row in rows {
        let key = row.key.as_str();
        if row.deleted {
            if local.installed.contains(key) {
                out.remove.push(key.to_string());
            }
            continue;
        }
        let item = match parse(key) {
            Some(i) if i.kind() == row.kind => i,
            _ => {
                out.failed.push(reason(key, "invalid"));
                continue;
            }
        };
        let (format, known) = match &item {
            SetupItem::Repo { format, .. } => (Some(format.as_str()), REPO_FORMATS.contains(&format.as_str())),
            SetupItem::Ext { format, .. } => (Some(format.as_str()), MANGA_FORMATS.contains(&format.as_str())),
            SetupItem::Plugin { format, .. } => (None, format == "lnreader"),
            SetupItem::Addon { format, .. } => (None, format == "stremio"),
            SetupItem::Server { server, .. } => (None, SERVERS.contains(&server.as_str())),
            SetupItem::Unknown { .. } => (None, false),
            _ => (None, true),
        };
        if !known {
            out.unavailable.push(reason(key, "unknown"));
            continue;
        }
        if format.is_some_and(|f| !runs(f, &platform.os)) {
            out.unavailable.push(reason(key, "platform"));
            continue;
        }
        if local.installed.contains(key) {
            out.update.push(key.to_string());
            continue;
        }
        let d = &row.data;
        let missing = match &item {
            SetupItem::Ext { .. } | SetupItem::Media { .. } | SetupItem::Plugin { .. } | SetupItem::Nuvio { .. } => {
                text(d, "repo_url").is_empty()
            }
            SetupItem::Addon { .. } => text(d, "transport_url").is_empty(),
            SetupItem::Server { .. } => text(d, "url").is_empty(),
            _ => false,
        };
        if missing {
            out.failed.push(reason(key, "invalid"));
            continue;
        }
        match &item {
            SetupItem::Addon { .. } if d.get("needs_secret").and_then(Value::as_bool) == Some(true) => {
                out.needs_user.push(reason(key, "secret"));
            }
            SetupItem::Server { server, user, .. } => {
                if server == "jellyfin" || !user.is_empty() {
                    out.needs_user.push(reason(key, "sign_in"));
                } else {
                    out.install.push(key.to_string());
                }
            }
            SetupItem::Ext { format, .. } if format == "mihon-apk" => {
                if silent_mihon {
                    out.install.push(key.to_string());
                } else {
                    out.needs_user.push(reason(key, "system_installer"));
                }
            }
            SetupItem::Ext { format, .. } if format == "aniyomi-apk" => {
                if silent_aniyomi {
                    out.install.push(key.to_string());
                } else {
                    out.needs_user.push(reason(key, "system_installer"));
                }
            }
            SetupItem::Source { source_id } => {
                if local.sources.contains(source_id) {
                    out.install.push(key.to_string());
                } else {
                    out.later.push(key.to_string());
                }
            }
            _ => out.install.push(key.to_string()),
        }
    }
    out.install.sort();
    out.update.sort();
    out.remove.sort();
    out.later.sort();
    for list in [&mut out.needs_user, &mut out.unavailable, &mut out.failed] {
        list.sort_by(|a, b| a.key.cmp(&b.key));
    }
    out
}

/// Which fields of a row's `data` are this device's state, not description (names and versions differ between
/// devices): what makes a local item "changed" and what wins on a merge.
pub fn state_fields(kind: &str) -> &'static [&'static str] {
    match kind {
        "media" => &["settings"],
        "nuvio" => &["enabled"],
        "addon" => &["enabled", "position"],
        "source" => &["pinned", "hidden", "settings"],
        "langs" => &["codes", "show_every"],
        _ => &[],
    }
}

pub fn fingerprint(kind: &str, data: &Value) -> String {
    state_fields(kind)
        .iter()
        .map(|f| format!("{f}={}", data.get(*f).unwrap_or(&Value::Null)))
        .collect::<Vec<_>>()
        .join("|")
}

/// Whether a state field `local` has differs from `cloud`'s. A field this device leaves out (the desktop's `pinned`
/// and `hidden` for a source it never chose for) is the cloud's to keep.
pub fn differs(kind: &str, local: &Value, cloud: &Value) -> bool {
    state_fields(kind)
        .iter()
        .any(|f| local.get(*f).is_some_and(|v| Some(v) != cloud.get(*f)))
}

/// Merges `over` onto `base` field by field (unknown fields travel).
pub fn overlay(base: &Value, over: &Value) -> Value {
    let mut m: Map<String, Value> = base.as_object().cloned().unwrap_or_default();
    for (k, v) in over.as_object().into_iter().flatten() {
        m.insert(k.clone(), v.clone());
    }
    Value::Object(m)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        merge::{Row, Table, WireRow},
        time,
    };
    use serde_json::json;

    fn load(text: &str) -> Value {
        serde_json::from_str(text).unwrap()
    }

    fn s<'a>(v: &'a Value, k: &str) -> &'a str {
        v[k].as_str().unwrap_or_else(|| panic!("missing {k} in {v}"))
    }

    fn item(o: &Value) -> SetupItem {
        let t = |k| s(o, k).to_string();
        match s(o, "kind") {
            "repo" => SetupItem::Repo {
                format: t("format"),
                url: t("url"),
            },
            "ext" => SetupItem::Ext {
                format: t("format"),
                pkg: t("pkg"),
            },
            "media" => SetupItem::Media {
                repo_url: t("repo_url"),
                id: t("id"),
            },
            "plugin" => SetupItem::Plugin {
                format: t("format"),
                id: t("id"),
            },
            "nuvio" => SetupItem::Nuvio {
                repo_url: t("repo_url"),
                id: t("id"),
            },
            "addon" => SetupItem::Addon {
                format: t("format"),
                url: t("url"),
            },
            "server" => SetupItem::Server {
                server: t("server"),
                url: t("url"),
                user: t("user"),
            },
            "source" => SetupItem::Source {
                source_id: t("source_id"),
            },
            "langs" => SetupItem::Langs,
            other => panic!("kind {other}"),
        }
    }

    /// Every `normalize`, `keys`, `invalid` and `unknown` case of `setup-keys.json`.
    #[test]
    fn key_fixtures() {
        let d = load(include_str!("../../../../../contracts/fixtures/sync/setup-keys.json"));
        let norm = d["normalize"].as_array().unwrap();
        assert!(norm.len() >= 20);
        for c in norm {
            let got = normalize(s(c, "input"));
            assert_eq!(got.as_deref(), c["expect"].as_str(), "{}", s(c, "name"));
        }
        let keys = d["keys"].as_array().unwrap();
        assert!(keys.len() >= 25);
        for c in keys {
            let name = s(c, "name");
            let k = s(c, "key");
            assert_eq!(key(&item(&c["item"])).as_deref(), Some(k), "{name}");
            let parsed = parse(k);
            assert_eq!(parsed, Some(item(&c["parsed"])), "{name}");
            assert_eq!(key(&parsed.unwrap()).as_deref(), Some(k), "{name}");
        }
        let invalid = d["invalid"].as_array().unwrap();
        assert!(invalid.len() >= 15);
        for c in invalid {
            assert_eq!(parse(s(c, "key")), None, "{}", s(c, "name"));
        }
        for c in d["unknown"].as_array().unwrap() {
            assert_eq!(
                parse(s(c, "key")),
                Some(SetupItem::Unknown {
                    kind: s(c, "kind").into()
                }),
                "{}",
                s(c, "name")
            );
        }
    }

    fn setup_row(v: &Value) -> Option<Row> {
        if v.is_null() {
            return None;
        }
        Some(Row {
            table: Table::Setup,
            key: s(v, "setup_key").into(),
            kind: Some(s(v, "kind").into()),
            data: v["data"].clone(),
            updated_at: time::parse_iso(s(v, "updated_at")).unwrap(),
            deleted: v["deleted"].as_bool().unwrap_or(false),
        })
    }

    /// Every case of `setup-merge-cases.json`, `first_sync` and `restamp` included.
    #[test]
    fn merge_fixtures() {
        let d = load(include_str!(
            "../../../../../contracts/fixtures/sync/setup-merge-cases.json"
        ));
        let cases = d["cases"].as_array().unwrap();
        assert!(cases.len() >= 20);
        for c in cases {
            let name = s(c, "name");
            let local = setup_row(&c["local"]);
            let incoming = setup_row(&c["incoming"]).unwrap();
            let first = c["first_sync"].as_bool().unwrap_or(false);
            let r = resolve(
                local.as_ref().map(|l| (l.updated_at, l.deleted)),
                incoming.updated_at,
                incoming.deleted,
                first,
            );
            let got = if r.take_incoming { "incoming" } else { "local" };
            assert_eq!(got, s(c, "expect"), "{name}");
            assert_eq!(r.restamp, c["restamp"].as_bool().unwrap_or(false), "{name}");
            // Plain cases are also the library rule on the same rows.
            if !first {
                let wire: WireRow = serde_json::from_value(json!({
                    "item_key": "x", "data": incoming.data, "updated_at": time::iso(incoming.updated_at),
                    "deleted": incoming.deleted
                }))
                .unwrap();
                let as_library = Row::from_wire(Table::Library, &wire).unwrap();
                let local_library = local.map(|l| Row {
                    table: Table::Library,
                    ..l
                });
                assert_eq!(
                    crate::merge::replaces(local_library.as_ref(), &as_library),
                    r.take_incoming,
                    "{name}"
                );
            }
        }
    }

    fn keys_of(v: &Value) -> Vec<String> {
        v.as_array()
            .map(|a| a.iter().map(|k| k.as_str().unwrap().to_string()).collect())
            .unwrap_or_default()
    }

    fn reasons_of(v: &Value) -> Vec<PlanReason> {
        v.as_array()
            .map(|a| {
                a.iter()
                    .map(|r| PlanReason {
                        key: s(r, "key").into(),
                        reason: s(r, "reason").into(),
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    /// Every case of `setup-plan-cases.json`, with the platform it names.
    #[test]
    fn plan_fixtures() {
        let d = load(include_str!(
            "../../../../../contracts/fixtures/sync/setup-plan-cases.json"
        ));
        let cases = d["cases"].as_array().unwrap();
        assert!(cases.len() >= 14);
        for c in cases {
            let name = s(c, "name");
            let platform = PlanPlatform {
                os: s(&c["platform"], "os").into(),
                installer: c["platform"]["installer"].as_str().map(String::from),
            };
            let local = PlanLocal {
                installed: keys_of(&c["local"]["installed"]).into_iter().collect(),
                sources: keys_of(&c["local"]["sources"]).into_iter().collect(),
            };
            let rows: Vec<PlanRow> = c["rows"]
                .as_array()
                .unwrap()
                .iter()
                .map(|r| PlanRow {
                    key: s(r, "setup_key").into(),
                    kind: s(r, "kind").into(),
                    data: r["data"].clone(),
                    deleted: r["deleted"].as_bool().unwrap_or(false),
                })
                .collect();
            let got = plan(&rows, &local, &platform);
            let e = &c["expect"];
            assert_eq!(got.install, keys_of(&e["install"]), "{name}: install");
            assert_eq!(got.update, keys_of(&e["update"]), "{name}: update");
            assert_eq!(got.remove, keys_of(&e["remove"]), "{name}: remove");
            assert_eq!(got.later, keys_of(&e["later"]), "{name}: later");
            assert_eq!(got.needs_user, reasons_of(&e["needsUser"]), "{name}: needsUser");
            assert_eq!(got.unavailable, reasons_of(&e["unavailable"]), "{name}: unavailable");
            assert_eq!(got.failed, reasons_of(&e["failed"]), "{name}: failed");
        }
    }
}
