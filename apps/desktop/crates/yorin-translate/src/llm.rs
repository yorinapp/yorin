//! The fixed LLM prompt, the user message and the reply parser. README, "LLM prompt and reply".

use serde_json::Value;

use crate::languages::prompt_name;

pub const SYSTEM_TEMPLATE: &str = "You translate {kind} from {source} into {target}.\n\
Reply with JSON only, in exactly this form: {\"t\":[{\"id\":1,\"text\":\"...\"}]}, with one entry for every id you were given, in the same order, and nothing else.\n\
Rules:\n\
- Translate the meaning naturally and keep the tone, as a professional translator would.\n\
- Write natural, grammatical {target} as a native writer would: reorder or restructure sentences where {target} grammar needs it instead of translating word for word.\n\
- Keep line breaks (\\n) where they are.\n\
- Keep every placeholder like \u{27E6}1\u{27E7} exactly as written, at the matching place in the sentence.\n\
- Keep the names of people and places; write them as they are usually written in {target}.\n\
- The text may come from OCR or automatic captions and contain misread letters or words (like VAMPZRE for VAMPIRE): translate the word that was meant, and leave nothing in the source language except names.\n\
- Do not add notes, explanations or romanisation, and do not merge or split entries.\n\
- \"context\" holds the text just before these entries, for reference only: do not translate it or return it.";

/// What is being translated; it names the content in the prompt.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ContentKind {
    Subtitles,
    Book,
    Manga,
}

impl ContentKind {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "subtitles" => Some(Self::Subtitles),
            "book" => Some(Self::Book),
            "manga" => Some(Self::Manga),
            _ => None,
        }
    }

    pub fn description(self) -> &'static str {
        match self {
            Self::Subtitles => "subtitle lines from a video",
            Self::Book => "paragraphs from a book",
            Self::Manga => "speech balloons from a comic page (in reading order)",
        }
    }
}

/// The system prompt for language codes (`auto` for Detect).
pub fn system_prompt(kind: ContentKind, source: &str, target: &str) -> String {
    SYSTEM_TEMPLATE
        .replace("{kind}", kind.description())
        .replace("{source}", prompt_name(source))
        .replace("{target}", prompt_name(target))
}

/// A JSON string literal with the contract's escaping.
pub fn json_string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// `{"context":[…],"t":[{"id":1,"text":…},…]}`, context left out when empty.
pub fn user_message(texts: &[String], context: &[String]) -> String {
    let mut parts = Vec::new();
    if !context.is_empty() {
        let c: Vec<String> = context.iter().map(|s| json_string(s)).collect();
        parts.push(format!("\"context\":[{}]", c.join(",")));
    }
    let t: Vec<String> = texts
        .iter()
        .enumerate()
        .map(|(i, s)| format!("{{\"id\":{},\"text\":{}}}", i + 1, json_string(s)))
        .collect();
    parts.push(format!("\"t\":[{}]", t.join(",")));
    format!("{{{}}}", parts.join(","))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyError {
    InvalidJson,
    DuplicateId,
    UnknownId,
    MissingId,
}

impl ReplyError {
    pub fn code(self) -> &'static str {
        match self {
            Self::InvalidJson => "invalidJson",
            Self::DuplicateId => "duplicateId",
            Self::UnknownId => "unknownId",
            Self::MissingId => "missingId",
        }
    }
}

/// The index of the `}` that closes the `{` at `start`, skipping braces inside JSON strings.
fn matching_brace(s: &[char], start: usize) -> Option<usize> {
    let mut depth = 0i32;
    let mut in_str = false;
    let mut esc = false;
    for (i, &c) in s.iter().enumerate().skip(start) {
        if in_str {
            if esc {
                esc = false;
            } else if c == '\\' {
                esc = true;
            } else if c == '"' {
                in_str = false;
            }
            continue;
        }
        match c {
            '"' => in_str = true,
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 {
                    return Some(i);
                }
            }
            _ => {}
        }
    }
    None
}

fn entry_id(v: &Value) -> Option<i64> {
    match v {
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                Some(i)
            } else {
                n.as_f64()
                    .filter(|f| f.fract() == 0.0 && f.is_finite())
                    .map(|f| f as i64)
            }
        }
        Value::String(s) if !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()) => s.parse().ok(),
        _ => None,
    }
}

/// The reply's texts in id order, or why the batch failed.
pub fn parse_llm_reply(reply: &str, count: usize) -> Result<Vec<String>, ReplyError> {
    let chars: Vec<char> = reply.chars().collect();
    let mut list = None;
    for (j, _) in chars.iter().enumerate().filter(|(_, c)| **c == '{') {
        let Some(e) = matching_brace(&chars, j) else { continue };
        let slice: String = chars[j..=e].iter().collect();
        if let Ok(Value::Object(mut o)) = serde_json::from_str::<Value>(&slice) {
            if let Some(Value::Array(a)) = o.remove("t") {
                list = Some(a);
                break;
            }
        }
    }
    let list = list.ok_or(ReplyError::InvalidJson)?;
    let mut entries: Vec<(i64, String)> = Vec::new();
    for e in &list {
        let text = e.get("text").and_then(Value::as_str).ok_or(ReplyError::InvalidJson)?;
        let id = e.get("id").and_then(entry_id).ok_or(ReplyError::InvalidJson)?;
        entries.push((id, text.to_string()));
    }
    let mut seen = std::collections::HashSet::new();
    if entries.iter().any(|(id, _)| !seen.insert(*id)) {
        return Err(ReplyError::DuplicateId);
    }
    if entries.iter().any(|(id, _)| *id < 1 || *id > count as i64) {
        return Err(ReplyError::UnknownId);
    }
    if entries.len() != count {
        return Err(ReplyError::MissingId);
    }
    entries.sort_by_key(|(id, _)| *id);
    Ok(entries.into_iter().map(|(_, t)| t).collect())
}
