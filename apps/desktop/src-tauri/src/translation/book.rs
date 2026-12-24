//! Translating a chapter of a book or web novel: the chapter's HTML goes in, the same HTML with each paragraph
//! translated (or with the original under it) comes back through events. The paragraphs at the reading position
//! and a few ahead go first, so the page on view is ready quickly; the rest follows in order, wrapping round to the
//! start. A failure keeps what was translated and says where it stopped, "up to paragraph N".

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Emitter, State};
use yorin_translate::{ahead_window, book_segments, ContentKind, Format};
use yorin_translator::book::{Chapter, Show};

use super::{Failure, TranslationState};
use crate::commands::AppError;

pub const EVENT: &str = "translation://book";
const CHUNK: usize = 30;

#[derive(Default)]
pub struct BookJobs {
    running: Mutex<HashMap<String, Arc<AtomicBool>>>,
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct BookJobArgs {
    /// The chapter's own key, echoed in every event.
    pub chapter_key: String,
    pub html: String,
    pub source: String,
    pub target: String,
    /// Where the reader is in the chapter, 0..1.
    pub progression: f64,
    /// `translated` or `both`.
    pub show: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct BookEvent {
    pub job_id: String,
    pub chapter_key: String,
    /// `started`, `ready`, `progress`, `done`, `failed` or `cancelled`.
    pub state: String,
    pub done: i32,
    pub total: i32,
    /// The first paragraph (1-based) not translated yet, "up to paragraph N"; 0 when all are.
    pub next_paragraph: i32,
    /// The chapter to show (`ready`, `done`, `failed`).
    pub html: Option<String>,
    pub error: Option<Failure>,
}

#[tauri::command]
#[specta::specta]
pub async fn translation_book_start(
    app: AppHandle,
    tr: State<'_, Arc<TranslationState>>,
    jobs: State<'_, Arc<BookJobs>>,
    args: BookJobArgs,
) -> Result<String, AppError> {
    let job_id = format!("bk-{}", yorin_db::manga::now_ms());
    let cancel = Arc::new(AtomicBool::new(false));
    jobs.running
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(job_id.clone(), cancel.clone());
    let (tr, jobs2, id) = (tr.inner().clone(), jobs.inner().clone(), job_id.clone());
    tauri::async_runtime::spawn(async move {
        let ev = |state: &str| BookEvent {
            job_id: id.clone(),
            chapter_key: args.chapter_key.clone(),
            state: state.into(),
            done: 0,
            total: 0,
            next_paragraph: 0,
            html: None,
            error: None,
        };
        let emit = |e: BookEvent| {
            let _ = app.emit(EVENT, e);
        };
        emit(ev("started"));
        run(&tr, &args, &cancel, &ev, &emit).await;
        jobs2.running.lock().unwrap_or_else(|e| e.into_inner()).remove(&id);
    });
    Ok(job_id)
}

#[tauri::command]
#[specta::specta]
pub fn translation_book_cancel(jobs: State<'_, Arc<BookJobs>>, job_id: String) {
    if let Some(c) = jobs.running.lock().unwrap_or_else(|e| e.into_inner()).get(&job_id) {
        c.store(true, Ordering::Relaxed);
    }
}

/// The 1-based number of the first translatable paragraph without a translation, 0 when none is left.
fn next_paragraph(translatable: &[usize], done: &HashSet<usize>) -> i32 {
    translatable
        .iter()
        .position(|i| !done.contains(i))
        .map_or(0, |p| p as i32 + 1)
}

async fn run(
    tr: &TranslationState,
    args: &BookJobArgs,
    cancel: &AtomicBool,
    ev: &(dyn Fn(&str) -> BookEvent + Sync),
    emit: &(dyn Fn(BookEvent) + Sync),
) {
    let chapter = Chapter::parse(&args.html);
    let blocks = chapter.blocks();
    let segs = book_segments(&blocks);
    let translatable: Vec<usize> = segs
        .iter()
        .filter(|s| s.segment.is_some())
        .map(|s| s.index as usize)
        .collect();
    let show = Show::parse(&args.show);
    if translatable.is_empty() {
        emit(BookEvent {
            html: Some(args.html.clone()),
            ..ev("done")
        });
        return;
    }
    let ahead = tr.store.all().books_ahead.max(1) as usize;
    let start = ((args.progression.clamp(0.0, 1.0) * blocks.len() as f64) as i64).min(blocks.len() as i64 - 1);
    let mut translated: Vec<Option<String>> = vec![None; blocks.len()];
    let mut done: HashSet<usize> = HashSet::new();
    // The reading window first, then everything from there on, then the part before it.
    let window: Vec<usize> = ahead_window(&blocks, start, &HashSet::new(), ahead)
        .into_iter()
        .map(|i| i as usize)
        .collect();
    let mut rest: Vec<usize> = translatable.iter().copied().filter(|&i| i as i64 >= start).collect();
    rest.extend(translatable.iter().copied().filter(|&i| (i as i64) < start));
    let rest: Vec<usize> = rest.into_iter().filter(|i| !window.contains(i)).collect();
    let mut rounds: Vec<Vec<usize>> = vec![window];
    rounds.extend(rest.chunks(CHUNK).map(<[usize]>::to_vec));
    let total = translatable.len();
    let mut shown = false;
    for round in rounds.into_iter().filter(|r| !r.is_empty()) {
        if cancel.load(Ordering::Relaxed) {
            emit(ev("cancelled"));
            return;
        }
        let texts: Vec<String> = round.iter().map(|&i| blocks[i].html.clone()).collect();
        let got = tr
            .run(ContentKind::Book, Format::Html, &args.source, &args.target, texts)
            .await;
        for (&i, r) in round.iter().zip(got.results) {
            if let Some(t) = r {
                translated[i] = Some(t);
                done.insert(i);
            }
        }
        let event = |state: &str, html: Option<String>| BookEvent {
            done: done.len() as i32,
            total: total as i32,
            next_paragraph: next_paragraph(&translatable, &done),
            html,
            error: got.error.clone(),
            ..ev(state)
        };
        if let Some(_f) = &got.error {
            emit(event("failed", Some(chapter.render(&translated, show))));
            return;
        }
        if !shown {
            shown = true;
            emit(event("ready", Some(chapter.render(&translated, show))));
        } else {
            emit(event("progress", None));
        }
    }
    emit(BookEvent {
        done: total as i32,
        total: total as i32,
        html: Some(chapter.render(&translated, show)),
        ..ev("done")
    });
}
