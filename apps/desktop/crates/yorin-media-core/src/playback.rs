//! What the player does when a stream fails, starts slowly or stalls (`docs/streaming-reliability.md`, "Playback
//! errors"; fixture `playback/error-policy.json`; iOS `PlaybackPolicy.swift`). Pure: the player feeds it facts and
//! acts on the answer.

use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailureKind {
    Network,
    Timeout,
    Reset,
    Http,
    Decoder,
    Unsupported,
}

impl FailureKind {
    pub fn parse(raw: &str) -> Option<Self> {
        Some(match raw {
            "network" => Self::Network,
            "timeout" => Self::Timeout,
            "reset" => Self::Reset,
            "http" => Self::Http,
            "decoder" => Self::Decoder,
            "unsupported" => Self::Unsupported,
            _ => return None,
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Starting,
    Playing,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Action {
    /// Reopen the same stream at the same position.
    Retry,
    /// Rebuild the engine, then reopen the same stream at the same position.
    Rebuild,
    /// Open the same stream in the other engine.
    SwitchEngine,
    /// Ask the stream's add-on again for a fresh link, then reopen at the same position.
    RefreshLink,
    /// Move on to the next stream.
    Failover,
}

impl Action {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Retry => "retry",
            Self::Rebuild => "rebuild",
            Self::SwitchEngine => "switchEngine",
            Self::RefreshLink => "refreshLink",
            Self::Failover => "failover",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Failure {
    pub kind: FailureKind,
    pub status: Option<u16>,
    pub phase: Phase,
    /// Transient retries already made for this stream.
    pub retries_used: u32,
    pub engine_switch_available: bool,
    pub url_has_expiring_credentials: bool,
    /// The link was refreshed from the add-on once already.
    pub link_refreshed: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Decision {
    pub action: Action,
    pub delay_ms: u32,
    /// Only a failover counts against the stream's host in mirror health.
    pub record_mirror_failure: bool,
}

pub const MAX_RETRIES: u32 = 2;
pub const RETRY_DELAY_MS: u32 = 1500;
pub const NO_GROWTH_LIMIT_MS: u64 = 20_000;
pub const START_CAP_MS: u64 = 60_000;
pub const LONG_START_CAP_MS: u64 = 90_000;
pub const LARGE_FILE_BYTES: i64 = 15 * 1_073_741_824;
pub const STALL_SEEK_AHEAD_MS: i64 = 500;

/// Permanent: decoder and unsupported-format errors, HTTP 4xx but 408 and 429. Transient: network, timeout, reset,
/// 5xx, 408, 429 and an HTTP error without a status.
pub fn is_permanent(kind: FailureKind, status: Option<u16>) -> bool {
    match kind {
        FailureKind::Decoder | FailureKind::Unsupported => true,
        FailureKind::Http => status.is_some_and(|s| (400..500).contains(&s) && s != 408 && s != 429),
        FailureKind::Network | FailureKind::Timeout | FailureKind::Reset => false,
    }
}

/// A signed, expiring link: a query parameter named token, sig, signature, expires, exp or X-Amz-* (any case).
pub fn has_expiring_credentials(url: &str) -> bool {
    let before_fragment = url.split('#').next().unwrap_or("");
    let Some((_, query)) = before_fragment.split_once('?') else {
        return false;
    };
    query.split('&').any(|part| {
        let name = part.split('=').next().unwrap_or("").to_ascii_lowercase();
        matches!(name.as_str(), "token" | "sig" | "signature" | "expires" | "exp") || name.starts_with("x-amz-")
    })
}

pub fn decide(f: &Failure) -> Decision {
    let failover = Decision {
        action: Action::Failover,
        delay_ms: 0,
        record_mirror_failure: true,
    };
    let now = |action| Decision {
        action,
        delay_ms: 0,
        record_mirror_failure: false,
    };
    if !is_permanent(f.kind, f.status) {
        if f.retries_used < MAX_RETRIES {
            return Decision {
                action: if f.retries_used == 0 {
                    Action::Retry
                } else {
                    Action::Rebuild
                },
                delay_ms: RETRY_DELAY_MS,
                record_mirror_failure: false,
            };
        }
        return failover;
    }
    let status = if f.kind == FailureKind::Http { f.status } else { None };
    if matches!(status, Some(403 | 410)) && f.url_has_expiring_credentials && !f.link_refreshed {
        return now(Action::RefreshLink);
    }
    // A 404 or 410 means the file is gone: another engine can't help.
    if f.phase == Phase::Starting && f.engine_switch_available && !matches!(status, Some(404 | 410)) {
        return now(Action::SwitchEngine);
    }
    failover
}

/// MPEG-TS: the container says so or the URL path ends in `.ts`.
pub fn is_mpeg_ts(url: &str, container: Option<&str>) -> bool {
    if container == Some("mpegts") {
        return true;
    }
    let path = url.split('#').next().unwrap_or("").split('?').next().unwrap_or("");
    path.to_ascii_lowercase().ends_with(".ts")
}

/// How long a start may take: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s.
pub fn start_cap_ms(
    url: &str,
    container: Option<&str>,
    size_bytes: Option<i64>,
    height: Option<u32>,
    remux: bool,
) -> u64 {
    let long = is_mpeg_ts(url, container)
        || size_bytes.unwrap_or(0) >= LARGE_FILE_BYTES
        || (height.unwrap_or(0) >= 2160 && remux);
    if long {
        LONG_START_CAP_MS
    } else {
        START_CAP_MS
    }
}

/// The start watchdog: fail after 20 s without buffer growth or at the cap.
pub fn start_timed_out(elapsed_ms: u64, since_buffer_growth_ms: u64, cap_ms: u64) -> bool {
    since_buffer_growth_ms >= NO_GROWTH_LIMIT_MS || elapsed_ms >= cap_ms
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StallAction {
    SeekPastBuffer,
    Rebuild,
    Failover,
}

impl StallAction {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::SeekPastBuffer => "seekPastBuffer",
            Self::Rebuild => "rebuild",
            Self::Failover => "failover",
        }
    }
}

/// A stall during playback: first seek just past the buffered edge, then rebuild once at the same position, then
/// fail over. The position to seek to is `None` for failover.
pub fn stall(stalls_handled: u32, position_ms: i64, buffered_end_ms: i64) -> (StallAction, Option<i64>) {
    match stalls_handled {
        0 => (
            StallAction::SeekPastBuffer,
            Some(position_ms.max(buffered_end_ms) + STALL_SEEK_AHEAD_MS),
        ),
        1 => (StallAction::Rebuild, Some(position_ms)),
        _ => (StallAction::Failover, None),
    }
}
