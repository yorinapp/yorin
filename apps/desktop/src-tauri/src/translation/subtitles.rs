//! "Translate…" in the player's subtitle menu: one job reads a subtitle file of the playing session, translates it
//! cue by cue from the playing position (then wraps round to the start), and writes it in its own format as a new
//! track "<Language> (translated)". The track is offered as soon as the first minutes are ready (`ready`), the file
//! is rewritten as more cues arrive (`progress`) and offered once more when it is complete (`done`), so the player
//! reloads the finished file. A failure keeps what was translated and says where it stopped ("Translated up to
//! 12:40"), so the track is never presented as complete.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Emitter, State};
use yorin_translate::subtitle_file::cue_start_seconds;
use yorin_translate::{language, ContentKind, Format, SubtitleFile};

use super::{Failure, TranslationState};
use crate::commands::AppError;
use crate::media::commands::{put_session_subtitle, SubtitleOption};
use crate::media::subfiles;
use crate::media::MediaState;

pub const EVENT: &str = "translation://subtitle";
/// Cues per request round.
const CHUNK: usize = 50;
/// The track is offered once this many cues from the playing position are ready (about the first minutes) ...
const READY_CUES: usize = 40;
/// ... or this many seconds of the film are covered.
const READY_SECONDS: f64 = 240.0;

#[derive(Default)]
pub struct SubtitleJobs {
    running: Mutex<HashMap<String, Arc<AtomicBool>>>,
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SubtitleJobArgs {
    pub session_id: String,
    /// The subtitle to translate: a URL the player loads (the loopback proxy's, or the original) or a file path.
    pub source_url: String,
    /// Its name, for the file extension hint.
    pub source_name: String,
    pub source: String,
    pub target: String,
    /// Where the video is now, in seconds: the first cues translated are the ones after it.
    pub start_seconds: f64,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SubtitleEvent {
    pub job_id: String,
    /// `started`, `ready`, `progress`, `done`, `failed` or `cancelled`.
    pub state: String,
    pub done: i32,
    pub total: i32,
    /// "Translated up to" this many seconds from the start (the first cue after the position not yet done).
    pub up_to: f64,
    /// The track to add (`ready`, `done`).
    pub option: Option<SubtitleOption>,
    pub error: Option<Failure>,
}

fn format_of(ext: &str) -> Format {
    match ext {
        "vtt" => Format::Vtt,
        "ass" | "ssa" => Format::Ass,
        _ => Format::Srt,
    }
}

async fn fetch(media: &MediaState, url: &str, name: &str) -> Result<Vec<u8>, String> {
    if url.starts_with("http://") || url.starts_with("https://") {
        let local = url::Url::parse(url)
            .ok()
            .and_then(|u| u.host_str().map(|h| h == "127.0.0.1" || h == "localhost"))
            .unwrap_or(false);
        let req = yorin_net::Request::get(url.to_string());
        let body = if local {
            let net = yorin_net::user::shared().ok_or("No network")?;
            net.send(req).await.map_err(|e| e.to_string())?.body
        } else {
            media.net.send(req).await.map_err(|e| e.to_string())?.body
        };
        let _ = name;
        Ok(body.to_vec())
    } else {
        tokio::fs::read(url).await.map_err(|e| e.to_string())
    }
}

/// Seconds from the video start to the first cue (in `order`'s own walk) that is not translated yet.
fn up_to(starts: &[Option<f64>], done: &[bool], from: usize) -> f64 {
    let n = starts.len();
    for k in 0..n {
        let i = (from + k) % n;
        if !done[i] {
            return starts[i].unwrap_or(0.0);
        }
    }
    starts.iter().flatten().fold(0.0, |a, b| a.max(*b))
}

/// Debug builds only: a playback session with no video, so scripted checks can run the subtitle job without mpv.
#[tauri::command]
#[specta::specta]
pub fn translation_dev_session(media: State<'_, Arc<MediaState>>) -> Result<String, AppError> {
    if !cfg!(debug_assertions) {
        return Err(AppError::Io("a debug-build tool".into()));
    }
    let id = format!("dev-{}", yorin_db::manga::now_ms());
    media.sessions.lock().unwrap_or_else(|e| e.into_inner()).insert(
        id.clone(),
        crate::media::Session {
            media_id: 0,
            episode_id: -1,
            token: String::new(),
            ending_start_ms: None,
            video: None,
            hints: None,
            last_written_ms: 0,
            seen: false,
            torrent: None,
            jellyfin: None,
        },
    );
    Ok(id)
}

#[tauri::command]
#[specta::specta]
pub async fn translation_subtitle_start(
    app: AppHandle,
    tr: State<'_, Arc<TranslationState>>,
    media: State<'_, Arc<MediaState>>,
    jobs: State<'_, Arc<SubtitleJobs>>,
    args: SubtitleJobArgs,
) -> Result<String, AppError> {
    let job_id = format!("tr-{}", yorin_db::manga::now_ms());
    let cancel = Arc::new(AtomicBool::new(false));
    jobs.running
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(job_id.clone(), cancel.clone());
    let (tr, media, jobs2) = (tr.inner().clone(), media.inner().clone(), jobs.inner().clone());
    let out = Out {
        app,
        id: job_id.clone(),
    };
    tauri::async_runtime::spawn(async move {
        out.emit(out.event("started"));
        if let Err(message) = run(&tr, &media, &args, &cancel, &out).await {
            out.emit(SubtitleEvent {
                error: Some(Failure {
                    code: "other".into(),
                    message,
                }),
                ..out.event("failed")
            });
        }
        jobs2.running.lock().unwrap_or_else(|e| e.into_inner()).remove(&out.id);
    });
    Ok(job_id)
}

#[tauri::command]
#[specta::specta]
pub fn translation_subtitle_cancel(jobs: State<'_, Arc<SubtitleJobs>>, job_id: String) {
    if let Some(c) = jobs.running.lock().unwrap_or_else(|e| e.into_inner()).get(&job_id) {
        c.store(true, Ordering::Relaxed);
    }
}

struct Out {
    app: AppHandle,
    id: String,
}

impl Out {
    fn emit(&self, e: SubtitleEvent) {
        let _ = self.app.emit(EVENT, e);
    }
    fn event(&self, state: &str) -> SubtitleEvent {
        SubtitleEvent {
            job_id: self.id.clone(),
            state: state.into(),
            done: 0,
            total: 0,
            up_to: 0.0,
            option: None,
            error: None,
        }
    }
}

async fn run(
    tr: &TranslationState,
    media: &MediaState,
    args: &SubtitleJobArgs,
    cancel: &AtomicBool,
    out: &Out,
) -> Result<(), String> {
    let id = out.id.as_str();
    let bytes = fetch(media, &args.source_url, &args.source_name).await?;
    let prepared = subfiles::prepare(&args.source_name, &bytes)?;
    let format = format_of(prepared.ext);
    let file = SubtitleFile::parse(&prepared.text, format);
    let cues = file.cues();
    if cues.iter().all(|c| c.trim().is_empty()) {
        return Err("This subtitle has no text to translate".into());
    }
    let starts: Vec<Option<f64>> = file.cue_heads().iter().map(|h| cue_start_seconds(h)).collect();
    let n = cues.len();
    // Walk order: from the first cue at or after the position, round to the start.
    let from = starts
        .iter()
        .position(|s| s.is_some_and(|s| s >= args.start_seconds - 2.0))
        .unwrap_or(0);
    let order: Vec<usize> = (0..n).map(|k| (from + k) % n).collect();
    let lang_name = language(&args.target).map_or(args.target.as_str(), |l| l.name);
    let label = format!("{lang_name} (translated)");
    let stem = format!("translated-{id}");
    let mut translated = cues.clone();
    let mut done = vec![false; n];
    let mut ready = false;
    let mut count = 0usize;
    let mut failure;
    for chunk in order.chunks(CHUNK) {
        if cancel.load(Ordering::Relaxed) {
            out.emit(out.event("cancelled"));
            return Ok(());
        }
        let texts: Vec<String> = chunk.iter().map(|&i| cues[i].clone()).collect();
        let got = tr
            .run(ContentKind::Subtitles, format, &args.source, &args.target, texts)
            .await;
        for (&i, r) in chunk.iter().zip(got.results) {
            if let Some(t) = r {
                translated[i] = t;
                done[i] = true;
                count += 1;
            }
        }
        failure = got.error;
        let text = file.write(&translated);
        let up = up_to(&starts, &done, from);
        let covered = starts[order[count.saturating_sub(1).min(n - 1)]].unwrap_or(0.0) - args.start_seconds;
        let progress = |state: &str, option| SubtitleEvent {
            done: count as i32,
            total: n as i32,
            up_to: up,
            option,
            error: failure.as_ref().map(|f| Failure {
                code: f.code.as_str().into(),
                message: f.message.clone(),
            }),
            ..out.event(state)
        };
        let all = count == n;
        let first =
            !ready && count > 0 && (count >= READY_CUES || covered >= READY_SECONDS || all || failure.is_some());
        if first {
            let opt = put_session_subtitle(
                media,
                &args.session_id,
                &stem,
                prepared.ext,
                &text,
                label.clone(),
                Some(args.target.clone()),
            )
            .await
            .map_err(|e| e.to_string())?;
            ready = true;
            out.emit(progress("ready", Some(opt)));
        } else if ready {
            put_session_subtitle(
                media,
                &args.session_id,
                &stem,
                prepared.ext,
                &text,
                label.clone(),
                Some(args.target.clone()),
            )
            .await
            .map_err(|e| e.to_string())?;
            out.emit(progress("progress", None));
        }
        if failure.is_some() {
            out.emit(progress("failed", None));
            return Ok(());
        }
    }
    // Complete: a new file name, so the player loads the finished one.
    let text = file.write(&translated);
    let opt = put_session_subtitle(
        media,
        &args.session_id,
        &format!("{stem}-full"),
        prepared.ext,
        &text,
        label.clone(),
        Some(args.target.clone()),
    )
    .await
    .map_err(|e| e.to_string())?;
    // "Save with downloads": a finished download of this episode keeps the translation, so it plays offline.
    if tr.store.all().subtitles_save_with_downloads {
        let episode = media
            .sessions
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(&args.session_id)
            .map(|s| s.episode_id);
        if let (Some(episode), Some(dl)) = (episode, crate::downloads::shared()) {
            let name = format!("translated-{}.{}", args.target, prepared.ext);
            dl.add_subtitle(episode, &name, &text, &label, Some(args.target.clone()));
        }
    }
    out.emit(SubtitleEvent {
        done: n as i32,
        total: n as i32,
        up_to: up_to(&starts, &done, from),
        option: Some(opt),
        ..out.event("done")
    });
    Ok(())
}
