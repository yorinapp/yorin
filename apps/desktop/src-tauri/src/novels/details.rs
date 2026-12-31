//! Details from catalogs for a novel's title page (`docs/NOVELS_PLAN.md`, "Details from catalogs"; the rules are
//! `yorin_novel::details`, pinned by `contracts/fixtures/novels/details/`).
//!
//! The link lives in `novel_external_id` (provider `details`); the details in a file cache
//! `<cache>/novels/details/<novel id>.json` that no backup holds. Requests are the guarded client with a generic
//! user-agent and no cookies (never a plugin's session); AniList goes through the tracker's public query. The page
//! opens at most one search per catalog when nothing is cached, and nothing while the cache is fresh.

use std::{
    path::PathBuf,
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

use serde::Serialize;
use serde_json::json;
use specta::Type;
use tauri::State;
use yorin_db::novels::{self as db, NovelKind, NovelRow};
use yorin_novel::details::{self as d, CacheEntry, Catalog, Details, Freshness, Link, LinkState, Query};

use super::{books::get_json, NovelsState};
use crate::{commands::AppError, manga::protocol::img_url, tracking::TrackingState};

type St<'a> = State<'a, Arc<NovelsState>>;
type Tracking<'a> = State<'a, Arc<TrackingState>>;

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelDetailsSeries {
    pub name: String,
    pub position: Option<f64>,
}

/// What a catalog knows about the work, as the page shows it.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelDetails {
    /// `openlibrary`, `googlebooks` or `anilist`.
    pub catalog: String,
    /// "Open Library", "Google Books", "AniList".
    pub catalog_name: String,
    pub id: String,
    pub title: String,
    pub authors: Vec<String>,
    #[specta(type = Option<f64>)]
    pub year: Option<i64>,
    /// Through the app's image route.
    pub cover_url: Option<String>,
    pub description: Option<String>,
    pub genres: Vec<String>,
    /// 0 to 5.
    pub rating: Option<f64>,
    #[specta(type = Option<f64>)]
    pub rating_count: Option<i64>,
    #[specta(type = Option<f64>)]
    pub pages: Option<i64>,
    pub publisher: Option<String>,
    pub series: Option<NovelDetailsSeries>,
    pub isbn: Option<String>,
    pub link_url: Option<String>,
}

impl From<Details> for NovelDetails {
    fn from(x: Details) -> Self {
        Self {
            catalog: x.catalog.key().into(),
            catalog_name: x.catalog.label().into(),
            id: x.id,
            title: x.title,
            authors: x.authors,
            year: x.year,
            cover_url: img_url(x.cover_url.as_deref()),
            description: x.description,
            genres: x.genres,
            rating: x.rating,
            rating_count: x.rating_count,
            pages: x.pages,
            publisher: x.publisher,
            series: x.series.map(|s| NovelDetailsSeries {
                name: s.name,
                position: s.position,
            }),
            isbn: x.isbn,
            link_url: x.link_url,
        }
    }
}

/// `linked` (details shown), `none` (nothing matched well enough: "Find details"), `unlinked` (the user unlinked) or
/// `error` (the catalog did not answer: a quiet retry).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelDetailsView {
    pub status: String,
    /// The link was chosen by the user (never auto-replaced).
    pub manual: bool,
    pub details: Option<NovelDetails>,
    /// Cached longer than the TTL: refresh in the background (`novel_details_refresh`).
    pub stale: bool,
    pub message: Option<String>,
}

impl NovelDetailsView {
    fn of(status: &str) -> Self {
        Self {
            status: status.into(),
            manual: false,
            details: None,
            stale: false,
            message: None,
        }
    }
    fn linked(details: Details, manual: bool, stale: bool) -> Self {
        Self {
            manual,
            details: Some(details.into()),
            stale,
            ..Self::of("linked")
        }
    }
    fn error(e: &AppError) -> Self {
        Self {
            message: Some(e.to_string()),
            ..Self::of("error")
        }
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelDetailsResults {
    /// Best match for the entry first.
    pub results: Vec<NovelDetails>,
    pub failed: Vec<String>,
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |t| t.as_millis() as i64)
}

fn row_of(state: &NovelsState, id: i64) -> Result<NovelRow, AppError> {
    let conn = state.conn();
    db::novel(&conn, id)?.ok_or_else(|| AppError::NotFound("This novel is not in the library database.".into()))
}

fn is_book(row: &NovelRow) -> bool {
    row.kind == NovelKind::Book || row.url.starts_with("sha256:")
}

/// Which catalogs to ask.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Group {
    /// Open Library and Google Books.
    Books,
    AniList,
    /// Both (the "Find details" search: the user names what they look for).
    All,
}

/// The catalogs tried first for an entry: the book catalogs for books and for novels of sources that offer book
/// files (a catalogue of books, whatever the user's kind tag says), AniList for the rest.
fn first_group(state: &NovelsState, row: &NovelRow) -> Group {
    let book_source = state
        .manager
        .get(row.source_id)
        .is_some_and(|p| p.engine.describe.book_files == Some(true));
    if is_book(row) || book_source {
        Group::Books
    } else {
        Group::AniList
    }
}

fn other(group: Group) -> Group {
    match group {
        Group::Books => Group::AniList,
        _ => Group::Books,
    }
}

fn query_of(row: &NovelRow) -> Query {
    Query {
        title: row.title.clone(),
        author: row.author.clone().filter(|a| !a.trim().is_empty()),
        year: None,
    }
}

fn link_of(state: &NovelsState, id: i64) -> Result<LinkState, AppError> {
    let conn = state.conn();
    let ids = db::external_ids(&conn, id)?;
    Ok(d::parse_link(
        ids.iter().find(|(p, _)| p == d::LINK_PROVIDER).map(|(_, v)| v.as_str()),
    ))
}

fn write_link(state: &NovelsState, id: i64, link: &LinkState) -> Result<(), AppError> {
    let conn = state.conn();
    db::set_external_ids(&conn, id, &[(d::LINK_PROVIDER, d::format_link(link).as_str())])?;
    Ok(())
}

fn cache_path(state: &NovelsState, id: i64) -> PathBuf {
    state.cache_dir.join("details").join(format!("{id}.json"))
}

fn read_cache(state: &NovelsState, id: i64) -> Option<CacheEntry> {
    serde_json::from_slice(&std::fs::read(cache_path(state, id)).ok()?).ok()
}

fn write_cache(state: &NovelsState, id: i64, details: Option<&Details>) {
    let path = cache_path(state, id);
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    let entry = CacheEntry {
        fetched_at: now_ms(),
        details: details.cloned(),
    };
    if let Ok(bytes) = serde_json::to_vec(&entry) {
        let tmp = path.with_extension("tmp");
        if std::fs::write(&tmp, bytes).is_ok() {
            let _ = std::fs::rename(&tmp, &path);
        }
    }
}

/// Searches the catalogs of this kind of entry; a catalog that fails is named, the rest still count.
async fn search(
    state: &NovelsState,
    tracking: &TrackingState,
    group: Group,
    title: &str,
    author: Option<&str>,
) -> Result<(Vec<Details>, Vec<String>), AppError> {
    let mut failed = vec![];
    let mut lists: Vec<Vec<Details>> = vec![];
    if group != Group::AniList {
        let (ol_url, gb_url) = (
            d::open_library_url(title, author, 10),
            d::google_books_search_url(title, author, 10),
        );
        let (ol, gb) = tokio::join!(get_json(state, &ol_url), get_json(state, &gb_url));
        match ol {
            Ok(v) => lists.push(d::parse_open_library(&v)),
            Err(_) => failed.push(Catalog::OpenLibrary.label().to_string()),
        }
        match gb {
            Ok(v) => lists.push(d::parse_google_books(&v)),
            Err(_) => failed.push(Catalog::GoogleBooks.label().to_string()),
        }
    }
    if group != Group::Books {
        match yorin_track::anilist::run(
            &tracking.ctx(),
            None,
            &d::anilist_search_query(),
            json!({ "search": title }),
        )
        .await
        {
            Ok(v) => lists.push(d::parse_anilist(&v)),
            Err(_) => failed.push(Catalog::AniList.label().to_string()),
        }
    }
    if lists.is_empty() {
        return Err(AppError::Network("No catalog answered. Check your connection.".into()));
    }
    // Interleave so both book catalogs show their best first.
    let longest = lists.iter().map(Vec::len).max().unwrap_or(0);
    let mut out = vec![];
    for i in 0..longest {
        for l in &lists {
            if let Some(x) = l.get(i) {
                out.push(x.clone());
            }
        }
    }
    Ok((out, failed))
}

/// One work by id, complete (Open Library's description is a second request).
async fn fetch(state: &NovelsState, tracking: &TrackingState, catalog: Catalog, id: &str) -> Result<Details, AppError> {
    let missing = || AppError::NotFound("The catalog has no such entry any more.".into());
    match catalog {
        Catalog::OpenLibrary => {
            let json = get_json(state, &d::open_library_id_url(id)).await?;
            let mut found = d::parse_open_library(&json)
                .into_iter()
                .find(|x| x.id == id)
                .ok_or_else(missing)?;
            enrich(state, &mut found).await;
            Ok(found)
        }
        Catalog::GoogleBooks => {
            d::parse_google_volume(&get_json(state, &d::google_books_volume_url(id)).await?).ok_or_else(missing)
        }
        Catalog::AniList => {
            let number: i64 = id.parse().map_err(|_| missing())?;
            let json = yorin_track::anilist::run(
                &tracking.ctx(),
                None,
                &d::anilist_media_query(),
                json!({ "id": number }),
            )
            .await?;
            d::parse_anilist_media(&json).ok_or_else(missing)
        }
    }
}

/// Open Library's search has no description: read the work's own page (best effort).
async fn enrich(state: &NovelsState, details: &mut Details) {
    if details.catalog == Catalog::OpenLibrary && details.description.is_none() {
        if let Ok(json) = get_json(state, &d::open_library_work_url(&details.id)).await {
            details.description = d::parse_open_library_work(&json);
        }
    }
}

/// The best confident match in the entry's first catalogs, then in the others, and whether every catalog asked
/// answered (only then may "no match" be remembered).
async fn best_in_groups(
    state: &NovelsState,
    tracking: &TrackingState,
    first: Group,
    query: &Query,
) -> Result<(Option<Details>, bool), AppError> {
    let mut complete = true;
    let mut answered = false;
    for group in [first, other(first)] {
        match search(state, tracking, group, &query.title, query.author.as_deref()).await {
            Ok((found, failed)) => {
                answered = true;
                complete &= failed.is_empty();
                if let Some((best, _)) = d::best_match(query, &found) {
                    return Ok((Some(best.clone()), complete));
                }
            }
            Err(_) => complete = false,
        }
    }
    if !answered {
        return Err(AppError::Network("No catalog answered. Check your connection.".into()));
    }
    Ok((None, complete))
}

async fn auto_match(
    state: &NovelsState,
    tracking: &TrackingState,
    id: i64,
    row: &NovelRow,
) -> Result<NovelDetailsView, AppError> {
    let query = query_of(row);
    let (best, complete) = best_in_groups(state, tracking, first_group(state, row), &query).await?;
    let Some(best_found) = best else {
        // Only a complete "no match" (every catalog answered) is remembered; a failed catalog is asked again next time.
        if complete {
            write_cache(state, id, None);
        }
        return Ok(NovelDetailsView::of("none"));
    };
    let mut best = best_found;
    // The user may have chosen while the search ran: the stored link is read again before writing.
    let link = Link {
        catalog: best.catalog,
        id: best.id.clone(),
        manual: false,
    };
    let Some(next) = d::after_auto(&link_of(state, id)?, &link) else {
        // Chosen by the user while the search ran: the page shows that choice, not this result.
        return Ok(NovelDetailsView::of("none"));
    };
    enrich(state, &mut best).await;
    write_link(state, id, &next)?;
    write_cache(state, id, Some(&best));
    Ok(NovelDetailsView::linked(best, false, false))
}

/// The page's view from the stored link and the cache; `force` fetches even when the cache is fresh.
async fn view(
    state: &NovelsState,
    id: i64,
    tracking: &TrackingState,
    force: bool,
) -> Result<NovelDetailsView, AppError> {
    let row = row_of(state, id)?;
    let link = link_of(state, id)?;
    let cache = read_cache(state, id);
    let fresh = d::freshness(cache.as_ref(), &link, now_ms());
    match &link {
        LinkState::Unlinked => Ok(NovelDetailsView::of("unlinked")),
        LinkState::Linked(l) => {
            let cached = cache
                .and_then(|c| c.details)
                .filter(|c| c.catalog == l.catalog && c.id == l.id);
            if !force && fresh == Freshness::Fresh {
                return Ok(NovelDetailsView::linked(cached.unwrap(), l.manual, false));
            }
            if !force && fresh == Freshness::Stale {
                return Ok(NovelDetailsView::linked(cached.unwrap(), l.manual, true));
            }
            match fetch(state, tracking, l.catalog, &l.id).await {
                Ok(details) => {
                    write_cache(state, id, Some(&details));
                    Ok(NovelDetailsView::linked(details, l.manual, false))
                }
                // A failed refresh keeps showing what was cached.
                Err(_) if cached.is_some() => Ok(NovelDetailsView::linked(cached.unwrap(), l.manual, false)),
                Err(e) => Ok(NovelDetailsView::error(&e)),
            }
        }
        LinkState::Unset => {
            if !force && fresh == Freshness::Fresh {
                return Ok(NovelDetailsView::of("none"));
            }
            match auto_match(state, tracking, id, &row).await {
                Ok(v) => Ok(v),
                Err(e) => Ok(NovelDetailsView::error(&e)),
            }
        }
    }
}

/// The details for a title page: from the cache when fresh; otherwise the linked entry is fetched, or, when nothing was
/// ever linked, the entry is matched automatically (only a good match is linked).
#[tauri::command]
#[specta::specta]
pub async fn novel_details(state: St<'_>, tracking: Tracking<'_>, novel_id: u32) -> Result<NovelDetailsView, AppError> {
    view(&state, i64::from(novel_id), &tracking, false).await
}

/// Fetches again (a stale cache in the background, or the retry after an error); never changes a manual link.
#[tauri::command]
#[specta::specta]
pub async fn novel_details_refresh(
    state: St<'_>,
    tracking: Tracking<'_>,
    novel_id: u32,
) -> Result<NovelDetailsView, AppError> {
    view(&state, i64::from(novel_id), &tracking, true).await
}

/// The "Change match" search: results of this kind of entry's catalogs, the likeliest first.
#[tauri::command]
#[specta::specta]
pub async fn novel_details_search(
    state: St<'_>,
    tracking: Tracking<'_>,
    novel_id: u32,
    query: String,
) -> Result<NovelDetailsResults, AppError> {
    let row = row_of(&state, i64::from(novel_id))?;
    let wanted = query.trim();
    if wanted.is_empty() {
        return Ok(NovelDetailsResults {
            results: vec![],
            failed: vec![],
        });
    }
    // The entry's author narrows the book catalogs only while the search is still the entry's own title.
    let mut q = query_of(&row);
    let own = yorin_core::titles::normalise(wanted) == yorin_core::titles::normalise(&q.title);
    if !own {
        q = Query {
            title: wanted.to_string(),
            author: None,
            year: None,
        };
    }
    let (mut found, failed) = search(&state, &tracking, Group::All, &q.title, q.author.as_deref()).await?;
    let mut scored: Vec<(u32, Details)> = found.drain(..).map(|c| (d::score(&q, &c), c)).collect();
    scored.sort_by_key(|(points, _)| std::cmp::Reverse(*points));
    Ok(NovelDetailsResults {
        results: scored.into_iter().map(|(_, c)| c.into()).collect(),
        failed,
    })
}

/// Links the chosen catalog entry by hand (never overridden by auto-match) and returns its details.
#[tauri::command]
#[specta::specta]
pub async fn novel_details_link(
    state: St<'_>,
    tracking: Tracking<'_>,
    novel_id: u32,
    catalog: String,
    id: String,
) -> Result<NovelDetailsView, AppError> {
    let novel = i64::from(novel_id);
    row_of(&state, novel)?;
    let catalog =
        Catalog::from_key(&catalog).ok_or_else(|| AppError::NotFound(format!("No catalog called {catalog}")))?;
    let details = fetch(&state, &tracking, catalog, &id).await?;
    let chosen = Link {
        catalog,
        id,
        manual: true,
    };
    write_link(&state, novel, &d::after_manual(&chosen))?;
    write_cache(&state, novel, Some(&details));
    Ok(NovelDetailsView::linked(details, true, false))
}

/// Forgets the link and the cached details; the page does not auto-match again.
#[tauri::command]
#[specta::specta]
pub async fn novel_details_unlink(state: St<'_>, novel_id: u32) -> Result<NovelDetailsView, AppError> {
    let novel = i64::from(novel_id);
    row_of(&state, novel)?;
    write_link(&state, novel, &d::after_unlink())?;
    let _ = std::fs::remove_file(cache_path(&state, novel));
    Ok(NovelDetailsView::of("unlinked"))
}

// ── Covers: "Catalog first" per source ────────────────────────────────────────────────────────

/// The sources set to "Catalog first", in `<app data>/novels/cover-modes.json` (local; not in backups or sync).
fn cover_modes_path(state: &NovelsState) -> PathBuf {
    state.root.join("cover-modes.json")
}

fn read_cover_modes(state: &NovelsState) -> Vec<String> {
    std::fs::read(cover_modes_path(state))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

/// A source that changed its id keeps its "Covers" setting.
pub fn move_cover_mode(state: &NovelsState, from: &str, to: &str) -> Result<(), AppError> {
    let mut all = read_cover_modes(state);
    if !all.iter().any(|s| s == from) {
        return Ok(());
    }
    all.retain(|s| s != from && s != to);
    all.push(to.to_string());
    let bytes = serde_json::to_vec(&all).unwrap_or_default();
    std::fs::write(cover_modes_path(state), bytes).map_err(|e| AppError::Io(e.to_string()))
}

/// Looked-up catalog covers per `<source id>|<url>` (hits and misses), `<cache>/novels/covers.json`.
static COVERS: std::sync::Mutex<()> = std::sync::Mutex::new(());

fn covers_path(state: &NovelsState) -> PathBuf {
    state.cache_dir.join("covers.json")
}

fn read_covers(state: &NovelsState) -> std::collections::BTreeMap<String, d::CoverEntry> {
    std::fs::read(covers_path(state))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

fn remember_cover(state: &NovelsState, key: &str, cover: Option<String>) {
    let _guard = COVERS.lock();
    let mut all = read_covers(state);
    all.insert(
        key.to_string(),
        d::CoverEntry {
            fetched_at: now_ms(),
            cover,
        },
    );
    let path = covers_path(state);
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Ok(bytes) = serde_json::to_vec(&all) {
        let tmp = path.with_extension("tmp");
        if std::fs::write(&tmp, bytes).is_ok() {
            let _ = std::fs::rename(&tmp, &path);
        }
    }
}

/// The sources whose covers are "Catalog first" (the others never look anything up).
#[tauri::command]
#[specta::specta]
pub async fn novel_cover_modes(state: St<'_>) -> Result<Vec<String>, AppError> {
    Ok(read_cover_modes(&state))
}

/// A source's "Covers" setting: `catalog` (Catalog first) or `source` (the default).
#[tauri::command]
#[specta::specta]
pub async fn novel_cover_mode_set(state: St<'_>, source_id: String, catalog: bool) -> Result<(), AppError> {
    let mut all = read_cover_modes(&state);
    all.retain(|s| *s != source_id);
    if catalog {
        all.push(source_id);
    }
    let path = cover_modes_path(&state);
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    std::fs::write(path, serde_json::to_vec(&all).unwrap_or_default()).map_err(|e| AppError::Io(e.to_string()))
}

/// The matched catalog cover of a novel of a "Catalog first" source (through the image route), or none: no match, the
/// source is on "Source", or the user unlinked. Uses the linked details' cache when there is one; otherwise one lookup
/// (the auto-match rules), remembered per (source, url) including "no match". The page asks at most two at a time.
#[tauri::command]
#[specta::specta]
pub async fn novel_catalog_cover(
    state: St<'_>,
    tracking: Tracking<'_>,
    novel_id: u32,
) -> Result<Option<String>, AppError> {
    let id = i64::from(novel_id);
    let row = row_of(&state, id)?;
    if !read_cover_modes(&state).contains(&row.source_id.to_string()) {
        return Ok(None);
    }
    match link_of(&state, id)? {
        LinkState::Unlinked => return Ok(None),
        LinkState::Linked(l) => {
            let cached = read_cache(&state, id)
                .and_then(|c| c.details)
                .filter(|c| c.catalog == l.catalog && c.id == l.id);
            if let Some(c) = cached.and_then(|c| c.cover_url) {
                return Ok(img_url(Some(&c)));
            }
        }
        LinkState::Unset => {}
    }
    let key = format!("{}|{}", row.source_id, row.url);
    if let Some(e) = read_covers(&state).get(&key) {
        if d::cover_fresh(e, now_ms()) {
            return Ok(img_url(e.cover.as_deref()));
        }
    }
    let query = query_of(&row);
    let Ok((best, complete)) = best_in_groups(&state, &tracking, first_group(&state, &row), &query).await else {
        return Ok(None);
    };
    let cover = best.and_then(|m| m.cover_url);
    // A miss is remembered only when every catalog answered.
    if cover.is_some() || complete {
        remember_cover(&state, &key, cover.clone());
    }
    Ok(img_url(cover.as_deref()))
}
