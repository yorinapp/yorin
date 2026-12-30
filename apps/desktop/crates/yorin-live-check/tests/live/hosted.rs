//! The formats the Yorin server runs (`YORIN_LIVE_SERVER`), through the desktop's own bridge to it.

use std::{collections::HashSet, sync::Arc};

use serde_json::{json, Value};
use yorin_server_host::{
    bridge::{Bridge, ServerExtension},
    mihon::{Browse, HostSource},
};

use crate::common::{image, prefer, step, worst, Check, Ctx, Failure, INSTALL, STEP, TRIES};

fn bridge(ctx: &Ctx) -> Result<Bridge, Failure> {
    let base = std::env::var("YORIN_LIVE_SERVER")
        .map_err(|_| Failure::new("repo", "no Yorin server (set YORIN_LIVE_SERVER)"))?;
    Ok(Bridge::new(Arc::clone(&ctx.user), base))
}

pub async fn check(ctx: &Ctx, family: &str, url: &str) -> Check {
    let bridge = bridge(ctx)?;
    match family {
        "cloudstream" => addon_family(ctx, &bridge, url, true).await,
        "aniyomi" => addon_family(ctx, &bridge, url, false).await,
        _ => manga(&bridge, family, url).await,
    }
}

fn named(name: &str, e: Failure) -> Failure {
    Failure::new(e.step, format!("{name}: {}", e.error))
}

fn extensions(list: Vec<ServerExtension>) -> Vec<ServerExtension> {
    let adult = |e: &ServerExtension| {
        let words = format!("{} {}", e.name, e.kinds.join(" ")).to_lowercase();
        ["nsfw", "hentai", "porn", "xxx", "18+"]
            .iter()
            .any(|w| words.contains(w))
    };
    // A reader for the user's own server has nothing to show without one.
    let own_server = |e: &ServerExtension| {
        let name = e.name.to_lowercase();
        [
            "kavita",
            "komga",
            "jellyfin",
            "suwayomi",
            "lanraragi",
            "stump",
            "comicslate",
            "plex",
            "emby",
            "autoembed",
        ]
        .iter()
        .any(|w| name.contains(w))
    };
    let list: Vec<_> = list.into_iter().filter(|e| !e.down && !own_server(e)).collect();
    prefer(list, |e| (adult(e), e.language.clone().unwrap_or_default()))
}

// MARK: manga and novels

async fn manga(bridge: &Bridge, family: &str, url: &str) -> Check {
    let hosted = matches!(family, "kotatsu" | "shosetsu" | "ireader");
    let repository = if hosted {
        step("repo", INSTALL, bridge.hosted_repo(family, url)).await?
    } else {
        step("repo", INSTALL, bridge.mihon_repo(url)).await?
    };
    let list = extensions(repository.extensions);
    if list.is_empty() {
        return Err(Failure::new("index", "the repository lists no extensions"));
    }
    let mut best = None;
    for ext in list.into_iter().take(TRIES + 3) {
        let run = async {
            let before: HashSet<String> = step("install", STEP, bridge.mihon_sources())
                .await?
                .into_iter()
                .map(|s| s.id)
                .collect();
            if hosted {
                step("install", INSTALL, bridge.hosted_install(family, url, &ext.id)).await?;
            } else {
                step("install", INSTALL, bridge.host_install(url, &ext.id)).await?;
            }
            let all = step("install", STEP, bridge.mihon_sources()).await?;
            let mut added: Vec<HostSource> = all.iter().filter(|s| !before.contains(&s.id)).cloned().collect();
            if added.is_empty() {
                added = all.iter().filter(|s| s.pkg_name == ext.id).cloned().collect();
            }
            let added = prefer(added, |s| (s.nsfw, s.lang.clone()));
            if added.is_empty() {
                return Err(Failure::new("install", "the installed extension has no sources"));
            }
            let mut last = None;
            // A parsers file holds hundreds of sites; an extension a handful.
            let tries = if family == "kotatsu" { 8 } else { 2 };
            for source in added.into_iter().take(tries) {
                match read(bridge, &source).await {
                    Ok(done) => return Ok(done),
                    Err(e) => last = worst(last, named(&source.name, e)),
                }
            }
            Err(last.unwrap_or_else(|| Failure::new("install", "nothing tried")))
        };
        match run.await {
            Ok(done) => return Ok(done),
            Err(e) => best = worst(best, named(&ext.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "nothing tried")))
}

async fn read(bridge: &Bridge, source: &HostSource) -> Check {
    let id = source.id.as_str();
    let none = json!([]);
    let mut listed = step("popular", STEP, bridge.mihon_browse(id, Browse::Popular, 1, "", &none)).await;
    if !matches!(&listed, Ok(p) if !p.mangas.is_empty()) {
        let searched = step("popular", STEP, bridge.mihon_browse(id, Browse::Search, 1, "a", &none)).await;
        if searched.is_ok() {
            listed = searched;
        }
    }
    let titles = listed?.mangas;
    let first = titles.first().ok_or_else(|| Failure::new("popular", "no titles"))?;
    let mut manga = step("details", STEP, bridge.mihon_details(id, first)).await?;
    // The host answers details without what the list already knew, as on Android.
    if manga.url.is_none() {
        manga.url = first.url.clone();
    }
    if manga.title.is_none() {
        manga.title = first.title.clone();
    }
    let chapters = step("chapters", STEP, bridge.mihon_chapters(id, &manga)).await?;
    let chapter = chapters
        .last()
        .ok_or_else(|| Failure::new("chapters", "the first title has no chapters"))?;
    let pages = step("pages", STEP, bridge.mihon_pages(id, chapter)).await?;
    let page = pages.first().ok_or_else(|| Failure::new("pages", "no pages"))?;
    if source.novel {
        let text = step("pages", STEP, bridge.mihon_page_text(id, page)).await?;
        if text.trim().len() < 20 {
            return Err(Failure::new("pages", "the chapter's text is empty"));
        }
        return Ok(format!("{} ({} chars)", source.name, text.len()));
    }
    let body = step("image", STEP, bridge.mihon_image(id, page)).await?;
    image(&body)?;
    Ok(format!("{} ({} pages)", source.name, pages.len()))
}

// MARK: Aniyomi and CloudStream (Stremio add-ons of the server)

async fn addon_family(ctx: &Ctx, bridge: &Bridge, url: &str, cloudstream: bool) -> Check {
    let repository = if cloudstream {
        step("repo", INSTALL, bridge.add_repo(url)).await?
    } else {
        step("repo", INSTALL, bridge.aniyomi_repo(url)).await?
    };
    let list = extensions(repository.extensions.clone());
    if list.is_empty() {
        return Err(Failure::new("index", "the repository lists no extensions"));
    }
    let mut best = None;
    for ext in list.into_iter().take(TRIES + 4) {
        let run = async {
            if cloudstream {
                let done = step(
                    "install",
                    INSTALL,
                    bridge.extension("install", &repository.url, &ext.id),
                )
                .await?;
                if let Some(e) = done.error {
                    return Err(Failure::new("install", e));
                }
            } else {
                step("install", INSTALL, bridge.aniyomi_install(url, &ext.id)).await?;
            }
            let addons = step("install", STEP, bridge.addons()).await?;
            let addon = addons
                .iter()
                .find(|a| a.internal_name == ext.id || a.internal_name == format!("aniyomi:{}", ext.id))
                .ok_or_else(|| Failure::new("install", "the server lists no add-on for it"))?;
            read_addon(ctx, &addon.manifest_url).await
        };
        match run.await {
            Ok(done) => return Ok(format!("{} {done}", ext.name)),
            Err(e) => best = worst(best, named(&ext.name, e)),
        }
    }
    Err(best.unwrap_or_else(|| Failure::new("index", "nothing tried")))
}

async fn get(ctx: &Ctx, name: &'static str, url: String) -> Result<Value, Failure> {
    let mut req = yorin_net::Request::get(&url);
    req.timeout = Some(STEP);
    let resp = step(name, STEP, ctx.user.send(req)).await?;
    let value: Value = serde_json::from_slice(&resp.body).unwrap_or_default();
    if !(200..300).contains(&resp.status) {
        let why = value["error"].to_string();
        return Err(Failure::new(name, format!("HTTP {} {why}", resp.status)));
    }
    Ok(value)
}

fn encode(s: &str) -> String {
    url::form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

/// The Stremio protocol: a catalogue (or a search), a title's videos, a video's streams.
async fn read_addon(ctx: &Ctx, manifest_url: &str) -> Check {
    let base = manifest_url.trim_end_matches("/manifest.json").to_string();
    let manifest = get(ctx, "popular", manifest_url.to_string()).await?;
    let catalogs = manifest["catalogs"].as_array().cloned().unwrap_or_default();
    let mut metas: Vec<Value> = vec![];
    let mut last = Failure::new("popular", "no titles");
    for catalog in catalogs.iter().take(4) {
        let kind = catalog["type"].as_str().unwrap_or_default();
        let id = catalog["id"].as_str().unwrap_or_default();
        let searches = catalog["extra"]
            .as_array()
            .is_some_and(|x| x.iter().any(|e| e["name"] == "search" && e["isRequired"] == true));
        let extra = if searches { "/search=a" } else { "" };
        match get(
            ctx,
            "popular",
            format!("{base}/catalog/{kind}/{}{extra}.json", encode(id)),
        )
        .await
        {
            Ok(v) => metas = v["metas"].as_array().cloned().unwrap_or_default(),
            Err(e) => last = e,
        }
        if !metas.is_empty() {
            break;
        }
    }
    let first = metas.first().ok_or(last)?;
    let kind = first["type"].as_str().unwrap_or_default().to_string();
    let id = first["id"].as_str().unwrap_or_default().to_string();
    let meta = get(ctx, "details", format!("{base}/meta/{kind}/{}.json", encode(&id))).await?;
    let video = meta["meta"]["videos"][0]["id"].as_str().unwrap_or(&id).to_string();
    let streams = get(ctx, "streams", format!("{base}/stream/{kind}/{}.json", encode(&video))).await?;
    let streams = streams["streams"].as_array().cloned().unwrap_or_default();
    let mut last = Failure::new("streams", "no streams for the first title");
    for stream in streams.iter().take(3) {
        if stream["infoHash"].is_string() {
            return Ok("(torrent)".into());
        }
        let Some(u) = stream["url"].as_str() else { continue };
        let headers = stream["behaviorHints"]["proxyHeaders"]["request"]
            .as_object()
            .map(|o| {
                o.iter()
                    .filter_map(|(k, v)| Some((k.clone(), v.as_str()?.to_string())))
                    .collect()
            })
            .unwrap_or_default();
        match ctx.answers(u, headers).await {
            Ok(()) => return Ok(format!("({} streams)", streams.len())),
            Err(e) => last = e,
        }
    }
    Err(last)
}
