//! Media IPC commands. `src/lib/media/types.ts` is the TypeScript side of every shape here; `src/lib/media/tauri.ts`
//! maps the `MediaApi` methods onto these commands.

use std::{
    collections::{BTreeSet, HashMap},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::{Duration, Instant},
};

use futures_util::FutureExt;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use specta::Type;
use tauri::{ipc::Channel, AppHandle, Emitter, Runtime, State};
use yorin_db::media::{self as db, ContinueItem, EpisodeRow, MediaCategory, MediaKind, MediaLibraryEntry};
use yorin_media_core::{
    audio::{self, AudioPrefs},
    cloudstream_anime, episode_seasons, progress, ranker,
    release::{self, ReleaseInfo},
    sub_dub, MediaStream, StreamContainer, StreamKind,
};
use yorin_media_src::CallOptions;
use yorin_stremio::{addons, anime, browse, library as slib, manifest::Catalog, models::Ref, routes, AddonRef};

use super::quick::{QualityPref, ReleaseKey};
use super::{
    anilist, anime_detect, jellyfin, nuvio, people,
    people::{SeasonArt, TitleInfo},
    shares, subfiles, subtitlecat, torbox, MediaState, Offer, Resolved, Session,
};
use crate::{
    commands::AppError,
    manga::protocol::img_url,
    torrent::{TorrentService, TorrentSource, TorrentStatus},
};
use yorin_stremio::streams::Playable;

type St<'a> = State<'a, Arc<MediaState>>;

pub const EVENT_MEDIA_CHANGED: &str = "media-changed";

fn changed<R: Runtime>(app: &AppHandle<R>) {
    let _ = app.emit(EVENT_MEDIA_CHANGED, ());
    crate::account::nudge(app);
}

fn sid(s: &str) -> Result<i64, AppError> {
    s.parse()
        .map_err(|_| AppError::NotFound(format!("Invalid source id {s}")))
}

/// A remote image through `yorin://img` (the built app's CSP allows no remote hosts; `tauri dev` serves the page
/// from Vite without that CSP, so raw URLs only ever worked there). A URL that is already `…img?u=` is unwrapped
/// and wrapped again, so one stored by an older build (or on another platform, whose image route has another
/// base) still loads.
fn img(u: Option<&str>) -> Option<String> {
    img_url(unwrap_img(u).as_deref())
}

/// The same image in the size a big poster needs: the add-ons and AniList hand out card-sized art (Cinemeta's
/// `poster/small` is 300 px wide, AniList's `cover/medium` 230 px), which the title page's poster blew up.
fn hd_poster(u: Option<&str>) -> Option<String> {
    let u = unwrap_img(u)?;
    for (small, big) in [
        (
            "images.metahub.space/poster/small/",
            "images.metahub.space/poster/large/",
        ),
        (
            "images.metahub.space/poster/medium/",
            "images.metahub.space/poster/large/",
        ),
        (
            "/anilistcdn/media/anime/cover/small/",
            "/anilistcdn/media/anime/cover/large/",
        ),
        (
            "/anilistcdn/media/anime/cover/medium/",
            "/anilistcdn/media/anime/cover/large/",
        ),
    ] {
        if u.contains(small) {
            return Some(u.replacen(small, big, 1));
        }
    }
    Some(tmdb_size(&u, "w780"))
}

/// A backdrop in full size (Cinemeta's `background/small` is 480 px wide; TMDB's `w300`/`w780` are thumbnails).
fn hd_backdrop(u: Option<&str>) -> Option<String> {
    let u = unwrap_img(u)?;
    if u.contains("images.metahub.space/background/small/") {
        return Some(u.replacen("/background/small/", "/background/medium/", 1));
    }
    Some(tmdb_size(&u, "original"))
}

/// `image.tmdb.org/t/p/w185/x.jpg` → `…/t/p/{size}/x.jpg` (only `w…` sizes; `original` stays).
fn tmdb_size(u: &str, size: &str) -> String {
    const BASE: &str = "image.tmdb.org/t/p/";
    let Some(at) = u.find(BASE) else {
        return u.to_string();
    };
    let rest = &u[at + BASE.len()..];
    match rest.split_once('/') {
        Some((current, path)) if current.starts_with('w') && current[1..].chars().all(|c| c.is_ascii_digit()) => {
            format!("{}{size}/{path}", &u[..at + BASE.len()])
        }
        _ => u.to_string(),
    }
}

/// Cast photos through `yorin://img` (see [`img`]), applied when the page reads them, so stored data is covered.
fn proxied_cast(cast: Vec<CastMember>) -> Vec<CastMember> {
    cast.into_iter()
        .map(|c| CastMember {
            photo_url: img(c.photo_url.as_deref()),
            ..c
        })
        .collect()
}

pub(crate) fn img_of(u: Option<&str>) -> Option<String> {
    img(u)
}

fn kinds(mode: &str) -> Vec<MediaKind> {
    if mode == "anime" {
        vec![MediaKind::Anime]
    } else {
        vec![MediaKind::Tv, MediaKind::Movie]
    }
}

fn provider_of(state: &MediaState, source_id: i64) -> String {
    if jellyfin::is_server(state, source_id) {
        return jellyfin::provider_of(source_id);
    }
    if shares::is_share(state, source_id) {
        return shares::provider_of(source_id);
    }
    if source_id == slib::SOURCE_ID {
        "stremio".into()
    } else if source_id == anilist::SOURCE_ID {
        anilist::PROVIDER.into()
    } else {
        format!("source:{source_id}")
    }
}

fn source_id_of(provider: &str) -> Result<i64, AppError> {
    if let Some(id) = jellyfin::source_of_provider(provider).or_else(|| shares::source_of_provider(provider)) {
        return Ok(id);
    }
    if provider == "stremio" {
        return Ok(slib::SOURCE_ID);
    }
    if provider == anilist::PROVIDER {
        return Ok(anilist::SOURCE_ID);
    }
    sid(provider.strip_prefix("source:").unwrap_or(provider))
}

/// Locks the media connection for server and share names: never call it while holding that connection.
fn source_name(state: &MediaState, source_id: i64) -> String {
    jellyfin::name_of(state, source_id)
        .or_else(|| shares::name_of(state, source_id))
        .unwrap_or_else(|| source_name_without_db(state, source_id))
}

/// The name of a media source for Continue on (the same as the title page shows).
pub(crate) fn source_label(state: &MediaState, source_id: i64) -> String {
    source_name(state, source_id)
}

/// Whether this device has the media source (an installed add-on or extension, a server, a share).
pub(crate) fn source_installed(state: &MediaState, source_id: i64) -> bool {
    source_name(state, source_id) != "Missing source"
}

/// Built-in and installed sources only (no database lookup).
fn source_name_without_db(state: &MediaState, source_id: i64) -> String {
    if source_id == slib::SOURCE_ID {
        return "Cinemeta".into();
    }
    if source_id == anilist::SOURCE_ID {
        return anilist::NAME.into();
    }
    state
        .sources
        .get(source_id)
        .map(|i| i.entry.name.clone())
        .unwrap_or_else(|| "Missing source".into())
}

fn text(v: &Value, key: &str) -> Option<String> {
    match v.get(key)? {
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_string()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

// MARK: repos and extensions

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaRepo {
    pub url: String,
    pub name: String,
    pub kind: String,
}

#[tauri::command]
#[specta::specta]
pub async fn media_repos(state: St<'_>) -> Result<Vec<MediaRepo>, AppError> {
    Ok(state
        .sources
        .repositories()
        .into_iter()
        .map(|r| MediaRepo {
            url: r.url,
            name: r.name,
            kind: r.kind,
        })
        .collect())
}

#[tauri::command]
#[specta::specta]
pub async fn media_repo_add(state: St<'_>, url: String) -> Result<MediaRepo, AppError> {
    let index = state.sources.add_repository(url.trim()).await?;
    Ok(MediaRepo {
        url: url.trim().to_string(),
        name: index.name,
        kind: index.format.as_str().into(),
    })
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaRepoPreview {
    pub url: String,
    pub name: String,
    pub kind: String,
    pub extensions: Vec<MediaExtension>,
}

/// `media_repo_add` without the store write: the Add dialog's pick list.
#[tauri::command]
#[specta::specta]
pub async fn media_repo_preview(state: St<'_>, url: String) -> Result<MediaRepoPreview, AppError> {
    let url = url.trim().to_string();
    let (name, kind, catalog) = state.sources.preview_repository(&url).await?;
    let extensions = catalog
        .available
        .iter()
        .map(|a| extension_of(&a.entry, a.installed.is_some(), a.has_update()))
        .collect();
    Ok(MediaRepoPreview {
        url,
        name,
        kind,
        extensions,
    })
}

#[tauri::command]
#[specta::specta]
pub async fn media_repo_remove(state: St<'_>, url: String) -> Result<(), AppError> {
    state.sources.remove_repository(&url);
    Ok(())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaExtension {
    pub id: String,
    pub source_id: String,
    pub repo_url: String,
    pub name: String,
    pub lang: String,
    pub types: Vec<String>,
    pub version_name: String,
    pub icon_url: Option<String>,
    pub nsfw: bool,
    pub verified: bool,
    pub supported: bool,
    pub installed: bool,
    pub has_update: bool,
    pub broken: Option<String>,
    pub has_settings: bool,
}

fn extension_of(e: &yorin_media_src::repo::RepoEntry, installed: bool, update: bool) -> MediaExtension {
    MediaExtension {
        id: e.script_id.clone(),
        source_id: e.id().to_string(),
        repo_url: e.repository.clone(),
        name: e.name.clone(),
        lang: e.lang.clone(),
        types: e.types.clone(),
        version_name: e.version.clone(),
        icon_url: img(e.icon_url.as_deref()),
        nsfw: e.nsfw,
        verified: e.is_verified(),
        supported: e.is_supported(),
        installed,
        has_update: update,
        broken: None,
        has_settings: e.has_settings,
    }
}

#[tauri::command]
#[specta::specta]
pub async fn media_extensions(state: St<'_>, refresh: bool) -> Result<Vec<MediaExtension>, AppError> {
    let catalog = if refresh {
        state.sources.catalog(true).await
    } else {
        let st = state.inner().clone();
        crate::commands::listing_within(
            crate::commands::LISTING_WAIT,
            async move { st.sources.catalog(false).await },
            || state.sources.catalog_cached(),
        )
        .await
    };
    let mut out: Vec<MediaExtension> = catalog
        .available
        .iter()
        .map(|a| extension_of(&a.entry, a.installed.is_some(), a.has_update()))
        .collect();
    for i in state.sources.installed() {
        if !out.iter().any(|e| e.source_id == i.id().to_string()) {
            out.push(extension_of(&i.entry, true, false));
        }
    }
    for b in state.sources.broken() {
        match out.iter_mut().find(|e| e.source_id == b.id.to_string()) {
            Some(e) => e.broken = Some(b.reason.clone()),
            None => out.push(MediaExtension {
                id: b.id.to_string(),
                source_id: b.id.to_string(),
                repo_url: String::new(),
                name: b.name.clone(),
                lang: String::new(),
                types: vec![],
                version_name: String::new(),
                icon_url: None,
                nsfw: false,
                verified: false,
                supported: true,
                installed: true,
                has_update: false,
                broken: Some(b.reason.clone()),
                has_settings: false,
            }),
        }
    }
    out.sort_by_key(|e| e.name.to_lowercase());
    Ok(out)
}

#[tauri::command]
#[specta::specta]
pub async fn media_extension_install(state: St<'_>, repo_url: String, id: String) -> Result<MediaExtension, AppError> {
    let index = state.sources.fetch_index(&repo_url, false).await?;
    let entry = index
        .entries
        .into_iter()
        .find(|e| e.script_id == id)
        .ok_or_else(|| AppError::NotFound(format!("{id} is not in {repo_url}")))?;
    let installed = state.sources.install(&entry).await?;
    Ok(extension_of(&installed.entry, true, false))
}

#[tauri::command]
#[specta::specta]
pub async fn media_extension_uninstall(state: St<'_>, source_id: String) -> Result<(), AppError> {
    state.sources.uninstall(sid(&source_id)?)?;
    Ok(())
}

/// Adds one Sora module from its JSON address (Add dialog): downloads its script and installs both.
#[tauri::command]
#[specta::specta]
pub async fn media_sora_add(state: St<'_>, url: String) -> Result<MediaExtension, AppError> {
    let installed = state.sources.add_sora_module(url.trim()).await?;
    Ok(extension_of(&installed.entry, true, false))
}

/// One extension of a Hayase manifest.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct HayaseEntryView {
    pub id: String,
    pub source_id: String,
    pub name: String,
    pub version: String,
    /// `torrent`, `subtitle`, `webseed`, `nzb` or `unknown`.
    pub kind: String,
    pub supported: bool,
    /// Why it cannot run, in words.
    pub reason: Option<String>,
    pub icon_url: Option<String>,
    pub installed: bool,
    /// Installed but the code could not be loaded.
    pub problem: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct HayaseManifestView {
    pub url: String,
    pub name: Option<String>,
    pub entries: Vec<HayaseEntryView>,
}

fn hayase_entry_view(
    e: &yorin_media_src::hayase::HayaseEntry,
    manifest: &str,
    installed: Option<&yorin_media_src::hayase::Installed>,
) -> HayaseEntryView {
    HayaseEntryView {
        id: e.id.clone(),
        source_id: yorin_media_src::hayase::HayaseManager::source_id(manifest, &e.id).to_string(),
        name: e.name.clone(),
        version: e.version.clone(),
        kind: e.kind.clone(),
        supported: e.supported,
        reason: e.reason.clone(),
        icon_url: img(e.icon.as_deref()),
        installed: installed.is_some(),
        problem: installed.and_then(|i| i.problem.clone()),
    }
}

/// What a Hayase manifest offers, before adding it.
#[tauri::command]
#[specta::specta]
pub async fn hayase_preview(state: St<'_>, url: String) -> Result<HayaseManifestView, AppError> {
    let url = url.trim().to_string();
    let manifest = state.hayase.fetch_manifest(&url).await?;
    let installed = state.hayase.installed();
    Ok(HayaseManifestView {
        url: url.clone(),
        name: manifest.name,
        entries: manifest
            .entries
            .iter()
            .map(|e| {
                let id = yorin_media_src::hayase::HayaseManager::source_id(&url, &e.id);
                hayase_entry_view(e, &url, installed.iter().find(|i| i.id == id).map(|i| i.as_ref()))
            })
            .collect(),
    })
}

/// Adds a manifest and installs every extension Yorin can run (Usenet ones are listed and refused in words).
#[tauri::command]
#[specta::specta]
pub async fn hayase_add(state: St<'_>, url: String) -> Result<HayaseManifestView, AppError> {
    let url = url.trim().to_string();
    let manifest = state.hayase.add_manifest(&url).await?;
    let mut failed = vec![];
    for entry in manifest.entries.iter().filter(|e| e.supported) {
        if let Err(e) = state.hayase.install(entry, &url).await {
            failed.push(format!("{}: {e}", entry.name));
        }
    }
    if !failed.is_empty() {
        return Err(AppError::Source(failed.join("\n")));
    }
    let installed = state.hayase.installed();
    Ok(HayaseManifestView {
        url: url.clone(),
        name: manifest.name,
        entries: manifest
            .entries
            .iter()
            .map(|e| {
                let id = yorin_media_src::hayase::HayaseManager::source_id(&url, &e.id);
                hayase_entry_view(e, &url, installed.iter().find(|i| i.id == id).map(|i| i.as_ref()))
            })
            .collect(),
    })
}

/// Installed Hayase extensions.
#[tauri::command]
#[specta::specta]
pub async fn hayase_installed(state: St<'_>) -> Result<Vec<HayaseEntryView>, AppError> {
    Ok(state
        .hayase
        .installed()
        .iter()
        .map(|i| hayase_entry_view(&i.entry, &i.manifest_url, Some(i.as_ref())))
        .collect())
}

#[tauri::command]
#[specta::specta]
pub async fn hayase_remove(state: St<'_>, source_id: String) -> Result<(), AppError> {
    state.hayase.uninstall(sid(&source_id)?)?;
    Ok(())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SettingOption {
    pub value: String,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaSettingDef {
    pub key: String,
    pub label: String,
    #[serde(rename = "type")]
    pub kind: String,
    /// JSON text of the default.
    pub default_json: String,
    pub options: Vec<SettingOption>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaSourceSettings {
    pub definitions: Vec<MediaSettingDef>,
    /// JSON text of the values object; secrets are `""` when set (never the value).
    pub values_json: String,
}

#[tauri::command]
#[specta::specta]
pub async fn media_source_settings(state: St<'_>, source_id: String) -> Result<MediaSourceSettings, AppError> {
    let id = sid(&source_id)?;
    let defs = state.sources.setting_definitions(id);
    let mut values = state.sources.setting_values(id);
    for d in defs.iter().filter(|d| d.is_secret()) {
        if values.contains_key(&d.key) {
            values.insert(d.key.clone(), json!(""));
        }
    }
    Ok(MediaSourceSettings {
        definitions: defs
            .into_iter()
            .map(|d| MediaSettingDef {
                key: d.key,
                label: d.label,
                kind: d.kind,
                default_json: d.default.to_string(),
                options: d
                    .options
                    .into_iter()
                    .map(|o| SettingOption {
                        value: o.value,
                        label: o.label,
                    })
                    .collect(),
            })
            .collect(),
        values_json: Value::Object(values).to_string(),
    })
}

/// `value_json` `null` clears the setting.
#[tauri::command]
#[specta::specta]
pub async fn media_source_set_setting(
    state: St<'_>,
    source_id: String,
    key: String,
    value_json: String,
) -> Result<(), AppError> {
    let value: Value = serde_json::from_str(&value_json).map_err(|e| AppError::Settings(e.to_string()))?;
    let value = (!value.is_null()).then_some(value);
    state.sources.set_setting(sid(&source_id)?, &key, value.as_ref())?;
    Ok(())
}

// MARK: browsing

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaCard {
    pub provider: String,
    pub url: String,
    pub title: String,
    pub kind: MediaKind,
    pub thumbnail_url: Option<String>,
    pub year: Option<f64>,
    pub media_id: Option<u32>,
    pub in_library: bool,
    pub caption: Option<String>,
    /// The add-on (row key) whose catalog or search listed the title: its meta is asked first.
    #[serde(default)]
    pub origin_addon: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaHomeRow {
    pub id: String,
    pub title: String,
    pub caption: Option<String>,
    pub items: Vec<MediaCard>,
}

fn source_kind(state: &MediaState, source_id: i64, item: &Value) -> MediaKind {
    let declared = text(item, "type").unwrap_or_default().to_lowercase();
    if declared == "movie" {
        return if state
            .sources
            .get(source_id)
            .is_some_and(|i| i.entry.types.iter().any(|t| t == "anime"))
        {
            MediaKind::Anime
        } else {
            MediaKind::Movie
        };
    }
    match state.sources.get(source_id) {
        Some(i) if i.entry.types.iter().any(|t| t == "anime") => MediaKind::Anime,
        Some(i) if i.entry.types.iter().any(|t| t == "movie") && !i.entry.types.iter().any(|t| t == "tv") => {
            MediaKind::Movie
        }
        _ => MediaKind::Tv,
    }
}

pub(super) fn mark_stored(state: &MediaState, mut card: MediaCard) -> MediaCard {
    if let Ok(source) = source_id_of(&card.provider) {
        if let Ok(Some(row)) = db::media_by_url(&state.conn(), source, &card.url) {
            card.media_id = Some(row.id as u32);
            card.in_library = row.favorite;
            // A Stremio title stored as anime (`docs/stremio-anime-detect.md`).
            if row.kind == MediaKind::Anime {
                card.kind = MediaKind::Anime;
            }
        }
    }
    card
}

fn source_card(state: &MediaState, source_id: i64, item: &Value) -> Option<MediaCard> {
    let url = text(item, "url").or_else(|| text(item, "id"))?;
    let title = text(item, "title")?;
    let mut caption = vec![];
    if let Some(n) = item.get("subCount").and_then(Value::as_i64).filter(|n| *n > 0) {
        caption.push(format!("Sub {n}"));
    }
    if let Some(n) = item.get("dubCount").and_then(Value::as_i64).filter(|n| *n > 0) {
        caption.push(format!("Dub {n}"));
    }
    Some(mark_stored(
        state,
        MediaCard {
            provider: format!("source:{source_id}"),
            url,
            title,
            kind: source_kind(state, source_id, item),
            thumbnail_url: img(text(item, "cover").or_else(|| text(item, "thumbnail")).as_deref()),
            year: item.get("year").and_then(Value::as_f64),
            media_id: None,
            in_library: false,
            caption: (!caption.is_empty()).then(|| caption.join(" · ")),
            origin_addon: None,
        },
    ))
}

/// What a catalog card says about the title, for anime detection (catalog previews carry no country).
fn stremio_title(m: &yorin_stremio::models::MetaPreview) -> yorin_media_core::anime_detect::StremioTitle {
    yorin_media_core::anime_detect::StremioTitle {
        imdb_id: m.id.split(':').next().unwrap_or(&m.id).to_string(),
        movie: m.kind == "movie",
        name: m.name.clone(),
        year: m.year(),
        genres: m.genres.clone(),
        country: None,
    }
}

fn stremio_card(state: &MediaState, m: &yorin_stremio::models::MetaPreview, origin: Option<&str>) -> MediaCard {
    let mut caption = vec![];
    if let Some(y) = m.year() {
        caption.push(y.to_string());
    }
    if let Some(r) = m.imdb_rating {
        caption.push(format!("★ {r:.1}"));
    }
    mark_stored(
        state,
        MediaCard {
            provider: "stremio".into(),
            url: slib::entry_url(&m.kind, &m.id),
            title: m.name.clone(),
            kind: if anime_detect::cached_anime(state, m.id.split(':').next().unwrap_or(&m.id)) {
                MediaKind::Anime
            } else if m.kind == "movie" {
                MediaKind::Movie
            } else {
                MediaKind::Tv
            },
            thumbnail_url: img(m.poster.as_deref()),
            year: m.year().map(|y| y as f64),
            media_id: None,
            in_library: false,
            caption: (!caption.is_empty()).then(|| caption.join(" · ")),
            origin_addon: origin.map(str::to_string),
        },
    )
}

#[tauri::command]
#[specta::specta]
pub async fn media_source_home(state: St<'_>, provider: String) -> Result<Vec<MediaHomeRow>, AppError> {
    if provider == "stremio" {
        let addons = state.addons();
        let types = crate::yorin_server::addon_types(&state);
        let mut rows = vec![];
        // Movies & TV: anime-only CloudStream extensions list under Anime instead (`cloudstream_anime`).
        let movies_tv =
            |a: &&AddonRef| cloud_stream_modes(&types, &addon_key(&a.manifest_url)).is_none_or(|m| m.movies_tv);
        for addon in addons.iter().filter(|a| a.is_usable()).filter(movies_tv) {
            for catalog in addons::discover_catalogs(addon).into_iter().take(6) {
                let Ok(metas) = state.stremio.catalog(&addon.manifest_url, catalog, &[]).await else {
                    continue;
                };
                if metas.is_empty() {
                    continue;
                }
                let kind = if catalog.kind == "movie" { "Movies" } else { "Shows" };
                rows.push(MediaHomeRow {
                    id: format!("catalog:{}/{}/{}", addon.manifest.id, catalog.kind, catalog.id),
                    title: if catalog.name.is_empty() {
                        catalog.id.clone()
                    } else {
                        catalog.name.clone()
                    },
                    caption: Some(format!("{kind} · {}", addon.name())),
                    items: metas
                        .iter()
                        .take(20)
                        .map(|m| stremio_card(&state, m, Some(&addon_key(&addon.manifest_url))))
                        .collect(),
                });
                anime_detect::warm(
                    state.inner().clone(),
                    metas.iter().take(20).map(stremio_title).collect(),
                );
            }
        }
        return Ok(rows);
    }
    let source_id = source_id_of(&provider)?;
    let installed = state
        .sources
        .get(source_id)
        .ok_or(AppError::NotFound(provider.clone()))?;
    let home = installed.source.get_home(&CallOptions::default()).await?;
    Ok(home
        .as_array()
        .into_iter()
        .flatten()
        .enumerate()
        .map(|(i, row)| MediaHomeRow {
            id: text(row, "id").unwrap_or_else(|| format!("row{i}")),
            title: text(row, "title").unwrap_or_default(),
            caption: Some(installed.entry.name.clone()),
            items: row["items"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|it| source_card(&state, source_id, it))
                .collect(),
        })
        .filter(|r| !r.items.is_empty())
        .collect())
}

/// More of a Stremio catalog row from `media_source_home` (`catalog:<add-on id>/<type>/<catalog id>`): the page
/// starting at `skip` (Search's "Show all" grid pages through it). Catalogs without `skip` answer only `skip` 0.
#[tauri::command]
#[specta::specta]
pub async fn media_catalog_page(state: St<'_>, row_id: String, skip: u32) -> Result<Vec<MediaCard>, AppError> {
    let (addon, catalog) = catalog_row(&state, &row_id)?;
    if skip > 0 && !catalog.pages_with_skip() {
        return Ok(vec![]);
    }
    let skip_text = skip.to_string();
    let extras: Vec<(&str, &str)> = if skip > 0 {
        vec![("skip", skip_text.as_str())]
    } else {
        vec![]
    };
    catalog_cards(state.inner(), &addon, &catalog, &extras).await
}

/// The add-on and catalog behind a `catalog:<addon>/<type>/<id>` Discover row.
pub(crate) fn catalog_row(state: &MediaState, row_id: &str) -> Result<(AddonRef, Catalog), AppError> {
    let missing = || AppError::NotFound(format!("Catalog {row_id}"));
    let mut parts = row_id.strip_prefix("catalog:").ok_or_else(missing)?.splitn(3, '/');
    let (Some(addon_id), Some(kind), Some(catalog_id)) = (parts.next(), parts.next(), parts.next()) else {
        return Err(missing());
    };
    let addon = state
        .addons()
        .into_iter()
        .find(|a| a.is_usable() && a.manifest.id == addon_id)
        .ok_or_else(missing)?;
    let catalog = addon
        .manifest
        .catalogs
        .iter()
        .find(|c| c.kind == kind && c.id == catalog_id)
        .cloned()
        .ok_or_else(missing)?;
    Ok((addon, catalog))
}

/// One request to an add-on catalog as cards.
pub(crate) async fn catalog_cards(
    state: &Arc<MediaState>,
    addon: &AddonRef,
    catalog: &Catalog,
    extras: &[(&str, &str)],
) -> Result<Vec<MediaCard>, AppError> {
    let metas = state
        .stremio
        .catalog(&addon.manifest_url, catalog, extras)
        .await
        .map_err(|e| AppError::Source(e.to_string()))?;
    anime_detect::warm(state.clone(), metas.iter().map(stremio_title).collect());
    Ok(metas
        .iter()
        .map(|m| stremio_card(state, m, Some(&addon_key(&addon.manifest_url))))
        .collect())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AddonShelf {
    /// `<type>/<catalog id>`.
    pub id: String,
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    /// The catalog pages with `skip`.
    pub pages: bool,
    pub items: Vec<MediaCard>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AddonBrowse {
    pub key: String,
    pub name: String,
    pub logo: Option<String>,
    pub searchable: bool,
    pub shelves: Vec<AddonShelf>,
}

fn find_addon(state: &MediaState, key: &str) -> Result<AddonRef, AppError> {
    state
        .addons()
        .into_iter()
        .find(|a| a.is_usable() && addon_key(&a.manifest_url) == key)
        .ok_or_else(|| AppError::NotFound("That add-on was removed or is off".into()))
}

/// A card of `key`'s own catalog or search: it remembers the add-on, and is Anime when the extension is anime-only.
fn addon_card(state: &MediaState, key: &str, anime_only: bool, m: &yorin_stremio::models::MetaPreview) -> MediaCard {
    let mut card = stremio_card(state, m, Some(key));
    if anime_only {
        card.kind = MediaKind::Anime;
    }
    card
}

fn extras_ref(extras: &[(String, String)]) -> Vec<(&str, &str)> {
    extras.iter().map(|(k, v)| (k.as_str(), v.as_str())).collect()
}

/// An add-on opened as a source: the first page of each catalog (the shelves) and whether it searches. A shelf that
/// fails stays empty; the page shows the rest.
#[tauri::command]
#[specta::specta]
pub async fn media_addon_browse(state: St<'_>, key: String) -> Result<AddonBrowse, AppError> {
    let addon = find_addon(&state, &key)?;
    let types = crate::yorin_server::addon_types(&state);
    let anime_only = cloud_stream_modes(&types, &key).is_some_and(|m| m.anime && !m.movies_tv);
    let mut shelves = vec![];
    for shelf in browse::shelves(&addon) {
        let extras = browse::page_extras(&shelf, 0).unwrap_or_default();
        let metas = state
            .stremio
            .catalog(&addon.manifest_url, shelf.catalog, &extras_ref(&extras))
            .await
            .unwrap_or_default();
        anime_detect::warm(state.inner().clone(), metas.iter().map(stremio_title).collect());
        shelves.push(AddonShelf {
            id: shelf.id(),
            name: if shelf.catalog.name.is_empty() {
                shelf.catalog.id.clone()
            } else {
                shelf.catalog.name.clone()
            },
            kind: shelf.catalog.kind.clone(),
            pages: shelf.catalog.pages_with_skip(),
            items: metas.iter().map(|m| addon_card(&state, &key, anime_only, m)).collect(),
        });
    }
    Ok(AddonBrowse {
        key,
        name: addon.name().to_string(),
        logo: img(addon.manifest.logo.as_deref()),
        searchable: !browse::search_catalogs(&addon).is_empty(),
        shelves,
    })
}

/// The next page of one shelf from `skip` (empty at the end, or for a catalog without `skip`).
#[tauri::command]
#[specta::specta]
pub async fn media_addon_page(
    state: St<'_>,
    key: String,
    shelf_id: String,
    skip: u32,
) -> Result<Vec<MediaCard>, AppError> {
    let addon = find_addon(&state, &key)?;
    let types = crate::yorin_server::addon_types(&state);
    let anime_only = cloud_stream_modes(&types, &key).is_some_and(|m| m.anime && !m.movies_tv);
    let shelves = browse::shelves(&addon);
    let shelf = shelves
        .iter()
        .find(|s| s.id() == shelf_id)
        .ok_or_else(|| AppError::NotFound(format!("Catalog {shelf_id}")))?;
    let Some(extras) = browse::page_extras(shelf, skip) else {
        return Ok(vec![]);
    };
    let metas = state
        .stremio
        .catalog(&addon.manifest_url, shelf.catalog, &extras_ref(&extras))
        .await
        .map_err(|e| AppError::Source(e.to_string()))?;
    anime_detect::warm(state.inner().clone(), metas.iter().map(stremio_title).collect());
    Ok(metas.iter().map(|m| addon_card(&state, &key, anime_only, m)).collect())
}

/// Search within one add-on: every catalog of it that searches, one card per title.
#[tauri::command]
#[specta::specta]
pub async fn media_addon_search(state: St<'_>, key: String, query: String) -> Result<Vec<MediaCard>, AppError> {
    let addon = find_addon(&state, &key)?;
    let types = crate::yorin_server::addon_types(&state);
    let anime_only = cloud_stream_modes(&types, &key).is_some_and(|m| m.anime && !m.movies_tv);
    let mut out: Vec<MediaCard> = vec![];
    let mut answered = false;
    let mut failure = None;
    for catalog in browse::search_catalogs(&addon) {
        match state
            .stremio
            .catalog(&addon.manifest_url, catalog, &[("search", query.as_str())])
            .await
        {
            Ok(metas) => {
                answered = true;
                anime_detect::warm(state.inner().clone(), metas.iter().map(stremio_title).collect());
                for m in metas {
                    let card = addon_card(&state, &key, anime_only, &m);
                    if !out.iter().any(|c| c.url == card.url) {
                        out.push(card);
                    }
                }
            }
            Err(e) => failure = Some(e),
        }
    }
    match failure {
        Some(e) if !answered => Err(AppError::Source(e.to_string())),
        _ => Ok(out),
    }
}

async fn search_provider(
    state: &Arc<MediaState>,
    provider: &str,
    query: &str,
    page: u32,
) -> Result<Vec<MediaCard>, AppError> {
    if provider == "stremio" || provider == STREMIO_ANIME {
        let all = state.addons();
        let types = crate::yorin_server::addon_types(state);
        // Anime search asks only the CloudStream extensions that serve anime.
        let addons: Vec<AddonRef> = if provider == STREMIO_ANIME {
            anime_extensions(&all, &types).into_iter().cloned().collect()
        } else {
            all
        };
        let mut out = vec![];
        for (addon, catalog) in addons::search_catalogs(&addons) {
            // An extension whose types are all anime files everything under Anime, whatever its catalog says.
            let anime_only =
                cloud_stream_modes(&types, &addon_key(&addon.manifest_url)).is_some_and(|m| m.anime && !m.movies_tv);
            if let Ok(metas) = state
                .stremio
                .catalog(&addon.manifest_url, catalog, &[("search", query)])
                .await
            {
                // Search results say Anime too once checked (in the background, a few per answer).
                anime_detect::warm(state.clone(), metas.iter().map(stremio_title).collect());
                for m in metas {
                    let card = addon_card(state, &addon_key(&addon.manifest_url), anime_only, &m);
                    if !out.iter().any(|c: &MediaCard| c.url == card.url) {
                        out.push(card);
                    }
                }
            }
        }
        return Ok(out);
    }
    if provider == anilist::PROVIDER {
        return Ok(anilist_cards(state, query, false).await);
    }
    if let Some(server) = jellyfin::source_of_provider(provider) {
        return jellyfin::search(state, server, query).await;
    }
    let source_id = source_id_of(provider)?;
    let installed = state
        .sources
        .get(source_id)
        .ok_or(AppError::NotFound(provider.to_string()))?;
    let options = CallOptions {
        media: anilist::media_for_search(state, &installed.entry, query).await,
        ..Default::default()
    };
    let results = installed.source.search(query, page, &options).await?;
    Ok(results
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|it| source_card(state, source_id, it))
        .collect())
}

#[tauri::command]
#[specta::specta]
pub async fn media_search(
    state: St<'_>,
    provider: String,
    query: String,
    page: u32,
) -> Result<Vec<MediaCard>, AppError> {
    search_provider(&state, &provider, &query, page.max(1)).await
}

/// AniList's anime for a search as cards that open AniList-backed titles.
async fn anilist_cards(state: &MediaState, query: &str, english: bool) -> Vec<MediaCard> {
    let found = anilist::search(state, query).await.unwrap_or_default();
    found
        .iter()
        .filter_map(|e| {
            let id = e["id"].as_i64()?;
            let card = MediaCard {
                provider: anilist::PROVIDER.into(),
                url: anilist::url(id),
                title: anilist::display_title(e, english),
                kind: MediaKind::Anime,
                thumbnail_url: img(e["coverImage"]["extraLarge"]
                    .as_str()
                    .or_else(|| e["coverImage"]["large"].as_str())),
                year: e["startDate"]["year"].as_i64().map(|y| y as f64),
                media_id: None,
                in_library: false,
                caption: Some(anilist::caption(e)).filter(|c| !c.is_empty()),
                origin_addon: None,
            };
            Some(mark_stored(state, card))
        })
        .collect()
}

/// How long one source gets in the global search before it is skipped (same as iOS).
const SEARCH_SOURCE_TIMEOUT: Duration = Duration::from_secs(25);

/// One provider the global search asks for a mode (the UI asks each with `media_search_one`).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SearchProvider {
    pub id: String,
    pub name: String,
}

/// The providers the global search asks for `mode`, in display order: anime has AniList's catalog first, then each
/// anime source; movies and TV have your own servers first, then Stremio catalogs, then the other sources.
#[tauri::command]
#[specta::specta]
pub async fn media_search_providers(state: St<'_>, mode: String) -> Result<Vec<SearchProvider>, AppError> {
    let mut out: Vec<SearchProvider> = vec![];
    let mut push = |id: String, name: String| out.push(SearchProvider { id, name });
    if mode == "anime" {
        push(anilist::PROVIDER.into(), "Catalog".into());
        let types = crate::yorin_server::addon_types(&state);
        if !anime_extensions(&state.addons(), &types).is_empty() {
            push(STREMIO_ANIME.into(), "CloudStream extensions".into());
        }
    } else {
        // Your own servers first: what you have beats what you could find.
        for (id, name) in jellyfin::search_providers(&state) {
            push(id, name);
        }
        push("stremio".into(), "Stremio catalogs".into());
    }
    for i in state.sources.installed() {
        let anime = i.entry.types.iter().any(|t| t == "anime");
        if (mode == "anime") == anime {
            push(format!("source:{}", i.id()), i.entry.name.clone());
        }
    }
    Ok(out)
}

/// One provider's search as a row (`None` when it found nothing), capped at 25 s: a slow one answers `Timeout`.
#[tauri::command]
#[specta::specta]
pub async fn media_search_one<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    provider: String,
    name: String,
    query: String,
) -> Result<Option<MediaHomeRow>, AppError> {
    let work = async {
        if provider == anilist::PROVIDER {
            let items = anilist_cards(&state, &query, crate::commands::english_titles_on(&app)).await;
            Ok(MediaHomeRow {
                id: provider.clone(),
                title: name.clone(),
                caption: Some("AniList".into()),
                items,
            })
        } else {
            search_provider(&state, &provider, &query, 1)
                .await
                .map(|items| MediaHomeRow {
                    id: provider.clone(),
                    title: name.clone(),
                    caption: None,
                    items,
                })
        }
    };
    match tokio::time::timeout(SEARCH_SOURCE_TIMEOUT, work).await {
        Ok(row) => row.map(|r| (!r.items.is_empty()).then_some(r)),
        Err(_) => Err(AppError::Timeout(format!("{name} took too long"))),
    }
}

// MARK: Stremio add-ons

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StremioAddon {
    pub key: String,
    pub manifest_id: String,
    pub name: String,
    pub version: String,
    pub description: Option<String>,
    pub logo: Option<String>,
    pub host: String,
    pub types: Vec<String>,
    pub resources: Vec<String>,
    pub enabled: bool,
    pub built_in: bool,
    pub configurable: bool,
    pub needs_setup: bool,
    pub position: f64,
    /// The add-on returns torrent streams (seen in its answers, or its manifest says "torrent").
    pub returns_torrents: bool,
    /// How it takes anime ids: `kitsu`, `imdb` (IMDb only) or `none` (`docs/stremio-anime.md`). Every add-on that
    /// takes them is asked for anime episodes.
    pub anime: String,
    /// A CloudStream extension on the Yorin server with known types: the Browse modes it lists under
    /// (`cloudstream_anime`). `None` for any other add-on.
    pub cloud_stream: Option<AddonModes>,
}

#[derive(Debug, Clone, Copy, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AddonModes {
    pub anime: bool,
    #[serde(rename = "moviesTV")]
    pub movies_tv: bool,
}

/// The Browse modes of a managed CloudStream add-on (by its row key) from its extension's types; `None` when it isn't
/// one or its types are unknown.
fn cloud_stream_modes(types: &HashMap<String, Vec<String>>, row_key: &str) -> Option<cloudstream_anime::Serves> {
    types
        .get(row_key)
        .filter(|t| !t.is_empty())
        .map(|t| cloudstream_anime::serves(Some(t)))
}

/// Usable CloudStream add-ons that serve anime and can be searched ("Watching from", Anime search).
fn anime_extensions<'a>(addons: &'a [AddonRef], types: &HashMap<String, Vec<String>>) -> Vec<&'a AddonRef> {
    addons
        .iter()
        .filter(|a| a.is_usable())
        .filter(|a| cloud_stream_modes(types, &addon_key(&a.manifest_url)).is_some_and(|m| m.anime))
        .filter(|a| !addons::search_catalogs(std::slice::from_ref(*a)).is_empty())
        .collect()
}

/// The provider Anime search asks for the anime CloudStream extensions' catalogs.
const STREMIO_ANIME: &str = "stremio-anime";

/// The setting that remembers the CloudStream extension (add-on row key) "Watching from" moved an anime to.
fn watch_extension_key(media_id: i64) -> String {
    format!("watchExtension:{media_id}")
}

fn watch_extension(conn: &yorin_db::rusqlite::Connection, media_id: i64) -> Option<String> {
    db::setting(conn, slib::SOURCE_ID, &watch_extension_key(media_id))
        .ok()
        .flatten()
        .and_then(|j| serde_json::from_str::<String>(&j).ok())
}

/// The database flag set when an add-on answered with torrent streams.
fn torrents_flag(key: &str) -> String {
    format!("stremio.returnsTorrents:{key}")
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_addons(state: St<'_>) -> Result<Vec<StremioAddon>, AppError> {
    let types = crate::yorin_server::addon_types(&state);
    let rows = db::addons(&state.conn())?;
    let resolved = state.addons();
    Ok(rows
        .into_iter()
        .filter_map(|row| {
            let a = resolved
                .iter()
                .find(|a| a.manifest.raw == row.manifest_json || a.position == row.position)?;
            let manifest = yorin_stremio::Manifest::parse_str(&row.manifest_json)?;
            Some(StremioAddon {
                host: addons::host(if addons::is_placeholder(&row.transport_url) {
                    row.transport_url.trim_start_matches(addons::SECRET_SCHEME)
                } else {
                    &row.transport_url
                }),
                key: row.transport_url.clone(),
                manifest_id: manifest.id.clone(),
                name: manifest.name.clone(),
                version: manifest.version.clone(),
                description: manifest.description.clone(),
                logo: img(manifest.logo.as_deref()),
                types: manifest.types.clone(),
                resources: manifest.resource_names(),
                enabled: row.enabled,
                built_in: yorin_stremio::defaults::is_default(&row.transport_url),
                configurable: manifest.configurable,
                needs_setup: a.needs_setup && addons::is_placeholder(&row.transport_url),
                position: row.position as f64,
                returns_torrents: db::flag(&state.conn(), &torrents_flag(&addon_key(&a.manifest_url))).unwrap_or(false)
                    || [Some(&manifest.name), manifest.description.as_ref()]
                        .into_iter()
                        .flatten()
                        .any(|t| t.to_lowercase().contains("torrent")),
                anime: match anime::support(&manifest) {
                    anime::Support::Kitsu => "kitsu",
                    anime::Support::ImdbOnly => "imdb",
                    anime::Support::None => "none",
                }
                .into(),
                cloud_stream: cloud_stream_modes(&types, &row.transport_url).map(|m| AddonModes {
                    anime: m.anime,
                    movies_tv: m.movies_tv,
                }),
            })
        })
        .collect())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StremioPreview {
    pub manifest_id: String,
    pub name: String,
    pub version: String,
    pub host: String,
    pub description: Option<String>,
    pub logo: Option<String>,
    pub types: Vec<String>,
    pub resources: Vec<String>,
    pub configuration_required: bool,
    pub replaces: Option<String>,
}

async fn fetch_manifest(state: &MediaState, link: &str) -> Result<(String, yorin_stremio::Manifest), AppError> {
    let url = routes::normalize_install_link(link)
        .ok_or_else(|| AppError::NotFound("That doesn't look like a Stremio add-on link".into()))?;
    let manifest = state
        .stremio
        .manifest(&url)
        .await
        .map_err(|e| AppError::Network(e.to_string()))?;
    Ok((url, manifest))
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_preview(state: St<'_>, link: String) -> Result<StremioPreview, AppError> {
    let (url, m) = fetch_manifest(&state, &link).await?;
    let replaces = state
        .addons()
        .into_iter()
        .find(|a| a.manifest.id == m.id)
        .map(|a| a.manifest.name);
    Ok(StremioPreview {
        manifest_id: m.id.clone(),
        name: m.name.clone(),
        version: m.version.clone(),
        host: addons::host(&url),
        description: m.description.clone(),
        logo: img(m.logo.as_deref()),
        types: m.types.clone(),
        resources: m.resource_names(),
        configuration_required: m.configuration_required,
        replaces,
    })
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_install(state: St<'_>, link: String) -> Result<StremioAddon, AppError> {
    let (url, m) = fetch_manifest(&state, &link).await?;
    let key = install_addon(&state, &url, &m)?;
    stremio_addons(state)
        .await?
        .into_iter()
        .find(|a| a.key == key)
        .ok_or_else(|| AppError::NotFound("add-on".into()))
}

/// Stores an add-on as a pasted manifest link is: a configured URL goes to the secret store and the database gets
/// its placeholder; the same manifest id is replaced in place (position and switch kept). Returns the row's key.
pub(crate) fn install_addon(state: &MediaState, url: &str, m: &yorin_stremio::Manifest) -> Result<String, AppError> {
    let secret = addons::is_secret(url, m.configurable);
    let key = if secret {
        let key = addons::placeholder_key(url);
        state.secrets.set(&format!("stremio/{key}"), Some(url));
        key
    } else {
        url.to_string()
    };
    let conn = state.conn();
    let rows = db::addons(&conn)?;
    let previous = rows
        .iter()
        .find(|r| yorin_stremio::Manifest::parse_str(&r.manifest_json).is_some_and(|x| x.id == m.id));
    let (position, enabled) = previous
        .map(|p| (p.position, p.enabled))
        .unwrap_or((rows.iter().map(|r| r.position + 1).max().unwrap_or(0), true));
    if let Some(p) = previous {
        if p.transport_url != key {
            db::remove_addon(&conn, &p.transport_url)?;
        }
    }
    db::save_addon(
        &conn,
        &db::AddonRow {
            transport_url: key.clone(),
            manifest_json: m.raw.clone(),
            position,
            enabled,
            added_at: yorin_db::manga::now_ms(),
        },
    )?;
    Ok(key)
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_remove(state: St<'_>, key: String) -> Result<(), AppError> {
    if addons::is_placeholder(&key) {
        state.secrets.set(&format!("stremio/{key}"), None);
    }
    db::remove_addon(&state.conn(), &key)?;
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_set_enabled(state: St<'_>, key: String, enabled: bool) -> Result<(), AppError> {
    let conn = state.conn();
    if let Some(mut row) = db::addons(&conn)?.into_iter().find(|r| r.transport_url == key) {
        row.enabled = enabled;
        db::save_addon(&conn, &row)?;
    }
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_reorder(state: St<'_>, keys: Vec<String>) -> Result<(), AppError> {
    let conn = state.conn();
    for mut row in db::addons(&conn)? {
        if let Some(i) = keys.iter().position(|k| *k == row.transport_url) {
            row.position = i as i64;
            db::save_addon(&conn, &row)?;
        }
    }
    Ok(())
}

// MARK: titles

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct OpenCard {
    pub provider: String,
    pub url: String,
    pub title: String,
    pub kind: MediaKind,
    pub thumbnail_url: Option<String>,
    /// The add-on the card came from (see `MediaCard::origin_addon`).
    #[serde(default)]
    pub origin_addon: Option<String>,
}

/// The setting that remembers the add-on (row key) a Stremio-entry title was opened from.
fn origin_addon_key(media_id: i64) -> String {
    format!("originAddon:{media_id}")
}

fn origin_addon(conn: &yorin_db::rusqlite::Connection, media_id: i64) -> Option<String> {
    db::setting(conn, slib::SOURCE_ID, &origin_addon_key(media_id))
        .ok()
        .flatten()
        .and_then(|j| serde_json::from_str::<String>(&j).ok())
}

/// The setting that remembers which add-on answered the title's meta last (the page's source label).
fn meta_addon_key(media_id: i64) -> String {
    format!("metaAddon:{media_id}")
}

/// The installed add-on with row key `key`, when usable.
fn addon_by_key<'a>(addons: &'a [AddonRef], key: &str) -> Option<&'a AddonRef> {
    addons
        .iter()
        .find(|a| a.is_usable() && addon_key(&a.manifest_url) == key)
}

/// Remote URL behind a `yorin://img?u=` URL (cards hand back what they were given).
fn unwrap_img(u: Option<&str>) -> Option<String> {
    let u = u?;
    match u.find("img?u=") {
        Some(i) => url::form_urlencoded::parse(&u.as_bytes()[i + 4..])
            .find(|(k, _)| k == "u")
            .map(|(_, v)| v.into_owned()),
        None => Some(u.to_string()),
    }
}

#[tauri::command]
#[specta::specta]
pub async fn media_open(state: St<'_>, card: OpenCard) -> Result<u32, AppError> {
    let source = source_id_of(&card.provider)?;
    let thumb = unwrap_img(card.thumbnail_url.as_deref());
    let row = db::upsert(
        &state.conn(),
        source,
        &card.url,
        card.kind,
        &card.title,
        thumb.as_deref(),
    )?;
    if source == slib::SOURCE_ID {
        if let Some(k) = card.origin_addon.as_deref().filter(|k| !k.is_empty()) {
            let json = serde_json::to_string(k).unwrap_or_default();
            db::set_setting(&state.conn(), slib::SOURCE_ID, &origin_addon_key(row.id), Some(&json))?;
            // An anime-only extension's card says Anime: a row stored earlier as TV follows it.
            if card.kind == MediaKind::Anime && row.kind != MediaKind::Anime {
                db::set_kind(&state.conn(), row.id, MediaKind::Anime)?;
            }
        }
    }
    Ok(row.id as u32)
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct CastMember {
    pub name: String,
    pub role: Option<String>,
    pub photo_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
pub struct Fact {
    pub label: String,
    pub value: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Type)]
pub struct Link {
    pub label: String,
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Type)]
pub struct Rating {
    pub value: f64,
    pub source: String,
}

/// What `desktop_media_meta` keeps for the page beyond the `media` columns.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct StoredMeta {
    #[serde(default)]
    pub(super) year_range: Option<String>,
    #[serde(default)]
    pub(super) studio: Option<String>,
    #[serde(default)]
    pub(super) director: Option<String>,
    #[serde(default)]
    pub(super) runtime_minutes: Option<f64>,
    #[serde(default)]
    pub(super) rating: Option<Rating>,
    #[serde(default)]
    pub(super) cast: Vec<CastMember>,
    #[serde(default)]
    pub(super) facts: Vec<Fact>,
    #[serde(default)]
    pub(super) links: Vec<Link>,
    #[serde(default)]
    pub(super) trailer_url: Option<String>,
    #[serde(default)]
    pub(super) web_url: Option<String>,
    #[serde(default)]
    pub(super) has_dub: bool,
    #[serde(default)]
    pub(super) status: Option<String>,
    #[serde(default)]
    pub(super) logo_url: Option<String>,
    #[serde(default)]
    pub(super) directors: Vec<String>,
    #[serde(default)]
    pub(super) writers: Vec<String>,
    #[serde(default)]
    pub(super) seasons: Vec<SeasonArt>,
    /// Full-size poster and backdrop for the page (the `media` columns keep the card-sized art).
    #[serde(default)]
    pub(super) poster_url: Option<String>,
    #[serde(default)]
    pub(super) backdrop_url: Option<String>,
    /// The info panel's facts (format, dates, scores, next episode…).
    #[serde(default)]
    pub(super) info: TitleInfo,
    /// `META_VERSION` when written; an older row is fetched again once (it lacks cast photos, logo, season art,
    /// full-size art and the info panel's facts).
    #[serde(default)]
    pub(super) version: u32,
}

/// Bumped when `StoredMeta` gains data an earlier fetch didn't store.
pub(super) const META_VERSION: u32 = 3;

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceAddon {
    pub name: String,
    pub icon_url: Option<String>,
    /// `cloudstream` or `stremio`.
    pub kind: String,
}

/// The add-on behind a Stremio-entry title, for the page's source label. Takes the add-on locks: call it without a
/// `state.conn()` guard held.
fn source_addon_of(state: &MediaState, m: &db::MediaRow) -> Option<SourceAddon> {
    if m.source_id != slib::SOURCE_ID {
        return None;
    }
    let addons = state.addons();
    let types = crate::yorin_server::addon_types(state);
    let icons = crate::yorin_server::addon_icons(state);
    let remembered = {
        let conn = state.conn();
        db::setting(&conn, slib::SOURCE_ID, &meta_addon_key(m.id))
            .ok()
            .flatten()
            .and_then(|j| serde_json::from_str::<String>(&j).ok())
            .or_else(|| origin_addon(&conn, m.id))
    }?;
    let addon = addon_by_key(&addons, &remembered).filter(|a| !a.is_built_in())?;
    let cloud = cloud_stream_modes(&types, &remembered).is_some();
    Some(SourceAddon {
        name: addon.name().to_string(),
        icon_url: icons.get(&remembered).cloned().or_else(|| addon.manifest.logo.clone()),
        kind: if cloud { "cloudstream" } else { "stremio" }.into(),
    })
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MediaDetails {
    pub id: u32,
    pub kind: MediaKind,
    pub provider: String,
    pub source_name: String,
    /// The add-on or CloudStream extension the title came from (its meta, else the add-on it was opened from), when
    /// not a built-in: the page shows its icon and kind instead of Cinemeta.
    pub source_addon: Option<SourceAddon>,
    pub url: String,
    pub web_url: Option<String>,
    pub title: String,
    pub description: Option<String>,
    pub genres: Vec<String>,
    pub status: Option<String>,
    pub year: Option<f64>,
    pub year_range: Option<String>,
    pub thumbnail_url: Option<String>,
    pub background_url: Option<String>,
    pub studio: Option<String>,
    pub director: Option<String>,
    pub runtime_minutes: Option<f64>,
    pub certification: Option<String>,
    pub rating: Option<Rating>,
    pub cast: Vec<CastMember>,
    pub facts: Vec<Fact>,
    pub links: Vec<Link>,
    pub trailer_url: Option<String>,
    pub external_ids: HashMap<String, String>,
    pub favorite: bool,
    pub category_ids: Vec<u32>,
    pub has_dub: bool,
    pub initialized: bool,
    /// The title's logo (Cinemeta / TMDB), shown instead of the text title when it loads.
    pub logo_url: Option<String>,
    pub directors: Vec<String>,
    pub writers: Vec<String>,
    /// Season names and posters by number (0 = Specials), for the season cards.
    pub seasons: Vec<SeasonArt>,
    /// Fetched before the page stored cast photos, logos and season art: the page fetches it again once, quietly.
    pub meta_stale: bool,
    /// The info panel's facts; only what a service answered is set.
    pub info: TitleInfo,
    /// When it was added to the library (epoch ms; 0 when it is not in the library).
    pub date_added: f64,
    /// When an episode was last watched (epoch ms).
    pub last_watched_at: Option<f64>,
}

/// The title's pages on other sites: the stored ones, then one per known id (AniList, MyAnimeList, IMDb, TMDB,
/// Trakt, Kitsu), one per site.
fn site_links(kind: MediaKind, stored: Vec<Link>, ids: &HashMap<String, String>) -> Vec<Link> {
    let tv = if kind == MediaKind::Movie { "movie" } else { "tv" };
    let id = |k: &str| ids.get(k).map(|v| v.trim()).filter(|v| !v.is_empty());
    let known = [
        (
            "AniList",
            id("anilist").map(|i| format!("https://anilist.co/anime/{i}")),
        ),
        (
            "MyAnimeList",
            id("mal").map(|i| format!("https://myanimelist.net/anime/{i}")),
        ),
        ("IMDb", id("imdb").map(|i| format!("https://www.imdb.com/title/{i}/"))),
        (
            "TMDB",
            id("tmdb").map(|i| format!("https://www.themoviedb.org/{tv}/{i}")),
        ),
        (
            "Trakt",
            id("imdb")
                .filter(|_| kind != MediaKind::Anime)
                .map(|i| format!("https://trakt.tv/search/imdb/{i}")),
        ),
        ("Kitsu", id("kitsu").map(|i| format!("https://kitsu.app/anime/{i}"))),
    ];
    let mut out: Vec<Link> = vec![];
    for (label, url) in known {
        if let Some(url) = url {
            out.push(Link {
                label: label.into(),
                url,
            });
        }
    }
    for l in stored {
        match out.iter_mut().find(|x| x.label == l.label) {
            // A stored link for the same site wins only when no id said where it is.
            Some(_) => {}
            None => out.push(l),
        }
    }
    out.retain(|l| l.url.starts_with("https://") || l.url.starts_with("http://"));
    out
}

fn status_text(status: i64) -> Option<String> {
    match status {
        1 => Some("Airing".into()),
        2 | 4 => Some("Finished".into()),
        5 => Some("Cancelled".into()),
        6 => Some("On hiatus".into()),
        _ => None,
    }
}

fn status_number(raw: Option<&str>) -> i64 {
    let t = raw.unwrap_or("").to_lowercase();
    if t.contains("airing") || t.contains("ongoing") || t.contains("releasing") || t.contains("continuing") {
        1
    } else if t.contains("finish") || t.contains("complete") || t.contains("ended") {
        2
    } else if t.contains("cancel") {
        5
    } else if t.contains("hiatus") {
        6
    } else {
        0
    }
}

#[tauri::command]
#[specta::specta]
pub async fn media_details(state: St<'_>, id: u32) -> Result<MediaDetails, AppError> {
    let conn = state.conn();
    let m = db::media(&conn, id as i64)?.ok_or_else(|| AppError::NotFound(format!("media {id}")))?;
    let meta: StoredMeta = db::meta_json(&conn, m.id)?
        .and_then(|j| serde_json::from_str(&j).ok())
        .unwrap_or_default();
    let external_ids: HashMap<String, String> = db::external_ids(&conn, m.id)?.into_iter().collect();
    let category_ids = db::category_ids(&conn, m.id)?;
    let last_watched_at = db::last_seen(&conn, m.id)?.map(|t| t as f64);
    drop(conn);
    let source_addon = source_addon_of(&state, &m);
    let links = site_links(m.kind, meta.links, &external_ids);
    let mut info = meta.info;
    if info.ratings.is_empty() {
        info.ratings.extend(meta.rating.clone());
    }
    Ok(proxied_details(MediaDetails {
        id,
        kind: m.kind,
        provider: provider_of(&state, m.source_id),
        source_name: source_addon
            .as_ref()
            .map(|a| a.name.clone())
            .unwrap_or_else(|| source_name(&state, m.source_id)),
        source_addon,
        url: m.url.clone(),
        web_url: meta.web_url.clone(),
        title: m.title,
        description: m.description,
        genres: m
            .genre
            .map(|g| {
                g.split(',')
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .collect()
            })
            .unwrap_or_default(),
        status: meta.status.clone().or_else(|| status_text(m.status)),
        year: m.year.map(|y| y as f64),
        year_range: meta.year_range,
        // The big poster and the backdrop in full size; cards keep the stored card-sized art.
        thumbnail_url: meta.poster_url.or_else(|| hd_poster(m.thumbnail_url.as_deref())),
        background_url: meta.backdrop_url.or_else(|| hd_backdrop(m.background_url.as_deref())),
        studio: meta.studio,
        director: meta.director,
        runtime_minutes: meta.runtime_minutes,
        certification: None,
        rating: meta.rating.or_else(|| info.ratings.first().cloned()),
        cast: meta.cast,
        facts: meta.facts,
        links,
        trailer_url: meta.trailer_url,
        external_ids,
        favorite: m.favorite,
        category_ids,
        has_dub: meta.has_dub,
        initialized: m.initialized,
        logo_url: meta.logo_url,
        directors: meta.directors,
        writers: meta.writers,
        seasons: meta.seasons,
        meta_stale: m.initialized
            && meta.version < META_VERSION
            && !jellyfin::is_server(&state, m.source_id)
            && !shares::is_share(&state, m.source_id),
        info,
        date_added: if m.favorite { m.date_added as f64 } else { 0.0 },
        last_watched_at,
    }))
}

/// Every image of the page through `yorin://img`, as the command hands it over: whatever was stored (raw, or
/// wrapped by an older build) comes out loadable under the built app's CSP.
fn proxied_details(d: MediaDetails) -> MediaDetails {
    MediaDetails {
        thumbnail_url: img(d.thumbnail_url.as_deref()),
        background_url: img(d.background_url.as_deref()),
        logo_url: img(d.logo_url.as_deref()),
        cast: proxied_cast(d.cast),
        seasons: d
            .seasons
            .into_iter()
            .map(|s| SeasonArt {
                poster_url: img(s.poster_url.as_deref()),
                ..s
            })
            .collect(),
        ..d
    }
}

/// The AniList entry behind an anime from the add-ons: a stored id, else ani.zip by the Kitsu id in its Stremio id.
/// (An IMDb id names the whole show, AniList a season: no guess from it.)
async fn anime_anilist_id(state: &MediaState, id: i64, stremio_id: &str) -> Option<i64> {
    let stored = db::external_ids(&state.conn(), id)
        .ok()
        .and_then(|ids| ids.into_iter().find(|(k, _)| k == "anilist"))
        .and_then(|(_, v)| v.parse().ok());
    if stored.is_some() {
        return stored;
    }
    let kitsu = stremio_id.strip_prefix("kitsu:")?.split(':').next()?;
    people::anilist_id_from(state, "kitsu_id", kitsu).await
}

fn runtime_minutes(raw: Option<&str>) -> Option<f64> {
    let t = raw?.to_lowercase();
    let mut minutes = 0.0;
    let mut number = String::new();
    for c in t.chars() {
        if c.is_ascii_digit() {
            number.push(c);
        } else if c == 'h' && !number.is_empty() {
            minutes += number.parse::<f64>().ok()? * 60.0;
            number.clear();
        } else if !number.is_empty() && (c == 'm' || c == ' ') {
            minutes += number.parse::<f64>().ok()?;
            number.clear();
        }
    }
    if !number.is_empty() {
        minutes += number.parse::<f64>().ok()?;
    }
    (minutes > 0.0).then_some(minutes)
}

#[tauri::command]
#[specta::specta]
pub async fn media_refresh<R: Runtime>(app: AppHandle<R>, state: St<'_>, id: u32) -> Result<u32, AppError> {
    let added = refresh_media(&state, id as i64).await?;
    changed(&app);
    Ok(added as u32)
}

/// A title's detail and episode list as its media source answers them (an AniList-backed title: AniList's entry in
/// the same shape), with the source's name and site.
async fn fetch_detail(
    state: &MediaState,
    source_id: i64,
    url: &str,
) -> Result<(Value, Vec<Value>, String, Option<String>), AppError> {
    if source_id == anilist::SOURCE_ID {
        let id = anilist::id_of(url).ok_or_else(|| AppError::NotFound(url.to_string()))?;
        let entry = anilist::entry(state, id)
            .await
            .map_err(AppError::Source)?
            .ok_or_else(|| AppError::NotFound("AniList doesn't have this title".into()))?;
        let zip = anilist::anizip(state, id).await;
        let detail = anilist::detail(&entry, zip.as_deref(), false);
        let list = detail["episodes"].as_array().cloned().unwrap_or_default();
        return Ok((detail, list, anilist::NAME.into(), Some("https://anilist.co".into())));
    }
    let installed = state
        .sources
        .get(source_id)
        .ok_or_else(|| AppError::NotFound("This title's source is not installed".into()))?;
    let options = CallOptions::default();
    let detail = installed.source.get_detail(url, &options).await?;
    let mut list = detail["episodes"].as_array().cloned().unwrap_or_default();
    if list.is_empty() {
        list = installed
            .source
            .get_episodes(url, &options)
            .await?
            .as_array()
            .cloned()
            .unwrap_or_default();
    }
    Ok((
        detail,
        list,
        installed.entry.name.clone(),
        installed.entry.base_url.clone(),
    ))
}

/// The episodes of a fetched list as rows to store. An anime's flat list is split into seasons where the source, the
/// names or a restart in the numbering show them (`contracts/fixtures/episode-seasons`), so the page shows the season
/// picker as a Movies & TV show does.
fn network_episodes(list: &[Value], anime: bool) -> Vec<db::NetworkEpisode> {
    let rows: Vec<(String, f64, &Value)> = list
        .iter()
        .enumerate()
        .filter_map(|(i, e)| {
            let url = text(e, "url")?;
            Some((
                url,
                e.get("number").and_then(Value::as_f64).unwrap_or((i + 1) as f64),
                e,
            ))
        })
        .collect();
    let seasons = if anime {
        let entries: Vec<episode_seasons::Entry> = rows
            .iter()
            .map(|(_, number, e)| episode_seasons::Entry {
                title: text(e, "title"),
                number: *number,
                season: e
                    .get("season")
                    .or_else(|| e.get("seasonNumber"))
                    .and_then(Value::as_f64),
            })
            .collect();
        episode_seasons::seasons(&entries)
    } else {
        vec![]
    };
    rows.into_iter()
        .enumerate()
        .map(|(i, (url, number, e))| db::NetworkEpisode {
            name: text(e, "title").unwrap_or_else(|| format!("Episode {number}")),
            url,
            number,
            season: seasons.get(i).copied().unwrap_or(episode_seasons::UNSET),
            date_upload: 0,
            filler: e.get("filler").and_then(Value::as_bool).unwrap_or(false),
            summary: text(e, "description"),
            preview_url: text(e, "thumbnail"),
        })
        .collect()
}

pub async fn refresh_media(state: &MediaState, id: i64) -> Result<usize, AppError> {
    let m = db::media(&state.conn(), id)?.ok_or_else(|| AppError::NotFound(format!("media {id}")))?;
    if jellyfin::is_server(state, m.source_id) {
        return jellyfin::refresh(state, &m).await;
    }
    if shares::is_share(state, m.source_id) {
        return shares::refresh(state, &m).await;
    }
    if m.source_id == slib::SOURCE_ID {
        let reference = yorin_stremio::models::Ref::parse(&m.url).ok_or_else(|| AppError::NotFound(m.url.clone()))?;
        let addons = state.addons();
        let origin = origin_addon(&state.conn(), id);
        let targets = addons::meta_targets(
            &addons,
            origin.as_deref().and_then(|k| addon_by_key(&addons, k)),
            &reference.kind,
            &reference.id,
        );
        let mut meta = None;
        let mut answered_by = None;
        for addon in &targets {
            if let Ok(Some(found)) = state
                .stremio
                .meta(&addon.manifest_url, &reference.kind, &reference.id)
                .await
            {
                meta = Some(found);
                answered_by = Some(addon_key(&addon.manifest_url));
                break;
            }
        }
        let meta = meta.ok_or_else(|| {
            let tried: Vec<&str> = targets.iter().map(|a| a.name()).collect();
            AppError::NotFound(if tried.is_empty() {
                "No add-on has information for this title".into()
            } else {
                format!("{} has no information for this title", tried.join(", "))
            })
        })?;
        if let Some(k) = answered_by {
            let json = serde_json::to_string(&k).unwrap_or_default();
            db::set_setting(&state.conn(), slib::SOURCE_ID, &meta_addon_key(id), Some(&json))?;
        }
        {
            let conn = state.conn();
            db::update_details(
                &conn,
                id,
                &db::NetworkMedia {
                    title: meta.name.clone(),
                    description: meta.description.clone(),
                    genre: (!meta.genres.is_empty()).then(|| meta.genres.join(", ")),
                    status: status_number(meta.status.as_deref()),
                    thumbnail_url: meta.poster.clone(),
                    background_url: meta.background.clone(),
                    year: meta.year(),
                },
            )?;
            for (k, v) in slib::external_ids(&meta) {
                db::set_external_id(&conn, id, &k, &v)?;
            }
        }
        let mut facts = vec![];
        let mut push = |label: &str, value: Option<String>| {
            if let Some(v) = value.filter(|v| !v.is_empty()) {
                facts.push(Fact {
                    label: label.into(),
                    value: v,
                });
            }
        };
        push("Released", meta.released.as_ref().map(|r| r.chars().take(10).collect()));
        push("Runtime", meta.runtime.clone());
        push(
            "Director",
            (!meta.directors.is_empty()).then(|| meta.directors.join(", ")),
        );
        push("Writers", (!meta.writers.is_empty()).then(|| meta.writers.join(", ")));
        push("Country", meta.country.clone());
        push("IMDb rating", meta.imdb_rating.map(|r| format!("{r:.1}")));
        push("Awards", meta.awards.clone());
        let imdb = meta.imdb_id.clone().or_else(|| slib::imdb_id_from_url(&m.url));
        let mut extras = people::stremio_extras(state, !meta.is_movie(), imdb.as_deref(), meta.tmdb_id).await;
        // Anime from the add-ons: AniList's characters, facts and full-size art fill what TMDB and TVmaze lacked.
        if m.kind == MediaKind::Anime {
            if let Some(aid) = anime_anilist_id(state, id, &reference.id).await {
                extras.merge(people::anilist_extras(state, aid).await);
            }
        }
        let mut info = TitleInfo {
            country: meta.country.clone(),
            awards: meta.awards.clone(),
            start_date: meta.released.as_ref().map(|r| r.chars().take(10).collect()),
            episode_minutes: runtime_minutes(meta.runtime.as_deref()).map(|m| m as u32),
            ratings: meta
                .imdb_rating
                .map(|v| Rating {
                    value: v,
                    source: "IMDb".into(),
                })
                .into_iter()
                .collect(),
            ..Default::default()
        };
        info.fill(std::mem::take(&mut extras.info));
        let mut links: Vec<Link> = imdb
            .iter()
            .map(|i| Link {
                label: "IMDb".into(),
                url: format!("https://www.imdb.com/title/{i}/"),
            })
            .collect();
        for l in std::mem::take(&mut extras.links) {
            if !links.iter().any(|x| x.label == l.label) {
                links.push(l);
            }
        }
        let mut conn = state.conn();
        let stored = StoredMeta {
            year_range: meta.release_info.clone(),
            studio: None,
            director: extras
                .directors
                .first()
                .cloned()
                .or_else(|| meta.directors.first().cloned()),
            runtime_minutes: runtime_minutes(meta.runtime.as_deref()),
            rating: meta.imdb_rating.map(|v| Rating {
                value: v,
                source: "IMDb".into(),
            }),
            cast: if extras.cast.is_empty() {
                meta.cast
                    .iter()
                    .map(|n| CastMember {
                        name: n.clone(),
                        ..Default::default()
                    })
                    .collect()
            } else {
                extras.cast
            },
            facts,
            links,
            trailer_url: meta.trailer_urls().into_iter().next(),
            web_url: Some(slib::web_url(&m.url, imdb.as_deref())),
            has_dub: false,
            status: meta.status.clone(),
            logo_url: extras.logo_url.or_else(|| meta.logo.clone()),
            directors: if extras.directors.is_empty() {
                meta.directors.clone()
            } else {
                extras.directors
            },
            writers: if extras.writers.is_empty() {
                meta.writers.clone()
            } else {
                extras.writers
            },
            seasons: extras.seasons,
            poster_url: extras.poster_url.or_else(|| hd_poster(meta.poster.as_deref())),
            backdrop_url: meta
                .background
                .as_deref()
                .and_then(|b| hd_backdrop(Some(b)))
                .or(extras.backdrop_url),
            info,
            version: META_VERSION,
        };
        db::set_meta_json(&conn, id, &serde_json::to_string(&stored).unwrap_or_default())?;
        let episodes: Vec<db::NetworkEpisode> = slib::episodes(&meta)
            .into_iter()
            .map(|e| db::NetworkEpisode {
                name: e.title.clone().unwrap_or_default(),
                url: e.url,
                number: e.number,
                season: e.season.map(|s| s as f64).unwrap_or(-1.0),
                date_upload: e.released_ms.unwrap_or(0),
                filler: false,
                summary: e.overview,
                preview_url: e.thumbnail,
            })
            .collect();
        return Ok(db::sync_episodes(&mut conn, id, &episodes)?);
    }

    let (detail, list, source_name, base_url) = fetch_detail(state, m.source_id, &m.url).await?;
    let genres: Vec<String> = detail["genres"]
        .as_array()
        .map(|g| g.iter().filter_map(|x| x.as_str().map(str::to_string)).collect())
        .unwrap_or_default();
    let studios: Vec<String> = detail["studios"]
        .as_array()
        .map(|g| g.iter().filter_map(|x| x.as_str().map(str::to_string)).collect())
        .unwrap_or_default();
    // An anime's characters and staff (AniList), asked before the database is locked.
    let anilist_id = text(&detail, "anilistId")
        .and_then(|v| v.parse::<i64>().ok())
        .or_else(|| {
            db::external_ids(&state.conn(), id)
                .ok()?
                .into_iter()
                .find(|(k, _)| k == "anilist")
                .and_then(|(_, v)| v.parse().ok())
        });
    let extras = match anilist_id.filter(|_| m.kind == MediaKind::Anime) {
        Some(aid) => people::anilist_extras(state, aid).await,
        None => people::Extras::default(),
    };
    let mut conn = state.conn();
    db::update_details(
        &conn,
        id,
        &db::NetworkMedia {
            title: text(&detail, "title").unwrap_or(m.title.clone()),
            description: text(&detail, "description"),
            genre: (!genres.is_empty()).then(|| genres.join(", ")),
            status: status_number(text(&detail, "status").as_deref()),
            thumbnail_url: text(&detail, "cover"),
            background_url: text(&detail, "banner").or_else(|| text(&detail, "background")),
            year: detail.get("year").and_then(Value::as_i64),
        },
    )?;
    for key in ["malId", "anilistId", "tmdbId", "kitsuId"] {
        if let Some(v) = text(&detail, key) {
            let provider = match key {
                "malId" => "mal",
                "anilistId" => "anilist",
                "tmdbId" => "tmdb",
                _ => "kitsu",
            };
            db::set_external_id(&conn, id, provider, &v)?;
        }
    }
    let has_dub = detail.get("dubCount").and_then(Value::as_i64).unwrap_or(0) > 0
        || list
            .iter()
            .any(|e| e.get("hasDub").and_then(Value::as_bool) == Some(true));
    let stored = StoredMeta {
        studio: studios.first().cloned(),
        facts: [
            ("Watching on", Some(source_name)),
            ("Status", text(&detail, "status")),
            ("Studios", (!studios.is_empty()).then(|| studios.join(", "))),
            ("Episodes", Some(list.len().to_string())),
        ]
        .into_iter()
        .filter_map(|(l, v)| v.map(|value| Fact { label: l.into(), value }))
        .collect(),
        links: text(&detail, "malId")
            .map(|i| Link {
                label: "MyAnimeList".into(),
                url: format!("https://myanimelist.net/anime/{i}"),
            })
            .into_iter()
            .chain(extras.links)
            .collect(),
        web_url: match state.sources.get(m.source_id) {
            Some(installed) => installed.entry.page_url(&m.url),
            None => base_url.map(|b| format!("{}/{}", b.trim_end_matches('/'), m.url.trim_start_matches('/'))),
        },
        has_dub,
        status: text(&detail, "status"),
        version: META_VERSION,
        cast: extras.cast,
        poster_url: extras.poster_url,
        // The source's own background first (a full backdrop), then ani.zip's fanart, then AniList's banner.
        backdrop_url: text(&detail, "background").or(extras.backdrop_url),
        info: TitleInfo {
            studios: studios.clone(),
            ..Default::default()
        }
        .filled(extras.info),
        director: extras.directors.first().cloned(),
        directors: extras.directors,
        writers: extras.writers,
        ..Default::default()
    };
    db::set_meta_json(&conn, id, &serde_json::to_string(&stored).unwrap_or_default())?;
    Ok(db::sync_episodes(
        &mut conn,
        id,
        &network_episodes(&list, m.kind == MediaKind::Anime),
    )?)
}

#[tauri::command]
#[specta::specta]
pub async fn media_episodes(state: St<'_>, id: u32) -> Result<Vec<EpisodeRow>, AppError> {
    let mut rows = db::episodes(&state.conn(), id as i64)?;
    for r in &mut rows {
        r.preview_url = img(r.preview_url.as_deref());
    }
    Ok(rows)
}

#[tauri::command]
#[specta::specta]
pub async fn media_similar(state: St<'_>, id: u32) -> Result<Vec<MediaCard>, AppError> {
    let m = db::media(&state.conn(), id as i64)?.ok_or_else(|| AppError::NotFound(format!("media {id}")))?;
    if m.source_id != slib::SOURCE_ID {
        return Ok(vec![]);
    }
    let kind = if m.kind == MediaKind::Movie { "movie" } else { "series" };
    let genre = m
        .genre
        .as_deref()
        .and_then(|g| g.split(',').next())
        .map(str::trim)
        .unwrap_or("");
    let addons = state.addons();
    for addon in addons.iter().filter(|a| a.is_usable()) {
        for catalog in addon.manifest.catalogs.iter().filter(|c| c.kind == kind) {
            if genre.is_empty() || !catalog.genre_options().iter().any(|g| g == genre) {
                continue;
            }
            if let Ok(metas) = state
                .stremio
                .catalog(&addon.manifest_url, catalog, &[("genre", genre)])
                .await
            {
                let cards: Vec<MediaCard> = metas
                    .iter()
                    .filter(|x| slib::entry_url(&x.kind, &x.id) != m.url)
                    .take(18)
                    .map(|x| stremio_card(&state, x, None))
                    .collect();
                if !cards.is_empty() {
                    return Ok(cards);
                }
            }
        }
    }
    Ok(vec![])
}

#[tauri::command]
#[specta::specta]
pub async fn media_set_favorite<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    id: u32,
    favorite: bool,
    category_ids: Vec<u32>,
) -> Result<(), AppError> {
    let cats: Vec<i64> = category_ids.into_iter().map(i64::from).collect();
    if favorite {
        anime_on_add(&app, &state, id as i64).await?;
    }
    db::set_favorite(&state.conn(), id as i64, favorite, &cats)?;
    changed(&app);
    if favorite {
        crate::account::activity(&app, "added", yorin_account::keys::Owner::Media, id as i64);
    }
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_set_seen<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    episode_ids: Vec<u32>,
    seen: bool,
) -> Result<(), AppError> {
    let ids: Vec<i64> = episode_ids.into_iter().map(i64::from).collect();
    db::set_seen(&state.conn(), &ids, seen)?;
    jellyfin::mark_played(&app, &state, &ids, seen);
    changed(&app);
    if let (true, Some(first)) = (seen, ids.first()) {
        crate::account::unit_finished(&app, yorin_account::keys::Owner::Media, *first);
    }
    crate::downloads::auto::nudge(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_mark_previous_seen<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    episode_id: u32,
) -> Result<(), AppError> {
    db::mark_previous_seen(&state.conn(), episode_id as i64)?;
    changed(&app);
    crate::downloads::auto::nudge(&app);
    Ok(())
}

// MARK: library

#[tauri::command]
#[specta::specta]
pub async fn media_library(state: St<'_>, mode: String) -> Result<Vec<MediaLibraryEntry>, AppError> {
    // `db::library` asks for names while it holds the connection, and server and share names are read from that same
    // connection: read them first, or the lookup locks it a second time and every command waits forever.
    let own: HashMap<i64, String> = jellyfin::records(&state)
        .into_iter()
        .map(|r| (r.source_id, r.name))
        .chain(shares::records(&state).into_iter().map(|r| (r.source_id, r.name)))
        .collect();
    let names = |sid: i64| {
        own.get(&sid)
            .cloned()
            .unwrap_or_else(|| source_name_without_db(&state, sid))
    };
    let mut rows = db::library(&state.conn(), &kinds(&mode), &names)?;
    for r in &mut rows {
        r.thumbnail_url = img(r.thumbnail_url.as_deref());
    }
    Ok(rows)
}

#[tauri::command]
#[specta::specta]
pub async fn media_continue(state: St<'_>, mode: String, limit: u32) -> Result<Vec<ContinueItem>, AppError> {
    let conn = state.conn();
    let hidden = continue_hidden(&conn);
    let rows = db::continue_watching(&conn, &kinds(&mode), limit as i64 + hidden.len() as i64)?;
    drop(conn);
    let mut rows = visible_continue(rows, &hidden, limit as usize);
    for r in &mut rows {
        r.still_url = img(r.still_url.as_deref());
        r.thumbnail_url = img(r.thumbnail_url.as_deref());
    }
    Ok(rows)
}

const CONTINUE_HIDDEN: &str = "continue-hidden:";

/// Titles removed from Continue watching, with when (ms).
fn continue_hidden(conn: &yorin_db::rusqlite::Connection) -> HashMap<u32, f64> {
    db::settings_with_prefix(conn, TITLE_STATE, CONTINUE_HIDDEN)
        .unwrap_or_default()
        .into_iter()
        .filter_map(|(k, v)| Some((k[CONTINUE_HIDDEN.len()..].parse().ok()?, v.parse().ok()?)))
        .collect()
}

/// Continue watching without the titles the user removed — until they watch them again (a newer `last_seen`).
fn visible_continue(rows: Vec<ContinueItem>, hidden: &HashMap<u32, f64>, limit: usize) -> Vec<ContinueItem> {
    rows.into_iter()
        .filter(|r| hidden.get(&r.media_id).is_none_or(|at| r.last_seen_at > *at))
        .take(limit)
        .collect()
}

/// "Remove from Continue watching" (the × on a card): hides the title there only; its history, progress and
/// library entry stay, and it comes back when it is watched again.
#[tauri::command]
#[specta::specta]
pub async fn media_hide_continue<R: Runtime>(app: AppHandle<R>, state: St<'_>, media_id: u32) -> Result<(), AppError> {
    let key = format!("{CONTINUE_HIDDEN}{media_id}");
    db::set_setting(
        &state.conn(),
        TITLE_STATE,
        &key,
        Some(&yorin_db::manga::now_ms().to_string()),
    )?;
    let _ = app.emit(EVENT_MEDIA_CHANGED, ());
    Ok(())
}

/// Undo for `media_hide_continue`.
#[tauri::command]
#[specta::specta]
pub async fn media_unhide_continue<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_id: u32,
) -> Result<(), AppError> {
    db::set_setting(
        &state.conn(),
        TITLE_STATE,
        &format!("{CONTINUE_HIDDEN}{media_id}"),
        None,
    )?;
    let _ = app.emit(EVENT_MEDIA_CHANGED, ());
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_categories(state: St<'_>) -> Result<Vec<MediaCategory>, AppError> {
    Ok(db::categories(&state.conn())?)
}

#[tauri::command]
#[specta::specta]
pub async fn media_category_create(
    state: St<'_>,
    name: String,
    section: Option<String>,
) -> Result<MediaCategory, AppError> {
    let conn = state.conn();
    // Names are unique within what one library shows (its own and the shared categories).
    let taken = match section.as_deref() {
        Some(s) => db::categories_in(&conn, s)?,
        None => db::categories(&conn)?,
    };
    if taken.iter().any(|c| c.name.eq_ignore_ascii_case(name.trim())) {
        return Err(AppError::Settings(format!(
            "A category named {} already exists",
            name.trim()
        )));
    }
    Ok(db::create_category_in(&conn, name.trim(), section.as_deref())?)
}

/// Moves a media category to the Anime (`anime`) or Movies & TV (`movies`) library, or shares it (`None`).
#[tauri::command]
#[specta::specta]
pub async fn media_category_set_section<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    id: u32,
    section: Option<String>,
) -> Result<(), AppError> {
    db::set_category_section(&state.conn(), id as i64, section.as_deref())?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_category_rename(state: St<'_>, id: u32, name: String) -> Result<(), AppError> {
    Ok(db::rename_category(&state.conn(), id as i64, name.trim())?)
}

#[tauri::command]
#[specta::specta]
pub async fn media_category_delete(state: St<'_>, id: u32) -> Result<(), AppError> {
    Ok(db::delete_category(&state.conn(), id as i64)?)
}

#[tauri::command]
#[specta::specta]
pub async fn media_categories_reorder(state: St<'_>, ids: Vec<u32>) -> Result<(), AppError> {
    let ids: Vec<i64> = ids.into_iter().map(i64::from).collect();
    Ok(db::reorder_categories(&state.conn(), &ids)?)
}

#[tauri::command]
#[specta::specta]
pub async fn media_set_categories<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_ids: Vec<u32>,
    category_ids: Vec<u32>,
) -> Result<(), AppError> {
    let m: Vec<i64> = media_ids.into_iter().map(i64::from).collect();
    let c: Vec<i64> = category_ids.into_iter().map(i64::from).collect();
    db::set_categories(&state.conn(), &m, &c)?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_library_remove<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_ids: Vec<u32>,
) -> Result<(), AppError> {
    let m: Vec<i64> = media_ids.into_iter().map(i64::from).collect();
    db::remove_from_library(&state.conn(), &m)?;
    changed(&app);
    Ok(())
}

// MARK: streams and playback

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StreamProvider {
    pub id: String,
    pub name: String,
    pub icon_url: Option<String>,
    pub qualities: Vec<String>,
    pub matched_title: Option<String>,
    pub count: u32,
    pub error: Option<String>,
    pub remembered: bool,
    /// Every stream of this provider is a torrent (listed after the others).
    pub p2p: bool,
    /// It didn't answer in time (`error` is "Timed out"): the list offers Retry.
    pub timed_out: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StreamOption {
    pub id: String,
    pub provider_id: String,
    pub provider_name: String,
    pub quality: String,
    pub container: String,
    pub kind: String,
    pub audio_lang: Option<String>,
    pub label: Option<String>,
    pub subtitles: u32,
    pub binge_group: Option<String>,
    /// A torrent stream (`tags.source` is then `p2p`); ranked after HTTP/debrid streams of the same language fit.
    pub p2p: bool,
    /// Why it can't start now ("Needs a VPN"); `None` when it can.
    pub blocked: Option<String>,
    /// The provider's own text (Stremio: `name`, then `title`), line breaks kept.
    pub raw: Option<String>,
    /// What that text says, for the chips.
    pub tags: StreamTags,
    /// How its audio fits the language preference: `preferred`, `ok`, `multi`, `unknown`, `other`.
    pub audio_match: String,
    /// Its place in the order Play tries streams (0 is what Play picks).
    pub rank: u32,
    /// The torrent behind it (P2P, TorBox, a debrid add-on's torrent): failover skips a second stream with the same
    /// file from the same provider, it fails the same way.
    pub info_hash: Option<String>,
    pub file_idx: Option<u32>,
    /// A debrid stream the service doesn't hold yet: listed, never autoplayed or failed over to.
    pub uncached_debrid: bool,
}

/// The parsed release text ([`ReleaseInfo`]) as the stream list shows it.
#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StreamTags {
    pub resolution: Option<String>,
    pub hdr: Vec<String>,
    pub size_bytes: Option<f64>,
    /// `debrid`, `http`, `p2p`.
    pub source: Option<String>,
    pub debrid: Option<String>,
    pub cached: Option<bool>,
    pub codec: Option<String>,
    pub audio_format: Option<String>,
    pub release: Option<String>,
    pub audio_langs: Vec<String>,
    pub multi_audio: bool,
    pub dual_audio: bool,
    pub sub_langs: Vec<String>,
    pub seeders: Option<u32>,
}

impl From<&ReleaseInfo> for StreamTags {
    fn from(r: &ReleaseInfo) -> Self {
        Self {
            resolution: r.resolution.clone(),
            hdr: r.hdr.clone(),
            size_bytes: r.size_bytes.map(|b| b as f64),
            source: r.source.clone(),
            debrid: r.debrid.clone(),
            cached: r.cached,
            codec: r.codec.clone(),
            audio_format: r.audio_format.clone(),
            release: r.release.clone(),
            audio_langs: r.audio_langs.clone(),
            multi_audio: r.multi_audio,
            dual_audio: r.dual_audio,
            sub_langs: r.sub_langs.clone(),
            seeders: r.seeders,
        }
    }
}

/// The audio language preference the webview sends with stream lists and Play, with the preferred quality.
#[derive(Debug, Clone, Default, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AudioPreference {
    /// A language code ("en"); null turns the preference off.
    pub preferred: Option<String>,
    #[serde(default)]
    pub also_ok: Vec<String>,
    /// Settings › Preferred quality: a height (2160, 1080, 720, 480); null = best available.
    #[serde(default)]
    pub quality: Option<u32>,
    /// Smaller files first among streams of the same quality.
    #[serde(default)]
    pub prefer_smaller: bool,
}

/// The preference for a title: remembered for downloads, and off for anime (Sub/Dub decides there).
fn audio_prefs(state: &MediaState, kind: MediaKind, sent: Option<AudioPreference>) -> AudioPrefs {
    let prefs = match sent {
        Some(p) => {
            *state.quality.lock().unwrap_or_else(|e| e.into_inner()) = QualityPref {
                height: p.quality.map(|q| q.min(4320) as i32),
                smaller: p.prefer_smaller,
            };
            let prefs = AudioPrefs {
                preferred: p.preferred.filter(|l| !l.trim().is_empty()),
                also_ok: p.also_ok,
            };
            *state.audio.lock().unwrap_or_else(|e| e.into_inner()) = prefs.clone();
            prefs
        }
        None => state.audio.lock().unwrap_or_else(|e| e.into_inner()).clone(),
    };
    if kind == MediaKind::Anime {
        AudioPrefs::default()
    } else {
        prefs
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct StreamList {
    pub providers: Vec<StreamProvider>,
    pub streams: Vec<StreamOption>,
    pub hidden_torrents: u32,
    pub links: Vec<Link>,
    /// An AniList title: each anime source's match (`docs/anime-match.md`); empty otherwise.
    pub matches: Vec<SourceMatch>,
    /// Providers asked that haven't answered yet ("Still searching: …").
    pub pending: Vec<PendingProvider>,
    /// Every provider has answered or timed out.
    pub complete: bool,
    /// The provider this title last played from (any episode), whether or not it is listed: "When I press Play:
    /// Continue with last source" starts its best stream, or asks when it has none.
    pub remembered_provider: Option<String>,
}

/// "Matched: <title> · <source>" with its note, or "Couldn't find it on <source>" (`title` none).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceMatch {
    pub provider_id: String,
    pub source_name: String,
    /// The source's title that was matched; none when the source has no match.
    pub title: Option<String>,
    /// "Verified by MAL id", "92% title match", "Your choice", or the AniList fallback label.
    pub note: String,
    /// AniList couldn't identify the title: the match came from the source's own search.
    pub fallback: bool,
}

/// The match lines of an AniList title's sources, matched ones first.
fn source_matches(matches: &anilist::Matches) -> Vec<SourceMatch> {
    let fallback = matches.identity != anilist::IdentityState::Known;
    let found = matches.found.iter().map(|f| SourceMatch {
        provider_id: format!("source:{}", f.source_id),
        source_name: f.name.clone(),
        title: Some(f.title.clone()),
        note: anilist::match_note(matches.identity, &f.name, Some(f)),
        fallback: fallback && !f.manual,
    });
    let missing = matches.missing.iter().map(|(id, name)| SourceMatch {
        provider_id: format!("source:{id}"),
        source_name: name.clone(),
        title: None,
        note: anilist::match_note(matches.identity, name, None),
        fallback,
    });
    found.chain(missing).collect()
}

/// A provider still being asked.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct PendingProvider {
    pub id: String,
    pub name: String,
}

fn option_of(id: &str, r: &Resolved, prefs: &AudioPrefs, rank: usize, blocked: Option<&str>) -> StreamOption {
    StreamOption {
        id: id.to_string(),
        provider_id: r.provider_id.clone(),
        provider_name: r.provider_name.clone(),
        quality: r.stream.quality.clone().unwrap_or_else(|| "auto".into()),
        container: match r.stream.container {
            StreamContainer::Unknown if r.offer.is_some() => "file".into(),
            StreamContainer::Unknown => "hls".into(),
            c => c.as_str().into(),
        },
        kind: match r.stream.kind {
            StreamKind::Unknown => "sub".into(),
            k => k.as_str().into(),
        },
        audio_lang: r.stream.audio_lang.clone(),
        label: r.stream.label.clone(),
        subtitles: r.stream.subtitles.len() as u32,
        binge_group: r.binge_group.clone(),
        raw: r.raw.clone(),
        tags: StreamTags::from(&r.info),
        audio_match: audio::audio_match(&r.info, prefs).as_str().into(),
        rank: rank as u32,
        p2p: r.is_p2p(),
        blocked: blocked.filter(|_| r.is_p2p()).map(str::to_string),
        info_hash: r.torrent().map(|t| t.info_hash.clone()),
        file_idx: r.torrent().and_then(|t| t.file_idx.and_then(|i| u32::try_from(i).ok())),
        uncached_debrid: r.is_uncached_debrid(),
    }
}

/// What a stream's text says; the title and episode name are words that never count as languages.
fn release_info(raw: Option<&str>, filename: Option<&str>, audio_lang: Option<&str>, hint: &str) -> ReleaseInfo {
    let text = [raw, filename].into_iter().flatten().collect::<Vec<_>>().join("\n");
    let mut info = release::parse(&text, Some(hint));
    if let Some(lang) = audio_lang.filter(|l| !l.trim().is_empty()) {
        let code = yorin_media_core::language::canonical(lang);
        if !info.audio_langs.contains(&code) {
            info.audio_langs.insert(0, code);
        }
    }
    info
}

/// How long one provider may take: then its row says "Timed out", with Retry (`docs/LIVE_STREAMS.md`).
pub const PROVIDER_TIMEOUT: Duration = Duration::from_secs(25);
/// Extension sources and plugins (JavaScript) get a little longer: they fetch a page or two before the video.
pub const JS_PROVIDER_TIMEOUT: Duration = Duration::from_secs(30);
/// The anime id lookup (AniList, Kitsu, ani.zip) has its own budget before any provider's timer starts.
const ANIME_ID_TIMEOUT: Duration = Duration::from_secs(8);
/// How long one add-on lane may take: an add-on served by the Yorin engine (a CloudStream extension, which can check
/// dozens of sites) gets `yorin_stremio::client::ENGINE_STREAM_TIMEOUT`, any other [`PROVIDER_TIMEOUT`]. Play still
/// starts [`PLAY_GRACE`] after the first playable stream, so it never waits for a slow lane.
fn provider_timeout(engine_served: bool) -> Duration {
    yorin_stremio::client::stream_timeout_for(engine_served, PROVIDER_TIMEOUT)
}

/// How long an engine add-on lane waits before asking again when the Yorin server was still starting.
const ENGINE_RETRY: Duration = Duration::from_secs(1);

/// An error text that means the add-on could not be reached (not an HTTP status, a timeout or a bad manifest).
fn is_connection_error(text: &str) -> bool {
    !(text.starts_with("HTTP ") || text == "Timed out" || text == "No answer" || text == "Not a Stremio add-on")
}

/// Runs `attempt`; while it fails with a connection error and `starting()` says the Yorin server is still starting,
/// waits `delay` and asks again. The caller's lane timeout bounds the loop. A stopped or failed server fails at once.
async fn retry_while_starting<T, F, Fut>(
    starting: impl Fn() -> bool,
    delay: Duration,
    mut attempt: F,
) -> Result<T, String>
where
    F: FnMut() -> Fut,
    Fut: std::future::Future<Output = Result<T, String>>,
{
    loop {
        match attempt().await {
            Err(e) if is_connection_error(&e) && starting() => tokio::time::sleep(delay).await,
            other => return other,
        }
    }
}

/// The lane the title was opened from, as a provider id: its add-on (a Stremio entry), its server or shared folder,
/// or its own media source. AniList titles have none.
fn origin_lane(state: &MediaState, m: &db::MediaRow) -> Option<String> {
    if m.source_id == slib::SOURCE_ID {
        return origin_addon(&state.conn(), m.id)
            .filter(|k| !k.is_empty())
            .map(|k| format!("addon:{k}"));
    }
    if m.source_id == anilist::SOURCE_ID {
        return None;
    }
    Some(if jellyfin::is_server(state, m.source_id) {
        jellyfin::provider_of(m.source_id)
    } else if shares::is_share(state, m.source_id) {
        shares::provider_of(m.source_id)
    } else {
        format!("source:{}", m.source_id)
    })
}

/// A lane's place in the list: the origin lane goes before every other (`(0, 1)`), the rest keep `default`.
fn lane_order_of(origin: Option<&str>, provider_id: &str, default: (u8, usize)) -> (u8, usize) {
    if origin == Some(provider_id) {
        (0, 1)
    } else {
        default
    }
}

fn lane_order(l: &Lookup<'_>, provider_id: &str, default: (u8, usize)) -> (u8, usize) {
    lane_order_of(l.origin.as_deref(), provider_id, default)
}

/// A provider's answer is reused this long, so reopening the list (and Play right after it) is instant.
const ANSWER_TTL: Duration = Duration::from_secs(5 * 60);
/// Play without a pick waits this much longer after the first stream it could play, for a better one.
const PLAY_GRACE: Duration = Duration::from_millis(1500);

/// One provider's answer, ready for the list: its rows (a TorBox row next to an add-on's), its streams with ids that
/// stay the same while the answer is cached, the torrents it hid and its links.
#[derive(Clone, Default)]
struct Part {
    providers: Vec<StreamProvider>,
    resolved: Vec<(String, Resolved)>,
    hidden: usize,
    links: Vec<Link>,
    /// The add-on answered before it finished (the Yorin engine's `"partial": true`): shown, never remembered.
    partial: bool,
}

/// Recent answers by provider and request (`ANSWER_TTL`); failures are not kept, so Retry asks again.
fn answers() -> &'static Mutex<HashMap<String, (Instant, Part)>> {
    static ANSWERS: OnceLock<Mutex<HashMap<String, (Instant, Part)>>> = OnceLock::new();
    ANSWERS.get_or_init(Default::default)
}

/// Forgets every remembered answer (plugins or add-ons changed).
pub fn forget_answers() {
    answers().lock().unwrap_or_else(|e| e.into_inner()).clear();
}

fn next_stream_id(episode_id: i64) -> String {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    format!("{episode_id}-{}", NEXT.fetch_add(1, Ordering::Relaxed))
}

/// What a lookup tells the list as it goes.
enum Msg {
    /// A provider was asked; `order` keeps the list in a stable order whatever answers first.
    Asked {
        key: String,
        name: String,
        order: (u8, usize),
    },
    Answered {
        key: String,
        order: (u8, usize),
        part: Part,
    },
    /// The title's own source needs the user (a Cloudflare check): the whole lookup fails with it.
    Fatal(AppError),
    /// Every provider has answered or timed out.
    AllAnswered,
    /// An AniList title's match lines (`docs/anime-match.md`), once AniList and the sources have been searched.
    Matches(Vec<SourceMatch>),
}

/// What every provider of one lookup shares.
struct Lookup<'a> {
    state: &'a MediaState,
    episode_id: i64,
    m: db::MediaRow,
    e: EpisodeRow,
    external: HashMap<String, String>,
    category: Option<String>,
    hint: String,
    torrents_on: bool,
    /// A playback list (TorBox is asked); downloads list no torrents at all.
    playback: bool,
    is_anime: bool,
    stremio_video: Option<(String, String)>,
    /// The provider id of the lane the title was opened from (an add-on's catalog, the title's own source): that lane
    /// is always first.
    origin: Option<String>,
    tx: tokio::sync::mpsc::UnboundedSender<Msg>,
}

impl Lookup<'_> {
    fn cache_key(&self, key: &str) -> String {
        format!(
            "{}|{}|{}|{}|{key}",
            self.episode_id,
            self.category.as_deref().unwrap_or(""),
            self.torrents_on,
            self.playback
        )
    }

    /// Asks one provider: its remembered answer when there is one, else `answer` under [`PROVIDER_TIMEOUT`]. A
    /// failure (or the timeout) becomes the provider's error row.
    async fn ask<F>(&self, key: String, name: String, icon: Option<String>, order: (u8, usize), answer: F)
    where
        F: std::future::Future<Output = Result<Part, String>>,
    {
        self.ask_within(key, name, icon, order, JS_PROVIDER_TIMEOUT, answer)
            .await
    }

    /// [`Self::ask`] under `timeout` (the Yorin engine's add-ons get longer).
    async fn ask_within<F>(
        &self,
        key: String,
        name: String,
        icon: Option<String>,
        order: (u8, usize),
        timeout: Duration,
        answer: F,
    ) where
        F: std::future::Future<Output = Result<Part, String>>,
    {
        let cache_key = self.cache_key(&key);
        let hit = {
            let mut cache = answers().lock().unwrap_or_else(|e| e.into_inner());
            cache.retain(|_, (at, _)| at.elapsed() < ANSWER_TTL);
            cache.get(&cache_key).map(|(_, part)| part.clone())
        };
        if let Some(part) = hit {
            let _ = self.tx.send(Msg::Answered { key, order, part });
            return;
        }
        let _ = self.tx.send(Msg::Asked {
            key: key.clone(),
            name: name.clone(),
            order,
        });
        let part = match tokio::time::timeout(timeout, answer).await {
            Ok(Ok(part)) => {
                if !part.partial {
                    answers()
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .insert(cache_key, (Instant::now(), part.clone()));
                }
                part
            }
            Ok(Err(error)) => error_part(&key, &name, icon, None, error, false),
            Err(_) => error_part(&key, &name, icon, None, "Timed out".into(), true),
        };
        let _ = self.tx.send(Msg::Answered { key, order, part });
    }

    /// The streams of one provider row, resolved with ids.
    fn resolve(&self, provider_id: &str, provider_name: &str, list: Vec<Found>) -> Vec<(String, Resolved)> {
        list.into_iter()
            .map(|(stream, binge, hints, raw, offer)| {
                let mut info = release_info(
                    raw.as_deref(),
                    hints.as_ref().and_then(|h| h.filename.as_deref()),
                    stream.audio_lang.as_deref(),
                    &self.hint,
                );
                // How it plays decides the source: a torrent is P2P whatever its text says (TorBox debrid when TorBox
                // has it cached), a URL never is.
                let hinted_size = || {
                    hints
                        .as_ref()
                        .and_then(|h| h.video_size)
                        .and_then(|b| u64::try_from(b).ok())
                };
                match &offer {
                    Some(Offer::Torrent(t)) => {
                        info.source = Some("p2p".into());
                        info.seeders = info.seeders.or(t.seeders);
                        info.size_bytes = info.size_bytes.or_else(hinted_size);
                    }
                    Some(Offer::TorBox(_)) => {
                        info.source = Some("debrid".into());
                        info.debrid = Some(torbox::DEBRID_CODE.into());
                        info.cached = Some(true);
                        info.size_bytes = info.size_bytes.or_else(hinted_size);
                    }
                    None if info.source.is_none() || info.source.as_deref() == Some("p2p") => {
                        info.source = Some("http".into());
                    }
                    None => {}
                }
                (
                    next_stream_id(self.episode_id),
                    Resolved {
                        episode_id: self.episode_id,
                        provider_id: provider_id.into(),
                        provider_name: provider_name.into(),
                        stream,
                        binge_group: binge,
                        hints,
                        raw,
                        info,
                        offer,
                    },
                )
            })
            .collect()
    }

    /// A provider's row with its streams.
    fn found_part(
        &self,
        id: &str,
        name: &str,
        icon: Option<String>,
        matched: Option<String>,
        list: Vec<Found>,
    ) -> Part {
        let mut part = Part::default();
        self.push_found(&mut part, id, name, icon, matched, list);
        part
    }

    fn push_found(
        &self,
        part: &mut Part,
        id: &str,
        name: &str,
        icon: Option<String>,
        matched: Option<String>,
        list: Vec<Found>,
    ) {
        part.providers.push(StreamProvider {
            id: id.into(),
            name: name.into(),
            icon_url: icon,
            qualities: qualities(list.iter().map(|(s, _, _, _, _)| s)),
            matched_title: matched,
            count: list.len() as u32,
            error: None,
            remembered: false,
            p2p: !list.is_empty() && list.iter().all(|(_, _, _, _, t)| matches!(t, Some(Offer::Torrent(_)))),
            timed_out: false,
        });
        part.resolved.extend(self.resolve(id, name, list));
    }
}

fn error_part(
    id: &str,
    name: &str,
    icon: Option<String>,
    matched: Option<String>,
    error: String,
    timed_out: bool,
) -> Part {
    Part {
        providers: vec![StreamProvider {
            id: id.into(),
            name: name.into(),
            icon_url: icon,
            qualities: vec![],
            matched_title: matched,
            count: 0,
            error: Some(error),
            remembered: false,
            p2p: false,
            timed_out,
        }],
        ..Default::default()
    }
}

/// A media source's answer (a list of the prelude's video sources) as streams.
fn source_found(value: &Value) -> Vec<Found> {
    yorin_media_core::source_stream::parse(value)
        .into_iter()
        .map(|stream| {
            let raw = stream.label.clone();
            (stream, None, None, raw, None)
        })
        .collect()
}

/// How a lookup goes on after an update.
enum Next {
    Continue,
    /// Stop at this time (Play has something to play).
    StopBy(Instant),
}

/// Every provider's streams for an episode, as they answer: the title's own source (or the Stremio add-ons for
/// Stremio titles), the anime sources an AniList entry matches, every Stremio add-on that takes anime ids through the
/// anime bridge, the user's server, and the plugins. All are asked at once, each under [`PROVIDER_TIMEOUT`];
/// `update` gets the list so far after each answer (and once the providers are asked), and can end the lookup early.
///
/// Torrent streams are listed only with `torrents` (playback, never downloads) and torrent streaming on; otherwise
/// they are counted in `hidden_torrents`. They always come after HTTP/debrid streams.
async fn lookup_streams(
    state: &MediaState,
    episode_id: i64,
    category: Option<String>,
    audio: Option<AudioPreference>,
    torrents: Option<&TorrentService>,
    mut update: impl FnMut(&StreamList) -> Next,
) -> Result<(Vec<(String, Resolved)>, StreamList, AudioPrefs), AppError> {
    let torrents_on = torrents.is_some_and(|t| t.prefs().enabled);
    let blocked = torrents.and_then(|t| if torrents_on { t.blocked() } else { None });
    let (m, e, external, pref) = {
        let conn = state.conn();
        let e = db::episode(&conn, episode_id)?.ok_or_else(|| AppError::NotFound(format!("episode {episode_id}")))?;
        let m = db::media(&conn, e.media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
        let external: HashMap<String, String> = db::external_ids(&conn, m.id)?.into_iter().collect();
        let pref = db::stream_pref(&conn, m.id)?;
        (m, e, external, pref)
    };
    let prefs = audio_prefs(state, m.kind, audio);
    let stremio_video: Option<(String, String)> = if m.source_id == slib::SOURCE_ID {
        yorin_stremio::models::Ref::parse(&e.url).map(|r| (r.kind, r.id))
    } else {
        None
    };
    let origin = origin_lane(state, &m);
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
    let lookup = Lookup {
        state,
        episode_id,
        hint: format!("{} {}", m.title, e.name),
        is_anime: stremio_video.is_none() && m.kind == MediaKind::Anime,
        m,
        e,
        external,
        category,
        torrents_on,
        playback: torrents.is_some(),
        origin,
        stremio_video,
        tx,
    };
    let ask_all = async {
        ask_providers(&lookup).await;
        let _ = lookup.tx.send(Msg::AllAnswered);
    };
    let q = *state.quality.lock().unwrap_or_else(|e| e.into_inner());
    let consume = async {
        let mut asked: Vec<(String, String, (u8, usize))> = vec![];
        let mut parts: Vec<((u8, usize), String, Part)> = vec![];
        let mut stop_by: Option<Instant> = None;
        let mut fatal = None;
        let mut finished = false;
        let mut matches: Vec<SourceMatch> = vec![];
        while !finished {
            let first = match stop_by {
                Some(at) => match tokio::time::timeout_at(at.into(), rx.recv()).await {
                    Ok(m) => m,
                    Err(_) => break,
                },
                None => rx.recv().await,
            };
            let Some(first) = first else { break };
            // Everything that is already there goes into one update.
            let mut batch = vec![first];
            while let Ok(more) = rx.try_recv() {
                batch.push(more);
            }
            for msg in batch {
                match msg {
                    Msg::Asked { key, name, order } => asked.push((key, name, order)),
                    Msg::Answered { key, order, part } => {
                        asked.retain(|(k, _, _)| *k != key);
                        {
                            let mut map = state.resolved.lock().unwrap_or_else(|e| e.into_inner());
                            if map.len() > 20_000 {
                                map.retain(|_, r| r.episode_id == episode_id);
                            }
                            map.extend(part.resolved.iter().cloned());
                        }
                        parts.retain(|(_, k, _)| *k != key);
                        parts.push((order, key, part));
                    }
                    Msg::Fatal(e) => fatal = Some(e),
                    Msg::AllAnswered => finished = true,
                    Msg::Matches(m) => matches = m,
                }
            }
            if fatal.is_some() {
                break;
            }
            let (_, mut list) = snapshot(&lookup, &pref, &prefs, &q, blocked, &mut parts, &asked);
            list.matches = matches.clone();
            if let Next::StopBy(at) = update(&list) {
                stop_by = Some(stop_by.map_or(at, |s| s.min(at)));
            }
        }
        (fatal, parts, matches)
    };
    futures_util::pin_mut!(ask_all);
    futures_util::pin_mut!(consume);
    let (fatal, mut parts, matches) = match futures_util::future::select(consume, ask_all).await {
        futures_util::future::Either::Left((out, _)) => out,
        futures_util::future::Either::Right(((), consume)) => consume.await,
    };
    if let Some(e) = fatal {
        return Err(e);
    }
    // The final list: nothing pending (a lookup that stopped early leaves the rest out).
    let (resolved, mut list) = snapshot(&lookup, &pref, &prefs, &q, blocked, &mut parts, &[]);
    list.complete = true;
    list.matches = matches;
    // The pinned lookup still borrows the preference.
    Ok((resolved, list, prefs.clone()))
}

/// The list from the answers so far, in a stable order: HTTP/debrid before torrents, the remembered provider first,
/// then the order providers were asked in; each stream ranked as Play would try it.
fn snapshot(
    lookup: &Lookup<'_>,
    pref: &db::StreamPref,
    prefs: &AudioPrefs,
    q: &QualityPref,
    blocked: Option<&str>,
    parts: &mut [((u8, usize), String, Part)],
    asked: &[(String, String, (u8, usize))],
) -> (Vec<(String, Resolved)>, StreamList) {
    parts.sort_by_key(|p| p.0);
    let mut providers: Vec<StreamProvider> = vec![];
    let mut resolved: Vec<(String, Resolved)> = vec![];
    let mut hidden = 0usize;
    let mut links: Vec<Link> = vec![];
    for (_, _, part) in parts.iter() {
        for p in &part.providers {
            if providers.iter().any(|x| x.id == p.id) {
                continue;
            }
            let mut p = p.clone();
            p.remembered = p.error.is_none() && pref.provider.as_deref() == Some(p.id.as_str());
            providers.push(p);
        }
        resolved.extend(part.resolved.iter().cloned());
        hidden += part.hidden;
        for l in &part.links {
            if !links.iter().any(|x| x.url == l.url) {
                links.push(l.clone());
            }
        }
    }
    providers.sort_by_key(|p| (lookup.origin.as_deref() != Some(p.id.as_str()), p.p2p, !p.remembered));
    let order: Vec<String> = providers.iter().map(|p| p.id.clone()).collect();
    resolved.sort_by(|(_, a), (_, b)| {
        let pa = order.iter().position(|p| *p == a.provider_id).unwrap_or(usize::MAX);
        let pb = order.iter().position(|p| *p == b.provider_id).unwrap_or(usize::MAX);
        a.is_p2p().cmp(&b.is_p2p()).then(pa.cmp(&pb)).then_with(|| {
            let h = |r: &Resolved| ranker::quality_height(r.stream.quality.as_deref()).unwrap_or(0);
            h(b).cmp(&h(a))
        })
    });
    let quality = pref.quality.as_deref().and_then(|q| ranker::quality_height(Some(q)));
    let ranked: Vec<String> = play_order(resolved.clone(), pref, lookup.category.as_deref(), quality, prefs, q)
        .into_iter()
        .map(|(id, _)| id)
        .collect();
    let rank_of = |id: &str| ranked.iter().position(|x| x == id).unwrap_or(usize::MAX);
    let mut pending: Vec<&(String, String, (u8, usize))> = asked.iter().collect();
    pending.sort_by_key(|(_, _, o)| *o);
    let list = StreamList {
        streams: resolved
            .iter()
            .map(|(id, r)| option_of(id, r, prefs, rank_of(id), blocked))
            .collect(),
        providers,
        hidden_torrents: hidden as u32,
        links,
        matches: vec![],
        pending: pending
            .into_iter()
            .map(|(id, name, _)| PendingProvider {
                id: id.clone(),
                name: name.clone(),
            })
            .collect(),
        complete: asked.is_empty(),
        remembered_provider: pref.provider.clone(),
    };
    (resolved, list)
}

/// Every provider's streams for an episode, once all have answered (or timed out).
async fn collect_streams(
    state: &MediaState,
    episode_id: i64,
    category: Option<String>,
    audio: Option<AudioPreference>,
    torrents: Option<&TorrentService>,
) -> Result<(Vec<(String, Resolved)>, StreamList, AudioPrefs), AppError> {
    lookup_streams(state, episode_id, category, audio, torrents, |_| Next::Continue).await
}

/// Asks every provider of the lookup at once; each sends its answer as it comes.
async fn ask_providers(l: &Lookup<'_>) {
    let state = l.state;
    let m = &l.m;
    let server = jellyfin::is_server(state, m.source_id);
    let share = shares::is_share(state, m.source_id);
    // Anime ids (Kitsu, MAL, IMDb, TMDB) for add-ons and plugins, looked up once.
    let anime_ids = async {
        if l.is_anime {
            // Its own 8 s, before any provider's timer starts; without ids the anime lanes say so.
            tokio::time::timeout(ANIME_ID_TIMEOUT, lookup_anime_ids(state, &l.external, &l.m))
                .await
                .ok()
                .flatten()
        } else {
            None
        }
    }
    .boxed()
    .shared();

    // A title with an id other providers don't know (a CloudStream engine's `cs3:…`): the IMDb-based video they are
    // asked with, looked up once.
    let alt_video = async { alt_video_for(l).await }.boxed().shared();

    // The user's own server (Jellyfin, Emby): one stream per version of the file. A shared folder: the file.
    let server_answer = async {
        if !server && !share {
            return;
        }
        let key = if server {
            jellyfin::provider_of(m.source_id)
        } else {
            shares::provider_of(m.source_id)
        };
        let name = source_name(state, m.source_id);
        l.ask(key.clone(), name, None, (0, 0), async {
            let answer = if server {
                jellyfin::streams(state, m.source_id, &l.e.url).await
            } else {
                shares::streams(state, m.source_id, &l.e.url).await
            };
            let (name, streams) = answer.map_err(|e| e.to_string())?;
            let list: Vec<Found> = streams
                .into_iter()
                .map(|s| {
                    let raw = s.label.clone();
                    (s, None, None, raw, None)
                })
                .collect();
            Ok(l.found_part(&key, &name, None, None, list))
        })
        .await;
    };

    // An AniList-backed title: every anime source that strictly matches it, its episode with the same number (none
    // with "Watching from: Stremio add-ons").
    let matched_answers = async {
        let aid = if m.source_id == anilist::SOURCE_ID {
            let addons_only = db::flag(&state.conn(), &anilist::addons_only_flag(m.id)).unwrap_or(false);
            anilist::id_of(&m.url).filter(|_| !addons_only)
        } else if m.source_id == slib::SOURCE_ID && m.kind == MediaKind::Anime && l.e.season <= 1.0 {
            // A Stremio title that is anime (`docs/stremio-anime-detect.md`): its IMDb id maps to the first season's
            // AniList entry, so the anime sources are asked for season 1 only.
            l.external.get("anilist").and_then(|v| v.trim().parse::<i64>().ok())
        } else {
            None
        };
        let Some(aid) = aid else {
            return;
        };
        let number = l.e.number.max(1.0) as i64;
        let matches = anilist::matches(state, aid, &m.title, m.year).await;
        let _ = l.tx.send(Msg::Matches(source_matches(&matches)));
        futures_util::future::join_all(matches.found.into_iter().enumerate().map(|(i, found)| async move {
            let pid = format!("source:{}", found.source_id);
            let icon = state
                .sources
                .get(found.source_id)
                .and_then(|i| img(i.entry.icon_url.as_deref()));
            l.ask(pid.clone(), found.name.clone(), icon.clone(), (1, i), async {
                let installed = state.sources.get(found.source_id).ok_or("Not installed".to_string())?;
                let (_, list, _, _) = fetch_detail(state, found.source_id, &found.url)
                    .await
                    .map_err(|e| e.to_string())?;
                let episode = anilist::source_episode(&list, number)
                    .and_then(|ep| text(&ep, "url"))
                    .ok_or_else(|| format!("{} has no episode {number}", found.title))?;
                let options = CallOptions {
                    category: l.category.clone(),
                    ..Default::default()
                };
                let value = installed
                    .source
                    .get_video_sources(&episode, &options)
                    .await
                    .map_err(|e| e.to_string())?;
                Ok(l.found_part(&pid, &found.name, icon, Some(found.title.clone()), source_found(&value)))
            })
            .await
        }))
        .await;
    };

    // The title's own media source.
    let source_answer = async {
        if m.source_id == slib::SOURCE_ID || m.source_id == anilist::SOURCE_ID || server || share {
            return;
        }
        let pid = format!("source:{}", m.source_id);
        let Some(installed) = state.sources.get(m.source_id) else {
            let part = error_part(
                &pid,
                "Missing source",
                None,
                None,
                "This title's source is not installed".into(),
                false,
            );
            let _ = l.tx.send(Msg::Answered {
                key: pid,
                order: lane_order(l, &format!("source:{}", m.source_id), (2, 0)),
                part,
            });
            return;
        };
        let name = installed.entry.name.clone();
        let icon = img(installed.entry.icon_url.as_deref());
        let order = lane_order(l, &pid, (2, 0));
        l.ask(pid.clone(), name.clone(), icon.clone(), order, async {
            let options = CallOptions {
                category: l.category.clone(),
                ..Default::default()
            };
            match installed.source.get_video_sources(&l.e.url, &options).await {
                Ok(value) => Ok(l.found_part(&pid, &name, icon, None, source_found(&value))),
                Err(err) => {
                    if let yorin_media_src::MediaError::Challenge { .. } = err {
                        let _ = l.tx.send(Msg::Fatal(err.into()));
                        return Err("Needs a check in the browser".into());
                    }
                    Err(err.to_string())
                }
            }
        })
        .await;
    };

    // Stremio add-ons: every add-on that answers the video (Stremio titles), or for anime every add-on that takes
    // anime ids, each with its own id (`docs/stremio-anime.md`).
    let addon_answers = async {
        let addons = state.addons();
        // Anime: every ref of the entry; an add-on that has nothing for the ref it was asked with gets the next one.
        let mut anime_refs: Vec<Ref> = vec![];
        let targets: Vec<(AddonRef, Ref)> = match &l.stremio_video {
            Some((kind, id)) => {
                // An anime switched to a CloudStream extension ("Watching from") asks that extension first, whatever
                // its manifest says about this id.
                let chosen = watch_extension(&state.conn(), m.id).and_then(|key| {
                    addons.iter().find(|a| {
                        a.is_usable()
                            && addon_key(&a.manifest_url) == key
                            && a.manifest.resource_names().iter().any(|r| r == "stream")
                    })
                });
                let mut pool: Vec<&AddonRef> = addons::answering(&addons, "stream", kind, Some(id));
                if let Some(c) = chosen.filter(|c| !pool.iter().any(|a| a.manifest_url == c.manifest_url)) {
                    pool.push(c);
                }
                // Add-ons the title's own id means nothing to get the IMDb-based id instead (none: left out, logged).
                let alt = if is_foreign_id(id) {
                    alt_video.clone().await
                } else {
                    None
                };
                let foreign = is_foreign_id(id);
                let mut pool_refs: Vec<(&AddonRef, Ref)> = vec![];
                for a in &pool {
                    if foreign && !crate::yorin_server::is_managed_addon(state, &addon_key(&a.manifest_url)) {
                        match &alt {
                            Some((k, i)) => pool_refs.push((a, Ref::new(k, i))),
                            None => tracing::info!(
                                addon = %a.name(),
                                "left out of Where to watch: the title has no IMDb id to ask it with"
                            ),
                        }
                    } else {
                        pool_refs.push((a, Ref::new(kind, id)));
                    }
                }
                if let Some((k, i)) = &alt {
                    for a in addons::answering(&addons, "stream", k, Some(i)) {
                        if !pool_refs.iter().any(|(p, _)| p.manifest_url == a.manifest_url)
                            && !crate::yorin_server::is_managed_addon(state, &addon_key(&a.manifest_url))
                        {
                            pool_refs.push((a, Ref::new(k, i)));
                        }
                    }
                }
                let urls: Vec<String> = pool_refs.iter().map(|(a, _)| a.manifest_url.clone()).collect();
                cloudstream_anime::ordered(&urls, chosen.map(|c| &c.manifest_url))
                    .iter()
                    .filter_map(|u| pool_refs.iter().find(|(a, _)| &a.manifest_url == u))
                    .map(|(a, r)| ((*a).clone(), r.clone()))
                    .collect()
            }
            None if l.is_anime => {
                let capable = addons
                    .iter()
                    .any(|a| a.is_usable() && anime::support(&a.manifest) != anime::Support::None);
                if !capable {
                    return;
                }
                match anime_ids.clone().await {
                    Some(ids) => {
                        anime_refs = anime_refs_for(&ids, l.e.number);
                        let targets = anime_targets(&addons, &ids, l.e.number);
                        if targets.is_empty() {
                            let _ = l.tx.send(Msg::Answered {
                                key: "addons".into(),
                                order: (3, 0),
                                part: error_part(
                                    "addons",
                                    "Stremio add-ons",
                                    None,
                                    None,
                                    "None of your add-ons takes this anime's ids (no Kitsu or IMDb id is known for it)"
                                        .into(),
                                    false,
                                ),
                            });
                        }
                        targets
                    }
                    None => {
                        let _ = l.tx.send(Msg::Answered {
                            key: "addons".into(),
                            order: (3, 0),
                            part: error_part(
                                "addons",
                                "Stremio add-ons",
                                None,
                                None,
                                "This anime has no AniList or MAL id to ask add-ons with".into(),
                                false,
                            ),
                        });
                        return;
                    }
                }
            }
            None => vec![],
        };
        let anime_refs = &anime_refs;
        futures_util::future::join_all(targets.into_iter().enumerate().map(|(i, target)| async move {
            let key = addon_key(&target.0.manifest_url);
            let pid = format!("addon:{key}");
            let name = target.0.name().to_string();
            let icon = img(target.0.manifest.logo.as_deref());
            let managed = crate::yorin_server::is_managed_addon(state, &key);
            let timeout = provider_timeout(managed);
            let order = lane_order(l, &pid, (3, i + 1));
            l.ask_within(pid.clone(), name.clone(), icon.clone(), order, timeout, async {
                let mut result = retry_while_starting(
                    || managed && crate::yorin_server::engine_starting(),
                    ENGINE_RETRY,
                    || async {
                        let outcome = state
                            .stremio
                            .streams_for_within(vec![target.clone()], timeout)
                            .await
                            .into_iter()
                            .next()
                            .ok_or("No answer")?;
                        outcome
                            .value
                            .ok_or_else(|| outcome.error_text.unwrap_or_else(|| "No answer".into()))
                    },
                )
                .await?;
                // Nothing for this ref: the next one of the entry that this add-on answers.
                if result.playable.is_empty() && result.torrents.is_empty() {
                    for r in anime_refs.iter().filter(|r| {
                        (r.kind != target.1.kind || r.id != target.1.id)
                            && target.0.manifest.answers("stream", &r.kind, Some(&r.id))
                    }) {
                        let next = state
                            .stremio
                            .streams_for_within(vec![(target.0.clone(), r.clone())], timeout)
                            .await
                            .into_iter()
                            .next()
                            .and_then(|o| o.value);
                        if let Some(found) = next.filter(|f| !f.playable.is_empty() || !f.torrents.is_empty()) {
                            result = found;
                            break;
                        }
                    }
                }
                Ok(addon_part(l, &key, &pid, &name, icon, &result).await)
            })
            .await
        }))
        .await;
    };

    // Nuvio- and SkyStream-format plugins: movies, episodes and anime with a TMDB id (`docs/NUVIO_PLUGINS.md`,
    // `docs/CLOUDSTREAM_SKYSTREAM.md`).
    let plugin_answers = async {
        if !nuvio::any_enabled(state, m.kind) {
            return;
        }
        let foreign = l.stremio_video.as_ref().is_some_and(|(_, id)| is_foreign_id(id));
        let alt = if foreign { alt_video.clone().await } else { None };
        if foreign && alt.is_none() && !l.external.contains_key("tmdb") {
            tracing::info!(title = %m.title, "plugins left out of Where to watch: the title has no IMDb or TMDB id");
            return;
        }
        let mut external = l.external.clone();
        if let Some((_, id)) = &alt {
            external
                .entry("imdb".into())
                .or_insert_with(|| id.split(':').next().unwrap_or(id).to_string());
        }
        let external = &external;
        let request = if l.is_anime {
            nuvio::anime_request(state, m.id, &l.external, anime_ids.clone().await.as_ref(), l.e.number).await
        } else {
            nuvio::request_for(
                state,
                m.id,
                m.kind,
                external,
                alt.as_ref().or(l.stremio_video.as_ref()),
                l.e.season,
                l.e.number,
            )
            .await
        };
        let request = match request {
            Ok(r) => r,
            Err(why) => {
                let _ = l.tx.send(Msg::Answered {
                    key: "plugins".into(),
                    order: (4, 0),
                    part: error_part("plugins", "Plugins", None, None, why, false),
                });
                return;
            }
        };
        let title = nuvio::title_hint(&m.title, m.year, external, &request);
        futures_util::future::join_all(
            nuvio::runs(state, &request, &title)
                .into_iter()
                .enumerate()
                .map(|(i, run)| {
                    let request = &request;
                    async move {
                        let icon = img(run.logo.as_deref());
                        let key = run.key.clone();
                        let name = run.name.clone();
                        l.ask(key.clone(), name.clone(), icon.clone(), (4, i + 1), async {
                            let list = nuvio::run_one(state, &run, request).await?;
                            Ok(plugin_part(l, &key, &name, icon, &list))
                        })
                        .await
                    }
                }),
        )
        .await;
    };

    // Hayase torrent and web-seed sources (docs/sources-everywhere.md, step 2): anime only, asked with the AniList
    // id, the title and the episode; their torrents are listed like an add-on's `infoHash` streams.
    let hayase_answers = async {
        let sources: Vec<_> = state
            .hayase
            .installed()
            .into_iter()
            .filter(|i| i.entry.kind == "torrent" || i.entry.kind == "webseed")
            .collect();
        if !l.is_anime || sources.is_empty() {
            return;
        }
        // The AniList id when the title has one saved; the titles identify it otherwise.
        let anilist = l.external.get("anilist").and_then(|s| s.parse::<i64>().ok());
        let query = yorin_media_src::hayase::HayaseQuery {
            anilist_id: anilist,
            titles: vec![m.title.clone()],
            episode: Some(l.e.number as i64),
            resolution: "1080".into(),
            ..Default::default()
        };
        l.ask("hayase".into(), "Hayase".into(), None, (5, 0), async {
            let (offers, problems) = state.hayase.offers(&query, &["single"]).await;
            if offers.torrents.is_empty() && offers.direct.is_empty() {
                return Err(problems
                    .into_iter()
                    .next()
                    .unwrap_or_else(|| "No Hayase source had a result for this episode".into()));
            }
            Ok(addon_part(l, "hayase", "hayase", "Hayase", None, &hayase_result(&offers)).await)
        })
        .await
    };

    futures_util::future::join(
        futures_util::future::join5(
            server_answer,
            matched_answers,
            source_answer,
            addon_answers,
            plugin_answers,
        ),
        hayase_answers,
    )
    .await;
}

/// Hayase offers as an add-on's answer: torrents with their hash and trackers, HTTP-only offers as web streams.
fn hayase_result(offers: &yorin_media_src::hayase::HayaseOffers) -> yorin_stremio::streams::StreamResult {
    use yorin_stremio::streams::TorrentRef;
    let text = |v: &Value, k: &str| v[k].as_str().map(str::to_string);
    let playable = |v: &Value, url: String, torrent: Option<TorrentRef>| {
        let mut stream = yorin_media_core::MediaStream::new(url);
        stream.quality = text(v, "quality");
        stream.label = text(v, "sourceName");
        stream.size_bytes = v["size"].as_i64();
        Playable {
            stream,
            binge_group: None,
            filename: text(v, "title"),
            video_size: v["size"].as_i64(),
            video_hash: None,
            detail: text(v, "title"),
            detail_line: text(v, "title"),
            raw: None,
            torrent,
        }
    };
    let mut result = yorin_stremio::streams::StreamResult::default();
    for t in &offers.torrents {
        let hash = t["infoHash"].as_str().unwrap_or_default().to_string();
        let torrent = TorrentRef {
            info_hash: hash.clone(),
            file_idx: t["fileIdx"].as_i64(),
            sources: t["sources"]
                .as_array()
                .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
                .unwrap_or_default(),
            seeders: t["seeders"].as_u64().and_then(|n| u32::try_from(n).ok()),
        };
        result
            .torrents
            .push(playable(t, format!("magnet:?xt=urn:btih:{hash}"), Some(torrent)));
    }
    result.hidden_torrents = result.torrents.len();
    for d in &offers.direct {
        if let Some(url) = d["url"].as_str() {
            result.playable.push(playable(d, url.to_string(), None));
        }
    }
    result
}

/// An add-on's answer: its web streams (and P2P torrents when torrent streaming is on) in one row, the torrents
/// TorBox has cached in a TorBox row. Anime streams get Sub/Dub from their text.
async fn addon_part(
    l: &Lookup<'_>,
    key: &str,
    pid: &str,
    name: &str,
    icon: Option<String>,
    result: &yorin_stremio::streams::StreamResult,
) -> Part {
    let state = l.state;
    let mut part = Part {
        partial: result.partial,
        ..Part::default()
    };
    if result.hidden_torrents > 0 {
        let _ = db::set_flag(&state.conn(), &torrents_flag(key));
    }
    // TorBox: which of the torrents it has cached (playback lists only, with a key).
    let on_torbox: BTreeSet<String> = if l.playback {
        let hashes: Vec<String> = result
            .torrents
            .iter()
            .filter_map(|p| p.torrent.as_ref().map(|t| t.info_hash.clone()))
            .collect();
        torbox::cached(state, &hashes).await
    } else {
        BTreeSet::new()
    };
    let cached_on_torbox = |p: &&Playable| {
        p.torrent
            .as_ref()
            .and_then(|t| yorin_torbox::api::normalize_hash(&t.info_hash))
            .is_some_and(|h| on_torbox.contains(&h))
    };
    let (debrid, p2p_torrents): (Vec<&Playable>, Vec<&Playable>) = result.torrents.iter().partition(cached_on_torbox);
    let shown = if l.torrents_on { p2p_torrents.len() } else { 0 };
    part.hidden = result.hidden_torrents.saturating_sub(debrid.len() + shown);
    for link in result.trailers.iter().chain(&result.external_links) {
        part.links.push(Link {
            label: format!("{} · {}", link.title, link.addon_name),
            url: link.url.clone(),
        });
    }
    let asked = l
        .category
        .as_deref()
        .map(|c| StreamKind::parse(Some(c)))
        .filter(|k| matches!(k, StreamKind::Sub | StreamKind::Dub));
    let found = |p: &Playable, offer: Option<Offer>| -> Found {
        let mut stream = p.stream.clone();
        let hints = p.file_hints();
        if l.is_anime {
            let text = [p.raw.as_deref(), hints.as_ref().and_then(|h| h.filename.as_deref())]
                .into_iter()
                .flatten()
                .collect::<Vec<_>>()
                .join("\n");
            stream.kind = release::anime_audio(&text, Some(&l.m.title)).kind(asked);
        }
        (stream, p.binge_group.clone(), hints, p.raw.clone(), offer)
    };
    if !debrid.is_empty() {
        let tpid = format!("{}{key}", torbox::PROVIDER_PREFIX);
        let tname = torbox::label(name);
        let list: Vec<Found> = debrid
            .iter()
            .map(|p| {
                let mut f = found(p, p.torrent.clone().map(Offer::TorBox));
                f.0.label = Some(tname.clone());
                f
            })
            .collect();
        l.push_found(&mut part, &tpid, &tname, icon.clone(), None, list);
    }
    let list: Vec<Found> = result
        .playable
        .iter()
        .map(|p| found(p, None))
        .chain(
            p2p_torrents
                .iter()
                .take(shown)
                .map(|p| found(p, p.torrent.clone().map(Offer::Torrent))),
        )
        .collect();
    // An add-on that answered nothing playable still gets its row ("No streams"), unless TorBox took them all.
    if !list.is_empty() || debrid.is_empty() {
        l.push_found(&mut part, pid, name, icon, None, list);
    }
    part
}

/// A plugin's answer, grouped under the provider like an add-on's, its torrents gated the same way.
fn plugin_part(
    l: &Lookup<'_>,
    key: &str,
    name: &str,
    icon: Option<String>,
    list: &[yorin_nuvio::PluginStream],
) -> Part {
    let streams: Vec<_> = list.iter().map(nuvio::to_stremio).collect();
    let result = yorin_stremio::streams::map(&streams, name);
    let shown = if l.torrents_on { result.torrents.len() } else { 0 };
    let found: Vec<Found> = result
        .playable
        .iter()
        .chain(result.torrents.iter().take(shown))
        .map(|p| {
            (
                p.stream.clone(),
                p.binge_group.clone(),
                p.file_hints(),
                p.raw.clone(),
                p.torrent.clone().map(Offer::Torrent),
            )
        })
        .collect();
    let mut part = l.found_part(key, name, icon, None, found);
    part.hidden = result.hidden_torrents.saturating_sub(shown);
    part
}

/// A provider's stream: the stream, its binge group, the file hints for subtitle add-ons, the provider's own text,
/// and the torrent offer when it is one (P2P or TorBox).
type Found = (
    MediaStream,
    Option<String>,
    Option<yorin_stremio::routes::FileHints>,
    Option<String>,
    Option<Offer>,
);

/// An anime entry's ids (`docs/stremio-anime.md`): AniList/MAL → Kitsu and IMDb, with ani.zip's numbering and TMDB
/// id. When ani.zip knows no IMDb id but a TMDB one, TMDB's external ids give it (with the user's TMDB key), so
/// add-ons that take only IMDb ids answer new shows too.
///
/// A title with no AniList, MAL or Kitsu id (one opened from a source's search) is identified by AniList from its
/// title first, and the ids found are saved on it so later episodes don't search again. AniList unavailable or unsure:
/// `None`, nothing is asked. When AniList knows it but neither Kitsu nor ani.zip map it, Cinemeta's search gives the
/// IMDb id (exact title and year only).
async fn lookup_anime_ids(
    state: &MediaState,
    external: &HashMap<String, String>,
    m: &db::MediaRow,
) -> Option<anime::AnimeIds> {
    let mut identified = None;
    let known = match known_anime_ids(external, None) {
        Some(known) => known,
        None => {
            // No DB lock is held across the AniList request. An AniList title's url holds its id.
            let own = anilist::id_of(&m.url).filter(|_| m.source_id == anilist::SOURCE_ID);
            let anilist::Identity::Known(identity) = anilist::identify(state, own, &m.title, m.year).await else {
                return None;
            };
            save_anime_ids(state, m.id, &[("anilist", identity.anilist_id.to_string())]);
            if let Some(mal) = identity.mal_id {
                save_anime_ids(state, m.id, &[("mal", mal.to_string())]);
            }
            let known = known_anime_ids(external, Some(&identity))?;
            identified = Some(identity);
            known
        }
    };
    let mut ids = state.stremio.anime_ids(&known).await;
    if ids.ids.imdb.is_none() {
        let tmdb = ids.tmdb.clone().or_else(|| external.get("tmdb").cloned());
        if let Some(tmdb) = tmdb {
            ids.ids.imdb = nuvio::imdb_from_tmdb(state, &tmdb, ids.movie).await;
        }
    }
    if let Some(identity) = identified.filter(|_| ids.ids.kitsu.is_none() && ids.ids.imdb.is_none()) {
        if let Some(imdb) = cinemeta_imdb(state, &identity, ids.movie).await {
            save_anime_ids(state, m.id, &[("imdb", imdb.clone())]);
            ids.ids.imdb = Some(imdb);
        }
    }
    Some(ids)
}

/// The stored AniList, MAL and Kitsu ids, else the ones AniList identified; `None` without any.
fn known_anime_ids(
    external: &HashMap<String, String>,
    identity: Option<&yorin_media_core::anime_match::AnimeIdentity>,
) -> Option<anime::Known> {
    let id = |k: &str| external.get(k).and_then(|v| v.trim().parse::<i64>().ok());
    let known = anime::Known {
        anilist: id("anilist").or(identity.map(|i| i.anilist_id).filter(|id| *id > 0)),
        mal: id("mal").or(identity.and_then(|i| i.mal_id)),
        kitsu: id("kitsu"),
        movie: false,
    };
    (known.anilist.is_some() || known.mal.is_some() || known.kitsu.is_some()).then_some(known)
}

fn save_anime_ids(state: &MediaState, media_id: i64, ids: &[(&str, String)]) {
    let conn = state.conn();
    for (provider, value) in ids {
        let _ = db::set_external_id(&conn, media_id, provider, value);
    }
}

/// Cinemeta's IMDb id for an anime AniList knows, searched by its English then romaji title.
async fn cinemeta_imdb(
    state: &MediaState,
    identity: &yorin_media_core::anime_match::AnimeIdentity,
    movie: bool,
) -> Option<String> {
    let year = identity.year?;
    let titles: Vec<String> = [&identity.english, &identity.romaji]
        .into_iter()
        .flatten()
        .filter(|t| !t.trim().is_empty())
        .cloned()
        .collect();
    let kind = if movie { "movie" } else { "series" };
    for title in &titles {
        let mut request = yorin_net::Request::get(format!(
            "https://v3-cinemeta.strem.io/catalog/{kind}/top/search={}.json",
            url::form_urlencoded::byte_serialize(title.as_bytes())
                .collect::<String>()
                .replace('+', "%20")
        ));
        request.timeout = Some(Duration::from_secs(8));
        let Ok(response) = state.net.send(request).await else {
            continue;
        };
        if response.status != 200 {
            continue;
        }
        let Ok(body) = serde_json::from_slice::<Value>(&response.body) else {
            continue;
        };
        if let Some(imdb) = cinemeta_search_imdb(&body, &titles, year) {
            return Some(imdb);
        }
    }
    None
}

/// An id other add-ons and plugins don't know: not an IMDb or Kitsu one (a CloudStream engine's `cs3:…`).
fn is_foreign_id(id: &str) -> bool {
    !id.starts_with("kitsu:") && !yorin_stremio::models::is_imdb_id(id.split(':').next().unwrap_or(id))
}

/// The video other providers are asked with for a title whose own id they can't use: `series/tt…:S:E` or
/// `movie/tt…`, from the IMDb id the engine's meta gave (`imdb_id`, stored with the title), else a Cinemeta search
/// by name and year that accepts only a close match. `None` (logged) when there is no usable id.
async fn alt_video_for(l: &Lookup<'_>) -> Option<(String, String)> {
    let (kind, id) = l.stremio_video.as_ref()?;
    if !is_foreign_id(id) {
        return None;
    }
    let mut imdb = l
        .external
        .get("imdb")
        .filter(|i| yorin_stremio::models::is_imdb_id(i))
        .cloned();
    if imdb.is_none() {
        imdb = cinemeta_close_imdb(l.state, kind, &l.m.title, l.m.year).await;
        match &imdb {
            Some(found) => {
                let _ = db::set_external_id(&l.state.conn(), l.m.id, "imdb", found);
            }
            None => tracing::info!(title = %l.m.title, "no IMDb id for an engine title: other providers are left out"),
        }
    }
    let season = (l.e.season > 0.0).then_some(l.e.season as i64);
    slib::imdb_ref(kind, id, imdb.as_deref(), season, l.e.number).map(|r| (r.kind, r.id))
}

/// Cinemeta's IMDb id for a title by name and year (`kind` is the Stremio type), only for a close match.
async fn cinemeta_close_imdb(state: &MediaState, kind: &str, title: &str, year: Option<i64>) -> Option<String> {
    let year = year.filter(|y| *y > 0)?;
    if title.trim().is_empty() {
        return None;
    }
    let mut request = yorin_net::Request::get(format!(
        "https://v3-cinemeta.strem.io/catalog/{kind}/top/search={}.json",
        url::form_urlencoded::byte_serialize(title.as_bytes())
            .collect::<String>()
            .replace('+', "%20")
    ));
    request.timeout = Some(Duration::from_secs(8));
    let response = state.net.send(request).await.ok().filter(|r| r.status == 200)?;
    let body = serde_json::from_slice::<Value>(&response.body).ok()?;
    cinemeta_close_match(&body, title, year)
}

/// The first search result whose normalized name equals `title`'s and whose year is within one of `year`.
fn cinemeta_close_match(body: &Value, title: &str, year: i64) -> Option<String> {
    let norm = |t: &str| {
        t.chars()
            .filter(|c| c.is_alphanumeric())
            .flat_map(char::to_lowercase)
            .collect::<String>()
    };
    let wanted = norm(title);
    if wanted.is_empty() {
        return None;
    }
    body["metas"].as_array()?.iter().find_map(|meta| {
        let released = meta["releaseInfo"]
            .as_str()
            .or(meta["year"].as_str())
            .and_then(|r| r.get(..4))
            .and_then(|y| y.parse::<i64>().ok())
            .or_else(|| meta["year"].as_i64())?;
        let id = meta["imdb_id"].as_str().or(meta["id"].as_str())?;
        (norm(meta["name"].as_str()?) == wanted
            && (released - year).abs() <= 1
            && yorin_stremio::models::is_imdb_id(id))
        .then(|| id.to_string())
    })
}

/// The first Cinemeta search result named exactly one of `titles` (ignoring case) whose year is `year`.
fn cinemeta_search_imdb(body: &Value, titles: &[String], year: i64) -> Option<String> {
    let wanted: Vec<String> = titles.iter().map(|t| t.trim().to_lowercase()).collect();
    body["metas"].as_array()?.iter().find_map(|meta| {
        let name = meta["name"].as_str()?.trim().to_lowercase();
        let released = meta["releaseInfo"].as_str().or(meta["year"].as_str()).unwrap_or("");
        let id = meta["imdb_id"].as_str().or(meta["id"].as_str())?;
        (wanted.contains(&name) && released.get(..4) == Some(year.to_string().as_str()) && id.starts_with("tt"))
            .then(|| id.to_string())
    })
}

/// The add-ons to ask for an anime episode and the id each takes: every usable add-on that answers one of the
/// entry's refs (`docs/stremio-anime.md`).
fn anime_refs_for(ids: &anime::AnimeIds, number: f64) -> Vec<Ref> {
    // Sources that number episodes absolutely get the entry's own number from ani.zip.
    let n = number.max(1.0) as i64;
    let entry = ids
        .mapper
        .as_ref()
        .and_then(|m| m.resolve_source_number(n))
        .unwrap_or(n);
    ids.refs(entry)
}

fn anime_targets(addons_: &[AddonRef], ids: &anime::AnimeIds, number: f64) -> Vec<(AddonRef, Ref)> {
    let refs = anime_refs_for(ids, number);
    anime::requests(addons_, &refs, |a| anime::support(&a.manifest) != anime::Support::None)
        .into_iter()
        .map(|(a, r)| (a.clone(), r.clone()))
        .collect()
}

fn addon_key(manifest_url: &str) -> String {
    if addons::is_secret(manifest_url, false) {
        addons::placeholder_key(manifest_url)
    } else {
        manifest_url.to_string()
    }
}

fn qualities<'a>(streams: impl Iterator<Item = &'a MediaStream>) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for s in streams {
        let q = s.quality.clone().unwrap_or_else(|| "auto".into());
        if !out.contains(&q) {
            out.push(q);
        }
    }
    out.sort_by_key(|q| std::cmp::Reverse(ranker::quality_height(Some(q)).unwrap_or(0)));
    out
}

#[tauri::command]
#[specta::specta]
pub async fn media_streams(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    episode_id: u32,
    category: Option<String>,
    audio: Option<AudioPreference>,
) -> Result<StreamList, AppError> {
    let (_, list, _) = collect_streams(&state, episode_id as i64, category, audio, Some(&torrents)).await?;
    Ok(list)
}

/// "Where to watch" as providers answer: `on_list` gets the list at once (every provider asked shows as pending),
/// then again after each answer, and a last time with `complete` set. A provider that takes longer than
/// [`PROVIDER_TIMEOUT`] answers "Timed out"; asking again (Retry) reuses every other provider's answer.
#[tauri::command]
#[specta::specta]
pub async fn media_streams_live(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    episode_id: u32,
    category: Option<String>,
    audio: Option<AudioPreference>,
    on_list: Channel<StreamList>,
) -> Result<(), AppError> {
    let (_, list, _) = lookup_streams(&state, episode_id as i64, category, audio, Some(&torrents), |list| {
        let _ = on_list.send(list.clone());
        Next::Continue
    })
    .await?;
    let _ = on_list.send(list);
    Ok(())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct MpvTarget {
    pub url: String,
    pub headers: HashMap<String, String>,
    pub user_agent: Option<String>,
    pub referrer: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SkipSegmentOut {
    pub kind: String,
    pub start_ms: f64,
    pub end_ms: f64,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SubtitleOption {
    pub id: String,
    pub label: String,
    pub lang: Option<String>,
    pub url: String,
    pub format: String,
    pub is_default: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NextEpisode {
    pub episode_id: u32,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackSession {
    pub session_id: String,
    pub media_id: u32,
    pub episode_id: u32,
    pub kind: MediaKind,
    pub title: String,
    pub episode_label: Option<String>,
    pub stream: StreamOption,
    pub mpv: MpvTarget,
    pub proxy_url: String,
    pub subtitles: Vec<SubtitleOption>,
    pub skips: Vec<SkipSegmentOut>,
    pub resume_ms: Option<f64>,
    pub next: Option<NextEpisode>,
    pub alternatives: Vec<StreamOption>,
    pub thumbnail_url: Option<String>,
    /// Playing the downloaded copy: if it fails, the player asks again with `online` (iOS: the source once).
    pub offline: bool,
    /// "Playing in Spanish — no English stream found": Play had to pick another language.
    pub language_notice: Option<String>,
}

fn header_value(headers: &std::collections::BTreeMap<String, String>, name: &str) -> Option<String> {
    headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case(name))
        .map(|(_, v)| v.clone())
}

fn subtitle_options(
    proxy: &yorin_net::proxy::Proxy,
    token: &str,
    refs: &[yorin_media_core::SubtitleRef],
    prefix: &str,
) -> Vec<SubtitleOption> {
    refs.iter()
        .enumerate()
        .map(|(i, s)| SubtitleOption {
            id: format!("{prefix}{i}"),
            label: s.label.clone(),
            lang: s.lang.clone(),
            url: proxy.url_for(token, &s.url, Some("vtt")),
            format: "vtt".into(),
            is_default: s.is_default.unwrap_or(false),
        })
        .collect()
}

async fn aniskip(state: &MediaState, mal: &str, episode: f64) -> Vec<yorin_media_core::SkipSegment> {
    let Ok(mal) = mal.parse::<i64>() else { return vec![] };
    let url = yorin_media_core::aniskip::url(mal, episode.max(1.0) as i64, 0);
    let mut request = yorin_net::Request::get(url);
    request.timeout = Some(std::time::Duration::from_secs(8));
    match state.net.send(request).await {
        Ok(r) if yorin_media_core::aniskip::is_answer(r.status) => yorin_media_core::aniskip::parse(&r.body, 0),
        _ => vec![],
    }
}

/// What the player shows while it finds and opens a stream: the title's logo over its backdrop, as Stremio does.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct PlayIntro {
    pub title: String,
    /// The title's logo art: the meta add-on's (Cinemeta), else metahub's for its IMDb id, through `yorin://img`. It
    /// may still not exist (404), so the page falls back to the title.
    pub logo_url: Option<String>,
    pub backdrop_url: Option<String>,
}

/// The logo screen for an episode, asked for alongside `media_play` so it never holds playback up. The meta comes
/// from the add-ons' cache when the title page was opened before.
#[tauri::command]
#[specta::specta]
pub async fn media_play_intro(state: St<'_>, episode_id: u32) -> Result<PlayIntro, AppError> {
    let (m, imdb) = {
        let conn = state.conn();
        let e = db::episode(&conn, episode_id as i64)?
            .ok_or_else(|| AppError::NotFound(format!("episode {episode_id}")))?;
        let m =
            db::media(&conn, e.media_id as i64)?.ok_or_else(|| AppError::NotFound(format!("media {}", e.media_id)))?;
        let imdb = db::external_ids(&conn, m.id)?
            .into_iter()
            .find(|(k, v)| k == "imdb" && v.starts_with("tt"))
            .map(|(_, v)| v);
        (m, imdb)
    };
    let mut logo = None;
    if let Some(reference) = (m.source_id == slib::SOURCE_ID).then(|| Ref::parse(&m.url)).flatten() {
        let addons = state.addons();
        let origin = origin_addon(&state.conn(), m.id);
        let targets = addons::meta_targets(
            &addons,
            origin.as_deref().and_then(|k| addon_by_key(&addons, k)),
            &reference.kind,
            &reference.id,
        );
        for addon in targets {
            if let Ok(Some(meta)) = state
                .stremio
                .meta(&addon.manifest_url, &reference.kind, &reference.id)
                .await
            {
                logo = meta.logo.filter(|l| !l.is_empty());
                break;
            }
        }
    }
    let logo = logo.or_else(|| imdb.map(|id| format!("https://images.metahub.space/logo/medium/{id}/img")));
    Ok(PlayIntro {
        title: m.title,
        logo_url: img(logo.as_deref()),
        backdrop_url: img(m.background_url.as_deref().or(m.thumbnail_url.as_deref())),
    })
}

#[cfg(test)]
mod filename_hint_tests {
    use super::filename_from_url;

    #[test]
    fn a_stream_url_names_its_video_file() {
        assert_eq!(
            filename_from_url("https://cdn.example.org/v/Show%20S01E02.1080p.mkv?sig=abc").as_deref(),
            Some("Show S01E02.1080p.mkv")
        );
        assert_eq!(filename_from_url("https://cdn.example.org/v/master.m3u8"), None);
        assert_eq!(filename_from_url("https://cdn.example.org/stream"), None);
    }
}

/// The video file name a stream URL ends in (`…/Show.S01E02.1080p.mkv?sig=…`), when it has a video extension.
fn filename_from_url(url: &str) -> Option<String> {
    let parsed = url::Url::parse(url).ok()?;
    let name = parsed.path_segments()?.next_back()?;
    // `%20` and friends: the form decoder also reads `+`, which a path never means as a space.
    let name = url::form_urlencoded::parse(name.replace('+', "%2B").as_bytes())
        .next()
        .map(|(k, _)| k.into_owned())?;
    yorin_torrent::select::is_video(&name).then_some(name)
}

/// "Refresh the link": asks the add-on that served `stream_id` again, with its remembered answer dropped, and returns
/// the id of the same stream in the fresh answer (same torrent file, else same label and quality). `None` when the
/// add-on no longer has it. A signed link that expired (403/410) plays again from the new id.
#[tauri::command]
#[specta::specta]
pub async fn media_refresh_stream(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    episode_id: u32,
    stream_id: String,
    category: Option<String>,
    audio: Option<AudioPreference>,
) -> Result<Option<String>, AppError> {
    let episode_id = episode_id as i64;
    let old = state
        .resolved
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&stream_id)
        .cloned();
    let Some(old) = old else { return Ok(None) };
    // A TorBox link in the 15-minute cache is the one that failed.
    if let Some(client) = state.torbox() {
        client.forget_links();
    }
    let suffix = format!("|{}", old.provider_id);
    let prefix = format!("{episode_id}|");
    answers()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .retain(|k, _| !(k.starts_with(&prefix) && k.ends_with(&suffix)));
    let provider = old.provider_id.clone();
    let (resolved, _, _) = lookup_streams(&state, episode_id, category, audio, Some(&torrents), |list| {
        // Enough once that provider has answered (the others' answers are remembered, they need no wait).
        if list.providers.iter().any(|p| p.id == provider) && list.pending.iter().all(|p| p.id != provider) {
            Next::StopBy(Instant::now())
        } else {
            Next::Continue
        }
    })
    .await?;
    Ok(same_stream(&old, &resolved))
}

/// The stream in `fresh` that is `old` again: its torrent file, else its label and quality (same provider).
fn same_stream(old: &Resolved, fresh: &[(String, Resolved)]) -> Option<String> {
    let of_provider = || fresh.iter().filter(|(_, r)| r.provider_id == old.provider_id);
    if let Some(t) = old.torrent() {
        let hit = of_provider().find(|(_, r)| {
            r.torrent()
                .is_some_and(|n| n.info_hash.eq_ignore_ascii_case(&t.info_hash) && n.file_idx == t.file_idx)
        });
        if let Some((id, _)) = hit {
            return Some(id.clone());
        }
    }
    of_provider()
        .find(|(_, r)| r.stream.label == old.stream.label && r.stream.quality == old.stream.quality)
        .map(|(id, _)| id.clone())
}

#[tauri::command]
#[specta::specta]
pub async fn media_play(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    episode_id: u32,
    stream_id: Option<String>,
    category: Option<String>,
    online: Option<bool>,
    audio: Option<AudioPreference>,
) -> Result<PlaybackSession, AppError> {
    let episode_id = episode_id as i64;
    let mut prefs: Option<AudioPrefs> = None;
    // Offline first: a downloaded copy plays without asking the source (iOS batch 5).
    let local = if online.unwrap_or(false) || stream_id.is_some() {
        None
    } else {
        crate::downloads::shared().and_then(|d| d.local_episode(episode_id))
    };
    let mut known: Vec<(String, Resolved)> = state
        .resolved
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .iter()
        .filter(|(_, r)| r.episode_id == episode_id)
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    if let Some((_, side)) = &local {
        let mut stream = MediaStream::new(side.entry.clone());
        stream.container = if side.entry.ends_with(".m3u8") {
            StreamContainer::Hls
        } else if side.entry.ends_with(".mkv") {
            StreamContainer::Mkv
        } else {
            StreamContainer::Mp4
        };
        stream.quality = side.height.map(|h| format!("{h}p"));
        stream.label = Some("Downloaded".into());
        let info = ReleaseInfo {
            resolution: stream.quality.clone(),
            ..Default::default()
        };
        known = vec![(
            "downloaded".into(),
            Resolved {
                episode_id,
                provider_id: "downloaded".into(),
                provider_name: "Downloaded".into(),
                stream,
                binge_group: None,
                hints: None,
                raw: None,
                info,
                offer: None,
            },
        )];
    } else if known.is_empty() || stream_id.is_none() {
        // Play starts with the best stream so far: once one could play (web or debrid, or a torrent that can start),
        // the others get `PLAY_GRACE` more to beat it; the rest are left out (the player's Sources asks again).
        let can_start = if torrents.prefs().enabled {
            torrents.blocked().is_none()
        } else {
            false
        };
        let (resolved, _, p) = lookup_streams(
            &state,
            episode_id,
            category.clone(),
            audio.clone(),
            Some(&torrents),
            |list| {
                if stream_id.is_none() && list.streams.iter().any(|s| !s.uncached_debrid && (!s.p2p || can_start)) {
                    Next::StopBy(Instant::now() + PLAY_GRACE)
                } else {
                    Next::Continue
                }
            },
        )
        .await?;
        prefs = Some(p);
        known = resolved;
    }
    let (m, e, episodes, external, pref) = {
        let conn = state.conn();
        let e = db::episode(&conn, episode_id)?.ok_or_else(|| AppError::NotFound("episode".into()))?;
        let m = db::media(&conn, e.media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
        let episodes = db::episodes(&conn, m.id)?;
        let external: HashMap<String, String> = db::external_ids(&conn, m.id)?.into_iter().collect();
        let pref = db::stream_pref(&conn, m.id)?;
        (m, e, episodes, external, pref)
    };
    let prefs = prefs.unwrap_or_else(|| audio_prefs(&state, m.kind, audio));
    // Torrents only with torrent streaming on (and a VPN when required); Play skips the ones that can't start.
    let blocked = if torrents.prefs().enabled {
        torrents.blocked()
    } else {
        Some(crate::torrent::TURNED_OFF)
    };
    let quality = pref.quality.as_deref().and_then(|q| ranker::quality_height(Some(q)));
    let q = *state.quality.lock().unwrap_or_else(|e| e.into_inner());
    let ordered = play_order(known.clone(), &pref, category.as_deref(), quality, &prefs, &q);
    let chosen = match &stream_id {
        Some(id) => ordered.iter().find(|(k, _)| k == id).cloned(),
        // Uncached debrid is listed, never autoplayed (`docs/streaming-reliability.md`, "Ranking").
        None => ordered
            .iter()
            .find(|(_, r)| !r.is_uncached_debrid() && (!r.is_p2p() || blocked.is_none()))
            .cloned(),
    }
    .ok_or_else(|| match blocked {
        Some(why) if known.iter().any(|(_, r)| r.is_p2p()) => {
            AppError::Source(format!("{why}: only torrent streams were found for this episode"))
        }
        _ => AppError::NotFound("No playable stream was found for this episode".into()),
    })?;
    let (chosen_id, r) = chosen;
    if r.is_p2p() {
        if let Some(why) = blocked {
            return Err(AppError::Source(match why {
                crate::torrent::NEEDS_VPN => {
                    "Needs a VPN: connect your VPN, or allow torrents without one in Settings › Anime, Movies & TV"
                        .to_string()
                }
                other => other.to_string(),
            }));
        }
    }
    let language_notice = audio::language_notice(
        &r.info,
        stream_id.is_some(),
        &ordered
            .iter()
            .filter(|(k, _)| *k != chosen_id)
            .map(|(_, x)| audio::audio_match(&x.info, &prefs))
            .collect::<Vec<_>>(),
        &prefs,
    );

    let proxy = state.proxy().await?;
    let mut torrent_id = None;
    // The episode in a season pack (torrents and TorBox pick the file by it).
    let episode = (m.kind != MediaKind::Movie && e.season >= 0.0 && e.number >= 0.0)
        .then_some((e.season.max(1.0) as u32, e.number as u32));
    let (token, proxy_url, mut subtitles, mpv_url) = match &local {
        Some((dir, side)) => {
            let token = proxy.register_dir(dir.clone());
            let subs = side
                .subtitles
                .iter()
                .enumerate()
                .map(|(i, s)| SubtitleOption {
                    id: format!("d{i}"),
                    label: s.label.clone(),
                    lang: s.lang.clone(),
                    url: proxy.file_url(&token, &s.file, Some("vtt")),
                    format: "vtt".into(),
                    is_default: s.is_default,
                })
                .collect();
            let url = proxy.file_url(&token, &side.entry, None);
            (token, url, subs, dir.join(&side.entry).display().to_string())
        }
        // A TorBox stream: its HTTPS link is fetched now, then it plays like any web stream.
        None if matches!(r.offer, Some(Offer::TorBox(_))) => {
            let t = r.torrent().expect("checked");
            let url = torbox::link(
                &state,
                &t.info_hash,
                t.file_idx,
                r.hints.as_ref().and_then(|h| h.filename.as_deref()),
                episode,
            )
            .await?;
            let token = proxy.register(vec![]);
            let proxied = proxy.url_for(&token, &url, None);
            let subs = subtitle_options(proxy, &token, &r.stream.subtitles, "s");
            (token, proxied, subs, url)
        }
        None if r.is_p2p() => {
            let t = r.torrent().expect("checked");
            let mut spec = yorin_torrent::TorrentSpec::new(&t.info_hash, t.file_idx, &t.sources)
                .ok_or_else(|| AppError::Source("This torrent stream has no valid info hash".into()))?;
            spec.filename = r.hints.as_ref().and_then(|h| h.filename.clone());
            spec.episode = episode;
            spec.name = Some(m.title.clone());
            let stream = torrents.open(spec).await?;
            torrent_id = Some(stream.id);
            let token = proxy.register_source(Arc::new(TorrentSource(stream)));
            let name = r
                .hints
                .as_ref()
                .and_then(|h| h.filename.clone())
                .unwrap_or_else(|| "video.mkv".into());
            let url = proxy.source_url(&token, &name);
            let subs = subtitle_options(proxy, &token, &r.stream.subtitles, "s");
            (token, url.clone(), subs, url)
        }
        None => {
            let headers: Vec<(String, String)> = r.stream.headers.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
            // The user's own server may be on the home network: its token reaches that origin only.
            let token = match jellyfin::origin_of_source(&state, m.source_id)
                .or_else(|| shares::origin_of_source(&state, m.source_id))
            {
                Some(origin) => proxy.register_trusted(headers, &origin),
                None => proxy.register_with_response(
                    headers,
                    r.stream
                        .response_headers
                        .iter()
                        .map(|(k, v)| (k.clone(), v.clone()))
                        .collect(),
                ),
            };
            let url = proxy.url_for(&token, &r.stream.url, None);
            let subs = subtitle_options(proxy, &token, &r.stream.subtitles, "s");
            (token, url, subs, r.stream.url.clone())
        }
    };
    let mut skips = r.stream.skips.clone();
    if m.kind == MediaKind::Anime && skips.is_empty() {
        if let Some(mal) = external.get("mal") {
            skips = aniskip(&state, mal, e.number).await;
        }
    }
    let ending_start = skips
        .iter()
        .filter(|s| yorin_media_core::skip::is_ending(s.kind))
        .map(|s| s.start_ms)
        .min();
    let video = yorin_stremio::models::Ref::parse(&e.url).map(|x| (x.kind, x.id));
    // Stremio titles: subtitle add-ons are asked up front (OpenSubtitles v3 by default).
    if m.source_id == slib::SOURCE_ID && local.is_none() {
        if let Some((kind, id)) = &video {
            // The add-on gave no file name: the stream URL's last segment names it for the subtitle add-ons.
            let mut hints = r.hints.clone().unwrap_or_default();
            if hints.filename.is_none() {
                hints.filename = filename_from_url(&r.stream.url);
            }
            let hints = (!hints.is_empty()).then_some(hints);
            let (refs, _) = state
                .stremio
                .subtitles_from(&state.addons(), kind, id, hints.as_ref())
                .await;
            subtitles.extend(subtitle_options(proxy, &token, &refs, "o"));
        }
    }
    let resume = progress::resume_position(
        e.position_ms as i64,
        e.duration_ms as i64,
        ending_start,
        progress::DEFAULT_WATCHED_THRESHOLD,
    );
    let next = if m.kind == MediaKind::Movie {
        None
    } else {
        let candidates: Vec<progress::EpisodeCandidate> = episodes
            .iter()
            .map(|x| progress::EpisodeCandidate {
                id: x.id.to_string(),
                number: x.season.max(0.0) * 10_000.0 + x.number,
                playable: true,
                filler: x.filler,
            })
            .collect();
        progress::next_episode(&e.id.to_string(), &candidates, false).and_then(|c| {
            let x = episodes.iter().find(|x| x.id.to_string() == c.id)?;
            Some(NextEpisode {
                episode_id: x.id,
                label: db::episode_label(x.season, x.number, &x.name),
            })
        })
    };
    let session_id = format!("{token}-{episode_id}");
    state.sessions.lock().unwrap_or_else(|e| e.into_inner()).insert(
        session_id.clone(),
        Session {
            media_id: m.id,
            episode_id,
            token: token.clone(),
            ending_start_ms: ending_start,
            video,
            hints: r.hints.clone(),
            last_written_ms: e.position_ms as i64,
            seen: e.seen,
            torrent: torrent_id,
            jellyfin: local
                .is_none()
                .then(|| jellyfin::play_of(&state, m.source_id, &e.url, &r.stream.url))
                .flatten(),
        },
    );
    // Playing a downloaded copy never overwrites the title's remembered stream.
    if local.is_none() {
        let conn = state.conn();
        let mut p = db::stream_pref(&conn, m.id)?;
        // Whatever starts the session (Where to watch, Continue with, Play best match, the next episode, the
        // player's Sources, a failover) is the title's last source from now on; the quality stays the picked one.
        p.provider = Some(r.provider_id.clone());
        p.binge_group = r.binge_group.clone();
        p.release = Some(ReleaseKey::of(&r).to_json());
        p.category = category.clone().or(p.category);
        db::set_stream_pref(&conn, m.id, &p)?;
    }
    let rank_of = |id: &str| ordered.iter().position(|(k, _)| k == id).unwrap_or(usize::MAX);
    let alternatives = ordered
        .iter()
        .filter(|(k, _)| *k != chosen_id)
        .map(|(k, x)| option_of(k, x, &prefs, rank_of(k), blocked))
        .collect();
    // A stream that names no User-Agent gets a browser's (some hosts refuse "Yorin"); loopback and files don't care.
    let user_agent = header_value(&r.stream.headers, "user-agent").or_else(|| {
        mpv_url
            .starts_with("http")
            .then(|| yorin_net::default_user_agent().to_string())
    });
    Ok(PlaybackSession {
        session_id,
        media_id: m.id as u32,
        episode_id: episode_id as u32,
        kind: m.kind,
        title: m.title.clone(),
        episode_label: (m.kind != MediaKind::Movie).then(|| db::episode_label(e.season, e.number, &e.name)),
        stream: option_of(&chosen_id, &r, &prefs, rank_of(&chosen_id), None),
        mpv: MpvTarget {
            url: mpv_url,
            user_agent,
            referrer: header_value(&r.stream.headers, "referer"),
            headers: r
                .stream
                .headers
                .iter()
                .filter(|(k, _)| !k.eq_ignore_ascii_case("user-agent") && !k.eq_ignore_ascii_case("referer"))
                .map(|(k, v)| (k.clone(), v.clone()))
                .collect(),
        },
        proxy_url,
        subtitles,
        skips: skips
            .iter()
            .map(|s| SkipSegmentOut {
                kind: s.kind.as_str().into(),
                start_ms: s.start_ms as f64,
                end_ms: s.end_ms as f64,
            })
            .collect(),
        resume_ms: (resume > 0).then_some(resume as f64),
        next,
        alternatives,
        thumbnail_url: img(m.background_url.as_deref().or(m.thumbnail_url.as_deref())),
        offline: local.is_some(),
        language_notice,
    })
}

/// The order Play tries streams in: never a stream clearly in another language while another is left, no plugin
/// stream (Nuvio, SkyStream) unless the title's remembered provider is that plugin, then the release the title played
/// last (quick play: the next episode from the same release, a torrent too), HTTP/debrid
/// before torrents, the binge group of the last stream, the remembered provider, the audio language bucket
/// (preferred, also OK, multi, unknown), cached debrid before uncached, no camera copies, the preferred quality
/// (Settings) and file size, then the ranker's order (category, quality, container).
fn play_order(
    known: Vec<(String, Resolved)>,
    pref: &db::StreamPref,
    category: Option<&str>,
    quality: Option<i32>,
    audio: &AudioPrefs,
    q: &QualityPref,
) -> Vec<(String, Resolved)> {
    let last = ReleaseKey::parse(pref.release.as_deref());
    // The title's own remembered quality (picked from the list) wins over the setting.
    let q = QualityPref {
        height: quality.or(q.height),
        ..*q
    };
    let streams: Vec<MediaStream> = known.iter().map(|(_, r)| r.stream.clone()).collect();
    let prefs = ranker::StreamPreferences {
        kind: category.map(|c| StreamKind::parse(Some(c))),
        quality,
        supports_mkv: true,
        ..Default::default()
    };
    let ranked = ranker::rank(&streams, &prefs);
    let by_rank = |r: &Resolved| ranked.iter().position(|x| x.stream == r.stream).unwrap_or(usize::MAX);
    // Sub/Dub as asked (anime) goes before the quality, as in the ranker: 0 matches, 1 carries both audios, 2 can't
    // tell, 3 is the other kind (Raw wanted: raw streams 0, the rest 3). The last release only counts when it carries
    // the asked kind.
    let kind_rank = |r: &Resolved| match prefs.kind {
        Some(StreamKind::Raw) => {
            if r.stream.kind == StreamKind::Raw {
                0
            } else {
                3
            }
        }
        kind => sub_dub::match_rank(&r.stream, kind),
    };
    let mut sorted = known;
    sorted.sort_by_key(|(_, r)| {
        (
            audio::is_other_language(&r.info, audio),
            r.is_plugin() && pref.provider.as_deref() != Some(r.provider_id.as_str()),
            !(last.as_ref().is_some_and(|k| k.matches(r)) && kind_rank(r) <= 1),
            r.is_p2p(),
            pref.binge_group.is_none() || r.binge_group != pref.binge_group,
            pref.provider.is_some() && pref.provider.as_deref() != Some(r.provider_id.as_str()),
            audio::choice_key(&r.info, audio),
            kind_rank(r),
            q.key(r),
            by_rank(r),
        )
    });
    sorted
}

/// Rows of `desktop_media_setting` under this source id hold per-title app state, not a source's settings.
const TITLE_STATE: i64 = -1;

fn download_source_key(media_id: i64) -> String {
    format!("download-source:{media_id}")
}

/// "Download from…": the source a title downloads from, remembered when the user picked a stream for a download.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct DownloadSource {
    pub provider_id: String,
    pub provider_name: String,
    pub quality: Option<String>,
}

pub fn download_source(conn: &yorin_db::rusqlite::Connection, media_id: i64) -> Option<DownloadSource> {
    db::setting(conn, TITLE_STATE, &download_source_key(media_id))
        .ok()
        .flatten()
        .and_then(|j| serde_json::from_str(&j).ok())
}

/// Streams for a download in the order Play would pick them, with the Download quality (`None`: best available)
/// in place of the remembered quality (iOS `DownloadStreamChoice`). The stream picked in "Download from…" for this
/// episode goes first; otherwise the title's download source (its provider and quality) leads. Torrents are never
/// listed; the second value counts the torrent streams left out, for the "why not" message.
pub async fn download_streams(
    state: &MediaState,
    episode_id: i64,
    quality: Option<i32>,
) -> Result<(Vec<Resolved>, u32), AppError> {
    let (mut pref, source) = {
        let conn = state.conn();
        let e = db::episode(&conn, episode_id)?.ok_or_else(|| AppError::NotFound("episode".into()))?;
        (
            db::stream_pref(&conn, e.media_id as i64)?,
            download_source(&conn, e.media_id as i64),
        )
    };
    let pinned = state
        .download_picks
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&episode_id)
        .cloned();
    // Downloads never use torrents (no automatic downloads via torrents).
    let (known, list, prefs) = collect_streams(state, episode_id, pref.category.clone(), None, None).await?;
    let mut quality = quality.or(Some(4320));
    if let Some(src) = &source {
        pref.provider = Some(src.provider_id.clone());
        pref.binge_group = None;
        pref.release = None;
        quality = src
            .quality
            .as_deref()
            .and_then(|q| ranker::quality_height(Some(q)))
            .or(quality);
    }
    let ordered = play_order(
        known,
        &pref,
        pref.category.as_deref(),
        quality,
        &prefs,
        &QualityPref::default(),
    );
    let mut out: Vec<Resolved> = pinned.into_iter().collect();
    out.extend(ordered.into_iter().map(|(_, r)| r).filter(|r| !r.is_p2p()));
    Ok((out, list.hidden_torrents))
}

/// The URL a download fetches: a TorBox stream's HTTPS link is asked for now; a web stream is its own.
pub async fn download_url(state: &MediaState, episode_id: i64, r: &Resolved) -> Result<Option<String>, AppError> {
    match &r.offer {
        Some(Offer::TorBox(t)) => {
            let episode = {
                let conn = state.conn();
                let e = db::episode(&conn, episode_id)?.ok_or_else(|| AppError::NotFound("episode".into()))?;
                let m = db::media(&conn, e.media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
                (m.kind != MediaKind::Movie && e.season >= 0.0 && e.number >= 0.0)
                    .then_some((e.season.max(1.0) as u32, e.number as u32))
            };
            let url = torbox::link(
                state,
                &t.info_hash,
                t.file_idx,
                r.hints.as_ref().and_then(|h| h.filename.as_deref()),
                episode,
            )
            .await?;
            Ok(Some(url))
        }
        Some(Offer::Torrent(_)) => Ok(None),
        None if r.stream.url.starts_with("http://") || r.stream.url.starts_with("https://") => {
            Ok(Some(r.stream.url.clone()))
        }
        None => Ok(None),
    }
}

/// "Download from…": the stream picked for an episode's download (from the last `media_streams` list). With
/// `remember`, its provider and quality become the title's download source, so later episodes download from it
/// without asking.
#[tauri::command]
#[specta::specta]
pub async fn media_pick_download_stream(
    state: St<'_>,
    episode_id: u32,
    stream_id: String,
    remember: bool,
) -> Result<(), AppError> {
    let r = state
        .resolved
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&stream_id)
        .cloned()
        .ok_or_else(|| AppError::NotFound("That stream is no longer listed. Open the list again.".into()))?;
    if r.is_p2p() {
        return Err(AppError::Source(
            "Torrent streams can't be downloaded. Pick a web or TorBox stream.".into(),
        ));
    }
    if remember {
        let conn = state.conn();
        let e = db::episode(&conn, episode_id as i64)?.ok_or_else(|| AppError::NotFound("episode".into()))?;
        let source = DownloadSource {
            provider_id: r.provider_id.clone(),
            provider_name: r.provider_name.clone(),
            quality: r.stream.quality.clone(),
        };
        let json = serde_json::to_string(&source).map_err(|e| AppError::Settings(e.to_string()))?;
        db::set_setting(&conn, TITLE_STATE, &download_source_key(e.media_id as i64), Some(&json))?;
    }
    state
        .download_picks
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(episode_id as i64, r);
    Ok(())
}

/// The title's download source ("Downloads from Seeder · 1080p"), if one was picked.
#[tauri::command]
#[specta::specta]
pub async fn media_download_source(state: St<'_>, media_id: u32) -> Result<Option<DownloadSource>, AppError> {
    Ok(download_source(&state.conn(), media_id as i64))
}

/// "Change source": forgets the title's download source, so the next download asks again.
#[tauri::command]
#[specta::specta]
pub async fn media_forget_download_source(state: St<'_>, media_id: u32) -> Result<(), AppError> {
    db::set_setting(&state.conn(), TITLE_STATE, &download_source_key(media_id as i64), None)?;
    Ok(())
}

/// Extra subtitles for a downloaded Stremio title (OpenSubtitles v3 and other subtitle add-ons).
pub async fn download_subtitles(
    state: &MediaState,
    episode_id: i64,
    r: &Resolved,
) -> Vec<yorin_media_core::SubtitleRef> {
    let (source_id, url) = {
        let conn = state.conn();
        let Ok(Some(e)) = db::episode(&conn, episode_id) else {
            return vec![];
        };
        let Ok(Some(m)) = db::media(&conn, e.media_id as i64) else {
            return vec![];
        };
        (m.source_id, e.url)
    };
    if source_id != slib::SOURCE_ID {
        return vec![];
    }
    let Some(video) = yorin_stremio::models::Ref::parse(&url) else {
        return vec![];
    };
    state
        .stremio
        .subtitles_from(&state.addons(), &video.kind, &video.id, r.hints.as_ref())
        .await
        .0
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ProgressReport {
    pub session_id: String,
    pub position_ms: f64,
    pub duration_ms: f64,
    pub reason: String,
    /// The player crossed the watched line on a real engine position (iOS `markSeen`). Without it no write marks
    /// the episode seen, whatever position it carries.
    #[serde(default)]
    pub watched: bool,
}

/// A progress write (the player throttles ticks to 10 s): `seen` needs the player's own watched mark and the
/// watched rule with a known runtime (`progress::accept_progress`); a seen episode stays seen (a later rewind
/// doesn't unwatch it).
#[tauri::command]
#[specta::specta]
pub async fn media_report_progress<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    report: ProgressReport,
) -> Result<(), AppError> {
    let session = state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&report.session_id)
        .cloned()
        .ok_or_else(|| AppError::NotFound("This playback session ended".into()))?;
    let Some(accepted) = progress::accept_progress(
        report.position_ms,
        report.duration_ms,
        session.ending_start_ms,
        progress::DEFAULT_WATCHED_THRESHOLD,
        session.seen,
        report.watched,
    ) else {
        return Ok(());
    };
    let (position, duration, watched) = (accepted.position_ms, accepted.duration_ms, accepted.seen);
    db::record_progress(&state.conn(), session.episode_id, position, duration, watched)?;
    if let Some(s) = state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get_mut(&report.session_id)
    {
        s.last_written_ms = position;
        s.seen = watched;
    }
    if let Some(play) = &session.jellyfin {
        let ending = report.reason == "close" || report.reason == "episode";
        let mut reports = vec![jellyfin::Report::Progress {
            paused: report.reason == "pause",
        }];
        if watched && !session.seen {
            reports.push(jellyfin::Report::Played(true));
        }
        if ending {
            reports.push(jellyfin::Report::Stopped);
        }
        jellyfin::send(&state, play, position, reports);
        if let Some(s) = state
            .sessions
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get_mut(&report.session_id)
            .and_then(|s| s.jellyfin.as_mut())
        {
            s.started = true;
            s.stopped |= ending;
        }
    }
    crate::continue_on::media_progress(&app, session.episode_id, position, duration, &report.reason, watched);
    if watched != session.seen || report.reason == "close" || report.reason == "episode" {
        changed(&app);
    }
    if watched && !session.seen {
        // Forward-only tracker updates (and a toast with Undo).
        crate::tracking::episode_watched(&app, session.episode_id);
        crate::account::unit_finished(&app, yorin_account::keys::Owner::Media, session.episode_id);
    }
    if report.reason == "close" || report.reason == "episode" {
        if watched {
            crate::downloads::episode_finished(&app, session.episode_id);
        }
        // Folder sync is nudged when the player closes (iOS).
        crate::sync::nudge(&app);
    }
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn media_more_subtitles(state: St<'_>, session_id: String) -> Result<Vec<SubtitleOption>, AppError> {
    let session = state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&session_id)
        .cloned()
        .ok_or_else(|| AppError::NotFound("This playback session ended".into()))?;
    let (kind, id) = match session.video.clone() {
        Some(v) if yorin_stremio::models::is_imdb_id(v.1.split(':').next().unwrap_or("")) => v,
        _ => {
            let imdb = db::external_ids(&state.conn(), session.media_id)?
                .into_iter()
                .find(|(k, _)| k == "imdb")
                .map(|(_, v)| v);
            match imdb {
                Some(i) => ("movie".to_string(), i),
                None => return Ok(vec![]),
            }
        }
    };
    let (refs, _) = state
        .stremio
        .subtitles_from(&state.addons(), &kind, &id, session.hints.as_ref())
        .await;
    let proxy = state.proxy().await?;
    Ok(subtitle_options(proxy, &session.token, &refs, "o"))
}

#[tauri::command]
#[specta::specta]
pub async fn media_end_session(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    session_id: String,
) -> Result<(), AppError> {
    let session = state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&session_id);
    if let Some(s) = session {
        if let Ok(proxy) = state.proxy().await {
            proxy.revoke(&s.token);
        }
        // A server session that reported progress and wasn't stopped yet ends on the server too.
        if let Some(play) = s.jellyfin.as_ref().filter(|p| p.started && !p.stopped) {
            jellyfin::send(&state, play, s.last_written_ms, vec![jellyfin::Report::Stopped]);
        }
        let _ = std::fs::remove_dir_all(custom_subtitle_dir(&state, &session_id));
        // The player closed: the torrent stops now (removed, or paused with "keep until quit"). Never seeds.
        if let Some(id) = s.torrent {
            torrents.close(id).await;
        }
    }
    Ok(())
}

// MARK: subtitle files and SubtitleCat

/// Stores a subtitle file for the session (cache `custom-subtitles/<session>/`) and returns it as a list entry.
async fn session_subtitle(
    state: &MediaState,
    session_id: &str,
    name: &str,
    bytes: &[u8],
    label: String,
    lang: Option<String>,
) -> Result<SubtitleOption, AppError> {
    if !state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .contains_key(session_id)
    {
        return Err(AppError::NotFound("This playback session ended".into()));
    }
    let prepared = subfiles::prepare(name, bytes).map_err(AppError::Source)?;
    let dir = custom_subtitle_dir(state, session_id);
    tokio::fs::create_dir_all(&dir).await?;
    let n = std::fs::read_dir(&dir).map(|d| d.count()).unwrap_or(0);
    let file = format!("{n}.{}", prepared.ext);
    tokio::fs::write(dir.join(&file), prepared.text.as_bytes()).await?;
    let proxy = state.proxy().await?;
    let token = proxy.register_dir(dir);
    Ok(SubtitleOption {
        id: format!("c{n}"),
        label,
        lang,
        url: proxy.file_url(&token, &file, Some("vtt")),
        format: "vtt".into(),
        is_default: false,
    })
}

/// Writes (or rewrites) a subtitle file `<stem>.<ext>` of the session and lists it like `session_subtitle` does:
/// translated subtitles use it to put their file in and to refresh it as more cues are ready.
pub(crate) async fn put_session_subtitle(
    state: &MediaState,
    session_id: &str,
    stem: &str,
    ext: &str,
    text: &str,
    label: String,
    lang: Option<String>,
) -> Result<SubtitleOption, AppError> {
    if !state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .contains_key(session_id)
    {
        return Err(AppError::NotFound("This playback session ended".into()));
    }
    let dir = custom_subtitle_dir(state, session_id);
    tokio::fs::create_dir_all(&dir).await?;
    let file = format!("{stem}.{ext}");
    tokio::fs::write(dir.join(&file), text.as_bytes()).await?;
    let proxy = state.proxy().await?;
    let token = proxy.register_dir(dir);
    Ok(SubtitleOption {
        id: format!("t-{stem}"),
        label,
        lang,
        url: proxy.file_url(&token, &file, Some("vtt")),
        format: "vtt".into(),
        is_default: false,
    })
}

fn custom_subtitle_dir(state: &MediaState, session_id: &str) -> std::path::PathBuf {
    let safe: String = session_id
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-')
        .collect();
    state.cache_dir.join("custom-subtitles").join(safe)
}

/// "Load subtitle file…" (the file dialog or a file dropped on the player): `Custom · <file name>`.
#[tauri::command]
#[specta::specta]
pub async fn media_load_subtitle_file(
    state: St<'_>,
    session_id: String,
    path: String,
) -> Result<SubtitleOption, AppError> {
    let bytes = tokio::fs::read(&path).await?;
    let name = subfiles::display_name(&path);
    let file_name = path.rsplit(['/', '\\']).next().unwrap_or(&path).to_string();
    session_subtitle(
        &state,
        &session_id,
        &file_name,
        &bytes,
        format!("Custom · {name}"),
        None,
    )
    .await
}

/// SubtitleCat releases for what the session plays (its title, plus `S01E02` for an episode), or for `query`.
#[tauri::command]
#[specta::specta]
pub async fn media_subtitlecat_search(
    state: St<'_>,
    session_id: String,
    query: Option<String>,
) -> Result<Vec<subtitlecat::SubtitleCatRelease>, AppError> {
    let (media_id, episode_id) = {
        let sessions = state.sessions.lock().unwrap_or_else(|e| e.into_inner());
        let s = sessions
            .get(&session_id)
            .ok_or_else(|| AppError::NotFound("This playback session ended".into()))?;
        (s.media_id, s.episode_id)
    };
    let q = match query.filter(|q| !q.trim().is_empty()) {
        Some(q) => q,
        None => {
            let conn = state.conn();
            let m = db::media(&conn, media_id)?.ok_or_else(|| AppError::NotFound("media".into()))?;
            let e = db::episode(&conn, episode_id)?.ok_or_else(|| AppError::NotFound("episode".into()))?;
            let episode = (m.kind != MediaKind::Movie && e.number >= 0.0)
                .then_some((e.season.max(1.0) as u32, e.number.max(0.0) as u32));
            subtitlecat::query(&yorin_media_core::titles::searchable_main_title(&m.title), episode)
        }
    };
    let html = subtitlecat::page(&state.net, &subtitlecat::search_url(&q))
        .await
        .map_err(AppError::Source)?;
    Ok(subtitlecat::parse_search(&html))
}

/// The languages a SubtitleCat release has as files.
#[tauri::command]
#[specta::specta]
pub async fn media_subtitlecat_files(
    state: St<'_>,
    url: String,
) -> Result<Vec<subtitlecat::SubtitleCatFile>, AppError> {
    if !url.starts_with(subtitlecat::BASE) {
        return Err(AppError::Source("Not a SubtitleCat page".into()));
    }
    let html = subtitlecat::page(&state.net, &url).await.map_err(AppError::Source)?;
    Ok(subtitlecat::parse_release(&html, &url))
}

/// Downloads a SubtitleCat file into the session: `SubtitleCat · <language>`.
#[tauri::command]
#[specta::specta]
pub async fn media_subtitlecat_load(
    state: St<'_>,
    session_id: String,
    url: String,
    lang: String,
    name: String,
) -> Result<SubtitleOption, AppError> {
    let bytes = subtitlecat::file(&state.net, &url).await.map_err(AppError::Source)?;
    let file_name = url.rsplit('/').next().unwrap_or("subtitle.srt").to_string();
    session_subtitle(
        &state,
        &session_id,
        &file_name,
        &bytes,
        format!("SubtitleCat · {name}"),
        Some(lang),
    )
    .await
}

/// The P2P chip: peers, speed, buffered. `None` when the session plays no torrent.
#[tauri::command]
#[specta::specta]
pub fn media_torrent_status(
    state: St<'_>,
    torrents: State<'_, Arc<TorrentService>>,
    session_id: String,
) -> Option<TorrentStatus> {
    let id = state
        .sessions
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get(&session_id)
        .and_then(|s| s.torrent)?;
    torrents.status(id)
}

#[tauri::command]
#[specta::specta]
pub async fn media_remember_stream(
    state: St<'_>,
    media_id: u32,
    provider_id: String,
    quality: Option<String>,
) -> Result<(), AppError> {
    let conn = state.conn();
    let mut p = db::stream_pref(&conn, media_id as i64)?;
    p.provider = Some(provider_id);
    p.quality = quality;
    db::set_stream_pref(&conn, media_id as i64, &p)?;
    Ok(())
}

// MARK: matching

#[tauri::command]
#[specta::specta]
/// "Not right? Choose another": the source's search results for the title (or `query`), the best match first. An
/// AniList title is searched with AniList's main title and scored against AniList's identity when AniList answers.
pub async fn media_match_candidates(
    state: St<'_>,
    media_id: u32,
    provider_id: String,
    query: Option<String>,
) -> Result<Vec<MediaCard>, AppError> {
    let m = db::media(&state.conn(), media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    let identity = match anilist::id_of(&m.url).filter(|_| m.source_id == anilist::SOURCE_ID) {
        Some(aid) => match anilist::identify(&state, Some(aid), &m.title, m.year).await {
            anilist::Identity::Known(identity) => *identity,
            _ => title_identity(&m.title, m.year),
        },
        None => title_identity(&m.title, m.year),
    };
    let query = query.filter(|q| !q.trim().is_empty()).unwrap_or_else(|| {
        identity.queries(1).first().map_or_else(
            || m.title.clone(),
            |q| yorin_media_core::titles::searchable_main_title(q),
        )
    });
    let mut cards = search_provider(&state, &provider_id, &query, 1).await?;
    cards.sort_by_key(|c| {
        std::cmp::Reverse(yorin_media_core::anime_match::score(
            &identity,
            &yorin_media_core::anime_match::AnimeCandidate {
                url: c.url.clone(),
                title: c.title.clone(),
                year: c.year.map(|y| (y as i64).to_string()),
                ..Default::default()
            },
        ))
    });
    Ok(cards)
}

fn title_identity(title: &str, year: Option<i64>) -> yorin_media_core::anime_match::AnimeIdentity {
    yorin_media_core::anime_match::AnimeIdentity {
        romaji: Some(title.to_string()),
        year,
        ..Default::default()
    }
}

/// The user's pick from "Choose another": an AniList title keeps it per source (it wins over the automatic match).
#[tauri::command]
#[specta::specta]
pub async fn media_set_match(state: St<'_>, media_id: u32, provider_id: String, url: String) -> Result<(), AppError> {
    let source = source_id_of(&provider_id)?;
    let conn = state.conn();
    let m = db::media(&conn, media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    match anilist::id_of(&m.url).filter(|_| m.source_id == anilist::SOURCE_ID) {
        Some(aid) => {
            db::set_mapping(&conn, anilist::MAPPING_PROVIDER, &aid.to_string(), source, &url, true)?;
            anilist::forget_matches(aid);
        }
        None => db::set_mapping(&conn, "yorin-media", &media_id.to_string(), source, &url, true)?,
    }
    Ok(())
}

// MARK: AniList-backed titles: Match with AniList and Watching from (`docs/anilist-search.md`)

/// "Match with AniList": AniList's results for the title (or `query`), the confident match first; its caption starts
/// with "Best match" when the score is strong.
#[tauri::command]
#[specta::specta]
pub async fn media_anilist_candidates(
    state: St<'_>,
    media_id: u32,
    query: Option<String>,
) -> Result<Vec<AniListCandidate>, AppError> {
    let m = db::media(&state.conn(), media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    let q = query
        .filter(|q| !q.trim().is_empty())
        .unwrap_or_else(|| yorin_media_core::titles::searchable_main_title(&m.title));
    let found = anilist::search(&state, &q).await.map_err(AppError::Source)?;
    let mut scored: Vec<(i32, AniListCandidate)> = found
        .iter()
        .filter_map(|e| {
            let score = yorin_media_core::titles::match_score(
                &yorin_media_core::titles::CatalogTitle {
                    titles: anilist::titles(e),
                    start_year: e["startDate"]["year"].as_i64(),
                    format: None,
                },
                &yorin_media_core::titles::CandidateTitle {
                    title: m.title.clone(),
                    english_title: None,
                    year: m.year.map(|y| y.to_string()),
                    kind: None,
                },
            );
            Some((
                score,
                AniListCandidate {
                    anilist_id: e["id"].as_i64()? as f64,
                    mal_id: e["idMal"].as_i64().map(|v| v as f64),
                    title: anilist::display_title(e, false),
                    caption: anilist::caption(e),
                    cover_url: img(e["coverImage"]["large"].as_str()),
                    best: false,
                },
            ))
        })
        .collect();
    scored.sort_by_key(|(score, _)| std::cmp::Reverse(*score));
    if let Some((score, first)) = scored.first_mut() {
        first.best = *score >= yorin_media_core::titles::MATCH_ACCEPT;
    }
    Ok(scored.into_iter().map(|(_, c)| c).collect())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AniListCandidate {
    pub anilist_id: f64,
    pub mal_id: Option<f64>,
    pub title: String,
    pub caption: String,
    pub cover_url: Option<String>,
    /// The confident match, listed first.
    pub best: bool,
}

/// Links the entry to an AniList title (and its MAL id): tracking, seasons and the add-ons on for anime use it.
#[tauri::command]
#[specta::specta]
pub async fn media_link_anilist<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_id: u32,
    anilist_id: f64,
    mal_id: Option<f64>,
) -> Result<(), AppError> {
    {
        let conn = state.conn();
        db::set_external_id(&conn, media_id as i64, "anilist", &(anilist_id as i64).to_string())?;
        if let Some(mal) = mal_id {
            db::set_external_id(&conn, media_id as i64, "mal", &(mal as i64).to_string())?;
        }
    }
    changed(&app);
    Ok(())
}

/// A Stremio title checked for anime (`docs/stremio-anime-detect.md`).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AnimeCheck {
    /// The title is (now) anime.
    pub anime: bool,
    /// It was stored as anime just now (it wasn't in the library).
    pub moved: bool,
    /// It is in the library as a TV show or movie: offer "Move to Anime".
    pub offer_move: bool,
}

/// What the stored row and its meta say about a Stremio title.
fn stored_stremio_title(
    conn: &yorin_db::rusqlite::Connection,
    m: &db::MediaRow,
) -> Result<Option<yorin_media_core::anime_detect::StremioTitle>, AppError> {
    let external: HashMap<String, String> = db::external_ids(conn, m.id)?.into_iter().collect();
    let Some(imdb) = external.get("imdb").cloned().or_else(|| slib::imdb_id_from_url(&m.url)) else {
        return Ok(None);
    };
    let meta: StoredMeta = db::meta_json(conn, m.id)?
        .and_then(|j| serde_json::from_str(&j).ok())
        .unwrap_or_default();
    Ok(Some(yorin_media_core::anime_detect::StremioTitle {
        imdb_id: imdb,
        movie: Ref::parse(&m.url).is_some_and(|r| r.kind == "movie"),
        name: m.title.clone(),
        year: m.year,
        genres: m
            .genre
            .as_deref()
            .unwrap_or("")
            .split(',')
            .map(|g| g.trim().to_string())
            .filter(|g| !g.is_empty())
            .collect(),
        country: meta.facts.into_iter().find(|f| f.label == "Country").map(|f| f.value),
    }))
}

/// Stores a Stremio title as anime with its AniList, MAL and Kitsu ids.
fn store_as_anime(
    conn: &yorin_db::rusqlite::Connection,
    media_id: i64,
    imdb: &str,
    ids: &yorin_media_core::anime_detect::AnimeIds,
) -> Result<(), AppError> {
    db::set_kind(conn, media_id, MediaKind::Anime)?;
    db::set_external_id(conn, media_id, "anilist", &ids.anilist_id.to_string())?;
    if let Some(mal) = ids.mal_id {
        db::set_external_id(conn, media_id, "mal", &mal.to_string())?;
    }
    if let Some(kitsu) = ids.kitsu_id {
        db::set_external_id(conn, media_id, "kitsu", &kitsu.to_string())?;
    }
    db::set_external_id(conn, media_id, "imdb", imdb)?;
    Ok(())
}

async fn detect_stored(
    state: &MediaState,
    m: &db::MediaRow,
) -> Result<Option<(String, yorin_media_core::anime_detect::AnimeIds)>, AppError> {
    let Some(t) = stored_stremio_title(&state.conn(), m)? else {
        return Ok(None);
    };
    // No lock is held across the lookups.
    Ok(match anime_detect::detect(state, &t).await {
        yorin_media_core::anime_detect::Detection::Anime(ids) => Some((t.imdb_id, ids)),
        _ => None,
    })
}

/// Checks whether a Stremio title is anime (the page asks in the background). Not in the library: it becomes an
/// anime title at once. In the library as TV or movie: nothing changes, the page offers "Move to Anime".
#[tauri::command]
#[specta::specta]
pub async fn media_detect_anime<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_id: u32,
) -> Result<AnimeCheck, AppError> {
    let m = db::media(&state.conn(), media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    let none = AnimeCheck {
        anime: m.kind == MediaKind::Anime,
        moved: false,
        offer_move: false,
    };
    if m.source_id != slib::SOURCE_ID || m.kind == MediaKind::Anime {
        return Ok(none);
    }
    let Some((imdb, ids)) = detect_stored(&state, &m).await? else {
        return Ok(none);
    };
    if m.favorite {
        return Ok(AnimeCheck {
            anime: true,
            moved: false,
            offer_move: true,
        });
    }
    store_as_anime(&state.conn(), m.id, &imdb, &ids)?;
    changed(&app);
    Ok(AnimeCheck {
        anime: true,
        moved: true,
        offer_move: false,
    })
}

/// A Stremio TV show or movie that isn't in the library yet (one already there keeps "Move to Anime").
fn detect_on_add(m: &db::MediaRow) -> bool {
    m.source_id == slib::SOURCE_ID && m.kind != MediaKind::Anime && !m.favorite
}

/// How long adding a Stremio title waits for "is it anime?" before it is saved as it is (and checked after).
const ADD_DETECT_WAIT: Duration = Duration::from_secs(3);

/// Adding a Stremio title that isn't in the library yet: it goes in as anime when it is one ("I added Overgeared from
/// Search and it went to TV shows"). The check gets [`ADD_DETECT_WAIT`]; when it takes longer the title is saved as
/// it is and stored as anime once the answer comes, unless it was moved or removed meanwhile.
async fn anime_on_add<R: Runtime>(app: &AppHandle<R>, state: &Arc<MediaState>, media_id: i64) -> Result<(), AppError> {
    let Some(m) = db::media(&state.conn(), media_id)? else {
        return Ok(());
    };
    if !detect_on_add(&m) {
        return Ok(());
    }
    let job = {
        let state = state.clone();
        tauri::async_runtime::spawn(async move { detect_stored(&state, &m).await.ok().flatten() })
    };
    let mut job = job; // a JoinHandle is Unpin: it can be awaited by reference, then moved on
    match tokio::time::timeout(ADD_DETECT_WAIT, &mut job).await {
        Ok(found) => {
            if let Some((imdb, ids)) = found.ok().flatten() {
                store_as_anime(&state.conn(), media_id, &imdb, &ids)?;
            }
        }
        Err(_) => {
            let (app, state) = (app.clone(), state.clone());
            tauri::async_runtime::spawn(async move {
                let Ok(Some((imdb, ids))) = job.await else { return };
                let conn = state.conn();
                // Still the TV show or movie just added (not moved by hand meanwhile).
                if db::media(&conn, media_id)
                    .ok()
                    .flatten()
                    .is_some_and(|m| m.favorite && m.kind != MediaKind::Anime)
                    && store_as_anime(&conn, media_id, &imdb, &ids).is_ok()
                {
                    drop(conn);
                    changed(&app);
                }
            });
        }
    }
    Ok(())
}

/// "Move to Anime" for a Stremio title in the library as TV or movie: it becomes an anime title (progress, history
/// and categories stay).
#[tauri::command]
#[specta::specta]
pub async fn media_move_to_anime<R: Runtime>(app: AppHandle<R>, state: St<'_>, media_id: u32) -> Result<(), AppError> {
    let m = db::media(&state.conn(), media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    if m.kind == MediaKind::Anime {
        return Ok(());
    }
    let (imdb, ids) = detect_stored(&state, &m)
        .await?
        .ok_or_else(|| AppError::NotFound("AniList doesn't know this title as anime".into()))?;
    store_as_anime(&state.conn(), m.id, &imdb, &ids)?;
    changed(&app);
    Ok(())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct WatchChoice {
    /// `addons` or `source:<id>`.
    pub key: String,
    pub name: String,
    /// The source's own icon: the CloudStream extension's repository icon (else its manifest logo) or the media
    /// extension's icon; `None` for the Stremio add-ons (the page shows the kind's generic icon).
    pub icon_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct WatchChoices {
    /// The current choice; `None` for an AniList title that lists every source and add-on ("All sources").
    pub current: Option<String>,
    pub choices: Vec<WatchChoice>,
    /// The entry has an AniList id (else the page offers Match with AniList).
    pub anilist_linked: bool,
}

/// "Watching from": the Stremio add-ons (when one is on for anime) and the installed anime sources.
#[tauri::command]
#[specta::specta]
pub async fn media_watch_choices(state: St<'_>, media_id: u32) -> Result<WatchChoices, AppError> {
    // Before the lock: `addons()`, `addon_types()` and `addon_icons()` take it too, and std's Mutex isn't reentrant (holding it here froze the app).
    let addons = state.addons();
    let types = crate::yorin_server::addon_types(&state);
    let icons = crate::yorin_server::addon_icons(&state);
    let conn = state.conn();
    let m = db::media(&conn, media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
    let linked = db::external_ids(&conn, m.id)?.iter().any(|(k, _)| k == "anilist");
    // A Stremio entry switches only when "Watching from" moved it to a CloudStream extension.
    let extension = watch_extension(&conn, m.id).filter(|_| m.source_id == slib::SOURCE_ID);
    if m.kind != MediaKind::Anime || (m.source_id == slib::SOURCE_ID && extension.is_none()) {
        return Ok(WatchChoices {
            current: None,
            choices: vec![],
            anilist_linked: linked,
        });
    }
    let addons_on = addons
        .iter()
        .any(|a| a.is_usable() && anime::support(&a.manifest) != anime::Support::None);
    let mut choices: Vec<WatchChoice> = vec![];
    if addons_on {
        choices.push(WatchChoice {
            key: "addons".into(),
            name: "Stremio add-ons".into(),
            icon_url: None,
        });
    }
    choices.extend(anime_extensions(&addons, &types).into_iter().map(|a| {
        let key = addon_key(&a.manifest_url);
        WatchChoice {
            icon_url: icons.get(&key).cloned().or_else(|| a.manifest.logo.clone()),
            key: format!("addon:{key}"),
            name: a.name().to_string(),
        }
    }));
    let mut sources: Vec<_> = state
        .sources
        .installed()
        .into_iter()
        .filter(|i| i.entry.types.iter().any(|t| t == "anime"))
        .collect();
    sources.sort_by_key(|i| i.entry.name.to_lowercase());
    choices.extend(sources.into_iter().map(|i| WatchChoice {
        key: format!("source:{}", i.id()),
        name: i.entry.name.clone(),
        icon_url: i.entry.icon_url.clone(),
    }));
    let current = if m.source_id == anilist::SOURCE_ID {
        db::flag(&conn, &anilist::addons_only_flag(m.id))?.then(|| "addons".to_string())
    } else if let Some(key) = extension {
        Some(format!("addon:{key}"))
    } else {
        Some(format!("source:{}", m.source_id))
    };
    Ok(WatchChoices {
        current,
        choices,
        anilist_linked: linked,
    })
}

/// Moves the title to `key`'s source (the strict match over AniList's titles; the add-ons through the Kitsu id),
/// keeping progress per episode number. Fails with "<source> doesn't have this title" and leaves it where it was.
#[tauri::command]
#[specta::specta]
pub async fn media_switch_source<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    media_id: u32,
    key: String,
) -> Result<(), AppError> {
    let (m, external) = {
        let conn = state.conn();
        let m = db::media(&conn, media_id as i64)?.ok_or_else(|| AppError::NotFound("media".into()))?;
        let external: HashMap<String, String> = db::external_ids(&conn, m.id)?.into_iter().collect();
        (m, external)
    };
    let id = |k: &str| external.get(k).and_then(|v| v.trim().parse::<i64>().ok());
    let (anilist_id, mal) = (id("anilist"), id("mal"));
    let extension = key.strip_prefix("addon:").map(str::to_string);
    let tried = if key == "addons" {
        "The Stremio add-ons".to_string()
    } else if let Some(k) = &extension {
        let addons = state.addons();
        addons
            .iter()
            .find(|a| addon_key(&a.manifest_url) == *k)
            .map(|a| a.name().to_string())
            .unwrap_or_else(|| "That extension".into())
    } else {
        source_name(&state, source_id_of(&key)?)
    };
    let not_found = || AppError::NotFound(format!("{tried} doesn't have this title"));
    let (source_id, url) = if key == "addons" {
        let aid = anilist_id.ok_or_else(not_found)?;
        let ids = state
            .stremio
            .anime_ids(&anime::Known {
                anilist: Some(aid),
                mal,
                kitsu: id("kitsu"),
                movie: false,
            })
            .await;
        ids.ids.kitsu.ok_or_else(not_found)?;
        (anilist::SOURCE_ID, anilist::url(aid))
    } else if let Some(k) = &extension {
        let url = extension_match(&state, &m.title, m.year, anilist_id, k)
            .await
            .ok_or_else(not_found)?;
        (slib::SOURCE_ID, url)
    } else {
        let target = source_id_of(&key)?;
        // AniList identifies the title (`docs/anime-match.md`); without it, the source's own search for the title.
        let found = match anilist::identify(&state, anilist_id, &m.title, m.year).await {
            anilist::Identity::Known(identity) => anilist::match_on(&state, &identity, target).await,
            _ => anilist::search_match_on(&state, &m.title, m.year, target).await,
        }
        .ok_or_else(not_found)?;
        (target, found.url)
    };
    {
        let conn = state.conn();
        let flag = anilist::addons_only_flag(m.id);
        if key == "addons" {
            db::set_flag(&conn, &flag)?;
        } else {
            db::clear_flag(&conn, &flag)?;
        }
        let remembered = extension.as_ref().map(|k| serde_json::to_string(k).unwrap_or_default());
        db::set_setting(
            &conn,
            slib::SOURCE_ID,
            &watch_extension_key(m.id),
            remembered.as_deref(),
        )?;
    }
    if source_id == m.source_id && url == m.url {
        changed(&app);
        return Ok(());
    }
    let (detail, list, _, _) = fetch_detail(&state, source_id, &url).await?;
    let episodes = network_episodes(&list, m.kind == MediaKind::Anime);
    if episodes.is_empty() {
        return Err(not_found());
    }
    {
        let mut conn = state.conn();
        // One transaction: when it fails the title is still on its old source.
        db::move_media(&mut conn, m.id, source_id, &url, &episodes).map_err(|e| {
            AppError::Source(format!(
                "Couldn't switch to {tried} ({e}). Still watching from {}.",
                source_name_without_db(&state, m.source_id)
            ))
        })?;
        if let Some(k) = &extension {
            // Play continues on the extension: it is the title's remembered source.
            let mut pref = db::stream_pref(&conn, m.id).unwrap_or_default();
            pref.provider = Some(format!("addon:{k}"));
            db::set_stream_pref(&conn, m.id, &pref)?;
        }
        for (k, provider) in [("anilistId", "anilist"), ("malId", "mal")] {
            if let Some(v) = text(&detail, k) {
                db::set_external_id(&conn, m.id, provider, &v)?;
            }
        }
    }
    changed(&app);
    Ok(())
}

/// "Watching from" a CloudStream extension: searches it by the anime's titles (AniList's when known) and takes the
/// strict match (`cloudstream_anime::best`); its Stremio entry url (`type/id`), or `None`.
async fn extension_match(
    state: &MediaState,
    title: &str,
    year: Option<i64>,
    anilist_id: Option<i64>,
    row_key: &str,
) -> Option<String> {
    let types = crate::yorin_server::addon_types(state);
    let all = state.addons();
    let addon = anime_extensions(&all, &types)
        .into_iter()
        .find(|a| addon_key(&a.manifest_url) == row_key)?;
    let identity = match anilist::identify(state, anilist_id, title, year).await {
        anilist::Identity::Known(identity) => Some(identity),
        _ => None,
    };
    let mut titles = vec![title.to_string()];
    for t in identity.as_ref().map(|i| i.titles()).unwrap_or_default() {
        if !titles.iter().any(|x| x.eq_ignore_ascii_case(&t)) {
            titles.push(t);
        }
    }
    let year = identity.as_ref().and_then(|i| i.year).or(year);
    let mut candidates: Vec<cloudstream_anime::Candidate> = vec![];
    for (a, catalog) in addons::search_catalogs(std::slice::from_ref(addon)) {
        for t in titles.iter().take(2) {
            let extras = [("search", t.as_str())];
            let search = state.stremio.catalog(&a.manifest_url, catalog, &extras);
            if let Ok(Ok(metas)) = tokio::time::timeout(SEARCH_SOURCE_TIMEOUT, search).await {
                candidates.extend(metas.iter().map(|p| cloudstream_anime::Candidate {
                    id: p.id.clone(),
                    kind: p.kind.clone(),
                    name: p.name.clone(),
                    year: p.year(),
                }));
            }
        }
    }
    let found = cloudstream_anime::best(&titles, year, &candidates)?;
    Some(slib::entry_url(&found.kind, &found.id))
}

#[cfg(test)]
mod tests {
    use super::*;
    use yorin_stremio::streams::TorrentRef;

    #[test]
    fn origin_lane_goes_first_others_keep_order() {
        let mut lanes: Vec<(&str, (u8, usize))> = vec![
            ("addon:a", lane_order_of(Some("addon:c"), "addon:a", (3, 1))),
            ("addon:b", lane_order_of(Some("addon:c"), "addon:b", (3, 2))),
            ("addon:c", lane_order_of(Some("addon:c"), "addon:c", (3, 3))),
            ("source:9", lane_order_of(Some("addon:c"), "source:9", (2, 0))),
            ("plugin", lane_order_of(Some("addon:c"), "plugin", (4, 1))),
        ];
        lanes.sort_by_key(|l| l.1);
        let ids: Vec<&str> = lanes.iter().map(|l| l.0).collect();
        assert_eq!(ids, ["addon:c", "source:9", "addon:a", "addon:b", "plugin"]);
        assert_eq!(lane_order_of(None, "addon:a", (3, 1)), (3, 1));
    }

    #[tokio::test]
    async fn engine_lane_retries_while_starting() {
        let calls = std::cell::Cell::new(0);
        let out = retry_while_starting(
            || calls.get() < 3,
            Duration::from_millis(1),
            || async {
                calls.set(calls.get() + 1);
                if calls.get() < 3 {
                    Err("error sending request: Connection refused".to_string())
                } else {
                    Ok(7)
                }
            },
        )
        .await;
        assert_eq!(out, Ok(7));
        assert_eq!(calls.get(), 3);
    }

    #[tokio::test]
    async fn engine_lane_fails_at_once_when_stopped_or_not_a_connection_error() {
        let calls = std::cell::Cell::new(0);
        let out: Result<i32, String> = retry_while_starting(
            || false,
            Duration::from_millis(1),
            || async {
                calls.set(calls.get() + 1);
                Err("Connection refused".to_string())
            },
        )
        .await;
        assert_eq!(out, Err("Connection refused".into()));
        assert_eq!(calls.get(), 1);
        let out: Result<i32, String> = retry_while_starting(
            || true,
            Duration::from_millis(1),
            || async {
                calls.set(calls.get() + 1);
                Err("HTTP 500".to_string())
            },
        )
        .await;
        assert_eq!(out, Err("HTTP 500".into()));
        assert_eq!(calls.get(), 2);
    }

    /// Every image URL in a JSON value whose key names an image (`…Url` except page links, cast photos, season
    /// posters).
    fn image_urls(v: &Value, key: &str, out: &mut Vec<String>) {
        match v {
            Value::Object(map) => {
                for (k, x) in map {
                    image_urls(x, k, out);
                }
            }
            Value::Array(list) => list.iter().for_each(|x| image_urls(x, key, out)),
            Value::String(s) if key.ends_with("Url") && !["webUrl", "trailerUrl", "url"].contains(&key) => {
                out.push(s.clone())
            }
            _ => {}
        }
    }

    /// The built app's CSP blocks remote images (`tauri dev` doesn't apply it): what `media_details` hands the page
    /// may hold no raw http(s) image, whatever was stored (raw, or wrapped for another platform's image route).
    #[test]
    fn details_have_no_raw_remote_images() {
        let raw = MediaDetails {
            id: 1,
            kind: MediaKind::Tv,
            provider: "stremio".into(),
            source_name: "Cinemeta".into(),
            source_addon: None,
            url: "tt1".into(),
            web_url: Some("https://www.imdb.com/title/tt1/".into()),
            title: "Show".into(),
            description: None,
            genres: vec![],
            status: None,
            year: None,
            year_range: None,
            thumbnail_url: hd_poster(Some("https://images.metahub.space/poster/small/tt1/img")),
            background_url: Some(
                "http://yorin.localhost/img?u=https%3A%2F%2Fimage.tmdb.org%2Ft%2Fp%2Foriginal%2Fb.jpg".into(),
            ),
            studio: None,
            director: None,
            runtime_minutes: None,
            certification: None,
            rating: None,
            cast: vec![
                CastMember {
                    name: "A".into(),
                    role: None,
                    photo_url: Some("https://image.tmdb.org/t/p/w185/a.jpg".into()),
                },
                CastMember {
                    name: "B".into(),
                    role: None,
                    photo_url: Some("yorin://localhost/img?u=https%3A%2F%2Fstatic.tvmaze.com%2Fb.jpg".into()),
                },
            ],
            facts: vec![],
            links: vec![Link {
                label: "IMDb".into(),
                url: "https://www.imdb.com/title/tt1/".into(),
            }],
            trailer_url: Some("https://youtube.com/watch?v=x".into()),
            external_ids: HashMap::new(),
            favorite: false,
            category_ids: vec![],
            has_dub: false,
            initialized: true,
            logo_url: Some("https://images.metahub.space/logo/medium/tt1/img".into()),
            directors: vec![],
            writers: vec![],
            seasons: vec![SeasonArt {
                number: 1,
                name: None,
                poster_url: Some("https://static.tvmaze.com/s1.jpg".into()),
            }],
            meta_stale: false,
            info: TitleInfo::default(),
            date_added: 0.0,
            last_watched_at: None,
        };
        let json = serde_json::to_value(proxied_details(raw)).unwrap();
        let mut urls = vec![];
        image_urls(&json, "", &mut urls);
        assert_eq!(urls.len(), 6, "{urls:?}");
        let base = crate::manga::MangaState::asset_base();
        for u in &urls {
            assert!(u.starts_with(&format!("{base}img?u=")), "not proxied: {u}");
            assert!(!u[base.len()..].contains("img%3Fu%3D"), "wrapped twice: {u}");
        }
        let poster = json["thumbnailUrl"].as_str().unwrap();
        assert!(poster.contains("poster%2Flarge"), "{poster}");
    }

    #[test]
    fn page_art_in_full_size() {
        assert_eq!(
            hd_poster(Some("https://images.metahub.space/poster/small/tt1/img")).as_deref(),
            Some("https://images.metahub.space/poster/large/tt1/img")
        );
        assert_eq!(
            hd_poster(Some(
                "https://s4.anilist.co/file/anilistcdn/media/anime/cover/medium/bx1-a.jpg"
            ))
            .as_deref(),
            Some("https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx1-a.jpg")
        );
        assert_eq!(
            hd_poster(Some("https://image.tmdb.org/t/p/w342/p.jpg")).as_deref(),
            Some("https://image.tmdb.org/t/p/w780/p.jpg")
        );
        assert_eq!(
            hd_backdrop(Some("https://image.tmdb.org/t/p/w780/b.jpg")).as_deref(),
            Some("https://image.tmdb.org/t/p/original/b.jpg")
        );
        assert_eq!(
            hd_backdrop(Some("https://images.metahub.space/background/small/tt1/img")).as_deref(),
            Some("https://images.metahub.space/background/medium/tt1/img")
        );
        // Unknown hosts, and a wrapped URL, come back as their remote URL.
        assert_eq!(
            hd_poster(Some("https://cdn.example/x.jpg")).as_deref(),
            Some("https://cdn.example/x.jpg")
        );
        assert_eq!(
            hd_poster(Some("yorin://localhost/img?u=https%3A%2F%2Fcdn.example%2Fx.jpg")).as_deref(),
            Some("https://cdn.example/x.jpg")
        );
        assert_eq!(hd_poster(None), None);
    }

    #[test]
    fn site_links_from_ids() {
        let ids: HashMap<String, String> = [("anilist", "154587"), ("mal", "52991"), ("imdb", "tt22248376")]
            .into_iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect();
        let stored = vec![
            Link {
                label: "MyAnimeList".into(),
                url: "https://myanimelist.net/anime/52991".into(),
            },
            Link {
                label: "TVDB".into(),
                url: "https://thetvdb.com/dereferrer/series/424536".into(),
            },
        ];
        let links = site_links(MediaKind::Anime, stored, &ids);
        let labels: Vec<&str> = links.iter().map(|l| l.label.as_str()).collect();
        assert_eq!(labels, ["AniList", "MyAnimeList", "IMDb", "TVDB"]);
        let movie = site_links(MediaKind::Movie, vec![], &ids);
        assert!(movie.iter().any(|l| l.url == "https://trakt.tv/search/imdb/tt22248376"));
    }

    /// A Stremio title found to be anime keeps its row: the kind becomes anime with the AniList, MAL and IMDb ids,
    /// and opening its catalog card again (stored as TV) doesn't turn it back (`docs/stremio-anime-detect.md`).
    #[test]
    fn a_stremio_title_found_to_be_anime_is_stored_as_anime() {
        let conn = yorin_db::open_in_memory().unwrap();
        let row = db::upsert(
            &conn,
            slib::SOURCE_ID,
            "series/tt43691353",
            MediaKind::Tv,
            "Overgeared",
            None,
        )
        .unwrap();
        db::update_details(
            &conn,
            row.id,
            &db::NetworkMedia {
                title: "Overgeared".into(),
                description: None,
                genre: Some("Animation, Action".into()),
                status: 0,
                thumbnail_url: None,
                background_url: None,
                year: Some(2026),
            },
        )
        .unwrap();
        let m = db::media(&conn, row.id).unwrap().unwrap();
        let t = stored_stremio_title(&conn, &m).unwrap().unwrap();
        assert_eq!(t.imdb_id, "tt43691353");
        assert!(!t.movie);
        assert_eq!(t.genres, ["Animation", "Action"]);
        assert_eq!(t.year, Some(2026));
        let ids = yorin_media_core::anime_detect::AnimeIds {
            anilist_id: 212888,
            mal_id: Some(64340),
            kitsu_id: None,
            via: yorin_media_core::anime_detect::Via::AniList,
            score: 100,
        };
        store_as_anime(&conn, row.id, &t.imdb_id, &ids).unwrap();
        let external: HashMap<String, String> = db::external_ids(&conn, row.id).unwrap().into_iter().collect();
        assert_eq!(external.get("anilist").map(String::as_str), Some("212888"));
        assert_eq!(external.get("mal").map(String::as_str), Some("64340"));
        assert_eq!(external.get("imdb").map(String::as_str), Some("tt43691353"));
        let again = db::upsert(
            &conn,
            slib::SOURCE_ID,
            "series/tt43691353",
            MediaKind::Tv,
            "Overgeared",
            None,
        )
        .unwrap();
        assert_eq!(again.kind, MediaKind::Anime);
    }

    /// "Overgeared" opened from a source's search has no anime id: AniList's search identifies it, and the add-ons
    /// that take Kitsu ids are asked by the Kitsu entry its AniList id maps to.
    #[test]
    fn a_title_without_anime_ids_is_identified_by_anilist() {
        let external = HashMap::new();
        assert!(known_anime_ids(&external, None).is_none());
        let answer = vec![json!({
            "id": 212888,
            "idMal": 64340,
            "title": { "romaji": "Overgeared", "english": "Overgeared" },
            "synonyms": [],
            "format": "TV",
            "startDate": { "year": 2025 },
        })];
        let anilist::Identity::Known(identity) = anilist::identity_from_search(Ok(answer), "Overgeared", Some(2025))
        else {
            panic!("AniList's result should be accepted");
        };
        let known = known_anime_ids(&external, Some(&identity)).unwrap();
        assert_eq!((known.anilist, known.mal), (Some(212888), Some(64340)));
        let kitsu = anime::KitsuEntry {
            id: 50743,
            subtype: Some("TV".into()),
            episode_count: None,
        };
        let ids = anime::combine(&known, Some(&kitsu), None);
        let manifest = yorin_stremio::Manifest::parse(
            br#"{"id":"x.seeder","name":"Seeder","types":["movie","series","anime"],"idPrefixes":["tt","kitsu"],"resources":["stream"]}"#,
        )
        .unwrap();
        let addons = vec![AddonRef::new("https://t.example/manifest.json", manifest, true, 0)];
        let targets = anime_targets(&addons, &ids, 1.0);
        assert!(!targets.is_empty());
        assert_eq!(targets[0].1.id, "kitsu:50743:1");
        // AniList unavailable: nothing to ask, as before.
        assert!(matches!(
            anilist::identity_from_search(Err("offline".into()), "Overgeared", None),
            anilist::Identity::Unavailable
        ));
    }

    #[test]
    fn cinemeta_gives_an_imdb_id_only_for_the_exact_title_and_year() {
        let body = json!({ "metas": [
            { "id": "tt0000001", "name": "Overgeared Origins", "releaseInfo": "2025-" },
            { "id": "tt0000002", "name": "Overgeared", "releaseInfo": "2019" },
            { "id": "tt0000003", "imdb_id": "tt0000003", "name": "overgeared", "releaseInfo": "2025-" },
        ]});
        let titles = vec!["Overgeared".to_string()];
        assert_eq!(cinemeta_search_imdb(&body, &titles, 2025).as_deref(), Some("tt0000003"));
        assert_eq!(cinemeta_search_imdb(&body, &titles, 2024), None);
    }

    #[test]
    fn engine_titles_take_only_a_close_cinemeta_match() {
        let body = json!({ "metas": [
            { "id": "tt1", "name": "Tulsa King: Origins", "releaseInfo": "2022-" },
            { "id": "tt2", "name": "Tulsa King", "releaseInfo": "2010" },
            { "id": "tt3", "imdb_id": "tt3", "name": "tulsa  king!", "releaseInfo": "2022-" },
        ]});
        assert_eq!(cinemeta_close_match(&body, "Tulsa King", 2022).as_deref(), Some("tt3"));
        assert_eq!(cinemeta_close_match(&body, "Tulsa King", 2023).as_deref(), Some("tt3"));
        assert_eq!(cinemeta_close_match(&body, "Tulsa King", 2025), None);
        assert_eq!(cinemeta_close_match(&body, "Other", 2022), None);
    }

    #[test]
    fn only_engine_style_ids_are_foreign() {
        assert!(is_foreign_id("cs3:ext:YWJj"));
        assert!(!is_foreign_id("tt0944947:1:2"));
        assert!(!is_foreign_id("kitsu:1:2"));
    }

    fn cw(media_id: u32, last_seen_at: f64) -> ContinueItem {
        ContinueItem {
            media_id,
            episode_id: media_id * 10,
            kind: MediaKind::Tv,
            title: format!("Show {media_id}"),
            episode_label: None,
            still_url: None,
            thumbnail_url: None,
            position_ms: 1000.0,
            duration_ms: 2000.0,
            last_seen_at,
        }
    }

    #[test]
    fn continue_watching_leaves_out_removed_titles_until_watched_again() {
        let rows = vec![cw(1, 500.0), cw(2, 400.0), cw(3, 300.0), cw(4, 200.0)];
        // 2 was removed after it was last watched; 3 was removed before it was watched again.
        let hidden = HashMap::from([(2, 450.0), (3, 250.0)]);
        let ids: Vec<u32> = visible_continue(rows.clone(), &hidden, 10)
            .iter()
            .map(|r| r.media_id)
            .collect();
        assert_eq!(ids, vec![1, 3, 4]);
        let ids: Vec<u32> = visible_continue(rows, &hidden, 2).iter().map(|r| r.media_id).collect();
        assert_eq!(ids, vec![1, 3]);
    }

    fn resolved(id: &str, provider: &str, raw: &str, binge: Option<&str>) -> (String, Resolved) {
        let mut stream = MediaStream::new(format!("https://debrid.example/{id}.mkv"));
        stream.quality = release::resolution(raw).map(str::to_string);
        stream.label = Some(provider.into());
        (
            id.into(),
            Resolved {
                episode_id: 1,
                provider_id: format!("addon:{provider}"),
                provider_name: provider.into(),
                stream,
                binge_group: binge.map(str::to_string),
                hints: None,
                raw: Some(raw.into()),
                info: release_info(Some(raw), None, None, "Example Show Go West, Italian Man"),
                offer: None,
            },
        )
    }

    fn torrent(id: &str, raw: &str, binge: Option<&str>) -> (String, Resolved) {
        let (id, mut r) = resolved(id, "ExampleStreams", raw, binge);
        r.stream = MediaStream::new("magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10".to_string());
        r.info.source = Some("p2p".into());
        r.offer = Some(Offer::Torrent(TorrentRef {
            info_hash: "08ada5a7a6183aae1e09d831df6748d566095a10".into(),
            file_idx: None,
            sources: vec![],
            seeders: Some(40),
        }));
        (id, r)
    }

    /// A torrent TorBox has cached, as `collect_streams` lists it.
    fn on_torbox(id: &str, raw: &str) -> (String, Resolved) {
        let (id, mut r) = torrent(id, raw, None);
        let t = r.torrent().cloned().unwrap();
        r.offer = Some(Offer::TorBox(t));
        r.provider_id = format!("{}ExampleStreams", torbox::PROVIDER_PREFIX);
        r.provider_name = torbox::label("ExampleStreams");
        r.info.source = Some("debrid".into());
        r.info.debrid = Some(torbox::DEBRID_CODE.into());
        r.info.cached = Some(true);
        (id, r)
    }

    /// TorBox streams are debrid streams: before every P2P torrent, never behind the torrent gate, "TB ⚡".
    #[test]
    fn torbox_streams_rank_with_debrid_streams() {
        let known = vec![
            torrent("p2p-4k", "ExampleStreams\n4k\nExample Show S01E01 2160p", None),
            on_torbox("tb-1080", "ExampleStreams\n1080p\nExample Show S01E01 1080p"),
            resolved("web-720", "Comet", "[RD⚡] Comet 720p\nExample.Show.S01E01.720p", None),
        ];
        let prefs = AudioPrefs::default();
        let order = ids(play_order(
            known.clone(),
            &db::StreamPref::default(),
            None,
            None,
            &prefs,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["tb-1080", "web-720", "p2p-4k"]);
        let (id, r) = &known[1];
        assert!(!r.is_p2p());
        assert_eq!(
            r.torrent().map(|t| t.info_hash.as_str()),
            known[0].1.torrent().map(|t| t.info_hash.as_str())
        );
        let o = option_of(id, r, &prefs, 0, Some("Needs a VPN"));
        assert!(!o.p2p && o.blocked.is_none(), "no torrent gate for TorBox");
        assert_eq!(o.container, "file");
        assert_eq!(o.provider_name, "TorBox · ExampleStreams");
        assert_eq!(
            (o.tags.source.as_deref(), o.tags.debrid.as_deref(), o.tags.cached),
            (Some("debrid"), Some("TB"), Some(true))
        );
        // Quick play: a TorBox stream and the P2P torrent of the same hash are the same release.
        assert!(ReleaseKey::of(&known[0].1).matches(r));
    }

    /// Adding a Stremio TV show or movie checks "is it anime?" first; one already in the library keeps "Move to
    /// Anime", and anime or other sources are left alone.
    #[test]
    fn adding_checks_only_stremio_titles_not_yet_in_the_library() {
        let row = |kind, source_id, favorite| db::MediaRow {
            id: 1,
            kind,
            source_id,
            url: "tv:tt43691353".into(),
            title: "Overgeared".into(),
            description: None,
            genre: Some("Animation, Action".into()),
            status: 0,
            thumbnail_url: None,
            background_url: None,
            year: Some(2026),
            favorite,
            date_added: 0,
            initialized: true,
            last_update: 0,
        };
        assert!(detect_on_add(&row(MediaKind::Tv, slib::SOURCE_ID, false)));
        assert!(detect_on_add(&row(MediaKind::Movie, slib::SOURCE_ID, false)));
        assert!(!detect_on_add(&row(MediaKind::Tv, slib::SOURCE_ID, true)));
        assert!(!detect_on_add(&row(MediaKind::Anime, slib::SOURCE_ID, false)));
        assert!(!detect_on_add(&row(MediaKind::Tv, slib::SOURCE_ID + 1, false)));
    }

    /// Plugins scrape by title (the Way of the Warrior Kid report: Castle played the wrong video): Play takes an
    /// add-on stream first, a torrent too, unless the plugin is the title's picked provider.
    #[test]
    fn play_order_never_starts_with_a_plugin_stream_unless_picked() {
        let (_, mut plugin) = resolved("castle", "Castle", "Castle 1080p\nExample Show S01E01 1080p", None);
        plugin.provider_id = "plugin:https://repo.example/manifest.json#castle".into();
        let known = vec![
            ("castle".to_string(), plugin.clone()),
            resolved("web", "Comet", "[RD⚡] Comet 480p\nExample.Show.S01E01.480p", None),
            torrent("t", "ExampleStreams\n1080p\nExample Show S01E01 1080p", None),
        ];
        let none = AudioPrefs::default();
        let q = QualityPref::default();
        // Even when the plugin's release played last (an earlier automatic pick), the add-on stream goes first.
        let last = db::StreamPref {
            release: Some(ReleaseKey::of(&plugin).to_json()),
            ..Default::default()
        };
        for pref in [db::StreamPref::default(), last] {
            assert_eq!(
                ids(play_order(known.clone(), &pref, None, None, &none, &q)),
                ["web", "t", "castle"]
            );
        }
        // Picked from the list (the title's remembered provider): the plugin is the choice.
        let picked = db::StreamPref {
            provider: Some(plugin.provider_id.clone()),
            ..Default::default()
        };
        assert_eq!(
            ids(play_order(known.clone(), &picked, None, None, &none, &q))[0],
            "castle"
        );
        // Only plugin streams: Play still plays one.
        let only = vec![("castle".to_string(), plugin)];
        assert_eq!(
            ids(play_order(only, &db::StreamPref::default(), None, None, &none, &q)),
            ["castle"]
        );
    }

    /// Torrents come after every HTTP/debrid stream, even in the preferred language or through the remembered
    /// add-on and its binge group; only a stream clearly in another language ranks below them.
    #[test]
    fn play_order_puts_debrid_and_web_streams_before_torrents() {
        let known = vec![
            torrent(
                "t-en-4k",
                "ExampleStreams\n4k\nExample Show S01E01 2160p\n🇬🇧",
                Some("grp"),
            ),
            resolved(
                "unknown",
                "MediaFusion",
                "MediaFusion | RD ⚡\n720p\nExample.Show.S01E01.720p",
                None,
            ),
            resolved("spanish", "Comet", "[RD⚡] Comet 1080p\nExample Show S01E01\n🇪🇸", None),
            resolved(
                "en",
                "Comet",
                "[RD⚡] Comet 480p\nExample.Show.S01E01.480p\n🌎 en",
                None,
            ),
        ];
        let pref = db::StreamPref {
            provider: Some("addon:ExampleStreams".into()),
            binge_group: Some("grp".into()),
            ..Default::default()
        };
        let en = AudioPrefs::new("en", &[]);
        let order = ids(play_order(
            known.clone(),
            &pref,
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["en", "unknown", "t-en-4k", "spanish"]);
        let order = ids(play_order(
            known.clone(),
            &pref,
            None,
            None,
            &AudioPrefs::default(),
            &QualityPref::default(),
        ));
        assert_eq!(order[3], "t-en-4k");

        let (id, r) = &known[0];
        let o = option_of(id, r, &en, 2, Some("Needs a VPN"));
        assert!(o.p2p);
        assert_eq!(o.tags.source.as_deref(), Some("p2p"));
        assert_eq!(o.blocked.as_deref(), Some("Needs a VPN"));
        let (id, r) = &known[1];
        let web = option_of(id, r, &en, 0, Some("Needs a VPN"));
        assert!(!web.p2p && web.blocked.is_none(), "the gate only blocks torrents");
    }

    fn ids(order: Vec<(String, Resolved)>) -> Vec<String> {
        order.into_iter().map(|(id, _)| id).collect()
    }

    /// Dub asked: a stream labelled "Dub" (untagged) first, then one with both audios, then Sub, whatever the
    /// quality (the ranker's Sub/Dub order, `logic-cases.json` → `ranker`).
    #[test]
    fn play_order_follows_the_sub_dub_choice() {
        let stream = |id: &str, label: &str, kind: StreamKind, raw: &str| {
            let (id, mut r) = resolved(id, "ExampleStreams", raw, None);
            r.stream.label = Some(label.into());
            r.stream.kind = kind;
            (id, r)
        };
        let known = vec![
            stream("sub-1080", "Sub A", StreamKind::Sub, "Example Show S01E01 1080p"),
            stream("dub-360", "Server Dub", StreamKind::Unknown, "Example Show S01E01 360p"),
            stream("dual-720", "Dual Audio", StreamKind::Sub, "Example Show S01E01 720p"),
        ];
        let order = |category| {
            ids(play_order(
                known.clone(),
                &db::StreamPref::default(),
                Some(category),
                None,
                &AudioPrefs::default(),
                &QualityPref::default(),
            ))
        };
        assert_eq!(order("dub"), ["dub-360", "dual-720", "sub-1080"]);
        assert_eq!(order("sub"), ["sub-1080", "dual-720", "dub-360"]);
    }

    /// The Example Show report: a Spanish 4K release came first and played. With English preferred it never wins
    /// while anything else is there, not even through the remembered add-on or last episode's binge group.
    #[test]
    fn play_order_never_picks_another_language_first() {
        let known = vec![
            resolved(
                "spanish",
                "ExampleStreams",
                "[RD+] ExampleStreams\n4k\nExample Show S01E01 2160p Castellano\n🇪🇸",
                Some("es-group"),
            ),
            resolved(
                "unknown",
                "MediaFusion",
                "MediaFusion | RD ⚡\n1080p\nExample.Show.S01E01.1080p.WEB",
                None,
            ),
            resolved(
                "english",
                "Comet",
                "[RD⚡] Comet 720p\nExample.Show.S01E01.720p\n🌎 en",
                None,
            ),
            resolved(
                "uncached",
                "ExampleStreams",
                "[RD download] ExampleStreams\n1080p\nExample Show S01E01\n🇬🇧",
                None,
            ),
        ];
        let en = AudioPrefs::new("en", &[]);
        let pref = db::StreamPref {
            provider: Some("addon:ExampleStreams".into()),
            binge_group: Some("es-group".into()),
            ..Default::default()
        };
        let order = ids(play_order(
            known.clone(),
            &pref,
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["uncached", "english", "unknown", "spanish"]);

        // Without a remembered add-on: the preferred language first, cached before uncached.
        let order = ids(play_order(
            known.clone(),
            &db::StreamPref::default(),
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["english", "uncached", "unknown", "spanish"]);

        // No preference: the old order (binge group, remembered add-on, quality).
        let order = ids(play_order(
            known,
            &pref,
            None,
            None,
            &AudioPrefs::default(),
            &QualityPref::default(),
        ));
        assert_eq!(order[0], "spanish");
    }

    /// Quick play: the next episode comes from the release the last one played, a torrent too (a torrent that can't
    /// start is skipped by Play itself).
    #[test]
    fn play_order_keeps_the_last_release() {
        let mut ep5 = torrent("pack", "ExampleStreams\n1080p\nShow S01 1080p", None);
        ep5.1.hints = Some(routes::FileHints {
            filename: Some("[GroupA] Show - 05 (1080p) [A1B2C3D4].mkv".into()),
            ..Default::default()
        });
        let pref = db::StreamPref {
            release: Some(ReleaseKey::of(&ep5.1).to_json()),
            ..Default::default()
        };
        let mut ep6 = torrent("pack6", "ExampleStreams\n1080p\nShow S01 1080p", None);
        ep6.1.hints = Some(routes::FileHints {
            filename: Some("[GroupA] Show - 06 (1080p) [FFEE0011].mkv".into()),
            ..Default::default()
        });
        if let Some(Offer::Torrent(t)) = ep6.1.offer.as_mut() {
            t.info_hash = "1111111111111111111111111111111111111111".into();
        }
        let known = vec![
            resolved("web", "Comet", "[RD⚡] Comet 2160p\nShow.S01E06.2160p.WEB-DL-Grp", None),
            ep6,
        ];
        let en = AudioPrefs::default();
        let order = ids(play_order(
            known.clone(),
            &pref,
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["pack6", "web"], "same group and file pattern");
        // Nothing remembered: HTTP before torrents as before.
        let order = ids(play_order(
            known,
            &db::StreamPref::default(),
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(order, ["web", "pack6"]);
    }

    /// Settings › Preferred quality decides after the language rule; "Prefer smaller files" breaks ties by size.
    #[test]
    fn play_order_follows_the_preferred_quality() {
        let known = vec![
            resolved(
                "4k",
                "Comet",
                "[RD⚡] Comet 2160p\nExample.Show.S01E01.2160p\n💾 20 GB",
                None,
            ),
            resolved(
                "1080-big",
                "Comet",
                "[RD⚡] Comet 1080p\nExample.Show.S01E01.1080p\n💾 6 GB",
                None,
            ),
            resolved(
                "1080-small",
                "Comet",
                "[RD⚡] Comet 1080p\nExample.Show.S01E01.1080p\n💾 2 GB",
                None,
            ),
            resolved(
                "720",
                "Comet",
                "[RD⚡] Comet 720p\nExample.Show.S01E01.720p\n💾 1 GB",
                None,
            ),
            resolved("es", "Comet", "[RD⚡] Comet 1080p\nExample Show S01E01 1080p\n🇪🇸", None),
        ];
        let en = AudioPrefs::new("en", &[]);
        let none = db::StreamPref::default();
        let best = ids(play_order(
            known.clone(),
            &none,
            None,
            None,
            &en,
            &QualityPref::default(),
        ));
        assert_eq!(best[0], "4k");
        assert_eq!(best[4], "es", "the language rule first");
        let p1080 = QualityPref {
            height: Some(1080),
            smaller: true,
        };
        let order = ids(play_order(known.clone(), &none, None, None, &en, &p1080));
        assert_eq!(order[..2], ["1080-small", "1080-big"]);
        let p720 = QualityPref {
            height: Some(720),
            smaller: false,
        };
        assert_eq!(ids(play_order(known, &none, None, None, &en, &p720))[0], "720");
    }

    #[test]
    fn options_carry_tags_and_the_audio_match() {
        let (id, r) = resolved(
            "x",
            "ExampleStreams",
            "[RD+] ExampleStreams\n1080p\nExample Show S01E01\n👤 12 💾 2 GB\n🇪🇸",
            None,
        );
        let o = option_of(&id, &r, &AudioPrefs::new("en", &[]), 3, None);
        assert_eq!(o.audio_match, "other");
        assert_eq!(o.rank, 3);
        assert_eq!(o.tags.audio_langs, ["es"]);
        assert_eq!(o.tags.debrid.as_deref(), Some("RD"));
        assert_eq!(o.tags.seeders, Some(12));
        assert!(o.raw.as_deref().is_some_and(|t| t.starts_with("[RD+] ExampleStreams")));
    }
}

#[cfg(test)]
mod lane_timeout_tests {
    use super::*;

    #[test]
    fn engine_add_ons_get_a_minute_others_keep_the_short_timeout() {
        assert_eq!(provider_timeout(true), Duration::from_secs(60));
        assert_eq!(provider_timeout(false), PROVIDER_TIMEOUT);
    }
}
