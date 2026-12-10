//! Opt-in, redacted diagnostics for novel downloads (`YORIN_NOVEL_TRACE=1`). Meant to be removed again once a problem is
//! understood: this one module, a handful of `trace::event` calls and the `novel_trace` command.
//!
//! Off by default (every call is a cheap no-op). On, each event is one line in `<app log dir>/novel-trace.log` and on
//! stderr. What is never written: cookie or header values, tokens, query values (only parameter names), real host
//! names (a placeholder per run: `host-1`, `host-2`, …), account data, book bytes. Callers pass addresses through
//! [`url`] and plain facts (status, counts, yes/no) as values.

use std::{
    collections::HashMap,
    io::Write,
    path::PathBuf,
    sync::{Mutex, OnceLock},
    time::{SystemTime, UNIX_EPOCH},
};

struct Trace {
    file: Option<PathBuf>,
    hosts: Mutex<HashMap<String, usize>>,
}

static TRACE: OnceLock<Option<Trace>> = OnceLock::new();

/// Switches the trace on when `YORIN_NOVEL_TRACE` is `1` or `true`; `dir` is where `novel-trace.log` goes.
pub fn init(dir: Option<PathBuf>) {
    let on = std::env::var("YORIN_NOVEL_TRACE").is_ok_and(|v| matches!(v.trim(), "1" | "true"));
    let trace = on.then(|| Trace {
        file: dir.map(|d| {
            let _ = std::fs::create_dir_all(&d);
            d.join("novel-trace.log")
        }),
        hosts: Mutex::new(HashMap::new()),
    });
    let _ = TRACE.set(trace);
}

pub fn enabled() -> bool {
    matches!(TRACE.get(), Some(Some(_)))
}

/// A short opaque-looking segment (an id, a token) is not worth keeping: letters and digits mixed, 24+ long.
fn opaque(segment: &str) -> bool {
    segment.len() >= 24
        && segment
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        && segment.chars().any(|c| c.is_ascii_digit())
        && segment.chars().any(|c| c.is_ascii_alphabetic())
}

/// `host-N/path?param&param` for an address: the host replaced by a per-run placeholder, long opaque path segments
/// replaced by `<id>`, no query values, no fragment, no credentials. Anything that is no address gives `-`.
pub fn url(address: &str) -> String {
    let Some(Some(trace)) = TRACE.get() else {
        return String::new();
    };
    redact(trace, address)
}

fn redact(trace: &Trace, address: &str) -> String {
    let Ok(parsed) = ::url::Url::parse(address) else {
        // A bare path: keep it, redacted the same way.
        return if address.starts_with('/') {
            path_of(
                address.split(['?', '#']).next().unwrap_or_default(),
                address.split_once('?').map(|q| q.1),
            )
        } else {
            "-".into()
        };
    };
    let Some(host) = parsed.host_str() else {
        return "-".into();
    };
    let n = {
        let mut hosts = trace.hosts.lock().unwrap_or_else(|e| e.into_inner());
        let next = hosts.len() + 1;
        *hosts.entry(host.to_ascii_lowercase()).or_insert(next)
    };
    format!("host-{n}{}", path_of(parsed.path(), parsed.query()))
}

fn path_of(path: &str, query: Option<&str>) -> String {
    let mut out: String = path
        .split('/')
        .map(|s| if opaque(s) { "<id>" } else { s })
        .collect::<Vec<_>>()
        .join("/");
    out.truncate(out.char_indices().nth(160).map_or(out.len(), |(i, _)| i));
    if let Some(q) = query.filter(|q| !q.is_empty()) {
        let names: Vec<&str> = q
            .split('&')
            .map(|p| p.split('=').next().unwrap_or_default())
            .filter(|n| !n.is_empty())
            .take(8)
            .collect();
        out.push('?');
        out.push_str(&names.join("&"));
    }
    out
}

/// The media type of a `Content-Type` value, nothing else.
pub fn mime(content_type: Option<&str>) -> String {
    content_type
        .and_then(|c| c.split(';').next())
        .map(|m| m.trim().to_ascii_lowercase())
        .filter(|m| !m.is_empty() && m.len() <= 64 && m.chars().all(|c| c.is_ascii_graphic()))
        .unwrap_or_else(|| "-".into())
}

/// One line: `<ms> <name> key=value …`. Values are the caller's already-redacted facts; spaces and control
/// characters are replaced so a line stays one line.
pub fn event(name: &str, fields: &[(&str, String)]) {
    let Some(Some(trace)) = TRACE.get() else { return };
    let mut line = format!(
        "{} {name}",
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or_default()
    );
    for (key, value) in fields {
        let clean: String = value
            .chars()
            .map(|c| if c.is_control() || c == ' ' { '_' } else { c })
            .take(200)
            .collect();
        line.push_str(&format!(" {key}={clean}"));
    }
    eprintln!("[novel-trace] {line}");
    if let Some(path) = &trace.file {
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(f, "{line}");
        }
    }
}

/// Yes/no for a field.
pub fn yn(b: bool) -> String {
    if b { "yes" } else { "no" }.into()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fresh() -> Trace {
        Trace {
            file: None,
            hosts: Mutex::new(HashMap::new()),
        }
    }

    #[test]
    fn hosts_become_placeholders_and_query_values_are_dropped() {
        let t = fresh();
        assert_eq!(
            redact(&t, "https://Books.Example.org/dl/new?key=SECRET&x=1#frag"),
            "host-1/dl/new?key&x"
        );
        assert_eq!(redact(&t, "https://cdn.example.net/a.epub"), "host-2/a.epub");
        assert_eq!(redact(&t, "https://books.example.org/b"), "host-1/b");
        let out = redact(
            &t,
            "https://user:pw@books.example.org/dl/aB3dE5gH7jK9mN1pQ3sT5vX7z/file?token=abc",
        );
        assert!(
            !out.contains("pw") && !out.contains("abc") && !out.contains("aB3dE5"),
            "{out}"
        );
        assert_eq!(out, "host-1/dl/<id>/file?token");
    }

    #[test]
    fn a_bare_path_is_redacted_and_junk_is_dashed() {
        let t = fresh();
        assert_eq!(redact(&t, "/get?id=7&token=zzz"), "/get?id&token");
        assert_eq!(redact(&t, "not a url"), "-");
    }

    #[test]
    fn only_the_media_type_survives() {
        assert_eq!(mime(Some("Text/HTML; charset=utf-8")), "text/html");
        assert_eq!(mime(None), "-");
    }
}
