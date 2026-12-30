//! LNReader plugin repositories: `plugins.json` is an array of `{id, name, site, lang, version, url, iconUrl,
//! customJS?, customCSS?}`. There are no signatures or hashes, so trust is on first use: the user adds the repo, and
//! the hash of an installed file is kept to notice later changes on disk. `customJS` and `customCSS` are read but
//! never run or used.

use std::cmp::Ordering;

use serde::{Deserialize, Serialize};
use url::Url;

use crate::{ids::lnreader_source_id, NovelError};

/// One plugin a repository offers.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginEntry {
    /// The repo's index url this entry came from.
    #[serde(default)]
    pub repository: String,
    /// The plugin id (stable across versions); the source id derives from it.
    pub id: String,
    pub name: String,
    pub site: String,
    pub lang: String,
    pub version: String,
    /// The compiled plugin file, absolute.
    pub url: String,
    pub icon_url: Option<String>,
    pub custom_js: Option<String>,
    pub custom_css: Option<String>,
    /// IReader JS sources: the source list's shared `runtime.js`, downloaded with the source.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub runtime_url: Option<String>,
    /// IReader JS sources: the index entry as `__ireaderShim.parseIndex` reported it (`load` takes it back).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ireader_entry: Option<String>,
}

impl PluginEntry {
    /// `md5("lnreader|" + id)`.
    pub fn source_id(&self) -> i64 {
        lnreader_source_id(&self.id)
    }

    /// Whether this is a newer version than `installed` (semver compare).
    pub fn is_newer_than(&self, installed: &PluginEntry) -> bool {
        SemVer::parse(&self.version) > SemVer::parse(&installed.version)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct RepoIndex {
    pub repository: String,
    pub name: String,
    pub entries: Vec<PluginEntry>,
    /// An IReader index (its repository is saved and backed up as kind `ireader`), not an LNReader `plugins.json`.
    pub ireader: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Raw {
    id: String,
    name: String,
    #[serde(default)]
    site: String,
    #[serde(default)]
    lang: String,
    #[serde(default)]
    version: String,
    url: String,
    #[serde(default)]
    icon_url: Option<String>,
    #[serde(default, rename = "customJS")]
    custom_js: Option<String>,
    #[serde(default, rename = "customCSS")]
    custom_css: Option<String>,
}

/// Parses an index fetched from `repo_url`. Urls resolve against it; entries with a bad url are skipped.
pub fn parse(data: &[u8], repo_url: &str) -> Result<RepoIndex, NovelError> {
    if crate::ireader::looks_like_index(data) {
        return crate::ireader::parse_index(data, repo_url).map(|(index, _)| index);
    }
    let base = Url::parse(repo_url).map_err(|e| NovelError::Repository(format!("{repo_url}: {e}")))?;
    let raw: Vec<Raw> = serde_json::from_slice(data)
        .map_err(|_| NovelError::Repository(format!("{repo_url} is not a plugin repository (plugins.json).")))?;
    let resolve = |s: &str| base.join(s).ok().map(String::from);
    let entries = raw
        .into_iter()
        .filter_map(|r| {
            Some(PluginEntry {
                repository: repo_url.to_string(),
                url: resolve(&r.url)?,
                icon_url: r.icon_url.as_deref().and_then(resolve),
                id: r.id,
                name: r.name,
                site: r.site,
                lang: r.lang,
                version: r.version,
                custom_js: r.custom_js,
                custom_css: r.custom_css,
                runtime_url: None,
                ireader_entry: None,
            })
        })
        .collect();
    Ok(RepoIndex {
        repository: repo_url.to_string(),
        name: base.host_str().unwrap_or(repo_url).to_string(),
        entries,
        ireader: false,
    })
}

/// `major.minor.patch` with an optional pre-release; a leading `v` and missing parts are tolerated.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SemVer {
    parts: [u64; 3],
    pre: Option<String>,
}

impl SemVer {
    pub fn parse(text: &str) -> SemVer {
        let text = text.trim().trim_start_matches(['v', 'V']);
        let text = text.split('+').next().unwrap_or("");
        let (core, pre) = match text.split_once('-') {
            Some((core, pre)) => (core, Some(pre.to_string())),
            None => (text, None),
        };
        let mut parts = [0u64; 3];
        for (slot, piece) in parts.iter_mut().zip(core.split('.')) {
            *slot = piece
                .chars()
                .take_while(char::is_ascii_digit)
                .collect::<String>()
                .parse()
                .unwrap_or(0);
        }
        SemVer { parts, pre }
    }
}

impl Ord for SemVer {
    fn cmp(&self, other: &Self) -> Ordering {
        self.parts
            .cmp(&other.parts)
            .then_with(|| match (&self.pre, &other.pre) {
                (None, None) => Ordering::Equal,
                (None, Some(_)) => Ordering::Greater,
                (Some(_), None) => Ordering::Less,
                (Some(a), Some(b)) => compare_pre(a, b),
            })
    }
}

impl PartialOrd for SemVer {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

fn compare_pre(a: &str, b: &str) -> Ordering {
    let (mut a, mut b) = (a.split('.'), b.split('.'));
    loop {
        match (a.next(), b.next()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(x), Some(y)) => {
                let ord = match (x.parse::<u64>(), y.parse::<u64>()) {
                    (Ok(x), Ok(y)) => x.cmp(&y),
                    (Ok(_), Err(_)) => Ordering::Less,
                    (Err(_), Ok(_)) => Ordering::Greater,
                    (Err(_), Err(_)) => x.cmp(y),
                };
                if ord != Ordering::Equal {
                    return ord;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn semver_order() {
        let v = SemVer::parse;
        assert!(v("1.0.10") > v("1.0.9"));
        assert!(v("2.0.0") > v("1.99.99"));
        assert!(v("1.0") == v("1.0.0"));
        assert!(v("v1.2.0") > v("1.1.9"));
        assert!(v("1.0.0") > v("1.0.0-beta.2"));
        assert!(v("1.0.0-beta.10") > v("1.0.0-beta.2"));
        assert!(v("1.0.0-alpha") < v("1.0.0-beta"));
        assert!(v("1.0.0+build5") == v("1.0.0"));
    }

    fn entry(version: &str) -> PluginEntry {
        PluginEntry {
            repository: String::new(),
            id: "p".into(),
            name: "P".into(),
            site: String::new(),
            lang: "en".into(),
            version: version.into(),
            url: String::new(),
            icon_url: None,
            custom_js: None,
            custom_css: None,
            runtime_url: None,
            ireader_entry: None,
        }
    }

    #[test]
    fn newer() {
        assert!(entry("1.1.0").is_newer_than(&entry("1.0.9")));
        assert!(!entry("1.0.0").is_newer_than(&entry("1.0.0")));
        assert!(!entry("0.9.0").is_newer_than(&entry("1.0.0")));
    }

    #[test]
    fn parses_an_index() {
        let json = r#"[
          {"id":"example","name":"Example","site":"https://novels.example","lang":"en","version":"1.0.0",
           "url":"https://repo.example/plugins/example.js","iconUrl":"icons/example.png",
           "customJS":"x.js","customCSS":"x.css"},
          {"id":"rel","name":"Rel","site":"https://novels.example","lang":"fr","version":"2.0.0",
           "url":"plugins/rel.js","iconUrl":"https://repo.example/rel.png"}
        ]"#;
        let index = parse(json.as_bytes(), "https://repo.example/dist/plugins.json").unwrap();
        assert_eq!(index.name, "repo.example");
        assert_eq!(index.entries.len(), 2);
        let first = &index.entries[0];
        assert_eq!(
            first.icon_url.as_deref(),
            Some("https://repo.example/dist/icons/example.png")
        );
        assert_eq!(first.custom_js.as_deref(), Some("x.js"));
        assert_eq!(index.entries[1].url, "https://repo.example/dist/plugins/rel.js");
        assert_eq!(first.source_id(), lnreader_source_id("example"));
        assert!(parse(b"{}", "https://repo.example/plugins.json").is_err());
    }
}
