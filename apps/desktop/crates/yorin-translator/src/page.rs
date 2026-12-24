//! A manga or comic page: OCR lines in, balloons in reading order with their translations and lettering out.
//! The OCR runs elsewhere (the web view, offline); this is everything after it: grouping, the translation with the
//! neighbouring balloons as context, and fitting the text into each balloon (`fit_text`).

use std::collections::HashMap;

use yorin_translate::blocks::{merge_blocks, Bx};
use yorin_translate::manga::is_cjk;
use yorin_translate::manga::reading_order;
use yorin_translate::{balloons, fit_text, ContentKind, FitInput, Format, OcrLine, Page, ReadingMode};

use crate::{Config, Engine, Failure, Request};

#[derive(Debug, Clone)]
pub struct PageLine {
    /// Fractions of the page, origin top left.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    pub text: String,
    /// 0..1.
    pub confidence: f64,
    /// Lines of different groups are never one balloon (the web view found touching balloons: each line is
    /// grouped by the closed balloon it sits in). 0 where nothing was split.
    pub group: i32,
    /// The caption box or closed balloon the line sits in (x, y, w, h as fractions of the page), found by the web
    /// view: lines of one caption in one box are joined into one block (lettering item 18). `None`: neither.
    pub region: Option<(f64, f64, f64, f64)>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Case {
    Auto,
    Upper,
    Normal,
}

impl Case {
    pub fn parse(s: &str) -> Self {
        match s {
            "upper" => Self::Upper,
            "normal" => Self::Normal,
            _ => Self::Auto,
        }
    }
}

#[derive(Debug, Clone)]
pub struct PageOptions {
    pub mode: ReadingMode,
    pub min_confidence: f64,
    pub case: Case,
    /// The page image's size in pixels: the lettering is sized in these pixels.
    pub width: f64,
    pub height: f64,
    pub source: String,
    pub target: String,
    /// Ask the translator again even where it has an answer (Retranslate).
    pub fresh: bool,
}

#[derive(Debug, Clone)]
pub struct PageBalloon {
    pub id: usize,
    /// Where the text goes, as fractions of the page: the original text's box, widened for vertical text.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    /// What to cover: the original text's own box, a little larger (x, y, w, h as fractions of the page).
    pub cover: (f64, f64, f64, f64),
    pub vertical: bool,
    pub text: String,
    /// The original lines' boxes (x, y, w, h as fractions of the page): the lettering measures the original's
    /// thickness and covers text on art line by line. Filled by `translate_page`.
    pub sources: Vec<(f64, f64, f64, f64)>,
    /// `None` where its batch failed.
    pub translated: Option<String>,
    /// In page pixels.
    pub font_size: i64,
    pub lines: Vec<String>,
    pub overflow: bool,
    pub rtl: bool,
}

#[derive(Debug, Clone, Default)]
pub struct PageResult {
    pub balloons: Vec<PageBalloon>,
    pub error: Option<Failure>,
}

/// The box the lettering fills. Vertical Japanese text is a narrow column in a roomier balloon: the box is widened
/// towards the balloon's shape, so horizontal text still gets a readable size.
fn letter_box(b: &yorin_translate::Balloon, opts: &PageOptions) -> (f64, f64, f64, f64) {
    let (pw, ph) = (opts.width, opts.height);
    let (mut x, mut y, mut w, mut h) = (b.x, b.y, b.w, b.h);
    if b.vertical {
        let want = (h * ph * 0.58).clamp(w * pw * 1.2, w * pw * 3.5) / pw;
        x -= (want - w) / 2.0;
        w = want;
    }
    // A little room all round: the original text rarely touches the balloon's edge.
    let (gx, gy) = (w * 0.04, h * 0.05);
    x = (x - gx).max(0.0);
    y = (y - gy).max(0.0);
    w = (w + 2.0 * gx).min(1.0 - x);
    h = (h + 2.0 * gy).min(1.0 - y);
    (x, y, w, h)
}

/// A balloon is lettered in capitals when its original was: at least 3 letters, over 80% of them upper case.
fn mostly_upper(text: &str) -> bool {
    let (mut up, mut all) = (0usize, 0usize);
    for c in text.chars().filter(|c| c.is_alphabetic() && !is_cjk(*c)) {
        all += 1;
        up += c.is_uppercase() as usize;
    }
    all >= 3 && up * 5 > all * 4
}

fn lettered(text: &str, upper: bool) -> String {
    if upper {
        text.to_uppercase()
    } else {
        text.to_string()
    }
}

/// Whether two lines are pieces of one: both columns (or both rows) over the same stretch, one right after the other.
/// OCR often cuts a column of vertical text in two where a mark or a bigger character breaks it.
fn fragments(a: &PageLine, b: &PageLine, pw: f64, ph: f64) -> bool {
    if a.group != b.group {
        return false;
    }
    let (ax, ay, aw, ah) = (a.x * pw, a.y * ph, a.w * pw, a.h * ph);
    let (bx, by, bw, bh) = (b.x * pw, b.y * ph, b.w * pw, b.h * ph);
    let overlap = |a0: f64, a1: f64, b0: f64, b1: f64| (a1.min(b1) - a0.max(b0)).max(0.0);
    let gap = |a0: f64, a1: f64, b0: f64, b1: f64| (a0.max(b0) - a1.min(b1)).max(0.0);
    if ah > aw && bh > bw {
        let across = overlap(ax, ax + aw, bx, bx + bw) / aw.min(bw).max(1.0);
        across >= 0.6 && gap(ay, ay + ah, by, by + bh) <= aw.min(bw)
    } else if aw >= ah && bw >= bh {
        let across = overlap(ay, ay + ah, by, by + bh) / ah.min(bh).max(1.0);
        across >= 0.6 && gap(ax, ax + aw, bx, bx + bw) <= ah.min(bh)
    } else {
        false
    }
}

fn join(a: &PageLine, b: &PageLine) -> PageLine {
    let tall = a.h * 1.0 > a.w;
    let (first, second) = if tall {
        if a.y <= b.y {
            (a, b)
        } else {
            (b, a)
        }
    } else if a.x <= b.x {
        (a, b)
    } else {
        (b, a)
    };
    let (x0, y0) = (a.x.min(b.x), a.y.min(b.y));
    let (x1, y1) = ((a.x + a.w).max(b.x + b.w), (a.y + a.h).max(b.y + b.h));
    let glue = if first
        .text
        .chars()
        .last()
        .zip(second.text.chars().next())
        .is_some_and(|(p, n)| is_cjk(p) && is_cjk(n))
    {
        ""
    } else {
        " "
    };
    PageLine {
        x: x0,
        y: y0,
        w: x1 - x0,
        h: y1 - y0,
        text: format!("{}{glue}{}", first.text.trim(), second.text.trim()),
        confidence: a.confidence.min(b.confidence),
        group: a.group,
        region: a.region.or(b.region),
    }
}

/// Pieces of one line put back together, before the lines are grouped into balloons.
fn merge_fragments(lines: &[PageLine], pw: f64, ph: f64) -> Vec<PageLine> {
    let mut out: Vec<PageLine> = lines.to_vec();
    loop {
        let mut merged = false;
        'scan: for i in 0..out.len() {
            for j in i + 1..out.len() {
                if fragments(&out[i], &out[j], pw, ph) {
                    let m = join(&out[i], &out[j]);
                    out.remove(j);
                    out[i] = m;
                    merged = true;
                    break 'scan;
                }
            }
        }
        if !merged {
            return out;
        }
    }
}

/// Balloons of a page, without translating (also what a retranslation starts from).
pub fn find_balloons(lines: &[PageLine], opts: &PageOptions) -> Vec<yorin_translate::Balloon> {
    let lines = &merge_fragments(lines, opts.width, opts.height);
    let page_of = |ls: Vec<&PageLine>| Page {
        width: opts.width,
        height: opts.height,
        lines: ls
            .iter()
            .map(|l| OcrLine {
                x: l.x,
                y: l.y,
                w: l.w,
                h: l.h,
                text: l.text.clone(),
                confidence: l.confidence,
            })
            .collect(),
    };
    let gap = yorin_translate::manga::DEFAULT_GAP_FACTOR;
    let mut groups: Vec<i32> = lines.iter().map(|l| l.group).collect();
    groups.sort_unstable();
    groups.dedup();
    let found = if groups.len() <= 1 {
        balloons(&page_of(lines.iter().collect()), opts.mode, opts.min_confidence, gap)
    } else {
        // Touching balloons were told apart by the web view: group the lines of each balloon on their own, then put
        // all of them in reading order.
        let mut all = Vec::new();
        for g in groups {
            let idx: Vec<usize> = (0..lines.len()).filter(|&i| lines[i].group == g).collect();
            let page = page_of(idx.iter().map(|&i| &lines[i]).collect());
            for mut b in balloons(&page, opts.mode, opts.min_confidence, gap) {
                b.lines = b.lines.iter().map(|&k| idx[k]).collect();
                all.push(b);
            }
        }
        reading_order(all, opts.mode)
    };
    // One block per caption: pieces the OCR split are joined again where they share a caption box or balloon.
    let regions: HashMap<usize, Bx> = lines
        .iter()
        .enumerate()
        .filter_map(|(i, l)| l.region.map(|r| (i, Bx::new(r.0, r.1, r.2, r.3))))
        .collect();
    merge_blocks(found, &page_of(lines.iter().collect()), &regions, opts.mode)
}

/// Fits each translation into its balloon.
pub fn letter(
    balloons: &[yorin_translate::Balloon],
    translated: &[Option<String>],
    opts: &PageOptions,
) -> Vec<PageBalloon> {
    let originals: Vec<String> = balloons.iter().map(|b| b.text.clone()).collect();
    let cjk_source = originals.iter().any(|t| t.chars().any(is_cjk));
    // Upper case only suits scripts that have it.
    let has_case = !matches!(
        opts.target.as_str(),
        "ja" | "zh" | "zh-Hans" | "zh-Hant" | "ko" | "ar" | "fa" | "he" | "hi" | "th"
    );
    balloons
        .iter()
        .zip(translated)
        .map(|(b, t)| {
            let upper = match opts.case {
                Case::Upper => true,
                Case::Normal => false,
                Case::Auto => mostly_upper(&b.text) || cjk_source,
            };
            let cased = upper && has_case;
            let (x, y, w, h) = letter_box(b, opts);
            let cover = {
                let (gx, gy) = ((b.w * 0.12).max(6.0 / opts.width), (b.h * 0.06).max(6.0 / opts.height));
                let (cx, cy) = ((b.x - gx).max(0.0), (b.y - gy).max(0.0));
                (cx, cy, (b.w + 2.0 * gx).min(1.0 - cx), (b.h + 2.0 * gy).min(1.0 - cy))
            };
            let text = t.as_deref().map(|t| lettered(t, cased));
            let fit = text.as_deref().map(|t| {
                fit_text(&FitInput {
                    width: w * opts.width,
                    height: h * opts.height,
                    text: t.to_string(),
                    char_width_ratio: 0.5,
                    line_height: 1.15,
                    padding: 0.05,
                    min_size: 9,
                    max_size: 46,
                })
            });
            PageBalloon {
                id: b.id,
                x,
                y,
                w,
                h,
                cover,
                vertical: b.vertical,
                text: b.text.clone(),
                sources: Vec::new(),
                translated: text,
                font_size: fit.as_ref().map_or(0, |f| f.font_size),
                lines: fit.as_ref().map(|f| f.lines.clone()).unwrap_or_default(),
                overflow: fit.as_ref().is_some_and(|f| f.overflow),
                rtl: fit.as_ref().is_some_and(|f| f.rtl),
            }
        })
        .collect()
}

/// OCR lines to lettered balloons. A failure keeps the balloons that were translated (none, for one batch) and says why.
pub async fn translate_page(engine: &Engine, config: &Config, lines: &[PageLine], opts: &PageOptions) -> PageResult {
    let found = find_balloons(lines, opts);
    if found.is_empty() {
        return PageResult::default();
    }
    let texts: Vec<String> = found.iter().map(|b| b.text.clone()).collect();
    let out = engine
        .translate(
            config,
            &Request {
                kind: ContentKind::Manga,
                format: Format::Plain,
                source: opts.source.clone(),
                target: opts.target.clone(),
                texts,
                fresh: opts.fresh,
            },
        )
        .await;
    let mut lettered = letter(&found, &out.results, opts);
    // The merged lines are what the balloons index into (`find_balloons` merges the same way).
    let merged = merge_fragments(lines, opts.width, opts.height);
    for (b, f) in lettered.iter_mut().zip(&found) {
        b.sources = f
            .lines
            .iter()
            .filter_map(|&i| merged.get(i))
            .map(|l| (l.x, l.y, l.w, l.h))
            .collect();
    }
    PageResult {
        balloons: lettered,
        error: out.error,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(x: f64, y: f64, w: f64, h: f64, t: &str) -> PageLine {
        PageLine {
            x,
            y,
            w,
            h,
            text: t.into(),
            confidence: 0.9,
            group: 0,
            region: None,
        }
    }

    fn opts() -> PageOptions {
        PageOptions {
            mode: ReadingMode::Manga,
            min_confidence: 0.5,
            case: Case::Auto,
            width: 800.0,
            height: 1200.0,
            source: "ja".into(),
            target: "en".into(),
            fresh: false,
        }
    }

    /// The lines Tesseract read on the generated test page (800 x 1200): two vertical balloons, two horizontal.
    fn page() -> Vec<PageLine> {
        let n = |x0: f64, y0: f64, x1: f64, y1: f64, t: &str| {
            line(x0 / 800.0, y0 / 1200.0, (x1 - x0) / 800.0, (y1 - y0) / 1200.0, t)
        };
        vec![
            n(626.0, 125.0, 657.0, 191.0, "潮が"),
            n(627.0, 201.0, 657.0, 372.0, "いつもより"),
            n(580.0, 126.0, 612.0, 229.0, "早く来"),
            n(581.0, 234.0, 613.0, 317.0, "たぞ。"),
            n(534.0, 125.0, 566.0, 327.0, "何かが来る!"),
            n(520.0, 974.0, 660.0, 993.0, "I never said"),
            n(517.0, 1005.0, 656.0, 1024.0, "I was afraid."),
            n(145.0, 410.0, 270.0, 434.0, "to the pier."),
            n(169.0, 668.0, 200.0, 821.0, "明日の朝、"),
            n(122.0, 667.0, 155.0, 931.0, "港で待っている。"),
            n(101.0, 379.0, 317.0, 403.0, "Then we go down"),
        ]
    }

    #[test]
    fn caption_pieces_in_one_box_are_one_balloon() {
        let n = |x: f64, y: f64, w: f64, h: f64, t: &str| line(x / 800.0, y / 1200.0, w / 800.0, h / 1200.0, t);
        let mut lines = vec![
            n(575.0, 150.0, 50.0, 30.0, "My"),
            n(530.0, 184.0, 140.0, 30.0, "room from"),
            n(540.0, 218.0, 120.0, 30.0, "a couple"),
            n(535.0, 252.0, 130.0, 30.0, "years ago"),
            n(588.0, 296.0, 24.0, 10.0, "…"),
        ];
        let tone = Some((480.0 / 800.0, 120.0 / 1200.0, 250.0 / 800.0, 330.0 / 1200.0));
        for l in &mut lines {
            l.region = tone;
        }
        let b = find_balloons(&lines, &opts());
        assert_eq!(b.len(), 1);
        assert_eq!(b[0].text, "My room from a couple years ago …");
    }

    #[test]
    fn balloons_in_manga_reading_order() {
        let b = find_balloons(&page(), &opts());
        let texts: Vec<&str> = b.iter().map(|b| b.text.as_str()).collect();
        assert_eq!(b.len(), 4, "{texts:?}");
        // Top row right to left: the tall balloon (right), then the small one on the left; then the second row.
        assert!(texts[0].starts_with("潮が"), "{texts:?}");
        assert!(b[0].vertical);
        assert_eq!(texts[1], "Then we go down to the pier.");
        assert!(!b[1].vertical);
        assert!(texts[2].starts_with("明日の朝"), "{texts:?}");
        assert_eq!(texts[3], "I never said I was afraid.");
    }

    #[test]
    fn lettering_fits_and_uses_case() {
        let o = opts();
        let b = find_balloons(&page(), &o);
        let tr: Vec<Option<String>> = vec![
            Some("The tide came in earlier than usual. Something is coming!".into()),
            Some("Then we go down to the pier.".into()),
            Some("I will be waiting at the harbour tomorrow morning.".into()),
            None,
        ];
        let out = letter(&b, &tr, &o);
        assert_eq!(out.len(), 4);
        // A Japanese source is lettered in capitals by default.
        assert_eq!(out[1].translated.as_deref(), Some("THEN WE GO DOWN TO THE PIER."));
        for x in &out[..3] {
            assert!(!x.overflow && x.font_size >= 9 && !x.lines.is_empty(), "{x:?}");
            assert!(x.x >= 0.0 && x.x + x.w <= 1.0 + 1e-9 && x.y + x.h <= 1.0 + 1e-9);
        }
        assert!(
            out[3].translated.is_none() && out[3].lines.is_empty(),
            "a failed balloon stays original"
        );
        let normal = letter(
            &b,
            &tr,
            &PageOptions {
                case: Case::Normal,
                ..opts()
            },
        );
        assert_eq!(normal[1].translated.as_deref(), Some("Then we go down to the pier."));
    }

    #[test]
    fn capitals_are_decided_per_balloon() {
        assert!(mostly_upper("WAIT!"));
        assert!(!mostly_upper("Wait for me"));
        assert!(!mostly_upper("OK"));
        let o = PageOptions {
            source: "en".into(),
            ..opts()
        };
        let lines = vec![
            line(0.1, 0.1, 0.2, 0.03, "WAIT FOR ME"),
            line(0.1, 0.6, 0.2, 0.03, "Not so loud"),
        ];
        let b = find_balloons(&lines, &o);
        assert_eq!(b.len(), 2);
        let tr = vec![Some("pricekaj me".into()), Some("Nije tako glasno".into())];
        let out = letter(&b, &tr, &o);
        assert_eq!(out[0].translated.as_deref(), Some("PRICEKAJ ME"));
        assert_eq!(out[1].translated.as_deref(), Some("Nije tako glasno"));
    }

    #[test]
    fn touching_balloons_split_by_group() {
        let o = PageOptions {
            source: "en".into(),
            ..opts()
        };
        let mut lines = vec![
            line(0.1, 0.10, 0.2, 0.02, "Where are you"),
            line(0.1, 0.13, 0.2, 0.02, "going?"),
            line(0.1, 0.16, 0.2, 0.02, "Home."),
            line(0.1, 0.19, 0.2, 0.02, "Why?"),
        ];
        assert_eq!(find_balloons(&lines, &o).len(), 1);
        // The web view found two balloons: each line has its balloon, and the lines of the second have group 1.
        for (i, l) in lines.iter_mut().enumerate() {
            l.group = (i / 2) as i32;
            l.region = Some(if i < 2 {
                (0.05, 0.08, 0.3, 0.08)
            } else {
                (0.05, 0.15, 0.3, 0.08)
            });
        }
        let b = find_balloons(&lines, &o);
        assert_eq!(b.len(), 2);
        assert_eq!(b[0].text, "Where are you going?");
        assert_eq!(b[1].text, "Home. Why?");
        assert_eq!(b[1].lines, vec![2, 3]);
        assert_eq!((b[0].id, b[1].id), (1, 2));
    }

    #[test]
    fn vertical_text_gets_a_wider_box() {
        let o = opts();
        let b = find_balloons(&page(), &o);
        let (x, _, w, _) = letter_box(&b[0], &o);
        assert!(w > b[0].w * 1.1, "{w} vs {}", b[0].w);
        assert!(x < b[0].x);
    }
}
