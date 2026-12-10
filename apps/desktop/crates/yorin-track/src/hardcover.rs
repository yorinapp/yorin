//! Hardcover's GraphQL API (`https://api.hardcover.app/v1/graphql`): books only, through `novel_track`. There is no
//! OAuth for desktop apps yet: the user pastes a personal API token (Settings › Tracking), kept in the OS keychain like
//! every tracker's session and never logged. The shapes below follow docs.hardcover.app (User Books, Searching,
//! "Updating a Book's Progress") and its published schema (`hardcoverapp/hardcover-docs`, `schema.json`).
//!
//! Units: `remote_id` = the book id, `library_id` = the user's `user_books` id. The stored status is the shared
//! manga one (1 reading, 5 planning, 2 completed, 3 paused, 4 dropped); [`hc_status`] / [`stored_status`] map it onto
//! Hardcover's `status_id` (1 want to read, 2 currently reading, 3 read, 4 paused, 5 did not finish, 6 ignored). The
//! score is 0–10 here and Hardcover's 0–5 rating (halves) there. Progress is chapters read; Hardcover keeps pages
//! (`user_book_reads.progress_pages`), so with the chapter total in `entry.total` and the edition's page count the two
//! convert through a fraction. A book with no page count or no chapter total keeps status and rating only.
//!
//! Rate limits (free plan: 60 a minute, burst 10, 5000 a day) count top-level fields, so every request here has one.

use serde_json::{json, Value};

use crate::{
    http::{HttpRequest, HttpResponse},
    model::*,
    Ctx, ListItem, Result,
};

pub const API: &str = "https://api.hardcover.app/v1/graphql";
const NAME: &str = "Hardcover";
const USER_AGENT: &str = "Yorin (https://yorin.app)";
const LIST_CAP: usize = 1000;
const PER_PAGE: usize = 100;
/// Where the user makes a token: the scopes the app needs are pre-selected (PAT link builder, docs.hardcover.app).
pub const TOKEN_URL: &str = "https://hardcover.app/account/api";

/// Hardcover `status_id`s.
pub mod status {
    pub const WANT_TO_READ: i64 = 1;
    pub const CURRENTLY_READING: i64 = 2;
    pub const READ: i64 = 3;
    pub const PAUSED: i64 = 4;
    pub const DID_NOT_FINISH: i64 = 5;
    pub const IGNORED: i64 = 6;
}

/// The stored (manga-style) status → Hardcover's.
pub fn hc_status(stored: i64) -> i64 {
    match stored {
        5 => status::WANT_TO_READ,
        2 => status::READ,
        3 => status::PAUSED,
        4 => status::DID_NOT_FINISH,
        _ => status::CURRENTLY_READING,
    }
}

/// Hardcover's status → the stored one (Ignored counts as dropped).
pub fn stored_status(hc: i64) -> i64 {
    match hc {
        status::WANT_TO_READ => 5,
        status::READ => 2,
        status::PAUSED => 3,
        status::DID_NOT_FINISH | status::IGNORED => 4,
        _ => 1,
    }
}

fn scoped(kind: Kind) -> Result<()> {
    if kind == Kind::Novel {
        Ok(())
    } else {
        Err(TrackError::Api("Hardcover only tracks books.".into()))
    }
}

/// The token as pasted: Hardcover shows it with a `Bearer ` prefix, quotes and spaces get trimmed too.
pub fn clean_token(raw: &str) -> String {
    let t = raw.trim().trim_matches(['"', '\'']).trim();
    let t = t
        .strip_prefix("Bearer ")
        .or_else(|| t.strip_prefix("bearer "))
        .unwrap_or(t);
    t.trim().to_string()
}

/// What a request tells about a refusal: 401 and an `invalid-jwt` code are a bad or expired token.
fn judged(resp: HttpResponse) -> Result<Value> {
    match resp.status {
        401 => return Err(TrackError::Unauthorized),
        403 => {
            let v = resp.json();
            let detail = v["error_description"]
                .as_str()
                .or_else(|| v["error"].as_str())
                .unwrap_or("");
            let scope = v["scope"].as_str().map(|s| format!(" (needs {s})")).unwrap_or_default();
            return Err(TrackError::Api(format!(
                "Hardcover refused this token{scope}. {detail} Make a new token with library access at hardcover.app/account/api."
            )));
        }
        429 => return Err(TrackError::RateLimited(NAME.into())),
        500..=599 => return Err(TrackError::Network(format!("{NAME}: HTTP {}", resp.status))),
        200..=299 => {}
        status => return Err(TrackError::Api(format!("{NAME} refused the request (HTTP {status})."))),
    }
    let v = resp.json();
    if let Some(first) = v["errors"].as_array().and_then(|e| e.first()) {
        let code = first["extensions"]["code"].as_str().unwrap_or("");
        let message = first["message"].as_str().unwrap_or("Hardcover returned an error.");
        if code == "invalid-jwt" || message.contains("JWT") {
            return Err(TrackError::Unauthorized);
        }
        return Err(TrackError::Api(format!("{NAME}: {message}")));
    }
    Ok(v["data"].clone())
}

/// One GraphQL request with the token. Never logs the token or the body.
async fn run(ctx: &Ctx<'_>, session: &Session, query: &str, variables: Value) -> Result<Value> {
    let req = HttpRequest::new("POST", API)
        .header("Accept", "application/json")
        .header("User-Agent", USER_AGENT)
        .bearer(&session.access_token)
        .json(&json!({ "query": query, "variables": variables }));
    judged(ctx.http.send(req).await?)
}

/// A mutation's `error` field, when it sets one.
fn mutation_error(result: &Value) -> Result<()> {
    match result["error"].as_str().filter(|e| !e.is_empty()) {
        Some(e) => Err(TrackError::Api(format!("{NAME}: {e}"))),
        None => Ok(()),
    }
}

/// Checks a pasted token with `me` and keeps the user's id and name.
pub async fn login(ctx: &Ctx<'_>, token: &str) -> Result<Session> {
    let token = clean_token(token);
    if token.is_empty() {
        return Err(TrackError::Api("Paste your Hardcover API token.".into()));
    }
    let mut session = Session {
        access_token: token,
        ..Default::default()
    };
    let data = run(ctx, &session, "query { me { id username } }", json!({})).await;
    let data = match data {
        Err(TrackError::Unauthorized) => {
            return Err(TrackError::Api(
                "Hardcover didn't accept that token. Check that you copied all of it, and that it hasn't expired."
                    .into(),
            ))
        }
        other => other?,
    };
    // `me` is a list on the schema; older docs show one object.
    let me = data["me"].get(0).unwrap_or(&data["me"]);
    let id = me["id"].as_i64().filter(|i| *i > 0).ok_or_else(|| {
        TrackError::Api("Hardcover didn't say who this token belongs to. Does it have the read:me scope?".into())
    })?;
    session.user_id = id.to_string();
    session.username = me["username"].as_str().unwrap_or_default().to_string();
    Ok(session)
}

/// There is no refresh: a token that stops working needs a new one.
pub async fn refresh_session(_ctx: &Ctx<'_>, _session: &Session) -> Result<Session> {
    Err(TrackError::LoginExpired(NAME.into()))
}

fn user_id(session: &Session) -> Result<i64> {
    session.user_id.parse().map_err(|_| TrackError::NotLoggedIn)
}

pub fn book_url(slug: Option<&str>, id: i64) -> String {
    match slug.filter(|s| !s.is_empty()) {
        Some(s) => format!("https://hardcover.app/books/{s}"),
        None => format!("https://hardcover.app/id/book/{id}"),
    }
}

fn id_of(v: &Value) -> Option<i64> {
    v.as_i64().or_else(|| v.as_str().and_then(|s| s.trim().parse().ok()))
}

fn cover_of(v: &Value) -> Option<String> {
    v["url"]
        .as_str()
        .or_else(|| v.as_str())
        .filter(|u| u.starts_with("http"))
        .map(str::to_string)
}

/// A Typesense search document (`search(query_type: "Book")` → `results.hits[].document`) → card.
pub fn hit_from_document(d: &Value) -> Option<SearchHit> {
    let id = id_of(&d["id"]).filter(|i| *i > 0)?;
    let title = d["title"].as_str().filter(|t| !t.is_empty())?.to_string();
    let isbns = d["isbns"].as_array();
    let mut ids = vec![("hardcover".to_string(), id.to_string())];
    if let Some(isbn) = isbns.and_then(|l| l.iter().filter_map(Value::as_str).find(|i| i.len() == 13)) {
        ids.push(("isbn".into(), isbn.to_string()));
    }
    Some(SearchHit {
        tracker_id: TrackerId::Hardcover.id(),
        remote_id: id,
        title,
        cover_url: cover_of(&d["image"]),
        summary: d["description"].as_str().filter(|s| !s.is_empty()).map(str::to_string),
        format: Some("Book".into()),
        year: d["release_year"].as_i64(),
        total: 0,
        status: None,
        url: book_url(d["slug"].as_str(), id),
        ids,
        english_title: None,
    })
}

/// The cards in a `search` result (`results` is Typesense's response, or its JSON text).
pub fn parse_search(results: &Value) -> Vec<SearchHit> {
    let parsed;
    let results = if let Some(text) = results.as_str() {
        parsed = serde_json::from_str::<Value>(text).unwrap_or(Value::Null);
        &parsed
    } else {
        results
    };
    results["hits"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|h| hit_from_document(&h["document"]))
        .collect()
}

/// Book search by title (and author names), the same index as the website.
pub async fn search(ctx: &Ctx<'_>, session: Option<&Session>, kind: Kind, query: &str) -> Result<Vec<SearchHit>> {
    if scoped(kind).is_err() || query.trim().is_empty() {
        return Ok(vec![]);
    }
    let session = session.ok_or(TrackError::NotLoggedIn)?;
    let q = "query ($q: String!) { search(query: $q, query_type: \"Book\", per_page: 20, page: 1) { results } }";
    let data = run(ctx, session, q, json!({ "q": query.trim() })).await?;
    if let Some(e) = data["search"]["error"].as_str().filter(|e| !e.is_empty()) {
        return Err(TrackError::Api(format!("{NAME}: {e}")));
    }
    Ok(parse_search(&data["search"]["results"]))
}

/// A `user_books` row with what the entry needs.
const USER_BOOK: &str = "id status_id rating updated_at book { id slug title pages image { url } } edition { pages } \
    user_book_reads(where: {finished_at: {_is_null: true}}, order_by: {id: desc}, limit: 1) { id started_at progress_pages }";

/// The pages of the edition the user reads, else the book's.
fn pages_of(row: &Value) -> i64 {
    row["edition"]["pages"]
        .as_i64()
        .filter(|p| *p > 0)
        .or_else(|| row["book"]["pages"].as_i64().filter(|p| *p > 0))
        .unwrap_or(0)
}

fn current_read(row: &Value) -> Option<&Value> {
    row["user_book_reads"].as_array().and_then(|r| r.first())
}

/// Chapters for a page: the fraction of the book, over `total` chapters.
fn chapters_for(pages_read: i64, pages: i64, total: i64) -> f64 {
    if pages <= 0 || total <= 0 {
        return 0.0;
    }
    (pages_read.clamp(0, pages) as f64 / pages as f64 * total as f64).round()
}

/// Pages for a chapter count: the same fraction the other way, never past the last page.
fn pages_for(chapters: f64, total: i64, pages: i64) -> i64 {
    if pages <= 0 || total <= 0 {
        return 0;
    }
    ((chapters.clamp(0.0, total as f64) / total as f64) * pages as f64).round() as i64
}

/// A `user_books` row onto `base` (which keeps the chapter total and, when pages are unknown, the progress).
fn apply(row: &Value, base: &TrackEntry) -> Option<TrackEntry> {
    let id = row["id"].as_i64()?;
    let hc = row["status_id"].as_i64()?;
    let mut e = base.clone();
    e.tracker_id = TrackerId::Hardcover.id();
    e.library_id = Some(id);
    e.status = stored_status(hc);
    if let Some(book) = row["book"]["id"].as_i64() {
        e.remote_id = book;
    }
    if let Some(t) = row["book"]["title"].as_str().filter(|t| !t.is_empty()) {
        e.title = t.to_string();
    }
    e.remote_url = book_url(row["book"]["slug"].as_str(), e.remote_id);
    e.score = row["rating"].as_f64().unwrap_or(0.0) * 2.0;
    let read = current_read(row);
    if hc == status::READ && e.total > 0 {
        e.progress = e.total as f64;
    } else if hc == status::WANT_TO_READ {
        e.progress = 0.0;
    } else if let Some(pr) = read.and_then(|r| r["progress_pages"].as_i64()) {
        let pages = pages_of(row);
        if pages > 0 && e.total > 0 {
            e.progress = chapters_for(pr, pages, e.total);
        }
    }
    if let Some(started) = read.and_then(|r| r["started_at"].as_str()) {
        e.start_date = ms_from_iso(started);
    }
    e.remote_updated_at = row["updated_at"].as_str().map(ms_from_iso_datetime).unwrap_or(0);
    Some(e)
}

fn base_entry(hit: &SearchHit) -> TrackEntry {
    TrackEntry {
        tracker_id: TrackerId::Hardcover.id(),
        remote_id: hit.remote_id,
        title: hit.title.clone(),
        total: hit.total,
        status: manga_status::planning(TrackerId::Hardcover),
        remote_url: hit.url.clone(),
        ..Default::default()
    }
}

/// The user's row for a book, if they have one.
async fn find(ctx: &Ctx<'_>, session: &Session, book_id: i64) -> Result<Option<Value>> {
    let q = format!(
        "query ($book: Int!, $user: Int!) {{ user_books(where: {{book_id: {{_eq: $book}}, user_id: {{_eq: $user}}}}, limit: 1) {{ {USER_BOOK} }} }}"
    );
    let data = run(ctx, session, &q, json!({ "book": book_id, "user": user_id(session)? })).await?;
    Ok(data["user_books"].get(0).cloned())
}

async fn fetch(ctx: &Ctx<'_>, session: &Session, id: i64) -> Result<Option<Value>> {
    let q = format!("query ($id: Int!) {{ user_books_by_pk(id: $id) {{ {USER_BOOK} }} }}");
    let data = run(ctx, session, &q, json!({ "id": id })).await?;
    Ok(Some(data["user_books_by_pk"].clone()).filter(|v| v.is_object()))
}

/// The user's row for the book, or the book added as Want to read.
pub async fn bind(ctx: &Ctx<'_>, session: &Session, kind: Kind, hit: &SearchHit) -> Result<TrackEntry> {
    scoped(kind)?;
    let base = base_entry(hit);
    if let Some(row) = find(ctx, session, hit.remote_id).await? {
        if let Some(e) = apply(&row, &base) {
            return Ok(e);
        }
    }
    let q = format!(
        "mutation ($object: UserBookCreateInput!) {{ insert_user_book(object: $object) {{ error id user_book {{ {USER_BOOK} }} }} }}"
    );
    let object = json!({ "book_id": hit.remote_id, "status_id": status::WANT_TO_READ });
    let data = run(ctx, session, &q, json!({ "object": object })).await?;
    let result = &data["insert_user_book"];
    mutation_error(result)?;
    let by_row = apply(&result["user_book"], &base);
    match (by_row, result["id"].as_i64()) {
        (Some(e), _) => Ok(e),
        (None, Some(id)) => Ok(TrackEntry {
            library_id: Some(id),
            ..base
        }),
        (None, None) => Err(TrackError::Api("Hardcover didn't add the book.".into())),
    }
}

pub async fn pull(ctx: &Ctx<'_>, session: &Session, kind: Kind, entry: &TrackEntry) -> Result<Option<TrackEntry>> {
    scoped(kind)?;
    let row = match entry.library_id.filter(|i| *i > 0) {
        Some(id) => fetch(ctx, session, id).await?,
        None => find(ctx, session, entry.remote_id).await?,
    };
    Ok(row.and_then(|r| apply(&r, entry)))
}

/// Sends what differs from Hardcover's own row: the status (it starts or finishes a read there, so it is never sent
/// twice), the rating, and the pages on the read in progress.
pub async fn push(
    ctx: &Ctx<'_>,
    session: &Session,
    kind: Kind,
    entry: &TrackEntry,
    _previous: Option<&TrackEntry>,
) -> Result<TrackEntry> {
    scoped(kind)?;
    let found = match entry.library_id.filter(|i| *i > 0) {
        Some(id) => fetch(ctx, session, id).await?,
        None => None,
    };
    let found = match found {
        Some(f) => Some(f),
        None => find(ctx, session, entry.remote_id).await?,
    };
    let Some(row) = found else {
        // Not on the user's shelves (removed on the site): add it, then send the rest.
        let hit = SearchHit {
            remote_id: entry.remote_id,
            title: entry.title.clone(),
            total: entry.total,
            url: entry.remote_url.clone(),
            ..Default::default()
        };
        let added = bind(ctx, session, kind, &hit).await?;
        return Box::pin(push(
            ctx,
            session,
            kind,
            &TrackEntry {
                library_id: added.library_id,
                ..entry.clone()
            },
            None,
        ))
        .await;
    };
    let id = row["id"].as_i64().unwrap_or(0);
    let want_status = hc_status(entry.status);
    let mut object = serde_json::Map::new();
    if row["status_id"].as_i64() != Some(want_status) {
        object.insert("status_id".into(), json!(want_status));
    }
    let want_rating = (entry.score.clamp(0.0, 10.0) * 10.0).round() / 20.0;
    let have_rating = row["rating"].as_f64().unwrap_or(0.0);
    if (want_rating - have_rating).abs() > 0.01 {
        object.insert(
            "rating".into(),
            if want_rating > 0.0 {
                json!(want_rating)
            } else {
                Value::Null
            },
        );
    }
    let mut read = current_read(&row).cloned();
    if !object.is_empty() {
        let q = format!(
            "mutation ($id: Int!, $object: UserBookUpdateInput!) {{ update_user_book(id: $id, object: $object) {{ error user_book {{ {USER_BOOK} }} }} }}"
        );
        let data = run(ctx, session, &q, json!({ "id": id, "object": object })).await?;
        let result = &data["update_user_book"];
        mutation_error(result)?;
        // The server may have started a read by now.
        read = current_read(&result["user_book"]).cloned().or(read);
    }
    if want_status == status::CURRENTLY_READING && entry.total > 0 && entry.progress > 0.0 {
        let pages = pages_of(&row);
        let target = pages_for(entry.progress, entry.total, pages);
        if let Some(read) = read.filter(|_| target > 0) {
            if read["progress_pages"].as_i64() != Some(target) {
                let q = "mutation ($id: Int!, $object: DatesReadInput!) { update_user_book_read(id: $id, object: $object) { error user_book_read { id progress_pages } } }";
                let data = run(
                    ctx,
                    session,
                    q,
                    json!({ "id": read["id"], "object": { "progress_pages": target } }),
                )
                .await?;
                mutation_error(&data["update_user_book_read"])?;
            }
        }
    }
    let mut out = entry.clone();
    out.tracker_id = TrackerId::Hardcover.id();
    out.library_id = Some(id);
    out.remote_updated_at = now_ms();
    Ok(out)
}

/// Takes the book off the user's shelves (`delete_user_book`); a book already gone is fine.
pub async fn remove(ctx: &Ctx<'_>, session: &Session, kind: Kind, entry: &TrackEntry) -> Result<()> {
    scoped(kind)?;
    let Some(id) = entry.library_id.filter(|i| *i > 0) else {
        return Ok(());
    };
    let q = "mutation ($id: Int!) { delete_user_book(id: $id) { id } }";
    run(ctx, session, q, json!({ "id": id })).await.map(|_| ())
}

/// The user's shelves except Ignored, 100 a page, up to 1000 books. Chapter totals are unknown here, so progress
/// reads 0 until the book is linked to a novel (then pulled).
pub async fn list(ctx: &Ctx<'_>, session: &Session, kind: Kind) -> Result<Vec<ListItem>> {
    if scoped(kind).is_err() {
        return Ok(vec![]);
    }
    let user = user_id(session)?;
    let q = format!(
        "query ($user: Int!, $limit: Int!, $offset: Int!) {{ user_books(where: {{user_id: {{_eq: $user}}, status_id: {{_in: [1, 2, 3, 4, 5]}}}}, order_by: {{id: asc}}, limit: $limit, offset: $offset) {{ {USER_BOOK} }} }}"
    );
    let mut out = vec![];
    for page in 0..LIST_CAP / PER_PAGE {
        let data = run(
            ctx,
            session,
            &q,
            json!({ "user": user, "limit": PER_PAGE, "offset": page * PER_PAGE }),
        )
        .await?;
        let rows = data["user_books"].as_array().cloned().unwrap_or_default();
        for row in &rows {
            let Some(entry) = apply(row, &TrackEntry::default()) else {
                continue;
            };
            let media = SearchHit {
                tracker_id: entry.tracker_id,
                remote_id: entry.remote_id,
                title: entry.title.clone(),
                cover_url: cover_of(&row["book"]["image"]),
                format: Some("Book".into()),
                total: 0,
                url: entry.remote_url.clone(),
                ids: vec![("hardcover".into(), entry.remote_id.to_string())],
                ..Default::default()
            };
            out.push(ListItem {
                kind,
                entry,
                media,
                alt_titles: vec![],
            });
        }
        if rows.len() < PER_PAGE {
            break;
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{http::MockHttp, oauth::Clients};

    fn session() -> Session {
        Session {
            access_token: "tok".into(),
            user_id: "42".into(),
            username: "reader".into(),
            ..Default::default()
        }
    }

    // Recorded in the shape of the API's answers; the titles are invented.
    const ROW_READING: &str = r#"{"id":900,"status_id":2,"rating":3.5,"updated_at":"2026-11-02T10:20:30.000000+00:00",
        "book":{"id":77,"slug":"the-lantern-year","title":"The Lantern Year","pages":300,"image":{"url":"https://assets.example/c.jpg"}},
        "edition":{"pages":400},
        "user_book_reads":[{"id":5,"started_at":"2026-10-01","progress_pages":100}]}"#;

    /// The body of the request that carried `part` (every call shares the one URL).
    fn body_with(http: &MockHttp, part: &str) -> String {
        http.sent()
            .iter()
            .map(HttpRequest::body_text)
            .find(|b| b.contains(part))
            .expect("a request with that body")
    }

    fn entry() -> TrackEntry {
        TrackEntry {
            tracker_id: 7702,
            remote_id: 77,
            library_id: Some(900),
            title: "The Lantern Year".into(),
            progress: 5.0,
            total: 20,
            status: 1,
            ..Default::default()
        }
    }

    #[test]
    fn statuses_map_both_ways() {
        for (stored, hc) in [(1, 2), (5, 1), (2, 3), (3, 4), (4, 5)] {
            assert_eq!(hc_status(stored), hc);
            assert_eq!(stored_status(hc), stored);
        }
        assert_eq!(stored_status(status::IGNORED), 4);
        assert_eq!(hc_status(6), status::CURRENTLY_READING);
    }

    #[test]
    fn tokens_are_cleaned() {
        assert_eq!(clean_token("  Bearer abc.def \n"), "abc.def");
        assert_eq!(clean_token("\"abc\""), "abc");
        assert_eq!(clean_token("abc"), "abc");
    }

    #[test]
    fn progress_converts_through_pages() {
        assert_eq!(chapters_for(100, 400, 20), 5.0);
        assert_eq!(pages_for(5.0, 20, 400), 100);
        assert_eq!(pages_for(25.0, 20, 400), 400);
        assert_eq!(pages_for(5.0, 0, 400), 0);
        assert_eq!(chapters_for(10, 0, 20), 0.0);
    }

    #[test]
    fn a_row_becomes_an_entry() {
        let row: Value = serde_json::from_str(ROW_READING).unwrap();
        let base = TrackEntry {
            total: 20,
            ..Default::default()
        };
        let e = apply(&row, &base).unwrap();
        assert_eq!((e.library_id, e.remote_id, e.status), (Some(900), 77, 1));
        // 100 of the edition's 400 pages is a quarter of 20 chapters.
        assert_eq!(e.progress, 5.0);
        assert_eq!(e.score, 7.0);
        assert_eq!(e.remote_url, "https://hardcover.app/books/the-lantern-year");
        assert_eq!(e.start_date, ms_from_iso("2026-10-01"));
        assert!(e.remote_updated_at > 0);
        // Without a chapter total the local progress is left alone.
        let keep = apply(
            &row,
            &TrackEntry {
                progress: 3.0,
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(keep.progress, 3.0);
        // Read means every chapter.
        let mut done = row.clone();
        done["status_id"] = json!(3);
        assert_eq!(apply(&done, &base).unwrap().progress, 20.0);
    }

    #[test]
    fn search_documents_become_cards() {
        let results = json!({"found": 2, "hits": [
            {"document": {"id": "77", "title": "The Lantern Year", "slug": "the-lantern-year", "release_year": 2019,
                "author_names": ["Ada Example"], "isbns": ["123456789X", "9781234567897"],
                "image": {"url": "https://assets.example/c.jpg"}, "description": "A year of lanterns."}},
            {"document": {"id": 78, "title": "Untitled Moon"}},
            {"document": {"id": "x", "title": "Bad"}}
        ]});
        let hits = parse_search(&results);
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].remote_id, 77);
        assert_eq!(hits[0].year, Some(2019));
        assert_eq!(hits[0].id_for("isbn"), Some("9781234567897"));
        assert_eq!(hits[1].url, "https://hardcover.app/id/book/78");
        // The same thing as JSON text.
        assert_eq!(parse_search(&Value::String(results.to_string())).len(), 2);
    }

    #[tokio::test]
    async fn login_reads_me_and_sends_the_bearer() {
        let http = MockHttp::new().on(
            "POST",
            "graphql",
            200,
            r#"{"data":{"me":[{"id":42,"username":"reader"}]}}"#,
        );
        let clients = Clients::default();
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        let s = login(&ctx, "Bearer secret").await.unwrap();
        assert_eq!(
            (s.user_id.as_str(), s.username.as_str(), s.access_token.as_str()),
            ("42", "reader", "secret")
        );
        let sent = http.last("graphql").unwrap();
        assert_eq!(sent.header_value("Authorization"), Some("Bearer secret"));
        assert_eq!(sent.header_value("User-Agent"), Some("Yorin (https://yorin.app)"));
    }

    #[tokio::test]
    async fn login_explains_a_refused_token() {
        let http = MockHttp::new().on("POST", "graphql", 401, r#"{"error":"invalid_token"}"#);
        let clients = Clients::default();
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        let e = login(&ctx, "nope").await.unwrap_err();
        assert!(matches!(&e, TrackError::Api(m) if m.contains("didn't accept")), "{e:?}");
        let jwt = MockHttp::new().on(
            "POST",
            "graphql",
            200,
            r#"{"errors":[{"message":"Could not verify JWT: JWTExpired","extensions":{"code":"invalid-jwt"}}]}"#,
        );
        let ctx = Ctx {
            http: &jwt,
            clients: &clients,
        };
        assert_eq!(
            search(&ctx, Some(&session()), Kind::Novel, "lantern")
                .await
                .unwrap_err(),
            TrackError::Unauthorized
        );
    }

    #[tokio::test]
    async fn search_asks_for_books() {
        let http = MockHttp::new().on(
            "POST",
            "graphql",
            200,
            r#"{"data":{"search":{"error":null,"results":{"hits":[{"document":{"id":"77","title":"The Lantern Year"}}]}}}}"#,
        );
        let clients = Clients::default();
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        let hits = search(&ctx, Some(&session()), Kind::Novel, "lantern year")
            .await
            .unwrap();
        assert_eq!(hits.len(), 1);
        let body = http.last("graphql").unwrap().body_text();
        assert!(
            body.contains("query_type") && body.contains("Book") && body.contains("lantern year"),
            "{body}"
        );
        assert!(search(&ctx, Some(&session()), Kind::Manga, "x")
            .await
            .unwrap()
            .is_empty());
        assert_eq!(
            search(&ctx, None, Kind::Novel, "x").await.unwrap_err(),
            TrackError::NotLoggedIn
        );
    }

    #[tokio::test]
    async fn bind_finds_an_existing_row_or_inserts_want_to_read() {
        let clients = Clients::default();
        let found = MockHttp::new().on_body(
            "POST",
            "graphql",
            "user_books(where",
            200,
            &format!(r#"{{"data":{{"user_books":[{ROW_READING}]}}}}"#),
        );
        let ctx = Ctx {
            http: &found,
            clients: &clients,
        };
        let hit = SearchHit {
            remote_id: 77,
            title: "The Lantern Year".into(),
            total: 20,
            ..Default::default()
        };
        let e = bind(&ctx, &session(), Kind::Novel, &hit).await.unwrap();
        assert_eq!((e.library_id, e.status, e.progress), (Some(900), 1, 5.0));

        let none = MockHttp::new()
            .on_body("POST", "graphql", "user_books(where", 200, r#"{"data":{"user_books":[]}}"#)
            .on_body(
                "POST",
                "graphql",
                "insert_user_book",
                200,
                r#"{"data":{"insert_user_book":{"error":null,"id":901,"user_book":{"id":901,"status_id":1,"rating":null,"updated_at":"2026-11-03T00:00:00+00:00","book":{"id":77,"slug":null,"title":"The Lantern Year","pages":300},"edition":null,"user_book_reads":[]}}}}"#,
            );
        let ctx = Ctx {
            http: &none,
            clients: &clients,
        };
        let e = bind(&ctx, &session(), Kind::Novel, &hit).await.unwrap();
        assert_eq!((e.library_id, e.status), (Some(901), 5));
        let sent = body_with(&none, "insert_user_book");
        assert!(
            sent.contains("\"status_id\":1") && sent.contains("\"book_id\":77"),
            "{sent}"
        );
    }

    #[tokio::test]
    async fn bind_reports_the_mutation_error() {
        let clients = Clients::default();
        let http = MockHttp::new()
            .on_body(
                "POST",
                "graphql",
                "user_books(where",
                200,
                r#"{"data":{"user_books":[]}}"#,
            )
            .on_body(
                "POST",
                "graphql",
                "insert_user_book",
                200,
                r#"{"data":{"insert_user_book":{"error":"Book not found","id":null,"user_book":null}}}"#,
            );
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        let hit = SearchHit {
            remote_id: 1,
            ..Default::default()
        };
        let e = bind(&ctx, &session(), Kind::Novel, &hit).await.unwrap_err();
        assert!(
            matches!(&e, TrackError::Api(m) if m.contains("Book not found")),
            "{e:?}"
        );
    }

    #[tokio::test]
    async fn push_sends_only_what_changed() {
        let clients = Clients::default();
        let after = r#"{"data":{"update_user_book":{"error":null,"user_book":{"id":900,"status_id":2,"rating":4,"updated_at":"2026-11-03T00:00:00+00:00",
            "book":{"id":77,"title":"The Lantern Year","pages":300},"edition":{"pages":400},"user_book_reads":[{"id":5,"started_at":"2026-10-01","progress_pages":100}]}}}}"#;
        let http = MockHttp::new()
            .on_body(
                "POST",
                "graphql",
                "user_books_by_pk",
                200,
                &format!(r#"{{"data":{{"user_books_by_pk":{ROW_READING}}}}}"#),
            )
            .on_body("POST", "graphql", "update_user_book(", 200, after)
            .on_body(
                "POST",
                "graphql",
                "update_user_book_read",
                200,
                r#"{"data":{"update_user_book_read":{"error":null,"user_book_read":{"id":5,"progress_pages":200}}}}"#,
            );
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        // Status and chapters as they are, a new rating (8 of 10 → 4 stars) and chapter 10 of 20 (200 of 400 pages).
        let e = TrackEntry {
            progress: 10.0,
            score: 8.0,
            ..entry()
        };
        let out = push(&ctx, &session(), Kind::Novel, &e, None).await.unwrap();
        assert_eq!(out.library_id, Some(900));
        let sent = http.sent();
        let update = sent
            .iter()
            .find(|r| r.body_text().contains("update_user_book("))
            .expect("rating update")
            .body_text();
        assert!(
            update.contains("\"rating\":4.0") && !update.contains("status_id\":"),
            "{update}"
        );
        let read = http.last("graphql").unwrap().body_text();
        assert!(
            read.contains("update_user_book_read") && read.contains("\"progress_pages\":200"),
            "{read}"
        );
    }

    #[tokio::test]
    async fn push_with_nothing_new_writes_nothing() {
        let clients = Clients::default();
        let http = MockHttp::new().on_body(
            "POST",
            "graphql",
            "user_books_by_pk",
            200,
            &format!(r#"{{"data":{{"user_books_by_pk":{ROW_READING}}}}}"#),
        );
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        let e = TrackEntry { score: 7.0, ..entry() };
        push(&ctx, &session(), Kind::Novel, &e, None).await.unwrap();
        assert_eq!(http.sent().len(), 1);
    }

    #[tokio::test]
    async fn a_changed_status_is_sent_and_without_pages_progress_is_skipped() {
        let clients = Clients::default();
        let row = r#"{"id":900,"status_id":1,"rating":null,"book":{"id":77,"title":"T"},"edition":null,"user_book_reads":[]}"#;
        let http = MockHttp::new()
            .on_body("POST", "graphql", "user_books_by_pk", 200, &format!(r#"{{"data":{{"user_books_by_pk":{row}}}}}"#))
            .on_body(
                "POST",
                "graphql",
                "update_user_book(",
                200,
                r#"{"data":{"update_user_book":{"error":null,"user_book":{"id":900,"status_id":2,"book":{"id":77},"user_book_reads":[{"id":6,"progress_pages":0}]}}}}"#,
            );
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        push(&ctx, &session(), Kind::Novel, &entry(), None).await.unwrap();
        let sent = http.sent();
        assert_eq!(sent.len(), 2, "no page count: no progress write");
        assert!(sent[1].body_text().contains("\"status_id\":2"));
    }

    #[tokio::test]
    async fn remove_and_pull_and_list() {
        let clients = Clients::default();
        let http = MockHttp::new()
            .on_body("POST", "graphql", "delete_user_book", 200, r#"{"data":{"delete_user_book":{"id":900}}}"#)
            .on_body(
                "POST",
                "graphql",
                "user_books_by_pk",
                200,
                &format!(r#"{{"data":{{"user_books_by_pk":{ROW_READING}}}}}"#),
            )
            .on_body(
                "POST",
                "graphql",
                "$offset",
                200,
                &format!(
                    r#"{{"data":{{"user_books":[{ROW_READING},{{"id":901,"status_id":6,"book":{{"id":78,"title":"Ignored"}}}}]}}}}"#
                ),
            );
        let ctx = Ctx {
            http: &http,
            clients: &clients,
        };
        remove(&ctx, &session(), Kind::Novel, &entry()).await.unwrap();
        assert!(http.last("graphql").unwrap().body_text().contains("delete_user_book"));
        let pulled = pull(&ctx, &session(), Kind::Novel, &entry()).await.unwrap().unwrap();
        assert_eq!(pulled.progress, 5.0);
        // Ignored books are asked out of the list by the query itself; the mock returns both, both are mapped.
        let items = list(&ctx, &session(), Kind::Novel).await.unwrap();
        assert_eq!(items.len(), 2);
        assert_eq!(
            items[0].media.cover_url.as_deref(),
            Some("https://assets.example/c.jpg")
        );
        let q = body_with(&http, "$offset");
        assert!(q.contains("_in: [1, 2, 3, 4, 5]"), "{q}");
        assert!(list(&ctx, &session(), Kind::Manga).await.unwrap().is_empty());
    }
}
