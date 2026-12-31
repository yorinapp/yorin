//! IReader JS sources (`contracts/source-shims/README.md`, "IReader JS"; `IReaderBundle.swift`): an `index.min.json`
//! lists sources, those with a JS bundle run here as LNReader-shaped plugins through `ireader-shim.js` (the
//! APK/JAR-only ones need the JVM host and are counted as skipped). A source is stored as one script: a marker line
//! and a JSON object with the index entry, the list's shared `runtime.js` and the source's code. The shim itself is
//! bundled, pin-checked and loaded every time.

use rquickjs::{Context, Runtime};
use serde_json::Value;

use crate::{
    repo::{PluginEntry, RepoIndex},
    sha256_hex, NovelError,
};

const SHIM_BASE: &str = include_str!("../../../../../contracts/source-shims/common/shim-base.js");
const SHIM: &str = include_str!("../../../../../contracts/source-shims/ireader/ireader-shim.js");
const PINS: &str = include_str!("../../../../../contracts/source-shims/shims.sha256");

pub const MARKER: &str = "//yorin-shim:ireader";

pub(crate) fn pinned(path: &str, text: &str) -> Result<(), NovelError> {
    let digest = sha256_hex(text.as_bytes());
    let pin = PINS.lines().find_map(|line| {
        let mut parts = line.split_whitespace();
        let hash = parts.next()?;
        (parts.next()? == path).then_some(hash)
    });
    match pin {
        Some(expected) if expected == digest => Ok(()),
        pin => Err(NovelError::Integrity {
            expected: pin.unwrap_or_default().chars().take(12).collect(),
            actual: digest.chars().take(12).collect(),
        }),
    }
}

/// The two shim files, in load order, each checked against its pin.
pub fn scripts() -> Result<[&'static str; 2], NovelError> {
    pinned("common/shim-base.js", SHIM_BASE)?;
    pinned("ireader/ireader-shim.js", SHIM)?;
    Ok([SHIM_BASE, SHIM])
}

/// Whether `data` is an IReader index: an array whose entries have a `pkg` or an `apk`/`js` file and no `url`.
pub fn looks_like_index(data: &[u8]) -> bool {
    let Ok(Value::Array(list)) = serde_json::from_slice::<Value>(data) else {
        return false;
    };
    !list.is_empty()
        && list.iter().all(|e| {
            e.get("url").is_none() && (e.get("js").is_some() || e.get("apk").is_some() || e.get("pkg").is_some())
        })
}

/// Reads an index with the shim. The first value is the index of runnable sources (plugin id `ireader.<id>`), the second
/// the number of entries that need the JVM host.
pub fn parse_index(data: &[u8], url: &str) -> Result<(RepoIndex, usize), NovelError> {
    let not = || NovelError::Repository(format!("{url} is not an IReader repository index."));
    let text = std::str::from_utf8(data).map_err(|_| not())?;
    let scripts = scripts()?;
    let runtime = Runtime::new().map_err(|e| NovelError::Load(e.to_string()))?;
    let context = Context::full(&runtime).map_err(|e| NovelError::Load(e.to_string()))?;
    let json: String = context
        .with(|ctx| {
            for script in scripts {
                ctx.eval::<(), _>(script.as_bytes().to_vec()).map_err(|_| ())?;
            }
            ctx.globals().set("a0", text).map_err(|_| ())?;
            ctx.globals().set("a1", url).map_err(|_| ())?;
            ctx.eval::<String, _>("JSON.stringify(__ireaderShim.parseIndex(a0, a1))")
                .map_err(|_| ())
        })
        .map_err(|()| not())?;
    let Value::Array(list) = serde_json::from_str(&json).map_err(|_| not())? else {
        return Err(not());
    };
    let total = list.len();
    let host = url::Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_else(|| url.to_string());
    let entries: Vec<PluginEntry> = list
        .iter()
        .filter_map(|item| {
            let text = |k: &str| item[k].as_str().filter(|s| !s.is_empty()).map(str::to_string);
            if item["supported"].as_bool() != Some(true) {
                return None;
            }
            let id = text("id")?;
            Some(PluginEntry {
                repository: url.to_string(),
                id: format!("ireader.{id}"),
                name: text("name").unwrap_or_else(|| id.clone()),
                site: String::new(),
                lang: text("lang").unwrap_or_else(|| "all".into()),
                version: text("version").unwrap_or_default(),
                url: text("jsUrl")?,
                icon_url: None,
                custom_js: None,
                custom_css: None,
                runtime_url: text("runtimeUrl"),
                ireader_entry: Some(item.to_string()),
            })
        })
        .collect();
    let skipped = total - entries.len();
    Ok((
        RepoIndex {
            repository: url.to_string(),
            name: host,
            entries,
            ireader: true,
        },
        skipped,
    ))
}

/// A stored IReader source.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IReaderBundle {
    pub entry_json: String,
    pub runtime: String,
    pub code: String,
}

impl IReaderBundle {
    pub fn parse(script: &str) -> Option<Self> {
        let body = script.strip_prefix(MARKER)?.split_once('\n')?.1;
        let value: Value = serde_json::from_str(body).ok()?;
        let text = |k: &str| value.get(k)?.as_str().map(str::to_string);
        Some(Self {
            entry_json: text("entry")?,
            runtime: text("runtime")?,
            code: text("code")?,
        })
    }

    pub fn script(&self) -> String {
        format!(
            "{MARKER}\n{}",
            serde_json::json!({ "entry": self.entry_json, "runtime": self.runtime, "code": self.code })
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bundle_round_trips() {
        let bundle = IReaderBundle {
            entry_json: r#"{"id":"a"}"#.into(),
            runtime: "var r = 1;\n".into(),
            code: "var c = \"x\";".into(),
        };
        assert_eq!(IReaderBundle::parse(&bundle.script()), Some(bundle));
        assert_eq!(IReaderBundle::parse("exports.default = {};"), None);
    }

    #[test]
    fn an_index_is_told_from_an_lnreader_list() {
        assert!(looks_like_index(br#"[{"pkg":"a.b","name":"X","js":"x.js"}]"#));
        assert!(!looks_like_index(
            br#"[{"id":"x","name":"X","url":"https://a.test/x.js"}]"#
        ));
        assert!(!looks_like_index(b"[]"));
        assert!(!looks_like_index(b"{}"));
    }
}
