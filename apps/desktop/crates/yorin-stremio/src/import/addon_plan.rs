//! Which add-ons of an `addonCollectionGet` result Yorin adds.

use serde_json::Value;

use super::rules::CINEMETA_ID;
use crate::addons::is_secret;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstalledAddon {
    pub url: String,
    pub manifest_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AddonToAdd {
    pub url: String,
    pub manifest_id: String,
    pub name: String,
    /// The URL holds a personal configuration: it goes to the secret store, like a pasted one.
    pub secret: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AddonSkip {
    Malformed,
    Protected,
    Cinemeta,
    Installed,
    Duplicate,
}

impl AddonSkip {
    pub fn code(self) -> &'static str {
        match self {
            Self::Malformed => "malformed",
            Self::Protected => "protected",
            Self::Cinemeta => "cinemeta",
            Self::Installed => "installed",
            Self::Duplicate => "duplicate",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SkippedAddon {
    pub url: Option<String>,
    pub manifest_id: Option<String>,
    pub reason: AddonSkip,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AddonPlan {
    pub add: Vec<AddonToAdd>,
    pub skip: Vec<SkippedAddon>,
}

fn non_empty(v: Option<&Value>) -> Option<String> {
    v.and_then(Value::as_str).filter(|s| !s.is_empty()).map(str::to_string)
}

fn is_http(url: &str) -> bool {
    let lower = url.to_lowercase();
    lower.starts_with("http://") || lower.starts_with("https://")
}

pub fn addons(collection: &Value, installed: &[InstalledAddon]) -> AddonPlan {
    let mut plan = AddonPlan::default();
    let list = collection
        .get("addons")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    for element in &list {
        let addon = element.as_object();
        let manifest = addon.and_then(|a| a.get("manifest")).and_then(Value::as_object);
        let url = non_empty(addon.and_then(|a| a.get("transportUrl")));
        let id = non_empty(manifest.and_then(|m| m.get("id")));
        let (Some(addon), Some(manifest), Some(url), Some(id)) = (addon, manifest, url.clone(), id.clone()) else {
            plan.skip.push(SkippedAddon {
                url,
                manifest_id: id,
                reason: AddonSkip::Malformed,
            });
            continue;
        };
        if !is_http(&url) {
            plan.skip.push(SkippedAddon {
                url: Some(url),
                manifest_id: Some(id),
                reason: AddonSkip::Malformed,
            });
            continue;
        }
        let protected = addon
            .get("flags")
            .and_then(Value::as_object)
            .and_then(|f| f.get("protected"))
            .is_some_and(|v| v.as_bool() == Some(true) || v.as_str() == Some("true"));
        let reason = if protected {
            Some(AddonSkip::Protected)
        } else if id == CINEMETA_ID {
            Some(AddonSkip::Cinemeta)
        } else if installed.iter().any(|i| i.manifest_id == id || i.url == url) {
            Some(AddonSkip::Installed)
        } else if plan.add.iter().any(|a| a.manifest_id == id || a.url == url) {
            Some(AddonSkip::Duplicate)
        } else {
            None
        };
        if let Some(reason) = reason {
            plan.skip.push(SkippedAddon {
                url: Some(url),
                manifest_id: Some(id),
                reason,
            });
            continue;
        }
        let configurable = manifest
            .get("behaviorHints")
            .and_then(Value::as_object)
            .and_then(|h| h.get("configurable"))
            .is_some_and(|v| v.as_bool() == Some(true) || v.as_str() == Some("true"));
        let name = non_empty(manifest.get("name"))
            .or_else(|| addon.get("transportName").and_then(Value::as_str).map(str::to_string))
            .unwrap_or_else(|| id.clone());
        plan.add.push(AddonToAdd {
            secret: is_secret(&url, configurable),
            url,
            manifest_id: id,
            name,
        });
    }
    plan
}
