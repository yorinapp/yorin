//! Novels IPC commands. `src/lib/novels/api.ts` is the TypeScript side of every shape here (the generated
//! `bindings.ts` has them too); `src/lib/novels/tauri.ts` maps the `NovelsApi` methods onto these commands.
//!
//! Source ids cross as text (they pass 2^53), row ids as `u32`, times as ms since the epoch. A Cloudflare check
//! comes back as `AppError::Challenge`: the UI opens the existing `challenge_open` window for its `url` and retries.

use std::{path::PathBuf, sync::Arc};

use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Emitter, Runtime, State};
use yorin_db::{
    manga::now_ms,
    novels::{self as db, ChapterRow, NovelKind, NovelRow},
};
use yorin_novel::{service, settings};

use super::{NovelsState, EVENT_NOVELS_CHANGED};
use crate::commands::AppError;

type St<'a> = State<'a, Arc<NovelsState>>;

pub(super) fn changed<R: Runtime>(app: &AppHandle<R>) {
    let _ = app.emit(EVENT_NOVELS_CHANGED, ());
}

pub(super) fn sid(s: &str) -> Result<i64, AppError> {
    s.parse()
        .map_err(|_| AppError::NotFound(format!("Invalid source id {s}")))
}

fn ids(v: Vec<u32>) -> Vec<i64> {
    v.into_iter().map(i64::from).collect()
}

fn not_found(what: &str) -> AppError {
    AppError::NotFound(format!("This {what} is not in the library database."))
}

// ── Shapes ────────────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelRepo {
    pub url: String,
    pub name: String,
}

/// A plugin a repository offers, with what is installed.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelPlugin {
    pub source_id: String,
    pub plugin_id: String,
    pub name: String,
    pub site: String,
    pub lang: String,
    pub version: String,
    pub icon_url: Option<String>,
    pub repository: String,
    pub installed: bool,
    pub installed_version: Option<String>,
    pub has_update: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelRepoFailure {
    pub repository: String,
    pub message: String,
    /// The address of the browser check behind the failure, for the row's "Pass the check".
    pub check: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelCatalog {
    pub plugins: Vec<NovelPlugin>,
    pub failures: Vec<NovelRepoFailure>,
}

/// An installed plugin, ready to browse.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelSource {
    pub source_id: String,
    pub plugin_id: String,
    pub name: String,
    pub site: String,
    pub lang: String,
    pub version: String,
    pub icon_url: Option<String>,
    pub has_pages: bool,
    pub has_filters: bool,
    /// The plugin declares `pluginSettings` (from `describe()`, not the repository's `hasSettings`).
    pub has_settings: bool,
}

/// A plugin whose file changed on disk or no longer loads: it is not run until installed again.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBrokenPlugin {
    pub source_id: String,
    pub name: String,
    pub reason: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelSources {
    pub installed: Vec<NovelSource>,
    pub broken: Vec<NovelBrokenPlugin>,
}

/// A browse or search result. The novel is already stored (`novel_id`), so the title page opens at once.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelCard {
    pub novel_id: u32,
    pub source_id: String,
    pub url: String,
    pub title: String,
    pub cover_url: Option<String>,
    pub in_library: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct Novel {
    pub id: u32,
    pub source_id: String,
    pub source_name: Option<String>,
    pub kind: NovelKind,
    /// The plugin's path or a book's `sha256:<hex>`.
    pub url: String,
    pub title: String,
    pub author: Option<String>,
    pub artist: Option<String>,
    pub description: Option<String>,
    pub genres: Vec<String>,
    /// Tachiyomi numbers: 1 ongoing, 2 completed, 3 licensed, 4 publishing finished, 5 cancelled, 6 on hiatus.
    pub status: u32,
    pub cover_url: Option<String>,
    pub favorite: bool,
    pub initialized: bool,
    pub date_added: f64,
    pub last_update: f64,
    pub category_ids: Vec<u32>,
    /// The page on the plugin's site, for "Open in browser" (none for books).
    pub web_url: Option<String>,
    /// A book whose file is gone: "File missing: import it again".
    pub file_missing: bool,
    /// The source offers whole-book files for its novels (`describe().bookFiles`).
    pub has_book_files: bool,
    /// The format of a book's stored file (`epub`, `pdf`, `mobi`, `fb2.zip`, ...); none for a web novel.
    pub file_format: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelRefresh {
    pub novel: Novel,
    /// New chapters (0 on the first fetch).
    pub added: u32,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelChapter {
    pub id: u32,
    pub novel_id: u32,
    pub url: String,
    pub name: String,
    pub number: Option<f64>,
    pub volume: Option<f64>,
    /// Position in the source's list (0 first).
    pub order: u32,
    pub date_upload: f64,
    pub date_fetch: f64,
    pub read: bool,
    pub bookmark: bool,
    /// The saved reading position (a locator JSON), if any.
    pub locator: Option<String>,
    /// 0..1 inside the chapter.
    pub progress: f64,
    pub last_read: f64,
    pub downloaded: bool,
}

/// What the reader needs to show a chapter. Send `html` and `base_url` to the reader's `open` message, with
/// `chapter_key` as its `chapter` and `locator` parsed from JSON.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelChapterOpen {
    pub chapter: NovelChapter,
    pub novel_id: u32,
    pub novel_title: String,
    pub kind: NovelKind,
    /// The chapter's HTML. A plugin chapter's images already go through `yorin-book://`.
    pub html: String,
    pub base_url: Option<String>,
    /// An EPUB chapter's own CSS, for the reader's `css` when publisher styles are on (empty otherwise).
    pub css: String,
    /// The id as text, the opaque `chapter` the reader echoes back in every locator and message.
    pub chapter_key: String,
    pub locator: Option<String>,
    pub from_download: bool,
    pub previous_id: Option<u32>,
    pub next_id: Option<u32>,
    /// 1-based place in the list, and the list's length.
    pub index: u32,
    pub total: u32,
    /// The URL of the reader page to load in a frame (`yorin-book://…/reader/`).
    pub reader_url: String,
    /// `epub` (also every plugin chapter) or `pdf`. A PDF has no `html`: the page renders `pdf_url` itself.
    pub format: String,
    /// `yorin-book://…/pdf/<novel id>`: the PDF file, for pdf.js.
    pub pdf_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelLibraryEntry {
    pub id: u32,
    pub source_id: String,
    pub source_name: Option<String>,
    pub kind: NovelKind,
    pub title: String,
    pub author: Option<String>,
    pub cover_url: Option<String>,
    pub status: u32,
    pub category_ids: Vec<u32>,
    pub total: u32,
    pub unread: u32,
    pub read_count: u32,
    pub new_chapters: u32,
    /// 0..1 over the chapters: read ones plus the progress of the ones in progress.
    pub progress: f64,
    pub date_added: f64,
    pub last_read: f64,
    pub latest_fetch: f64,
    pub file_missing: bool,
    /// `sha256:<hex>` for a book with a file, else the plugin's path (see `Novel.url`).
    pub url: String,
    /// The stored file's format; none for a web novel.
    pub file_format: Option<String>,
    /// When the novel was pinned to the top of the library (ms); 0 = not pinned. Sort with
    /// `src/lib/library/pins.ts` `pinnedFirst` after the active sort.
    pub pinned_at: f64,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelCategory {
    pub id: u32,
    pub name: String,
    pub sort: i32,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelHistoryItem {
    pub novel_id: u32,
    pub chapter_id: u32,
    pub kind: NovelKind,
    pub title: String,
    pub cover_url: Option<String>,
    pub chapter_name: String,
    pub chapter_number: Option<f64>,
    pub chapter_read: bool,
    pub chapter_progress: f64,
    pub last_read: f64,
    pub read_duration_ms: f64,
    /// `sha256:<hex>` for a book with a file, else the plugin's path (see `Novel.url`).
    pub url: String,
    /// The stored file's format; none for a web novel.
    pub file_format: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelUpdateItem {
    pub novel_id: u32,
    pub chapter_id: u32,
    pub kind: NovelKind,
    pub title: String,
    pub cover_url: Option<String>,
    pub chapter_name: String,
    pub chapter_number: Option<f64>,
    pub date_fetch: f64,
    pub date_upload: f64,
    pub read: bool,
    pub bookmark: bool,
    pub downloaded: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelImportResult {
    pub imported: Vec<Novel>,
    /// How many of them were already there (their file is back if it was missing).
    pub already: u32,
    pub errors: Vec<String>,
}

fn positive(n: f64) -> Option<f64> {
    (n >= 0.0).then_some(n)
}

fn novel_dto(state: &NovelsState, conn: &yorin_db::rusqlite::Connection, n: &NovelRow) -> Novel {
    let local = service::is_local(n);
    // The novel's own address when it is absolute, else the source's real site (never a placeholder).
    let site =
        (!local && state.manager.get(n.source_id).is_some()).then(|| state.effective_site(n.source_id, &[&n.url]));
    Novel {
        id: n.id as u32,
        source_id: n.source_id.to_string(),
        source_name: state.source_name(n.source_id),
        kind: n.kind,
        url: service::page_url(n),
        title: n.title.clone(),
        author: n.author.clone(),
        artist: n.artist.clone(),
        description: n.description.clone(),
        genres: n.genres(),
        status: n.status.max(0) as u32,
        cover_url: NovelsState::cover_url(n.id, n.cover_url.as_deref()),
        favorite: n.favorite,
        initialized: n.initialized,
        date_added: n.date_added as f64,
        last_update: n.last_update as f64,
        category_ids: db::category_ids(conn, n.id)
            .unwrap_or_default()
            .into_iter()
            .map(|c| c as u32)
            .collect(),
        web_url: if local {
            None
        } else {
            site.and_then(|s| service::absolute(&s, &n.url))
        },
        file_missing: NovelsState::file_missing(n),
        file_format: service::file_format(n),
        has_book_files: !local
            && state
                .manager
                .get(n.source_id)
                .is_some_and(|p| p.engine.describe.book_files == Some(true)),
    }
}

fn chapter_dto(c: &ChapterRow) -> NovelChapter {
    NovelChapter {
        id: c.id as u32,
        novel_id: c.novel_id as u32,
        url: c.url.clone(),
        name: c.name.clone(),
        number: positive(c.number),
        volume: positive(c.volume),
        order: c.source_order.max(0) as u32,
        date_upload: c.date_upload as f64,
        date_fetch: c.date_fetch as f64,
        read: c.read,
        bookmark: c.bookmark,
        locator: c.locator.clone(),
        progress: c.progress,
        last_read: c.last_read as f64,
        downloaded: c.downloaded,
    }
}

pub(super) fn get_novel(state: &NovelsState, id: i64) -> Result<Novel, AppError> {
    let conn = state.conn();
    let row = db::novel(&conn, id)?.ok_or_else(|| not_found("novel"))?;
    Ok(novel_dto(state, &conn, &row))
}

// ── Repositories and plugins ──────────────────────────────────────────────────────────────────

#[tauri::command]
#[specta::specta]
pub async fn novel_repos(state: St<'_>) -> Result<Vec<NovelRepo>, AppError> {
    Ok(state
        .manager
        .repositories()
        .into_iter()
        .map(|r| NovelRepo {
            url: r.url,
            name: r.name,
        })
        .collect())
}

/// Adds a plugin repository by the URL of its `plugins.json`. Nothing is built in.
#[tauri::command]
#[specta::specta]
pub async fn novel_repo_add(state: St<'_>, url: String) -> Result<NovelRepo, AppError> {
    let url = url.trim().to_string();
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return Err(AppError::Source(
            "A repository is a web address (https://…/plugins.json).".into(),
        ));
    }
    let index = state.manager.add_repository(&url).await?;
    Ok(NovelRepo { url, name: index.name })
}

#[tauri::command]
#[specta::specta]
pub async fn novel_repo_remove(state: St<'_>, url: String) -> Result<(), AppError> {
    state.manager.remove_repository(&url);
    Ok(())
}

/// Reads the repository's index again (cache-busted) and returns it with its current name.
#[tauri::command]
#[specta::specta]
pub async fn novel_repo_refresh(state: St<'_>, url: String) -> Result<NovelRepo, AppError> {
    let index = state.manager.fetch_index(&url, true).await?;
    Ok(NovelRepo { url, name: index.name })
}

fn novel_plugin(a: &yorin_novel::manager::Available) -> NovelPlugin {
    NovelPlugin {
        source_id: a.entry.source_id().to_string(),
        plugin_id: a.entry.id.clone(),
        name: a.entry.name.clone(),
        site: a.entry.site.clone(),
        lang: a.entry.lang.clone(),
        version: a.entry.version.clone(),
        icon_url: NovelsState::icon_url(a.entry.icon_url.as_deref()),
        repository: a.entry.repository.clone(),
        installed: a.installed.is_some(),
        installed_version: a.installed.as_ref().map(|i| i.version.clone()),
        has_update: a.has_update(),
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelRepoPreview {
    pub url: String,
    pub name: String,
    pub plugins: Vec<NovelPlugin>,
}

/// `novel_repo_add` without the store write: the Add dialog's pick list.
#[tauri::command]
#[specta::specta]
pub async fn novel_repo_preview(state: St<'_>, url: String) -> Result<NovelRepoPreview, AppError> {
    let url = url.trim().to_string();
    let (name, catalog) = state.manager.preview_repository(&url).await?;
    let plugins = catalog.available.iter().map(novel_plugin).collect();
    Ok(NovelRepoPreview { url, name, plugins })
}

/// Everything the repositories offer merged with what is installed. `reload` asks the repositories again.
#[tauri::command]
#[specta::specta]
pub async fn novel_catalog(state: St<'_>, reload: bool) -> Result<NovelCatalog, AppError> {
    let catalog = if reload {
        state.manager.catalog(true).await
    } else {
        let st = state.inner().clone();
        crate::commands::listing_within(
            crate::commands::LISTING_WAIT,
            async move { st.manager.catalog(false).await },
            || state.manager.catalog_cached(),
        )
        .await
    };
    let mut plugins: Vec<NovelPlugin> = catalog.available.iter().map(novel_plugin).collect();
    plugins.sort_by(|a, b| {
        a.lang
            .cmp(&b.lang)
            .then(a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    Ok(NovelCatalog {
        plugins,
        failures: catalog
            .failures
            .into_iter()
            .map(|(repository, message)| NovelRepoFailure {
                check: catalog.checks.get(&repository).cloned(),
                repository,
                message,
            })
            .collect(),
    })
}

fn source_dto(state: &NovelsState, p: &yorin_novel::manager::Installed) -> NovelSource {
    NovelSource {
        source_id: p.id().to_string(),
        plugin_id: p.entry.id.clone(),
        name: p.entry.name.clone(),
        site: state.effective_site(p.id(), &[]),
        lang: p.entry.lang.clone(),
        version: p.entry.version.clone(),
        icon_url: NovelsState::icon_url(p.entry.icon_url.as_deref()),
        has_pages: p.engine.describe.has_pages,
        has_filters: p.engine.describe.filters.as_object().is_some_and(|f| !f.is_empty()),
        has_settings: !settings::declared(&p.engine.describe.plugin_settings).is_empty(),
    }
}

/// Installs a plugin from a repository, or updates it to the repository's version.
#[tauri::command]
#[specta::specta]
pub async fn novel_plugin_install(
    state: St<'_>,
    repository: String,
    plugin_id: String,
) -> Result<NovelSource, AppError> {
    let catalog = state.manager.catalog(false).await;
    let entry = catalog
        .available
        .into_iter()
        .map(|a| a.entry)
        .find(|e| e.repository == repository && e.id == plugin_id)
        .ok_or_else(|| AppError::NotFound("That plugin is not in the repository any more.".into()))?;
    let installed = state.manager.install(&entry).await?;
    Ok(source_dto(&state, &installed))
}

/// Removes a plugin and its stored data. Novels from it stay in the library and read from their downloads.
#[tauri::command]
#[specta::specta]
pub async fn novel_plugin_uninstall<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    source_id: String,
) -> Result<(), AppError> {
    state.manager.uninstall(sid(&source_id)?)?;
    changed(&app);
    Ok(())
}

/// The installed plugins and the ones that are broken.
#[tauri::command]
#[specta::specta]
pub async fn novel_sources(state: St<'_>) -> Result<NovelSources, AppError> {
    let hosted = state
        .hosted
        .get()
        .map(|m| crate::manga::mihon::novel_sources(m))
        .unwrap_or_default();
    Ok(NovelSources {
        installed: state
            .manager
            .installed()
            .iter()
            .map(|p| source_dto(&state, p))
            .chain(hosted.into_iter().map(|h| NovelSource {
                source_id: h.id.clone(),
                plugin_id: h.pkg_name.clone(),
                name: h.name.clone(),
                site: h.base_url.clone().unwrap_or_default(),
                lang: h.lang.clone(),
                version: String::new(),
                icon_url: crate::manga::protocol::icon_url(h.icon_url.as_deref()),
                has_pages: false,
                has_filters: false,
                has_settings: false,
            }))
            .collect(),
        broken: state
            .manager
            .broken()
            .into_iter()
            .map(|b| NovelBrokenPlugin {
                source_id: b.id.to_string(),
                name: b.name,
                reason: b.reason,
            })
            .collect(),
    })
}

/// The plugin's filters as it declares them, as JSON text: `{key: {type, label, value, options?}}` (`{}` for none).
#[tauri::command]
#[specta::specta]
pub async fn novel_source_filters(state: St<'_>, source_id: String) -> Result<String, AppError> {
    let id = sid(&source_id)?;
    if state.host_of(id).is_some() {
        return Ok("{}".into());
    }
    let plugin = state
        .manager
        .get(id)
        .ok_or_else(|| AppError::NotFound("This source is not installed.".into()))?;
    Ok(plugin.engine.describe.filters.to_string())
}

/// One declared plugin setting with its saved value (`null` when nothing is saved).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelSetting {
    pub key: String,
    pub label: String,
    /// `Text`, `Switch`, `Select` or `CheckboxGroup`; anything else is shown as `Text`.
    pub kind: String,
    pub options: Vec<NovelSettingOption>,
    /// The declared default, as JSON text.
    pub default: String,
    /// The saved value as JSON text, or `None` when the user saved nothing.
    pub value: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelSettingOption {
    pub label: String,
    pub value: String,
}

fn setting_storage(
    state: &NovelsState,
    source_id: &str,
) -> Result<(Arc<yorin_novel::manager::Installed>, String), AppError> {
    let plugin = plugin_of(state, sid(source_id)?)?;
    let plugin_id = plugin.entry.id.clone();
    Ok((plugin, plugin_id))
}

/// The plugin's declared settings in declared order, with the saved values.
#[tauri::command]
#[specta::specta]
pub async fn novel_source_settings(state: St<'_>, source_id: String) -> Result<Vec<NovelSetting>, AppError> {
    let (plugin, plugin_id) = setting_storage(&state, &source_id)?;
    let declared = settings::declared(&plugin.engine.describe.plugin_settings);
    let conn = state.conn();
    Ok(declared
        .into_iter()
        .map(|d| {
            let saved = db::storage_get(&conn, &plugin_id, &d.key).ok().flatten();
            NovelSetting {
                value: saved.and_then(|s| settings::saved_value(&s)).map(|v| v.to_string()),
                key: d.key,
                label: d.label,
                kind: d.kind,
                options: d
                    .options
                    .into_iter()
                    .map(|(label, value)| NovelSettingOption { label, value })
                    .collect(),
                default: d.default.to_string(),
            }
        })
        .collect())
}

/// Saves one setting (`value_json` is the JSON value) in that plugin's storage as `{created, value}`.
#[tauri::command]
#[specta::specta]
pub async fn novel_source_setting_set(
    state: St<'_>,
    source_id: String,
    key: String,
    value_json: String,
) -> Result<(), AppError> {
    let (plugin, plugin_id) = setting_storage(&state, &source_id)?;
    if !settings::declared(&plugin.engine.describe.plugin_settings)
        .iter()
        .any(|d| d.key == key)
    {
        return Err(AppError::NotFound(format!("This plugin has no setting {key}.")));
    }
    let value: serde_json::Value =
        serde_json::from_str(&value_json).map_err(|e| AppError::Source(format!("Invalid setting value: {e}")))?;
    let record = settings::record(&value, now_ms());
    let conn = state.conn();
    db::storage_set(&conn, &plugin_id, &key, &record.to_string())?;
    Ok(())
}

/// Forgets every saved setting of the plugin: its declared defaults apply again.
#[tauri::command]
#[specta::specta]
pub async fn novel_source_settings_reset(state: St<'_>, source_id: String) -> Result<(), AppError> {
    let (plugin, plugin_id) = setting_storage(&state, &source_id)?;
    let declared = settings::declared(&plugin.engine.describe.plugin_settings);
    let conn = state.conn();
    for d in declared {
        db::storage_remove(&conn, &plugin_id, &d.key)?;
    }
    Ok(())
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelBrowserHost {
    pub host: String,
    /// "Load through browser" is on for this host.
    pub enabled: bool,
}

/// The hosts the source asked for (and its own site) with their "Load through browser" switch.
#[tauri::command]
#[specta::specta]
pub async fn novel_source_browser_hosts(state: St<'_>, source_id: String) -> Result<Vec<NovelBrowserHost>, AppError> {
    let (plugin, plugin_id) = setting_storage(&state, &source_id)?;
    let site_host = url::Url::parse(&plugin.entry.site)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .into_iter()
        .collect::<Vec<_>>();
    let hosts = state.router().hosts_of(&plugin_id, &site_host);
    Ok(hosts
        .into_iter()
        .map(|(host, enabled)| NovelBrowserHost { host, enabled })
        .collect())
}

/// The switch of one host the source used. Off also closes the host's hidden web view.
#[tauri::command]
#[specta::specta]
pub async fn novel_source_browser_host_set(
    state: St<'_>,
    source_id: String,
    host: String,
    enabled: bool,
) -> Result<(), AppError> {
    let (plugin, plugin_id) = setting_storage(&state, &source_id)?;
    let site_host = url::Url::parse(&plugin.entry.site)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .into_iter()
        .collect::<Vec<_>>();
    let known = state.router().hosts_of(&plugin_id, &site_host);
    if !known.iter().any(|(h, _)| h.eq_ignore_ascii_case(&host)) {
        return Err(AppError::NotFound(format!("{host} is not a host this source uses.")));
    }
    state.router().set_mode(&host, enabled);
    if !enabled {
        if let Some(web) = state.web.get() {
            web.close_host(&host);
        }
    }
    Ok(())
}

/// A check that may pass by itself: loads `url` in the hidden web view and waits up to 15 s for a page that is no
/// longer a check. True means it passed and the call can be retried silently; false means the visible check window
/// is needed. Nothing is clicked or solved.
#[tauri::command]
#[specta::specta]
pub async fn novel_challenge_auto(state: St<'_>, url: String) -> Result<bool, AppError> {
    let Some(web) = state.web.get().cloned() else {
        return Ok(false);
    };
    let passed = web.pass_check(&url).await;
    if passed {
        if let Some(host) = url::Url::parse(&url)
            .ok()
            .and_then(|u| u.host_str().map(str::to_string))
        {
            // A check right after this that still blocks the app's own client puts the host in browser mode.
            state.router().note_solved(&host);
        }
    }
    Ok(passed)
}

// ── Browse ────────────────────────────────────────────────────────────────────────────────────

pub(super) fn cards(state: &NovelsState, source: i64, items: &[yorin_novel::NovelItem]) -> Vec<NovelCard> {
    // Relative covers resolve against the plugin's real base address, never a placeholder `site`.
    let site = state.effective_site(source, &[]);
    let conn = state.conn();
    items
        .iter()
        .filter(|i| !i.path.trim().is_empty())
        .filter_map(|item| {
            let row = db::network_to_local(&conn, &service::new_novel(item, source, &site)).ok()?;
            Some(NovelCard {
                novel_id: row.id as u32,
                source_id: source.to_string(),
                cover_url: NovelsState::cover_url(row.id, row.cover_url.as_deref()),
                in_library: row.favorite,
                url: row.url,
                title: row.title,
            })
        })
        .collect()
}

/// The cards of a hosted novel source's listing.
fn hosted_cards(state: &NovelsState, source: i64, list: Vec<yorin_server_host::mihon::HostManga>) -> Vec<NovelCard> {
    let items: Vec<yorin_novel::NovelItem> = list
        .into_iter()
        .filter_map(|m| {
            Some(yorin_novel::NovelItem {
                path: m.url?,
                name: m.title.unwrap_or_default(),
                cover: m.thumbnail_url,
            })
        })
        .collect();
    cards(state, source, &items)
}

pub(super) fn plugin_of(state: &NovelsState, source: i64) -> Result<Arc<yorin_novel::manager::Installed>, AppError> {
    state
        .manager
        .get(source)
        .ok_or_else(|| AppError::NotFound("This source is not installed.".into()))
}

/// Popular (or, with `latest`, the latest) novels of a plugin, 1-based `page`. `filters_json` is
/// `{key: {type, value}}` for the filters the user changed.
#[tauri::command]
#[specta::specta]
pub async fn novel_browse(
    state: St<'_>,
    source_id: String,
    page: u32,
    latest: bool,
    filters_json: Option<String>,
) -> Result<Vec<NovelCard>, AppError> {
    let source = sid(&source_id)?;
    let filters = filters_json
        .filter(|f| !f.trim().is_empty())
        .map(|f| serde_json::from_str::<serde_json::Value>(&f))
        .transpose()
        .map_err(|e| AppError::Source(format!("The filters are not valid JSON: {e}")))?;
    if let Some(host) = state.host_of(source) {
        let list = crate::manga::mihon::novel_browse(host, source, latest, None, page.max(1)).await?;
        return Ok(hosted_cards(&state, source, list));
    }
    let items = plugin_of(&state, source)?
        .engine
        .popular_novels(page.max(1), latest, filters)
        .await
        .map_err(|e| state.error(source, e))?;
    Ok(cards(&state, source, &items))
}

#[tauri::command]
#[specta::specta]
pub async fn novel_search(
    state: St<'_>,
    source_id: String,
    query: String,
    page: u32,
) -> Result<Vec<NovelCard>, AppError> {
    let source = sid(&source_id)?;
    if let Some(host) = state.host_of(source) {
        let list = crate::manga::mihon::novel_browse(host, source, false, Some(&query), page.max(1)).await?;
        return Ok(hosted_cards(&state, source, list));
    }
    let items = plugin_of(&state, source)?
        .engine
        .search_novels(&query, page.max(1))
        .await
        .map_err(|e| state.error(source, e))?;
    Ok(cards(&state, source, &items))
}

/// Suggestions for a filter that autocompletes (the plugin's `getFilterSuggestions`), as JSON text.
#[tauri::command]
#[specta::specta]
pub async fn novel_filter_suggestions(
    state: St<'_>,
    source_id: String,
    key: String,
    query: String,
) -> Result<String, AppError> {
    let source = sid(&source_id)?;
    let value = plugin_of(&state, source)?
        .engine
        .filter_suggestions(&key, &query)
        .await
        .map_err(|e| state.error(source, e))?;
    Ok(value.to_string())
}

// ── Details and chapters ──────────────────────────────────────────────────────────────────────

#[tauri::command]
#[specta::specta]
pub async fn novel_get(state: St<'_>, id: u32) -> Result<Novel, AppError> {
    get_novel(&state, id as i64)
}

/// Calls the plugin's `parseNovel` (and `parsePage` for paged plugins), then stores the details and merges the
/// chapters. A book answers as it is.
#[tauri::command]
#[specta::specta]
pub async fn novel_refresh<R: Runtime>(app: AppHandle<R>, state: St<'_>, id: u32) -> Result<NovelRefresh, AppError> {
    let id = id as i64;
    let source = db::novel(&state.conn(), id)?.map(|n| n.source_id).unwrap_or_default();
    let result = state.refresh(id, now_ms()).await.map_err(|e| match e {
        super::RefreshError::Plugin(e) => state.error(source, e),
        super::RefreshError::App(e) => e,
    })?;
    changed(&app);
    Ok(NovelRefresh {
        novel: get_novel(&state, id)?,
        added: result.added as u32,
    })
}

/// Chapters in the source's order (its first item first).
#[tauri::command]
#[specta::specta]
pub async fn novel_chapters(state: St<'_>, id: u32) -> Result<Vec<NovelChapter>, AppError> {
    Ok(db::chapters(&state.conn(), id as i64)?
        .iter()
        .map(chapter_dto)
        .collect())
}

/// One entry of a book's table of contents (nested: a heading holds its sections, at most 3 levels).
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct NovelContentsNode {
    pub title: String,
    /// The spine chapter it opens; none for a heading without a page.
    pub chapter_id: Option<u32>,
    pub href: String,
    /// 1 to 3.
    pub level: u32,
    /// Words in its pages (0 when unknown); the page turns them into minutes at the reader's pace.
    pub words: u32,
    /// `read`, `current` (started, not finished) or `unread`.
    pub read_state: String,
    /// 0..1 inside the chapter.
    pub progress: f64,
    pub children: Vec<NovelContentsNode>,
}

fn contents_dto(n: &yorin_novel::contents::Node) -> NovelContentsNode {
    use yorin_novel::contents::ReadState;
    NovelContentsNode {
        title: n.title.clone(),
        chapter_id: n.chapter_id.map(|i| i as u32),
        href: n.href.clone(),
        level: n.level,
        words: n.words,
        read_state: match n.read_state {
            ReadState::Read => "read",
            ReadState::Current => "current",
            ReadState::Unread => "unread",
        }
        .into(),
        progress: n.progress,
        children: n.children.iter().map(contents_dto).collect(),
    }
}

/// A book's table of contents: the EPUB's own (nav or NCX) mapped to its chapters, or "Section n" when it has none.
/// Empty for a PDF and other files (a PDF's outline is not read yet) and for a web novel, whose list is its chapters.
#[tauri::command]
#[specta::specta]
pub async fn novel_contents(state: St<'_>, novel_id: u32) -> Result<Vec<NovelContentsNode>, AppError> {
    let source = db::novel(&state.conn(), novel_id as i64)?
        .map(|n| n.source_id)
        .unwrap_or_default();
    let tree = service::book_contents(&state.db, novel_id as i64)
        .await
        .map_err(|e| state.error(source, e))?;
    Ok(tree.unwrap_or_default().iter().map(contents_dto).collect())
}

// ── Reading ───────────────────────────────────────────────────────────────────────────────────

/// A chapter ready for the reader: its HTML (a download, else the plugin, else the EPUB item), the saved position
/// and its neighbours.
#[tauri::command]
#[specta::specta]
pub async fn novel_chapter_open(state: St<'_>, chapter_id: u32) -> Result<NovelChapterOpen, AppError> {
    let chapter_id = chapter_id as i64;
    let (novel, chapter, list) = {
        let conn = state.conn();
        let chapter = db::chapter(&conn, chapter_id)?.ok_or_else(|| not_found("chapter"))?;
        let novel = db::novel(&conn, chapter.novel_id)?.ok_or_else(|| not_found("novel"))?;
        let list = db::chapters(&conn, chapter.novel_id)?;
        (novel, chapter, list)
    };
    let at = list.iter().position(|c| c.id == chapter_id);
    let neighbour = |i: Option<usize>| i.and_then(|i| list.get(i)).map(|c| c.id as u32);
    if service::is_pdf(&novel) {
        if NovelsState::file_missing(&novel) {
            return Err(AppError::NotFound("File missing: import it again.".into()));
        }
        return Ok(NovelChapterOpen {
            novel_id: novel.id as u32,
            novel_title: novel.title.clone(),
            kind: novel.kind,
            html: String::new(),
            base_url: None,
            css: String::new(),
            chapter_key: chapter_id.to_string(),
            locator: chapter.locator.clone(),
            from_download: false,
            previous_id: neighbour(at.and_then(|i| i.checked_sub(1))),
            next_id: neighbour(at.map(|i| i + 1)),
            index: at.map(|i| i as u32 + 1).unwrap_or(0),
            total: list.len() as u32,
            reader_url: format!("{}reader/", NovelsState::asset_base()),
            format: "pdf".into(),
            pdf_url: Some(format!("{}pdf/{}", NovelsState::asset_base(), novel.id)),
            chapter: chapter_dto(&chapter),
        });
    }
    let mut text = if state.host_of(novel.source_id).is_some() {
        state.hosted_text(novel.source_id, &chapter.url, &chapter.name).await?
    } else {
        service::chapter_text(&state.db, &state.manager, &state.downloads_dir(), chapter_id)
            .await
            .map_err(|e| state.error(novel.source_id, e))?
    };
    let source = novel.source_id;
    let css = std::mem::take(&mut text.css);
    let (html, base_url, from_download) = match &text.source {
        service::TextSource::Epub { dir } => {
            let base = format!(
                "{}epub/{}/{}",
                NovelsState::asset_base(),
                novel.id,
                if dir.is_empty() {
                    String::new()
                } else {
                    format!("{dir}/")
                }
            );
            (text.html, Some(base), false)
        }
        other => {
            let html = service::rewrite_images(&text.html, text.page_url.as_deref(), &|u| {
                NovelsState::image_url(source, Some(u)).unwrap_or_default()
            });
            (html, text.page_url, *other == service::TextSource::Download)
        }
    };
    Ok(NovelChapterOpen {
        novel_id: novel.id as u32,
        novel_title: novel.title.clone(),
        kind: novel.kind,
        html,
        base_url,
        css,
        chapter_key: chapter_id.to_string(),
        locator: chapter.locator.clone(),
        from_download,
        previous_id: neighbour(at.and_then(|i| i.checked_sub(1))),
        next_id: neighbour(at.map(|i| i + 1)),
        index: at.map(|i| i as u32 + 1).unwrap_or(0),
        total: list.len() as u32,
        reader_url: format!("{}reader/", NovelsState::asset_base()),
        format: "epub".into(),
        pdf_url: None,
        chapter: chapter_dto(&chapter),
    })
}

/// One reading-position write from the reader (it throttles them). Not called while reading incognito. `mark_read`
/// is the reader's rule (the last block was visible, or a page turn past the end) and never un-reads a chapter.
/// Returns whether the chapter is read now.
#[tauri::command]
#[specta::specta]
pub async fn novel_save_position<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    chapter_id: u32,
    locator: Option<String>,
    progress: f64,
    mark_read: bool,
    read_ms: f64,
) -> Result<bool, AppError> {
    let id = chapter_id as i64;
    let was_read = db::chapter(&state.conn(), id)?.map(|c| c.read).unwrap_or(false);
    db::save_progress(
        &state.conn(),
        id,
        &db::Progress {
            locator,
            progress: if progress.is_finite() { progress } else { 0.0 },
            mark_read,
            read_ms: if read_ms.is_finite() { read_ms as i64 } else { 0 },
        },
        now_ms(),
    )?;
    let now_read = was_read || mark_read;
    if now_read && !was_read {
        crate::downloads::novel_chapter_finished(&app, id);
        crate::tracking::novel_chapters_read(&app, vec![id]);
        changed(&app);
    }
    Ok(now_read)
}

#[tauri::command]
#[specta::specta]
pub async fn novel_chapters_set_read<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    chapter_ids: Vec<u32>,
    read: bool,
) -> Result<(), AppError> {
    let list = ids(chapter_ids);
    db::set_chapters_read(&state.conn(), &list, read)?;
    if read {
        for id in &list {
            crate::downloads::novel_chapter_finished(&app, *id);
        }
        crate::tracking::novel_chapters_read(&app, list.clone());
    }
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_chapters_set_bookmark<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    chapter_ids: Vec<u32>,
    bookmark: bool,
) -> Result<(), AppError> {
    db::set_chapters_bookmark(&state.conn(), &ids(chapter_ids), bookmark)?;
    changed(&app);
    Ok(())
}

/// "Mark previous as read": every chapter before this one in the source's order.
#[tauri::command]
#[specta::specta]
pub async fn novel_chapters_mark_previous_read<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    chapter_id: u32,
) -> Result<(), AppError> {
    db::mark_previous_read(&state.conn(), chapter_id as i64)?;
    changed(&app);
    Ok(())
}

// ── Library and categories ────────────────────────────────────────────────────────────────────

/// The library (`kinds` empty or null = every kind) with counts and progress, by title.
#[tauri::command]
#[specta::specta]
pub async fn novel_library(state: St<'_>, kinds: Option<Vec<NovelKind>>) -> Result<Vec<NovelLibraryEntry>, AppError> {
    let kinds = kinds.filter(|k| !k.is_empty());
    let rows = db::library(&state.conn(), kinds.as_deref())?;
    Ok(rows
        .into_iter()
        .map(|e| NovelLibraryEntry {
            id: e.novel.id as u32,
            source_id: e.novel.source_id.to_string(),
            source_name: state.source_name(e.novel.source_id),
            kind: e.novel.kind,
            cover_url: NovelsState::cover_url(e.novel.id, e.novel.cover_url.as_deref()),
            status: e.novel.status.max(0) as u32,
            category_ids: e.category_ids.iter().map(|c| *c as u32).collect(),
            total: e.total,
            unread: e.unread,
            read_count: e.read_count,
            new_chapters: e.new_chapters,
            progress: e.progress,
            date_added: e.novel.date_added as f64,
            last_read: e.last_read as f64,
            latest_fetch: e.latest_fetch as f64,
            file_missing: NovelsState::file_missing(&e.novel),
            url: service::page_url(&e.novel),
            file_format: service::file_format(&e.novel),
            pinned_at: e.pinned_at as f64,
            title: e.novel.title,
            author: e.novel.author,
        })
        .collect())
}

/// Adds to or removes from the library. Adding stamps the date and puts it in `category_ids`; removing clears its
/// categories.
#[tauri::command]
#[specta::specta]
pub async fn novel_set_favorite<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    id: u32,
    favorite: bool,
    category_ids: Vec<u32>,
) -> Result<(), AppError> {
    db::set_favorite(&state.conn(), id as i64, favorite, &ids(category_ids), now_ms())?;
    changed(&app);
    Ok(())
}

/// "Web novel", "Light novel" or "Book": the user's tag (labels and filters only).
#[tauri::command]
#[specta::specta]
pub async fn novel_set_kind<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    id: u32,
    kind: NovelKind,
) -> Result<(), AppError> {
    db::set_kind(&state.conn(), id as i64, kind)?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_library_remove<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    ids_: Vec<u32>,
) -> Result<(), AppError> {
    db::remove_from_library(&state.conn(), &ids(ids_))?;
    changed(&app);
    Ok(())
}

fn category_dto(c: db::CategoryRow) -> NovelCategory {
    NovelCategory {
        id: c.id as u32,
        name: c.name,
        sort: c.sort as i32,
    }
}

#[tauri::command]
#[specta::specta]
pub async fn novel_categories(state: St<'_>) -> Result<Vec<NovelCategory>, AppError> {
    Ok(db::categories(&state.conn())?.into_iter().map(category_dto).collect())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_category_create<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    name: String,
) -> Result<NovelCategory, AppError> {
    let name = name.trim();
    if name.is_empty() {
        return Err(AppError::Settings("A category needs a name.".into()));
    }
    let category = db::create_category(&state.conn(), name)?;
    changed(&app);
    Ok(category_dto(category))
}

#[tauri::command]
#[specta::specta]
pub async fn novel_category_rename<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    id: u32,
    name: String,
) -> Result<(), AppError> {
    db::rename_category(&state.conn(), id as i64, name.trim())?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_category_delete<R: Runtime>(app: AppHandle<R>, state: St<'_>, id: u32) -> Result<(), AppError> {
    db::delete_category(&state.conn(), id as i64)?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_categories_reorder<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    ids_: Vec<u32>,
) -> Result<(), AppError> {
    db::reorder_categories(&state.conn(), &ids(ids_))?;
    changed(&app);
    Ok(())
}

/// Replaces the categories of each novel.
#[tauri::command]
#[specta::specta]
pub async fn novel_set_categories<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    novel_ids: Vec<u32>,
    category_ids: Vec<u32>,
) -> Result<(), AppError> {
    db::set_categories(&state.conn(), &ids(novel_ids), &ids(category_ids))?;
    changed(&app);
    Ok(())
}

// ── History and updates ───────────────────────────────────────────────────────────────────────

/// The reading history, newest first, one entry per novel (the chapter last read).
#[tauri::command]
#[specta::specta]
pub async fn novel_history(state: St<'_>, limit: u32) -> Result<Vec<NovelHistoryItem>, AppError> {
    let conn = state.conn();
    Ok(db::history(&conn, limit.clamp(1, 1000) as i64)?
        .into_iter()
        .map(|h| {
            let row = db::novel(&conn, h.novel_id).ok().flatten();
            NovelHistoryItem {
                url: row.as_ref().map_or_else(String::new, service::page_url),
                file_format: row.as_ref().and_then(service::file_format),
                novel_id: h.novel_id as u32,
                chapter_id: h.chapter_id as u32,
                kind: h.kind,
                cover_url: NovelsState::cover_url(h.novel_id, h.cover_url.as_deref()),
                title: h.title,
                chapter_name: h.chapter_name,
                chapter_number: positive(h.chapter_number),
                chapter_read: h.chapter_read,
                chapter_progress: h.chapter_progress,
                last_read: h.last_read as f64,
                read_duration_ms: h.read_duration_ms as f64,
            }
        })
        .collect())
}

/// Clears one novel's history (its read marks stay).
#[tauri::command]
#[specta::specta]
pub async fn novel_history_remove<R: Runtime>(app: AppHandle<R>, state: St<'_>, novel_id: u32) -> Result<(), AppError> {
    db::remove_history(&state.conn(), novel_id as i64)?;
    changed(&app);
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn novel_history_clear<R: Runtime>(app: AppHandle<R>, state: St<'_>) -> Result<(), AppError> {
    db::clear_history(&state.conn())?;
    changed(&app);
    Ok(())
}

/// New chapters of library novels from the last `days` days, newest first.
#[tauri::command]
#[specta::specta]
pub async fn novel_updates(state: St<'_>, days: u32, limit: u32) -> Result<Vec<NovelUpdateItem>, AppError> {
    let since = now_ms() - i64::from(days.clamp(1, 3650)) * 86_400_000;
    Ok(db::updates(&state.conn(), since, limit.clamp(1, 2000) as i64)?
        .into_iter()
        .map(|u| NovelUpdateItem {
            novel_id: u.novel_id as u32,
            chapter_id: u.chapter_id as u32,
            kind: u.kind,
            cover_url: NovelsState::cover_url(u.novel_id, u.cover_url.as_deref()),
            title: u.title,
            chapter_name: u.chapter_name,
            chapter_number: positive(u.chapter_number),
            date_fetch: u.date_fetch as f64,
            date_upload: u.date_upload as f64,
            read: u.read,
            bookmark: u.bookmark,
            downloaded: u.downloaded,
        })
        .collect())
}

// ── Books ─────────────────────────────────────────────────────────────────────────────────────

/// Imports EPUB and PDF files: each is copied into the app's storage (`novels/books/<sha256>.epub` or `.pdf`) and joins the library.
/// A file imported before matches by its hash, and a missing file is put back. Pick files with `dialog_pick_file`
/// (extensions `epub`, `pdf`).
#[tauri::command]
#[specta::specta]
pub async fn novel_import<R: Runtime>(
    app: AppHandle<R>,
    state: St<'_>,
    paths: Vec<String>,
) -> Result<NovelImportResult, AppError> {
    let mut result = NovelImportResult {
        imported: vec![],
        already: 0,
        errors: vec![],
    };
    for path in paths {
        let db = state.db.clone();
        let books = state.books_dir();
        let file = PathBuf::from(&path);
        let name = file
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| path.clone());
        let done = tauri::async_runtime::spawn_blocking(move || service::import_book(&db, &books, &file, now_ms()))
            .await
            .map_err(|e| AppError::Io(e.to_string()))?;
        match done {
            Ok(imported) => {
                result.already += u32::from(imported.already);
                result.imported.push(get_novel(&state, imported.novel.id)?);
            }
            Err(e) => result.errors.push(format!("{name}: {e}")),
        }
    }
    changed(&app);
    Ok(result)
}

/// Removes a book: its rows (progress, history) and its file.
#[tauri::command]
#[specta::specta]
pub async fn novel_remove_book<R: Runtime>(app: AppHandle<R>, state: St<'_>, id: u32) -> Result<(), AppError> {
    service::remove_book(&state.db, id as i64)?;
    changed(&app);
    Ok(())
}

// ── Downloads ─────────────────────────────────────────────────────────────────────────────────
// Chapter downloads use the shared queue: `downloads_enqueue("novel", chapterIds)`, `downloads_for("novel", novelId)`,
// `downloads_delete_title("novel", novelId)` and the Downloads screen (`kind = "novel"`, `mode = "novel"`).
// `NovelChapter.downloaded` says which chapters read offline.
