//! Sora modules as media sources (`contracts/source-shims/README.md`, "Sora"; `MediaSora.swift`). The module JSON and
//! its script are stored as one `source.js`: `globalThis.__soraModule = <the JSON>;` then the module's script; the
//! bundled `sora-shim.js` runs after both, every time, so shim updates reach installed modules.

use serde_json::Value;
use url::Url;

use crate::{repo::RepoEntry, repo::RepoFormat, MediaError, MEDIA_API};

#[derive(Debug, Clone)]
pub struct SoraModule {
    pub name: String,
    pub script_url: String,
    pub entry: RepoEntry,
    json: Value,
}

impl SoraModule {
    /// `address` is where the module JSON was fetched: a relative `scriptUrl` or `iconUrl` resolves against it and the
    /// source id is keyed by it.
    pub fn parse(json: &[u8], address: &str) -> Result<SoraModule, MediaError> {
        let value: Value = serde_json::from_slice(json)
            .ok()
            .filter(Value::is_object)
            .ok_or_else(|| {
                MediaError::Repository("This is not a Sora module: the file is not a JSON object.".into())
            })?;
        let text = |key: &str| value[key].as_str().map(str::trim).filter(|s| !s.is_empty());
        let name = text("sourceName")
            .ok_or_else(|| MediaError::Repository("This is not a Sora module: it has no sourceName.".into()))?
            .to_string();
        let base =
            Url::parse(address).map_err(|_| MediaError::Repository("The module address is not a link.".into()))?;
        let resolve = |s: &str| base.join(s).ok().map(|u| u.to_string());
        let script_url = text("scriptUrl")
            .and_then(resolve)
            .ok_or_else(|| MediaError::Repository(format!("The Sora module {name} has no scriptUrl.")))?;
        let entry = RepoEntry {
            repository: address.to_string(),
            format: RepoFormat::Sora,
            script_id: format!("sora.{}", slug(&name)),
            name: name.clone(),
            lang: lang_code(value["language"].as_str().unwrap_or_default()),
            types: types(value["type"].as_str()),
            pkg: None,
            version: value["version"].as_str().unwrap_or("1.0.0").to_string(),
            version_code: None,
            script_url: script_url.clone(),
            sha256: None,
            icon_url: text("iconUrl").and_then(resolve),
            nsfw: false,
            media_api: MEDIA_API,
            base_url: text("baseUrl").map(str::to_string),
            has_settings: false,
        };
        Ok(SoraModule {
            name,
            script_url,
            entry,
            json: value,
        })
    }

    /// What is stored as the source's script.
    pub fn bundle(&self, script: &[u8]) -> Result<Vec<u8>, MediaError> {
        let text =
            std::str::from_utf8(script).map_err(|_| MediaError::Load("The module's script is not UTF-8".into()))?;
        Ok(format!("globalThis.__soraModule = {};\n{text}", self.json).into_bytes())
    }
}

fn slug(name: &str) -> String {
    name.to_lowercase()
        .chars()
        .map(|c| if c.is_alphanumeric() { c } else { '-' })
        .collect::<String>()
        .split('-')
        .filter(|p| !p.is_empty())
        .collect::<Vec<_>>()
        .join("-")
}

/// "English (SUB)" gives `en`; a few common names, else a two-letter first word, else `all`.
fn lang_code(language: &str) -> String {
    let first = language
        .to_lowercase()
        .split(|c: char| !c.is_alphabetic())
        .find(|p| !p.is_empty())
        .unwrap_or_default()
        .to_string();
    let code = match first.as_str() {
        "english" => "en",
        "japanese" => "ja",
        "spanish" => "es",
        "french" => "fr",
        "german" => "de",
        "portuguese" => "pt",
        "italian" => "it",
        "russian" => "ru",
        "arabic" => "ar",
        "korean" => "ko",
        "chinese" => "zh",
        "indonesian" => "id",
        "turkish" => "tr",
        "hindi" => "hi",
        "thai" => "th",
        "vietnamese" => "vi",
        s if s.len() == 2 => s,
        _ => "all",
    };
    code.to_string()
}

fn types(text: Option<&str>) -> Vec<String> {
    let lower = text.unwrap_or("anime").to_lowercase();
    let mut out = Vec::new();
    if lower.contains("anime") {
        out.push("anime".to_string());
    }
    if lower.contains("movie") || lower.contains("film") {
        out.push("movie".to_string());
    }
    if ["show", "tv", "series", "drama"].iter().any(|k| lower.contains(k)) {
        out.push("tv".to_string());
    }
    if out.is_empty() {
        out.push("anime".to_string());
    }
    out
}
