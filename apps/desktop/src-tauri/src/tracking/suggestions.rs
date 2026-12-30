//! The series page's Suggestions (`docs/suggestions.md`): **From <source>** (keyword searches in the series' own
//! source, through the same search every source browse uses, so extensions, Aidoku, Mihon and Yorin server sources
//! all work) and **Recommended** (AniList, MangaUpdates and MyAnimeList through Jikan, public, no login). The rules
//! (keywords, merging, matching, cache keys and lifetimes) are `yorin_media_core::suggestions`; the providers are
//! `yorin_track::suggestions`. The webview only loads a row once it is visible and expanded.

use std::{collections::HashSet, sync::Arc};

use futures_util::future::join_all;
use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::State;
use yorin_db::{custom_info, manga as db, track as tdb};
use yorin_media_core::suggestions::{
    self as rules, MergedRecommendation, Provider, Row, SourceEntry, MAX_CONCURRENT, MAX_SEARCHES,
};
use yorin_track::{
    model::{now_ms, Kind, TrackerId},
    suggestions::{self as providers, Ids, Request},
};

use super::TrackingState;
use crate::{
    commands::AppError,
    manga::{
        commands::{search_page, MangaCard},
        protocol::img_url,
        MangaState, LOCAL_SOURCE_ID,
    },
};

type Tracking<'a> = State<'a, Arc<TrackingState>>;
type Manga<'a> = State<'a, Arc<MangaState>>;

/// One card of the From <source> row: the source's own entry, opened directly.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceSuggestion {
    pub id: u32,
    pub title: String,
    pub cover: Option<String>,
    pub in_library: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceRow {
    /// False for Local and sources that cannot search: the row is not shown.
    pub supported: bool,
    pub source_name: String,
    pub items: Vec<SourceSuggestion>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ProviderLink {
    /// `anilist`, `mangaupdates` or `myanimelist`.
    pub provider: String,
    pub name: String,
    pub url: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct RecommendedItem {
    pub title: String,
    pub cover: Option<String>,
    /// The providers that recommend it, in the fixed order (`AL`, `MU`, `MAL` marks).
    pub providers: Vec<String>,
    pub links: Vec<ProviderLink>,
    #[serde(default)]
    pub in_library: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct RecommendedRow {
    pub items: Vec<RecommendedItem>,
    /// Display names of the providers that did not answer.
    pub failed: Vec<String>,
}

fn name(p: Provider) -> &'static str {
    match p {
        Provider::AniList => "AniList",
        Provider::MangaUpdates => "MangaUpdates",
        Provider::MyAnimeList => "MyAnimeList",
    }
}

fn item(m: &MergedRecommendation, kind: Kind) -> RecommendedItem {
    RecommendedItem {
        title: m.title.clone(),
        cover: img_url(m.cover.as_deref()),
        providers: m.providers.iter().map(|p| p.key().to_string()).collect(),
        links: m
            .providers
            .iter()
            .filter_map(|p| {
                m.id(*p)
                    .or(if *p == Provider::MyAnimeList { m.mal_id } else { None })
                    .map(|id| ProviderLink {
                        provider: p.key().to_string(),
                        name: name(*p).to_string(),
                        url: providers::provider_url(*p, kind, id),
                    })
            })
            .collect(),
        in_library: false,
    }
}

/// A cached row: a full one lives its row's lifetime, an empty one a day (`rules::ttl`).
fn cache_get<T: for<'de> Deserialize<'de>>(
    state: &TrackingState,
    key: &str,
    row: Row,
    is_empty: impl Fn(&T) -> bool,
) -> Option<T> {
    let read = |empty: bool| {
        tdb::cache_get(&state.conn(), key, rules::ttl(row, empty) * 1000, now_ms())
            .ok()
            .flatten()
            .and_then(|json| serde_json::from_str::<T>(&json).ok())
    };
    read(false).filter(|v| !is_empty(v) || read(true).is_some())
}

fn cache_put<T: Serialize>(state: &TrackingState, key: &str, v: &T) {
    if let Ok(json) = serde_json::to_string(v) {
        let _ = tdb::cache_put(&state.conn(), key, &json, now_ms());
    }
}

fn titles_in_library(state: &MangaState) -> HashSet<String> {
    db::library(&state.conn())
        .map(|l| l.iter().map(|e| rules::normalise(&e.title)).collect())
        .unwrap_or_default()
}

/// **From <source>** for a title: its source's own results for keyword searches, merged and ranked.
#[tauri::command]
#[specta::specta]
pub async fn suggestions_source(
    tracking: Tracking<'_>,
    state: Manga<'_>,
    manga_id: u32,
    force: bool,
) -> Result<SourceRow, AppError> {
    let (row, source_title) = {
        let conn = state.conn();
        let m =
            db::manga(&conn, i64::from(manga_id))?.ok_or_else(|| AppError::NotFound(format!("manga {manga_id}")))?;
        let source_title = custom_info::source_manga(&conn, i64::from(manga_id))?.map(|s| s.title);
        let name = db::source_name(&conn, m.source_id.parse().unwrap_or(-1))?.unwrap_or_else(|| m.source_id.clone());
        (
            (
                m.source_id.parse::<i64>().unwrap_or(-1),
                m.url.clone(),
                m.title.clone(),
                name,
            ),
            source_title,
        )
    };
    let (source, url, title, source_name) = row;
    if source == LOCAL_SOURCE_ID || source < 0 {
        return Ok(SourceRow {
            supported: false,
            source_name,
            items: vec![],
        });
    }
    let key = rules::source_cache_key(&source.to_string(), &url);
    let cards_of = |ids: &[u32]| -> Vec<SourceSuggestion> {
        let conn = state.conn();
        ids.iter()
            .filter_map(|id| db::manga(&conn, i64::from(*id)).ok().flatten())
            .map(|m| SourceSuggestion {
                id: m.id,
                title: m.title,
                cover: MangaState::cover_url(m.id, m.thumbnail_url.as_deref()),
                in_library: m.favorite,
            })
            .collect()
    };
    if !force {
        if let Some(ids) = cache_get::<Vec<u32>>(&tracking, &key, Row::Source, Vec::is_empty) {
            return Ok(SourceRow {
                supported: true,
                source_name,
                items: cards_of(&ids),
            });
        }
    }
    let alts: Vec<String> = source_title.into_iter().filter(|t| t != &title).collect();
    let queries: Vec<String> = rules::keywords(&title, &alts).into_iter().take(MAX_SEARCHES).collect();
    let mut searches: Vec<Option<Vec<MangaCard>>> = vec![];
    for chunk in queries.chunks(MAX_CONCURRENT) {
        let answers = join_all(
            chunk
                .iter()
                .map(|q| search_page(&state, source, 1, q, &serde_json::Value::Null)),
        )
        .await;
        searches.extend(answers.into_iter().map(|a| a.ok().map(|p| p.mangas)));
    }
    if !searches.is_empty() && searches.iter().all(Option::is_none) {
        return Err(AppError::Network(format!("{source_name} didn't answer")));
    }
    let lists: Vec<Vec<MangaCard>> = searches.into_iter().flatten().collect();
    let library: HashSet<String> = lists
        .iter()
        .flatten()
        .filter(|c| c.in_library)
        .map(|c| c.url.clone())
        .collect();
    let entries: Vec<Vec<SourceEntry>> = lists
        .iter()
        .map(|l| {
            l.iter()
                .map(|c| SourceEntry {
                    url: c.url.clone(),
                    title: c.title.clone(),
                })
                .collect()
        })
        .collect();
    let merged = rules::merge_source_results(&SourceEntry { url, title }, &entries, &library);
    let by_url: std::collections::HashMap<&str, &MangaCard> =
        lists.iter().flatten().map(|c| (c.url.as_str(), c)).collect();
    let ids: Vec<u32> = merged
        .iter()
        .filter_map(|m| by_url.get(m.url.as_str()).map(|c| c.id))
        .collect();
    cache_put(&tracking, &key, &ids);
    Ok(SourceRow {
        supported: true,
        source_name,
        items: cards_of(&ids),
    })
}

fn tracked_ids(state: &TrackingState, manga_id: Option<u32>) -> Ids {
    let mut ids = Ids::default();
    let Some(id) = manga_id else { return ids };
    for t in tdb::tracks(&state.conn(), tdb::Owner::Manga, i64::from(id)).unwrap_or_default() {
        if t.remote_id <= 0 {
            continue;
        }
        match t.tracker_id {
            x if x == TrackerId::AniList.id() => ids.anilist = Some(t.remote_id),
            x if x == TrackerId::MyAnimeList.id() => ids.mal = Some(t.remote_id),
            x if x == TrackerId::MangaUpdates.id() => ids.mangaupdates = Some(t.remote_id),
            _ => {}
        }
    }
    ids
}

/// **Recommended** for a manga (`kind` `manga`, with its library id for tracker ids) or an anime (`anime`, by title):
/// AniList, MangaUpdates and MyAnimeList merged; providers that failed are named so the row can offer Retry.
#[tauri::command]
#[specta::specta]
pub async fn suggestions_recommended(
    tracking: Tracking<'_>,
    state: Manga<'_>,
    kind: String,
    manga_id: Option<u32>,
    title: String,
    alt_titles: Vec<String>,
    force: bool,
) -> Result<RecommendedRow, AppError> {
    let kind = if kind == "anime" { Kind::Anime } else { Kind::Manga };
    let known = tracked_ids(&tracking, manga_id);
    let label = providers::kind_key(kind);
    let key = rules::recommended_cache_key(label, known.anilist, known.mal, known.mangaupdates)
        .unwrap_or_else(|| format!("suggestions:rec:{label}:title:{}", rules::normalise(&title)));
    let mark = |mut row: RecommendedRow| {
        let library = titles_in_library(&state);
        for i in &mut row.items {
            i.in_library = library.contains(&rules::normalise(&i.title));
        }
        row
    };
    if !force {
        if let Some(row) = cache_get::<RecommendedRow>(&tracking, &key, Row::Recommended, |r| r.items.is_empty()) {
            return Ok(mark(row));
        }
    }
    let ctx = tracking.ctx();
    let out = providers::recommended(
        &ctx,
        &Request {
            kind,
            title: title.trim(),
            alt_titles: &alt_titles,
            ids: known,
        },
    )
    .await;
    let row = RecommendedRow {
        items: out.items.iter().map(|m| item(m, kind)).collect(),
        failed: out.failed.iter().map(|p| name(*p).to_string()).collect(),
    };
    if out.failed.is_empty() {
        cache_put(&tracking, &key, &row);
    }
    Ok(mark(row))
}
