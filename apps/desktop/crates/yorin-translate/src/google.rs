//! Google's free web endpoint: request building and response parsing. README, "Google free".

use serde_json::Value;

use crate::text::{is_ws, normalize_newlines, trim};

pub const URL_TEMPLATE: &str = "https://translate.googleapis.com/translate_a/single?client=gtx&sl={sl}&tl={tl}&dt=t";
pub const SEPARATOR: &str = "\n|||\n";
pub const CONTENT_TYPE: &str = "application/x-www-form-urlencoded;charset=UTF-8";

/// Percent-encoding: unreserved characters stay, every other UTF-8 byte is `%XX`.
pub fn percent_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len() * 3);
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoogleRequest {
    pub method: &'static str,
    pub url: String,
    pub content_type: &'static str,
    pub body: String,
}

/// `sl`/`tl` are Google codes (`languages::google_code`).
pub fn google_request(texts: &[String], sl: &str, tl: &str) -> GoogleRequest {
    GoogleRequest {
        method: "POST",
        url: URL_TEMPLATE
            .replace("{sl}", &percent_encode(sl))
            .replace("{tl}", &percent_encode(tl)),
        content_type: CONTENT_TYPE,
        body: format!("q={}", percent_encode(&texts.join(SEPARATOR))),
    }
}

/// Splits at `|||` (WS allowed between the bars) and trims each part.
pub fn split_separated(t: &str) -> Vec<String> {
    let s: Vec<char> = t.chars().collect();
    let mut parts = Vec::new();
    let mut cur = String::new();
    let mut i = 0;
    while i < s.len() {
        if s[i] == '|' {
            let mut pipes = 0;
            let mut j = i;
            let mut k = i;
            while j < s.len() && pipes < 3 {
                if s[j] == '|' {
                    pipes += 1;
                    j += 1;
                    k = j;
                } else if is_ws(s[j]) {
                    j += 1;
                } else {
                    break;
                }
            }
            if pipes == 3 {
                parts.push(std::mem::take(&mut cur));
                i = k;
                continue;
            }
        }
        cur.push(s[i]);
        i += 1;
    }
    parts.push(cur);
    parts.into_iter().map(|p| trim(&p).to_string()).collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GoogleError {
    InvalidResponse,
    SeparatorMismatch,
}

impl GoogleError {
    pub fn code(self) -> &'static str {
        match self {
            Self::InvalidResponse => "invalidResponse",
            Self::SeparatorMismatch => "separatorMismatch",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoogleResult {
    pub texts: Vec<String>,
    pub detected: Option<String>,
}

pub fn google_parse(body: &str, count: usize) -> Result<GoogleResult, GoogleError> {
    let data: Value = serde_json::from_str(body).map_err(|_| GoogleError::InvalidResponse)?;
    let chunks = data
        .get(0)
        .and_then(Value::as_array)
        .ok_or(GoogleError::InvalidResponse)?;
    let mut t = String::new();
    for c in chunks {
        if let Some(s) = c.get(0).and_then(Value::as_str) {
            t.push_str(s);
        }
    }
    let detected = data.get(2).and_then(Value::as_str).map(str::to_string);
    let texts = split_separated(&normalize_newlines(&t));
    if texts.len() != count {
        return Err(GoogleError::SeparatorMismatch);
    }
    Ok(GoogleResult { texts, detected })
}
