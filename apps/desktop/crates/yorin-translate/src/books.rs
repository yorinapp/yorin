//! Novel blocks to segments and the "translate ahead" window. README, "Books".

use std::collections::HashSet;

use crate::segment::{protect, Format, Segment};
use crate::text::trim;

/// The fields of a shared-reader block (`shared/novel-reader`, `sanitize.ts`) the translator needs.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BookBlock {
    pub index: i64,
    pub tag: String,
    pub text: String,
    pub html: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BookSegment {
    pub index: i64,
    /// `None` for images, rules and empty blocks: they stay as they are.
    pub segment: Option<Segment>,
}

fn translatable(b: &BookBlock) -> bool {
    b.tag != "img" && b.tag != "hr" && !trim(&b.text).is_empty()
}

pub fn book_segments(blocks: &[BookBlock]) -> Vec<BookSegment> {
    blocks
        .iter()
        .map(|b| {
            let segment = translatable(b)
                .then(|| protect(&b.html, Format::Html))
                .filter(|s| !s.text.is_empty());
            BookSegment {
                index: b.index,
                segment,
            }
        })
        .collect()
}

/// The blocks to translate now: the current one and `k` ahead, minus those already done.
pub fn ahead_window(blocks: &[BookBlock], position: i64, done: &HashSet<i64>, k: usize) -> Vec<i64> {
    blocks
        .iter()
        .filter(|b| translatable(b) && b.index >= position)
        .take(1 + k)
        .map(|b| b.index)
        .filter(|i| !done.contains(i))
        .collect()
}
