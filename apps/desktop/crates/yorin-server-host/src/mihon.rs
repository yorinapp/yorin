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
    /// A novel source (Shosetsu, IReader, Tsundoku): Novels lists it, Manga never does.
    #[serde(default)]
    pub novel: bool,
    /// `kotatsu`, `shosetsu` or `ireader` for a hosted source.
    #[serde(default)]
    pub format: Option<String>,
    /// Ids the server listed the source under before (IReader's own id): what is saved under one moves to `id`.
    #[serde(default)]
    pub legacy_ids: Vec<String>,
}

/// The manga sources in the host's `installed` answer. `nsfw` is the extension's content warning (`SAFE`, `MIXED` or
/// `NSFW`): adult for the last two, as on iOS.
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
            .is_some_and(|w| w.eq_ignore_ascii_case("nsfw") || w.eq_ignore_ascii_case("mixed"));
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
                novel: s.get("novel").and_then(Value::as_bool).unwrap_or(false),
                format: s.get("format").and_then(Value::as_str).map(String::from),
                legacy_ids: s
                    .get("legacyIds")
                    .and_then(Value::as_array)
                    .into_iter()
                    .flatten()
                    .filter_map(|v| v.as_str().filter(|i| i.parse::<i64>().is_ok()).map(String::from))
                    .collect(),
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

/// The `args` of a `pageText` call.
pub fn page_text_args(source: &str, page: &HostPage) -> Value {
    json!({
        "source": source,
        "page": { "index": page.index, "url": page.url, "imageUrl": page.image_url },
    })
}

/// A novel chapter's HTML: the pages' texts joined in order.
pub fn join_page_texts(texts: &[String]) -> String {
    texts.join("\n")
}

/// The chapters of a novel source come newest first; Novels lists them oldest first.
pub fn oldest_first(mut chapters: Vec<HostChapter>) -> Vec<HostChapter> {
    chapters.reverse();
    chapters
}

/// A `preferences` answer (`{preferences: [...]}`) as the source settings sheet's form (`[{key, title, kind, value,
/// options?, subtitle?}]`, the shape Aidoku's settings use). Categories are flattened; entries the sheet can't show
/// (disabled or hidden) are dropped.
pub fn preferences_form(answer: &Value) -> Vec<Value> {
    fn walk(list: &[Value], out: &mut Vec<Value>) {
        for p in list {
            if p.get("visible").and_then(Value::as_bool) == Some(false) {
                continue;
            }
            let text = |k: &str| p.get(k).and_then(Value::as_str).map(String::from);
            let key = text("key").unwrap_or_default();
            let title = text("title").unwrap_or_else(|| key.clone());
            let summary = text("summary");
            let options = || {
                let names = p.get("entries").and_then(Value::as_array).cloned().unwrap_or_default();
                let values = p
                    .get("entryValues")
                    .and_then(Value::as_array)
                    .cloned()
                    .unwrap_or_default();
                values
                    .iter()
                    .zip(names.iter().chain(std::iter::repeat(&Value::Null)))
                    .map(|(v, n)| json!({ "value": v, "title": n.as_str().or(v.as_str()).unwrap_or_default() }))
                    .collect::<Vec<_>>()
            };
            let (kind, value, opts) = match p.get("type").and_then(Value::as_str) {
                Some("category") => {
                    if let Some(inner) = p.get("preferences").and_then(Value::as_array) {
                        walk(inner, out);
                    }
                    continue;
                }
                Some("switch" | "checkBox") => ("toggle", p.get("value").cloned().unwrap_or(json!(false)), None),
                Some("list") => (
                    "select",
                    p.get("value").cloned().unwrap_or(Value::Null),
                    Some(options()),
                ),
                Some("multiSelectList") => (
                    "multi-select",
                    p.get("values").cloned().unwrap_or(json!([])),
                    Some(options()),
                ),
                Some("editText") => ("text", p.get("value").cloned().unwrap_or(Value::Null), None),
                _ => continue,
            };
            if key.is_empty() || p.get("enabled").and_then(Value::as_bool) == Some(false) {
                continue;
            }
            let mut row = json!({ "key": key, "title": title, "kind": kind, "value": value, "subtitle": summary });
            if let Some(o) = opts {
                row["options"] = json!(o);
            }
            out.push(row);
        }
    }
    let mut out = vec![];
    if let Some(list) = answer.get("preferences").and_then(Value::as_array) {
        walk(list, &mut out);
    }
    out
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

    /// A source's settings as the settings sheet's form, after setting `set` (`{key: value}`) when given.
    pub async fn mihon_preferences(&self, source: &str, set: Option<Value>) -> Result<Vec<Value>, BridgeError> {
        let mut args = json!({ "source": source });
        if let Some(set) = set {
            args["set"] = set;
        }
        Ok(preferences_form(&self.call("preferences", args).await?))
    }

    /// A novel page's text (`pageText`; HTML, or plain text with one `<p>` per blank-line block).
    pub async fn mihon_page_text(&self, source: &str, page: &HostPage) -> Result<String, BridgeError> {
        let answer = self.call("pageText", page_text_args(source, page)).await?;
        Ok(answer
            .get("text")
            .and_then(Value::as_str)
            .map(String::from)
            .or_else(|| answer.as_str().map(String::from))
            .unwrap_or_default())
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
          {"pkgName": "eu.kanade.tachiyomi.extension.en.example", "family": "manga", "contentWarning": "SAFE",
           "sources": [
             {"id": "123456789", "name": "Example", "lang": "en", "supportsLatest": true,
              "pkgName": "eu.kanade.tachiyomi.extension.en.example", "family": "manga", "configurable": true,
              "baseUrl": "https://example.org"},
             {"id": "not a number", "name": "Odd", "lang": "en"}]},
          {"pkgName": "eu.kanade.tachiyomi.animeextension.en.a", "family": "anime",
           "sources": [{"id": "9", "name": "Anime", "lang": "en", "family": "anime"}]},
          {"pkgName": "eu.kanade.tachiyomi.extension.all.adult", "family": "manga", "contentWarning": "NSFW",
           "sources": [{"id": "-77", "name": "Adult", "lang": "all", "supportsLatest": false}]},
          {"pkgName": "eu.kanade.tachiyomi.extension.all.mixed", "family": "manga", "contentWarning": "MIXED",
           "sources": [{"id": "78", "name": "Mixed", "lang": "all"}]}
        ])
    }

    #[test]
    fn kotatsu_style_preferences_become_the_settings_form() {
        let answer = json!({"preferences": [
          {"type":"editText","key":"domain","title":"Domain","summary":"x","value":"a.example","enabled":true,"visible":true},
          {"type":"category","key":"c","title":"More","preferences":[
            {"type":"switch","key":"show_suspicious","title":"Suspicious","value":true,"enabled":true,"visible":true},
            {"type":"list","key":"q","title":"Q","entries":["Low","High"],"entryValues":["l","h"],"value":"h"}]},
          {"type":"preference","key":"about","title":"About"}]});
        let form = preferences_form(&answer);
        let kinds: Vec<_> = form.iter().map(|r| r["kind"].as_str().unwrap()).collect();
        assert_eq!(kinds, ["text", "toggle", "select"]);
        assert_eq!(form[2]["options"][1], json!({"value":"h","title":"High"}));
    }

    #[test]
    fn novel_sources_are_flagged_and_chapters_read_oldest_first() {
        let list = parse_installed(&json!([{"pkgName":"shosetsu:a","family":"manga","sources":[
          {"id":"5","name":"N","lang":"en","novel":true,"format":"shosetsu"}]}]));
        assert!(list[0].novel && list[0].legacy_ids.is_empty());
        let moved = parse_installed(&json!([{"pkgName":"ireader:a","family":"manga","sources":[
          {"id":"9","name":"N","novel":true,"format":"ireader","legacyIds":["5","x"]}]}]));
        assert_eq!(moved[0].legacy_ids, vec!["5".to_string()]);
        assert_eq!(list[0].format.as_deref(), Some("shosetsu"));
        let chapters = vec![
            HostChapter {
                name: "2".into(),
                ..Default::default()
            },
            HostChapter {
                name: "1".into(),
                ..Default::default()
            },
        ];
        assert_eq!(oldest_first(chapters)[0].name, "1");
        assert_eq!(
            join_page_texts(&["<p>a</p>".into(), "<p>b</p>".into()]),
            "<p>a</p>\n<p>b</p>"
        );
    }

    #[test]
    fn lists_only_manga_sources_with_numeric_ids() {
        let list = parse_installed(&installed());
        assert_eq!(list.len(), 3);
        assert_eq!(list[0].id, "123456789");
        assert!(list[0].supports_latest && list[0].configurable && !list[0].nsfw);
        assert_eq!(list[0].base_url.as_deref(), Some("https://example.org"));
        assert_eq!((list[1].id.as_str(), list[1].nsfw), ("-77", true));
        assert!(list[2].nsfw);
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
