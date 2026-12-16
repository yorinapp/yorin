//! The release manifest: `{ "version", "suwayomiBytes"?, "assets": [{ "os", "arch", "url", "sha256", "size" }] }`.
//! Asset URLs may be relative to the manifest's own address. The address comes from the build, or from the
//! `YORIN_SERVER_MANIFEST` environment variable (a URL, a `file://` URL or a path) for development.

use serde::{Deserialize, Serialize};
use url::Url;

use crate::HostError;

/// Where releases are listed until a build says otherwise.
pub const DEFAULT_MANIFEST_URL: &str =
    "https://github.com/yorinapp/yorin-server/releases/latest/download/manifest.json";
/// The environment variable that points the app at another manifest (development).
pub const MANIFEST_ENV: &str = "YORIN_SERVER_MANIFEST";
/// What Suwayomi-Server's download weighs, when the manifest doesn't say (the pinned release is about 183 MB).
pub const SUWAYOMI_BYTES_FALLBACK: u64 = 183 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Asset {
    /// `macos`, `windows` or `linux`.
    pub os: String,
    /// `aarch64` or `x86_64` (empty: any).
    #[serde(default)]
    pub arch: String,
    pub url: String,
    pub sha256: String,
    #[serde(default)]
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Manifest {
    pub version: String,
    /// The size of the Suwayomi-Server download the server fetches itself on first use.
    #[serde(default)]
    pub suwayomi_bytes: Option<u64>,
    pub assets: Vec<Asset>,
}

fn os_name(s: &str) -> String {
    match s.to_ascii_lowercase().as_str() {
        "darwin" | "mac" | "macos" | "osx" => "macos".into(),
        "win" | "windows" | "win32" => "windows".into(),
        other => other.into(),
    }
}

fn arch_name(s: &str) -> &str {
    match s {
        "arm64" | "aarch64" => "aarch64",
        "x64" | "amd64" | "x86_64" => "x86_64",
        other => other,
    }
}

impl Manifest {
    pub fn parse(bytes: &[u8]) -> Result<Self, HostError> {
        let m: Self = serde_json::from_slice(bytes).map_err(|e| HostError::Manifest(e.to_string()))?;
        if m.version.trim().is_empty() {
            return Err(HostError::Manifest("it has no version".into()));
        }
        Ok(m)
    }

    /// The archive for this OS and architecture.
    pub fn asset_for(&self, os: &str, arch: &str) -> Result<&Asset, HostError> {
        let (os, arch) = (os_name(os), arch_name(arch));
        let os = os.as_str();
        self.assets
            .iter()
            .find(|a| os_name(&a.os) == os && (a.arch.is_empty() || arch_name(&a.arch) == arch))
            .ok_or_else(|| HostError::NoAsset {
                os: os.into(),
                arch: arch.into(),
            })
    }

    /// The asset's download address, made absolute against the manifest's.
    pub fn asset_url(manifest_url: &str, asset: &Asset) -> Result<String, HostError> {
        if let Ok(u) = Url::parse(&asset.url) {
            return Ok(u.to_string());
        }
        Url::parse(manifest_url)
            .and_then(|base| base.join(&asset.url))
            .map(|u| u.to_string())
            .map_err(|e| HostError::Manifest(format!("{}: {e}", asset.url)))
    }

    /// What switching the server on downloads, in bytes: the archive, and Suwayomi when that engine is on.
    pub fn download_bytes(&self, asset: &Asset, with_suwayomi: bool) -> u64 {
        asset.size
            + if with_suwayomi {
                self.suwayomi_bytes.unwrap_or(SUWAYOMI_BYTES_FALLBACK)
            } else {
                0
            }
    }
}

/// The manifest address to use: the environment's (a path becomes a `file://` URL), else the built-in one.
pub fn manifest_source(env: Option<&str>) -> String {
    match env.map(str::trim).filter(|s| !s.is_empty()) {
        Some(v) if v.contains("://") => v.to_string(),
        Some(path) => Url::from_file_path(path)
            .map(|u| u.to_string())
            .unwrap_or_else(|_| DEFAULT_MANIFEST_URL.to_string()),
        None => DEFAULT_MANIFEST_URL.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const JSON: &str = r#"{
      "version": "1.2.0",
      "suwayomiBytes": 191889408,
      "assets": [
        { "os": "macos", "arch": "aarch64", "url": "yorin-server-1.2.0-macos-aarch64.tar.gz", "sha256": "aa", "size": 70000000 },
        { "os": "windows", "arch": "x86_64", "url": "https://example.test/yorin-server-win.zip", "sha256": "bb", "size": 80000000 },
        { "os": "linux", "url": "yorin-server-linux.tar.gz", "sha256": "cc" }
      ]
    }"#;

    #[test]
    fn picks_the_asset_for_this_os_and_arch() {
        let m = Manifest::parse(JSON.as_bytes()).unwrap();
        assert_eq!(m.asset_for("macos", "aarch64").unwrap().sha256, "aa");
        assert_eq!(m.asset_for("darwin", "arm64").unwrap().sha256, "aa");
        assert_eq!(m.asset_for("windows", "x86_64").unwrap().sha256, "bb");
        assert_eq!(m.asset_for("linux", "aarch64").unwrap().sha256, "cc");
        assert!(matches!(m.asset_for("macos", "x86_64"), Err(HostError::NoAsset { .. })));
    }

    #[test]
    fn relative_urls_join_the_manifest_address() {
        let m = Manifest::parse(JSON.as_bytes()).unwrap();
        let a = m.asset_for("macos", "aarch64").unwrap();
        assert_eq!(
            Manifest::asset_url("file:///tmp/dist/manifest.json", a).unwrap(),
            "file:///tmp/dist/yorin-server-1.2.0-macos-aarch64.tar.gz"
        );
        let w = m.asset_for("windows", "x86_64").unwrap();
        assert_eq!(
            Manifest::asset_url("file:///tmp/dist/manifest.json", w).unwrap(),
            "https://example.test/yorin-server-win.zip"
        );
    }

    #[test]
    fn download_size_counts_suwayomi_only_when_it_is_on() {
        let m = Manifest::parse(JSON.as_bytes()).unwrap();
        let a = m.asset_for("macos", "aarch64").unwrap();
        assert_eq!(m.download_bytes(a, false), 70_000_000);
        assert_eq!(m.download_bytes(a, true), 70_000_000 + 191_889_408);
    }

    #[test]
    fn rejects_a_manifest_without_a_version() {
        assert!(Manifest::parse(br#"{"version":" ","assets":[]}"#).is_err());
        assert!(Manifest::parse(b"nope").is_err());
    }

    #[test]
    fn the_environment_wins_and_paths_become_file_urls() {
        assert_eq!(manifest_source(None), DEFAULT_MANIFEST_URL);
        assert_eq!(manifest_source(Some("  ")), DEFAULT_MANIFEST_URL);
        assert_eq!(manifest_source(Some("https://a.test/m.json")), "https://a.test/m.json");
        #[cfg(unix)]
        assert_eq!(manifest_source(Some("/tmp/m.json")), "file:///tmp/m.json");
    }
}
