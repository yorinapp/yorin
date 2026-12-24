//! Whitespace, trimming and line endings as the contract defines them (README, "Common rules").

/// The contract's whitespace set: not `char::is_whitespace`, so every app trims the same characters.
pub fn is_ws(c: char) -> bool {
    matches!(
        c,
        '\u{0009}' | '\u{000A}' | '\u{000B}' | '\u{000C}' | '\u{000D}' | ' ' | '\u{00A0}' | '\u{3000}' | '\u{FEFF}'
    )
}

/// Trims the contract's whitespace from both ends.
pub fn trim(s: &str) -> &str {
    s.trim_matches(is_ws)
}

/// `\r\n` and lone `\r` become `\n`.
pub fn normalize_newlines(s: &str) -> String {
    s.replace("\r\n", "\n").replace('\r', "\n")
}

/// Length in Unicode code points.
pub fn len(s: &str) -> usize {
    s.chars().count()
}
