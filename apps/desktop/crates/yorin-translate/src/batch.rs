//! Segments to request batches with context lines. README, "Batches".

use std::collections::HashMap;

use crate::text::{len, trim};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BatchOptions {
    pub max_chars: usize,
    pub max_segments: usize,
    pub context_lines: usize,
    pub separator_cost: usize,
}

impl BatchOptions {
    /// Google free: about 4,500 characters a request, joined with `\n|||\n`.
    pub const ONLINE: Self = Self {
        max_chars: 4500,
        max_segments: 100,
        context_lines: 0,
        separator_cost: 5,
    };
    /// LLM providers: 40 segments or 6,000 characters, with the 3 lines before as context.
    pub const LLM: Self = Self {
        max_chars: 6000,
        max_segments: 40,
        context_lines: 3,
        separator_cost: 0,
    };
    pub const DEEPL: Self = Self {
        max_chars: 4500,
        max_segments: 50,
        context_lines: 0,
        separator_cost: 0,
    };

    pub fn preset(name: &str) -> Option<Self> {
        match name {
            "online" => Some(Self::ONLINE),
            "llm" => Some(Self::LLM),
            "deepl" => Some(Self::DEEPL),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SegmentText {
    pub id: i64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Batch {
    pub ids: Vec<i64>,
    pub chars: usize,
    pub context_ids: Vec<i64>,
}

pub fn batch(segments: &[SegmentText], o: BatchOptions) -> Vec<Batch> {
    let items: Vec<&SegmentText> = segments.iter().filter(|s| !trim(&s.text).is_empty()).collect();
    let mut groups: Vec<(Vec<i64>, usize)> = Vec::new();
    let mut cur: Vec<i64> = Vec::new();
    let mut chars = 0;
    for s in &items {
        let n = len(&s.text);
        let mut add = n + if cur.is_empty() { 0 } else { o.separator_cost };
        if !cur.is_empty() && (chars + add > o.max_chars || cur.len() + 1 > o.max_segments) {
            groups.push((std::mem::take(&mut cur), chars));
            chars = 0;
            add = n;
        }
        cur.push(s.id);
        chars += add;
    }
    if !cur.is_empty() {
        groups.push((cur, chars));
    }
    let mut out = Vec::new();
    let mut pos: usize = 0;
    for (ids, chars) in groups {
        let from = pos.saturating_sub(o.context_lines);
        let context_ids = if o.context_lines > 0 {
            items[from..pos].iter().map(|s| s.id).collect()
        } else {
            vec![]
        };
        pos += ids.len();
        out.push(Batch {
            ids,
            chars,
            context_ids,
        });
    }
    out
}

/// One text per segment: its translation, or its own text.
pub fn assemble(segments: &[SegmentText], translated: &HashMap<i64, String>) -> Vec<String> {
    segments
        .iter()
        .map(|s| translated.get(&s.id).cloned().unwrap_or_else(|| s.text.clone()))
        .collect()
}
