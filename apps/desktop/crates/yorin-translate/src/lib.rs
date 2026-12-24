//! Yorin's translation engine, pure part (`docs/translation-engine.md`, contract in
//! `contracts/fixtures/translation/README.md`). iOS (`TranslationCore`) and Android (`yorin.core.translation`)
//! implement the same functions against the same fixtures. No network and no engines here.

pub mod batch;
pub mod blocks;
pub mod books;
pub mod google;
pub mod languages;
pub mod llm;
pub mod manga;
pub mod providers;
pub mod segment;
pub mod settings;
pub mod small;
pub mod subtitle_file;
pub mod text;

pub use batch::{assemble, batch, Batch, BatchOptions, SegmentText};
pub use books::{ahead_window, book_segments, BookBlock, BookSegment};
pub use google::{google_parse, google_request, split_separated, GoogleError, GoogleRequest, GoogleResult};
pub use languages::{app_target, base_code, language, script_output, serbian_latin, Language, LANGUAGES};
pub use llm::{parse_llm_reply, system_prompt, user_message, ContentKind, ReplyError};
pub use manga::{balloons, fit_text, Balloon, FitInput, FitResult, OcrLine, Page, ReadingMode};
pub use providers::{deepl_request, extract_reply, llm_request, provider, Extracted, Family, Provider, PROVIDERS};
pub use segment::{protect, restore, Format, Segment};
pub use settings::{normalize_setting, SettingValue, SETTINGS};
pub use subtitle_file::{cue_start_seconds, SubtitleFile};

use sha2::{Digest, Sha256};

/// The cache key of one translated segment: hex SHA-256 of the trimmed text, languages, engine and model.
pub fn cache_key(text: &str, source: &str, target: &str, engine: &str, model: &str) -> String {
    let normalized = text::normalize_newlines(text);
    let joined = [text::trim(&normalized), source, target, engine, model].join("\u{1F}");
    Sha256::digest(joined.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
