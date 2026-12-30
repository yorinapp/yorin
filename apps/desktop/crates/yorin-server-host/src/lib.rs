//! Hosting Yorin Server in the desktop app (`docs/yorin-server.md`, "On desktop (built in)"). The server is a separate
//! GPL program in its own repository; the app downloads its release for this OS when the user first switches it on,
//! checks the checksum, runs it as a child process and stops it when the app quits. Nothing here links to it.
//!
//! - [`manifest`]: the release manifest (`manifest.json`, one archive per OS and architecture, each with a SHA-256).
//! - [`bridge`]: the extension endpoints (CloudStream Bridge v1, Aniyomi through the extension host).
//! - [`mihon_index`]: Mihon's protobuf store index (`index.pb`), read to recognise, name and count a repository.
//! - [`mihon`]: Mihon manga sources through the extension host (`mihon/call`): browse, filters, details, chapters, pages, images.
//! - [`fetch`]: `file://` and http(s) downloads with progress.
//! - [`install`]: download, verify, unpack into the app data folder, remember the version.
//! - [`supervisor`]: the child process: ready detection, status, restarts with backoff, a clean stop.
//! - [`rules`]: the client rules every Yorin app shares (`contracts/fixtures/yorin-server`): pairing links, `yorin.json`,
//!   URLs and ids, the connection state, pasted repository links.
//! - [`identity`], [`pairing`]: the server's id and token (`server.json`), the pairing link and its QR code.

pub mod bridge;
pub mod fetch;
pub mod identity;
pub mod install;
pub mod lifetime;
pub mod manifest;
pub mod mihon;
pub mod mihon_index;
pub mod pairing;
pub mod rules;
pub mod supervisor;

use std::fmt;

/// What can go wrong between "turn it on" and a running server. Messages are for the user.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HostError {
    Manifest(String),
    NoAsset { os: String, arch: String },
    Download(String),
    Checksum { expected: String, actual: String },
    Unpack(String),
    Io(String),
}

impl fmt::Display for HostError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Manifest(m) => write!(f, "The Yorin server's release list couldn't be read: {m}"),
            Self::NoAsset { os, arch } => write!(f, "There is no Yorin server download for {os} ({arch}) yet."),
            Self::Download(m) => write!(f, "The Yorin server couldn't be downloaded: {m}"),
            Self::Checksum { .. } => write!(
                f,
                "The downloaded Yorin server didn't match its checksum, so it was deleted. Try again."
            ),
            Self::Unpack(m) => write!(f, "The Yorin server couldn't be unpacked: {m}"),
            Self::Io(m) => write!(f, "{m}"),
        }
    }
}

impl std::error::Error for HostError {}

impl From<std::io::Error> for HostError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e.to_string())
    }
}

/// The OS name releases use: `macos`, `windows`, `linux`.
pub fn current_os() -> &'static str {
    std::env::consts::OS
}

/// The architecture releases use: `aarch64`, `x86_64`.
pub fn current_arch() -> &'static str {
    std::env::consts::ARCH
}
