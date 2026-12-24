//! Cue and block text to segments (tags as `⟦n⟧` placeholders) and back. README, "Segments".

use crate::text::{is_ws, normalize_newlines, trim};

pub const PLACEHOLDER_OPEN: char = '\u{27E6}';
pub const PLACEHOLDER_CLOSE: char = '\u{27E7}';

/// What the raw text is: subtitle cue (`srt`, `vtt`, `ass`), novel block (`html`) or balloon text (`plain`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    Srt,
    Vtt,
    Ass,
    Html,
    Plain,
}

impl Format {
    pub fn parse(s: &str) -> Option<Self> {
        Some(match s {
            "srt" => Self::Srt,
            "vtt" => Self::Vtt,
            "ass" | "ssa" => Self::Ass,
            "html" => Self::Html,
            "plain" => Self::Plain,
            _ => return None,
        })
    }

    /// How a `\n` of segment text is written back.
    pub fn line_break(self) -> &'static str {
        match self {
            Self::Ass => "\\N",
            Self::Html => "<br>",
            _ => "\n",
        }
    }
}

/// The text a translator sees, with what goes around it.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Segment {
    pub text: String,
    pub prefix: String,
    pub suffix: String,
    pub tags: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Text,
    Tag,
    Break,
}

struct Unit {
    kind: Kind,
    raw: String,
    ch: char,
}

const ENTITIES: [(&str, char); 7] = [
    ("&amp;", '&'),
    ("&lt;", '<'),
    ("&gt;", '>'),
    ("&quot;", '"'),
    ("&#39;", '\''),
    ("&apos;", '\''),
    ("&nbsp;", '\u{00A0}'),
];

fn starts_with_at(s: &[char], i: usize, pat: &str) -> bool {
    pat.chars().enumerate().all(|(k, p)| s.get(i + k) == Some(&p))
}

fn starts_with_ci(s: &[char], i: usize, pat: &str) -> bool {
    pat.chars()
        .enumerate()
        .all(|(k, p)| s.get(i + k).map(char::to_ascii_lowercase) == Some(p))
}

fn name_ends(s: &[char], k: usize) -> bool {
    k < s.len() && matches!(s[k], '>' | ' ' | '\t' | '\n' | '/')
}

/// Removes `<name…>…</name>` elements with their content (case-insensitive).
fn remove_element(s: &[char], name: &str) -> Vec<char> {
    let open = format!("<{name}");
    let close = format!("</{name}>");
    let mut out = Vec::with_capacity(s.len());
    let mut i = 0;
    while i < s.len() {
        if starts_with_ci(s, i, &open) && name_ends(s, i + open.len()) {
            let mut j = i + open.len();
            let mut end = None;
            while j < s.len() {
                if starts_with_ci(s, j, &close) {
                    end = Some(j + close.len());
                    break;
                }
                j += 1;
            }
            if let Some(e) = end {
                i = e;
                continue;
            }
            out.extend_from_slice(&s[i..]);
            return out;
        }
        out.push(s[i]);
        i += 1;
    }
    out
}

/// Removes `<name…>` and `</name…>` tags, keeping what is between them.
fn remove_tag(s: &[char], name: &str) -> Vec<char> {
    let open = format!("<{name}");
    let close = format!("</{name}");
    let mut out = Vec::with_capacity(s.len());
    let mut i = 0;
    'outer: while i < s.len() {
        if s[i] == '<' {
            for pre in [&open, &close] {
                let k = i + pre.chars().count();
                if starts_with_ci(s, i, pre) && name_ends(s, k) {
                    if let Some(e) = (k..s.len()).find(|&x| s[x] == '>') {
                        i = e + 1;
                        continue 'outer;
                    }
                }
            }
        }
        out.push(s[i]);
        i += 1;
    }
    out
}

fn tokenize(raw: &str, format: Format) -> Vec<Unit> {
    let mut s: Vec<char> = raw.chars().collect();
    if format == Format::Html {
        s = remove_element(&s, "rt");
        s = remove_element(&s, "rp");
        s = remove_tag(&s, "ruby");
    }
    let n = s.len();
    let mut units = Vec::new();
    let mut i = 0;
    let push = |units: &mut Vec<Unit>, kind, raw: String, ch| units.push(Unit { kind, raw, ch });
    while i < n {
        let c = s[i];
        match format {
            Format::Srt | Format::Vtt => {
                if c == '\n' {
                    push(&mut units, Kind::Break, "\n".into(), '\n');
                    i += 1;
                    continue;
                }
                if c == '<'
                    && i + 1 < n
                    && (s[i + 1].is_ascii_alphabetic() || s[i + 1] == '/' || s[i + 1].is_ascii_digit())
                {
                    let mut e = i + 1;
                    while e < n && !matches!(s[e], '<' | '>' | '\n') {
                        e += 1;
                    }
                    if e < n && s[e] == '>' {
                        push(&mut units, Kind::Tag, s[i..=e].iter().collect(), '\0');
                        i = e + 1;
                        continue;
                    }
                }
                if c == '{' && i + 1 < n && s[i + 1] == '\\' {
                    let mut e = i + 1;
                    while e < n && !matches!(s[e], '{' | '}' | '\n') {
                        e += 1;
                    }
                    if e < n && s[e] == '}' {
                        push(&mut units, Kind::Tag, s[i..=e].iter().collect(), '\0');
                        i = e + 1;
                        continue;
                    }
                }
            }
            Format::Ass => {
                if c == '{' {
                    let mut e = i + 1;
                    while e < n && !matches!(s[e], '{' | '}') {
                        e += 1;
                    }
                    if e < n && s[e] == '}' {
                        push(&mut units, Kind::Tag, s[i..=e].iter().collect(), '\0');
                        i = e + 1;
                        continue;
                    }
                }
                if c == '\\' && i + 1 < n {
                    match s[i + 1] {
                        'N' => {
                            push(&mut units, Kind::Break, "\\N".into(), '\n');
                            i += 2;
                            continue;
                        }
                        'n' | 'h' => {
                            push(&mut units, Kind::Tag, s[i..i + 2].iter().collect(), '\0');
                            i += 2;
                            continue;
                        }
                        _ => {}
                    }
                }
                if c == '\n' {
                    push(&mut units, Kind::Break, "\n".into(), '\n');
                    i += 1;
                    continue;
                }
            }
            Format::Html => {
                if c == '<' {
                    let gt = (i + 1..n).find(|&x| s[x] == '>');
                    let lt = (i + 1..n).find(|&x| s[x] == '<');
                    if let Some(e) = gt {
                        if e > i + 1 && lt.is_none_or(|l| l > e) {
                            let tag: String = s[i..=e].iter().collect();
                            let inner: String = s[i + 1..e]
                                .iter()
                                .filter(|c| **c != ' ')
                                .map(|c| c.to_ascii_lowercase())
                                .collect();
                            let inner = inner.trim_matches(is_ws);
                            if inner == "br" || inner == "br/" {
                                push(&mut units, Kind::Break, tag, '\n');
                            } else {
                                push(&mut units, Kind::Tag, tag, '\0');
                            }
                            i = e + 1;
                            continue;
                        }
                    }
                }
                if c == '&' {
                    if let Some((ent, ch)) = ENTITIES.iter().find(|(e, _)| starts_with_at(&s, i, e)) {
                        push(&mut units, Kind::Text, (*ent).into(), *ch);
                        i += ent.len();
                        continue;
                    }
                }
                if c == '\n' {
                    push(&mut units, Kind::Text, "\n".into(), ' ');
                    i += 1;
                    continue;
                }
            }
            Format::Plain => {
                if c == '\n' {
                    push(&mut units, Kind::Break, "\n".into(), '\n');
                    i += 1;
                    continue;
                }
            }
        }
        push(&mut units, Kind::Text, c.to_string(), c);
        i += 1;
    }
    units
}

fn is_drawing(units: &[Unit]) -> bool {
    units.iter().any(|u| {
        if u.kind != Kind::Tag || !u.raw.starts_with('{') {
            return false;
        }
        let c: Vec<char> = u.raw.chars().collect();
        c.windows(3)
            .any(|w| w[0] == '\\' && w[1] == 'p' && ('1'..='9').contains(&w[2]))
    })
}

/// One cue or block to a segment.
pub fn protect(raw: &str, format: Format) -> Segment {
    let units = tokenize(raw, format);
    if format == Format::Ass && is_drawing(&units) {
        return Segment {
            prefix: raw.to_string(),
            ..Default::default()
        };
    }
    let edge = |u: &Unit| u.kind != Kind::Text || is_ws(u.ch);
    let mut a = 0;
    let mut b = units.len();
    while a < b && edge(&units[a]) {
        a += 1;
    }
    while b > a && edge(&units[b - 1]) {
        b -= 1;
    }
    let prefix: String = units[..a].iter().map(|u| u.raw.as_str()).collect();
    let suffix: String = units[b..].iter().map(|u| u.raw.as_str()).collect();
    let mut text = String::new();
    let mut tags: Vec<String> = Vec::new();
    let mut i = a;
    while i < b {
        let u = &units[i];
        if u.kind == Kind::Tag {
            let mut run = String::new();
            while i < b && units[i].kind == Kind::Tag {
                run.push_str(&units[i].raw);
                i += 1;
            }
            tags.push(run);
            text.push(PLACEHOLDER_OPEN);
            text.push_str(&tags.len().to_string());
            text.push(PLACEHOLDER_CLOSE);
            continue;
        }
        text.push(u.ch);
        i += 1;
    }
    if text.is_empty() {
        return Segment {
            prefix: prefix + &suffix,
            ..Default::default()
        };
    }
    Segment {
        text,
        prefix,
        suffix,
        tags,
    }
}

/// A placeholder found in translated text: char range and id.
fn find_placeholders(t: &[char]) -> Vec<(usize, usize, usize)> {
    let mut out = Vec::new();
    let mut i = 0;
    while let Some(j) = (i..t.len()).find(|&x| t[x] == PLACEHOLDER_OPEN) {
        let mut k = j + 1;
        while k < t.len() && is_ws(t[k]) {
            k += 1;
        }
        let d = k;
        while k < t.len() && t[k].is_ascii_digit() {
            k += 1;
        }
        let digits: String = t[d..k].iter().collect();
        while k < t.len() && is_ws(t[k]) {
            k += 1;
        }
        if !digits.is_empty() && k < t.len() && t[k] == PLACEHOLDER_CLOSE {
            out.push((j, k + 1, digits.parse::<usize>().unwrap_or(usize::MAX)));
            i = k + 1;
        } else {
            i = j + 1;
        }
    }
    out
}

fn html_escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('\u{00A0}', "&nbsp;")
}

/// A translation back into the cue or block's raw form.
pub fn restore(segment: &Segment, translated: &str, format: Format) -> String {
    if segment.text.is_empty() {
        return format!("{}{}", segment.prefix, segment.suffix);
    }
    let normalized = normalize_newlines(translated);
    let mut t: String = trim(&normalized)
        .split('\n')
        .filter(|l| !trim(l).is_empty())
        .collect::<Vec<_>>()
        .join("\n");
    if t.is_empty() {
        t = segment.text.clone();
    }
    let chars: Vec<char> = t.chars().collect();
    let found = find_placeholders(&chars);
    let complete = (1..=segment.tags.len()).all(|id| found.iter().any(|p| p.2 == id));
    let emit = |part: &[char]| -> String {
        let s: String = part.iter().collect();
        let s = if format == Format::Html { html_escape(&s) } else { s };
        s.replace('\n', format.line_break())
    };
    let mut out = String::new();
    let mut used = vec![false; segment.tags.len() + 1];
    let mut pos = 0;
    for (s, e, id) in found {
        out.push_str(&emit(&chars[pos..s]));
        if complete && (1..=segment.tags.len()).contains(&id) && !used[id] {
            out.push_str(&segment.tags[id - 1]);
            used[id] = true;
        }
        pos = e;
    }
    out.push_str(&emit(&chars[pos..]));
    format!("{}{}{}", segment.prefix, out, segment.suffix)
}
