//! Seanime online-streaming and torrent providers (`contracts/source-shims/README.md`, "Seanime streaming and torrent
//! providers"; `MediaSeanime.swift`). A manifest is read by the bundled `seanime-shim.js` in a context of its own;
//! a streaming provider is stored as the two globals the shim loads with, a torrent provider joins the Hayase sources.

use serde_json::{json, Map, Value};

use crate::{
    hayase::seanime_context,
    repo::{RepoEntry, RepoFormat},
    HostEnv, MediaError, MEDIA_API,
};

/// A manifest as `__seanimeShim.parseManifest` answers it.
#[derive(Debug, Clone, PartialEq)]
pub struct SeanimeManifest {
    /// The shim's whole answer (`kind`, `settings` rows and the rest).
    pub raw: Value,
    pub id: String,
    pub name: String,
    pub version: String,
    /// `manga`, `stream`, `torrent`, `plugin` or `unknown`.
    pub kind: String,
    pub lang: String,
    pub nsfw: bool,
    pub icon: Option<String>,
    pub website: Option<String>,
    pub supported: bool,
    pub reason: Option<String>,
    pub payload_url: Option<String>,
    /// The inline payload, when the manifest carries its code.
    pub payload: Option<String>,
    /// The manifest as the file had it (what `load` takes as `manifest`).
    pub manifest: Value,
}

/// Reads a manifest text with the shim.
pub async fn parse_manifest(text: &str, url: &str, env: HostEnv) -> Result<SeanimeManifest, MediaError> {
    let manifest: Value = serde_json::from_str(text)
        .ok()
        .filter(|v: &Value| v.get("id").is_some() && (v.get("manifestURI").is_some() || v.get("type").is_some()))
        .ok_or_else(|| MediaError::Repository("This is not a Seanime extension: the file is not a manifest.".into()))?;
    let context = seanime_context("seanime-manifest", "seanime.manifest", Map::new(), env)?;
    let json = context
        .eval(
            "JSON.stringify(__seanimeShim.parseManifest(a0, a1))",
            &[text.to_string(), url.to_string()],
        )
        .await
        .map_err(|e| MediaError::Repository(format!("This is not a Seanime extension: {e}")))?;
    let raw: Value = serde_json::from_str(&json).map_err(|e| MediaError::Repository(e.to_string()))?;
    let string = |key: &str| raw[key].as_str().map(str::to_string);
    Ok(SeanimeManifest {
        id: string("id").unwrap_or_default(),
        name: string("name").unwrap_or_default(),
        version: string("version").unwrap_or_default(),
        kind: string("kind").unwrap_or_else(|| "unknown".into()),
        lang: string("lang").unwrap_or_else(|| "all".into()),
        nsfw: raw["nsfw"].as_bool().unwrap_or(false),
        icon: string("icon"),
        website: string("website"),
        supported: raw["supported"].as_bool().unwrap_or(false),
        reason: string("reason"),
        payload_url: string("payloadUrl"),
        payload: manifest["payload"]
            .as_str()
            .filter(|p| !p.is_empty())
            .map(str::to_string),
        manifest,
        raw,
    })
}

/// A Seanime online-streaming provider read for install.
#[derive(Debug, Clone)]
pub struct SeanimeStream {
    pub entry: RepoEntry,
    pub payload_url: Option<String>,
    pub inline_payload: Option<String>,
    entry_json: String,
}

impl SeanimeStream {
    pub async fn parse(manifest_text: &str, address: &str, env: HostEnv) -> Result<SeanimeStream, MediaError> {
        let parsed = parse_manifest(manifest_text, address, env).await?;
        if parsed.kind != "stream" {
            return Err(MediaError::Repository(
                "This Seanime extension is not an online-streaming provider.".into(),
            ));
        }
        if !parsed.supported {
            return Err(MediaError::Repository(
                parsed
                    .reason
                    .clone()
                    .unwrap_or_else(|| "This Seanime extension is not supported in Yorin.".into()),
            ));
        }
        let base = url::Url::parse(address).map_err(|_| MediaError::Repository("The address is not a link.".into()))?;
        let resolve = |s: &str| base.join(s).ok().map(|u| u.to_string());
        let has_settings = parsed.raw["settings"].as_array().is_some_and(|s| !s.is_empty());
        let entry = RepoEntry {
            repository: address.to_string(),
            format: RepoFormat::Seanime,
            script_id: format!("seanime.{}", parsed.id),
            name: parsed.name.clone(),
            lang: parsed.lang.clone(),
            types: vec!["anime".into()],
            pkg: None,
            version: parsed.version.clone(),
            version_code: None,
            script_url: parsed.payload_url.clone().unwrap_or_else(|| address.to_string()),
            sha256: None,
            icon_url: parsed.icon.as_deref().and_then(resolve),
            nsfw: parsed.nsfw,
            media_api: MEDIA_API,
            base_url: parsed.website.clone(),
            has_settings,
        };
        Ok(SeanimeStream {
            entry,
            payload_url: parsed.payload_url,
            inline_payload: parsed.payload,
            entry_json: json!({ "manifest": parsed.manifest, "manifestUrl": address }).to_string(),
        })
    }

    /// What is stored as the source's script.
    pub fn bundle(&self, code: &str) -> String {
        format!(
            "globalThis.__seanimeEntry = {};\nglobalThis.__seanimeCode = {};\n",
            self.entry_json,
            Value::String(code.to_string())
        )
    }
}
