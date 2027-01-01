//! The series page's Suggestions (`docs/suggestions.md`): **From <source>** (keyword searches in the series' own
//! source, through the same search every source browse uses, so extensions, Aidoku, Mihon and Yorin server sources
//! all work) and **Recommended** (AniList, MangaUpdates and MyAnimeList through Jikan, public, no login). The rules
//! (keywords, merging, matching, cache keys and lifetimes) are `yorin_media_core::suggestions`; the providers are
//! `yorin_track::suggestions`. The webview only loads a row once it is visible and expanded.

use std::{
    collections::{HashMap, HashSet},
    sync::{Arc, LazyLock, Mutex},
};

use futures_util::future::join_all;
use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::State;
use yorin_db::{custom_info, manga as db, track as tdb};
use yorin_media_core::suggestions::{
    self as rules, FullSearch, MergedRecommendation, Provider, Row, SourceEntry, FULL_CAP, MAX_CONCURRENT,
    MAX_SEARCHES, ROW_CAP,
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

/// The full From <source> list so far (the **Suggestions** page).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceList {
    /// False for Local and sources that cannot search.
    pub supported: bool,
    pub source_name: String,
    pub items: Vec<SourceSuggestion>,
    /// There are further pages to ask for.
    pub more: bool,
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

/// What the From <source> searches of one title need.
struct Series {
    source: i64,
    source_name: String,
    url: String,
    title: String,
    queries: Vec<String>,
}

fn series(state: &MangaState, manga_id: u32) -> Result<Series, AppError> {
    let conn = state.conn();
    let m = db::manga(&conn, i64::from(manga_id))?.ok_or_else(|| AppError::NotFound(format!("manga {manga_id}")))?;
    let source_title = custom_info::source_manga(&conn, i64::from(manga_id))?.map(|s| s.title);
    let source_name = db::source_name(&conn, m.source_id.parse().unwrap_or(-1))?.unwrap_or_else(|| m.source_id.clone());
    let alts: Vec<String> = source_title.into_iter().filter(|t| t != &m.title).collect();
    Ok(Series {
        source: m.source_id.parse().unwrap_or(-1),
        source_name,
        queries: rules::keywords(&m.title, &alts)
            .into_iter()
            .take(MAX_SEARCHES)
            .collect(),
        url: m.url,
        title: m.title,
    })
}

impl Series {
    fn supported(&self) -> bool {
        self.source != LOCAL_SOURCE_ID && self.source >= 0
    }
}

/// One page of several keyword searches, [`MAX_CONCURRENT`] at a time; `None` for a search that failed.
async fn search_round(
    state: &MangaState,
    source: i64,
    page: u32,
    queries: &[(usize, String)],
) -> Vec<(usize, Option<Vec<MangaCard>>)> {
    let mut out = vec![];
    for chunk in queries.chunks(MAX_CONCURRENT) {
        out.extend(
            join_all(chunk.iter().map(|(i, q)| async move {
                let answer = search_page(state, source, page, q, &serde_json::Value::Null).await;
                (*i, answer.ok().map(|p| p.mangas))
            }))
            .await,
        );
    }
    out
}

fn entries(cards: &[MangaCard]) -> Vec<SourceEntry> {
    cards
        .iter()
        .map(|c| SourceEntry {
            url: c.url.clone(),
            title: c.title.clone(),
        })
        .collect()
}

/// The merged titles' stored ids, best first.
fn merged_ids(series: &Series, lists: &[Vec<SourceEntry>], ids: &HashMap<String, u32>, cap: usize) -> Vec<u32> {
    let own = SourceEntry {
        url: series.url.clone(),
        title: series.title.clone(),
    };
    rules::merge_source_results(&own, lists, &HashSet::new(), cap)
        .iter()
        .filter_map(|m| ids.get(&m.url).copied())
        .collect()
}

fn cards_of(state: &MangaState, ids: &[u32]) -> Vec<SourceSuggestion> {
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
    let series = series(&state, manga_id)?;
    let row = |items| SourceRow {
        supported: series.supported(),
        source_name: series.source_name.clone(),
        items,
    };
    if !series.supported() {
        return Ok(row(vec![]));
    }
    let key = rules::source_cache_key(&series.source.to_string(), &series.url);
    if !force {
        if let Some(ids) = cache_get::<Vec<u32>>(&tracking, &key, Row::Source, Vec::is_empty) {
            return Ok(row(cards_of(&state, &ids)));
        }
    }
    let queries: Vec<(usize, String)> = series.queries.iter().cloned().enumerate().collect();
    let searches = search_round(&state, series.source, 1, &queries).await;
    if !searches.is_empty() && searches.iter().all(|(_, a)| a.is_none()) {
        return Err(AppError::Network(format!("{} didn't answer", series.source_name)));
    }
    let lists: Vec<Vec<MangaCard>> = searches.into_iter().filter_map(|(_, a)| a).collect();
    let by_url: HashMap<String, u32> = lists.iter().flatten().map(|c| (c.url.clone(), c.id)).collect();
    let lists: Vec<Vec<SourceEntry>> = lists.iter().map(|l| entries(l)).collect();
    let ids = merged_ids(&series, &lists, &by_url, ROW_CAP);
    cache_put(&tracking, &key, &ids);
    Ok(row(cards_of(&state, &ids)))
}

/// A full list being paged through; kept in memory so coming back to the page shows it as it was.
struct FullSession {
    search: FullSearch,
    ids: HashMap<String, u32>,
    started: i64,
}

type Session = Arc<tokio::sync::Mutex<Option<FullSession>>>;

/// Open full lists by source cache key; forgotten all at once past [`SESSIONS_KEPT`].
static SESSIONS: LazyLock<Mutex<HashMap<String, Session>>> = LazyLock::new(Default::default);
const SESSIONS_KEPT: usize = 8;

fn session(key: String) -> Session {
    let mut all = SESSIONS.lock().unwrap_or_else(|e| e.into_inner());
    if all.len() >= SESSIONS_KEPT && !all.contains_key(&key) {
        all.clear();
    }
    all.entry(key).or_default().clone()
}

/// The full From <source> list: the first page of every keyword query, then with `more` each next page (up to
/// `FULL_PAGES` per query), merged by the row's rule, up to `FULL_CAP` titles. `force` starts over.
#[tauri::command]
#[specta::specta]
pub async fn suggestions_source_full(
    state: Manga<'_>,
    manga_id: u32,
    more: bool,
    force: bool,
) -> Result<SourceList, AppError> {
    let series = series(&state, manga_id)?;
    if !series.supported() {
        return Ok(SourceList {
            supported: false,
            source_name: series.source_name,
            items: vec![],
            more: false,
        });
    }
    let session = session(rules::source_cache_key(&series.source.to_string(), &series.url));
    let mut slot = session.lock().await;
    let stale = slot.as_ref().is_some_and(|s| {
        let found = !s.ids.is_empty();
        !rules::is_fresh(s.started / 1000, now_ms() / 1000, rules::ttl(Row::Source, !found))
    });
    if force || stale {
        *slot = None;
    }
    let first = slot.is_none();
    let current = slot.get_or_insert_with(|| FullSession {
        search: FullSearch::new(series.queries.clone()),
        ids: HashMap::new(),
        started: now_ms(),
    });
    if first || more {
        if let Some((page, queries)) = current.search.next_page() {
            let answers = search_round(&state, series.source, page, &queries).await;
            for card in answers.iter().filter_map(|(_, a)| a.as_ref()).flatten() {
                current.ids.insert(card.url.clone(), card.id);
            }
            let answers = answers
                .into_iter()
                .map(|(i, a)| (i, a.map(|cards| entries(&cards))))
                .collect();
            if !current.search.add_page(answers) {
                if first {
                    *slot = None;
                }
                return Err(AppError::Network(format!("{} didn't answer", series.source_name)));
            }
        }
    }
    let ids = merged_ids(&series, current.search.lists(), &current.ids, FULL_CAP);
    let more = ids.len() < FULL_CAP && current.search.next_page().is_some();
    Ok(SourceList {
        supported: true,
        items: cards_of(&state, &ids),
        source_name: series.source_name,
        more,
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
    // The stored list is the full one; entries from before, cut to the row's 20, are left to expire.
    let key = format!("{key}:full");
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
