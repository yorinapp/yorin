//! Small local models (about 2B parameters and under): one plain request per line, and the rule for "this line
//! failed". Measured in `docs/translation-small-models.md`; the JSON batch prompt of [`crate::llm`] is for hosted models.

use crate::languages::{prompt_name, script_output};

/// The system prompt for one line: nothing but the translation comes back.
pub fn line_system(source: &str, target: &str) -> String {
    format!(
        "You translate comic dialogue from {} to {}. Reply with the translation only.",
        prompt_name(source),
        prompt_name(target)
    )
}

/// The second try for a line that failed: the same prompt, a line on the alphabet when the target is written in
/// Latin letters, and (see [`examples`]) a few solved lines before the real one.
pub fn retry_system(source: &str, target: &str) -> String {
    let mut s = line_system(source, target);
    if target_script(target) == Script::Latin {
        s.push_str(" Write in the Latin alphabet only, never in Cyrillic.");
    }
    s
}

/// Solved example lines (English original, translation) for the retry; none for languages without a set.
pub fn examples(target: &str) -> &'static [(&'static str, &'static str)] {
    match target {
        "sr-Latn" => &[
            ("Where are you going?", "Kuda ideš?"),
            ("I won't lose to you!", "Neću izgubiti od tebe!"),
            ("...Understood, Captain.", "...Razumem, kapetane."),
        ],
        "hr" | "bs" => &[
            ("Where are you going?", "Kamo ideš?"),
            ("I won't lose to you!", "Neću izgubiti od tebe!"),
            ("...Understood, Captain.", "...Razumijem, kapetane."),
        ],
        _ => &[],
    }
}

/// Upper limit for the answer's tokens: the original's length in characters plus 32 (roughly three times its tokens).
pub fn max_tokens(input: &str) -> usize {
    input.chars().count() + 32
}

/// Sampling for these requests: no randomness, and a 1.1 penalty on tokens among the last 64 generated
/// (Gemma 3 1B loops on one word without it).
pub const REPEAT_PENALTY: f32 = 1.1;
pub const PENALTY_WINDOW: usize = 64;

/// Whether the line has anything to translate (a line of only "...", "?!" or digits is kept without asking).
pub fn needs_model(input: &str) -> bool {
    letters(input) > 0
}

/// The chat turns of attempt 1 (plain) or 2 (retry: alphabet line and examples) for `input`.
pub fn turns(attempt: u8, source: &str, target: &str, input: &str) -> Vec<(&'static str, String)> {
    let mut t = Vec::new();
    if attempt <= 1 {
        t.push(("system", line_system(source, target)));
    } else {
        t.push(("system", retry_system(source, target)));
        for (user, answer) in examples(target) {
            t.push(("user", (*user).to_string()));
            t.push(("assistant", (*answer).to_string()));
        }
    }
    t.push(("user", input.to_string()));
    t
}

/// Why a line was rejected.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reject {
    Empty,
    /// Same as the original (a name, a sound or "..." is allowed to stay).
    Identical,
    /// Mostly English words in a non-English answer.
    SourceLanguage,
    /// Letters of another script than the target's (Cyrillic for Latin and so on).
    WrongScript,
    TooLong,
    /// A placeholder like ⟦1⟧ is missing, duplicated or invented.
    Placeholders,
}

impl Reject {
    pub fn code(self) -> &'static str {
        match self {
            Self::Empty => "empty",
            Self::Identical => "identical",
            Self::SourceLanguage => "source-language",
            Self::WrongScript => "wrong-script",
            Self::TooLong => "too-long",
            Self::Placeholders => "placeholders",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Script {
    Latin,
    Cyrillic,
    Greek,
    Arabic,
    Hebrew,
    Devanagari,
    Thai,
    Cjk,
    Hangul,
}

fn script_of(c: char) -> Option<Script> {
    let u = c as u32;
    Some(match u {
        0x41..=0x5A | 0x61..=0x7A | 0xC0..=0x24F | 0x1E00..=0x1EFF => Script::Latin,
        0x370..=0x3FF => Script::Greek,
        0x400..=0x52F => Script::Cyrillic,
        0x590..=0x5FF => Script::Hebrew,
        0x600..=0x6FF | 0x750..=0x77F => Script::Arabic,
        0x900..=0x97F => Script::Devanagari,
        0xE00..=0xE7F => Script::Thai,
        0x3040..=0x30FF | 0x3400..=0x9FFF => Script::Cjk,
        0xAC00..=0xD7AF => Script::Hangul,
        _ => return None,
    })
}

fn target_script(target: &str) -> Script {
    match target.split('-').next().unwrap_or(target) {
        "ru" | "uk" | "bg" | "be" | "mk" | "kk" | "mn" => Script::Cyrillic,
        "sr" if !target.contains("Latn") => Script::Cyrillic,
        "el" => Script::Greek,
        "ar" | "fa" | "ur" => Script::Arabic,
        "he" => Script::Hebrew,
        "hi" | "mr" | "ne" => Script::Devanagari,
        "th" => Script::Thai,
        "zh" | "ja" => Script::Cjk,
        "ko" => Script::Hangul,
        _ => Script::Latin,
    }
}

/// Common English words that are not also common words of the Slavic, Romance or Germanic targets.
const ENGLISH: &[&str] = &[
    "the", "you", "and", "is", "are", "was", "were", "it", "this", "that", "what", "why", "how", "who", "where",
    "when", "i'm", "i'll", "i've", "i'd", "don't", "can't", "won't", "didn't", "isn't", "not", "with", "for", "have",
    "has", "will", "we", "they", "he", "she", "my", "your", "his", "her", "of", "at", "be", "been", "but", "if",
    "just", "from", "out", "up", "there", "here", "now", "get", "go", "let", "let's", "stop", "wait", "run", "help",
    "please", "sorry", "thank", "thanks", "yes", "all", "one", "did", "does", "come", "want", "know", "see", "look",
    "take", "can", "would", "could", "should", "about", "never", "really", "going", "gonna", "back", "an", "or", "me",
    "us", "them", "our", "their", "its", "than", "then", "too", "very", "more", "some", "any", "no",
];
/// Words that are English and also a word of some target language: they count for half.
const AMBIGUOUS: &[&str] = &[
    "me", "no", "on", "a", "i", "to", "do", "so", "in", "an", "or", "us", "all", "one", "can",
];

fn words(s: &str) -> Vec<String> {
    s.split(|c: char| !(c.is_alphanumeric() || c == '\'' || c == '\u{2019}'))
        .map(|w| w.trim_matches('\'').replace('\u{2019}', "'").to_lowercase())
        .filter(|w| !w.is_empty())
        .collect()
}

fn english_share(text: &str) -> f32 {
    let w = words(text);
    if w.is_empty() {
        return 0.0;
    }
    let n = w
        .iter()
        .filter(|x| ENGLISH.contains(&x.as_str()) && !AMBIGUOUS.contains(&x.as_str()))
        .count();
    n as f32 / w.len() as f32
}

fn letters(s: &str) -> usize {
    s.chars().filter(|c| c.is_alphabetic()).count()
}

fn normalized(s: &str) -> String {
    s.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect()
}

fn placeholders(s: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut rest = s;
    while let Some(a) = rest.find('\u{27E6}') {
        match rest[a..].find('\u{27E7}') {
            Some(b) => {
                out.push(rest[a..a + b + '\u{27E7}'.len_utf8()].to_string());
                rest = &rest[a + b + '\u{27E7}'.len_utf8()..];
            }
            None => break,
        }
    }
    out.sort();
    out
}

/// What a model adds around the translation: quotes, a "Translation:" label, a trailing note, code fences.
pub fn clean_line(reply: &str) -> String {
    let mut s = reply.trim().to_string();
    if s.starts_with("```") {
        s = s.trim_matches('`').trim().to_string();
    }
    for label in ["Translation:", "Prijevod:", "Prevod:", "Translated:"] {
        if let Some(r) = s.strip_prefix(label) {
            s = r.trim().to_string();
        }
    }
    // A note on a new line ("(Note: …)", "Explanation: …") is not part of the line.
    if let Some(i) = s.find("\n\n") {
        s.truncate(i);
    }
    let s = s.trim();
    let chars: Vec<char> = s.chars().collect();
    let wrapped = chars.len() > 2
        && matches!(
            (chars[0], chars[chars.len() - 1]),
            ('"', '"') | ('\u{201C}', '\u{201D}') | ('\u{201E}', '\u{201C}') | ('\u{201E}', '\u{201D}')
        )
        && !chars[1..chars.len() - 1].contains(&chars[0]);
    let s: String = if wrapped {
        chars[1..chars.len() - 1].iter().collect()
    } else {
        s.to_string()
    };
    s.trim().to_string()
}

/// Checks one translated line and returns it cleaned (and in the target's script for `sr-Latn`), or why it failed.
/// `input` is the original text of the line, `source` and `target` language codes.
pub fn validate(input: &str, output: &str, source: &str, target: &str) -> Result<String, Reject> {
    let raw = clean_line(output);
    let out = script_output(&raw, target);
    if out.trim().is_empty() {
        return Err(Reject::Empty);
    }
    if placeholders(input) != placeholders(&out) {
        return Err(Reject::Placeholders);
    }
    let want = target_script(target);
    let (mut right, mut wrong) = (0usize, 0usize);
    for c in raw.chars() {
        match script_of(c) {
            Some(s) if s == want => right += 1,
            Some(_) => wrong += 1,
            None => {}
        }
    }
    // Latin targets take no other letters at all; the others tolerate a name or two in Latin letters.
    let in_letters = letters(input);
    if wrong > 0 && (want == Script::Latin || wrong > right || right == 0) {
        return Err(Reject::WrongScript);
    }
    if out.chars().count() > input.chars().count() * 3 + 24 {
        return Err(Reject::TooLong);
    }
    let same = normalized(input) == normalized(&out);
    let input_words = words(input);
    if same {
        // A name, a sound or "..." may stay as it is; a sentence or a plain English word may not.
        let plain_word = source == "en" && input_words.len() == 1 && ENGLISH.contains(&input_words[0].as_str());
        if in_letters > 0 && !plain_word && (input_words.len() >= 2 || target_script(target) != Script::Latin) {
            return Err(Reject::Identical);
        }
        if plain_word && source == "en" && !target.starts_with("en") {
            return Err(Reject::Identical);
        }
        return Ok(out);
    }
    if letters(&out) >= 6 && english_share(&out) >= 0.5 && source == "en" && !target.starts_with("en") {
        return Err(Reject::SourceLanguage);
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(i: &str, o: &str, t: &str) -> String {
        validate(i, o, "en", t).unwrap()
    }
    fn bad(i: &str, o: &str, t: &str) -> Reject {
        validate(i, o, "en", t).unwrap_err()
    }

    #[test]
    fn a_translation_passes_and_is_cleaned() {
        assert_eq!(ok("Wait!", "Čekaj!", "sr-Latn"), "Čekaj!");
        assert_eq!(ok("Huh?", "\u{201C}Šta?\u{201D}", "sr-Latn"), "Šta?");
        assert_eq!(ok("Huh?", "Translation: \"Što?\"", "hr"), "Što?");
        assert_eq!(
            ok("Let's go home.", "Idemo kući.\n\n(Note: informal)", "hr"),
            "Idemo kući."
        );
    }

    #[test]
    fn names_sounds_and_dots_may_stay() {
        assert_eq!(ok("...", "...", "hr"), "...");
        assert_eq!(ok("Sakura!", "Sakura!", "hr"), "Sakura!");
        assert_eq!(ok("Haaaah!!", "Haaaah!!", "sr-Latn"), "Haaaah!!");
    }

    #[test]
    fn copies_and_english_answers_fail() {
        assert_eq!(
            bad("Where are you going now?", "Where are you going now?", "hr"),
            Reject::Identical
        );
        assert_eq!(bad("Stop!", "Stop!", "hr"), Reject::Identical);
        assert_eq!(
            bad("Let's go home.", "Let's go to the home now", "hr"),
            Reject::SourceLanguage
        );
        assert_eq!(bad("Wait!", "", "hr"), Reject::Empty);
        assert_eq!(bad("Wait!", "  \n", "hr"), Reject::Empty);
    }

    #[test]
    fn cyrillic_for_a_latin_target_fails_but_a_cyrillic_target_wants_it() {
        assert_eq!(bad("Wait!", "Чекај!", "sr-Latn"), Reject::WrongScript);
        assert_eq!(bad("Wait!", "Čekaј!", "hr"), Reject::WrongScript);
        assert_eq!(ok("Wait!", "Чекај!", "sr"), "Чекај!");
        assert_eq!(ok("Wait for me, Sakura!", "Подожди, Sakura!", "ru"), "Подожди, Sakura!");
        assert_eq!(bad("Wait!", "Wait!", "ru"), Reject::WrongScript);
        assert_eq!(bad("Wait!", "待って", "hr"), Reject::WrongScript);
    }

    #[test]
    fn too_long_and_lost_placeholders_fail() {
        let long = "da ".repeat(60);
        assert_eq!(bad("Yes.", &long, "hr"), Reject::TooLong);
        assert_eq!(bad("Hello \u{27E6}1\u{27E7}!", "Zdravo!", "hr"), Reject::Placeholders);
        assert_eq!(
            ok("Hello \u{27E6}1\u{27E7}!", "Zdravo \u{27E6}1\u{27E7}!", "hr"),
            "Zdravo \u{27E6}1\u{27E7}!"
        );
    }

    #[test]
    fn prompts() {
        assert_eq!(
            line_system("en", "sr-Latn"),
            "You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only."
        );
        assert!(retry_system("en", "hr").ends_with("Write in the Latin alphabet only, never in Cyrillic."));
        assert!(!retry_system("en", "ru").contains("Latin alphabet"));
        let t = turns(2, "en", "hr", "Wait!");
        assert_eq!(t.len(), 8);
        assert_eq!(t[7], ("user", "Wait!".to_string()));
        assert_eq!(turns(1, "en", "hr", "Wait!").len(), 2);
        assert_eq!(turns(2, "en", "ru", "Wait!").len(), 2);
        assert_eq!(max_tokens("Wait!"), 37);
        assert!(needs_model("Huh?") && !needs_model("...") && !needs_model("99"));
    }
}
