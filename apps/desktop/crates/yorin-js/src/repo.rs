//! Reading the repository files of the manga shim formats (`contracts/fixtures/sources/<format>/`): Paperback
//! `versioning.json`, Mana `sources.json`, Suwatte `runners.json` and one Seanime manifest. The same reading as the iOS
//! `ShimRepositoryReader`.

use rquickjs::{Context, Runtime};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use url::Url;

use crate::shims::{seanime_manifest_scripts, ShimFormat};

/// One source a shim repository (or Seanime manifest) offers.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShimRepoEntry {
    pub format: String,
    /// The source's id inside its repository.
    pub source_id: String,
    pub name: String,
    pub version: String,
    pub lang: String,
    pub nsfw: bool,
    pub icon_url: Option<String>,
    pub website: Option<String>,
    /// The code's address; `None` when the code is in the manifest itself (Seanime `payload`).
    pub code_url: Option<String>,
    pub inline_code: Option<String>,
    /// What the format's `load(entryJSON, code)` takes.
    pub entry_json: String,
    pub supported: bool,
    /// Why it cannot run, in words.
    pub reason: Option<String>,
    pub repository: String,
    /// Seanime only: `manga`, `stream`, `torrent`, `plugin` or `unknown`.
    pub seanime_kind: Option<String>,
}

impl ShimRepoEntry {
    /// The extension package name it installs under.
    pub fn pkg(&self) -> String {
        format!("{}.{}", self.format, self.source_id)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShimRepository {
    pub format: String,
    pub url: String,
    pub name: String,
    pub entries: Vec<ShimRepoEntry>,
}

/// A Seanime manifest as `__seanimeShim.parseManifest` answers it.
#[derive(Debug, Clone, PartialEq)]
pub struct SeanimeManifest {
    pub raw: Value,
    pub id: String,
    pub name: String,
    pub version: String,
    pub kind: String,
    pub lang: String,
    pub nsfw: bool,
    pub icon: Option<String>,
    pub website: Option<String>,
    pub supported: bool,
    pub reason: Option<String>,
    pub payload_url: Option<String>,
    pub payload: Option<String>,
    pub manifest: Value,
}

/// The repository base of a Paperback address (the folder of `versioning.json`).
pub fn paperback_base(address: &str) -> String {
    let mut text = address.trim().to_string();
    if text.to_lowercase().ends_with("versioning.json") {
        text.truncate(text.len() - "versioning.json".len());
    }
    text.trim_end_matches('/').to_string()
}

fn text(value: &Value) -> Option<String> {
    match value {
        Value::String(s) if !s.is_empty() => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

fn language(value: &Value) -> String {
    let first = value.as_array().and_then(|a| a.first()).unwrap_or(value);
    text(first)
        .and_then(|raw| raw.split(['_', '-']).next().map(str::to_lowercase))
        .filter(|code| !code.is_empty())
        .unwrap_or_else(|| "all".into())
}

fn resolve(base: &str, relative: &str) -> Option<String> {
    let base = Url::parse(base).ok()?;
    base.join(relative).ok().map(|u| u.to_string())
}

fn dir_join(base: &str, path: &str) -> Option<String> {
    let slash = if base.ends_with('/') {
        base.to_string()
    } else {
        format!("{base}/")
    };
    resolve(&slash, path)
}

fn encode_path(path: &str) -> String {
    path.split('/')
        .map(|part| {
            part.bytes()
                .map(|b| match b {
                    b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => (b as char).to_string(),
                    _ => format!("%{b:02X}"),
                })
                .collect::<String>()
        })
        .collect::<Vec<_>>()
        .join("/")
}

pub fn parse(format: ShimFormat, body: &str, url: &str) -> Result<ShimRepository, String> {
    let not = || format!("This is not a {} repository.", display_name(format));
    match format {
        ShimFormat::Paperback => paperback(body, url).ok_or_else(not),
        ShimFormat::Mana => listed(format, body, url, "sources", "repositoryName").ok_or_else(not),
        ShimFormat::Suwatte => {
            // A v1 list has `runners` (code in runners/); the newer catalog has `sources` (code in sources/).
            let key =
                if serde_json::from_str::<Value>(body).is_ok_and(|v| v.get("runners").is_some_and(Value::is_array)) {
                    "runners"
                } else {
                    "sources"
                };
            listed(format, body, url, key, "listName").ok_or_else(not)
        }
        ShimFormat::Seanime => seanime(body, url).map_err(|e| if e.is_empty() { not() } else { e }),
    }
}

pub fn display_name(format: ShimFormat) -> &'static str {
    match format {
        ShimFormat::Paperback => "Paperback",
        ShimFormat::Mana => "Mana",
        ShimFormat::Suwatte => "Suwatte",
        ShimFormat::Seanime => "Seanime",
    }
}

fn paperback(body: &str, url: &str) -> Option<ShimRepository> {
    let root: Value = serde_json::from_str(body).ok()?;
    let sources = root.get("sources")?.as_array()?;
    let built_with = root.get("builtWith")?.clone();
    let base = paperback_base(url);
    // A 0.8 repository publishes `<id>/source.js`, a 0.9 one `<id>/index.js` (the shim's own version rule).
    let types = text(&built_with["types"]).or_else(|| text(&built_with["toolchain"]));
    let old_bundle = types.is_some_and(|t| (0..9).any(|v| t.starts_with(&format!("0.{v}."))));
    let bundle = if old_bundle { "source.js" } else { "index.js" };
    let name = root["repository"]["name"]
        .as_str()
        .map(str::to_string)
        .or_else(|| Url::parse(&base).ok().and_then(|u| u.host_str().map(str::to_string)))
        .unwrap_or_else(|| base.clone());
    let entries = sources
        .iter()
        .filter_map(|source| {
            let id = text(&source["id"])?;
            let adult = source["contentRating"]
                .as_str()
                .is_some_and(|r| r.eq_ignore_ascii_case("ADULT"));
            // 0.8 intents: 1 is chapters, 2 is tracking. A tracker without chapters has nothing to read.
            let tracker = old_bundle && source["intents"].as_u64().is_some_and(|i| i & 3 == 2);
            Some(ShimRepoEntry {
                format: "paperback".into(),
                source_id: id.clone(),
                name: text(&source["name"]).unwrap_or_else(|| id.clone()),
                version: text(&source["version"]).unwrap_or_default(),
                lang: language(&source["language"]),
                nsfw: adult,
                icon_url: text(&source["icon"]).and_then(|i| dir_join(&base, &format!("{id}/includes/{i}"))),
                website: text(&source["websiteBaseURL"]).or_else(|| text(&source["website"])),
                code_url: dir_join(&base, &format!("{id}/{bundle}")),
                inline_code: None,
                entry_json: json!({ "source": source, "builtWith": built_with, "repoUrl": base }).to_string(),
                supported: !tracker,
                reason: tracker.then(|| "Paperback trackers are not supported in Yorin".to_string()),
                repository: base.clone(),
                seanime_kind: None,
            })
        })
        .collect();
    Some(ShimRepository {
        format: "paperback".into(),
        url: base,
        name,
        entries,
    })
}

fn listed(format: ShimFormat, body: &str, url: &str, list_key: &str, name_key: &str) -> Option<ShimRepository> {
    let root: Value = serde_json::from_str(body).ok()?;
    let list = root.get(list_key)?.as_array()?;
    if root.get("builtWith").is_some() {
        return None;
    }
    let (folder, ext, entry_key, list_key_name) = match format {
        ShimFormat::Mana => ("sources", "mana", "source", "repoUrl"),
        _ => (
            if list_key == "sources" { "sources" } else { "runners" },
            "stt",
            "runner",
            "listUrl",
        ),
    };
    let entries = list
        .iter()
        .filter_map(|item| {
            let id = text(&item["id"])?;
            let path = text(&item["path"])
                .or_else(|| text(&item["name"]))
                .unwrap_or_else(|| id.clone());
            let tracker = text(&item["environment"]).is_some_and(|e| e != "source" && e != "jsc");
            let novels = !tracker
                && format == ShimFormat::Suwatte
                && item["capabilities"]
                    .as_array()
                    .is_some_and(|c| c.iter().any(|v| v.as_str() == Some("novels")));
            // 0 safe, 1 mixed (most scanlation sites), 2 NSFW, as the shims read it.
            let nsfw = item["rating"].as_i64().is_some_and(|r| r >= 2) || item["rating"].as_str() == Some("NSFW");
            Some(ShimRepoEntry {
                format: format.id().into(),
                source_id: id.clone(),
                name: text(&item["name"]).unwrap_or(id),
                version: text(&item["version"]).unwrap_or_default(),
                lang: language(if item["supportedLanguages"].is_null() {
                    &item["languages"]
                } else {
                    &item["supportedLanguages"]
                }),
                nsfw,
                icon_url: text(&item["thumbnail"]).and_then(|t| resolve(url, &t)),
                website: text(&item["website"]),
                code_url: resolve(url, &format!("{folder}/{}.{ext}", encode_path(&path))),
                inline_code: None,
                entry_json: json!({ entry_key: item, list_key_name: url }).to_string(),
                supported: !tracker && !novels,
                reason: if tracker {
                    Some(format!("{} trackers are not supported in Yorin", display_name(format)))
                } else {
                    novels.then(|| "Suwatte novel sources are not supported in Yorin yet".to_string())
                },
                repository: url.to_string(),
                seanime_kind: None,
            })
        })
        .collect();
    Some(ShimRepository {
        format: format.id().into(),
        url: url.to_string(),
        name: text(&root[name_key])
            .or_else(|| Url::parse(url).ok().and_then(|u| u.host_str().map(str::to_string)))
            .unwrap_or_else(|| url.to_string()),
        entries,
    })
}

fn seanime(body: &str, url: &str) -> Result<ShimRepository, String> {
    if body.trim_start().starts_with('[') {
        let entries = seanime_list(body, url)?
            .into_iter()
            .map(|(parsed, address)| ShimRepoEntry {
                format: "seanime".into(),
                source_id: parsed.id.clone(),
                name: parsed.name.clone(),
                version: parsed.version.clone(),
                lang: parsed.lang.clone(),
                nsfw: parsed.nsfw,
                icon_url: parsed.icon.as_deref().and_then(|i| resolve(&address, i)),
                website: parsed.website.clone(),
                code_url: parsed.payload_url.clone(),
                inline_code: parsed.payload.clone(),
                entry_json: json!({ "manifest": parsed.manifest, "manifestUrl": address }).to_string(),
                supported: parsed.supported,
                reason: parsed.reason.clone(),
                repository: url.to_string(),
                seanime_kind: Some(parsed.kind.clone()),
            })
            .collect();
        return Ok(ShimRepository {
            format: "seanime".into(),
            url: url.to_string(),
            name: Url::parse(url)
                .ok()
                .and_then(|u| u.host_str().map(str::to_string))
                .unwrap_or_else(|| url.to_string()),
            entries,
        });
    }
    let parsed = seanime_manifest(body, url)?;
    let entry = ShimRepoEntry {
        format: "seanime".into(),
        source_id: parsed.id.clone(),
        name: parsed.name.clone(),
        version: parsed.version.clone(),
        lang: parsed.lang.clone(),
        nsfw: parsed.nsfw,
        icon_url: parsed.icon.as_deref().and_then(|i| resolve(url, i)),
        website: parsed.website.clone(),
        code_url: parsed.payload_url.clone(),
        inline_code: parsed.payload.clone(),
        entry_json: json!({ "manifest": parsed.manifest, "manifestUrl": url }).to_string(),
        supported: parsed.supported,
        reason: parsed.reason.clone(),
        repository: url.to_string(),
        seanime_kind: Some(parsed.kind.clone()),
    };
    Ok(ShimRepository {
        format: "seanime".into(),
        url: url.to_string(),
        name: parsed.name,
        entries: vec![entry],
    })
}

/// `__seanimeShim.parseManifest` in a bare QuickJS context: what kind of extension a manifest is, and why one cannot
/// run. An empty error means the text is not a manifest.
pub fn seanime_manifest(body: &str, url: &str) -> Result<SeanimeManifest, String> {
    let manifest: Value = serde_json::from_str(body).map_err(|_| String::new())?;
    if manifest.get("id").is_none() || (manifest.get("manifestURI").is_none() && manifest.get("type").is_none()) {
        return Err(String::new());
    }
    let scripts = seanime_manifest_scripts().map_err(|e| e.to_string())?;
    let rt = Runtime::new().map_err(|e| e.to_string())?;
    let ctx = Context::full(&rt).map_err(|e| e.to_string())?;
    let raw: String = ctx.with(|ctx| {
        for script in scripts {
            ctx.eval::<(), _>(script.as_bytes().to_vec())
                .map_err(|_| "The Seanime shim could not start".to_string())?;
        }
        ctx.globals().set("a0", body).map_err(|e| e.to_string())?;
        ctx.globals().set("a1", url).map_err(|e| e.to_string())?;
        ctx.eval::<String, _>("JSON.stringify(__seanimeShim.parseManifest(a0, a1))")
            .map_err(|e| e.to_string())
    })?;
    manifest_from(&raw, manifest)
}

fn manifest_from(raw: &str, manifest: Value) -> Result<SeanimeManifest, String> {
    let value: Value = serde_json::from_str(raw).map_err(|e| e.to_string())?;
    let string = |key: &str| value[key].as_str().map(str::to_string);
    Ok(SeanimeManifest {
        id: string("id").unwrap_or_default(),
        name: string("name").unwrap_or_default(),
        version: string("version").unwrap_or_default(),
        kind: string("kind").unwrap_or_else(|| "unknown".into()),
        lang: string("lang").unwrap_or_else(|| "all".into()),
        nsfw: value["nsfw"].as_bool().unwrap_or(false),
        icon: string("icon"),
        website: string("website"),
        supported: value["supported"].as_bool().unwrap_or(false),
        reason: string("reason"),
        payload_url: string("payloadUrl"),
        payload: manifest["payload"]
            .as_str()
            .filter(|p| !p.is_empty())
            .map(str::to_string),
        manifest,
        raw: value,
    })
}

/// Whether a JSON array looks like a Seanime list: objects with `id`, `type` and `manifestURI` or `payloadURI`.
pub fn looks_like_seanime_list(items: &[Value]) -> bool {
    !items.is_empty()
        && items.iter().all(|i| i.get("id").is_some() && i.get("type").is_some())
        && items.iter().any(has_address)
}

/// A row with no address (a broken one in a real list) is left out, not the whole list.
fn has_address(item: &Value) -> bool {
    ["manifestURI", "payloadURI", "payload"]
        .iter()
        .any(|k| item[*k].as_str().is_some_and(|u| !u.is_empty()))
}

/// The manifest to fetch before a marketplace row can be installed: the row names it and carries no code.
pub fn seanime_manifest_address(entry: &ShimRepoEntry) -> Option<String> {
    if entry.format != "seanime" || entry.code_url.is_some() || entry.inline_code.is_some() {
        return None;
    }
    let stored: Value = serde_json::from_str(&entry.entry_json).ok()?;
    stored["manifest"]["manifestURI"].as_str()?;
    stored["manifestUrl"]
        .as_str()
        .filter(|u| u.starts_with("http"))
        .map(str::to_string)
}

/// `entry` with the code its own manifest (`body`, fetched from `url`) names. It stays a source of the same repository.
pub fn seanime_from_manifest(entry: &ShimRepoEntry, body: &str, url: &str) -> Result<ShimRepoEntry, String> {
    let mut full = seanime(body, url)?
        .entries
        .into_iter()
        .next()
        .ok_or_else(|| format!("{} has no manifest", entry.name))?;
    full.source_id.clone_from(&entry.source_id);
    full.repository.clone_from(&entry.repository);
    Ok(full)
}

/// A Seanime marketplace: every item read with the single-manifest rules in one shared context. Each result is the
/// manifest and the address it resolves against (its own absolute `manifestURI`, else the list's).
pub fn seanime_list(body: &str, url: &str) -> Result<Vec<(SeanimeManifest, String)>, String> {
    let items: Vec<Value> = serde_json::from_str(body).map_err(|_| String::new())?;
    if !looks_like_seanime_list(&items) {
        return Err(String::new());
    }
    let scripts = seanime_manifest_scripts().map_err(|e| e.to_string())?;
    let rt = Runtime::new().map_err(|e| e.to_string())?;
    let ctx = Context::full(&rt).map_err(|e| e.to_string())?;
    ctx.with(|ctx| {
        for script in scripts {
            ctx.eval::<(), _>(script.as_bytes().to_vec())
                .map_err(|_| "The Seanime shim could not start".to_string())?;
        }
        let mut out = Vec::new();
        for item in items.into_iter().filter(has_address) {
            let address = item["manifestURI"]
                .as_str()
                .and_then(|u| resolve(url, u))
                .unwrap_or_else(|| url.to_string());
            ctx.globals().set("a0", item.to_string()).map_err(|e| e.to_string())?;
            ctx.globals().set("a1", address.as_str()).map_err(|e| e.to_string())?;
            // An item the shim cannot read is skipped, as on iOS.
            if let Ok(raw) = ctx.eval::<String, _>("JSON.stringify(__seanimeShim.parseManifest(a0, a1))") {
                if let Ok(parsed) = manifest_from(&raw, item) {
                    out.push((parsed, address));
                }
            }
        }
        Ok(out)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_paperback_bundle_is_source_js_before_0_9() {
        for (toolchain, file) in [("0.8.7", "source.js"), ("0.9.1", "index.js")] {
            let body = format!(r#"{{"builtWith":{{"toolchain":"{toolchain}"}},"sources":[{{"id":"Demo"}}]}}"#);
            let repo = parse(ShimFormat::Paperback, &body, "https://x.test/r/versioning.json").unwrap();
            assert_eq!(
                repo.entries[0].code_url.as_deref(),
                Some(format!("https://x.test/r/Demo/{file}").as_str())
            );
        }
    }

    #[test]
    fn a_seanime_marketplace_row_installs_from_its_own_manifest() {
        let list = r#"[{"id":"demo","type":"manga-provider","manifestURI":"https://x.test/demo/manifest.json"},
                       {"id":"broken","type":"anime-torrent-provider"}]"#;
        let repo = parse(ShimFormat::Seanime, list, "https://x.test/marketplace.json").unwrap();
        assert_eq!(repo.entries.len(), 1);
        let row = &repo.entries[0];
        let address = seanime_manifest_address(row).unwrap();
        assert_eq!(address, "https://x.test/demo/manifest.json");
        let manifest =
            r#"{"id":"demo","type":"manga-provider","payloadURI":"provider.ts","manifestURI":"manifest.json"}"#;
        let full = seanime_from_manifest(row, manifest, &address).unwrap();
        assert_eq!(full.code_url.as_deref(), Some("https://x.test/demo/provider.ts"));
        assert_eq!(full.repository, row.repository);
        assert!(seanime_manifest_address(&full).is_none());
    }

    #[test]
    fn a_paperback_0_8_tracker_is_not_offered_as_a_source() {
        let body =
            r#"{"builtWith":{"toolchain":"0.8.0"},"sources":[{"id":"Track","intents":34},{"id":"Read","intents":5}]}"#;
        let repo = parse(ShimFormat::Paperback, body, "https://x.test/r/versioning.json").unwrap();
        let supported: Vec<_> = repo.entries.iter().map(|e| e.supported).collect();
        assert_eq!(supported, [false, true]);
    }

    #[test]
    fn a_paperback_base_drops_the_index_file() {
        assert_eq!(
            paperback_base("https://x.test/a/b/versioning.json"),
            "https://x.test/a/b"
        );
        assert_eq!(paperback_base("https://x.test/a/b/"), "https://x.test/a/b");
    }

    #[test]
    fn languages_are_codes() {
        assert_eq!(language(&json!(["en_US"])), "en");
        assert_eq!(language(&json!("pt-BR")), "pt");
        assert_eq!(language(&Value::Null), "all");
    }
}
