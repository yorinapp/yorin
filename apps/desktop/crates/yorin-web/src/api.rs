//! The JSON API the web app uses: repos, sources, browse, search, titles and streams.

use std::sync::Arc;

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use yorin_media_core::{ranker, StreamContainer, StreamKind};
use yorin_media_src::{manager::Installed, repo::RepoFormat, CallOptions, MediaError};

use crate::{anilist, App};

pub struct Failure(StatusCode, String);

impl IntoResponse for Failure {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

impl From<MediaError> for Failure {
    fn from(e: MediaError) -> Self {
        let status = match e {
            MediaError::NotInstalled(_) => StatusCode::NOT_FOUND,
            _ => StatusCode::BAD_GATEWAY,
        };
        Failure(status, e.to_string())
    }
}

type Answer<T> = Result<Json<T>, Failure>;

fn text(v: &Value, key: &str) -> Option<String> {
    match v.get(key)? {
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_string()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

fn source(app: &App, id: &str) -> Result<Arc<Installed>, Failure> {
    id.parse()
        .ok()
        .and_then(|id| app.sources.get(id))
        .ok_or_else(|| Failure(StatusCode::NOT_FOUND, "That source is not installed".into()))
}

// ── Repositories and sources ──────────────────────────────────────────────────────────────

pub async fn repos(State(app): State<App>) -> Json<Value> {
    Json(json!(app.sources.repositories()))
}

#[derive(Deserialize)]
pub struct RepoUrl {
    url: String,
}

pub async fn add_repo(State(app): State<App>, Json(body): Json<RepoUrl>) -> Answer<Value> {
    let url = body.url.trim();
    if !url.starts_with("https://") && !url.starts_with("http://") {
        return Err(Failure(
            StatusCode::BAD_REQUEST,
            "Paste the repository's full link".into(),
        ));
    }
    let index = app.sources.add_repository(url).await?;
    Ok(Json(json!({ "url": url, "name": index.name })))
}

pub async fn remove_repo(State(app): State<App>, Query(query): Query<RepoUrl>) -> StatusCode {
    app.sources.remove_repository(&query.url);
    StatusCode::NO_CONTENT
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SourceRow {
    /// A string: the id is larger than a JavaScript number holds.
    id: String,
    name: String,
    lang: String,
    version: String,
    repository: String,
    installed: bool,
    has_update: bool,
    nsfw: bool,
}

/// Every anime source the repos offer, merged with what is installed.
pub async fn catalog(State(app): State<App>) -> Json<Value> {
    let catalog = app.sources.catalog(false).await;
    let rows: Vec<SourceRow> = catalog
        .available
        .iter()
        .filter(|a| a.entry.is_supported() && a.entry.types.iter().any(|t| t == "anime"))
        .map(|a| SourceRow {
            id: a.entry.id().to_string(),
            name: a.entry.name.clone(),
            lang: a.entry.lang.clone(),
            version: a.entry.version.clone(),
            repository: a.entry.repository.clone(),
            installed: a.installed.is_some(),
            has_update: a.has_update(),
            nsfw: a.entry.nsfw,
        })
        .collect();
    let failures: Vec<Value> = catalog
        .failures
        .iter()
        .map(|(url, message)| json!({ "url": url, "message": message }))
        .collect();
    Json(json!({ "sources": rows, "failures": failures }))
}

pub async fn sources(State(app): State<App>) -> Json<Value> {
    let installed: Vec<Value> = app
        .sources
        .installed()
        .iter()
        .map(|i| json!({ "id": i.id().to_string(), "name": i.entry.name, "lang": i.entry.lang }))
        .collect();
    let broken: Vec<Value> = app
        .sources
        .broken()
        .iter()
        .map(|b| json!({ "id": b.id.to_string(), "name": b.name, "reason": b.reason }))
        .collect();
    Json(json!({ "sources": installed, "broken": broken }))
}

/// Installs or updates one source from the repos.
pub async fn install(State(app): State<App>, Path(id): Path<String>) -> Result<StatusCode, Failure> {
    let catalog = app.sources.catalog(false).await;
    let entry = catalog
        .available
        .iter()
        .find(|a| a.entry.id().to_string() == id)
        .map(|a| a.entry.clone())
        .ok_or_else(|| Failure(StatusCode::NOT_FOUND, "No repository offers that source".into()))?;
    app.sources.install(&entry).await?;
    Ok(StatusCode::NO_CONTENT)
}

pub async fn uninstall(State(app): State<App>, Path(id): Path<String>) -> Result<StatusCode, Failure> {
    let id = id
        .parse()
        .map_err(|_| Failure(StatusCode::NOT_FOUND, "That source is not installed".into()))?;
    app.sources.uninstall(id)?;
    Ok(StatusCode::NO_CONTENT)
}

// ── Browse, search, titles ────────────────────────────────────────────────────────────────

#[derive(Serialize)]
struct Card {
    url: String,
    title: String,
    cover: Option<String>,
    caption: Option<String>,
}

fn card(app: &App, item: &Value) -> Option<Card> {
    let url = text(item, "url").or_else(|| text(item, "id"))?;
    let title = text(item, "title")?;
    let mut caption = vec![];
    for (key, label) in [("subCount", "Sub"), ("dubCount", "Dub")] {
        if let Some(n) = item.get(key).and_then(Value::as_i64).filter(|n| *n > 0) {
            caption.push(format!("{label} {n}"));
        }
    }
    if caption.is_empty() {
        caption.extend(text(item, "year"));
    }
    Some(Card {
        url,
        title,
        cover: text(item, "cover")
            .or_else(|| text(item, "thumbnail"))
            .and_then(|u| app.links.image(&u)),
        caption: (!caption.is_empty()).then(|| caption.join(" · ")),
    })
}

fn cards(app: &App, items: &Value) -> Vec<Card> {
    items
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|item| card(app, item))
        .collect()
}

pub async fn home(State(app): State<App>, Path(id): Path<String>) -> Answer<Value> {
    let installed = source(&app, &id)?;
    let home = installed.source.get_home(&CallOptions::default()).await?;
    let rows: Vec<Value> = home
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|row| {
            let items = cards(&app, &row["items"]);
            (!items.is_empty()).then(|| json!({ "title": text(row, "title").unwrap_or_default(), "items": items }))
        })
        .collect();
    Ok(Json(json!({ "rows": rows })))
}

#[derive(Deserialize)]
pub struct Search {
    q: String,
    page: Option<u32>,
}

pub async fn search(State(app): State<App>, Path(id): Path<String>, Query(query): Query<Search>) -> Answer<Value> {
    let installed = source(&app, &id)?;
    let words = query.q.trim();
    // Seanime's providers look titles up by AniList id.
    let media = match installed.entry.format {
        RepoFormat::Seanime => anilist::media_for_search(&app.net, words).await,
        _ => None,
    };
    let options = CallOptions {
        media,
        ..Default::default()
    };
    let results = installed
        .source
        .search(words, query.page.unwrap_or(1).max(1), &options)
        .await?;
    Ok(Json(json!({ "items": cards(&app, &results) })))
}

#[derive(Deserialize)]
pub struct Target {
    url: String,
    category: Option<String>,
}

pub async fn title(State(app): State<App>, Path(id): Path<String>, Query(target): Query<Target>) -> Answer<Value> {
    let installed = source(&app, &id)?;
    // Some sources list the episodes of the asked audio only, so the category goes into both calls.
    let options = CallOptions {
        category: category(target.category),
        ..Default::default()
    };
    let detail = installed.source.get_detail(&target.url, &options).await?;
    let mut list = detail["episodes"].as_array().cloned().unwrap_or_default();
    if list.is_empty() {
        list = installed
            .source
            .get_episodes(&target.url, &options)
            .await?
            .as_array()
            .cloned()
            .unwrap_or_default();
    }
    let mut episodes: Vec<(f64, Value)> = list
        .iter()
        .enumerate()
        .filter_map(|(i, e)| {
            let url = text(e, "url")?;
            let number = e.get("number").and_then(Value::as_f64).unwrap_or((i + 1) as f64);
            let episode = json!({
                "url": url,
                "number": number,
                // "Episode 3" as a title only repeats the number.
                "title": text(e, "title").filter(|t| !is_numbered_title(t)),
                "thumbnail": text(e, "thumbnail").and_then(|u| app.links.image(&u)),
                "filler": e.get("filler").and_then(Value::as_bool).unwrap_or(false),
            });
            Some((number, episode))
        })
        .collect();
    episodes.sort_by(|a, b| a.0.total_cmp(&b.0));
    let genres: Vec<&str> = detail["genres"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .collect();
    let image = |key: &str| text(&detail, key).and_then(|u| app.links.image(&u));
    Ok(Json(json!({
        "title": text(&detail, "title"),
        "description": text(&detail, "description"),
        "cover": image("cover"),
        "banner": image("banner").or_else(|| image("background")),
        "status": text(&detail, "status").filter(|s| !s.eq_ignore_ascii_case("unknown")),
        "year": text(&detail, "year"),
        "genres": genres,
        "sourceName": installed.entry.name,
        "hasDub": detail.get("dubCount").and_then(Value::as_i64).unwrap_or(0) > 0,
        "episodes": episodes.into_iter().map(|(_, e)| e).collect::<Vec<_>>(),
    })))
}

fn is_numbered_title(title: &str) -> bool {
    let lower = title.to_ascii_lowercase();
    lower
        .strip_prefix("episode")
        .is_some_and(|rest| !rest.trim().is_empty() && rest.trim().chars().all(|c| c.is_ascii_digit() || c == '.'))
}

fn category(asked: Option<String>) -> Option<String> {
    asked.filter(|c| c == "sub" || c == "dub")
}

// ── Streams ───────────────────────────────────────────────────────────────────────────────

/// An episode's streams a browser can play, best first (the desktop app's ranker).
pub async fn streams(State(app): State<App>, Path(id): Path<String>, Query(target): Query<Target>) -> Answer<Value> {
    let installed = source(&app, &id)?;
    let category = category(target.category);
    let value = installed
        .source
        .get_video_sources(
            &target.url,
            &CallOptions {
                category: category.clone(),
                ..Default::default()
            },
        )
        .await?;
    let found = yorin_media_core::source_stream::parse(&value);
    let preferences = ranker::StreamPreferences {
        kind: category.as_deref().map(|c| StreamKind::parse(Some(c))),
        supports_mkv: false,
        ..Default::default()
    };
    let streams: Vec<Value> = ranker::rank(&found, &preferences)
        .into_iter()
        .filter(|r| r.autoplay())
        .enumerate()
        .map(|(i, ranked)| {
            let s = ranked.stream;
            let headers = s.headers.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
            let token = app.links.token(headers);
            let subtitles: Vec<Value> = s
                .subtitles
                .iter()
                .map(|t| {
                    json!({
                        "label": t.label,
                        "lang": t.lang,
                        "url": app.links.link(&token, &t.url, Some("vtt")),
                        "default": t.is_default.unwrap_or(false),
                    })
                })
                .collect();
            let skips: Vec<Value> = s
                .skips
                .iter()
                .map(|k| json!({ "type": k.kind.as_str(), "startMs": k.start_ms, "endMs": k.end_ms }))
                .collect();
            let container = match s.container {
                StreamContainer::Hls => "hls",
                StreamContainer::Mp4 => "mp4",
                _ => "unknown",
            };
            json!({
                "id": i,
                "label": s.label,
                "quality": s.quality,
                "kind": s.kind.as_str(),
                "container": container,
                "url": app.links.link(&token, &s.url, None),
                "subtitles": subtitles,
                "skips": skips,
            })
        })
        .collect();
    Ok(Json(json!({ "streams": streams })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numbered_titles_are_told_from_names() {
        assert!(is_numbered_title("Episode 12"));
        assert!(is_numbered_title("episode 6.5"));
        assert!(!is_numbered_title("Episode"));
        assert!(!is_numbered_title("Episode 1: The Demo"));
    }
}
