//! The language table (`languages.json`) and the app-language default. README, "Languages".

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Language {
    pub code: &'static str,
    pub name: &'static str,
    pub google: &'static str,
    pub deepl_source: Option<&'static str>,
    pub deepl_target: Option<&'static str>,
    pub rtl: bool,
    /// The name in the LLM prompt when it differs from `name` (`Serbian (Latin script)`).
    pub prompt_name: Option<&'static str>,
    /// The script Yorin writes the output in (`Latn` for `sr-Latn`, via [`serbian_latin`]).
    pub script: Option<&'static str>,
}

/// "Detect".
pub const AUTO: &str = "auto";
/// The prompt's name for "Detect".
pub const AUTO_SOURCE_NAME: &str = "the source language";

macro_rules! lang {
    ($c:expr, $n:expr, $g:expr, $s:expr, $t:expr, $r:expr) => {
        Language {
            code: $c,
            name: $n,
            google: $g,
            deepl_source: $s,
            deepl_target: $t,
            rtl: $r,
            prompt_name: None,
            script: None,
        }
    };
}

pub const LANGUAGES: &[Language] = &[
    lang!("ar", "Arabic", "ar", Some("AR"), Some("AR"), true),
    lang!("bg", "Bulgarian", "bg", Some("BG"), Some("BG"), false),
    lang!("bn", "Bengali", "bn", None, None, false),
    lang!("ca", "Catalan", "ca", None, None, false),
    lang!("cs", "Czech", "cs", Some("CS"), Some("CS"), false),
    lang!("da", "Danish", "da", Some("DA"), Some("DA"), false),
    lang!("de", "German", "de", Some("DE"), Some("DE"), false),
    lang!("el", "Greek", "el", Some("EL"), Some("EL"), false),
    lang!("en", "English", "en", Some("EN"), Some("EN-US"), false),
    lang!("es", "Spanish", "es", Some("ES"), Some("ES"), false),
    lang!("et", "Estonian", "et", Some("ET"), Some("ET"), false),
    lang!("fa", "Persian", "fa", None, None, true),
    lang!("fi", "Finnish", "fi", Some("FI"), Some("FI"), false),
    lang!("fil", "Filipino", "tl", None, None, false),
    lang!("fr", "French", "fr", Some("FR"), Some("FR"), false),
    lang!("he", "Hebrew", "iw", None, None, true),
    lang!("hi", "Hindi", "hi", None, None, false),
    lang!("hr", "Croatian", "hr", None, None, false),
    lang!("hu", "Hungarian", "hu", Some("HU"), Some("HU"), false),
    lang!("id", "Indonesian", "id", Some("ID"), Some("ID"), false),
    lang!("it", "Italian", "it", Some("IT"), Some("IT"), false),
    lang!("ja", "Japanese", "ja", Some("JA"), Some("JA"), false),
    lang!("ko", "Korean", "ko", Some("KO"), Some("KO"), false),
    lang!("lt", "Lithuanian", "lt", Some("LT"), Some("LT"), false),
    lang!("lv", "Latvian", "lv", Some("LV"), Some("LV"), false),
    lang!("ms", "Malay", "ms", None, None, false),
    lang!("nb", "Norwegian Bokmål", "no", Some("NB"), Some("NB"), false),
    lang!("nl", "Dutch", "nl", Some("NL"), Some("NL"), false),
    lang!("pl", "Polish", "pl", Some("PL"), Some("PL"), false),
    lang!("pt", "Portuguese", "pt", Some("PT"), Some("PT-BR"), false),
    lang!(
        "pt-PT",
        "Portuguese (Portugal)",
        "pt-PT",
        Some("PT"),
        Some("PT-PT"),
        false
    ),
    lang!("ro", "Romanian", "ro", Some("RO"), Some("RO"), false),
    lang!("ru", "Russian", "ru", Some("RU"), Some("RU"), false),
    lang!("sk", "Slovak", "sk", Some("SK"), Some("SK"), false),
    lang!("sl", "Slovenian", "sl", Some("SL"), Some("SL"), false),
    lang!("sr", "Serbian", "sr", None, None, false),
    Language {
        code: "sr-Latn",
        name: "Serbian (Latin)",
        google: "sr",
        deepl_source: None,
        deepl_target: None,
        rtl: false,
        prompt_name: Some("Serbian (Latin script)"),
        script: Some("Latn"),
    },
    lang!("sv", "Swedish", "sv", Some("SV"), Some("SV"), false),
    lang!("th", "Thai", "th", None, None, false),
    lang!("tr", "Turkish", "tr", Some("TR"), Some("TR"), false),
    lang!("uk", "Ukrainian", "uk", Some("UK"), Some("UK"), false),
    lang!("ur", "Urdu", "ur", None, None, true),
    lang!("vi", "Vietnamese", "vi", None, None, false),
    lang!(
        "zh-Hans",
        "Chinese (Simplified)",
        "zh-CN",
        Some("ZH"),
        Some("ZH-HANS"),
        false
    ),
    lang!(
        "zh-Hant",
        "Chinese (Traditional)",
        "zh-TW",
        Some("ZH"),
        Some("ZH-HANT"),
        false
    ),
];

pub fn language(code: &str) -> Option<&'static Language> {
    LANGUAGES.iter().find(|l| l.code == code)
}

/// The name the prompt uses: the English name, or "the source language" for `auto`.
pub fn prompt_name(code: &str) -> &str {
    if code == AUTO {
        return AUTO_SOURCE_NAME;
    }
    language(code).map_or(code, |l| l.prompt_name.unwrap_or(l.name))
}

/// The code without its script (`sr-Latn` → `sr`), for engines that only know the language (on-device ones).
pub fn base_code(code: &str) -> &str {
    match language(code) {
        Some(l) if l.script.is_some() => code.split('-').next().unwrap_or(code),
        _ => code,
    }
}

/// Every engine's output for `target`: [`serbian_latin`] when the target is written in Latin (`sr-Latn`).
pub fn script_output(text: &str, target: &str) -> String {
    if language(target).and_then(|l| l.script) == Some("Latn") {
        serbian_latin(text)
    } else {
        text.to_string()
    }
}

const SERBIAN_UPPER: &str = "АБВГДЂЕЖЗИЈКЛЉМНЊОПРСТЋУФХЦЧЏШ";
const SERBIAN_LATIN: [&str; 30] = [
    "A", "B", "V", "G", "D", "Đ", "E", "Ž", "Z", "I", "J", "K", "L", "Lj", "M", "N", "Nj", "O", "P", "R", "S", "T",
    "Ć", "U", "F", "H", "C", "Č", "Dž", "Š",
];

fn serbian_letter(c: char) -> Option<String> {
    if let Some(i) = SERBIAN_UPPER.chars().position(|u| u == c) {
        return Some(SERBIAN_LATIN[i].to_string());
    }
    let i = SERBIAN_UPPER
        .chars()
        .position(|u| u.to_lowercase().eq(std::iter::once(c)))?;
    Some(SERBIAN_LATIN[i].to_lowercase())
}

fn is_upper(c: Option<char>) -> bool {
    c.is_some_and(|c| !c.to_lowercase().eq(std::iter::once(c)))
}

fn is_cased(c: Option<char>) -> bool {
    c.is_some_and(|c| !c.to_lowercase().eq(std::iter::once(c)) || !c.to_uppercase().eq(std::iter::once(c)))
}

/// Serbian Cyrillic to Gaj's Latin (README, "Serbian (Latin)"); everything else is left as it is.
pub fn serbian_latin(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::with_capacity(text.len());
    for (i, &c) in chars.iter().enumerate() {
        let Some(mut r) = serbian_letter(c) else {
            out.push(c);
            continue;
        };
        if matches!(c, 'Љ' | 'Њ' | 'Џ') {
            let next = chars.get(i + 1).copied();
            let prev = if i > 0 { chars.get(i - 1).copied() } else { None };
            if is_upper(next) || (!is_cased(next) && is_upper(prev)) {
                r = r.to_uppercase();
            }
        }
        out.push_str(&r);
    }
    out
}

/// Google's code; `auto` stays `auto`.
pub fn google_code(code: &str) -> &str {
    if code == AUTO {
        return AUTO;
    }
    language(code).map_or(code, |l| l.google)
}

/// The default target language for an app locale such as `pt-BR` or `zh_Hant_TW`.
pub fn app_target(locale: &str) -> &'static str {
    let loc = crate::text::trim(locale).replace('_', "-");
    if loc.is_empty() {
        return "en";
    }
    let low = loc.to_lowercase();
    if let Some(l) = LANGUAGES.iter().find(|l| l.code.to_lowercase() == low) {
        return l.code;
    }
    let parts: Vec<&str> = low.split('-').collect();
    if parts[0] == "zh" {
        let hant = parts.iter().any(|p| matches!(*p, "hant" | "tw" | "hk" | "mo"));
        return if hant { "zh-Hant" } else { "zh-Hans" };
    }
    if parts[0] == "sr" {
        return if parts.contains(&"latn") { "sr-Latn" } else { "sr" };
    }
    let base = match parts[0] {
        "iw" => "he",
        "tl" => "fil",
        "no" | "nn" => "nb",
        "in" => "id",
        other => other,
    };
    LANGUAGES
        .iter()
        .find(|l| l.code.to_lowercase() == base)
        .map_or("en", |l| l.code)
}
