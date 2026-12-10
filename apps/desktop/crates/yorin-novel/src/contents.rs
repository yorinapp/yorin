//! A book's table of contents for the title page (and the reader's contents panel): the EPUB's own TOC mapped to the
//! spine chapter rows, with a read state and a word count per entry.

use serde::Serialize;

use crate::epub::TocEntry;

/// Levels deeper than this fold into their parent.
pub const MAX_LEVEL: u32 = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum ReadState {
    Read,
    Current,
    Unread,
}

/// What the TOC needs from a spine chapter row.
#[derive(Debug, Clone, PartialEq)]
pub struct ChapterRef {
    pub id: i64,
    /// The EPUB zip path of the spine item (the row's url).
    pub url: String,
    pub read: bool,
    pub progress: f64,
    /// 1-based place in the spine, for the "Section n" fallback.
    pub number: u32,
    /// Words in the item (0 when unknown).
    pub words: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Node {
    pub title: String,
    /// The spine chapter the entry opens; none for a heading without a page or a page outside the spine.
    pub chapter_id: Option<i64>,
    pub href: String,
    pub level: u32,
    pub words: u32,
    pub read_state: ReadState,
    /// 0..1 inside the chapter.
    pub progress: f64,
    pub children: Vec<Node>,
}

fn state_of(c: &ChapterRef) -> ReadState {
    if c.read {
        ReadState::Read
    } else if c.progress > 0.0 {
        ReadState::Current
    } else {
        ReadState::Unread
    }
}

fn without_fragment(href: &str) -> &str {
    href.split('#').next().unwrap_or(href)
}

/// The tree for a TOC. A file that several entries point at counts its words once (the first entry).
pub fn from_toc(toc: &[TocEntry], chapters: &[ChapterRef]) -> Vec<Node> {
    let mut counted = vec![];
    toc.iter().map(|e| node(e, chapters, &mut counted, 1)).collect()
}

fn node<'a>(entry: &'a TocEntry, chapters: &[ChapterRef], counted: &mut Vec<&'a str>, level: u32) -> Node {
    let file = without_fragment(&entry.href);
    let chapter = if file.is_empty() {
        None
    } else {
        chapters.iter().find(|c| c.url == file)
    };
    let first = chapter.is_some() && !counted.contains(&file);
    if first {
        counted.push(file);
    }
    let children: Vec<Node> = if level >= MAX_LEVEL {
        vec![]
    } else {
        entry
            .children
            .iter()
            .map(|c| node(c, chapters, counted, level + 1))
            .collect()
    };
    let (read_state, progress, own_words) = match chapter {
        Some(c) => (state_of(c), c.progress.clamp(0.0, 1.0), if first { c.words } else { 0 }),
        None => {
            let state = if !children.is_empty() && children.iter().all(|n| n.read_state == ReadState::Read) {
                ReadState::Read
            } else if children.iter().any(|n| n.read_state == ReadState::Current) {
                ReadState::Current
            } else {
                ReadState::Unread
            };
            (state, 0.0, 0)
        }
    };
    // A heading with no page of its own is as long as what it holds.
    let words = if chapter.is_none() {
        children.iter().map(|n| n.words).sum()
    } else {
        own_words
    };
    Node {
        title: entry.title.clone(),
        chapter_id: chapter.map(|c| c.id),
        href: entry.href.clone(),
        level,
        words,
        read_state,
        progress,
        children,
    }
}

/// A book without a TOC: the spine, "Section n".
pub fn from_spine(chapters: &[ChapterRef]) -> Vec<Node> {
    chapters
        .iter()
        .map(|c| Node {
            title: format!("Section {}", c.number),
            chapter_id: Some(c.id),
            href: c.url.clone(),
            level: 1,
            words: c.words,
            read_state: state_of(c),
            progress: c.progress.clamp(0.0, 1.0),
            children: vec![],
        })
        .collect()
}

/// The TOC when it has entries, else the spine.
pub fn build(toc: &[TocEntry], chapters: &[ChapterRef]) -> Vec<Node> {
    if toc.is_empty() {
        from_spine(chapters)
    } else {
        from_toc(toc, chapters)
    }
}

/// Words in an XHTML document: tags (and `script`/`style` bodies) dropped, runs of letters and digits counted.
pub fn count_words(html: &str) -> u32 {
    let mut words = 0u32;
    let mut in_word = false;
    let mut in_tag = false;
    let mut skip_until: Option<&str> = None;
    let lower = html.to_ascii_lowercase();
    let mut i = 0;
    let bytes = html.as_bytes();
    while i < bytes.len() {
        if let Some(end) = skip_until {
            match lower[i..].find(end) {
                Some(p) => i += p + end.len(),
                None => break,
            }
            skip_until = None;
            in_tag = false;
            continue;
        }
        let ch = html[i..].chars().next().unwrap_or(' ');
        if in_tag {
            if ch == '>' {
                in_tag = false;
            }
        } else if ch == '<' {
            in_tag = true;
            in_word = false;
            if lower[i..].starts_with("<script") {
                skip_until = Some("</script>");
            } else if lower[i..].starts_with("<style") {
                skip_until = Some("</style>");
            }
        } else if ch.is_alphanumeric() {
            if !in_word {
                words += 1;
                in_word = true;
            }
        } else if !(ch == '\'' || ch == '\u{2019}') {
            in_word = false;
        }
        i += ch.len_utf8();
    }
    words
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(title: &str, href: &str, level: u32, children: Vec<TocEntry>) -> TocEntry {
        TocEntry {
            title: title.into(),
            href: href.into(),
            level,
            children,
        }
    }

    fn chap(id: i64, url: &str, read: bool, progress: f64, words: u32) -> ChapterRef {
        ChapterRef {
            id,
            url: url.into(),
            read,
            progress,
            number: id as u32,
            words,
        }
    }

    #[test]
    fn toc_entries_map_to_spine_chapters_with_states() {
        let toc = vec![
            entry(
                "Part one",
                "",
                1,
                vec![
                    entry("Dusk", "t/a.xhtml", 2, vec![]),
                    entry("The Stair", "t/b.xhtml#s", 2, vec![]),
                ],
            ),
            entry("A Letter", "t/c.xhtml", 1, vec![]),
            entry("Elsewhere", "t/zzz.xhtml", 1, vec![]),
        ];
        let chapters = vec![
            chap(1, "t/a.xhtml", true, 1.0, 100),
            chap(2, "t/b.xhtml", false, 0.0, 200),
            chap(3, "t/c.xhtml", false, 0.4, 300),
        ];
        let tree = from_toc(&toc, &chapters);
        assert_eq!(tree.len(), 3);
        let part = &tree[0];
        assert_eq!(part.chapter_id, None);
        assert_eq!(part.words, 300);
        assert_eq!(part.read_state, ReadState::Unread);
        assert_eq!(part.children[0].read_state, ReadState::Read);
        assert_eq!(part.children[1].chapter_id, Some(2));
        assert_eq!(tree[1].read_state, ReadState::Current);
        assert_eq!(tree[1].progress, 0.4);
        // A page outside the spine has no chapter.
        assert_eq!(tree[2].chapter_id, None);
    }

    #[test]
    fn a_file_listed_twice_counts_once_and_a_finished_part_is_read() {
        let toc = vec![entry(
            "Part",
            "",
            1,
            vec![
                entry("One", "a.xhtml", 2, vec![]),
                entry("One, later", "a.xhtml#x", 2, vec![]),
            ],
        )];
        let tree = from_toc(&toc, &[chap(1, "a.xhtml", true, 1.0, 50)]);
        assert_eq!(tree[0].words, 50);
        assert_eq!(tree[0].children[1].words, 0);
        assert_eq!(tree[0].read_state, ReadState::Read);
    }

    #[test]
    fn deep_levels_fold_into_their_parent() {
        let deep = entry(
            "L1",
            "a.xhtml",
            1,
            vec![entry(
                "L2",
                "b.xhtml",
                2,
                vec![entry("L3", "c.xhtml", 3, vec![entry("L4", "d.xhtml", 4, vec![])])],
            )],
        );
        let tree = from_toc(&[deep], &[]);
        assert_eq!(tree[0].children[0].children[0].level, 3);
        assert!(tree[0].children[0].children[0].children.is_empty());
    }

    #[test]
    fn no_toc_falls_back_to_the_spine() {
        let tree = build(
            &[],
            &[chap(7, "a.xhtml", false, 0.0, 10), chap(8, "b.xhtml", true, 1.0, 10)],
        );
        assert_eq!(tree[0].title, "Section 7");
        assert_eq!(tree[1].read_state, ReadState::Read);
        assert!(build(&[], &[]).is_empty());
    }

    #[test]
    fn words_skip_markup_and_scripts() {
        let html = "<html><head><style>p{a:b}</style><title>T</title></head><body><p>Don\u{2019}t stop, 42 times.</p><script>var x = 1 2 3;</script><p>end</p></body></html>";
        // T, Don't, stop, 42, times, end
        assert_eq!(count_words(html), 6);
        assert_eq!(count_words(""), 0);
    }
}
