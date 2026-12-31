//! Source resilience rules shared with iOS, Android and Flutter (`contracts/fixtures/sources/resilience`):
//! `classify`, `challenge_solved`, the per-host challenge gate, the per-host rate-limit pause and `list_state`.
//! Pure: time is a plain number of seconds, so every fixture case runs without a clock.

use std::collections::HashMap;

use serde::Serialize;

use crate::WebCookie;

pub const HIDDEN_ATTEMPT_SECONDS: f64 = 10.0;
pub const DISMISS_COOLDOWN_SECONDS: f64 = 300.0;
pub const DEFAULT_RETRY_AFTER_SECONDS: u64 = 30;
pub const MIN_RETRY_AFTER_SECONDS: u64 = 1;
pub const MAX_RETRY_AFTER_SECONDS: u64 = 300;
pub const DOWNLOAD_RETRIES_AFTER_PAUSE: u32 = 1;
pub const BODY_SNIFF_BYTES: usize = 16384;

const CHECK_MARKS: &[&str] = &["just a moment", "cf-chl", "challenge-platform", "turnstile"];
const BLOCK_MARKS: &[&str] = &[
    "sorry, you have been blocked",
    "you are unable to access",
    "cf-error-details",
    "error code: 1020",
    "access denied | ",
];

/// What a response means for a source.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Outcome {
    Ok,
    Challenge,
    Blocked,
    #[serde(rename_all = "camelCase")]
    RateLimited {
        retry_after_seconds: u64,
    },
    HttpError {
        status: u16,
    },
}

fn header<'a>(headers: &'a [(String, String)], name: &str) -> Option<&'a str> {
    headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case(name))
        .map(|(_, v)| v.trim())
}

/// Days since 1970-01-01 of a proleptic Gregorian date.
fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146097 + doe - 719468
}

/// An IMF-fixdate (`Wed, 30 Dec 2026 10:01:30 GMT`) as Unix seconds.
pub fn parse_http_date(v: &str) -> Option<i64> {
    let b = v.as_bytes();
    if b.len() != 29 || !v.is_ascii() || &v[3..5] != ", " || &v[25..] != " GMT" {
        return None;
    }
    if !v[..3].bytes().all(|c| c.is_ascii_alphabetic()) {
        return None;
    }
    let day: i64 = v[5..7].parse().ok()?;
    let month = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]
    .iter()
    .position(|m| v[8..11].eq_ignore_ascii_case(m))? as i64
        + 1;
    let year: i64 = v[12..16].parse().ok()?;
    let (h, mi, s): (i64, i64, i64) = (
        v[17..19].parse().ok()?,
        v[20..22].parse().ok()?,
        v[23..25].parse().ok()?,
    );
    if &v[16..17] != " " || &v[19..20] != ":" || &v[22..23] != ":" || &v[7..8] != " " || &v[11..12] != " " {
        return None;
    }
    Some(days_from_civil(year, month, day) * 86400 + h * 3600 + mi * 60 + s)
}

/// `Retry-After` as seconds, clamped to 1…300; missing or odd values are 30. `now` is Unix seconds.
pub fn retry_after_seconds(value: Option<&str>, now: f64) -> u64 {
    let mut s = DEFAULT_RETRY_AFTER_SECONDS as f64;
    if let Some(v) = value.map(str::trim) {
        if !v.is_empty() && v.bytes().all(|c| c.is_ascii_digit()) {
            s = v.parse::<f64>().unwrap_or(s);
        } else if let Some(at) = parse_http_date(v) {
            s = (at as f64 - now).ceil();
        }
    }
    s.clamp(MIN_RETRY_AFTER_SECONDS as f64, MAX_RETRY_AFTER_SECONDS as f64) as u64
}

/// Classifies a response. `body` is its first bytes; `now` is Unix seconds (for an HTTP-date `Retry-After`).
pub fn classify(status: u16, headers: &[(String, String)], body: &[u8], now: f64) -> Outcome {
    if (100..400).contains(&status) {
        return Outcome::Ok;
    }
    // Cloudflare's origin errors (520 to 527): the site is down. Their pages carry `cf-error-details` like a refusal.
    if (520..=527).contains(&status) {
        return Outcome::HttpError { status };
    }
    let head = String::from_utf8_lossy(&body[..body.len().min(BODY_SNIFF_BYTES)]).to_lowercase();
    let check_mark = CHECK_MARKS.iter().any(|m| head.contains(m));
    let block_page = !check_mark && BLOCK_MARKS.iter().any(|m| head.contains(m));
    let check_status = matches!(status, 403 | 429 | 503);
    if check_status && header(headers, "cf-mitigated").is_some_and(|v| v.eq_ignore_ascii_case("challenge")) {
        return Outcome::Challenge;
    }
    if block_page {
        return Outcome::Blocked;
    }
    if check_status && check_mark {
        return Outcome::Challenge;
    }
    if matches!(status, 403 | 503)
        && header(headers, "server").is_some_and(|v| v.to_ascii_lowercase().contains("cloudflare"))
        && header(headers, "content-type").is_some_and(|v| v.to_ascii_lowercase().contains("text/html"))
    {
        return Outcome::Challenge;
    }
    let ra = header(headers, "retry-after");
    if status == 429 || (status == 503 && ra.is_some()) {
        return Outcome::RateLimited {
            retry_after_seconds: retry_after_seconds(ra, now),
        };
    }
    Outcome::HttpError { status }
}

/// True when some cookie is a fresh, unexpired `cf_clearance` covering `host` (`before` = the value held when the
/// check began). `now` is Unix seconds.
pub fn challenge_solved(cookies: &[WebCookie], host: &str, before: Option<&str>, now: i64) -> bool {
    let host = host.to_ascii_lowercase();
    cookies.iter().any(|c| {
        if c.name != "cf_clearance" || c.value.is_empty() || Some(c.value.as_str()) == before {
            return false;
        }
        if c.expires.is_some_and(|e| e <= now) {
            return false;
        }
        let Some(d) = c.domain.as_deref() else { return true };
        let d = d.to_ascii_lowercase();
        let d = d.strip_prefix('.').unwrap_or(&d);
        host == d || host.ends_with(&format!(".{d}"))
    })
}

// MARK: gate

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "action", rename_all = "camelCase")]
pub enum GateAnswer {
    Send,
    Wait,
    Fail {
        error: &'static str,
    },
    StartHidden,
    ShowSheet,
    None,
    Retry {
        ids: Vec<String>,
    },
    #[serde(rename_all = "camelCase")]
    FailQueued {
        ids: Vec<String>,
        error: &'static str,
        cooldown_until: f64,
    },
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Phase {
    Idle,
    Hidden { started_at: f64 },
    Visible,
    Cooldown { until: f64 },
}

#[derive(Debug)]
struct HostGate {
    phase: Phase,
    queue: Vec<String>,
}

/// One challenge at a time per host; the others queue; a dismissed check cools the host down for 5 minutes.
#[derive(Debug, Default)]
pub struct Gate {
    hosts: HashMap<String, HostGate>,
}

impl Gate {
    fn host(&mut self, host: &str, t: f64) -> &mut HostGate {
        let h = self.hosts.entry(host.to_string()).or_insert(HostGate {
            phase: Phase::Idle,
            queue: Vec::new(),
        });
        if matches!(h.phase, Phase::Cooldown { until } if t >= until) {
            h.phase = Phase::Idle;
            h.queue.clear();
        }
        h
    }

    fn cool(h: &mut HostGate, t: f64) -> GateAnswer {
        let until = t + DISMISS_COOLDOWN_SECONDS;
        let ids = std::mem::take(&mut h.queue);
        h.phase = Phase::Cooldown { until };
        GateAnswer::FailQueued {
            ids,
            error: "challengeDismissed",
            cooldown_until: until,
        }
    }

    pub fn request(&mut self, host: &str, id: &str, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        match h.phase {
            Phase::Idle => GateAnswer::Send,
            Phase::Cooldown { .. } => GateAnswer::Fail {
                error: "challengeDismissed",
            },
            _ => {
                h.queue.push(id.to_string());
                GateAnswer::Wait
            }
        }
    }

    /// A response classified `Challenge`; `retried` when it came back after a clearance.
    pub fn challenge(&mut self, host: &str, id: &str, retried: bool, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        if matches!(h.phase, Phase::Cooldown { .. }) {
            return GateAnswer::Fail {
                error: "challengeDismissed",
            };
        }
        h.queue.push(id.to_string());
        if retried {
            return Self::cool(h, t);
        }
        if matches!(h.phase, Phase::Idle) {
            h.phase = Phase::Hidden { started_at: t };
            return GateAnswer::StartHidden;
        }
        GateAnswer::Wait
    }

    pub fn tick(&mut self, host: &str, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        if let Phase::Hidden { started_at } = h.phase {
            if t - started_at >= HIDDEN_ATTEMPT_SECONDS {
                h.phase = Phase::Visible;
                return GateAnswer::ShowSheet;
            }
        }
        GateAnswer::None
    }

    /// The sheet is wanted now (the hidden attempt gave up early): same answer as a tick after 10 s.
    pub fn show_sheet_now(&mut self, host: &str, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        if matches!(h.phase, Phase::Hidden { .. }) {
            h.phase = Phase::Visible;
            return GateAnswer::ShowSheet;
        }
        GateAnswer::None
    }

    pub fn cleared(&mut self, host: &str, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        let ids = std::mem::take(&mut h.queue);
        h.phase = Phase::Idle;
        GateAnswer::Retry { ids }
    }

    /// `dismissed` or `unsolved`.
    pub fn dismissed(&mut self, host: &str, t: f64) -> GateAnswer {
        let h = self.host(host, t);
        if matches!(h.phase, Phase::Visible) {
            Self::cool(h, t)
        } else {
            GateAnswer::None
        }
    }

    /// The user opened the check on purpose: the cooldown no longer applies.
    pub fn reset(&mut self, host: &str) {
        if let Some(h) = self.hosts.get_mut(host) {
            if matches!(h.phase, Phase::Cooldown { .. }) {
                h.phase = Phase::Idle;
            }
        }
    }
}

// MARK: rate limit pause

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RequestKind {
    Browse,
    Download,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "action", rename_all = "camelCase")]
pub enum PauseAnswer {
    Send,
    WaitUntil {
        until: f64,
    },
    #[serde(rename_all = "camelCase")]
    Fail {
        error: &'static str,
        paused_until: f64,
        message: PauseMessage,
    },
    Done,
    RetryAt {
        at: f64,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct PauseMessage {
    pub key: &'static str,
    pub seconds: u64,
}

/// `pausedUntil` per host.
#[derive(Debug, Default)]
pub struct RatePause {
    until: HashMap<String, f64>,
}

impl RatePause {
    fn fail(&self, host: &str, t: f64) -> PauseAnswer {
        let p = self.until.get(host).copied().unwrap_or(t);
        PauseAnswer::Fail {
            error: "rateLimited",
            paused_until: p,
            message: PauseMessage {
                key: "source.error.rateLimited",
                seconds: (p - t).ceil().max(0.0) as u64,
            },
        }
    }

    pub fn request(&self, host: &str, kind: RequestKind, t: f64) -> PauseAnswer {
        match self.until.get(host) {
            Some(&u) if t < u => match kind {
                RequestKind::Download => PauseAnswer::WaitUntil { until: u },
                RequestKind::Browse => self.fail(host, t),
            },
            _ => PauseAnswer::Send,
        }
    }

    /// A response's headers (status/body already classified by [`classify`] with an empty body).
    pub fn response(&mut self, host: &str, kind: RequestKind, attempt: u32, outcome: &Outcome, t: f64) -> PauseAnswer {
        let Outcome::RateLimited { retry_after_seconds } = outcome else {
            return PauseAnswer::Done;
        };
        let end = t + *retry_after_seconds as f64;
        let u = self.until.entry(host.to_string()).or_insert(end);
        if end > *u {
            *u = end;
        }
        let at = *u;
        if kind == RequestKind::Download && attempt <= DOWNLOAD_RETRIES_AFTER_PAUSE {
            return PauseAnswer::RetryAt { at };
        }
        self.fail(host, t)
    }

    /// Seconds left of the pause at `t`, if any.
    pub fn remaining(&self, host: &str, t: f64) -> Option<u64> {
        self.until.get(host).filter(|&&u| t < u).map(|&u| (u - t).ceil() as u64)
    }
}

// MARK: lists

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ListAction {
    Retry,
    OpenInWebView,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ListKind {
    Results,
    EmptyFirstPage,
    Empty,
    EndOfList,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ListState {
    pub state: ListKind,
    pub actions: Vec<ListAction>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub hint: Option<&'static str>,
}

pub fn list_state(page: u32, item_count: usize, has_site: bool) -> ListState {
    let (state, actions, hint) = if item_count > 0 {
        (ListKind::Results, vec![], None)
    } else if page > 1 {
        (ListKind::EndOfList, vec![], None)
    } else if has_site {
        (
            ListKind::EmptyFirstPage,
            vec![ListAction::Retry, ListAction::OpenInWebView],
            Some("source.empty.checkInWebView"),
        )
    } else {
        (ListKind::Empty, vec![ListAction::Retry], None)
    };
    ListState { state, actions, hint }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};

    fn load(name: &str) -> Value {
        let path = format!(
            "{}/../../../../contracts/fixtures/sources/resilience/{name}",
            env!("CARGO_MANIFEST_DIR")
        );
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    /// Numbers compare as floats (`310` equals `310.0`).
    fn norm(v: Value) -> Value {
        match v {
            Value::Number(n) => json!(n.as_f64().unwrap()),
            Value::Array(a) => Value::Array(a.into_iter().map(norm).collect()),
            Value::Object(o) => Value::Object(o.into_iter().map(|(k, v)| (k, norm(v))).collect()),
            o => o,
        }
    }

    fn headers(v: &Value) -> Vec<(String, String)> {
        v.as_object()
            .map(|o| {
                o.iter()
                    .map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string()))
                    .collect()
            })
            .unwrap_or_default()
    }

    fn unix(iso: &str) -> f64 {
        // "2026-12-30T10:00:00Z"
        let d = days_from_civil(
            iso[0..4].parse().unwrap(),
            iso[5..7].parse().unwrap(),
            iso[8..10].parse().unwrap(),
        );
        (d * 86400
            + iso[11..13].parse::<i64>().unwrap() * 3600
            + iso[14..16].parse::<i64>().unwrap() * 60
            + iso[17..19].parse::<i64>().unwrap()) as f64
    }

    #[test]
    fn timings_match_the_contract() {
        let t = load("timings.json");
        assert_eq!(t["hiddenAttemptSeconds"].as_f64().unwrap(), HIDDEN_ATTEMPT_SECONDS);
        assert_eq!(t["dismissCooldownSeconds"].as_f64().unwrap(), DISMISS_COOLDOWN_SECONDS);
        assert_eq!(
            t["defaultRetryAfterSeconds"].as_u64().unwrap(),
            DEFAULT_RETRY_AFTER_SECONDS
        );
        assert_eq!(t["minRetryAfterSeconds"].as_u64().unwrap(), MIN_RETRY_AFTER_SECONDS);
        assert_eq!(t["maxRetryAfterSeconds"].as_u64().unwrap(), MAX_RETRY_AFTER_SECONDS);
        assert_eq!(
            t["downloadRetriesAfterPause"].as_u64().unwrap() as u32,
            DOWNLOAD_RETRIES_AFTER_PAUSE
        );
        assert_eq!(t["bodySniffBytes"].as_u64().unwrap() as usize, BODY_SNIFF_BYTES);
    }

    #[test]
    fn classify_cases() {
        let f = load("classify-cases.json");
        let now = unix(f["now"].as_str().unwrap());
        for c in f["cases"].as_array().unwrap() {
            let got = classify(
                c["status"].as_u64().unwrap() as u16,
                &headers(&c["headers"]),
                c["body"].as_str().unwrap().as_bytes(),
                now,
            );
            assert_eq!(
                norm(serde_json::to_value(got).unwrap()),
                norm(c["expected"].clone()),
                "{}",
                c["name"]
            );
        }
    }

    #[test]
    fn solved_cases() {
        let f = load("solved-cases.json");
        let now = f["now"].as_i64().unwrap();
        for c in f["cases"].as_array().unwrap() {
            let url = url::Url::parse(c["url"].as_str().unwrap()).unwrap();
            let cookies: Vec<WebCookie> = c["cookies"]
                .as_array()
                .unwrap()
                .iter()
                .map(|k| WebCookie {
                    name: k["name"].as_str().unwrap().into(),
                    value: k["value"].as_str().unwrap().into(),
                    domain: k["domain"].as_str().map(String::from),
                    path: None,
                    secure: false,
                    http_only: false,
                    expires: k["expires"].as_i64(),
                })
                .collect();
            let got = challenge_solved(&cookies, url.host_str().unwrap(), c["before"].as_str(), now);
            assert_eq!(got, c["expected"].as_bool().unwrap(), "{}", c["name"]);
        }
    }

    #[test]
    fn gate_cases() {
        for c in load("gate-cases.json")["cases"].as_array().unwrap() {
            let mut g = Gate::default();
            for e in c["events"].as_array().unwrap() {
                let t = e["t"].as_f64().unwrap();
                let host = e["host"].as_str().unwrap();
                let id = e["id"].as_str().unwrap_or("");
                let got = match e["op"].as_str().unwrap() {
                    "request" => g.request(host, id, t),
                    "challenge" => g.challenge(host, id, e["retried"].as_bool().unwrap_or(false), t),
                    "tick" => g.tick(host, t),
                    "cleared" => g.cleared(host, t),
                    "dismissed" | "unsolved" => g.dismissed(host, t),
                    op => panic!("op {op}"),
                };
                assert_eq!(
                    norm(serde_json::to_value(got).unwrap()),
                    norm(e["expected"].clone()),
                    "{} @{t}",
                    c["name"]
                );
            }
        }
    }

    #[test]
    fn rate_limit_cases() {
        for c in load("rate-limit-cases.json")["cases"].as_array().unwrap() {
            let mut p = RatePause::default();
            for e in c["events"].as_array().unwrap() {
                let t = e["t"].as_f64().unwrap();
                let host = e["host"].as_str().unwrap();
                let kind = if e["kind"] == "download" {
                    RequestKind::Download
                } else {
                    RequestKind::Browse
                };
                let got = if e["op"] == "request" {
                    p.request(host, kind, t)
                } else {
                    let o = classify(e["status"].as_u64().unwrap() as u16, &headers(&e["headers"]), b"", 0.0);
                    p.response(host, kind, e["attempt"].as_u64().unwrap() as u32, &o, t)
                };
                assert_eq!(
                    norm(serde_json::to_value(got).unwrap()),
                    norm(e["expected"].clone()),
                    "{} @{t}",
                    c["name"]
                );
            }
        }
    }

    #[test]
    fn empty_cases() {
        for c in load("empty-cases.json")["cases"].as_array().unwrap() {
            let got = list_state(
                c["page"].as_u64().unwrap() as u32,
                c["itemCount"].as_u64().unwrap() as usize,
                c["hasSite"].as_bool().unwrap(),
            );
            assert_eq!(serde_json::to_value(got).unwrap(), c["expected"], "{}", c["name"]);
        }
    }
}
