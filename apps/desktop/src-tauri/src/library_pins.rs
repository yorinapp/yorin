//! Pin to top for the manga, media and novel libraries (`contracts/fixtures/library/README.md`). The pin time is the
//! sync clock (device time plus the server offset), so the newest pin wins on every device; the libraries sort with
//! `src/lib/library/pins.ts`.

use std::sync::Arc;

use serde::Deserialize;
use specta::Type;
use tauri::{AppHandle, Emitter, Runtime, State};
use yorin_db::library_pins::{self, PinKind};

use crate::{
    commands::AppError,
    manga::{commands::EVENT_LIBRARY_CHANGED, MangaState},
    media::commands::EVENT_MEDIA_CHANGED,
    novels::EVENT_NOVELS_CHANGED,
};

/// Which library the titles are in.
#[derive(Debug, Clone, Copy, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum PinLibrary {
    Manga,
    Media,
    Novel,
}

impl PinLibrary {
    fn kind(self) -> PinKind {
        match self {
            PinLibrary::Manga => PinKind::Manga,
            PinLibrary::Media => PinKind::Media,
            PinLibrary::Novel => PinKind::Novel,
        }
    }

    fn event(self) -> &'static str {
        match self {
            PinLibrary::Manga => EVENT_LIBRARY_CHANGED,
            PinLibrary::Media => EVENT_MEDIA_CHANGED,
            PinLibrary::Novel => EVENT_NOVELS_CHANGED,
        }
    }
}

/// Pins library titles to the top (all at the same sync-clock time) or unpins them. Titles outside the library are
/// ignored. Returns the pin time written (0 when unpinning).
#[tauri::command]
#[specta::specta]
pub async fn library_set_pinned<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<MangaState>>,
    library: PinLibrary,
    ids: Vec<u32>,
    pinned: bool,
) -> Result<f64, AppError> {
    let ids: Vec<i64> = ids.into_iter().map(i64::from).collect();
    let at = {
        let conn = state.conn();
        let at = yorin_account::store::sync_clock_ms(&conn).unwrap_or_else(|_| yorin_db::manga::now_ms());
        library_pins::set_pinned(&conn, library.kind(), &ids, pinned, at)?;
        if pinned {
            at
        } else {
            0
        }
    };
    let _ = app.emit(library.event(), ());
    crate::account::nudge(&app);
    Ok(at as f64)
}
