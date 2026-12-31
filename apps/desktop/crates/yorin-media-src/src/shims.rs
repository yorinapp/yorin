//! The Sora and Hayase shims (`contracts/source-shims`): plain JS beside the media prelude, the same bytes on every
//! platform, pinned by `shims.sha256` (the copies here are checked against it and against the contract's files).

use crate::{sha256_hex, MediaError};

pub const SORA_SHIM: &str = include_str!("shims/sora-shim.js");
pub const HAYASE_SHIM: &str = include_str!("shims/hayase-shim.js");
const PINS: &str = include_str!("shims/shims.sha256");
// Step 3: the Seanime shim and its bases come straight from the contract (the manga crate and the novel crate load
// the same files); the novel runtime's vendor gives it `LoadDoc`. All are checked against the contract's pins.
const CONTRACT_PINS: &str = include_str!("../../../../../contracts/source-shims/shims.sha256");
const SHIM_BASE: &str = include_str!("../../../../../contracts/source-shims/common/shim-base.js");
const SEANIME_SHIM: &str = include_str!("../../../../../contracts/source-shims/seanime/seanime-shim.js");
const TS_STRIP: &str = include_str!("../../../../../contracts/source-shims/seanime/ts-strip.js");
const NOVEL_VENDOR: &str = include_str!("../../../../../shared/novel-runtime/dist/vendor.js");

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Shim {
    Sora,
    Hayase,
}

impl Shim {
    fn path(self) -> &'static str {
        match self {
            Shim::Sora => "sora/sora-shim.js",
            Shim::Hayase => "hayase/hayase-shim.js",
        }
    }

    fn text(self) -> &'static str {
        match self {
            Shim::Sora => SORA_SHIM,
            Shim::Hayase => HAYASE_SHIM,
        }
    }

    /// The pinned hash.
    pub fn pin(self) -> Option<&'static str> {
        PINS.lines().find_map(|line| {
            let mut parts = line.split_whitespace();
            let hash = parts.next()?;
            (parts.next()? == self.path()).then_some(hash)
        })
    }

    /// The shim's text; refused when it does not match its pin.
    pub fn source(self) -> Result<&'static str, MediaError> {
        let digest = sha256_hex(self.text().as_bytes());
        match self.pin() {
            Some(pin) if pin == digest => Ok(self.text()),
            pin => Err(MediaError::Integrity {
                expected: pin.unwrap_or_default().chars().take(12).collect(),
                actual: digest.chars().take(12).collect(),
            }),
        }
    }
}

fn contract_checked(path: &str, text: &str) -> Result<(), MediaError> {
    let digest = sha256_hex(text.as_bytes());
    let pin = CONTRACT_PINS.lines().find_map(|line| {
        let mut parts = line.split_whitespace();
        let hash = parts.next()?;
        (parts.next()? == path).then_some(hash)
    });
    match pin {
        Some(expected) if expected == digest => Ok(()),
        pin => Err(MediaError::Integrity {
            expected: pin.unwrap_or_default().chars().take(12).collect(),
            actual: digest.chars().take(12).collect(),
        }),
    }
}

/// What a Seanime media context loads before `__seanimeShim.load`: the novel runtime's vendor (`LoadDoc`), the shared
/// base and the shim, one script, pin-checked.
pub fn seanime_script() -> Result<String, MediaError> {
    contract_checked("common/shim-base.js", SHIM_BASE)?;
    contract_checked("seanime/seanime-shim.js", SEANIME_SHIM)?;
    Ok(format!("{NOVEL_VENDOR}\n{SHIM_BASE}\n{SEANIME_SHIM}"))
}

/// The shim script of a Seanime online-streaming provider: [`seanime_script`] and the `load` of the two globals the
/// stored script sets (`seanime.rs`).
pub fn seanime_stream_shim() -> Result<String, MediaError> {
    Ok(format!(
        "{}\n__seanimeShim.load(globalThis.__seanimeEntry, globalThis.__seanimeCode);",
        seanime_script()?
    ))
}

/// `ts-strip.js` (the bundled TypeScript transform), pin-checked: a Seanime context loads it before
/// `__seanimeShim.load` only when the extension is TypeScript.
pub fn ts_strip() -> Result<&'static str, MediaError> {
    contract_checked("seanime/ts-strip.js", TS_STRIP)?;
    Ok(TS_STRIP)
}

/// Whether a Seanime load entry (`{manifest, manifestUrl}`) is a TypeScript extension.
pub fn seanime_is_typescript(entry: &serde_json::Value) -> bool {
    entry["manifest"]["language"]
        .as_str()
        .is_some_and(|l| l.eq_ignore_ascii_case("typescript"))
}

/// [`seanime_stream_shim`] for a stored stream script (`SeanimeStream::bundle`): with `ts-strip.js` before the
/// `load` when its entry is TypeScript.
pub fn seanime_stream_shim_for(script: &str) -> Result<String, MediaError> {
    let entry = script
        .lines()
        .next()
        .and_then(|line| line.strip_prefix("globalThis.__seanimeEntry = "))
        .and_then(|rest| rest.strip_suffix(';'))
        .and_then(|json| serde_json::from_str::<serde_json::Value>(json).ok());
    if !entry.as_ref().is_some_and(seanime_is_typescript) {
        return seanime_stream_shim();
    }
    Ok(format!(
        "{}\n{}\n__seanimeShim.load(globalThis.__seanimeEntry, globalThis.__seanimeCode);",
        seanime_script()?,
        ts_strip()?
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shims_match_their_pins() {
        assert!(Shim::Sora.source().is_ok());
        assert!(Shim::Hayase.source().is_ok());
    }

    #[test]
    fn the_seanime_shim_matches_the_contract_pins() {
        assert!(seanime_script().is_ok());
        assert!(ts_strip().is_ok());
        let ts = "globalThis.__seanimeEntry = {\"manifest\":{\"language\":\"typescript\"}};\nglobalThis.__seanimeCode = \"\";\n";
        assert!(seanime_stream_shim_for(ts).unwrap().contains("__tsStrip"));
        let js = ts.replace("typescript", "javascript");
        assert_eq!(seanime_stream_shim_for(&js).unwrap(), seanime_stream_shim().unwrap());
        assert!(seanime_stream_shim()
            .unwrap()
            .ends_with("__seanimeShim.load(globalThis.__seanimeEntry, globalThis.__seanimeCode);"));
    }

    #[test]
    fn the_shims_are_the_contract_files() {
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../../contracts/source-shims");
        if let Ok(text) = std::fs::read_to_string(root.join("sora/sora-shim.js")) {
            assert_eq!(text, SORA_SHIM);
            assert_eq!(
                std::fs::read_to_string(root.join("hayase/hayase-shim.js")).unwrap(),
                HAYASE_SHIM
            );
            assert_eq!(std::fs::read_to_string(root.join("shims.sha256")).unwrap(), PINS);
        }
    }
}
