//! Book search, Discover rows and "Find a copy" for Novels (`yorin_novel::books`, `docs/NOVELS_PLAN.md` Phase 3).
//!
//! Book metadata comes from Open Library, Google Books and AniList's light novels, merged into one [`NovelBook`]. Find a
//! copy looks one place at a time (Project Gutenberg, each OPDS server, each installed plugin) so the sheet can fill
//! in as they answer; adding a copy is the existing add command of that place, then `novel_attach_book` saves the
//! book's ids (`novel_external_id`: openlibrary, isbn, anilist).
//!
//! Requests send a generic `Yorin (https://yorin.app)` User-Agent and nothing about the user; the webview never calls
//! a catalogue itself.

use std::sync::Arc;

use serde::{Deserialize, Serialize};
use specta::Type;
use tauri::{AppHandle, Runtime, State};
use yorin_db::novels::{self as db, NovelKind};
use yorin_net::{FetchKind, Request};
use yorin_novel::{
    books::{self, Book},
    gutenberg as pg,
    ids::gutenberg_source_id,
    opds,
};
use yorin_track::{model::SearchHit, Kind, TrackerId};

use super::{
    commands::{cards, changed, plugin_of, sid},
    opds::check_status,
    NovelsState,
};
use crate::{commands::AppError, manga::protocol::img_url, tracking::TrackingState};

type St<'a> = State<'a, Arc<NovelsState>>;
type Tracking<'a> = State<'a, Arc<TrackingState>>;

/// How many results a catalogue is asked for.
const LIMIT: u32 = 20;

/// A book as the catalogues describe it: what the result sheet shows, and what is saved with a copy.
#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBook {
    pub title: String,
    pub authors: Vec<String>,
    #[specta(type = Option<f64>)]
    pub year: Option<i64>,
    /// Through the app's image route.
    pub cover_url: Option<String>,
    pub description: Option<String>,
    pub isbn: Option<String>,
    pub openlibrary: Option<String>,
    pub google: Option<String>,
    pub anilist: Option<String>,
    pub light_novel: bool,
}

impl NovelBook {
    fn from_book(b: Book) -> Self {
        Self {
            title: b.title,
            authors: b.authors,
            year: b.year,
            cover_url: img_url(b.cover_url.as_deref()),
            description: b.description,
            isbn: b.isbn,
            openlibrary: b.openlibrary,
            google: b.google,
            anilist: b.anilist,
            light_novel: b.light_novel,
        }
    }

    /// Back to the plain book (the cover is only ever shown, so it stays behind).
    fn into_book(self) -> Book {
        Book {
            title: self.title,
            authors: self.authors,
            year: self.year,
            cover_url: None,
            description: self.description,
            isbn: self.isbn,
            openlibrary: self.openlibrary,
            google: self.google,
            anilist: self.anilist,
            light_novel: self.light_novel,
        }
    }
}

/// An AniList light novel as a book (AniList gives no authors).
fn from_light_novel(h: SearchHit) -> Book {
    Book {
        title: h.title,
        authors: vec![],
        year: h.year,
        cover_url: h.cover_url,
        description: h.summary,
        isbn: None,
        openlibrary: None,
        google: None,
        anilist: (h.remote_id > 0).then(|| h.remote_id.to_string()),
        light_novel: true,
    }
}

pub(super) async fn get_json(state: &NovelsState, url: &str) -> Result<serde_json::Value, AppError> {
    let mut request = Request::get(url)
        .header("Accept", "application/json")
        .header("User-Agent", books::USER_AGENT);
    request.fetch = Some(FetchKind::Xhr);
    let response = state.net.send(request).await?;
    let host = url::Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_default();
    check_status(response.status, &host)?;
    serde_json::from_slice(&response.body)
        .map_err(|e| AppError::Source(format!("{host} sent something unexpected: {e}")))
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBookResults {
    pub books: Vec<NovelBook>,
    /// Catalogues that did not answer ("Google Books"), so the sheet can say so; the rest still count.
    pub failed: Vec<String>,
}

/// Searches Open Library, Google Books and AniList's light novels for `query` and merges the answers.
#[tauri::command]
#[specta::specta]
pub async fn novel_book_search(
    state: St<'_>,
    tracking: Tracking<'_>,
    query: String,
) -> Result<NovelBookResults, AppError> {
    let query = query.trim().to_string();
    if query.is_empty() {
        return Ok(NovelBookResults {
            books: vec![],
            failed: vec![],
        });
    }
    let (open_library_url, google_url) = (
        books::open_library_search_url(&query, LIMIT),
        books::google_books_url(&query, LIMIT),
    );
    let (open_library, google, light_novels) = tokio::join!(
        get_json(&state, &open_library_url),
        get_json(&state, &google_url),
        tracking.search(TrackerId::AniList, Kind::Novel, &query),
    );
    let mut failed = vec![];
    let mut lists = vec![];
    match open_library {
        Ok(v) => lists.push(books::parse_open_library(&v)),
        Err(_) => failed.push("Open Library".to_string()),
    }
    match google {
        Ok(v) => lists.push(books::parse_google_books(&v)),
        Err(_) => failed.push("Google Books".to_string()),
    }
    match light_novels {
        Ok(hits) => lists.push(hits.into_iter().take(LIMIT as usize).map(from_light_novel).collect()),
        Err(_) => failed.push("AniList".to_string()),
    }
    if lists.is_empty() {
        return Err(AppError::Network(
            "No book catalogue answered. Check your connection.".into(),
        ));
    }
    Ok(NovelBookResults {
        books: books::merge(lists, 40).into_iter().map(NovelBook::from_book).collect(),
        failed,
    })
}

/// A Discover row: `anilist` (trending light novels) or `openlibrary` (trending today).
#[tauri::command]
#[specta::specta]
pub async fn novel_book_discover(
    state: St<'_>,
    tracking: Tracking<'_>,
    row: String,
) -> Result<Vec<NovelBook>, AppError> {
    let list = match row.as_str() {
        "anilist" => yorin_track::anilist::novels(&tracking.ctx(), "TRENDING_DESC", 24)
            .await?
            .into_iter()
            .map(from_light_novel)
            .collect(),
        "openlibrary" => books::parse_open_library(&get_json(&state, &books::open_library_trending_url(24)).await?),
        other => return Err(AppError::NotFound(format!("No Discover row {other}"))),
    };
    Ok(list.into_iter().map(NovelBook::from_book).collect())
}

/// Where a copy can be looked for.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelCopyPlace {
    /// `gutenberg`, `opds` or `plugin`.
    pub kind: String,
    pub source_id: String,
    pub name: String,
}

/// Project Gutenberg, every OPDS server and every installed plugin, in that order.
#[tauri::command]
#[specta::specta]
pub async fn novel_copy_places(state: St<'_>) -> Result<Vec<NovelCopyPlace>, AppError> {
    let mut out = vec![NovelCopyPlace {
        kind: "gutenberg".into(),
        source_id: gutenberg_source_id().to_string(),
        name: "Project Gutenberg".into(),
    }];
    out.extend(state.opds_records().iter().map(|r| NovelCopyPlace {
        kind: "opds".into(),
        source_id: r.source_id().to_string(),
        name: r.name.clone(),
    }));
    out.extend(state.manager.installed().iter().map(|p| NovelCopyPlace {
        kind: "plugin".into(),
        source_id: p.id().to_string(),
        name: p.entry.name.clone(),
    }));
    Ok(out)
}

/// One result of a place that is the book looked for.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelCopy {
    pub kind: String,
    pub source_id: String,
    pub source_name: String,
    /// Gutenberg: the ebook number; OPDS: the entry id; plugin: the novel's path.
    pub id: String,
    /// OPDS: the catalog page the entry was found on (`novel_opds_add` needs it).
    pub feed_url: Option<String>,
    pub title: String,
    pub authors: Vec<String>,
    pub cover_url: Option<String>,
    /// `EPUB`, `PDF`: what a catalog gives; plugins read online.
    pub formats: Vec<String>,
    pub can_add: bool,
    pub in_library: bool,
    #[specta(type = Option<f64>)]
    pub novel_id: Option<i64>,
}

/// The results of one place that match `book` (title, and author where the place gives one).
#[tauri::command]
#[specta::specta]
pub async fn novel_find_copy(
    state: St<'_>,
    kind: String,
    source_id: String,
    book: NovelBook,
) -> Result<Vec<NovelCopy>, AppError> {
    let book = book.into_book();
    let source = sid(&source_id)?;
    match kind.as_str() {
        "gutenberg" => {
            let feed = state
                .gutenberg_feed(&pg::search_url(&books::copy_query(&book, true)))
                .await?;
            Ok(pg::entries(&feed)
                .into_iter()
                .filter(|e| books::is_copy(&book, &e.title, &e.author.iter().cloned().collect::<Vec<_>>()))
                .map(|e| {
                    let authors: Vec<String> = e.author.iter().map(|a| pg::display_name(a)).collect();
                    let card = state.gutenberg_card(e.number, &e.title, authors.clone());
                    NovelCopy {
                        kind: "gutenberg".into(),
                        source_id: source_id.clone(),
                        source_name: "Project Gutenberg".into(),
                        id: card.id,
                        feed_url: None,
                        title: card.title,
                        authors,
                        cover_url: card.cover_url,
                        formats: vec![],
                        can_add: true,
                        in_library: card.in_library,
                        novel_id: card.novel_id.map(i64::from),
                    }
                })
                .collect())
        }
        "opds" => {
            let server = state
                .opds_server(source)
                .ok_or_else(|| AppError::NotFound("This server was removed.".into()))?;
            let template = state.search_template(&server).await?;
            let url = opds::expand_template(&template, &books::copy_query(&book, false), 1);
            let feed = state.server_feed(source, &url).await?;
            let mut found: Vec<&opds::Publication> = feed.publications.iter().collect();
            found.extend(feed.groups.iter().flat_map(|g| g.publications.iter()));
            Ok(found
                .into_iter()
                .filter(|p| books::is_copy(&book, &p.title, &p.authors))
                .map(|p| {
                    let card = state.publication_dto(source, p);
                    NovelCopy {
                        kind: "opds".into(),
                        source_id: source_id.clone(),
                        source_name: server.name.clone(),
                        id: card.id,
                        feed_url: Some(url.clone()),
                        title: card.title,
                        authors: card.authors,
                        cover_url: card.cover_url,
                        formats: card.formats,
                        can_add: card.can_download,
                        in_library: card.in_library,
                        novel_id: card.novel_id.map(i64::from),
                    }
                })
                .collect())
        }
        "plugin" => {
            let plugin = plugin_of(&state, source)?;
            let items = plugin
                .engine
                .search_novels(&books::copy_query(&book, false), 1)
                .await
                .map_err(|e| state.error(source, e))?;
            let name = plugin.entry.name.clone();
            Ok(cards(&state, source, &items)
                .into_iter()
                .filter(|c| books::is_copy(&book, &c.title, &[]))
                .map(|c| NovelCopy {
                    kind: "plugin".into(),
                    source_id: source_id.clone(),
                    source_name: name.clone(),
                    id: c.url,
                    feed_url: None,
                    title: c.title,
                    authors: vec![],
                    cover_url: c.cover_url,
                    formats: vec![],
                    can_add: true,
                    in_library: c.in_library,
                    novel_id: Some(i64::from(c.novel_id)),
                })
                .collect())
        }
        other => Err(AppError::NotFound(format!("No place called {other}"))),
    }
}

/// Saves what the catalogues know about `book` on the novel added from a copy: its ids (`novel_external_id`), and the
/// light novel tag when AniList lists it as one and the novel has no tag of its own yet (web novel).
#[tauri::command]
#[specta::specta]
pub async fn novel_attach_book<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    novel_id: u32,
    book: NovelBook,
) -> Result<(), AppError> {
    let book = book.into_book();
    let id = i64::from(novel_id);
    let ids = book.external_ids();
    {
        let conn = state.conn();
        let pairs: Vec<(&str, &str)> = ids.iter().map(|(p, v)| (*p, v.as_str())).collect();
        db::set_external_ids(&conn, id, &pairs)?;
        if book.light_novel {
            if let Some(row) = db::novel(&conn, id)? {
                if row.kind == NovelKind::Web {
                    db::set_kind(&conn, id, NovelKind::Light)?;
                }
            }
        }
    }
    changed(&app);
    Ok(())
}
