//! Project Gutenberg as a built-in Novels source (`yorin_novel::gutenberg`): Popular, search, a book's page, and
//! downloading its EPUB into the library (source id `md5("novel/gutenberg")`, url = the ebook number).
//!
//! The site's robot policy applies to every request made here: they run one at a time with two seconds between
//! them (`NovelsState::gutenberg`). Pages are kept for the session, so going back asks nothing again.

use std::sync::Arc;

use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Runtime, State};
use yorin_db::novels as db;
use yorin_net::{FetchKind, Request};
use yorin_novel::{
    gutenberg as pg,
    ids::gutenberg_source_id,
    opds::{self, Feed},
    service::Origin,
};

use super::{
    commands::{changed, get_novel, Novel},
    opds::{check_status, NovelPublication},
    NovelsState,
};
use crate::commands::AppError;

type St<'a> = State<'a, Arc<NovelsState>>;

const USER_AGENT: &str = "Yorin (https://yorin.app)";

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelGutenbergPage {
    pub items: Vec<NovelPublication>,
    /// Pass it back as `cursor` for the next page.
    pub next: Option<String>,
}

fn number_of(text: &str) -> Result<u64, AppError> {
    text.trim()
        .parse()
        .map_err(|_| AppError::NotFound(format!("Not an ebook number: {text}")))
}

fn request(url: &str) -> Request {
    let mut r = Request::get(url)
        .header("Accept", "application/atom+xml, application/xml;q=0.8, */*;q=0.1")
        .header("User-Agent", USER_AGENT);
    r.fetch = Some(FetchKind::Xhr);
    r.ensure_success = true;
    r
}

impl NovelsState {
    /// A catalog page of the site, paced, from the session cache when it was read before.
    pub(super) async fn gutenberg_feed(&self, url: &str) -> Result<Arc<Feed>, AppError> {
        let source = gutenberg_source_id();
        if let Some(hit) = self.cached_feed(source, url) {
            return Ok(hit);
        }
        if !pg::is_site_url(url) {
            return Err(AppError::NotFound("That page is not on gutenberg.org.".into()));
        }
        let response = self.gutenberg.run(self.net.send(request(url))).await?;
        check_status(response.status, pg::HOST)?;
        let feed =
            Arc::new(opds::parse_feed(&response.body, &response.url).map_err(|e| AppError::Source(e.to_string()))?);
        self.remember_feed(source, url, feed.clone());
        Ok(feed)
    }

    pub(super) fn gutenberg_card(&self, number: u64, title: &str, authors: Vec<String>) -> NovelPublication {
        let source = gutenberg_source_id();
        let row = db::novel_by_url(&self.conn(), source, &number.to_string())
            .ok()
            .flatten();
        NovelPublication {
            id: number.to_string(),
            title: title.to_string(),
            authors,
            summary: None,
            language: None,
            cover_url: NovelsState::image_url(source, Some(&pg::cover_url(number))),
            formats: vec![],
            can_download: true,
            in_library: row.as_ref().is_some_and(|n| n.favorite),
            novel_id: row.map(|n| n.id as u32),
        }
    }
}

/// Popular books (no `query`) or a search, 25 at a time; `cursor` is a page's `next`.
#[tauri::command]
#[specta::specta]
pub async fn novel_gutenberg_list(
    state: St<'_>,
    query: Option<String>,
    cursor: Option<String>,
) -> Result<NovelGutenbergPage, AppError> {
    let url = match (cursor, query.as_deref().map(str::trim).filter(|q| !q.is_empty())) {
        (Some(c), _) => c,
        (None, Some(q)) => pg::search_url(q),
        (None, None) => pg::popular_url(),
    };
    let feed = state.gutenberg_feed(&url).await?;
    let items = pg::entries(&feed)
        .into_iter()
        .map(|e| state.gutenberg_card(e.number, &e.title, e.author.into_iter().collect()))
        .collect();
    Ok(NovelGutenbergPage {
        items,
        next: feed.next.clone(),
    })
}

/// A book's page: summary, language, what it comes as.
#[tauri::command]
#[specta::specta]
pub async fn novel_gutenberg_details(state: St<'_>, number: String) -> Result<NovelPublication, AppError> {
    let n = number_of(&number)?;
    let feed = state.gutenberg_feed(&pg::detail_url(n)).await?;
    let book = feed
        .publications
        .first()
        .ok_or_else(|| AppError::NotFound("Project Gutenberg has no such book.".into()))?;
    let mut card = state.gutenberg_card(
        n,
        &book.title,
        book.authors.iter().map(|a| pg::display_name(a)).collect(),
    );
    card.summary = book.summary.as_deref().and_then(pg::summary_of);
    card.language = book.language.clone();
    // The page lists an edition without images and one with them; the best file of either.
    card.formats = match opds::pick_acquisition(&pg::acquisitions(&feed)) {
        Some((_, opds::BookFormat::Epub)) => vec!["EPUB".into()],
        Some((_, opds::BookFormat::Pdf)) => vec!["PDF".into()],
        None => vec![],
    };
    card.can_download = !card.formats.is_empty();
    Ok(card)
}

/// Downloads the book's EPUB (the "epub3.images" file when there is one) and adds it to the library.
#[tauri::command]
#[specta::specta]
pub async fn novel_gutenberg_add<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    number: String,
) -> Result<Novel, AppError> {
    let n = number_of(&number)?;
    let source = gutenberg_source_id();
    // Bound first: an `if let` keeps its temporaries (the connection guard) for the whole block.
    let existing = db::novel_by_url(&state.conn(), source, &n.to_string())?;
    if let Some(row) = existing {
        if row.favorite && !NovelsState::file_missing(&row) {
            return get_novel(&state, row.id);
        }
    }
    let feed = state.gutenberg_feed(&pg::detail_url(n)).await?;
    let book = feed
        .publications
        .first()
        .ok_or_else(|| AppError::NotFound("Project Gutenberg has no such book.".into()))?;
    let acquisitions = pg::acquisitions(&feed);
    let (acquisition, _) = opds::pick_acquisition(&acquisitions)
        .ok_or_else(|| AppError::Source("This book has no EPUB to download.".into()))?;
    let origin = Origin {
        source_id: source,
        url: n.to_string(),
        title: Some(book.title.clone()),
        author: (!book.authors.is_empty()).then(|| {
            book.authors
                .iter()
                .map(|a| pg::display_name(a))
                .collect::<Vec<_>>()
                .join(", ")
        }),
        description: book.summary.as_deref().and_then(pg::summary_of),
        cover_url: Some(pg::cover_url(n)),
        own_entry: false,
    };
    // The detail page came first and `run` waits the gap again before the download.
    let href = acquisition.href.clone();
    if !pg::is_site_url(&href) {
        return Err(AppError::Source("The download is not on gutenberg.org.".into()));
    }
    let part = state
        .gutenberg
        .run(async {
            let stream = state
                .net
                .open(Request {
                    fetch: Some(FetchKind::Document),
                    ..request(&href)
                })
                .await?;
            state.fetch_part(&format!("gutenberg/{n}"), stream).await
        })
        .await?;
    let imported = state.import_part(origin, part).await?;
    changed(&app);
    get_novel(&state, imported.novel.id)
}
