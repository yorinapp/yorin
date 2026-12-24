//! "Update errors": the titles the last library update could not update (manga with its novels, anime, movies & TV),
//! with their source and why, kept across restarts (`yorin_db::update_errors`). Retrying a title updates it again
//! and drops it from the list when it works.

use std::sync::Arc;

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, Runtime, State};
use yorin_db::{
    manga as mdb,
    update_errors::{self as store, Reason, UpdateError, UpdateLibrary},
};

use crate::{
    commands::AppError,
    manga::{commands::EVENT_LIBRARY_CHANGED, MangaState, LOCAL_SOURCE_ID},
    media::{
        commands::{img_of, refresh_media, source_label, EVENT_MEDIA_CHANGED},
        MediaState,
    },
    novels::{NovelsState, EVENT_NOVELS_CHANGED},
};

/// What one update covers: manga, novels, anime, or movies & TV. Each keeps its own last run.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum UpdateScope {
    Manga,
    Anime,
    Movies,
    Novels,
}

impl UpdateScope {
    pub fn as_str(self) -> &'static str {
        match self {
            UpdateScope::Manga => "manga",
            UpdateScope::Anime => "anime",
            UpdateScope::Movies => "movies",
            UpdateScope::Novels => "novels",
        }
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct UpdateErrors {
    /// When the last update of this scope finished (ms); none when it never ran.
    pub finished_at: Option<f64>,
    pub items: Vec<UpdateError>,
}

/// One failed title to retry.
#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct UpdateTarget {
    pub library: UpdateLibrary,
    pub id: u32,
}

/// How an error sorts into a reason.
pub fn reason_of(err: &AppError) -> Reason {
    let (class, message) = match err {
        AppError::Timeout(m) => ("timeout", m.clone()),
        AppError::Network(m) => ("network", m.clone()),
        AppError::Challenge { host, .. } => ("challenge", host.clone()),
        AppError::Blocked { host, .. } => ("blocked", host.clone()),
        AppError::NotFound(m) => ("notFound", m.clone()),
        AppError::Source(m) => ("source", m.clone()),
        other => ("other", other.to_string()),
    };
    store::classify(class, &message)
}

fn manga_source_name(state: &MangaState, source_id: &str) -> String {
    if source_id == LOCAL_SOURCE_ID.to_string() {
        return "Local".into();
    }
    let id: i64 = source_id.parse().unwrap_or(-1);
    state
        .source_names()
        .into_iter()
        .find(|(i, _)| *i == id)
        .map(|(_, n)| n)
        .unwrap_or_default()
}

/// Notes (or updates) the failure of one title, with what the screen shows for it.
pub fn record<R: Runtime>(app: &AppHandle<R>, scope: UpdateScope, library: UpdateLibrary, id: u32, err: &AppError) {
    let reason = reason_of(err);
    let message = err.to_string();
    let now = mdb::now_ms() as f64;
    let found = match library {
        UpdateLibrary::Manga => app.try_state::<Arc<MangaState>>().and_then(|state| {
            let row = mdb::manga(&state.conn(), id as i64).ok().flatten()?;
            Some((
                row.title.clone(),
                MangaState::cover_url(id, row.thumbnail_url.as_deref()),
                manga_source_name(&state, &row.source_id),
            ))
        }),
        UpdateLibrary::Media => app.try_state::<Arc<MediaState>>().and_then(|state| {
            let row = yorin_db::media::media(&state.conn(), id as i64).ok().flatten()?;
            // The name lookup locks the connection itself: ask after it is released.
            Some((
                row.title.clone(),
                img_of(row.thumbnail_url.as_deref()),
                source_label(&state, row.source_id),
            ))
        }),
        UpdateLibrary::Novel => app.try_state::<Arc<NovelsState>>().and_then(|state| {
            let row = yorin_db::novels::novel(&state.conn(), id as i64).ok().flatten()?;
            Some((
                row.title.clone(),
                NovelsState::cover_url(id as i64, row.cover_url.as_deref()),
                state.source_name(row.source_id).unwrap_or_default(),
            ))
        }),
    };
    let Some((title, cover_url, source_name)) = found else {
        return;
    };
    let entry = UpdateError {
        library,
        id,
        title,
        cover_url,
        source_name,
        reason,
        message,
        at: now,
    };
    if let Some(state) = app.try_state::<Arc<MangaState>>() {
        let _ = store::record(&state.conn(), scope.as_str(), &entry);
    }
}

/// An update of this scope starts: the last run's failures are gone.
pub fn begin<R: Runtime>(app: &AppHandle<R>, scope: UpdateScope) {
    if let Some(state) = app.try_state::<Arc<MangaState>>() {
        let _ = store::begin(&state.conn(), scope.as_str());
    }
}

pub fn finish<R: Runtime>(app: &AppHandle<R>, scope: UpdateScope) {
    if let Some(state) = app.try_state::<Arc<MangaState>>() {
        let _ = store::finish(&state.conn(), scope.as_str(), mdb::now_ms());
    }
    let _ = app.emit(EVENT_UPDATE_ERRORS, scope.as_str());
}

pub const EVENT_UPDATE_ERRORS: &str = "update-errors-changed";

fn read(state: &MangaState, scope: UpdateScope) -> Result<UpdateErrors, AppError> {
    let conn = state.conn();
    Ok(UpdateErrors {
        finished_at: store::finished_at(&conn, scope.as_str())?.map(|v| v as f64),
        items: store::list(&conn, scope.as_str())?,
    })
}

/// The failures of a scope's last update.
#[tauri::command]
#[specta::specta]
pub async fn update_errors_list(
    state: State<'_, Arc<MangaState>>,
    scope: UpdateScope,
) -> Result<UpdateErrors, AppError> {
    read(&state, scope)
}

/// An anime or movies & TV update starts (the manga one starts in `library_update_start`).
#[tauri::command]
#[specta::specta]
pub async fn update_errors_begin<R: Runtime>(app: AppHandle<R>, scope: UpdateScope) -> Result<(), AppError> {
    begin(&app, scope);
    Ok(())
}

/// The update of a scope is over.
#[tauri::command]
#[specta::specta]
pub async fn update_errors_finish<R: Runtime>(app: AppHandle<R>, scope: UpdateScope) -> Result<(), AppError> {
    finish(&app, scope);
    Ok(())
}

/// Updates one media title as part of a scope's update: a failure is noted for the screen, a success clears it.
#[tauri::command]
#[specta::specta]
pub async fn media_update_title<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<MediaState>>,
    scope: UpdateScope,
    id: u32,
) -> Result<u32, AppError> {
    match refresh_media(&state, id as i64).await {
        Ok(added) => {
            if let Some(m) = app.try_state::<Arc<MangaState>>() {
                let _ = store::clear(&m.conn(), scope.as_str(), UpdateLibrary::Media, id);
            }
            let _ = app.emit(EVENT_MEDIA_CHANGED, ());
            Ok(added as u32)
        }
        Err(err) => {
            record(&app, scope, UpdateLibrary::Media, id, &err);
            Err(err)
        }
    }
}

/// Updates these titles again (the screen's Retry and Retry all). The ones that work leave the list; the others stay
/// with their new reason. Returns the list as it is after.
#[tauri::command]
#[specta::specta]
pub async fn update_errors_retry<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<MangaState>>,
    scope: UpdateScope,
    targets: Vec<UpdateTarget>,
) -> Result<UpdateErrors, AppError> {
    let details = app
        .try_state::<Arc<crate::prefs::Prefs>>()
        .map(|p| p.get().library_update.refresh_metadata)
        .unwrap_or_default();
    for t in targets {
        let result: Result<(), AppError> = match t.library {
            UpdateLibrary::Manga => crate::manga::commands::refresh(&state, t.id, details, false)
                .await
                .map(|_| ()),
            UpdateLibrary::Media => match app.try_state::<Arc<MediaState>>() {
                Some(media) => refresh_media(&media, t.id as i64).await.map(|_| ()),
                None => Ok(()),
            },
            UpdateLibrary::Novel => match app.try_state::<Arc<NovelsState>>() {
                Some(novels) => novels.update_one(t.id as i64).await.map(|_| ()),
                None => Ok(()),
            },
        };
        match result {
            Ok(()) => {
                let _ = store::clear(&state.conn(), scope.as_str(), t.library, t.id);
            }
            Err(err) => record(&app, scope, t.library, t.id, &err),
        }
    }
    let _ = app.emit(EVENT_LIBRARY_CHANGED, ());
    let _ = app.emit(EVENT_MEDIA_CHANGED, ());
    let _ = app.emit(EVENT_NOVELS_CHANGED, ());
    let _ = app.emit(EVENT_UPDATE_ERRORS, scope.as_str());
    read(&state, scope)
}
