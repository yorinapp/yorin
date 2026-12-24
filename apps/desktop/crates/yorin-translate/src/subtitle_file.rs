//! Whole subtitle files: raw cue texts out, translated cue texts back in, everything else verbatim.
//! README, "Subtitle files".

use crate::segment::Format;
use crate::text::{normalize_newlines, trim};

#[derive(Debug, Clone)]
enum Block {
    Cue { head: Vec<String>, text: String },
    Other(Vec<String>),
}

/// A parsed SRT, WebVTT or ASS/SSA file.
#[derive(Debug, Clone)]
pub struct SubtitleFile {
    ass: bool,
    blocks: Vec<Block>,
}

impl SubtitleFile {
    /// `format` is `Srt`, `Vtt` or `Ass`; anything else is read as SRT.
    pub fn parse(text: &str, format: Format) -> Self {
        let text = text.strip_prefix('\u{FEFF}').unwrap_or(text);
        let text = normalize_newlines(text);
        if format == Format::Ass {
            return Self {
                ass: true,
                blocks: parse_ass(&text),
            };
        }
        let mut groups: Vec<Vec<String>> = Vec::new();
        let mut cur: Vec<String> = Vec::new();
        for line in text.split('\n') {
            if trim(line).is_empty() {
                if !cur.is_empty() {
                    groups.push(std::mem::take(&mut cur));
                }
            } else {
                cur.push(line.to_string());
            }
        }
        if !cur.is_empty() {
            groups.push(cur);
        }
        let blocks = groups
            .into_iter()
            .map(|lines| match lines.iter().position(|l| l.contains("-->")) {
                Some(i) => Block::Cue {
                    head: lines[..=i].to_vec(),
                    text: lines[i + 1..].join("\n"),
                },
                None => Block::Other(lines),
            })
            .collect();
        Self { ass: false, blocks }
    }

    /// The raw text of every cue, in file order.
    pub fn cues(&self) -> Vec<String> {
        self.blocks
            .iter()
            .filter_map(|b| match b {
                Block::Cue { text, .. } => Some(text.clone()),
                Block::Other(_) => None,
            })
            .collect()
    }

    /// What comes before each cue's text, in cue order: the index and timing lines of SRT and WebVTT (joined with
    /// `\n`) or an ASS dialogue's fields up to its text. Not part of the shared contract: apps read the cue start
    /// out of it (to translate from the playing position first).
    pub fn cue_heads(&self) -> Vec<String> {
        self.blocks
            .iter()
            .filter_map(|b| match b {
                Block::Cue { head, .. } => Some(head.join("\n")),
                Block::Other(_) => None,
            })
            .collect()
    }

    /// The file with each cue's text replaced by `texts` (one per cue, in order; missing ones keep theirs).
    pub fn write(&self, texts: &[String]) -> String {
        let mut it = texts.iter();
        let parts: Vec<String> = self
            .blocks
            .iter()
            .map(|b| match b {
                Block::Cue { head, text } => {
                    let t = it.next().unwrap_or(text);
                    if self.ass {
                        format!("{}{}", head[0], t)
                    } else {
                        let mut lines = head.clone();
                        if !t.is_empty() {
                            lines.extend(t.split('\n').map(str::to_string));
                        }
                        lines.join("\n")
                    }
                }
                Block::Other(lines) => lines.join("\n"),
            })
            .collect();
        if self.ass {
            parts.join("\n")
        } else {
            parts.join("\n\n") + "\n"
        }
    }
}

fn parse_ass(text: &str) -> Vec<Block> {
    let mut section = String::new();
    let mut fields = 10usize;
    let mut out = Vec::new();
    for line in text.split('\n') {
        let st = trim(line);
        if st.starts_with('[') {
            section = st.to_lowercase();
            out.push(Block::Other(vec![line.to_string()]));
            continue;
        }
        if section == "[events]" && st.to_lowercase().starts_with("format:") {
            fields = st.chars().skip(7).filter(|c| *c == ',').count() + 1;
            out.push(Block::Other(vec![line.to_string()]));
            continue;
        }
        if section == "[events]" && line.starts_with("Dialogue:") {
            let mut commas = 0;
            let mut cut = None;
            for (i, ch) in line.char_indices() {
                if ch == ',' {
                    commas += 1;
                    if commas == fields - 1 {
                        cut = Some(i + 1);
                        break;
                    }
                }
            }
            if let Some(c) = cut {
                out.push(Block::Cue {
                    head: vec![line[..c].to_string()],
                    text: line[c..].to_string(),
                });
                continue;
            }
        }
        out.push(Block::Other(vec![line.to_string()]));
    }
    out
}

/// The start of a cue in seconds from its head (`cue_heads`): `00:01:02,500 --> ...` (SRT, WebVTT with or without
/// hours) or an ASS dialogue head (`Dialogue: 0,0:01:02.50,...`). `None` when there is no readable time.
pub fn cue_start_seconds(head: &str) -> Option<f64> {
    fn clock(s: &str) -> Option<f64> {
        let s = s.trim().replace(',', ".");
        let parts: Vec<&str> = s.split(':').collect();
        let (h, m, sec) = match parts.as_slice() {
            [h, m, sec] => (h.parse::<f64>().ok()?, m.parse::<f64>().ok()?, sec.parse::<f64>().ok()?),
            [m, sec] => (0.0, m.parse::<f64>().ok()?, sec.parse::<f64>().ok()?),
            _ => return None,
        };
        Some(h * 3600.0 + m * 60.0 + sec)
    }
    if let Some(i) = head.find("-->") {
        let before = head[..i].lines().last()?;
        return clock(before);
    }
    if head.starts_with("Dialogue:") {
        return clock(head.split(',').nth(1)?);
    }
    None
}

#[cfg(test)]
mod start_tests {
    use super::*;

    #[test]
    fn cue_starts() {
        assert_eq!(cue_start_seconds("1\n00:01:02,500 --> 00:01:04,000"), Some(62.5));
        assert_eq!(
            cue_start_seconds("cue-1\n01:02.250 --> 01:04.000 align:start"),
            Some(62.25)
        );
        assert_eq!(
            cue_start_seconds("Dialogue: 0,0:01:02.50,0:01:04.00,Default,,0,0,0,,"),
            Some(62.5)
        );
        assert_eq!(cue_start_seconds("garbage"), None);
        let f = SubtitleFile::parse("1\n00:00:01,000 --> 00:00:02,000\nHi\n", Format::Srt);
        assert_eq!(f.cue_heads(), vec!["1\n00:00:01,000 --> 00:00:02,000".to_string()]);
    }
}
