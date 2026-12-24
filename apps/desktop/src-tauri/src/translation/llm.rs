//! On-device AI models (Gemma 3, Qwen 3 as GGUF files, run by llama.cpp in `yorin-llm`): the list with its state,
//! download (resumable, checked), delete, and the chat the translation engine sends them. The files live in
//! `<app data>/translation-ai-models/`; the catalogue is `contracts/fixtures/translation/device-models.json`.

use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Emitter, State};
use yorin_llm::download::{self, Body, BoxFuture, DownloadError, Downloads, Opened, Source};
use yorin_llm::runtime::Runtime;
use yorin_llm::Model;

use super::TranslationState;
use crate::commands::AppError;

pub const EVENT_PROGRESS: &str = "translation://ai-progress";
/// A model nobody asked anything for this long is freed (they hold 1 to 2 GB).
const IDLE_UNLOAD: Duration = Duration::from_secs(120);

/// The loaded model and the downloads, shared by the commands and the engine.
pub struct LlmState {
    pub runtime: Arc<Runtime>,
    pub downloads: Downloads,
    /// Set while a model is being deleted: a running chat stops, so the file is released.
    chat_cancel: AtomicBool,
    dir: PathBuf,
}

impl LlmState {
    pub fn new(data: &std::path::Path) -> Arc<Self> {
        let s = Arc::new(Self {
            runtime: Arc::new(Runtime::new()),
            downloads: Downloads::default(),
            chat_cancel: AtomicBool::new(false),
            dir: data.join("translation-ai-models"),
        });
        // Free the model when it has been idle; a weak handle so the loop ends with the app.
        let weak = Arc::downgrade(&s);
        std::thread::spawn(move || loop {
            std::thread::sleep(Duration::from_secs(15));
            let Some(s) = weak.upgrade() else { return };
            s.runtime.unload_if_idle(IDLE_UNLOAD);
        });
        s
    }

    pub fn path_of(&self, m: &Model) -> Option<PathBuf> {
        download::installed(&self.dir, m)
    }

    /// One chat with the downloaded model `id`, off the async runtime's threads.
    pub async fn chat(self: &Arc<Self>, id: &str, turns: Vec<(String, String)>) -> Result<String, String> {
        let m = yorin_llm::find(id).ok_or("Unknown model")?;
        let path = self.path_of(&m).ok_or("This model is not downloaded")?;
        let rt = self.runtime.clone();
        let this = self.clone();
        let started = Instant::now();
        let last = turns.last().map(|t| t.1.clone()).unwrap_or_default();
        let out = tokio::task::spawn_blocking(move || {
            let turns: Vec<(&str, &str)> = turns.iter().map(|(r, t)| (r.as_str(), t.as_str())).collect();
            let opts = yorin_llm::runtime::ChatOpts::line(yorin_translate::small::max_tokens(&last));
            rt.chat_turns(&m, &path, &turns, &opts, &this.chat_cancel)
        })
        .await
        .map_err(|e| e.to_string())?;
        tracing::debug!("on-device chat took {:?}", started.elapsed());
        out
    }
}

fn total_memory() -> u64 {
    static MEM: OnceLock<u64> = OnceLock::new();
    *MEM.get_or_init(yorin_llm::sys::total_memory)
}

/// `0` (unknown) never blocks.
fn supported(m: &Model) -> bool {
    let mem = total_memory();
    mem == 0 || m.supported(mem)
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AiModel {
    pub id: String,
    pub name: String,
    pub blurb: String,
    pub bytes: f64,
    pub licence: String,
    pub min_memory_gb: f64,
    /// `notDownloaded`, `downloading`, `downloaded` or `unsupported`.
    pub state: String,
    pub done: f64,
    pub total: f64,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AiProgress {
    pub id: String,
    pub done: f64,
    pub total: f64,
}

fn describe(llm: &LlmState, m: &Model) -> AiModel {
    let (state, done, total) = if let Some((d, t)) = llm.downloads.get(&m.id) {
        ("downloading", d, t)
    } else if llm.path_of(m).is_some() {
        ("downloaded", m.bytes, m.bytes)
    } else if !supported(m) {
        ("unsupported", 0, m.bytes)
    } else {
        ("notDownloaded", 0, m.bytes)
    };
    AiModel {
        id: m.id.clone(),
        name: m.name.clone(),
        blurb: m.blurb.clone(),
        bytes: m.bytes as f64,
        licence: m.licence.clone(),
        min_memory_gb: m.min_memory_gb as f64,
        state: state.into(),
        done: done as f64,
        total: total as f64,
    }
}

#[tauri::command]
#[specta::specta]
pub fn translation_ai_models(state: State<'_, Arc<TranslationState>>) -> Vec<AiModel> {
    yorin_llm::models().iter().map(|m| describe(&state.llm, m)).collect()
}

/// HTTP for the download: the app's own client, with `Range` for a resume.
struct NetSource(Arc<yorin_net::user::UserNet>);

struct NetBody(yorin_net::Streaming);

impl Body for NetBody {
    fn next(&mut self) -> BoxFuture<'_, Result<Option<Vec<u8>>, String>> {
        Box::pin(async move {
            self.0
                .chunk()
                .await
                .map(|c| c.map(|b| b.to_vec()))
                .map_err(|e| e.to_string())
        })
    }
}

impl Source for NetSource {
    fn open<'a>(&'a self, url: &'a str, offset: u64) -> BoxFuture<'a, Result<Opened, String>> {
        Box::pin(async move {
            let mut req = yorin_net::Request::get(url);
            if offset > 0 {
                req = req.header("Range", &format!("bytes={offset}-"));
            }
            req.timeout = Some(Duration::from_secs(60));
            let s = self.0.open(req).await.map_err(|e| e.to_string())?;
            Ok(Opened {
                status: s.status,
                body: Box::new(NetBody(s)),
            })
        })
    }
}

fn failure(e: DownloadError) -> AppError {
    match e {
        DownloadError::Network(m) => AppError::Network(format!("The download stopped: {m}")),
        DownloadError::Status(s) => AppError::Network(format!("The model server answered {s}.")),
        DownloadError::Integrity => {
            AppError::Integrity("The downloaded model did not match its checksum and was deleted. Try again.".into())
        }
        DownloadError::NoSpace => AppError::Io("Not enough space".into()),
        DownloadError::Io(m) => AppError::Io(m),
        DownloadError::Cancelled => AppError::Io("Cancelled".into()),
    }
}

#[tauri::command]
#[specta::specta]
pub async fn translation_ai_download(
    app: AppHandle,
    state: State<'_, Arc<TranslationState>>,
    id: String,
) -> Result<(), AppError> {
    let m = yorin_llm::find(&id).ok_or_else(|| AppError::NotFound("Unknown model".into()))?;
    if !supported(&m) {
        return Err(AppError::Settings(
            "This computer doesn't have enough memory for this model.".into(),
        ));
    }
    let llm = state.llm.clone();
    let Some(cancel) = llm.downloads.begin(&id, m.bytes) else {
        return Ok(());
    };
    let net = yorin_net::user::shared().ok_or_else(|| {
        llm.downloads.finish(&id);
        AppError::Network("No network".into())
    })?;
    let emit = |done: u64, total: u64| {
        llm.downloads.progress(&id, done, total);
        let _ = app.emit(
            EVENT_PROGRESS,
            AiProgress {
                id: id.clone(),
                done: done as f64,
                total: total as f64,
            },
        );
    };
    // Progress events at most 10 times a second.
    let mut last = Instant::now() - Duration::from_secs(1);
    let result = download::download(&m, &llm.dir, &NetSource(net), &cancel, |done, total| {
        if done == total || last.elapsed() >= Duration::from_millis(100) {
            last = Instant::now();
            emit(done, total);
        }
    })
    .await;
    llm.downloads.finish(&id);
    match result {
        Ok(_) => Ok(()),
        Err(DownloadError::Cancelled) => Ok(()),
        Err(e) => Err(failure(e)),
    }
}

#[tauri::command]
#[specta::specta]
pub fn translation_ai_cancel(state: State<'_, Arc<TranslationState>>, id: String) {
    state.llm.downloads.cancel(&id);
}

/// Deletes the file. When it is the model in use, the setting falls back to the system engine (`""`). A running
/// chat is told to stop and the model is freed first (on Windows the file stays mapped until then); when the file
/// still cannot be removed this is an error, never a silent success.
#[tauri::command]
#[specta::specta]
pub async fn translation_ai_delete(
    app: AppHandle,
    state: State<'_, Arc<TranslationState>>,
    id: String,
) -> Result<(), AppError> {
    let m = yorin_llm::find(&id).ok_or_else(|| AppError::NotFound("Unknown model".into()))?;
    state.llm.downloads.cancel(&id);
    let llm = state.llm.clone();
    let removed = tokio::task::spawn_blocking(move || {
        llm.chat_cancel.store(true, std::sync::atomic::Ordering::Relaxed);
        let freed = llm.runtime.unload_wait(Duration::from_secs(10));
        let removed = freed.then(|| download::remove(&llm.dir, &m));
        llm.chat_cancel.store(false, std::sync::atomic::Ordering::Relaxed);
        removed
    })
    .await
    .map_err(|e| AppError::Io(e.to_string()))?;
    match removed {
        Some(Ok(())) => {}
        Some(Err(e)) => {
            tracing::warn!("deleting the model {id} failed: {e}");
            return Err(AppError::Io("Close the translation and try again.".into()));
        }
        None => return Err(AppError::Io("Close the translation and try again.".into())),
    }
    let mut s = state.store.all();
    if s.device_model == id {
        s.device_model = String::new();
        state.store.set_all(&s);
        let _ = app.emit("translation-settings-changed", ());
    }
    Ok(())
}
