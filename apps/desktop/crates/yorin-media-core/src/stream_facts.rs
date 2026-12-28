//! The shared stream facts (`contracts/fixtures/stremio/README.md`, "Stream facts, exactly"; iOS `StreamFacts.swift`):
//! debrid service and cache state, size, resolution, HDR, codec, bit depth, audio formats and languages, read the same
//! way on every platform. [`crate::release`] stays the desktop's richer display parser; ranking, autoplay and failover
//! use these facts.

use serde::Serialize;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamFacts {
    /// `rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed`, `unknown` (debrid markers without a service) or `none`.
    pub debrid: String,
    /// `None` = unknown (always for `debrid == "none"`).
    pub cached: Option<bool>,
    pub size_bytes: Option<i64>,
    pub resolution: Option<String>,
    /// `none`, `hdr10`, `hdr10plus`, `dv`.
    pub hdr: &'static str,
    /// `h264`, `h265`, `av1`, `other`.
    pub codec: &'static str,
    pub ten_bit: bool,
    /// In the order aac, ac3, eac3, dts, truehd, atmos.
    pub audio: Vec<&'static str>,
    /// ISO 639-1 codes in the table's order, `mul` for multi / dual audio.
    pub languages: Vec<&'static str>,
}

impl StreamFacts {
    pub fn is_debrid(&self) -> bool {
        self.debrid != "none"
    }

    /// A debrid stream the service doesn't hold yet.
    pub fn is_uncached_debrid(&self) -> bool {
        self.is_debrid() && self.cached == Some(false)
    }
}

const SHORT_CODES: [&str; 7] = ["rd", "ad", "pm", "tb", "dl", "oc", "ed"];
const LONG_NAMES: [(&str, &str); 7] = [
    ("realdebrid", "rd"),
    ("alldebrid", "ad"),
    ("premiumize", "pm"),
    ("torbox", "tb"),
    ("debridlink", "dl"),
    ("offcloud", "oc"),
    ("easydebrid", "ed"),
];
const RESOLUTIONS: [(&str, &str); 11] = [
    ("4320p", "4320p"),
    ("2160p", "2160p"),
    ("4k", "2160p"),
    ("uhd", "2160p"),
    ("1440p", "1440p"),
    ("1080p", "1080p"),
    ("720p", "720p"),
    ("576p", "576p"),
    ("480p", "480p"),
    ("360p", "360p"),
    ("240p", "240p"),
];
const UNITS: [(&str, f64); 8] = [
    ("kb", 1024.0),
    ("kib", 1024.0),
    ("mb", 1_048_576.0),
    ("mib", 1_048_576.0),
    ("gb", 1_073_741_824.0),
    ("gib", 1_073_741_824.0),
    ("tb", 1_099_511_627_776.0),
    ("tib", 1_099_511_627_776.0),
];
type LanguageRow = (&'static str, &'static [&'static str], &'static [&'static str]);
const LANGUAGES: [LanguageRow; 13] = [
    ("en", &["english", "eng"], &["🇬🇧", "🇺🇸"]),
    ("ja", &["japanese", "jpn", "jap"], &["🇯🇵"]),
    ("fr", &["french", "fre", "fra", "vff", "vf"], &["🇫🇷"]),
    ("de", &["german", "ger", "deu"], &["🇩🇪"]),
    ("es", &["spanish", "spa", "esp", "latino", "castellano"], &["🇪🇸", "🇲🇽"]),
    ("it", &["italian", "ita"], &["🇮🇹"]),
    ("pt", &["portuguese", "por"], &["🇵🇹", "🇧🇷"]),
    ("ru", &["russian", "rus"], &["🇷🇺"]),
    ("ko", &["korean", "kor"], &["🇰🇷"]),
    ("zh", &["chinese", "chs", "cht", "mandarin"], &["🇨🇳", "🇹🇼"]),
    ("hi", &["hindi", "hin"], &["🇮🇳"]),
    ("ar", &["arabic", "ara"], &["🇸🇦"]),
    ("mul", &["multi", "dual"], &[]),
];

/// Maximal runs of ASCII letters and digits.
pub fn tokens(text: &str) -> Vec<String> {
    text.split(|c: char| !(c.is_ascii_lowercase() || c.is_ascii_digit()))
        .filter(|t| !t.is_empty())
        .map(str::to_string)
        .collect()
}

pub fn parse(
    name: Option<&str>,
    title: Option<&str>,
    description: Option<&str>,
    filename: Option<&str>,
    video_size: Option<i64>,
) -> StreamFacts {
    let text = [name, title, description, filename]
        .into_iter()
        .flatten()
        .filter(|f| !f.is_empty())
        .collect::<Vec<_>>()
        .join("\n");
    let lower = text.to_lowercase();
    let norm = lower.replace("dd+", "ddp").replace("hdr10+", "hdr10plus");
    let tokens = tokens(&norm);
    let has = |t: &str| tokens.iter().any(|x| x == t);
    let pair = |a: &str, b: &str| tokens.windows(2).any(|w| w[0] == a && w[1] == b);

    // Service tags in the name: "[RD+]", "TB⚡", "[RD download]".
    let name_lower = name.unwrap_or("").to_lowercase();
    let mut service: Option<String> = None;
    let (mut cached_tag, mut bare_tag) = (false, false);
    let marks = ['+', '\u{26A1}', '\u{FE0F}'];
    for piece in name_lower
        .split(|c: char| " \t\n\r[](){}|/,:".contains(c))
        .filter(|p| !p.is_empty())
    {
        let mut chars: Vec<char> = piece.chars().collect();
        let mut marked = false;
        while let Some(&c) = chars.last().filter(|c| marks.contains(c)) {
            marked |= c != '\u{FE0F}';
            chars.pop();
        }
        while let Some(&c) = chars.first().filter(|c| marks.contains(c)) {
            marked |= c != '\u{FE0F}';
            chars.remove(0);
        }
        let base: String = chars.into_iter().collect();
        if !SHORT_CODES.contains(&base.as_str()) {
            continue;
        }
        if service.is_none() {
            service = Some(base);
        }
        if marked {
            cached_tag = true;
        } else {
            bare_tag = true;
        }
    }
    if service.is_none() {
        'outer: for (i, token) in tokens.iter().enumerate() {
            let joined = tokens.get(i + 1).map(|next| format!("{token}{next}"));
            for (long, code) in LONG_NAMES {
                if token == long || joined.as_deref() == Some(long) {
                    service = Some(code.to_string());
                    break 'outer;
                }
            }
        }
    }
    let uncached_mark =
        text.contains('\u{23F3}') || text.contains('\u{2B07}') || has("uncached") || pair("not", "cached");
    let cached_mark = text.contains('\u{26A1}') || cached_tag || has("cached") || has("instant");
    let debrid = service.unwrap_or_else(|| {
        if uncached_mark || cached_mark {
            "unknown"
        } else {
            "none"
        }
        .to_string()
    });
    let cached = if debrid == "none" {
        None
    } else if uncached_mark {
        Some(false)
    } else if cached_mark {
        Some(true)
    } else if tokens_of(&name_lower).iter().any(|t| t == "download") || bare_tag {
        Some(false)
    } else {
        None
    };

    let size_bytes = video_size.filter(|v| *v > 0).or_else(|| size(&lower));
    let resolution = tokens
        .iter()
        .find_map(|t| RESOLUTIONS.iter().find(|(k, _)| k == t).map(|(_, v)| v.to_string()));
    let hdr = if has("dv") || has("dovi") || has("dolbyvision") || pair("dolby", "vision") {
        "dv"
    } else if has("hdr10plus") {
        "hdr10plus"
    } else if has("hdr") || has("hdr10") {
        "hdr10"
    } else {
        "none"
    };
    let codec = if has("av1") {
        "av1"
    } else if has("x265") || has("h265") || has("hevc") || pair("h", "265") {
        "h265"
    } else if has("x264") || has("h264") || has("avc") || pair("h", "264") {
        "h264"
    } else {
        "other"
    };
    let ten_bit =
        has("10bit") || has("10bits") || has("hi10p") || has("hi10") || pair("10", "bit") || pair("10", "bits");
    let mut audio = vec![];
    if tokens.iter().any(|t| t.starts_with("aac")) {
        audio.push("aac");
    }
    if has("ac3")
        || tokens
            .iter()
            .any(|t| t.starts_with("dd") && t[2..].bytes().all(|b| b.is_ascii_digit()))
    {
        audio.push("ac3");
    }
    if has("eac3") || tokens.iter().any(|t| t.starts_with("ddp")) {
        audio.push("eac3");
    }
    if tokens.iter().any(|t| t.starts_with("dts")) {
        audio.push("dts");
    }
    if has("truehd") || pair("true", "hd") {
        audio.push("truehd");
    }
    if has("atmos") {
        audio.push("atmos");
    }
    let languages = LANGUAGES
        .iter()
        .filter(|(_, words, flags)| words.iter().any(|w| has(w)) || flags.iter().any(|f| text.contains(f)))
        .map(|(code, _, _)| *code)
        .collect();
    StreamFacts {
        debrid,
        cached,
        size_bytes,
        resolution,
        hdr,
        codec,
        ten_bit,
        audio,
        languages,
    }
}

fn tokens_of(text: &str) -> Vec<String> {
    tokens(text)
}

/// The first "1.2 GB" / "734,5 MiB" in the lowercased text, in bytes (powers of 1024).
pub fn size(lower: &str) -> Option<i64> {
    let chars: Vec<char> = lower.chars().collect();
    let digit = |i: usize| chars.get(i).is_some_and(char::is_ascii_digit);
    let mut i = 0;
    while i < chars.len() {
        let prev = if i > 0 { chars[i - 1] } else { ' ' };
        if !digit(i) || prev.is_ascii_digit() || prev == '.' || prev == ',' {
            i += 1;
            continue;
        }
        let mut end = i;
        while digit(end) {
            end += 1;
        }
        let mut number: String = chars[i..end].iter().collect();
        if end < chars.len() && (chars[end] == '.' || chars[end] == ',') && digit(end + 1) {
            let mut frac = end + 1;
            while digit(frac) {
                frac += 1;
            }
            number.push('.');
            number.extend(&chars[end + 1..frac]);
            end = frac;
        }
        let mut unit_start = end;
        while unit_start < chars.len() && chars[unit_start] == ' ' {
            unit_start += 1;
        }
        let mut unit_end = unit_start;
        while unit_end < chars.len() && chars[unit_end].is_ascii_lowercase() {
            unit_end += 1;
        }
        let unit: String = chars[unit_start..unit_end].iter().collect();
        if let (Some((_, mult)), Ok(value)) = (UNITS.iter().find(|(u, _)| *u == unit), number.parse::<f64>()) {
            #[allow(clippy::cast_possible_truncation)]
            return Some((value * mult) as i64);
        }
        i = end;
    }
    None
}
