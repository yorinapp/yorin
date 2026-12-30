//! The engine side without JNI: a registry of installed sources, the calls Kotlin makes (JSON in, JSON out) and the
//! mapping between Aidoku's models and the app's (the same as the desktop's `manga/aidoku.rs`, so a title looks the
//! same on every platform). The network, the settings and the log go through [`Host`], which Kotlin implements.

use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
};

use serde_json::{json, Value as Json};
use tokio::runtime::Runtime;
use yorin_aidoku::{
    models::{Manga, MangaPage},
    settings::Setting,
    source::app_id,
    AixError, AixSource, BoxFuture, Network, Package, SettingsStore, SourceEnv, SourceList,
};

/// What the app gives the engine. Every method blocks the calling (non-main) thread.
pub trait Host: Send + Sync + 'static {
    fn fetch(
        &self,
        request: yorin_net::Request,
    ) -> Result<yorin_net::Response, yorin_net::NetError>;
    fn get(&self, source: i64, key: &str) -> Option<String>;
    fn set(&self, source: i64, key: &str, json: Option<&str>);
    fn log(&self, line: &str);
}

struct HostNet(Arc<dyn Host>);

impl Network for HostNet {
    fn send(
        &self,
        request: yorin_net::Request,
    ) -> BoxFuture<Result<yorin_net::Response, yorin_net::NetError>> {
        let host = self.0.clone();
        Box::pin(async move {
            tokio::task::spawn_blocking(move || host.fetch(request))
                .await
                .map_err(|e| yorin_net::NetError::Network(e.to_string()))?
        })
    }
}

struct HostStore {
    host: Arc<dyn Host>,
    source: i64,
}

impl SettingsStore for HostStore {
    fn get(&self, key: &str) -> Option<String> {
        self.host.get(self.source, key)
    }

    fn set(&self, key: &str, json: Option<&str>) {
        self.host.set(self.source, key, json);
    }
}

pub struct Service {
    runtime: Runtime,
    host: Arc<dyn Host>,
    sources: Mutex<HashMap<i64, Arc<AixSource>>>,
}

type Res<T> = Result<T, String>;

fn text(e: AixError) -> String {
    e.to_string()
}

impl Service {
    pub fn new(host: Arc<dyn Host>) -> Res<Service> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("yorin-aidoku")
            .enable_all()
            .build()
            .map_err(|e| e.to_string())?;
        Ok(Service {
            runtime,
            host,
            sources: Mutex::default(),
        })
    }

    fn source(&self, id: i64) -> Res<Arc<AixSource>> {
        self.sources
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(&id)
            .cloned()
            .ok_or_else(|| format!("Source {id} is not loaded"))
    }

    /// Loads a package (replacing a loaded one with the same source) and describes its source.
    /// `extra` is the dynamic settings the package declared when it was installed (`probe`'s answer).
    pub fn open(&self, aix: &[u8], extra: Option<&str>) -> Res<Json> {
        let package = Package::parse(aix).map_err(text)?;
        let extra: Vec<Setting> = match extra.filter(|e| !e.is_empty()) {
            Some(e) => serde_json::from_str(e).map_err(|e| e.to_string())?,
            None => vec![],
        };
        let id = app_id(&package.info.id);
        let env = SourceEnv {
            net: Arc::new(HostNet(self.host.clone())),
            runtime: self.runtime.handle().clone(),
            store: Arc::new(HostStore {
                host: self.host.clone(),
                source: id,
            }),
            log: {
                let host = self.host.clone();
                Arc::new(move |m: &str| host.log(m))
            },
            rate_limits_enabled: true,
        };
        let source = AixSource::new(&package, extra, env).map_err(text)?;
        let info = json!({
            "id": source.id,
            "packageId": package.info.id,
            "name": source.name,
            "lang": source.lang,
            "languages": package.info.languages,
            "version": package.info.version,
            "baseUrl": source.base_url,
            "supportsLatest": source.supports_latest,
            "nsfw": source.nsfw,
            "hasIcon": package.icon.is_some(),
        });
        self.sources
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(source.id, source);
        Ok(info)
    }

    /// Runs the source's `start` once, so a package this engine can't run is refused at install, and returns the
    /// settings it declares at run time (`[]` when none).
    pub fn probe(&self, id: i64) -> Res<Json> {
        let source = self.source(id)?;
        self.runtime.block_on(async {
            source.run(|_| Ok(())).await.map_err(text)?;
            let settings = if source.exports.contains("get_settings") {
                source
                    .run(|i| i.dynamic_settings())
                    .await
                    .unwrap_or_default()
            } else {
                vec![]
            };
            serde_json::to_value(settings).map_err(|e| e.to_string())
        })
    }

    pub fn close(&self, id: i64) {
        self.sources
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&id);
    }

    pub fn image(&self, id: i64, url: &str, image_url: &str) -> Res<Vec<u8>> {
        let source = self.source(id)?;
        self.runtime
            .block_on(source.fetch_image(url, image_url))
            .map_err(text)
    }

    /// One call of the source. `args` is an object; every method is described in `AidokuSource.kt`.
    pub fn call(&self, id: i64, method: &str, args: &Json) -> Res<Json> {
        let source = self.source(id)?;
        let page = args["page"].as_i64().unwrap_or(1).max(1) as i32;
        self.runtime.block_on(async {
            Ok(match method {
                "popular" => page_json(source.popular(page).await.map_err(text)?),
                "latest" => page_json(source.latest(page).await.map_err(text)?),
                "search" => {
                    let query = args["query"].as_str().unwrap_or("");
                    page_json(
                        source
                            .search(page, query, &args["filters"])
                            .await
                            .map_err(text)?,
                    )
                }
                "filters" => source.filters_json().await,
                "update" => {
                    let manga = manga_of(&args["manga"]);
                    let details = args["details"].as_bool().unwrap_or(true);
                    let chapters = args["chapters"].as_bool().unwrap_or(true);
                    let out = source
                        .manga_update(manga, details, chapters)
                        .await
                        .map_err(text)?;
                    let list: Vec<Json> = out
                        .chapters
                        .iter()
                        .flatten()
                        .map(|c| {
                            let (url, name) = source.app_chapter(&out.key, c);
                            json!({
                                "url": url,
                                "name": name,
                                "dateUpload": c.date_uploaded.unwrap_or(0) * 1000,
                                "chapterNumber": c.chapter_number.map(f64::from).unwrap_or(-1.0),
                                "scanlator": join(&c.scanlators),
                            })
                        })
                        .collect();
                    json!({ "manga": details.then(|| manga_json(&out)), "chapters": list })
                }
                "pages" => {
                    let url = args["url"].as_str().unwrap_or("");
                    let name = args["name"].as_str().unwrap_or("");
                    let number = args["number"].as_f64().unwrap_or(-1.0);
                    let pages = source.pages(url, name, number).await.map_err(text)?;
                    Json::Array(
                        pages
                            .into_iter()
                            .map(|p| json!({ "url": p.url, "imageUrl": p.image_url }))
                            .collect(),
                    )
                }
                "settings" => Json::Array(source.settings_view()),
                "setSetting" => {
                    let key = args["key"].as_str().unwrap_or("");
                    source.set_setting(key, &args["value"]).map_err(text)?;
                    Json::Null
                }
                other => return Err(format!("Unknown call {other}")),
            })
        })
    }
}

/// An Aidoku list as JSON, its paths resolved against `list_url`.
pub fn parse_list(data: &[u8], list_url: &str) -> Res<Json> {
    let list = SourceList::parse(data).map_err(text)?;
    let sources: Vec<Json> = list
        .sources
        .iter()
        .filter_map(|s| {
            Some(json!({
                "id": s.id,
                "name": s.name,
                "version": s.version,
                "lang": s.lang(),
                "languages": s.languages,
                "nsfw": s.is_nsfw(),
                "baseUrl": s.base_url,
                "packageUrl": s.package_url(list_url)?,
                "iconUrl": s.icon_url(list_url),
                "appId": app_id(&s.id),
            }))
        })
        .collect();
    Ok(json!({ "name": list.name, "sources": sources }))
}

fn join(list: &Option<Vec<String>>) -> Option<String> {
    list.as_ref()
        .filter(|l| !l.is_empty())
        .map(|l| l.join(", "))
}

/// Aidoku's status (unknown, ongoing, completed, cancelled, hiatus) as the app's.
fn status(aidoku: u64) -> i64 {
    match aidoku {
        1 => 1,
        2 => 2,
        3 => 5,
        4 => 6,
        _ => 0,
    }
}

fn manga_json(m: &Manga) -> Json {
    json!({
        "url": m.key,
        "title": m.title,
        "artist": join(&m.artists),
        "author": join(&m.authors),
        "description": m.description,
        "genre": join(&m.tags),
        "status": status(m.status),
        "thumbnailUrl": m.cover,
        "updateStrategy": if m.update_strategy == 1 { 1 } else { 0 },
    })
}

fn page_json(page: MangaPage) -> Json {
    json!({
        "mangas": page.entries.iter().map(manga_json).collect::<Vec<_>>(),
        "hasNextPage": page.has_next_page,
    })
}

/// The title as the source sees it, from what the app stored.
fn manga_of(m: &Json) -> Manga {
    let text = |k: &str| m[k].as_str().map(str::to_string);
    let split = |k: &str| -> Option<Vec<String>> {
        text(k).map(|v| {
            v.split(',')
                .map(|x| x.trim().to_string())
                .filter(|x| !x.is_empty())
                .collect()
        })
    };
    Manga {
        cover: text("thumbnailUrl"),
        artists: text("artist").map(|a| vec![a]),
        authors: text("author").map(|a| vec![a]),
        description: text("description"),
        tags: split("genre"),
        status: match m["status"].as_i64().unwrap_or(0) {
            1 => 1,
            2 | 4 => 2,
            5 => 3,
            6 => 4,
            _ => 0,
        },
        update_strategy: if m["updateStrategy"].as_i64() == Some(1) {
            1
        } else {
            0
        },
        ..Manga::new(
            m["url"].as_str().unwrap_or(""),
            m["title"].as_str().unwrap_or(""),
        )
    }
}
