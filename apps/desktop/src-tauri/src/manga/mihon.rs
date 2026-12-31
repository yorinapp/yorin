//! Mihon sources on the built-in Yorin server's extension host (`POST <token>/mihon/call`, `yorin-server-host::mihon`),
//! as Android's `YorinMihonSource` does: each manga source of an extension installed there is a manga source here like
//! any other (Browse, search with filters, the library, library updates, the reader and downloads). This is the
//! dispatch the manga commands call for those source ids, as `suwayomi.rs` is for Suwayomi's and `aidoku.rs` for
//! Aidoku's.
//!
//! A source's id is the extension's own (`Source.id`), so a title keeps its source across devices. A manga's `url` is
//! the extension's own URL for it; a chapter's `url` the extension's chapter URL. The source list is stored (no
//! secrets), so library titles keep their source while the server is off; the real base (`http://127.0.0.1:<port>/
//! <token>`) holds the access key and lives in memory only. Covers and pages are fetched by the host (it applies the
//! Referer and headers the extension needs) and come back as bytes through `yorin://`, like any other image.

use std::{
    collections::HashMap,
    sync::{Arc, RwLock},
};

use serde_json::Value;
use tauri::{AppHandle, Emitter, Manager, Runtime};
use yorin_db::{manga as db, media as settings, novels, rusqlite::Connection};
use yorin_js::models::{MangasPage, Page, SChapter, SManga};
use yorin_server_host::{
    bridge::{Bridge, BridgeError},
    mihon::{Browse, HostChapter, HostManga, HostPage, HostSource},
};
use yorin_suwayomi::BrowseType;

use super::{commands::EVENT_LIBRARY_CHANGED, MangaState};
use crate::{
    commands::AppError,
    novels::{NovelsState, EVENT_NOVELS_CHANGED},
    prefs::Prefs,
};

const SOURCES_KEY: &str = "mihonHostSources";

impl From<BridgeError> for AppError {
    fn from(e: BridgeError) -> Self {
        match e {
            BridgeError::Network(m) => AppError::Network(m),
            BridgeError::Server(m) | BridgeError::Http { message: m, .. } => AppError::Source(m),
            e @ BridgeError::Unreadable(_) => AppError::Source(e.to_string()),
        }
    }
}

fn registry_id() -> i64 {
    yorin_shares::source_id("yorin-server", "mihon-sources", "")
}

/// The Mihon sources of the Yorin server's extension host, and the base to reach it.
#[derive(Default)]
pub struct Hosts {
    list: RwLock<Vec<HostSource>>,
    /// Yorin source id → position in `list`.
    index: RwLock<HashMap<i64, usize>>,
    /// `http://127.0.0.1:<port>/<token>` while the server runs (memory only).
    base: RwLock<Option<String>>,
}

impl Hosts {
    pub fn load(conn: &Connection) -> Self {
        let list: Vec<HostSource> = settings::setting(conn, registry_id(), SOURCES_KEY)
            .ok()
            .flatten()
            .and_then(|j| serde_json::from_str(&j).ok())
            .unwrap_or_default();
        let s = Self::default();
        s.replace(list);
        s
    }

    fn replace(&self, list: Vec<HostSource>) {
        let index = list
            .iter()
            .enumerate()
            .filter_map(|(i, s)| Some((s.id.parse::<i64>().ok()?, i)))
            .collect();
        *self.index.write().unwrap_or_else(|e| e.into_inner()) = index;
        *self.list.write().unwrap_or_else(|e| e.into_inner()) = list;
    }

    pub fn set_base(&self, base: Option<String>) {
        *self.base.write().unwrap_or_else(|e| e.into_inner()) = base;
    }

    pub fn all(&self) -> Vec<HostSource> {
        self.list.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn get(&self, id: i64) -> Option<HostSource> {
        let i = *self.index.read().unwrap_or_else(|e| e.into_inner()).get(&id)?;
        self.list.read().unwrap_or_else(|e| e.into_inner()).get(i).cloned()
    }

    pub fn is_source(&self, id: i64) -> bool {
        self.index.read().unwrap_or_else(|e| e.into_inner()).contains_key(&id)
    }

    /// The bridge for calls of source `s`: a Cloudflare check its site shows is solved in the app's windows, and the
    /// cookies and web view User-Agent go to the server before the call repeats.
    fn bridge_for(&self, net: &std::sync::Arc<yorin_net::Net>, s: &HostSource) -> Result<Bridge, AppError> {
        let bridge = self.bridge()?;
        let site = s
            .base_url
            .as_deref()
            .and_then(|u| url::Url::parse(u).ok())
            .filter(|u| matches!(u.scheme(), "http" | "https") && u.host_str().is_some());
        Ok(match site {
            Some(u) => bridge.with_site(net.clone(), u.as_str()),
            None => bridge,
        })
    }

    fn bridge(&self) -> Result<Bridge, AppError> {
        let base = self
            .base
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
            .ok_or_else(|| {
                AppError::Network("The Yorin server is off. Turn it on in Settings › Yorin server.".into())
            })?;
        let net =
            yorin_net::user::shared().ok_or_else(|| AppError::Network("The network client didn't start".into()))?;
        Ok(Bridge::new(net, base))
    }
}

fn find(state: &MangaState, id: i64) -> Result<HostSource, AppError> {
    state
        .mihon
        .get(id)
        .ok_or_else(|| AppError::NotFound(format!("Source {id} is not installed")))
}

fn save(state: &MangaState, list: Vec<HostSource>) -> Result<(), AppError> {
    let json = serde_json::to_string(&list).map_err(|e| AppError::Db(e.to_string()))?;
    {
        let conn = state.conn();
        settings::set_setting(&conn, registry_id(), SOURCES_KEY, Some(&json))?;
        for s in &list {
            if let Ok(id) = s.id.parse::<i64>() {
                let _ = db::remember_source(&conn, id, &s.name, &s.lang);
            }
        }
        for (from, to) in legacy_moves(&list) {
            novels::move_source(&conn, from, to)?;
        }
    }
    state.mihon.replace(list);
    Ok(())
}

/// (legacy id, current id) of the listed sources, without the legacy ids a listed source has now: what is saved under
/// those is that source's.
fn legacy_moves(list: &[HostSource]) -> Vec<(i64, i64)> {
    list.iter()
        .flat_map(|s| s.legacy_ids.iter().map(move |old| (old, &s.id)))
        .filter(|(old, _)| !list.iter().any(|s| s.id == **old))
        .filter_map(|(old, new)| Some((old.parse().ok()?, new.parse().ok()?)))
        .collect()
}

/// The per-source choices that name a source by id follow it, like its saved novels ([`legacy_moves`]).
fn move_source_choices<R: Runtime>(app: &AppHandle<R>, list: &[HostSource]) -> Result<(), AppError> {
    for (from, to) in legacy_moves(list) {
        let (from, to) = (from.to_string(), to.to_string());
        if let Some(prefs) = app.try_state::<Arc<Prefs>>() {
            let a = prefs.get().account;
            if [&a.pinned_sources, &a.hidden_sources, &a.chosen_sources]
                .iter()
                .any(|ids| ids.contains(&from))
            {
                prefs.update(|p| {
                    let a = &mut p.account;
                    for ids in [&mut a.pinned_sources, &mut a.hidden_sources, &mut a.chosen_sources] {
                        replace_id(ids, &from, &to);
                    }
                })?;
            }
        }
        if let Some(novels) = app.try_state::<Arc<NovelsState>>() {
            crate::novels::details::move_cover_mode(&novels, &from, &to)?;
        }
    }
    Ok(())
}

fn replace_id(ids: &mut [String], from: &str, to: &str) {
    for id in ids.iter_mut().filter(|i| *i == from) {
        *id = to.to_string();
    }
}

/// Reads the host's installed manga sources and keeps them (with the icons known so far, and `icon` for `pkg`).
pub async fn refresh_sources(state: &MangaState, icon: Option<(&str, &str)>) -> Result<usize, AppError> {
    let mut fresh = state.mihon.bridge()?.mihon_sources().await?;
    let old = state.mihon.all();
    for s in &mut fresh {
        s.icon_url = match icon {
            Some((pkg, url)) if pkg == s.pkg_name => Some(url.to_string()),
            _ => old
                .iter()
                .find(|o| o.pkg_name == s.pkg_name)
                .and_then(|o| o.icon_url.clone()),
        };
    }
    let n = fresh.len();
    save(state, fresh)?;
    Ok(n)
}

/// [`refresh_sources`], then tells the library screens.
pub async fn refresh<R: Runtime>(
    app: &AppHandle<R>,
    state: &MangaState,
    icon: Option<(&str, &str)>,
) -> Result<usize, AppError> {
    let n = refresh_sources(state, icon).await?;
    move_source_choices(app, &state.mihon.all())?;
    let _ = app.emit(EVENT_LIBRARY_CHANGED, ());
    let _ = app.emit(EVENT_NOVELS_CHANGED, ());
    Ok(n)
}

/// The server answers: remember its base and read its sources.
pub async fn connect<R: Runtime>(app: &AppHandle<R>, state: &MangaState, base: String) -> Result<usize, AppError> {
    state.mihon.set_base(Some(base));
    refresh(app, state, None).await
}

// MARK: the manga side's dispatch

fn smanga(m: &HostManga) -> SManga {
    SManga {
        url: m.url.clone().unwrap_or_default(),
        title: m.title.clone().unwrap_or_default(),
        artist: m.artist.clone(),
        author: m.author.clone(),
        description: m.description.clone(),
        genre: m.genre.clone(),
        status: m.status,
        thumbnail_url: m.thumbnail_url.clone(),
        update_strategy: 0,
        initialized: m.initialized,
    }
}

fn host_manga(m: &SManga) -> HostManga {
    HostManga {
        url: Some(m.url.clone()),
        title: Some(m.title.clone()),
        artist: m.artist.clone(),
        author: m.author.clone(),
        description: m.description.clone(),
        genre: m.genre.clone(),
        status: m.status,
        thumbnail_url: m.thumbnail_url.clone(),
        initialized: m.initialized,
    }
}

fn host_chapter(c: &SChapter) -> HostChapter {
    HostChapter {
        url: c.url.clone(),
        name: c.name.clone(),
        date_upload: c.date_upload as i64,
        chapter_number: c.chapter_number as f32,
        scanlator: c.scanlator.clone(),
    }
}

/// Popular, latest or search results (`page` from 1). `filters` is the filter sheet's JSON with the user's states.
pub async fn browse(
    state: &MangaState,
    id: i64,
    kind: BrowseType,
    page: u32,
    query: &str,
    filters: &Value,
) -> Result<MangasPage, AppError> {
    let s = find(state, id)?;
    let (kind, query) = match kind {
        BrowseType::Popular => (Browse::Popular, ""),
        BrowseType::Latest => (Browse::Latest, ""),
        // A blank search lists the popular titles, as the phones do.
        BrowseType::Search if query.trim().is_empty() && filters.as_array().is_none_or(|f| f.is_empty()) => {
            (Browse::Popular, "")
        }
        BrowseType::Search => (Browse::Search, query),
    };
    let out = state
        .mihon
        .bridge_for(&state.net, &s)?
        .mihon_browse(&s.id, kind, page, query, filters)
        .await?;
    Ok(MangasPage {
        mangas: out.mangas.iter().map(smanga).collect(),
        has_next_page: out.has_next_page,
    })
}

pub async fn filters(state: &MangaState, id: i64) -> Result<String, AppError> {
    let s = find(state, id)?;
    Ok(state
        .mihon
        .bridge_for(&state.net, &s)?
        .mihon_filters(&s.id)
        .await?
        .to_string())
}

/// A title's details (when asked for) and its chapters, as the extension lists them.
pub async fn manga_update(
    state: &MangaState,
    id: i64,
    manga: &SManga,
    details: bool,
) -> Result<(Option<SManga>, Vec<SChapter>), AppError> {
    let s = find(state, id)?;
    let bridge = state.mihon.bridge_for(&state.net, &s)?;
    let arg = host_manga(manga);
    let merged = if details {
        let d = bridge.mihon_details(&s.id, &arg).await?;
        let mut m = manga.merging(&smanga(&d));
        m.initialized = true;
        Some(m)
    } else {
        None
    };
    let chapters = bridge
        .mihon_chapters(&s.id, &arg)
        .await?
        .into_iter()
        .map(|c| SChapter {
            url: c.url,
            name: c.name,
            date_upload: c.date_upload as f64,
            chapter_number: f64::from(c.chapter_number),
            scanlator: c.scanlator,
        })
        .collect();
    Ok((merged, chapters))
}

pub async fn pages(state: &MangaState, id: i64, chapter: &SChapter) -> Result<Vec<Page>, AppError> {
    let s = find(state, id)?;
    Ok(state
        .mihon
        .bridge_for(&state.net, &s)?
        .mihon_pages(&s.id, &host_chapter(chapter))
        .await?
        .into_iter()
        .enumerate()
        .map(|(i, p)| Page {
            index: i as i32,
            url: p.url,
            image_url: p.image_url,
        })
        .collect())
}

/// A page's image through the extension (its headers, its Referer).
pub async fn page_image(state: &MangaState, id: i64, page: &Page) -> Result<Vec<u8>, AppError> {
    let s = find(state, id)?;
    let host = HostPage {
        index: page.index,
        url: page.url.clone(),
        image_url: page.image_url.clone(),
    };
    Ok(state.mihon.bridge()?.mihon_image(&s.id, &host).await?)
}

/// A source's settings as the settings sheet's form (JSON text).
pub async fn settings(state: &MangaState, id: i64) -> Result<String, AppError> {
    let s = find(state, id)?;
    Ok(Value::Array(
        state
            .mihon
            .bridge_for(&state.net, &s)?
            .mihon_preferences(&s.id, None)
            .await?,
    )
    .to_string())
}

/// Saves one setting (`null` is refused by the host when the key isn't a preference).
pub async fn set_setting(state: &MangaState, id: i64, key: &str, value: &Value) -> Result<(), AppError> {
    let s = find(state, id)?;
    state
        .mihon
        .bridge_for(&state.net, &s)?
        .mihon_preferences(&s.id, Some(serde_json::json!({ key: value })))
        .await?;
    Ok(())
}

/// A cover through the extension.
pub async fn cover_image(state: &MangaState, id: i64, url: &str) -> Result<Vec<u8>, AppError> {
    page_image(
        state,
        id,
        &Page {
            index: 0,
            url: String::new(),
            image_url: Some(url.to_string()),
        },
    )
    .await
}

/// The sources as the Browse list shows them.
pub fn source_infos(state: &MangaState) -> Vec<super::commands::SourceInfo> {
    state
        .mihon
        .all()
        .into_iter()
        .filter(|s| !s.novel)
        .filter_map(|s| {
            Some(super::commands::SourceInfo {
                id: s.id.parse::<i64>().ok()?.to_string(),
                name: s.name,
                lang: s.lang,
                base_url: s.base_url.unwrap_or_default(),
                supports_latest: s.supports_latest,
                pkg: format!("{PKG_PREFIX}{}", s.pkg_name),
                icon_url: super::protocol::icon_url(s.icon_url.as_deref()),
                nsfw: s.nsfw,
                is_local: false,
                server_id: None,
                server_name: Some("Yorin server".into()),
                has_settings: s.configurable,
            })
        })
        .collect()
}

/// A Mihon host source's `pkg` in the source list (`mihon:<package>`).
pub const PKG_PREFIX: &str = "mihon:";

pub fn names(state: &MangaState) -> Vec<(i64, String)> {
    state
        .mihon
        .all()
        .into_iter()
        .filter_map(|s| Some((s.id.parse().ok()?, s.name)))
        .collect()
}

// MARK: the novel side (Shosetsu, IReader, Tsundoku: `novel: true` sources, listed in Novels and never in Manga)

/// Whether `id` is a novel source of the server's host.
pub fn is_novel_source(state: &MangaState, id: i64) -> bool {
    state.mihon.get(id).is_some_and(|s| s.novel)
}

/// The host's novel sources.
pub fn novel_sources(state: &MangaState) -> Vec<HostSource> {
    state.mihon.all().into_iter().filter(|s| s.novel).collect()
}

/// Popular, latest or search results of a novel source (a blank search lists the popular titles).
pub async fn novel_browse(
    state: &MangaState,
    id: i64,
    latest: bool,
    query: Option<&str>,
    page: u32,
) -> Result<Vec<HostManga>, AppError> {
    let s = find(state, id)?;
    let (kind, query) = match query.map(str::trim).filter(|q| !q.is_empty()) {
        Some(q) => (Browse::Search, q),
        None if latest && s.supports_latest => (Browse::Latest, ""),
        None => (Browse::Popular, ""),
    };
    Ok(state
        .mihon
        .bridge_for(&state.net, &s)?
        .mihon_browse(&s.id, kind, page, query, &Value::Null)
        .await?
        .mangas)
}

/// A novel's details and its chapters, oldest first (the host lists them newest first).
pub async fn novel_update(
    state: &MangaState,
    id: i64,
    url: &str,
    title: &str,
) -> Result<(HostManga, Vec<HostChapter>), AppError> {
    let s = find(state, id)?;
    let bridge = state.mihon.bridge_for(&state.net, &s)?;
    let arg = HostManga {
        url: Some(url.to_string()),
        title: Some(title.to_string()),
        ..HostManga::default()
    };
    let details = bridge.mihon_details(&s.id, &arg).await?;
    let chapters = yorin_server_host::mihon::oldest_first(bridge.mihon_chapters(&s.id, &arg).await?);
    Ok((details, chapters))
}

/// A novel chapter's HTML: the text of every page, joined.
pub async fn novel_chapter_html(state: &MangaState, id: i64, chapter: &HostChapter) -> Result<String, AppError> {
    let s = find(state, id)?;
    let bridge = state.mihon.bridge_for(&state.net, &s)?;
    let mut texts = vec![];
    for page in bridge.mihon_pages(&s.id, chapter).await? {
        texts.push(bridge.mihon_page_text(&s.id, &page).await?);
    }
    Ok(yorin_server_host::mihon::join_page_texts(&texts))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_legacy_id_moves_unless_a_listed_source_has_it() {
        let source = |id: &str, legacy: &[&str]| {
            serde_json::from_value::<HostSource>(serde_json::json!({
                "id": id, "name": "N", "lang": "en", "supportsLatest": false, "pkgName": "p", "baseUrl": null,
                "nsfw": false, "configurable": false, "novel": true, "legacyIds": legacy,
            }))
            .unwrap()
        };
        assert_eq!(legacy_moves(&[source("9", &["5"])]), vec![(5, 9)]);
        assert!(legacy_moves(&[source("9", &["5"]), source("5", &[])]).is_empty());
    }
}

#[cfg(test)]
mod real {
    //! A real run against a running Yorin server (skipped unless asked for): `YORIN_REAL_BASE`
    //! (`http://127.0.0.1:<port>/<token>`) and `YORIN_REAL_MIHON_REPO` (the server's example repository, with the
    //! example extension installed through `cargo test -p yorin-server-host --test real_bridge`'s calls here),
    //! then `cargo test -p yorin-desktop mihon::real -- --ignored`. It goes through the app's own dispatch.
    use super::*;
    use yorin_server_host::bridge::Bridge;

    #[tokio::test]
    #[ignore = "needs a running Yorin server"]
    async fn the_apps_dispatch_browses_the_example() {
        let (Ok(base), Ok(repo)) = (std::env::var("YORIN_REAL_BASE"), std::env::var("YORIN_REAL_MIHON_REPO")) else {
            return;
        };
        yorin_net::user::trust_origin(base.rsplit_once('/').unwrap().0);
        let dir = std::env::temp_dir().join(format!("yorin-mihon-real-{}", std::process::id()));
        let state = MangaState::open(dir.join("data"), dir.join("cache")).unwrap();
        state.mihon.set_base(Some(base.clone()));
        let bridge = Bridge::new(yorin_net::user::shared().unwrap(), base);
        let listed = bridge.mihon_repo(&repo).await.unwrap();
        bridge.host_install(&repo, &listed.extensions[0].id).await.unwrap();

        let n = refresh_sources(
            &state,
            Some((&listed.extensions[0].id, "https://icons.example.org/a.png")),
        )
        .await
        .unwrap();
        assert!(n >= 1);
        let infos = source_infos(&state);
        let en = infos.iter().find(|s| s.lang == "en").expect("an English source");
        let id: i64 = en.id.parse().unwrap();
        assert!(state.knows_source(id) && en.icon_url.is_some());

        let popular = browse(&state, id, BrowseType::Popular, 1, "", &Value::Null)
            .await
            .unwrap();
        let first = popular.mangas[0].clone();
        let found = browse(&state, id, BrowseType::Search, 1, "Popular", &Value::Null)
            .await
            .unwrap();
        assert!(!found.mangas.is_empty());
        let filters: Value = serde_json::from_str(&filters(&state, id).await.unwrap()).unwrap();
        assert!(filters.as_array().is_some_and(|f| !f.is_empty()));

        let cover = cover_image(&state, id, first.thumbnail_url.as_deref().unwrap())
            .await
            .unwrap();
        assert!(cover.starts_with(&[0x89, b'P', b'N', b'G']));
        let (details, chapters) = manga_update(&state, id, &first, true).await.unwrap();
        assert!(details.is_some_and(|d| d.initialized));
        assert!(!chapters.is_empty());
        let pages = pages(&state, id, &chapters[0]).await.unwrap();
        let image = page_image(&state, id, &pages[0]).await.unwrap();
        assert!(image.starts_with(&[0x89, b'P', b'N', b'G']));

        // The list survives a restart (stored, no secrets), and without the server's base it says it is off.
        drop(state);
        let again = MangaState::open(dir.join("data"), dir.join("cache")).unwrap();
        assert!(again.knows_source(id));
        let err = browse(&again, id, BrowseType::Popular, 1, "", &Value::Null)
            .await
            .unwrap_err();
        assert!(err.to_string().contains("off"), "{err}");
        bridge.host_uninstall(&listed.extensions[0].id).await.unwrap();
        let _ = std::fs::remove_dir_all(&dir);
    }
}
