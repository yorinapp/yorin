//! Translating a manga or comic page. The web view reads the page's text (offline OCR) and sends the lines here;
//! this groups them into balloons in reading order, translates them together (so each balloon has its neighbours as
//! context), fits each translation into its balloon and answers with the layout. The OCR lines are kept on disk per
//! page, so "Retranslate" and a second visit read nothing again.

use std::path::PathBuf;
use std::sync::Arc;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use specta::Type;
use tauri::State;
use yorin_translate::ReadingMode;
use yorin_translator::page::{translate_page, Case, PageLine, PageOptions};

use super::{Failure, TranslationState};
use crate::commands::AppError;

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MangaLine {
    /// Fractions of the page, origin top left.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    pub text: String,
    /// 0..1.
    pub confidence: f64,
    /// Which closed balloon the line sits in (set by the web view; lines of different groups are never one
    /// balloon). `None`: not looked at yet.
    #[serde(default)]
    pub group: Option<i32>,
    /// The screentone caption box or closed balloon around the line (set by the web view); lines of one caption box
    /// are lettered as one block. `None`: neither.
    #[serde(default)]
    pub region: Option<MangaRegion>,
    /// The web view has looked for `group` and `region` (older kept lines have `group` only and are looked at again).
    #[serde(default)]
    pub looked: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MangaRegion {
    /// Fractions of the page, origin top left.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    /// A screentone caption box (not a closed balloon).
    pub caption: bool,
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MangaPageArgs {
    /// The page's address (`/page/<chapter>/<index>`): what the OCR lines are kept under.
    pub page_key: String,
    /// The page image's size in pixels.
    pub width: f64,
    pub height: f64,
    /// What the web view read; `None` asks for the lines kept from before.
    pub lines: Option<Vec<MangaLine>>,
    /// `manga` (right to left), `comic` (left to right) or `webtoon` (top to bottom).
    pub mode: String,
    pub source: String,
    pub target: String,
    /// Ask the translator again (Retranslate).
    pub fresh: bool,
    /// Only answer with the lines read (given or kept), translate nothing: the web view groups them by balloon first.
    #[serde(default)]
    pub layout_only: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
pub struct MangaRect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MangaBalloon {
    pub id: i32,
    /// Where the lettering goes, as fractions of the page.
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    /// What to cover (the original text's box, a little larger).
    pub cover: MangaRect,
    /// The original lines' boxes, as fractions of the page.
    pub sources: Vec<MangaRect>,
    pub vertical: bool,
    pub text: String,
    pub translated: Option<String>,
    /// In page pixels.
    pub font_size: i32,
    pub lines: Vec<String>,
    pub overflow: bool,
    pub rtl: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MangaPageOut {
    /// No lines were given and none are kept: read the page and ask again with `lines`.
    pub needs_ocr: bool,
    /// The lines read, for a `layout_only` ask.
    pub lines: Vec<MangaLine>,
    pub balloons: Vec<MangaBalloon>,
    /// Some balloons are untranslated when this is set; the page is not complete.
    pub error: Option<Failure>,
}

fn ocr_path(state: &TranslationState, page_key: &str) -> Option<PathBuf> {
    let h: String = Sha256::digest(page_key.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    state
        .engine
        .cache()
        .map(|c| c.dir().join("ocr").join(format!("{h}.json")))
}

fn read_kept(state: &TranslationState, page_key: &str) -> Option<Vec<MangaLine>> {
    serde_json::from_slice(&std::fs::read(ocr_path(state, page_key)?).ok()?).ok()
}

fn keep(state: &TranslationState, page_key: &str, lines: &[MangaLine]) {
    // An empty read is not kept: the page is read again next time.
    if lines.is_empty() {
        return;
    }
    let Some(p) = ocr_path(state, page_key) else { return };
    if let Some(dir) = p.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Ok(json) = serde_json::to_vec(lines) {
        let _ = std::fs::write(p, json);
    }
}

#[tauri::command]
#[specta::specta]
pub async fn translation_manga_page(
    state: State<'_, Arc<TranslationState>>,
    args: MangaPageArgs,
) -> Result<MangaPageOut, AppError> {
    let lines = match args.lines.clone() {
        Some(l) => {
            keep(&state, &args.page_key, &l);
            l
        }
        None => match read_kept(&state, &args.page_key).filter(|l| !l.is_empty()) {
            Some(l) => l,
            None => {
                return Ok(MangaPageOut {
                    needs_ocr: true,
                    lines: Vec::new(),
                    balloons: Vec::new(),
                    error: None,
                })
            }
        },
    };
    if args.layout_only {
        return Ok(MangaPageOut {
            needs_ocr: false,
            lines,
            balloons: Vec::new(),
            error: None,
        });
    }
    let s = state.store.all();
    let opts = PageOptions {
        mode: ReadingMode::parse(&args.mode).unwrap_or(ReadingMode::Manga),
        min_confidence: s.manga_min_confidence,
        case: Case::parse(&s.manga_text_case),
        width: args.width.max(1.0),
        height: args.height.max(1.0),
        source: args.source,
        target: args.target,
        fresh: args.fresh,
    };
    let page: Vec<PageLine> = lines
        .iter()
        .map(|l| PageLine {
            x: l.x,
            y: l.y,
            w: l.w,
            h: l.h,
            text: l.text.clone(),
            confidence: l.confidence,
            group: l.group.unwrap_or(0),
            // Only closed balloons keep lines apart or join them (lettering item 22); caption boxes do not.
            region: l.region.as_ref().filter(|r| !r.caption).map(|r| (r.x, r.y, r.w, r.h)),
        })
        .collect();
    let out = translate_page(&state.engine, &state.config(), &page, &opts).await;
    Ok(MangaPageOut {
        needs_ocr: false,
        lines: Vec::new(),
        balloons: out
            .balloons
            .into_iter()
            .map(|b| MangaBalloon {
                id: b.id as i32,
                x: b.x,
                y: b.y,
                w: b.w,
                h: b.h,
                cover: MangaRect {
                    x: b.cover.0,
                    y: b.cover.1,
                    w: b.cover.2,
                    h: b.cover.3,
                },
                sources: b
                    .sources
                    .iter()
                    .map(|s| MangaRect {
                        x: s.0,
                        y: s.1,
                        w: s.2,
                        h: s.3,
                    })
                    .collect(),
                vertical: b.vertical,
                text: b.text,
                translated: b.translated,
                font_size: b.font_size as i32,
                lines: b.lines,
                overflow: b.overflow,
                rtl: b.rtl,
            })
            .collect(),
        error: out.error.map(|f| Failure {
            code: f.code.as_str().into(),
            message: f.message,
        }),
    })
}
