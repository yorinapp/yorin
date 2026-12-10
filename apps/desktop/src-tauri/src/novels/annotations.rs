//! Novel annotations over IPC: bookmarks with a location, highlights and notes (`docs/NOVELS_PLAN.md`, "Annotations";
//! `yorin_db::novel_annotations`). Row ids cross as `u32`, times as ms since the epoch, as in `commands.rs`.

use std::sync::Arc;

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::State;
use yorin_db::{
    manga::now_ms,
    novel_annotations::{self as db, AnnotationInput, AnnotationKind, AnnotationRow},
};

use super::NovelsState;
use crate::commands::AppError;

type St<'a> = State<'a, Arc<NovelsState>>;

/// A bookmark with a location or a highlight, with its note.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelAnnotation {
    pub id: u32,
    pub novel_id: u32,
    pub chapter_url: String,
    /// The reader's locator JSON.
    pub locator: String,
    pub kind: AnnotationKind,
    /// 0 to 3, an index into the reader's highlight palette.
    pub color: u32,
    /// The quoted text (at most 1000 characters).
    pub text: String,
    pub note: String,
    pub created_at: f64,
    pub updated_at: f64,
}

/// What the reader saves. With `id` that row is updated; without it the annotation upserts on
/// (novel, chapter, locator, kind).
#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelAnnotationSave {
    pub id: Option<u32>,
    pub novel_id: u32,
    pub chapter_url: String,
    pub locator: String,
    pub kind: AnnotationKind,
    pub color: u32,
    pub text: String,
    pub note: String,
}

fn dto(a: AnnotationRow) -> NovelAnnotation {
    NovelAnnotation {
        id: a.id as u32,
        novel_id: a.novel_id as u32,
        chapter_url: a.chapter_url,
        locator: a.locator,
        kind: a.kind,
        color: a.color as u32,
        text: a.text,
        note: a.note,
        created_at: a.created_at as f64,
        updated_at: a.updated_at as f64,
    }
}

/// A novel's annotations, oldest first; `chapter_url` narrows them to one chapter.
#[tauri::command]
#[specta::specta]
pub async fn novel_annotations(
    state: St<'_>,
    novel_id: u32,
    chapter_url: Option<String>,
) -> Result<Vec<NovelAnnotation>, AppError> {
    Ok(db::list(&state.conn(), i64::from(novel_id), chapter_url.as_deref())?
        .into_iter()
        .map(dto)
        .collect())
}

/// Adds or updates an annotation and returns it as stored.
#[tauri::command]
#[specta::specta]
pub async fn novel_annotation_save(
    state: St<'_>,
    annotation: NovelAnnotationSave,
) -> Result<NovelAnnotation, AppError> {
    let input = AnnotationInput {
        id: annotation.id.map(i64::from),
        novel_id: i64::from(annotation.novel_id),
        chapter_url: annotation.chapter_url,
        locator: annotation.locator,
        kind: annotation.kind,
        color: i64::from(annotation.color),
        text: annotation.text,
        note: annotation.note,
    };
    Ok(dto(db::save(&state.conn(), &input, now_ms())?))
}

#[tauri::command]
#[specta::specta]
pub async fn novel_annotation_delete(state: St<'_>, id: u32) -> Result<(), AppError> {
    db::delete(&state.conn(), i64::from(id))?;
    Ok(())
}
