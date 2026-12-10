//! The reader font the user imports (`yorin_novel::font`): kept under the app's data folder, never in a backup.
//! The webview gets the bytes as a data URL for the reader's `fontFaces` (the reader's frame allows only its own
//! scheme and `data:` fonts).

use std::path::PathBuf;

use base64::Engine;
use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Manager, Runtime};

use crate::commands::AppError;

fn dir<R: Runtime>(app: &AppHandle<R>) -> Result<PathBuf, AppError> {
    app.path()
        .app_data_dir()
        .map(|d| d.join("novel-fonts"))
        .map_err(|e| AppError::Io(e.to_string()))
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelFontData {
    /// `data:font/ttf;base64,…`
    pub url: String,
}

/// Keeps the picked file as the custom font; returns its family name (the file's name).
#[tauri::command]
#[specta::specta]
pub async fn novel_font_import<R: Runtime>(app: AppHandle<R>, path: String) -> Result<String, AppError> {
    let dir = dir(&app)?;
    tokio::task::spawn_blocking(move || yorin_novel::font::import(std::path::Path::new(&path), &dir))
        .await
        .map_err(|e| AppError::Io(e.to_string()))?
        .map(|i| i.family)
        .map_err(|e| AppError::Io(e.to_string()))
}

/// The imported font as a data URL; none when there is none.
#[tauri::command]
#[specta::specta]
pub async fn novel_font_load<R: Runtime>(app: AppHandle<R>) -> Result<Option<NovelFontData>, AppError> {
    let dir = dir(&app)?;
    tokio::task::spawn_blocking(move || {
        yorin_novel::font::load(&dir).map(|(mime, bytes)| NovelFontData {
            url: format!(
                "data:{mime};base64,{}",
                base64::engine::general_purpose::STANDARD.encode(bytes)
            ),
        })
    })
    .await
    .map_err(|e| AppError::Io(e.to_string()))
}

#[tauri::command]
#[specta::specta]
pub async fn novel_font_clear<R: Runtime>(app: AppHandle<R>) -> Result<(), AppError> {
    let dir = dir(&app)?;
    yorin_novel::font::clear(&dir).map_err(|e| AppError::Io(e.to_string()))
}
