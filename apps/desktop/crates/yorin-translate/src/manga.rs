//! Manga and comic pages: OCR lines to balloons in reading order, and fitting a translation into a balloon.
//! README, "Manga and comics".

use crate::text::trim;

#[derive(Debug, Clone, PartialEq)]
pub struct OcrLine {
    /// Normalised 0…1, origin top left.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    pub text: String,
    pub confidence: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Page {
    pub width: f64,
    pub height: f64,
    pub lines: Vec<OcrLine>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReadingMode {
    /// Right to left.
    Manga,
    /// Left to right.
    Comic,
    /// Top to bottom.
    Webtoon,
}

impl ReadingMode {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "manga" => Some(Self::Manga),
            "comic" => Some(Self::Comic),
            "webtoon" => Some(Self::Webtoon),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Balloon {
    /// 1… in reading order.
    pub id: usize,
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    /// Indices into `Page::lines`, in reading order inside the balloon.
    pub lines: Vec<usize>,
    pub text: String,
    pub vertical: bool,
}

pub const DEFAULT_MIN_CONFIDENCE: f64 = 0.5;
pub const DEFAULT_GAP_FACTOR: f64 = 1.0;

pub fn is_cjk(c: char) -> bool {
    matches!(c as u32, 0x3000..=0x30FF | 0x3400..=0x4DBF | 0x4E00..=0x9FFF | 0xFF00..=0xFFEF)
}

pub fn is_rtl_char(c: char) -> bool {
    matches!(c as u32, 0x0590..=0x08FF | 0xFB1D..=0xFDFF | 0xFE70..=0xFEFE)
}

struct Line<'a> {
    i: usize,
    l: &'a OcrLine,
}

fn find(par: &mut [usize], mut x: usize) -> usize {
    while par[x] != x {
        par[x] = par[par[x]];
        x = par[x];
    }
    x
}

/// One balloon from the given lines (page line index and line): reading order inside it, the text joined (a space
/// unless between two CJK characters), the box around them. `id` is left 0 for `reading_order` to number.
pub fn block(g: &[(usize, &OcrLine)], pw: f64, ph: f64) -> Balloon {
    let mut g: Vec<Line> = g.iter().map(|(i, l)| Line { i: *i, l }).collect();
    let tall = g.iter().filter(|x| x.l.h * ph > x.l.w * pw).count();
    let vertical = tall * 2 > g.len();
    if vertical {
        g.sort_by(|a, b| {
            let (ca, cb) = (a.l.x + a.l.w / 2.0, b.l.x + b.l.w / 2.0);
            cb.total_cmp(&ca).then(a.l.y.total_cmp(&b.l.y)).then(a.i.cmp(&b.i))
        });
    } else {
        g.sort_by(|a, b| {
            let (ca, cb) = (a.l.x + a.l.w / 2.0, b.l.x + b.l.w / 2.0);
            a.l.y.total_cmp(&b.l.y).then(ca.total_cmp(&cb)).then(a.i.cmp(&b.i))
        });
    }
    let mut text = String::new();
    for x in &g {
        let t = trim(&x.l.text);
        if let (Some(prev), Some(next)) = (text.chars().last(), t.chars().next()) {
            if !(is_cjk(prev) && is_cjk(next)) {
                text.push(' ');
            }
        }
        text.push_str(t);
    }
    let x0 = g.iter().map(|x| x.l.x).fold(f64::INFINITY, f64::min);
    let y0 = g.iter().map(|x| x.l.y).fold(f64::INFINITY, f64::min);
    let x1 = g.iter().map(|x| x.l.x + x.l.w).fold(f64::NEG_INFINITY, f64::max);
    let y1 = g.iter().map(|x| x.l.y + x.l.h).fold(f64::NEG_INFINITY, f64::max);
    Balloon {
        id: 0,
        x: x0,
        y: y0,
        w: x1 - x0,
        h: y1 - y0,
        lines: g.iter().map(|x| x.i).collect(),
        text,
        vertical,
    }
}

pub fn balloons(page: &Page, mode: ReadingMode, min_confidence: f64, gap_factor: f64) -> Vec<Balloon> {
    let (pw, ph) = (page.width, page.height);
    let lines: Vec<Line> = page
        .lines
        .iter()
        .enumerate()
        .filter(|(_, l)| l.confidence >= min_confidence && !trim(&l.text).is_empty())
        .map(|(i, l)| Line { i, l })
        .collect();
    let n = lines.len();
    let px = |l: &OcrLine| (l.x * pw, l.y * ph, (l.x + l.w) * pw, (l.y + l.h) * ph);
    let thick = |l: &OcrLine| (l.w * pw).min(l.h * ph);
    let mut par: Vec<usize> = (0..n).collect();
    for a in 0..n {
        for b in a + 1..n {
            let (la, lb) = (lines[a].l, lines[b].l);
            let (pa, pb) = (px(la), px(lb));
            let dx = (pa.0.max(pb.0) - pa.2.min(pb.2)).max(0.0);
            let dy = (pa.1.max(pb.1) - pa.3.min(pb.3)).max(0.0);
            let t = gap_factor * thick(la).min(thick(lb));
            if dx <= t && dy <= t {
                let (ra, rb) = (find(&mut par, a), find(&mut par, b));
                if ra != rb {
                    par[ra.max(rb)] = ra.min(rb);
                }
            }
        }
    }
    // Groups in order of their first line, like an insertion-ordered map.
    let mut roots: Vec<usize> = Vec::new();
    let mut groups: Vec<Vec<usize>> = Vec::new();
    for k in 0..n {
        let r = find(&mut par, k);
        match roots.iter().position(|x| *x == r) {
            Some(p) => groups[p].push(k),
            None => {
                roots.push(r);
                groups.push(vec![k]);
            }
        }
    }
    let out: Vec<Balloon> = groups
        .into_iter()
        .map(|g| {
            block(
                &g.iter().map(|k| (lines[*k].i, lines[*k].l)).collect::<Vec<_>>(),
                pw,
                ph,
            )
        })
        .collect();
    reading_order(out, mode)
}

/// Balloons in reading order, numbered from 1.
pub fn reading_order(mut out: Vec<Balloon>, mode: ReadingMode) -> Vec<Balloon> {
    let cx = |b: &Balloon| b.x + b.w / 2.0;
    out.sort_by(|a, b| a.y.total_cmp(&b.y).then(cx(a).total_cmp(&cx(b))));
    if mode != ReadingMode::Webtoon {
        let mut rows: Vec<Vec<Balloon>> = Vec::new();
        for b in out {
            match rows.last_mut() {
                Some(row) if b.y < row[0].y + row[0].h / 2.0 => row.push(b),
                _ => rows.push(vec![b]),
            }
        }
        out = Vec::new();
        for mut row in rows {
            if mode == ReadingMode::Manga {
                row.sort_by(|a, b| cx(b).total_cmp(&cx(a)));
            } else {
                row.sort_by(|a, b| cx(a).total_cmp(&cx(b)));
            }
            out.extend(row);
        }
    }
    for (k, b) in out.iter_mut().enumerate() {
        b.id = k + 1;
    }
    out
}

#[derive(Debug, Clone, PartialEq)]
pub struct FitInput {
    pub width: f64,
    pub height: f64,
    pub text: String,
    pub char_width_ratio: f64,
    pub line_height: f64,
    pub padding: f64,
    pub min_size: i64,
    pub max_size: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FitResult {
    pub font_size: i64,
    pub lines: Vec<String>,
    pub overflow: bool,
    pub rtl: bool,
}

/// Greedy word wrap at `max_chars` code points; words longer than that are cut.
pub fn wrap(text: &str, max_chars: usize) -> Vec<String> {
    let mut lines = Vec::new();
    for para in text.split('\n') {
        let para = trim(para);
        if para.is_empty() {
            continue;
        }
        let words: Vec<&str> = if para.contains(' ') {
            para.split(' ').filter(|w| !w.is_empty()).collect()
        } else {
            vec![para]
        };
        let mut cur: Vec<char> = Vec::new();
        for w in words {
            let mut w: Vec<char> = w.chars().collect();
            if w.len() > max_chars {
                if !cur.is_empty() {
                    lines.push(cur.iter().collect());
                }
                while w.len() > max_chars {
                    lines.push(w[..max_chars].iter().collect());
                    w = w[max_chars..].to_vec();
                }
                cur = w;
                continue;
            }
            if cur.is_empty() {
                cur = w;
            } else if cur.len() + 1 + w.len() <= max_chars {
                cur.push(' ');
                cur.extend(w);
            } else {
                lines.push(cur.iter().collect());
                cur = w;
            }
        }
        if !cur.is_empty() {
            lines.push(cur.iter().collect());
        }
    }
    lines
}

pub fn fit_text(c: &FitInput) -> FitResult {
    let iw = c.width * (1.0 - 2.0 * c.padding);
    let ih = c.height * (1.0 - 2.0 * c.padding);
    let rtl = c.text.chars().any(is_rtl_char);
    let max_chars = |size: i64| (iw / (size as f64 * c.char_width_ratio) + 1e-9).floor();
    let mut size = c.max_size;
    while size >= c.min_size {
        let m = max_chars(size);
        if m >= 1.0 {
            let lines = wrap(&c.text, m as usize);
            if lines.len() as f64 * size as f64 * c.line_height <= ih + 1e-9 {
                return FitResult {
                    font_size: size,
                    lines,
                    overflow: false,
                    rtl,
                };
            }
        }
        size -= 1;
    }
    let m = max_chars(c.min_size).max(1.0) as usize;
    FitResult {
        font_size: c.min_size,
        lines: wrap(&c.text, m),
        overflow: true,
        rtl,
    }
}
