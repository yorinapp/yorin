//! One block per caption: OCR lines of one caption are joined again after the core's grouping (lettering item 18).
//! A port of the iOS `TranslationManga.mergeBlocks` (`MangaBlocks.swift`); the room and fit of a block into its box
//! (items 19 to 21) measure the real font, so they live in the web view (`src/lib/translation/manga/blocks.ts`).

use std::collections::HashMap;

use crate::manga::{block, reading_order, Balloon, OcrLine, Page, ReadingMode};

/// A rectangle, origin top left (page pixels or normalised, as the caller uses it).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Bx {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Bx {
    pub fn new(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self { x, y, w, h }
    }
    pub fn max_x(&self) -> f64 {
        self.x + self.w
    }
    pub fn max_y(&self) -> f64 {
        self.y + self.h
    }
    pub fn mid_x(&self) -> f64 {
        self.x + self.w / 2.0
    }
    pub fn mid_y(&self) -> f64 {
        self.y + self.h / 2.0
    }
    pub fn area(&self) -> f64 {
        self.w.max(0.0) * self.h.max(0.0)
    }
    pub fn overlap(&self, o: &Bx) -> f64 {
        (self.max_x().min(o.max_x()) - self.x.max(o.x)).max(0.0)
            * (self.max_y().min(o.max_y()) - self.y.max(o.y)).max(0.0)
    }
    pub fn contains(&self, px: f64, py: f64) -> bool {
        px >= self.x && px <= self.max_x() && py >= self.y && py <= self.max_y()
    }
}

/// Lines of one caption: heights within 30%, at most this many line heights apart.
pub const BLOCK_HEIGHT_TOLERANCE: f64 = 0.3;
pub const BLOCK_GAP: f64 = 1.2;
/// Centres or left edges this close (share of the wider line) are aligned.
pub const BLOCK_ALIGN: f64 = 0.2;

fn has_letters(s: &str) -> bool {
    s.chars().any(char::is_alphanumeric)
}

/// Whether line `b` (below) carries on the paragraph of line `a` (above), in page pixels: similar height (lines with
/// no letters or digits, such as "…", skip that test), a vertical gap under 1.2 line heights, and centres, left edges
/// or spans that line up. Two lines whose left and right edges both jump the same way (centred text moving into
/// another lobe of a joined balloon, item 13b) never do.
pub fn continues_block(a: &Bx, a_text: &str, b: &Bx, b_text: &str) -> bool {
    let (ha, hb) = (a.h, b.h);
    if !(ha > 0.0 && hb > 0.0 && a.w > 0.0 && b.w > 0.0) {
        return false;
    }
    if has_letters(a_text) && has_letters(b_text) && (ha - hb).abs() > BLOCK_HEIGHT_TOLERANCE * ha.max(hb) {
        return false;
    }
    let gap = b.y - a.max_y();
    if gap > BLOCK_GAP * ha.max(hb) || gap < -0.5 * ha.min(hb) {
        return false;
    }
    let wide = a.w.max(b.w);
    let (left, right) = (b.x - a.x, b.max_x() - a.max_x());
    if (left > 0.15 * wide && right > 0.15 * wide) || (left < -0.15 * wide && right < -0.15 * wide) {
        return false;
    }
    let centred = (b.mid_x() - a.mid_x()).abs() <= BLOCK_ALIGN * wide;
    let left_aligned = left.abs() <= BLOCK_ALIGN * wide;
    let spans = a.max_x().min(b.max_x()) - a.x.max(b.x) >= 0.5 * a.w.min(b.w);
    centred || left_aligned || spans
}

/// Two lines are in the same enclosing region (closed balloon or caption box): both have none, their regions overlap
/// by more than half of the smaller, or the one without a region has its centre in the other's.
pub fn same_region(a: &Bx, ra: Option<&Bx>, b: &Bx, rb: Option<&Bx>) -> bool {
    match (ra, rb) {
        (None, None) => true,
        (Some(p), Some(q)) => p.overlap(q) > 0.5 * p.area().min(q.area()),
        (Some(p), None) => p.contains(b.mid_x(), b.mid_y()),
        (None, Some(q)) => q.contains(a.mid_x(), a.mid_y()),
    }
}

/// Joins blocks that are one caption split by the OCR (item 18): the lowest line of the upper block and the highest
/// line of the lower one pass `continues_block` and `same_region`. `regions` are per page line index, normalised like
/// the lines. Vertical (CJK column) blocks are left alone. Unchanged input keeps its ids.
pub fn merge_blocks(
    balloons: Vec<Balloon>,
    page: &Page,
    regions: &HashMap<usize, Bx>,
    mode: ReadingMode,
) -> Vec<Balloon> {
    let (pw, ph) = (page.width, page.height);
    let px = |i: usize| {
        let l = &page.lines[i];
        Bx::new(l.x * pw, l.y * ph, l.w * pw, l.h * ph)
    };
    let region = |i: usize| regions.get(&i).map(|r| Bx::new(r.x * pw, r.y * ph, r.w * pw, r.h * ph));
    let valid = |k: &usize| *k < page.lines.len();
    let mut blocks = balloons.clone();
    let mut merged = false;
    'again: loop {
        for i in 0..blocks.len() {
            for j in 0..blocks.len() {
                if i == j || blocks[i].vertical || blocks[j].vertical {
                    continue;
                }
                let (upper, lower) = (&blocks[i], &blocks[j]);
                if !(upper.y < lower.y || (upper.y == lower.y && i < j)) {
                    continue;
                }
                let a = upper
                    .lines
                    .iter()
                    .copied()
                    .filter(valid)
                    .max_by(|p, q| px(*p).max_y().total_cmp(&px(*q).max_y()));
                let b = lower
                    .lines
                    .iter()
                    .copied()
                    .filter(valid)
                    .min_by(|p, q| px(*p).y.total_cmp(&px(*q).y));
                let (Some(a), Some(b)) = (a, b) else { continue };
                let (ba, bb) = (px(a), px(b));
                if !continues_block(&ba, &page.lines[a].text, &bb, &page.lines[b].text)
                    || !same_region(&ba, region(a).as_ref(), &bb, region(b).as_ref())
                {
                    continue;
                }
                let all: Vec<(usize, &OcrLine)> = upper
                    .lines
                    .iter()
                    .chain(&lower.lines)
                    .copied()
                    .filter(valid)
                    .map(|k| (k, &page.lines[k]))
                    .collect();
                blocks[i] = block(&all, pw, ph);
                blocks.remove(j);
                merged = true;
                continue 'again;
            }
        }
        break;
    }
    if merged {
        reading_order(blocks, mode)
    } else {
        balloons
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::manga::balloons;

    const PW: f64 = 800.0;
    const PH: f64 = 1200.0;

    /// A line in page pixels, stored normalised like the OCR's.
    fn line(x: f64, y: f64, w: f64, h: f64, text: &str) -> OcrLine {
        OcrLine {
            x: x / PW,
            y: y / PH,
            w: w / PW,
            h: h / PH,
            text: text.into(),
            confidence: 1.0,
        }
    }

    fn bx(x: f64, y: f64, w: f64, h: f64) -> Bx {
        Bx::new(x / PW, y / PH, w / PW, h / PH)
    }

    /// A centred caption in a tone box: four lines and a short "…" the OCR read on its own.
    fn caption() -> Vec<OcrLine> {
        vec![
            line(575.0, 150.0, 50.0, 30.0, "My"),
            line(530.0, 184.0, 140.0, 30.0, "room from"),
            line(540.0, 218.0, 120.0, 30.0, "a couple"),
            line(535.0, 252.0, 130.0, 30.0, "years ago"),
            line(588.0, 296.0, 24.0, 10.0, "…"),
        ]
    }

    fn page(lines: Vec<OcrLine>) -> Page {
        Page {
            width: PW,
            height: PH,
            lines,
        }
    }

    fn blocks(page: &Page, groups: &[&[usize]]) -> Vec<Balloon> {
        let parts = groups
            .iter()
            .map(|g| block(&g.iter().map(|&i| (i, &page.lines[i])).collect::<Vec<_>>(), PW, PH))
            .collect();
        reading_order(parts, ReadingMode::Manga)
    }

    #[test]
    fn core_leaves_the_short_last_line_on_its_own() {
        let p = page(caption());
        assert_eq!(balloons(&p, ReadingMode::Manga, 0.5, 1.0).len(), 2);
    }

    #[test]
    fn split_caption_in_one_box_becomes_one_block() {
        let p = page(caption());
        let tone = bx(480.0, 120.0, 250.0, 330.0);
        let regions: HashMap<usize, Bx> = (0..5).map(|i| (i, tone)).collect();
        let out = merge_blocks(blocks(&p, &[&[0, 1], &[2, 3], &[4]]), &p, &regions, ReadingMode::Manga);
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].lines, vec![0, 1, 2, 3, 4]);
        assert_eq!(out[0].text, "My room from a couple years ago …");
        assert_eq!(out[0].id, 1);
    }

    #[test]
    fn free_text_lines_without_regions_merge() {
        let p = page(vec![
            line(140.0, 270.0, 150.0, 32.0, "I'm back in"),
            line(150.0, 310.0, 130.0, 32.0, "this town."),
        ]);
        let out = merge_blocks(blocks(&p, &[&[0], &[1]]), &p, &HashMap::new(), ReadingMode::Manga);
        assert_eq!(
            out.iter().map(|b| b.lines.clone()).collect::<Vec<_>>(),
            vec![vec![0, 1]]
        );
    }

    #[test]
    fn lines_in_different_boxes_stay_apart() {
        let p = page(caption());
        let mut regions = HashMap::new();
        for i in 0..2 {
            regions.insert(i, bx(480.0, 120.0, 250.0, 100.0));
        }
        for i in 2..5 {
            regions.insert(i, bx(480.0, 214.0, 250.0, 120.0));
        }
        let out = merge_blocks(blocks(&p, &[&[0, 1], &[2, 3, 4]]), &p, &regions, ReadingMode::Manga);
        assert_eq!(out.len(), 2);
    }

    #[test]
    fn merge_rule_numbers() {
        let a = Bx::new(100.0, 100.0, 200.0, 30.0);
        let below = |gap: f64, h: f64, x: f64, w: f64, text: &str| {
            continues_block(&a, "one", &Bx::new(x, 130.0 + gap, w, h), text)
        };
        // Gap under 1.2 line heights (36 px here).
        assert!(below(35.0, 30.0, 100.0, 200.0, "two"));
        assert!(!below(37.0, 30.0, 100.0, 200.0, "two"));
        // Height within 30% of the taller line; punctuation-only lines skip it.
        assert!(below(4.0, 40.0, 100.0, 200.0, "two"));
        assert!(!below(4.0, 44.0, 100.0, 200.0, "two"));
        assert!(below(4.0, 10.0, 190.0, 20.0, "…"));
        // Centred lines of any width, left-aligned narration.
        assert!(below(4.0, 30.0, 170.0, 60.0, "two"));
        assert!(below(4.0, 30.0, 100.0, 90.0, "two"));
        // Both edges jumping right (the next lobe of a joined balloon) or a line far to the side.
        assert!(!below(4.0, 30.0, 160.0, 200.0, "two"));
        assert!(!below(4.0, 30.0, 400.0, 100.0, "two"));
    }

    #[test]
    fn vertical_blocks_are_left_alone() {
        let p = page(vec![
            line(500.0, 100.0, 30.0, 200.0, "縦書き"),
            line(500.0, 320.0, 30.0, 200.0, "の文"),
        ]);
        let input = blocks(&p, &[&[0], &[1]]);
        assert_eq!(
            merge_blocks(input.clone(), &p, &HashMap::new(), ReadingMode::Manga),
            input
        );
    }
}
