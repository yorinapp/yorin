//! Mihon manga sources through the server's extension host (`POST <token>/mihon/call`), as Android's
//! `YorinMihonSource` does: the extension runs on the server, and every call here is one `mihon/call` method
//! (`sources`, `popular`, `latest`, `search`, `filters`, `details`, `chapters`, `pages`, `image`).
//!
//! Source ids are the extensions' own (`HostSource::id`, a signed 64-bit number as text), so the same extension on a
//! phone and here is the same source for the library. Plain data types: the app turns them into its own models.

use base64::{engine::general_purpose::STANDARD, Engine as _};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::bridge::{Bridge, BridgeError};

/// A manga source of an installed extension (`installed` / `sources`, manga family only).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostSource {
    /// The source's own id (the extension's `Source.id`).
    pub id: String,
    pub name: String,
    pub lang: String,
    pub supports_latest: bool,
    pub pkg_name: String,
    pub base_url: Option<String>,
    pub nsfw: bool,
    pub configurable: bool,
    /// The extension's icon from the repository it was installed from.
    #[serde(default)]
    pub icon_url: Option<String>,
}

/// The manga sources in the host's `installed` answer. `nsfw` is the extension's content warning.
pub fn parse_installed(installed: &Value) -> Vec<HostSource> {
    let mut out = vec![];
    let Some(list) = installed.as_array() else {
        return out;
    };
    for ext in list {
        if ext.get("family").and_then(Value::as_str) != Some("manga") {
            continue;
        }
        let pkg = ext.get("pkgName").and_then(Value::as_str).unwrap_or_default();
        let nsfw = ext
            .get("contentWarning")
            .and_then(Value::as_str)
            .is_some_and(|w| !w.eq_ignore_ascii_case("none") && !w.is_empty());
        for s in ext.get("sources").and_then(Value::as_array).into_iter().flatten() {
            if s.get("family").and_then(Value::as_str).is_some_and(|f| f != "manga") {
                continue;
            }
            let Some(id) = s.get("id").and_then(Value::as_str).filter(|i| i.parse::<i64>().is_ok()) else {
                continue;
            };
            out.push(HostSource {
                id: id.to_string(),
                name: s.get("name").and_then(Value::as_str).unwrap_or(id).to_string(),
                lang: s.get("lang").and_then(Value::as_str).unwrap_or_default().to_string(),
                supports_latest: s.get("supportsLatest").and_then(Value::as_bool).unwrap_or(false),
                pkg_name: s.get("pkgName").and_then(Value::as_str).unwrap_or(pkg).to_string(),
                base_url: s
                    .get("baseUrl")
                    .and_then(Value::as_str)
                    .filter(|u| !u.is_empty())
                    .map(String::from),
                nsfw,
                configurable: s.get("configurable").and_then(Value::as_bool).unwrap_or(false),
                icon_url: None,
            });
        }
    }
    out
}

/// A title as the host sends and takes it back.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct HostManga {
    pub url: Option<String>,
    pub title: Option<String>,
    pub artist: Option<String>,
    pub author: Option<String>,
    pub description: Option<String>,
    pub genre: Option<String>,
    pub status: i32,
    pub thumbnail_url: Option<String>,
    pub initialized: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct HostMangasPage {
    pub mangas: Vec<HostManga>,
    pub has_next_page: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct HostChapter {
    pub url: String,
    pub name: String,
    pub date_upload: i64,
    pub chapter_number: f32,
    pub scanlator: Option<String>,
}

/// One page of a chapter: `url` (the page's own address) and `image_url` (the image, when already known).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct HostPage {
    pub index: i32,
    pub url: String,
    pub image_url: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct HostImage {
    data: String,
}

/// `popular`, `latest` or `search`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Browse {
    Popular,
    Latest,
    Search,
}

fn unreadable(e: impl std::fmt::Display) -> BridgeError {
    BridgeError::Unreadable(e.to_string())
}

/// The `args` of a browse call. `filters` are the filter sheet's JSON with the user's states (an array), or null.
pub fn browse_args(source: &str, kind: Browse, page: u32, query: &str, filters: &Value) -> Value {
    let mut args = json!({ "source": source, "page": page.max(1) });
    if kind == Browse::Search {
        args["query"] = json!(query);
        if filters.as_array().is_some_and(|f| !f.is_empty()) {
            args["filters"] = filters.clone();
        }
    }
    args
}

/// A title as the host takes it (`details`, `chapters`).
pub fn manga_arg(m: &HostManga) -> Value {
    json!({
        "url": m.url.clone().unwrap_or_default(),
        "title": m.title.clone().unwrap_or_default(),
        "artist": m.artist,
        "author": m.author,
        "description": m.description,
        "genre": m.genre,
        "status": m.status,
        "thumbnailUrl": m.thumbnail_url,
        "initialized": m.initialized,
    })
}

pub fn chapter_arg(c: &HostChapter) -> Value {
    json!({
        "url": c.url,
        "name": c.name,
        "dateUpload": c.date_upload,
        "chapterNumber": c.chapter_number,
        "scanlator": c.scanlator,
    })
}

/// The `args` of an `image` call: a page, or a bare image address (a cover).
pub fn image_args(source: &str, page: &HostPage) -> Value {
    json!({
        "source": source,
        "page": { "index": page.index, "url": page.url, "imageUrl": page.image_url },
    })
}

/// The bytes in an `image` answer (`{contentType, data}` with base64 data).
pub fn parse_image(answer: &Value) -> Result<Vec<u8>, BridgeError> {
    let image: HostImage = serde_json::from_value(answer.clone()).map_err(unreadable)?;
    STANDARD.decode(image.data.as_bytes()).map_err(unreadable)
}

impl Bridge {
    /// The manga sources of the extensions installed on the server.
    pub async fn mihon_sources(&self) -> Result<Vec<HostSource>, BridgeError> {
        Ok(parse_installed(&self.call("installed", json!({})).await?))
    }

    pub async fn mihon_browse(
        &self,
        source: &str,
        kind: Browse,
        page: u32,
        query: &str,
        filters: &Value,
    ) -> Result<HostMangasPage, BridgeError> {
        let method = match kind {
            Browse::Popular => "popular",
            Browse::Latest => "latest",
            Browse::Search => "search",
        };
        let answer = self
            .call(method, browse_args(source, kind, page, query, filters))
            .await?;
        serde_json::from_value(answer).map_err(unreadable)
    }

    /// The source's filter list as the filter sheet draws it (the host's JSON is the same shape).
    pub async fn mihon_filters(&self, source: &str) -> Result<Value, BridgeError> {
        self.call("filters", json!({ "source": source })).await
    }

    pub async fn mihon_details(&self, source: &str, manga: &HostManga) -> Result<HostManga, BridgeError> {
        let answer = self
            .call("details", json!({ "source": source, "manga": manga_arg(manga) }))
            .await?;
        serde_json::from_value(answer).map_err(unreadable)
    }

    pub async fn mihon_chapters(&self, source: &str, manga: &HostManga) -> Result<Vec<HostChapter>, BridgeError> {
        let answer = self
            .call("chapters", json!({ "source": source, "manga": manga_arg(manga) }))
            .await?;
        serde_json::from_value(answer).map_err(unreadable)
    }

    pub async fn mihon_pages(&self, source: &str, chapter: &HostChapter) -> Result<Vec<HostPage>, BridgeError> {
        let answer = self
            .call("pages", json!({ "source": source, "chapter": chapter_arg(chapter) }))
            .await?;
        serde_json::from_value(answer).map_err(unreadable)
    }

    /// An image through the extension (it adds the Referer and headers the site wants).
    pub async fn mihon_image(&self, source: &str, page: &HostPage) -> Result<Vec<u8>, BridgeError> {
        parse_image(&self.call("image", image_args(source, page)).await?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn installed() -> Value {
        json!([
          {"pkgName": "eu.kanade.tachiyomi.extension.en.example", "family": "manga", "contentWarning": "None",
           "sources": [
             {"id": "123456789", "name": "Example", "lang": "en", "supportsLatest": true,
              "pkgName": "eu.kanade.tachiyomi.extension.en.example", "family": "manga", "configurable": true,
              "baseUrl": "https://example.org"},
             {"id": "not a number", "name": "Odd", "lang": "en"}]},
          {"pkgName": "eu.kanade.tachiyomi.animeextension.en.a", "family": "anime",
           "sources": [{"id": "9", "name": "Anime", "lang": "en", "family": "anime"}]},
          {"pkgName": "eu.kanade.tachiyomi.extension.all.adult", "family": "manga", "contentWarning": "Nsfw",
           "sources": [{"id": "-77", "name": "Adult", "lang": "all", "supportsLatest": false}]}
        ])
    }

    #[test]
    fn lists_only_manga_sources_with_numeric_ids() {
        let list = parse_installed(&installed());
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].id, "123456789");
        assert!(list[0].supports_latest && list[0].configurable && !list[0].nsfw);
        assert_eq!(list[0].base_url.as_deref(), Some("https://example.org"));
        assert_eq!((list[1].id.as_str(), list[1].nsfw), ("-77", true));
        assert_eq!(parse_installed(&json!({})), vec![]);
    }

    #[test]
    fn browse_args_carry_the_query_and_filters_only_for_search() {
        let filters = json!([{"type": "text", "name": "Author", "state": "x"}]);
        let popular = browse_args("1", Browse::Popular, 0, "ignored", &filters);
        assert_eq!(popular, json!({"source": "1", "page": 1}));
        let search = browse_args("1", Browse::Search, 3, "one piece", &filters);
        assert_eq!(search["query"], "one piece");
        assert_eq!(search["page"], 3);
        assert_eq!(search["filters"], filters);
        assert!(browse_args("1", Browse::Search, 1, "q", &Value::Null)
            .get("filters")
            .is_none());
    }

    #[test]
    fn a_page_answer_reads_with_missing_fields() {
        let p: HostMangasPage = serde_json::from_value(json!({
            "mangas": [{"url": "/m/1", "title": "One", "status": 1, "thumbnailUrl": "https://c/1.jpg"}, {"url": "/m/2"}],
            "hasNextPage": true
        }))
        .unwrap();
        assert!(p.has_next_page);
        assert_eq!(p.mangas[0].thumbnail_url.as_deref(), Some("https://c/1.jpg"));
        assert_eq!(p.mangas[1].title, None);
    }

    #[test]
    fn images_are_decoded_from_base64() {
        let bytes = parse_image(&json!({"contentType": "image/png", "data": "iVBORw0K"})).unwrap();
        assert_eq!(bytes, vec![0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a]);
        assert!(parse_image(&json!({"nope": 1})).is_err());
    }

    #[test]
    fn a_page_goes_back_as_the_host_sent_it() {
        let args = image_args(
            "5",
            &HostPage {
                index: 2,
                url: "u".into(),
                image_url: Some("https://i/2.png".into()),
            },
        );
        assert_eq!(args["page"]["imageUrl"], "https://i/2.png");
        assert_eq!(args["page"]["index"], 2);
    }
}
