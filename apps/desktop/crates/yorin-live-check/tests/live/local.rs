//! The formats this computer runs itself, installed and read through the same crates the app uses.

use std::{collections::HashMap, sync::Arc};

use serde_json::{json, Value};
use yorin_js::{
    models::{SChapter, SManga},
    repo::{self, ShimRepoEntry},
    shims::{ShimBundle, ShimFormat},
};

use crate::common::{image, prefer, step, worst, Check, Ctx, Failure, INSTALL, STEP, TRIES};

/// `no_website`: only sources whose repository entry names no website (their host is known from requests alone).
pub async fn check(ctx: &Ctx, family: &str, url: &str, no_website: bool) -> Check {
    match family {
        "paperback" | "mana" | "suwatte" => shim(ctx, family, url, no_website).await,
        "seanime" => seanime(ctx, url).await,
        "manga" => manga_index(ctx, url).await,
        "aidoku" => aidoku(ctx, url).await,
        "lnreader" | "ireader" => novel(ctx, url).await,
        "nuvio" => nuvio(ctx, url).await,
        "media" => media(ctx, url).await,
        "hayase" => hayase(ctx, url).await,
        other => Err(Failure::new("resolve", format!("no check for the format {other}"))),
    }
}

// MARK: manga (JS host)

fn js_env(ctx: &Ctx) -> yorin_js::HostEnv {
    let mut env = yorin_js::HostEnv::new(Arc::new(ctx.net.clone()), tokio::runtime::Handle::current());
    env.log = Arc::new(|_, _, _| {});
    env
}

/// Popular (else a search), the first title, its chapters, a chapter's pages and the first page's bytes.
async fn read_manga(ctx: &Ctx, script: &str, name: &str) -> Check {
    let env = js_env(ctx);
    let ext = step("install", INSTALL, async {
        tokio::task::block_in_place(|| yorin_js::Extension::load(script, name, env))
    })
    .await?;
    let sources = prefer(ext.sources.clone(), |s| (s.info.nsfw, s.info.lang.clone()));
    let source = sources
        .first()
        .ok_or_else(|| Failure::new("install", "the script has no source"))?;
    let i = source.index;
    let mut listed = step("popular", STEP, ext.popular(i, 1)).await;
    if !matches!(&listed, Ok(p) if !p.mangas.is_empty()) {
        let searched = step("popular", STEP, ext.search(i, 1, "a", &json!([]))).await;
        if searched.is_ok() {
            listed = searched;
        }
    }
    let titles: Vec<SManga> = listed?.mangas;
    let mut last = Failure::new("popular", "no titles");
    for manga in titles.iter().take(3) {
        let run = async {
            let update = step("chapters", STEP, ext.manga_update(i, manga, &[], true, true)).await?;
            let chapter: &SChapter = update
                .chapters
                .last()
                .ok_or_else(|| Failure::new("chapters", "the first title has no chapters"))?;
            let pages = step("pages", STEP, ext.page_list(i, chapter)).await?;
            let mut page = pages
                .first()
                .cloned()
                .ok_or_else(|| Failure::new("pages", "no pages"))?;
            if page.image_url.as_deref().unwrap_or_default().is_empty() {
                page.image_url = Some(step("pages", STEP, ext.image_url(i, &page)).await?);
            }
            let request = step("image", STEP, ext.image_request(i, &page)).await?;
            let body = step(
                "image",
                STEP,
                ctx.bytes(
                    &request.url,
                    request.headers.into_iter().collect(),
                    Some(source.info.base_url.clone()),
                ),
            )
            .await?;
            image(&body)?;
            Ok::<_, Failure>(format!("{} ({} pages)", source.info.name, pages.len()))
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => last = e,
        }
        if last.needs_webview() {
            break;
        }
    }
    Err(Failure::new(last.step, format!("{}: {}", source.info.name, last.error)))
}

async fn shim(ctx: &Ctx, family: &str, url: &str, no_website: bool) -> Check {
    let format = ShimFormat::parse(family).ok_or_else(|| Failure::new("repo", "not a shim format"))?;
    let mut address = url.to_string();
    if format == ShimFormat::Paperback && !address.to_lowercase().ends_with("versioning.json") {
        address = format!("{}/versioning.json", address.trim_end_matches('/'));
    }
    let body = step("repo", STEP, ctx.text(&address)).await?;
    let repository = step("index", STEP, async { repo::parse(format, &body, &address) }).await?;
    let entries: Vec<_> = repository
        .entries
        .into_iter()
        .filter(|e| e.supported && (!no_website || e.website.as_deref().unwrap_or_default().is_empty()))
        .collect();
    if entries.is_empty() {
        return Err(Failure::new("index", "no source it can run"));
    }
    let mut best = None;
    for entry in prefer(entries, |e| (e.nsfw, e.lang.clone()))
        .into_iter()
        .take(TRIES + 3)
    {
        let run = async {
            let code = match (&entry.inline_code, &entry.code_url) {
                (Some(code), _) => code.clone(),
                (None, Some(u)) => step("install", STEP, ctx.text(u)).await?,
                (None, None) => return Err(Failure::new("install", "no code to download")),
            };
            let script = ShimBundle::new(format, entry.entry_json.clone(), &code).script();
            read_manga(ctx, &script, &entry.name).await
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "nothing tried")))
}

fn named(name: &str, e: Failure) -> Failure {
    if e.error.starts_with(name) {
        return e;
    }
    Failure::new(e.step, format!("{name}: {}", e.error))
}

/// A Yorin `index.json` repository.
async fn manga_index(ctx: &Ctx, url: &str) -> Check {
    let body = step("repo", STEP, ctx.text(url)).await?;
    let index: Value = serde_json::from_str(&body).map_err(|e| Failure::new("index", e.to_string()))?;
    let list = index["extensions"]
        .as_array()
        .or_else(|| index.as_array())
        .cloned()
        .unwrap_or_default();
    let base = url::Url::parse(url).map_err(|e| Failure::new("repo", e.to_string()))?;
    let mut best = None;
    let list = prefer(list, |e| {
        (
            e["nsfw"].as_bool().unwrap_or(false),
            e["lang"].as_str().unwrap_or_default().to_string(),
        )
    });
    for entry in list.into_iter().take(TRIES) {
        let name = entry["name"].as_str().unwrap_or("source").to_string();
        let run = async {
            let file = entry["file"]
                .as_str()
                .ok_or_else(|| Failure::new("index", "an entry has no file"))?;
            let code_url = base.join(file).map_err(|e| Failure::new("index", e.to_string()))?;
            let code = step("install", STEP, ctx.text(code_url.as_str())).await?;
            read_manga(ctx, &code, &name).await
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "no sources listed")))
}

// MARK: Aidoku

async fn aidoku(ctx: &Ctx, url: &str) -> Check {
    use yorin_aidoku::{models::Manga, AixSource, Package, SourceEnv, SourceList};
    let body = step("repo", STEP, ctx.text(url)).await?;
    let list = step("index", STEP, async { SourceList::parse(body.as_bytes()) }).await?;
    let entries = prefer(list.sources.clone(), |e| (e.is_nsfw(), e.lang()));
    let mut best = None;
    for entry in entries.into_iter().take(TRIES + 3) {
        let run = async {
            let file = entry
                .package_url(url)
                .ok_or_else(|| Failure::new("index", "an entry has no package"))?;
            let data = step("install", STEP, ctx.bytes(&file, vec![], None)).await?;
            let package = step("install", STEP, async { Package::parse(&data) }).await?;
            let env = SourceEnv {
                net: Arc::new(ctx.net.clone()),
                runtime: tokio::runtime::Handle::current(),
                store: Arc::new(yorin_aidoku::defaults::MemoryStore::default()),
                log: Arc::new(|_: &str| {}),
                rate_limits_enabled: true,
            };
            let source = step("install", INSTALL, async { AixSource::new(&package, vec![], env) }).await?;
            let mut listed = step("popular", STEP, source.popular(1)).await;
            if !matches!(&listed, Ok(p) if !p.entries.is_empty()) {
                let searched = step("popular", STEP, source.search(1, "a", &json!([]))).await;
                if searched.is_ok() {
                    listed = searched;
                }
            }
            let titles: Vec<Manga> = listed?.entries;
            let manga = titles
                .first()
                .cloned()
                .ok_or_else(|| Failure::new("popular", "no titles"))?;
            let update = step("chapters", STEP, source.manga_update(manga, true, true)).await?;
            let chapters = update.chapters.clone().unwrap_or_default();
            let chapter = chapters
                .last()
                .ok_or_else(|| Failure::new("chapters", "the first title has no chapters"))?;
            let (chapter_url, name) = source.app_chapter(&update.key, chapter);
            let number = chapter.chapter_number.map(f64::from).unwrap_or(-1.0);
            let pages = step("pages", STEP, source.pages(&chapter_url, &name, number)).await?;
            let page = pages.first().ok_or_else(|| Failure::new("pages", "no image pages"))?;
            let body = step("image", STEP, source.fetch_image(&page.url, &page.image_url)).await?;
            image(&body)?;
            Ok::<_, Failure>(format!("{} ({} pages)", entry.name, pages.len()))
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "no sources listed")))
}

// MARK: novels

async fn novel(ctx: &Ctx, url: &str) -> Check {
    use yorin_novel::manager::{Manager, MemoryRepoStore};
    let mut env = yorin_novel::HostEnv::new(
        Arc::new(ctx.net.clone()),
        Arc::new(yorin_novel::MemoryStorage::default()),
        tokio::runtime::Handle::current(),
    );
    env.log = Arc::new(|_, _, _| {});
    let manager = Manager::new(ctx.dir.join("novels"), Arc::new(MemoryRepoStore::default()), env);
    let index = step("repo", STEP, manager.add_repository(url)).await?;
    let entries = prefer(index.entries.clone(), |p| (false, p.lang.clone()));
    let mut best = None;
    for entry in entries.into_iter().take(TRIES + 3) {
        let run = async {
            let installed = step("install", INSTALL, manager.install(&entry)).await?;
            let engine = &installed.engine;
            let mut listed = step("popular", STEP, engine.popular_novels(1, false, None)).await;
            if !matches!(&listed, Ok(l) if !l.is_empty()) {
                let searched = step("popular", STEP, engine.search_novels("a", 1)).await;
                if searched.is_ok() {
                    listed = searched;
                }
            }
            let titles = listed?;
            let first = titles.first().ok_or_else(|| Failure::new("popular", "no titles"))?;
            let novel = step("details", STEP, engine.parse_novel(&first.path)).await?;
            let mut chapters = novel.chapters.clone();
            if chapters.is_empty() {
                chapters = step("chapters", STEP, engine.parse_page(&first.path, "1")).await?;
            }
            let chapter = chapters
                .first()
                .ok_or_else(|| Failure::new("chapters", "the first title has no chapters"))?;
            let text = step("pages", STEP, engine.parse_chapter(&chapter.path)).await?;
            if text.trim().len() < 20 {
                return Err(Failure::new("pages", "the chapter's text is empty"));
            }
            Ok::<_, Failure>(format!("{} ({} chars)", entry.name, text.len()))
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "no plugins listed")))
}

// MARK: Nuvio and SkyStream

async fn nuvio(ctx: &Ctx, url: &str) -> Check {
    use yorin_nuvio::{manifest, skystream, HostEnv, MediaType, Provider, RunGlobals, StreamRequest};
    let fetch = |u: String| async move { ctx.text(&u).await };
    let repository = step("repo", STEP, skystream::load_repository(url, fetch)).await?;
    let providers: Vec<_> = repository
        .manifest
        .providers
        .iter()
        .filter(|p| p.enabled && !p.disabled_on("desktop"))
        .cloned()
        .collect();
    let providers = prefer(providers, |p| {
        (false, p.content_language.first().cloned().unwrap_or_default())
    });
    let mut env = HostEnv::new(Arc::new(ctx.net.clone()), tokio::runtime::Handle::current());
    env.log = Arc::new(|_, _, _| {});
    env.limits.provider_timeout = std::time::Duration::from_secs(30);
    let mut best = None;
    for entry in providers.iter().take(8) {
        let tv = !entry.supports(MediaType::Movie);
        let (request, title) = if tv {
            (StreamRequest::episode("1396", 1, 1), "Breaking Bad")
        } else {
            (StreamRequest::movie("550"), "Fight Club")
        };
        let run = async {
            let script_url = manifest::provider_url(&repository.url, &entry.filename)
                .ok_or_else(|| Failure::new("install", "the provider has no script"))?;
            let script = step("install", STEP, ctx.bytes(&script_url, vec![], None)).await?;
            let script = if entry.skystream.is_some() {
                skystream::plugin_js(&script).map_err(|e| Failure::new("install", e))?
            } else {
                String::from_utf8_lossy(&script).into_owned()
            };
            let provider = Provider::from_entry(entry.id.clone(), entry, &script);
            let globals = RunGlobals {
                title: entry.skystream.as_ref().map(|_| skystream::TitleHint {
                    title: title.into(),
                    ..Default::default()
                }),
                ..Default::default()
            };
            let streams = step("streams", STEP, yorin_nuvio::run(&env, &provider, &request, &globals)).await?;
            if streams.is_empty() {
                return Err(Failure::new("streams", "no streams for the test title"));
            }
            let mut last = Failure::new("stream", "no stream answered");
            for stream in streams.iter().take(3) {
                if stream.is_torrent() {
                    return Ok(format!("{} (torrent)", entry.name));
                }
                match ctx
                    .answers(&stream.url, stream.headers.clone().into_iter().collect())
                    .await
                {
                    Ok(()) => return Ok(format!("{} ({} streams)", entry.name, streams.len())),
                    Err(e) => last = e,
                }
            }
            Err(last)
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "no provider to run")))
}

// MARK: anime sources (media host)

fn media_env(ctx: &Ctx) -> yorin_media_src::HostEnv {
    let mut env = yorin_media_src::HostEnv::new(Arc::new(ctx.net.clone()), tokio::runtime::Handle::current());
    env.log = Arc::new(|_, _, _| {});
    env
}

fn media_manager(ctx: &Ctx) -> yorin_media_src::manager::Manager {
    yorin_media_src::manager::Manager::new(
        ctx.dir.join("media"),
        Arc::new(yorin_media_src::manager::MemoryRepoStore::default()),
        Arc::new(yorin_media_src::MemorySettings::default()),
        media_env(ctx),
    )
}

fn list_of(v: &Value) -> Vec<Value> {
    v.as_array()
        .or_else(|| v["items"].as_array())
        .or_else(|| v["results"].as_array())
        .cloned()
        .unwrap_or_default()
}

/// Search, the first title, its episodes, an episode's streams, and the first one that answers.
async fn read_media(ctx: &Ctx, installed: &yorin_media_src::manager::Installed) -> Check {
    let source = &installed.source;
    let options = yorin_media_src::CallOptions::default();
    let mut titles = vec![];
    for query in ["one piece", "a"] {
        titles = list_of(&step("popular", STEP, source.search(query, 1, &options)).await?);
        if !titles.is_empty() {
            break;
        }
    }
    let url = titles
        .first()
        .and_then(|t| t["url"].as_str())
        .ok_or_else(|| Failure::new("popular", "no titles"))?;
    let detail = step("details", STEP, source.get_detail(url, &options)).await?;
    let mut episodes = list_of(&detail["episodes"]);
    if episodes.is_empty() {
        episodes = list_of(&step("chapters", STEP, source.get_episodes(url, &options)).await?);
    }
    let episode = episodes
        .first()
        .and_then(|e| e["url"].as_str())
        .ok_or_else(|| Failure::new("chapters", "no episodes"))?;
    let streams = list_of(&step("streams", STEP, source.get_video_sources(episode, &options)).await?);
    let mut last = Failure::new("streams", "no streams");
    for stream in streams.iter().take(3) {
        let Some(u) = stream["url"].as_str() else { continue };
        let headers: HashMap<String, String> = serde_json::from_value(stream["headers"].clone()).unwrap_or_default();
        match ctx.answers(u, headers.into_iter().collect()).await {
            Ok(()) => return Ok(format!("{} ({} streams)", installed.entry.name, streams.len())),
            Err(e) => last = e,
        }
    }
    Err(last)
}

async fn media(ctx: &Ctx, url: &str) -> Check {
    let manager = media_manager(ctx);
    let index = step("repo", STEP, manager.add_repository(url)).await?;
    let entries = prefer(index.entries.clone(), |e| (e.nsfw, e.lang.clone()));
    let mut best = None;
    for entry in entries.into_iter().take(TRIES + 3) {
        let run = async {
            let installed = step("install", INSTALL, manager.install(&entry)).await?;
            read_media(ctx, &installed).await
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "no sources listed")))
}

/// A marketplace row names only its manifest, as the app reads it before installing.
async fn complete(ctx: &Ctx, e: &ShimRepoEntry) -> Result<(ShimRepoEntry, String, String), Failure> {
    if let Some(address) = repo::seanime_manifest_address(e) {
        let body = step("install", STEP, ctx.text(&address)).await?;
        let full = step("install", STEP, async {
            repo::seanime_from_manifest(e, &body, &address)
        })
        .await?;
        return Ok((full, body, address));
    }
    let stored: Value = serde_json::from_str(&e.entry_json).unwrap_or_default();
    let address = stored["manifestUrl"].as_str().unwrap_or_default().to_string();
    Ok((e.clone(), stored["manifest"].to_string(), address))
}

/// A Seanime marketplace holds manga providers, streaming providers and torrent providers: the first kind that reads.
async fn seanime(ctx: &Ctx, url: &str) -> Check {
    let body = step("repo", STEP, ctx.text(url)).await?;
    let repository = step("index", STEP, async { repo::parse(ShimFormat::Seanime, &body, url) }).await?;
    let entries: Vec<_> = repository.entries.into_iter().filter(|e| e.supported).collect();
    if entries.is_empty() {
        return Err(Failure::new("index", "no source it can run (plugins only)"));
    }
    let entries = prefer(entries, |e| (e.nsfw, e.lang.clone()));
    let kind = |k: &str| {
        entries
            .iter()
            .filter(|e| e.seanime_kind.as_deref().unwrap_or("manga") == k)
            .take(TRIES)
            .collect::<Vec<_>>()
    };
    let mut best = None;
    for entry in kind("manga") {
        let run = async {
            let (entry, _, _) = complete(ctx, entry).await?;
            let code = match (&entry.inline_code, &entry.code_url) {
                (Some(code), _) => code.clone(),
                (None, Some(u)) => step("install", STEP, ctx.text(u)).await?,
                (None, None) => return Err(Failure::new("install", "no code to download")),
            };
            let script = ShimBundle::new(ShimFormat::Seanime, entry.entry_json.clone(), &code).script();
            read_manga(ctx, &script, &entry.name).await
        };
        match run.await {
            Ok(done) => return Ok(format!("manga {done}")),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    let manager = media_manager(ctx);
    for entry in kind("stream") {
        let run = async {
            let (_, text, address) = complete(ctx, entry).await?;
            let installed = step(
                "install",
                INSTALL,
                manager.install_seanime_stream(&text, &address, None),
            )
            .await?;
            read_media(ctx, &installed).await
        };
        match run.await {
            Ok(done) => return Ok(format!("stream {done}")),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "only torrent providers or plugins")))
}

async fn hayase(ctx: &Ctx, url: &str) -> Check {
    use yorin_media_src::hayase::{HayaseManager, HayaseQuery};
    let manager = HayaseManager::new(
        ctx.dir.join("hayase"),
        Arc::new(yorin_media_src::MemorySettings::default()),
        media_env(ctx),
    );
    let manifest = step("repo", STEP, manager.add_manifest(url)).await?;
    let entries: Vec<_> = manifest
        .entries
        .iter()
        .filter(|e| e.supported && (e.kind == "torrent" || e.kind == "webseed"))
        .cloned()
        .collect();
    if entries.is_empty() {
        return Err(Failure::new("index", "no torrent or web-seed source"));
    }
    let query = HayaseQuery {
        anilist_id: Some(21459),
        titles: vec!["Boku no Hero Academia".into(), "My Hero Academia".into()],
        episode: Some(1),
        episode_count: Some(13),
        ..Default::default()
    };
    let mut best = None;
    for entry in entries.into_iter().take(TRIES + 3) {
        let run = async {
            let installed = step("install", INSTALL, manager.install(&entry, url)).await?;
            let host = installed.host.as_ref().ok_or_else(|| {
                Failure::new(
                    "install",
                    installed.problem.clone().unwrap_or_else(|| "did not load".into()),
                )
            })?;
            let value = step("streams", STEP, host.invoke("single", json!([query.json()]))).await?;
            let offers = yorin_media_src::hayase::HayaseOffers::read(&value, &entry.name);
            if !offers.torrents.is_empty() {
                return Ok(format!("{} ({} torrents)", entry.name, offers.torrents.len()));
            }
            let direct = offers
                .direct
                .first()
                .and_then(|d| d["url"].as_str())
                .ok_or_else(|| Failure::new("streams", "no offers for the test episode"))?;
            ctx.answers(direct, vec![]).await?;
            Ok::<_, Failure>(format!("{} (direct)", entry.name))
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&entry.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "nothing tried")))
}
