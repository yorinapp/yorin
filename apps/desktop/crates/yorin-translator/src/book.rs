//! A chapter's HTML as the translator sees it: the leaf block elements (paragraphs, headings, list items, quotes ...)
//! in order, their inner HTML as `BookBlock`s for `yorin_translate::book_segments`, and the chapter put back together
//! with each block translated, or translated with the original under it (side by side).

use yorin_html::{Document, NodeId};
use yorin_translate::BookBlock;

const BLOCKS: &str = "p, h1, h2, h3, h4, h5, h6, li, blockquote, dd, dt, figcaption, td, th, pre, div";

#[derive(Debug, Clone)]
struct Leaf {
    tag: String,
    text: String,
    inner: String,
    outer: String,
    open: String,
    close: String,
}

#[derive(Debug, Clone)]
pub struct Chapter {
    body: String,
    leaves: Vec<Leaf>,
}

/// What the reader shows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Show {
    Original,
    Translated,
    /// The translation with the original under it.
    Both,
}

impl Show {
    pub fn parse(s: &str) -> Self {
        match s {
            "original" => Self::Original,
            "both" => Self::Both,
            _ => Self::Translated,
        }
    }
}

impl Chapter {
    pub fn parse(html: &str) -> Self {
        let doc = Document::parse(html, "");
        let root = doc.root();
        let body_node = doc.select_first(root, "body").ok().flatten().unwrap_or(root);
        let body = doc.html(body_node);
        let nodes: Vec<NodeId> = doc.select(body_node, BLOCKS).unwrap_or_default();
        let mut leaves = Vec::new();
        for n in nodes {
            // Only the innermost block counts: a quote around paragraphs is not a paragraph itself.
            let nested = doc
                .select(n, BLOCKS)
                .map(|v| v.iter().any(|&m| m != n))
                .unwrap_or(false);
            if nested {
                continue;
            }
            let tag = doc.tag_name(n).to_lowercase();
            let inner = doc.html(n);
            let outer = doc.outer_html(n);
            let close = format!("</{tag}>");
            let Some(open_len) = outer
                .strip_suffix(&close)
                .and_then(|o| o.strip_suffix(inner.as_str()))
                .map(str::len)
            else {
                continue;
            };
            leaves.push(Leaf {
                text: doc.text(n),
                open: outer[..open_len].to_string(),
                close,
                tag,
                inner,
                outer,
            });
        }
        Self { body, leaves }
    }

    /// The blocks for `yorin_translate::book_segments` and `ahead_window`: `html` is the inner HTML.
    pub fn blocks(&self) -> Vec<BookBlock> {
        self.leaves
            .iter()
            .enumerate()
            .map(|(i, l)| BookBlock {
                index: i as i64,
                tag: if matches!(
                    l.tag.as_str(),
                    "h1" | "h2" | "h3" | "h4" | "h5" | "h6" | "li" | "blockquote"
                ) {
                    l.tag.clone()
                } else {
                    "p".into()
                },
                text: l.text.clone(),
                html: l.inner.clone(),
            })
            .collect()
    }

    /// The chapter with `translated[i]` (inner HTML) in block `i`; blocks without one stay as they are.
    pub fn render(&self, translated: &[Option<String>], show: Show) -> String {
        if show == Show::Original {
            return self.body.clone();
        }
        let mut out = String::with_capacity(self.body.len() * 2);
        let mut cursor = 0;
        for (i, l) in self.leaves.iter().enumerate() {
            let Some(pos) = self.body[cursor..].find(&l.outer).map(|p| p + cursor) else {
                continue;
            };
            out.push_str(&self.body[cursor..pos]);
            cursor = pos + l.outer.len();
            match translated.get(i).and_then(Option::as_ref) {
                Some(t) => {
                    out.push_str(&l.open);
                    out.push_str(t);
                    out.push_str(&l.close);
                    if show == Show::Both {
                        out.push_str("<blockquote>");
                        out.push_str(&l.inner);
                        out.push_str("</blockquote>");
                    }
                }
                None => out.push_str(&l.outer),
            }
        }
        out.push_str(&self.body[cursor..]);
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const HTML: &str = "<html><body><h2>Capítulo 1</h2><p>Había una vez un <em>faro</em>.</p><blockquote><p>—¿Vendrás?</p></blockquote><img src=\"a.png\"><p>&nbsp;</p><ul><li>Uno</li></ul></body></html>";

    #[test]
    fn leaves_are_the_innermost_blocks() {
        let c = Chapter::parse(HTML);
        let b = c.blocks();
        let tags: Vec<&str> = b.iter().map(|x| x.tag.as_str()).collect();
        assert_eq!(
            tags,
            ["h2", "p", "p", "p", "li"],
            "the quote's paragraph, not the quote"
        );
        assert_eq!(b[1].html, "Había una vez un <em>faro</em>.");
        assert_eq!(b[0].text, "Capítulo 1");
    }

    #[test]
    fn render_translated_and_side_by_side() {
        let c = Chapter::parse(HTML);
        let t = vec![
            Some("Chapter 1".to_string()),
            Some("Once upon a time there was a <em>lighthouse</em>.".to_string()),
            None,
            None,
            Some("One".to_string()),
        ];
        let r = c.render(&t, Show::Translated);
        assert!(r.contains("<h2>Chapter 1</h2>"));
        assert!(r.contains("<p>Once upon a time there was a <em>lighthouse</em>.</p>"));
        assert!(r.contains("<p>—¿Vendrás?</p>"), "an untranslated block stays");
        assert!(r.contains("<img"), "everything else is kept");
        assert!(r.contains("<li>One</li>"));
        let both = c.render(&t, Show::Both);
        assert!(both.contains("<p>Once upon a time there was a <em>lighthouse</em>.</p><blockquote>Había una vez un <em>faro</em>.</blockquote>"));
        assert_eq!(c.render(&t, Show::Original), c.render(&[], Show::Translated));
    }
}
