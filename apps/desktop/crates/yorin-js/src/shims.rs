//! The manga shims of `contracts/source-shims` (Paperback, Mana, Suwatte, Seanime manga providers): plain JS the
//! extension thread loads after the novel runtime's `prelude.js` and `vendor.js` (an HTML parser), the shared bases
//! and the format's shim, the same bytes on every platform, pinned by `shims.sha256` (a mismatch refuses to load).
//!
//! A shim source is stored as one script, [`ShimBundle::script`]: a marker line (`//yorin-shim:paperback`) and a JSON
//! object with the repository entry and the source's code. The shim itself is never stored.

use sha2::{Digest, Sha256};

use crate::JsError;

const PRELUDE: &str = include_str!("../../../../../shared/novel-runtime/dist/prelude.js");
const VENDOR: &str = include_str!("../../../../../shared/novel-runtime/dist/vendor.js");
const SHIM_BASE: &str = include_str!("../../../../../contracts/source-shims/common/shim-base.js");
const MANGA_BASE: &str = include_str!("../../../../../contracts/source-shims/common/manga-base.js");
const PAPERBACK: &str = include_str!("../../../../../contracts/source-shims/paperback/paperback-shim.js");
const MANA: &str = include_str!("../../../../../contracts/source-shims/mana/mana-shim.js");
const SUWATTE: &str = include_str!("../../../../../contracts/source-shims/suwatte/suwatte-shim.js");
const SEANIME: &str = include_str!("../../../../../contracts/source-shims/seanime/seanime-shim.js");
const TS_STRIP: &str = include_str!("../../../../../contracts/source-shims/seanime/ts-strip.js");
const PINS: &str = include_str!("../../../../../contracts/source-shims/shims.sha256");

/// The manga formats that run through a shim.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ShimFormat {
    Paperback,
    Mana,
    Suwatte,
    Seanime,
}

impl ShimFormat {
    pub const ALL: [ShimFormat; 4] = [Self::Paperback, Self::Mana, Self::Suwatte, Self::Seanime];

    pub fn id(self) -> &'static str {
        match self {
            Self::Paperback => "paperback",
            Self::Mana => "mana",
            Self::Suwatte => "suwatte",
            Self::Seanime => "seanime",
        }
    }

    pub fn parse(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|f| f.id() == id)
    }

    /// The shim's global (`__paperbackShim`).
    pub fn loader(self) -> String {
        format!("__{}Shim", self.id())
    }

    fn path(self) -> String {
        format!("{0}/{0}-shim.js", self.id())
    }

    fn text(self) -> &'static str {
        match self {
            Self::Paperback => PAPERBACK,
            Self::Mana => MANA,
            Self::Suwatte => SUWATTE,
            Self::Seanime => SEANIME,
        }
    }
}

fn pin(path: &str) -> Option<&'static str> {
    PINS.lines().find_map(|line| {
        let mut parts = line.split_whitespace();
        let hash = parts.next()?;
        (parts.next()? == path).then_some(hash)
    })
}

fn checked(path: &str, text: &'static str) -> Result<&'static str, JsError> {
    let digest: String = Sha256::digest(text.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    match pin(path) {
        Some(expected) if expected == digest => Ok(text),
        _ => Err(JsError::Load(format!("The bundled {path} shim does not match its pin"))),
    }
}

/// The bundled shim files in load order for `format`, each checked against its pin.
pub fn preamble(format: ShimFormat) -> Result<Vec<(&'static str, &'static str)>, JsError> {
    Ok(vec![
        ("prelude.js", PRELUDE),
        ("vendor.js", VENDOR),
        ("shim-base.js", checked("common/shim-base.js", SHIM_BASE)?),
        ("manga-base.js", checked("common/manga-base.js", MANGA_BASE)?),
        ("shim.js", checked(&format.path(), format.text())?),
    ])
}

/// [`preamble`] for a stored shim source: a Seanime TypeScript extension also gets `ts-strip.js` (the bundled
/// TypeScript transform the shim converts its payload with); nothing else loads it.
pub fn preamble_for(bundle: &ShimBundle) -> Result<Vec<(&'static str, &'static str)>, JsError> {
    let mut files = preamble(bundle.format)?;
    if bundle.format == ShimFormat::Seanime && seanime_is_typescript(&bundle.entry_json) {
        files.push(("ts-strip.js", ts_strip()?));
    }
    Ok(files)
}

/// `ts-strip.js`, pin-checked.
pub fn ts_strip() -> Result<&'static str, JsError> {
    checked("seanime/ts-strip.js", TS_STRIP)
}

/// Whether a Seanime load entry (`{manifest, …}`, as JSON text) is a TypeScript extension.
pub fn seanime_is_typescript(entry_json: &str) -> bool {
    serde_json::from_str::<serde_json::Value>(entry_json).is_ok_and(|entry| {
        entry["manifest"]["language"]
            .as_str()
            .is_some_and(|l| l.eq_ignore_ascii_case("typescript"))
    })
}

/// The Seanime shim's script for a bare manifest-reading context (shim-base and the shim).
pub fn seanime_manifest_scripts() -> Result<[&'static str; 2], JsError> {
    Ok([
        checked("common/shim-base.js", SHIM_BASE)?,
        checked("seanime/seanime-shim.js", SEANIME)?,
    ])
}

/// The files a Seanime media context loads after the media prelude: the novel runtime's vendor (`LoadDoc`), the
/// shared base and the shim.
pub fn seanime_media_scripts() -> Result<[&'static str; 3], JsError> {
    Ok([
        VENDOR,
        checked("common/shim-base.js", SHIM_BASE)?,
        checked("seanime/seanime-shim.js", SEANIME)?,
    ])
}

/// The shim of `format`, pin-checked, for the pin tests.
pub fn shim_text(format: ShimFormat) -> Result<&'static str, JsError> {
    checked(&format.path(), format.text())
}

pub const MARKER: &str = "//yorin-shim:";

/// A shim source as stored: the repository entry and the source's code.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShimBundle {
    pub format: ShimFormat,
    /// What the format's `load(entryJSON, code)` takes as its first argument.
    pub entry_json: String,
    pub code: String,
}

impl ShimBundle {
    pub fn new(format: ShimFormat, entry_json: impl Into<String>, code: impl Into<String>) -> Self {
        Self {
            format,
            entry_json: entry_json.into(),
            code: code.into(),
        }
    }

    /// The stored script, or `None` for a script that is not a shim bundle.
    pub fn parse(script: &str) -> Option<Self> {
        let rest = script.strip_prefix(MARKER)?;
        let (id, body) = rest.split_once('\n')?;
        let format = ShimFormat::parse(id)?;
        let object: serde_json::Value = serde_json::from_str(body).ok()?;
        Some(Self {
            format,
            entry_json: object.get("entry")?.as_str()?.to_string(),
            code: object.get("code")?.as_str()?.to_string(),
        })
    }

    pub fn script(&self) -> String {
        format!(
            "{MARKER}{}\n{}",
            self.format.id(),
            serde_json::json!({ "entry": self.entry_json, "code": self.code })
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shims_match_their_pins() {
        for format in ShimFormat::ALL {
            assert!(shim_text(format).is_ok(), "{}", format.id());
        }
        assert!(preamble(ShimFormat::Paperback).is_ok());
        assert!(seanime_media_scripts().is_ok());
        assert!(ts_strip().is_ok());
    }

    #[test]
    fn only_a_typescript_seanime_bundle_loads_ts_strip() {
        let ts = ShimBundle::new(ShimFormat::Seanime, r#"{"manifest":{"language":"TypeScript"}}"#, "");
        let js = ShimBundle::new(ShimFormat::Seanime, r#"{"manifest":{"language":"javascript"}}"#, "");
        let names = |b: &ShimBundle| preamble_for(b).unwrap().into_iter().map(|(n, _)| n).collect::<Vec<_>>();
        assert_eq!(names(&ts).last(), Some(&"ts-strip.js"));
        assert!(!names(&js).contains(&"ts-strip.js"));
    }

    #[test]
    fn a_bundle_round_trips() {
        let bundle = ShimBundle::new(ShimFormat::Mana, r#"{"a":1}"#, "line 1\nline \"2\"");
        assert_eq!(ShimBundle::parse(&bundle.script()), Some(bundle));
        assert_eq!(ShimBundle::parse("var x = 1;"), None);
    }
}
