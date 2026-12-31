//! Mana book sources (`contracts/source-shims/README.md`, "Mana"; `ManaBundle.swift`): a Mana source whose chapters
//! are documents (HTML or text) runs here as an LNReader-shaped plugin through `mana-shim.js`'s `loadNovel`, not in
//! the manga context. A Mana repository index does not say which sources are books, so the source's code decides at
//! install (`is_document_source`, the shim's rule). A source is stored as one script: a marker line and a JSON object
//! with the `sources.json` entry (`{source, repoUrl}`) and the code. The shim itself is bundled, pin-checked and loaded
//! every time.

use serde_json::Value;

use crate::{ireader::pinned, repo::PluginEntry, NovelError};

const SHIM_BASE: &str = include_str!("../../../../../contracts/source-shims/common/shim-base.js");
const SHIM: &str = include_str!("../../../../../contracts/source-shims/mana/mana-shim.js");

pub const MARKER: &str = "//yorin-shim:mana";

/// The two shim files, in load order, each checked against its pin.
pub fn scripts() -> Result<[&'static str; 2], NovelError> {
    pinned("common/shim-base.js", SHIM_BASE)?;
    pinned("mana/mana-shim.js", SHIM)?;
    Ok([SHIM_BASE, SHIM])
}

/// The shim's install rule (`__manaShim.isDocumentSource`): the code has an object key `document` (`{document:` or
/// `, "document" :`), which only a source that sends chapters as documents has.
pub fn is_document_source(code: &str) -> bool {
    let bytes = code.as_bytes();
    let word = b"document";
    let mut from = 0;
    while let Some(at) = code[from..].find("document").map(|i| i + from) {
        from = at + word.len();
        let mut before = at;
        if before > 0 && matches!(bytes[before - 1], b'"' | b'\'') {
            before -= 1;
        }
        while before > 0 && bytes[before - 1].is_ascii_whitespace() {
            before -= 1;
        }
        if before == 0 || !matches!(bytes[before - 1], b'{' | b',') {
            continue;
        }
        let mut after = from;
        if after < bytes.len() && matches!(bytes[after], b'"' | b'\'') {
            after += 1;
        }
        while after < bytes.len() && bytes[after].is_ascii_whitespace() {
            after += 1;
        }
        if after < bytes.len() && bytes[after] == b':' {
            return true;
        }
    }
    false
}

/// The Novels plugin entry of a Mana source: id `mana.<source id>` (the manga package name), its code's address.
/// `entry_json` is what the shim's `load` takes (`{source, repoUrl}`).
pub fn plugin_entry(entry_json: &str, code_url: &str, icon_url: Option<String>) -> PluginEntry {
    let entry: Value = serde_json::from_str(entry_json).unwrap_or(Value::Null);
    let source = &entry["source"];
    let text = |k: &str| source[k].as_str().filter(|s| !s.is_empty()).map(str::to_string);
    let id = text("id").unwrap_or_default();
    let langs: Vec<&str> = source["supportedLanguages"]
        .as_array()
        .map(|l| l.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    PluginEntry {
        repository: entry["repoUrl"].as_str().unwrap_or_default().to_string(),
        id: format!("mana.{id}"),
        name: text("name").unwrap_or_else(|| id.clone()),
        site: text("website").unwrap_or_default(),
        lang: match langs.as_slice() {
            [one] => one.split(['_', '-']).next().unwrap_or("all").to_lowercase(),
            _ => "all".into(),
        },
        version: text("version").unwrap_or_default(),
        url: code_url.to_string(),
        icon_url,
        custom_js: None,
        custom_css: None,
        runtime_url: None,
        ireader_entry: None,
    }
}

/// A stored Mana book source.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManaBundle {
    pub entry_json: String,
    pub code: String,
}

impl ManaBundle {
    pub fn parse(script: &str) -> Option<Self> {
        let body = script.strip_prefix(MARKER)?.split_once('\n')?.1;
        let value: Value = serde_json::from_str(body).ok()?;
        let text = |k: &str| value.get(k)?.as_str().map(str::to_string);
        Some(Self {
            entry_json: text("entry")?,
            code: text("code")?,
        })
    }

    pub fn script(&self) -> String {
        format!(
            "{MARKER}\n{}",
            serde_json::json!({ "entry": self.entry_json, "code": self.code })
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bundle_round_trips() {
        let bundle = ManaBundle {
            entry_json: r#"{"source":{"id":"a"}}"#.into(),
            code: "var c = \"x\";".into(),
        };
        assert_eq!(ManaBundle::parse(&bundle.script()), Some(bundle));
        assert_eq!(ManaBundle::parse("//yorin-shim:ireader\n{}"), None);
    }

    #[test]
    fn the_install_rule_finds_a_document_key() {
        assert!(is_document_source("return{document:response}"));
        assert!(is_document_source("return { \"document\" : r }"));
        assert!(is_document_source("x = {a: 1,\n  document: r}"));
        assert!(!is_document_source("return{pages:[]}; document.title"));
        assert!(!is_document_source("var document = 1; f(document)"));
    }

    #[test]
    fn a_plugin_entry_takes_the_source() {
        let e = plugin_entry(
            r#"{"source":{"id":"x.books","name":"Books","version":"1.0.0","website":"https://b.test","supportedLanguages":["en_US"]},"repoUrl":"https://r.test/sources.json"}"#,
            "https://r.test/sources/Books.mana",
            None,
        );
        assert_eq!(
            (e.id.as_str(), e.lang.as_str(), e.site.as_str()),
            ("mana.x.books", "en", "https://b.test")
        );
        assert_eq!(e.repository, "https://r.test/sources.json");
    }
}
