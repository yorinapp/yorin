//! Settings › Tracking › "Import from Stremio" (`docs/stremio-import.md`): the link code, a preview of the account's
//! library, then the import into the media tables the way the tracker import does (`tracking/import.rs`). Read-only
//! on Stremio's side; merging never loses anything (`yorin_stremio::import`).
//!
//! The flow is a small state machine kept here; the webview shows whatever the last [`ImportSnapshot`] says
//! (`stremio-import-changed`). The session key lives in the OS keychain (the media [`Secrets`]), never in a backup;
//! the account's email and what the last import reached are small desktop-only settings.

use std::{
    sync::{Arc, Mutex},
    time::Duration,
};

use futures_util::{stream, StreamExt};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use specta::Type;
use tauri::{AppHandle, Emitter, Runtime, State};
use yorin_db::media::{self as db, MediaKind, MediaRow};
use yorin_net::{Net, NetError, Request};
use yorin_stremio::{
    addons,
    import::{
        self, AccountError, AccountHttp, Action, FetchedItem, Imported, Item, Kind, Local, LocalResume, Options,
        StremioAccountApi, StremioAccountClient, Transport,
    },
    library as slib,
    models::{Meta, Ref},
    BoxFuture, Manifest,
};

use super::{anilist, commands as media, MediaState};
use crate::commands::AppError;

pub const EVENT: &str = "stremio-import-changed";
/// Titles imported at once.
const PARALLEL: usize = 3;

const KEY_AUTH: &str = "stremio-import/authKey";
const SETTING_EMAIL: &str = "stremio_import.email";
const SETTING_MTIME: &str = "stremio_import.lastMtime";
const SETTING_AT: &str = "stremio_import.lastAt";

#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ImportPreviewStats {
    pub email: String,
    pub movies: u32,
    pub shows: u32,
    pub anime: u32,
    pub in_progress: u32,
    pub episodes_watched: u32,
    pub cant_place: u32,
    pub library_count: u32,
    pub addons: u32,
}

#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ImportResultStats {
    pub added: u32,
    pub already_there: u32,
    pub episodes_watched: u32,
    pub resume_points: u32,
    pub addons_added: u32,
    pub addons_skipped: u32,
    pub skipped_titles: Vec<String>,
}

#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct AccountInfo {
    pub connected: bool,
    pub email: Option<String>,
    /// Epoch milliseconds of the last import.
    pub last_import_at: Option<f64>,
}

/// What the dialog shows. `phase`: `idle`, `linking`, `loading`, `preview`, `importing`, `finished`, `failed`.
#[derive(Debug, Clone, Default, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ImportSnapshot {
    pub phase: String,
    /// While linking: the code, the page that takes it and a QR code of that page (SVG).
    pub code: Option<String>,
    pub link: Option<String>,
    pub qr_svg: Option<String>,
    pub done: u32,
    pub total: u32,
    /// The title being imported.
    pub current: String,
    pub error: Option<String>,
    pub sign_in_again: bool,
    pub preview: ImportPreviewStats,
    pub result: ImportResultStats,
    pub account: AccountInfo,
}

#[derive(Debug, Clone, Copy, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ImportChoices {
    pub library: bool,
    pub progress: bool,
    pub addons: bool,
}

#[derive(Default)]
struct Inner {
    snapshot: ImportSnapshot,
    connected: Option<bool>,
    fetched: Vec<FetchedItem>,
    collection: Option<Value>,
    task: Option<tauri::async_runtime::JoinHandle<()>>,
}

type ApiFactory = Box<dyn Fn() -> Arc<dyn StremioAccountApi> + Send + Sync>;

pub struct StremioImportState {
    inner: Mutex<Inner>,
    api: ApiFactory,
}

impl StremioImportState {
    pub fn new(net: Arc<Net>) -> Self {
        #[cfg(debug_assertions)]
        if std::env::var_os("YORIN_STREMIO_FAKE").is_some() {
            return Self::with_api(Box::new(|| Arc::new(fake::FakeApi::default())));
        }
        Self::with_api(Box::new(move || {
            Arc::new(StremioAccountClient::new(Arc::new(NetHttp(net.clone()))))
        }))
    }

    fn with_api(api: ApiFactory) -> Self {
        Self {
            inner: Mutex::new(Inner::default()),
            api,
        }
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn phase(&self) -> String {
        self.lock().snapshot.phase.clone()
    }

    /// Changes the state and tells the webview.
    fn update<R: Runtime>(&self, app: &AppHandle<R>, vs: &MediaState, f: impl FnOnce(&mut ImportSnapshot)) {
        let snapshot = {
            let mut inner = self.lock();
            f(&mut inner.snapshot);
            inner.snapshot.account = self.account(&mut inner, vs);
            inner.snapshot.clone()
        };
        let _ = app.emit(EVENT, snapshot);
    }

    fn account(&self, inner: &mut Inner, vs: &MediaState) -> AccountInfo {
        let connected = *inner
            .connected
            .get_or_insert_with(|| vs.secrets.get(KEY_AUTH).is_some());
        AccountInfo {
            connected,
            email: connected
                .then(|| setting_text(vs, SETTING_EMAIL))
                .flatten()
                .filter(|e| !e.is_empty()),
            last_import_at: connected
                .then(|| setting_i64(vs, SETTING_AT))
                .flatten()
                .map(|t| t as f64),
        }
    }

    fn snapshot(&self, vs: &MediaState) -> ImportSnapshot {
        let mut inner = self.lock();
        let account = self.account(&mut inner, vs);
        inner.snapshot.account = account;
        inner.snapshot.clone()
    }

    fn set_task(&self, task: tauri::async_runtime::JoinHandle<()>) {
        if let Some(old) = self.lock().task.replace(task) {
            old.abort();
        }
    }

    fn abort(&self) {
        if let Some(task) = self.lock().task.take() {
            task.abort();
        }
    }

    fn set_connected(&self, connected: bool) {
        self.lock().connected = Some(connected);
    }
}

// MARK: small settings

fn setting_text(vs: &MediaState, key: &str) -> Option<String> {
    let json = db::setting(&vs.conn(), slib::SOURCE_ID, key).ok()??;
    serde_json::from_str::<String>(&json).ok()
}

fn setting_i64(vs: &MediaState, key: &str) -> Option<i64> {
    let json = db::setting(&vs.conn(), slib::SOURCE_ID, key).ok()??;
    serde_json::from_str::<i64>(&json).ok()
}

fn put_setting(vs: &MediaState, key: &str, value: Option<Value>) {
    let _ = db::set_setting(
        &vs.conn(),
        slib::SOURCE_ID,
        key,
        value.map(|v| v.to_string()).as_deref(),
    );
}

/// Forgets the session and what the last import reached, so another account starts from scratch.
fn forget(st: &StremioImportState, vs: &MediaState) {
    vs.secrets.set(KEY_AUTH, None);
    for key in [SETTING_EMAIL, SETTING_MTIME, SETTING_AT] {
        put_setting(vs, key, None);
    }
    st.set_connected(false);
}

// MARK: HTTP

struct NetHttp(Arc<Net>);

fn transport(e: &NetError) -> Transport {
    let text = e.to_string().to_lowercase();
    if text.contains("dns") || text.contains("unreachable") || text.contains("offline") {
        Transport::Offline
    } else {
        Transport::Failed
    }
}

impl NetHttp {
    fn send(&self, mut request: Request) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
        let net = self.0.clone();
        request.timeout = Some(Duration::from_secs(30));
        Box::pin(async move {
            net.send(request)
                .await
                .map(|r| (r.status, r.body.to_vec()))
                .map_err(|e| transport(&e))
        })
    }
}

impl AccountHttp for NetHttp {
    fn get(&self, url: &str) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
        self.send(Request::get(url).header("Accept", "application/json"))
    }

    fn post_json(&self, url: &str, body: Vec<u8>) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
        let mut request = Request::get(url)
            .header("Accept", "application/json")
            .header("Content-Type", "application/json");
        request.method = "POST".into();
        request.body = Some(body);
        self.send(request)
    }
}

// MARK: flow

fn fail<R: Runtime>(st: &StremioImportState, app: &AppHandle<R>, vs: &MediaState, e: &AccountError) {
    let again = *e == AccountError::SessionEnded;
    let message = e.to_string();
    st.update(app, vs, |s| {
        s.phase = "failed".into();
        s.error = Some(message);
        s.sign_in_again = again;
    });
}

fn count(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

/// Reads the library once (all of it the first time, then what changed) and the add-ons, and fills the preview.
async fn read<R: Runtime>(
    st: &StremioImportState,
    app: &AppHandle<R>,
    vs: &Arc<MediaState>,
    api: &Arc<dyn StremioAccountApi>,
    key: &str,
    email: &str,
) -> Result<(), AccountError> {
    let items = api
        .library_items(key.to_string(), setting_i64(vs, SETTING_MTIME))
        .await?;
    let collection = api.addon_collection(key.to_string()).await.ok();
    let summary = import::Summary::new(items.iter().map(|i| &i.item));
    let episodes: usize = items
        .iter()
        .filter_map(|i| i.item.entry()?.watched_field.as_deref())
        .filter_map(import::watched_count)
        .sum();
    let addons = collection
        .as_ref()
        .map(|c| import::addons(c, &installed(vs)).add.len())
        .unwrap_or(0);
    let preview = ImportPreviewStats {
        email: email.to_string(),
        movies: count(summary.kind(Kind::Movie)),
        shows: count(summary.kind(Kind::Series)),
        anime: count(summary.kind(Kind::Anime)),
        in_progress: count(summary.in_progress),
        episodes_watched: count(episodes),
        cant_place: count(summary.cant_place()),
        library_count: count(summary.library),
        addons: count(addons),
    };
    {
        let mut inner = st.lock();
        inner.fetched = items;
        inner.collection = collection;
    }
    st.update(app, vs, |s| {
        s.preview = preview;
        s.phase = "preview".into();
    });
    Ok(())
}

fn installed(vs: &MediaState) -> Vec<import::InstalledAddon> {
    vs.addons()
        .into_iter()
        .map(|a| import::InstalledAddon {
            url: a.manifest_url,
            manifest_id: a.manifest.id,
        })
        .collect()
}

fn start_linking<R: Runtime>(st: &Arc<StremioImportState>, app: &AppHandle<R>, vs: &Arc<MediaState>) {
    let (st2, app2, vs2) = (st.clone(), app.clone(), vs.clone());
    let task = tauri::async_runtime::spawn(async move {
        let api = (st2.api)();
        let run = async {
            let link = api.create_link().await?;
            let qr = yorin_account::qr::qr_svg(&link.link).ok();
            st2.update(&app2, &vs2, |s| {
                *s = ImportSnapshot {
                    phase: "linking".into(),
                    code: Some(link.code.clone()),
                    link: Some(link.link.clone()),
                    qr_svg: qr,
                    ..Default::default()
                };
            });
            let key = import::wait_for_key(
                &*api,
                &link.code,
                import::account::POLL_INTERVAL,
                import::account::POLL_TIMEOUT,
            )
            .await?;
            let email = api.email(key.clone()).await.unwrap_or_default();
            vs2.secrets.set(KEY_AUTH, Some(&key));
            put_setting(&vs2, SETTING_EMAIL, Some(json!(email)));
            st2.set_connected(true);
            st2.update(&app2, &vs2, |s| {
                *s = ImportSnapshot {
                    phase: "loading".into(),
                    ..Default::default()
                }
            });
            read(&st2, &app2, &vs2, &api, &key, &email).await
        };
        if let Err(e) = run.await {
            fail(&st2, &app2, &vs2, &e);
        }
    });
    st.set_task(task);
}

fn load_preview<R: Runtime>(st: &Arc<StremioImportState>, app: &AppHandle<R>, vs: &Arc<MediaState>) {
    let Some(key) = vs.secrets.get(KEY_AUTH) else {
        return start_linking(st, app, vs);
    };
    st.update(app, vs, |s| {
        *s = ImportSnapshot {
            phase: "loading".into(),
            ..Default::default()
        }
    });
    let (st2, app2, vs2) = (st.clone(), app.clone(), vs.clone());
    let task = tauri::async_runtime::spawn(async move {
        let api = (st2.api)();
        let mut email = setting_text(&vs2, SETTING_EMAIL).unwrap_or_default();
        if email.is_empty() {
            email = api.email(key.clone()).await.unwrap_or_default();
        }
        if let Err(e) = read(&st2, &app2, &vs2, &api, &key, &email).await {
            fail(&st2, &app2, &vs2, &e);
        }
    });
    st.set_task(task);
}

// MARK: commands

type Ss<'a> = State<'a, Arc<StremioImportState>>;
type Ms<'a> = State<'a, Arc<MediaState>>;

#[tauri::command]
#[specta::specta]
pub async fn stremio_import_snapshot(st: Ss<'_>, vs: Ms<'_>) -> Result<ImportSnapshot, AppError> {
    Ok(st.snapshot(&vs))
}

/// The settings row: sign in when there is no session, else read the library again.
#[tauri::command]
#[specta::specta]
pub async fn stremio_import_begin<R: Runtime>(app: AppHandle<R>, st: Ss<'_>, vs: Ms<'_>) -> Result<(), AppError> {
    if st.phase() == "importing" {
        return Ok(());
    }
    if vs.secrets.get(KEY_AUTH).is_some() {
        load_preview(&st, &app, &vs);
    } else {
        start_linking(&st, &app, &vs);
    }
    Ok(())
}

/// "Sign in again" after the session ended starts over from the code; "Try again" reads once more.
#[tauri::command]
#[specta::specta]
pub async fn stremio_import_retry<R: Runtime>(app: AppHandle<R>, st: Ss<'_>, vs: Ms<'_>) -> Result<(), AppError> {
    if st.snapshot(&vs).sign_in_again {
        forget(&st, &vs);
    }
    stremio_import_begin(app, st, vs).await
}

/// Closes the dialog; an import goes on in the background.
#[tauri::command]
#[specta::specta]
pub async fn stremio_import_close<R: Runtime>(app: AppHandle<R>, st: Ss<'_>, vs: Ms<'_>) -> Result<(), AppError> {
    if st.phase() == "importing" {
        return Ok(());
    }
    st.abort();
    {
        let mut inner = st.lock();
        inner.fetched.clear();
        inner.collection = None;
    }
    st.update(&app, &vs, |s| *s = ImportSnapshot::default());
    Ok(())
}

/// Stops an import (what was done stays) or leaves the link and preview steps.
#[tauri::command]
#[specta::specta]
pub async fn stremio_import_cancel<R: Runtime>(app: AppHandle<R>, st: Ss<'_>, vs: Ms<'_>) -> Result<(), AppError> {
    st.abort();
    if st.phase() == "importing" {
        st.update(&app, &vs, |s| s.phase = "finished".into());
        return Ok(());
    }
    stremio_import_close(app, st, vs).await
}

/// Ends the session on Stremio and deletes the key. What was imported stays.
#[tauri::command]
#[specta::specta]
pub async fn stremio_import_disconnect<R: Runtime>(app: AppHandle<R>, st: Ss<'_>, vs: Ms<'_>) -> Result<(), AppError> {
    st.abort();
    let key = vs.secrets.get(KEY_AUTH);
    forget(&st, &vs);
    {
        let mut inner = st.lock();
        inner.fetched.clear();
        inner.collection = None;
    }
    st.update(&app, &vs, |s| *s = ImportSnapshot::default());
    if let Some(key) = key {
        let api = (st.api)();
        tauri::async_runtime::spawn(async move { api.logout(key).await });
    }
    Ok(())
}

#[tauri::command]
#[specta::specta]
pub async fn stremio_import_start<R: Runtime>(
    app: AppHandle<R>,
    st: Ss<'_>,
    vs: Ms<'_>,
    choices: ImportChoices,
) -> Result<(), AppError> {
    let (items, collection) = {
        let inner = st.lock();
        if inner.snapshot.phase != "preview" {
            return Ok(());
        }
        (inner.fetched.clone(), inner.collection.clone())
    };
    let options = Options {
        library: choices.library,
        progress: choices.progress,
    };
    let total = count(items.len());
    st.update(&app, &vs, |s| {
        s.phase = "importing".into();
        s.done = 0;
        s.total = total;
        s.current = String::new();
        s.result = ImportResultStats::default();
    });
    let (st2, app2, vs2) = (st.inner().clone(), app.clone(), vs.inner().clone());
    let task = tauri::async_runtime::spawn(async move {
        run(&st2, &app2, &vs2, items, collection, options, choices.addons).await;
    });
    st.set_task(task);
    Ok(())
}

// MARK: import

#[derive(Default)]
struct Counts {
    added: u32,
    already_there: u32,
    episodes: u32,
    resumes: u32,
}

async fn run<R: Runtime>(
    st: &Arc<StremioImportState>,
    app: &AppHandle<R>,
    vs: &Arc<MediaState>,
    items: Vec<FetchedItem>,
    collection: Option<Value>,
    options: Options,
    with_addons: bool,
) {
    let worker = Arc::new(Worker {
        vs: vs.clone(),
        options,
        unmapped: Mutex::new(vec![]),
    });
    let mut totals = Counts::default();
    if options.library || options.progress {
        let total = items.len();
        let mut done = 0;
        let mut runs = stream::iter(items.iter().cloned().map(|item| {
            let worker = worker.clone();
            async move {
                let name = item.name.clone().unwrap_or_default();
                (name, worker.apply(&item).await)
            }
        }))
        .buffer_unordered(PARALLEL);
        while let Some((name, counts)) = runs.next().await {
            done += 1;
            totals.added += counts.added;
            totals.already_there += counts.already_there;
            totals.episodes += counts.episodes;
            totals.resumes += counts.resumes;
            st.update(app, vs, |s| {
                s.done = count(done.min(total));
                s.current = name;
            });
        }
    }
    let mut addons_added = 0;
    let mut addons_skipped = 0;
    if let Some(collection) = collection.filter(|_| with_addons) {
        st.update(app, vs, |s| s.current = "Add-ons".into());
        let plan = import::addons(&collection, &installed(vs));
        addons_added = worker.install(&plan, &collection);
        addons_skipped = plan.skip.len() + (plan.add.len() - addons_added);
    }
    let mut skipped: Vec<String> = items
        .iter()
        .filter(|i| {
            matches!(
                i.item,
                Item::Skipped(
                    import::SkipReason::UnknownId | import::SkipReason::UnsupportedType | import::SkipReason::Malformed
                )
            )
        })
        .map(|i| i.name.clone().unwrap_or_else(|| "Unknown title".into()))
        .collect();
    skipped.extend(
        worker
            .unmapped
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .iter()
            .cloned(),
    );
    let mark = import::watermark(
        setting_i64(vs, SETTING_MTIME),
        &items.iter().filter_map(|i| i.mtime).collect::<Vec<_>>(),
    );
    put_setting(vs, SETTING_MTIME, mark.map(|m| json!(m)));
    put_setting(vs, SETTING_AT, Some(json!(yorin_db::manga::now_ms())));
    let result = ImportResultStats {
        added: totals.added,
        already_there: totals.already_there,
        episodes_watched: totals.episodes,
        resume_points: totals.resumes,
        addons_added: count(addons_added),
        addons_skipped: count(addons_skipped),
        skipped_titles: skipped,
    };
    st.update(app, vs, |s| {
        s.result = result;
        s.phase = "finished".into();
        s.current = String::new();
    });
    let _ = app.emit(media::EVENT_MEDIA_CHANGED, ());
    crate::account::nudge(app);
}

/// Writes Stremio items into the media tables, as the tracker import does: `series/tt…` and `movie/tt…` items
/// (episodes from the add-ons' video list when progress is imported), `kitsu:` ids as AniList-backed anime through
/// ani.zip's Kitsu mapping, add-ons through the pasted-link path. One bad item never stops the run.
struct Worker {
    vs: Arc<MediaState>,
    options: Options,
    /// Anime whose Kitsu id maps to nothing Yorin can use.
    unmapped: Mutex<Vec<String>>,
}

impl Worker {
    async fn apply(&self, fetched: &FetchedItem) -> Counts {
        let Some(entry) = fetched.item.entry() else {
            return Counts::default();
        };
        // History-only titles (Continue watching) are not in the library: only their progress comes over.
        let in_library = matches!(fetched.item, Item::Library(_));
        let result = if entry.kind == Kind::Anime {
            self.anime(entry, in_library).await
        } else {
            self.title(entry, in_library).await
        };
        // One bad item never stops the import.
        result.unwrap_or_default()
    }

    // MARK: movies and shows

    async fn meta(&self, kind: &str, id: &str) -> Option<Meta> {
        let addons = self.vs.addons();
        for addon in addons::answering(&addons, "meta", kind, Some(id)) {
            if let Ok(Some(meta)) = self.vs.stremio.meta(&addon.manifest_url, kind, id).await {
                return Some(meta);
            }
        }
        None
    }

    async fn title(&self, entry: &import::Entry, in_library: bool) -> Result<Counts, AppError> {
        let (Some(url), Some(imdb)) = (entry.stremio_url.clone(), entry.imdb_id.clone()) else {
            return Ok(Counts::default());
        };
        let existing = {
            let conn = self.vs.conn();
            match db::media_by_url(&conn, slib::SOURCE_ID, &url)? {
                Some(row) => Some(row),
                None => db::media_by_external(&conn, "imdb", &imdb)?,
            }
        };
        let wants_progress = self.options.progress
            && (entry.watched == Some(true) || entry.watched_field.is_some() || entry.resume.is_some());
        let meta = if wants_progress {
            self.meta(&entry.stremio_type, &imdb).await
        } else {
            None
        };
        let videos = meta.as_ref().map(videos_of).unwrap_or_default();
        let watched_ids = entry
            .watched_field
            .as_deref()
            .and_then(|f| import::decode_watched(f, &videos))
            .unwrap_or_default();
        let local = match &existing {
            Some(row) => Some(self.local_state(row)?),
            None => None,
        };
        let imported = Imported {
            in_library,
            watched: entry.watched,
            watched_video_ids: watched_ids.into_iter().collect(),
            resume: entry.resume.clone(),
            last_watched: entry.last_watched,
            mtime: entry.mtime,
        };
        let merged = import::merge(local.as_ref(), &imported, None, self.options);
        let mut counts = Counts::default();
        let (Action::Added | Action::Updated, Some(target)) = (merged.action, merged.result) else {
            if merged.action == Action::AlreadyThere {
                counts.already_there = 1;
            }
            return Ok(counts);
        };
        let kind = if entry.stremio_type == "movie" {
            MediaKind::Movie
        } else {
            MediaKind::Tv
        };
        let row = match existing {
            Some(row) => row,
            None => {
                let conn = self.vs.conn();
                let row = db::upsert(
                    &conn,
                    slib::SOURCE_ID,
                    &url,
                    kind,
                    &entry.title,
                    entry.poster.as_deref(),
                )?;
                db::set_external_id(&conn, row.id, "imdb", &imdb)?;
                row
            }
        };
        let has_progress = target.watched || !target.watched_video_ids.is_empty() || target.resume.is_some();
        if !row.initialized && (target.in_library || has_progress) {
            // Fills the details and the episode list from the add-ons; the title stays as it is when none answers.
            let _ = media::refresh_media(&self.vs, row.id).await;
        }
        if has_progress {
            self.ensure_episodes(row.id, meta.as_ref());
        }
        if target.in_library && !row.favorite {
            // No category for new titles; one a title already has is kept.
            let conn = self.vs.conn();
            let categories: Vec<i64> = db::category_ids(&conn, row.id)?.into_iter().map(i64::from).collect();
            db::set_favorite(&conn, row.id, true, &categories)?;
        }
        let (episodes, resumes) = self.apply_progress(&target, local.as_ref(), row.id, &entry.stremio_type)?;
        counts.episodes = episodes;
        counts.resumes = resumes;
        if merged.action == Action::Added {
            counts.added = u32::from(in_library);
        } else {
            counts.already_there = 1;
        }
        Ok(counts)
    }

    /// The episode list is there for progress to land on: from the refresh, else straight from the meta.
    fn ensure_episodes(&self, id: i64, meta: Option<&Meta>) {
        let mut conn = self.vs.conn();
        if db::episodes(&conn, id).map(|e| !e.is_empty()).unwrap_or(false) {
            return;
        }
        let Some(meta) = meta else { return };
        let episodes: Vec<db::NetworkEpisode> = slib::episodes(meta)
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
        let _ = db::sync_episodes(&mut conn, id, &episodes);
    }

    /// Marks what is newly watched and saves the resume point; returns how many episodes and resume points.
    fn apply_progress(
        &self,
        target: &Local,
        local: Option<&Local>,
        media_id: i64,
        stremio_type: &str,
    ) -> Result<(u32, u32), AppError> {
        let conn = self.vs.conn();
        let episodes = db::episodes(&conn, media_id)?;
        let find = |video_id: &str| {
            let url = Ref::new(stremio_type, video_id).url();
            episodes.iter().find(|e| e.url == url)
        };
        let mut newly: Vec<i64> = vec![];
        let known = local.map(|l| l.watched_video_ids.clone()).unwrap_or_default();
        for video_id in target.watched_video_ids.difference(&known) {
            if let Some(e) = find(video_id).filter(|e| !e.seen) {
                newly.push(i64::from(e.id));
            }
        }
        if target.watched && local.is_none_or(|l| !l.watched) && stremio_type == "movie" {
            if let Some(first) = episodes.first().filter(|e| !e.seen) {
                newly.push(i64::from(first.id));
            }
        }
        if !newly.is_empty() {
            db::set_seen(&conn, &newly, true)?;
        }
        let mut resumed = 0;
        if let Some(resume) = target
            .resume
            .as_ref()
            .filter(|r| Some(*r) != local.and_then(|l| l.resume.as_ref()))
        {
            if let Some(e) = find(&resume.video_id).filter(|e| !e.seen && !newly.contains(&i64::from(e.id))) {
                db::record_progress_at(
                    &conn,
                    i64::from(e.id),
                    resume.position_ms,
                    resume.duration_ms.unwrap_or(0),
                    false,
                    resume.last_watched.unwrap_or_else(yorin_db::manga::now_ms),
                )?;
                resumed = 1;
            }
        }
        Ok((count(newly.len()), resumed))
    }

    /// The title as Yorin has it, for the merge rules.
    fn local_state(&self, row: &MediaRow) -> Result<Local, AppError> {
        let conn = self.vs.conn();
        let categories = db::category_ids(&conn, row.id)?
            .into_iter()
            .map(|c| c.to_string())
            .collect();
        let episodes = db::episodes(&conn, row.id)?;
        let movie = row.kind == MediaKind::Movie;
        let seen: std::collections::BTreeSet<String> = episodes
            .iter()
            .filter(|e| e.seen)
            .filter_map(|e| Ref::parse(&e.url).map(|r| r.id))
            .collect();
        let started: Vec<&db::EpisodeRow> = episodes.iter().filter(|e| !e.seen && e.position_ms > 0.0).collect();
        let stamps = db::episodes_last_seen(&conn, &started.iter().map(|e| i64::from(e.id)).collect::<Vec<_>>())?;
        let stamp = |e: &db::EpisodeRow| stamps.iter().find(|(id, _)| *id == i64::from(e.id)).map(|(_, t)| *t);
        let latest = started.iter().max_by_key(|e| stamp(e).unwrap_or(0));
        Ok(Local {
            in_library: row.favorite,
            categories,
            watched: movie && !seen.is_empty(),
            watched_video_ids: if movie { Default::default() } else { seen },
            resume: latest.and_then(|e| {
                Ref::parse(&e.url).map(|r| LocalResume {
                    video_id: r.id,
                    position_ms: e.position_ms as i64,
                    duration_ms: (e.duration_ms > 0.0).then_some(e.duration_ms as i64),
                    last_watched: stamp(e),
                })
            }),
        })
    }

    // MARK: anime

    /// Kitsu anime go to the library only (no category, no progress): AniList-backed through ani.zip's mapping.
    async fn anime(&self, entry: &import::Entry, in_library: bool) -> Result<Counts, AppError> {
        let mut counts = Counts::default();
        let (true, true, Some(kitsu)) = (self.options.library, in_library, entry.kitsu_id) else {
            return Ok(counts);
        };
        let (existing, anilist_id) = self.find_anime(kitsu).await;
        let local = existing.as_ref().map(|row| Local {
            in_library: row.favorite,
            categories: vec![],
            watched: false,
            watched_video_ids: Default::default(),
            resume: None,
        });
        let imported = Imported {
            in_library: true,
            watched: None,
            watched_video_ids: Default::default(),
            resume: None,
            last_watched: None,
            mtime: entry.mtime,
        };
        match import::merge(local.as_ref(), &imported, None, self.options).action {
            Action::AlreadyThere | Action::Updated => {
                counts.already_there = 1;
                if let Some(row) = existing.filter(|r| !r.favorite) {
                    let conn = self.vs.conn();
                    let categories: Vec<i64> = db::category_ids(&conn, row.id)?.into_iter().map(i64::from).collect();
                    db::set_favorite(&conn, row.id, true, &categories)?;
                }
            }
            Action::Added => match anilist_id {
                Some(aid) => {
                    let id = {
                        let conn = self.vs.conn();
                        let row = db::upsert(
                            &conn,
                            anilist::SOURCE_ID,
                            &anilist::url(aid),
                            MediaKind::Anime,
                            &entry.title,
                            entry.poster.as_deref(),
                        )?;
                        db::set_external_id(&conn, row.id, "anilist", &aid.to_string())?;
                        db::set_external_id(&conn, row.id, "kitsu", &kitsu.to_string())?;
                        if !row.favorite {
                            db::set_favorite(&conn, row.id, true, &[])?;
                        }
                        row.id
                    };
                    let _ = media::refresh_media(&self.vs, id).await;
                    counts.added = 1;
                }
                None => self
                    .unmapped
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .push(entry.title.clone()),
            },
            _ => {}
        }
        Ok(counts)
    }

    /// The anime already stored for a Kitsu id (directly, or through its AniList id from ani.zip's mapping), and
    /// the AniList id when there is one.
    async fn find_anime(&self, kitsu: i64) -> (Option<MediaRow>, Option<i64>) {
        {
            let conn = self.vs.conn();
            if let Ok(Some(row)) = db::media_by_external(&conn, "kitsu", &kitsu.to_string()) {
                return (Some(row), None);
            }
        }
        let mut request = Request::get(format!("https://api.ani.zip/mappings?kitsu_id={kitsu}"));
        request.timeout = Some(Duration::from_secs(10));
        let body = match self.vs.net.send(request).await {
            Ok(r) if r.status == 200 => r.body.to_vec(),
            _ => return (None, None),
        };
        let aid = serde_json::from_slice::<Value>(&body)
            .ok()
            .and_then(|v| match &v["mappings"]["anilist_id"] {
                Value::Number(n) => n.as_i64(),
                Value::String(s) => s.trim().parse().ok(),
                _ => None,
            });
        let Some(aid) = aid else { return (None, None) };
        let conn = self.vs.conn();
        let existing = db::media_by_external(&conn, "anilist", &aid.to_string())
            .ok()
            .flatten()
            .or_else(|| {
                db::media_by_url(&conn, anilist::SOURCE_ID, &anilist::url(aid))
                    .ok()
                    .flatten()
            });
        (existing, Some(aid))
    }

    // MARK: add-ons

    /// Adds the plan's add-ons like pasted manifest links (configured URLs go to the secret store); returns how
    /// many went in.
    fn install(&self, plan: &import::AddonPlan, collection: &Value) -> usize {
        let list = collection["addons"].as_array().cloned().unwrap_or_default();
        let mut added = 0;
        for addon in &plan.add {
            let manifest = list
                .iter()
                .find(|a| a["transportUrl"].as_str() == Some(addon.url.as_str()))
                .map(|a| &a["manifest"])
                .and_then(|m| Manifest::parse_str(&m.to_string()));
            let Some(manifest) = manifest else { continue };
            if media::install_addon(&self.vs, &addon.url, &manifest).is_ok() {
                added += 1;
            }
        }
        added
    }
}

/// A meta's video list as the watched bitfield's rules read it.
fn videos_of(meta: &Meta) -> Vec<import::Video> {
    meta.videos
        .iter()
        .map(|v| import::Video {
            id: v.id.clone(),
            season: v.season,
            episode: v.episode,
            released: v
                .released_ms
                .and_then(chrono::DateTime::from_timestamp_millis)
                .map(|d| d.format("%Y-%m-%dT%H:%M:%S%.3fZ").to_string()),
        })
        .collect()
}

/// A debug-only Stremio: no network, no account. `YORIN_STREMIO_FAKE=1 just desktop-dev` walks the whole flow
/// (a code that confirms itself after a few polls, the fixtures' synthetic library and add-ons).
#[cfg(debug_assertions)]
mod fake {
    use std::sync::atomic::{AtomicUsize, Ordering};

    use super::*;

    const LIBRARY: &str = include_str!("../../../../../contracts/fixtures/stremio-import/library-items.json");
    const ADDONS: &str = include_str!("../../../../../contracts/fixtures/stremio-import/addons.json");

    #[derive(Default)]
    pub struct FakeApi {
        polls: AtomicUsize,
    }

    impl StremioAccountApi for FakeApi {
        fn create_link(&self) -> BoxFuture<Result<import::LinkCode, AccountError>> {
            Box::pin(async {
                Ok(import::LinkCode {
                    code: "4HO4".into(),
                    link: "https://link.stremio.com/?code=4HO4".into(),
                })
            })
        }

        fn read_link(&self, _code: String) -> BoxFuture<Result<Option<String>, AccountError>> {
            let n = self.polls.fetch_add(1, Ordering::Relaxed);
            Box::pin(async move { Ok((n >= 2).then(|| "fake-session-key".to_string())) })
        }

        fn email(&self, _key: String) -> BoxFuture<Result<String, AccountError>> {
            Box::pin(async { Ok("you@example.com".to_string()) })
        }

        fn library_items(
            &self,
            _key: String,
            _since: Option<i64>,
        ) -> BoxFuture<Result<Vec<FetchedItem>, AccountError>> {
            Box::pin(async {
                let fixture: Value = serde_json::from_str(LIBRARY).unwrap_or_default();
                Ok(fixture["cases"]
                    .as_array()
                    .cloned()
                    .unwrap_or_default()
                    .iter()
                    .map(|c| FetchedItem {
                        item: import::classify(&c["item"]),
                        name: c["item"]["name"].as_str().map(str::to_string),
                        mtime: None,
                    })
                    .collect())
            })
        }

        fn addon_collection(&self, _key: String) -> BoxFuture<Result<Value, AccountError>> {
            Box::pin(async {
                let fixture: Value = serde_json::from_str(ADDONS).unwrap_or_default();
                Ok(fixture["cases"][0]["collection"].clone())
            })
        }

        fn logout(&self, _key: String) -> BoxFuture<()> {
            Box::pin(async {})
        }
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use serde_json::json;

    use super::*;

    #[derive(Default)]
    struct MemSecrets(Mutex<HashMap<String, String>>);

    impl super::super::Secrets for MemSecrets {
        fn get(&self, account: &str) -> Option<String> {
            self.0.lock().unwrap().get(account).cloned()
        }
        fn set(&self, account: &str, value: Option<&str>) {
            let mut m = self.0.lock().unwrap();
            match value {
                Some(v) => m.insert(account.into(), v.into()),
                None => m.remove(account),
            };
        }
    }

    fn state(name: &str) -> Arc<MediaState> {
        let db: crate::manga::Db = Arc::new(Mutex::new(yorin_db::open_in_memory().unwrap()));
        let dir = std::env::temp_dir().join(format!("yorin-stremio-import-{name}-{}", std::process::id()));
        let net = Arc::new(Net::new(Arc::new(yorin_net::Jar::in_memory())).unwrap());
        let mut state = MediaState::new(db, net, dir.clone(), dir.join("cache"));
        state.secrets = Arc::new(MemSecrets::default());
        Arc::new(state)
    }

    fn item(value: Value) -> FetchedItem {
        FetchedItem {
            name: value["name"].as_str().map(str::to_string),
            mtime: None,
            item: import::classify(&value),
        }
    }

    fn library_item(id: &str, kind: &str, removed: bool, state: Value) -> FetchedItem {
        item(json!({
            "_id": id, "name": format!("Example {id}"), "type": kind, "removed": removed, "temp": removed,
            "_ctime": "2026-03-01T10:00:00.000Z", "_mtime": "2026-03-05T21:30:00.000Z", "state": state,
        }))
    }

    /// A stored title with its episode list and details, as a refresh from an add-on leaves it.
    fn seed(vs: &MediaState, kind: MediaKind, url: &str, episodes: &[&str]) -> i64 {
        let mut conn = vs.conn();
        let row = db::upsert(&conn, slib::SOURCE_ID, url, kind, "Example", None).unwrap();
        db::update_details(
            &conn,
            row.id,
            &db::NetworkMedia {
                title: "Example".into(),
                ..Default::default()
            },
        )
        .unwrap();
        let eps: Vec<db::NetworkEpisode> = episodes
            .iter()
            .enumerate()
            .map(|(i, u)| db::NetworkEpisode {
                url: (*u).into(),
                number: (i + 1) as f64,
                season: 1.0,
                ..Default::default()
            })
            .collect();
        db::sync_episodes(&mut conn, row.id, &eps).unwrap();
        row.id
    }

    #[test]
    fn items_land_in_the_media_tables_and_merge_without_loss() {
        let vs = state("merge");
        let worker = Worker {
            vs: vs.clone(),
            options: Options::default(),
            unmapped: Mutex::new(vec![]),
        };
        let movie = seed(&vs, MediaKind::Movie, "movie/tt9000101", &["movie/tt9000101"]);
        let show = seed(
            &vs,
            MediaKind::Tv,
            "series/tt9000105",
            &["series/tt9000105:1:1", "series/tt9000105:1:2", "series/tt9000105:1:3"],
        );
        // A show the user already keeps in a category, one episode watched here.
        let kept = seed(
            &vs,
            MediaKind::Tv,
            "series/tt9000106",
            &["series/tt9000106:1:1", "series/tt9000106:1:2"],
        );
        {
            let conn = vs.conn();
            let cat = db::create_category_in(&conn, "Later", None).unwrap();
            db::set_favorite(&conn, kept, true, &[i64::from(cat.id)]).unwrap();
            let eps = db::episodes(&conn, kept).unwrap();
            db::set_seen(&conn, &[i64::from(eps[0].id)], true).unwrap();
        }
        let items = [
            library_item(
                "tt9000101",
                "movie",
                false,
                json!({ "timesWatched": 1, "lastWatched": "2026-03-05T21:30:00.000Z" }),
            ),
            // Only in Continue watching: progress comes over, the title stays out of the library.
            library_item(
                "tt9000105",
                "series",
                true,
                json!({ "timeOffset": 600000, "duration": 2700000, "video_id": "tt9000105:1:3", "lastWatched": "2026-05-10T12:00:00.000Z" }),
            ),
            library_item("tt9000106", "series", false, json!({})),
            // Not stored yet and no add-on to fill it: a bare title in the library, no category.
            library_item("tt9000199", "movie", false, json!({})),
        ];
        let mut added = 0;
        let mut already = 0;
        let (mut episodes, mut resumes) = (0, 0);
        for i in &items {
            let c = tauri::async_runtime::block_on(worker.apply(i));
            added += c.added;
            already += c.already_there;
            episodes += c.episodes;
            resumes += c.resumes;
        }
        // Titles Yorin already had count as "already in library" whether progress changed or not.
        assert_eq!((added, already, episodes, resumes), (1, 3, 1, 1));
        let conn = vs.conn();
        // The movie is in the library with no category and its episode watched.
        assert!(db::media(&conn, movie).unwrap().unwrap().favorite);
        assert!(db::category_ids(&conn, movie).unwrap().is_empty());
        assert!(db::episodes(&conn, movie).unwrap()[0].seen);
        // The history-only show is not in the library; its resume point is saved with the time it had.
        assert!(!db::media(&conn, show).unwrap().unwrap().favorite);
        let eps = db::episodes(&conn, show).unwrap();
        assert_eq!(eps[2].position_ms, 600_000.0);
        assert!(!eps[2].seen);
        let stamps = db::episodes_last_seen(&conn, &[i64::from(eps[2].id)]).unwrap();
        assert_eq!(stamps[0].1, 1_778_414_400_000);
        // The kept show stays where it was, with its watched episode.
        assert!(db::media(&conn, kept).unwrap().unwrap().favorite);
        assert_eq!(db::category_ids(&conn, kept).unwrap().len(), 1);
        assert!(db::episodes(&conn, kept).unwrap()[0].seen);
        let fresh = db::media_by_url(&conn, slib::SOURCE_ID, "movie/tt9000199")
            .unwrap()
            .unwrap();
        assert!(fresh.favorite && db::category_ids(&conn, fresh.id).unwrap().is_empty());
        assert_eq!(
            db::media_by_external(&conn, "imdb", "tt9000199").unwrap().map(|m| m.id),
            Some(fresh.id)
        );
        // Importing the same items again changes nothing and counts nothing new.
        drop(conn);
        let again: u32 = items
            .iter()
            .map(|i| tauri::async_runtime::block_on(worker.apply(i)))
            .map(|c| c.added + c.episodes + c.resumes)
            .sum();
        assert_eq!(again, 0);
    }

    #[test]
    fn a_resume_point_older_than_the_local_one_is_not_taken() {
        let vs = state("resume");
        let worker = Worker {
            vs: vs.clone(),
            options: Options::default(),
            unmapped: Mutex::new(vec![]),
        };
        let show = seed(
            &vs,
            MediaKind::Tv,
            "series/tt9000107",
            &["series/tt9000107:1:1", "series/tt9000107:1:2"],
        );
        {
            let conn = vs.conn();
            let eps = db::episodes(&conn, show).unwrap();
            db::record_progress_at(&conn, i64::from(eps[1].id), 90_000, 2_700_000, false, 1_800_000_000_000).unwrap();
        }
        let old = library_item(
            "tt9000107",
            "series",
            false,
            json!({ "timeOffset": 600000, "video_id": "tt9000107:1:1", "lastWatched": "2026-05-10T12:00:00.000Z" }),
        );
        let c = tauri::async_runtime::block_on(worker.apply(&old));
        assert_eq!(c.resumes, 0);
        let conn = vs.conn();
        let eps = db::episodes(&conn, show).unwrap();
        assert_eq!((eps[0].position_ms, eps[1].position_ms), (0.0, 90_000.0));
    }

    #[test]
    fn add_ons_go_in_like_pasted_links_and_configured_urls_to_the_secret_store() {
        let vs = state("addons");
        let worker = Worker {
            vs: vs.clone(),
            options: Options::default(),
            unmapped: Mutex::new(vec![]),
        };
        let manifest = |id: &str| json!({ "id": id, "version": "1.0.0", "name": id, "resources": ["stream"], "types": ["movie"], "catalogs": [] });
        let collection = json!({ "addons": [
            { "transportUrl": "https://catalog.example.org/manifest.json", "manifest": manifest("org.example.catalog"), "flags": {} },
            { "transportUrl": "https://debrid.example.org/eyJrZXkiOiJleGFtcGxlLWtleS0wMDAwMDAwMDAwIn0/manifest.json",
              "manifest": manifest("org.example.debrid"), "flags": {} },
            { "transportUrl": "https://cinemeta.example.org/manifest.json", "manifest": manifest(import::CINEMETA_ID), "flags": {} },
        ] });
        let plan = import::addons(&collection, &installed(&vs));
        assert_eq!((plan.add.len(), plan.skip.len()), (2, 1));
        assert_eq!(worker.install(&plan, &collection), 2);
        let rows = db::addons(&vs.conn()).unwrap();
        assert_eq!(rows.len(), 2);
        let secret = rows
            .iter()
            .find(|r| addons::is_placeholder(&r.transport_url))
            .expect("a placeholder row");
        assert!(!secret.transport_url.contains("eyJrZXki"));
        assert!(vs
            .secrets
            .get(&format!("stremio/{}", secret.transport_url))
            .is_some_and(|u| u.contains("eyJrZXki")));
        // Running it again finds both installed.
        assert_eq!(import::addons(&collection, &installed(&vs)).add.len(), 0);
    }
}
