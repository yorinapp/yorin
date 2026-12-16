//! "Continue on" (docs/continue-on.md): this device publishes what it plays or reads, shows what the account's other
//! devices play or read, and resumes it here at the same position.
//!
//! - **Publishing** (signed in, account switch on, "Share what I'm playing" on): the player's progress reports and the
//!   reader's page saves become one small record, written through the `now_playing_set` RPC. Video publishes on play,
//!   pause, seek, episode change and close, with a 60 s heartbeat while playing; reading on opening a chapter, closing
//!   the reader and (debounced to 15 s) page changes; the last unit of a title publishes `finished`. Every failure is
//!   silent: the app never waits on this.
//! - **Receiving** (window focused): the rows are read at start and on every focus, a Realtime socket pushes changes
//!   (`yorin_account::realtime`), and a 30 s poll covers a socket that is down. Rows and device names go through
//!   `continue_on_pick` with this device's own progress and the dismissed set; the UI gets `continue-on-changed` and
//!   asks `continue_on_cards`.
//! - **Opening** a card writes the record's position into the local chapter or episode and returns where to go.
//!
//! Tokens only travel in requests and socket messages; nothing here logs them.

use std::{
    collections::{HashMap, HashSet},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

use futures_util::{SinkExt, StreamExt};
use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, Runtime, State};
use tokio::sync::{watch, Notify};
use tokio_tungstenite::tungstenite::Message;
use yorin_account::{
    continue_on::{continue_on_pick, Dismissal, NowPlayingKind, NowPlayingOrigin, NowPlayingRecord, NowPlayingState},
    keys,
    now_playing::{self, NowPlayingData, Resolved, Row, Unit},
    realtime::{self, Incoming},
    store, time,
};

use crate::{
    account::{self, AccountService},
    commands::AppError,
    manga::MangaState,
    media::MediaState,
    prefs::Prefs,
    sync::ContinueHint,
};

pub const EVENT: &str = "continue-on-changed";
/// Polling while the socket is down.
const POLL: Duration = Duration::from_secs(30);
/// A playing record is rewritten this often so receivers know it is alive.
const HEARTBEAT: Duration = Duration::from_secs(60);
/// Page changes are written at most this often.
const PAGE_DEBOUNCE: Duration = Duration::from_secs(15);
/// Seeks (a drag makes many) settle for this long.
const SEEK_DEBOUNCE: Duration = Duration::from_secs(2);

#[derive(Clone)]
struct Snapshot {
    unit: Unit,
    position: i64,
    length: i64,
    state: NowPlayingState,
}

#[derive(Default)]
struct Publisher {
    pending: Option<(Snapshot, Instant)>,
    timer: bool,
    /// The newest snapshot handed in, for closing the reader.
    last: Option<Snapshot>,
    last_published: Option<Instant>,
}

pub struct ContinueOn {
    svc: Arc<AccountService>,
    rows: Mutex<HashMap<String, Row>>,
    names: Mutex<HashMap<String, String>>,
    publisher: Mutex<Publisher>,
    /// One request at a time so records land in order.
    wire: tokio::sync::Mutex<()>,
    /// The window is in front.
    active: watch::Sender<bool>,
    refresh: Notify,
    /// The socket is joined (polling pauses).
    joined: AtomicBool,
}

fn co<R: Runtime>(app: &AppHandle<R>) -> Option<Arc<ContinueOn>> {
    app.try_state::<Arc<ContinueOn>>().map(|s| s.inner().clone())
}

fn lock<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

/// Signed in, the account switch on, and a backend in this build.
fn eligible<R: Runtime>(app: &AppHandle<R>, co: &ContinueOn) -> bool {
    co.svc.available && account::enabled(app) && co.svc.signed_in().is_some()
}

/// Receiving (rows, socket, polling, cards, hint): eligible, and "Show what my other devices are playing" on.
fn receiving<R: Runtime>(app: &AppHandle<R>, co: &ContinueOn) -> bool {
    receives(eligible(app, co), showing(app))
}

/// The gate itself: showing is independent of sharing.
fn receives(eligible: bool, show: bool) -> bool {
    eligible && show
}

fn showing<R: Runtime>(app: &AppHandle<R>) -> bool {
    app.state::<Arc<Prefs>>().get().account.continue_on_show
}

fn sharing<R: Runtime>(app: &AppHandle<R>) -> bool {
    app.state::<Arc<Prefs>>().get().account.share_now_playing
}

/// Server clock minus this clock (from the last sync).
fn offset(co: &ContinueOn) -> i64 {
    let conn = lock(&co.svc.db);
    store::meta_i64(&conn, store::META_OFFSET).unwrap_or(0)
}

fn changed<R: Runtime>(app: &AppHandle<R>) {
    let _ = app.emit(EVENT, ());
}

pub fn start<R: Runtime>(app: &AppHandle<R>, svc: Arc<AccountService>) {
    let (active, _) = watch::channel(true);
    let state = Arc::new(ContinueOn {
        svc,
        rows: Mutex::new(HashMap::new()),
        names: Mutex::new(HashMap::new()),
        publisher: Mutex::new(Publisher::default()),
        wire: tokio::sync::Mutex::new(()),
        active,
        refresh: Notify::new(),
        joined: AtomicBool::new(false),
    });
    app.manage(state.clone());
    let app = app.clone();
    tauri::async_runtime::spawn(run(app.clone(), state.clone()));
    tauri::async_runtime::spawn(poll(app.clone(), state.clone()));
    tauri::async_runtime::spawn(async move {
        loop {
            state.refresh.notified().await;
            if receiving(&app, &state) {
                read_rows(&app, &state).await;
            }
        }
    });
}

/// The window came to the front (or left it): reads the rows now, and the socket follows.
pub fn focus<R: Runtime>(app: &AppHandle<R>, focused: bool) {
    let Some(co) = co(app) else { return };
    co.active.send_replace(focused);
    if focused {
        co.refresh.notify_one();
    }
}

// ── receiving ───────────────────────────────────────────────────────────────────────────────

async fn read_rows<R: Runtime>(app: &AppHandle<R>, co: &ContinueOn) {
    let Ok((token, _)) = co.svc.token().await else { return };
    let rows = co.svc.client.now_playing_rows(&token).await;
    let devices = co.svc.client.devices(&token).await;
    if let Ok(devices) = devices {
        *lock(&co.names) = devices.into_iter().map(|d| (d.id.to_lowercase(), d.name)).collect();
    }
    if let Ok(rows) = rows {
        *lock(&co.rows) = rows.into_iter().map(|r| (r.device_id.clone(), r)).collect();
        changed(app);
    }
}

/// Every 30 s while the window is in front and the socket is not joined.
async fn poll<R: Runtime>(app: AppHandle<R>, co: Arc<ContinueOn>) {
    loop {
        tokio::time::sleep(POLL).await;
        if *co.active.borrow() && !co.joined.load(Ordering::Relaxed) && receiving(&app, &co) {
            read_rows(&app, &co).await;
        }
    }
}

enum Ended {
    /// The window went away or the account was switched off.
    Stopped,
    /// The socket failed before it joined.
    Failed,
    /// It was joined for a while, then dropped.
    Dropped,
}

async fn run<R: Runtime>(app: AppHandle<R>, co: Arc<ContinueOn>) {
    let mut rx = co.active.subscribe();
    let mut attempt = 0u32;
    loop {
        if !(*rx.borrow() && receiving(&app, &co)) {
            attempt = 0;
            tokio::select! {
                _ = rx.changed() => {}
                _ = tokio::time::sleep(Duration::from_secs(5)) => {}
            }
            continue;
        }
        match socket(&app, &co, &mut rx).await {
            Ended::Stopped => attempt = 0,
            Ended::Dropped => {
                attempt = 0;
                tokio::time::sleep(Duration::from_millis(realtime::backoff_ms(0))).await;
            }
            Ended::Failed => {
                tokio::time::sleep(Duration::from_millis(realtime::backoff_ms(attempt))).await;
                attempt = attempt.saturating_add(1);
            }
        }
        co.joined.store(false, Ordering::Relaxed);
    }
}

/// One Realtime connection, from connect to the first reason to stop.
async fn socket<R: Runtime>(app: &AppHandle<R>, co: &Arc<ContinueOn>, rx: &mut watch::Receiver<bool>) -> Ended {
    let Some(project) = account::build_project() else {
        return Ended::Stopped;
    };
    let Some(url) = realtime::websocket_url(project.url, project.key) else {
        return Ended::Stopped;
    };
    let Ok((token, user)) = co.svc.token().await else {
        return Ended::Failed;
    };
    yorin_net::install_crypto_provider();
    let connect = tokio::time::timeout(Duration::from_secs(15), tokio_tungstenite::connect_async(url)).await;
    let Ok(Ok((mut ws, _))) = connect else {
        return Ended::Failed;
    };
    let mut reference = 1u64;
    if ws
        .send(Message::text(realtime::join(&user, &token, reference)))
        .await
        .is_err()
    {
        return Ended::Failed;
    }
    let mut beat = tokio::time::interval(Duration::from_secs(realtime::HEARTBEAT_SECS));
    beat.tick().await;
    let mut joined = false;
    let mut sent_token = token;
    loop {
        tokio::select! {
            msg = ws.next() => {
                let Some(Ok(msg)) = msg else {
                    return if joined { Ended::Dropped } else { Ended::Failed };
                };
                let text = match msg {
                    Message::Text(text) => text,
                    Message::Close(_) => return if joined { Ended::Dropped } else { Ended::Failed },
                    _ => continue,
                };
                match realtime::decode(text.as_str(), &user) {
                    Incoming::Ok if !joined => {
                        joined = true;
                        co.joined.store(true, Ordering::Relaxed);
                        // Catch up on what was published while the socket was down.
                        read_rows(app, co).await;
                    }
                    Incoming::Refused(_) if !joined => return Ended::Failed,
                    Incoming::Set { device_id, data, at } => {
                        lock(&co.rows).insert(device_id.clone(), Row { device_id: device_id.clone(), data, at });
                        if !lock(&co.names).contains_key(&device_id) {
                            co.refresh.notify_one();
                        }
                        changed(app);
                    }
                    Incoming::Clear { device_id } => {
                        lock(&co.rows).remove(&device_id);
                        changed(app);
                    }
                    Incoming::Closed => return if joined { Ended::Dropped } else { Ended::Failed },
                    _ => {}
                }
            }
            _ = beat.tick() => {
                if !receiving(app, co) { let _ = ws.close(None).await; return Ended::Stopped; }
                reference += 1;
                if ws.send(Message::text(realtime::heartbeat(reference))).await.is_err() {
                    return Ended::Dropped;
                }
                // A refreshed access token goes to the channel.
                if let Ok((fresh, _)) = co.svc.token().await {
                    if fresh != sent_token {
                        reference += 1;
                        if ws.send(Message::text(realtime::access_token(&user, &fresh, reference))).await.is_err() {
                            return Ended::Dropped;
                        }
                        sent_token = fresh;
                    }
                }
            }
            _ = rx.changed() => {
                if !(*rx.borrow() && receiving(app, co)) {
                    reference += 1;
                    let _ = ws.send(Message::text(realtime::leave(&user, reference))).await;
                    let _ = ws.close(None).await;
                    return Ended::Stopped;
                }
            }
        }
    }
}

// ── the cards ───────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ContinueCard {
    pub device_id: String,
    pub device_name: String,
    /// When that device wrote the record (server clock, ms): with `device_id` it names a card.
    pub at: f64,
    pub kind: NowPlayingKind,
    pub playing: bool,
    pub title: String,
    pub cover: Option<String>,
    /// "S1 E4", "Ch. 12".
    pub unit_label: String,
    /// Media: milliseconds, reading: the 0-based page, as of `now`.
    pub position: f64,
    /// Media: the runtime in ms, reading: the page count, 0 when unknown.
    pub length: f64,
    pub source_name: Option<String>,
    pub provider_name: Option<String>,
    /// The server's clock when this was computed (ms): the running clock continues from it.
    pub now: f64,
}

fn records(co: &ContinueOn) -> Vec<NowPlayingRecord> {
    let names = lock(&co.names).clone();
    lock(&co.rows)
        .values()
        .filter_map(|r| {
            let name = names
                .get(&r.device_id)
                .cloned()
                .unwrap_or_else(|| "Another device".into());
            now_playing::record_from_row(r, &name)
        })
        .collect()
}

fn dismissed<R: Runtime>(app: &AppHandle<R>) -> HashSet<Dismissal> {
    app.state::<Arc<Prefs>>()
        .get()
        .account
        .dismissed_now_playing
        .into_iter()
        .collect()
}

fn cards_now<R: Runtime>(app: &AppHandle<R>, co: &ContinueOn) -> Vec<(NowPlayingRecord, i64)> {
    if !receiving(app, co) {
        return vec![];
    }
    let offset = offset(co);
    let now = time::now_ms() + offset;
    let records = records(co);
    let mut local = {
        let conn = lock(&co.svc.db);
        now_playing::local_progress(&conn, &records).unwrap_or_default()
    };
    for p in &mut local {
        p.updated_at += offset;
    }
    let this = account::this_device(app).id.to_lowercase();
    continue_on_pick(&records, &this, now, &local, &dismissed(app))
        .into_iter()
        .map(|c| {
            let at = c.position(now);
            (c.record, at)
        })
        .collect()
}

/// The cards for Home: at most three, playing first, then newest.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_cards<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
) -> Result<Vec<ContinueCard>, AppError> {
    let now = (time::now_ms() + offset(&state)) as f64;
    Ok(cards_now(&app, &state)
        .into_iter()
        .map(|(r, position)| ContinueCard {
            device_id: r.device_id,
            device_name: r.device_name,
            at: r.at as f64,
            kind: r.kind,
            playing: r.state == NowPlayingState::Playing,
            title: r.title.unwrap_or_default(),
            cover: r.cover,
            unit_label: r.unit_label.unwrap_or_default(),
            position: position as f64,
            length: r.length as f64,
            source_name: r.source.map(|s| s.name),
            provider_name: r.provider.map(|s| s.name),
            now,
        })
        .collect())
}

/// Hides that device's record until it publishes a newer one.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_dismiss<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
    prefs: State<'_, Arc<Prefs>>,
    device_id: String,
    at: f64,
) -> Result<(), AppError> {
    let device_id = device_id.to_lowercase();
    // Keep only dismissals of records that still exist (a device's older ones are covered by its newest).
    let current: HashMap<String, i64> = lock(&state.rows)
        .values()
        .map(|r| {
            (
                r.device_id.clone(),
                now_playing::record_from_row(r, "").map(|x| x.at).unwrap_or(r.at),
            )
        })
        .collect();
    prefs.update(|p| {
        let list = &mut p.account.dismissed_now_playing;
        list.retain(|d| d.device_id != device_id && current.get(&d.device_id).is_some_and(|at| *at == d.at));
        list.push(Dismissal {
            device_id: device_id.clone(),
            at: at as i64,
        });
    })?;
    changed(&app);
    Ok(())
}

/// Where tapping a card goes.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum ContinueOnTarget {
    /// The reader at the record's page.
    Reader {
        #[serde(rename = "mangaId")]
        manga_id: u32,
        #[serde(rename = "chapterId")]
        chapter_id: u32,
    },
    /// The player at the record's position. `note` says which provider plays when it is not the original.
    Watch {
        #[serde(rename = "episodeId")]
        episode_id: u32,
        #[serde(rename = "mediaId")]
        media_id: u32,
        note: Option<String>,
    },
    /// The title is here, that chapter is not fetched yet.
    Manga {
        #[serde(rename = "mangaId")]
        manga_id: u32,
    },
    /// A title page of a media title here, the episode is not listed yet.
    Media {
        #[serde(rename = "mediaId")]
        media_id: u32,
        /// `anime`, `tv` or `movie`: the title page's route.
        #[serde(rename = "mediaKind")]
        media_kind: String,
        note: Option<String>,
    },
    /// Manga and novels need their source, and it isn't installed here.
    MissingSource {
        #[serde(rename = "sourceId")]
        source_id: String,
        #[serde(rename = "sourceName")]
        source_name: String,
        title: String,
        #[serde(rename = "deviceName")]
        device_name: String,
        #[serde(rename = "unitLabel")]
        unit_label: String,
        position: f64,
        novel: bool,
    },
    /// Nothing for this title here: search for it by name.
    Search { query: String, scope: String },
}

fn record_of(co: &ContinueOn, device_id: &str) -> Option<NowPlayingRecord> {
    records(co)
        .into_iter()
        .find(|r| r.device_id == device_id.to_lowercase())
}

/// Resumes a card here: writes its position into the local chapter or episode and says where to go (`resume` false:
/// only the title page).
#[tauri::command]
#[specta::specta]
pub async fn continue_on_open(
    state: State<'_, Arc<ContinueOn>>,
    manga: State<'_, Arc<MangaState>>,
    media: State<'_, Arc<MediaState>>,
    device_id: String,
    resume: bool,
) -> Result<ContinueOnTarget, AppError> {
    let Some(rec) = record_of(&state, &device_id) else {
        return Err(AppError::NotFound("That device stopped sharing".into()));
    };
    let source_id: i64 = rec.source.as_ref().and_then(|s| s.id.parse().ok()).unwrap_or(0);
    let source_name = rec.source.as_ref().map(|s| s.name.clone()).unwrap_or_default();
    let title = rec.title.clone().unwrap_or_default();
    let db = state.svc.db.clone();
    let out = match rec.kind {
        NowPlayingKind::Manga | NowPlayingKind::Novel => {
            if rec.kind == NowPlayingKind::Novel || !manga.knows_source(source_id) {
                ContinueOnTarget::MissingSource {
                    source_id: source_id.to_string(),
                    source_name,
                    title,
                    device_name: rec.device_name.clone(),
                    unit_label: rec.unit_label.clone().unwrap_or_default(),
                    position: rec.position as f64,
                    novel: rec.kind == NowPlayingKind::Novel,
                }
            } else {
                let conn = lock(&db);
                let target = now_playing::resolve(&conn, &rec).map_err(|e| AppError::Db(e.to_string()))?;
                match target {
                    Resolved::Chapter { manga_id, chapter_id } => {
                        if !resume {
                            return Ok(ContinueOnTarget::Manga {
                                manga_id: manga_id as u32,
                            });
                        }
                        now_playing::apply_position(&conn, &target, &rec).map_err(|e| AppError::Db(e.to_string()))?;
                        ContinueOnTarget::Reader {
                            manga_id: manga_id as u32,
                            chapter_id: chapter_id as u32,
                        }
                    }
                    Resolved::Title { id, .. } => ContinueOnTarget::Manga { manga_id: id as u32 },
                    _ => ContinueOnTarget::Search {
                        query: title,
                        scope: "manga".into(),
                    },
                }
            }
        }
        NowPlayingKind::Media => {
            let installed = crate::media::commands::source_installed(&media, source_id);
            // The database guard lives in this block only: `source_label` below locks the same connection, and
            // the mutex isn't reentrant, so asking for it while holding it hangs every tokio worker.
            let (mut out, from_source) = {
                let conn = lock(&db);
                let exact = now_playing::resolve(&conn, &rec).map_err(|e| AppError::Db(e.to_string()))?;
                let (target, other) = if installed && !matches!(exact, Resolved::Missing) {
                    (exact, false)
                } else {
                    match now_playing::resolve_media_elsewhere(&conn, &rec).map_err(|e| AppError::Db(e.to_string()))? {
                        Resolved::Missing => (exact, false),
                        elsewhere => (elsewhere, !installed),
                    }
                };
                // `Some(found)` when the title plays from another source; `found` is its id when known.
                let note_source = |media_id: i64| {
                    other.then(|| {
                        conn.query_row("SELECT source_id FROM media WHERE _id = ?", [media_id], |r| {
                            r.get::<_, i64>(0)
                        })
                        .ok()
                    })
                };
                match target {
                    Resolved::Episode { media_id, episode_id } if resume => {
                        now_playing::apply_position(&conn, &target, &rec).map_err(|e| AppError::Db(e.to_string()))?;
                        (
                            ContinueOnTarget::Watch {
                                episode_id: episode_id as u32,
                                media_id: media_id as u32,
                                note: None,
                            },
                            note_source(media_id),
                        )
                    }
                    Resolved::Episode { media_id: id, .. } | Resolved::Title { id, .. } => (
                        ContinueOnTarget::Media {
                            media_id: id as u32,
                            media_kind: match conn
                                .query_row("SELECT kind FROM media WHERE _id = ?", [id], |r| r.get::<_, i64>(0))
                            {
                                Ok(0) => "anime",
                                Ok(2) => "movie",
                                _ => "tv",
                            }
                            .into(),
                            note: None,
                        },
                        note_source(id),
                    ),
                    _ => (
                        ContinueOnTarget::Search {
                            query: title,
                            scope: "anime".into(),
                        },
                        None,
                    ),
                }
            };
            if let Some(found) = from_source {
                let from = found
                    .map(|id| crate::media::commands::source_label(&media, id))
                    .unwrap_or_default();
                let text = Some(format!("Playing from {from}; {source_name} isn't installed here"));
                match &mut out {
                    ContinueOnTarget::Watch { note, .. } | ContinueOnTarget::Media { note, .. } => *note = text,
                    _ => {}
                }
            }
            out
        }
    };
    Ok(out)
}

/// The title page's hint from the now-playing record of another device, in the shape of the folder-sync hint.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_hint<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
    kind: String,
    id: u32,
) -> Result<Option<ContinueHint>, AppError> {
    if !receiving(&app, &state) {
        return Ok(None);
    }
    let offset = offset(&state);
    let this = account::this_device(&app).id.to_lowercase();
    let conn = lock(&state.svc.db);
    let item = if kind == "manga" {
        conn.query_row("SELECT source, url FROM mangas WHERE _id = ?", [id], |r| {
            Ok(keys::manga_item(r.get(0)?, &r.get::<_, String>(1)?))
        })
    } else {
        conn.query_row("SELECT source_id, url FROM media WHERE _id = ?", [id], |r| {
            Ok(keys::media_item(r.get(0)?, &r.get::<_, String>(1)?))
        })
    };
    let Ok(item) = item else { return Ok(None) };
    let newest = records(&state)
        .into_iter()
        .filter(|r| r.item_key == item && r.device_id != this && r.state != NowPlayingState::Finished)
        .max_by_key(|r| r.at);
    let Some(rec) = newest else { return Ok(None) };
    let target = match now_playing::resolve(&conn, &rec).map_err(|e| AppError::Db(e.to_string()))? {
        Resolved::Chapter { chapter_id, .. } => chapter_id,
        Resolved::Episode { episode_id, .. } => episode_id,
        _ => return Ok(None),
    };
    let label = match rec.kind {
        NowPlayingKind::Media => format!("Continue at {} · {}", clock(rec.position), rec.device_name),
        _ => format!("Continue from page {} · {}", rec.position + 1, rec.device_name),
    };
    Ok(Some(ContinueHint {
        target_id: target as u32,
        name: rec.unit_label.clone().unwrap_or_default(),
        label,
        position: rec.position as f64,
        device_name: rec.device_name,
        updated_at: (rec.at - offset) as f64,
    }))
}

/// `1:12:05` / `23:41`.
fn clock(ms: i64) -> String {
    let s = (ms / 1000).max(0);
    if s >= 3600 {
        format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60)
    } else {
        format!("{}:{:02}", s / 60, s % 60)
    }
}

/// Settings › Account › "Show what my other devices are playing". Off: the cards and hint go, the socket closes
/// and polling stops; on: it subscribes and reads at once. Sharing is untouched.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_set_show<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
    prefs: State<'_, Arc<Prefs>>,
    enabled: bool,
) -> Result<(), AppError> {
    prefs.update(|p| p.account.continue_on_show = enabled)?;
    // Wakes the socket loop: it joins (on) or leaves (off).
    let focused = *state.active.borrow();
    state.active.send_replace(focused);
    if enabled {
        state.refresh.notify_one();
    } else {
        lock(&state.rows).clear();
        changed(&app);
    }
    let _ = app.emit(account::EVENT_ACCOUNT, ());
    Ok(())
}

/// Settings › Account › "Share what I'm playing with my devices". Off: stops publishing and deletes this device's
/// row.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_set_sharing<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
    prefs: State<'_, Arc<Prefs>>,
    enabled: bool,
) -> Result<(), AppError> {
    prefs.update(|p| p.account.share_now_playing = enabled)?;
    if !enabled {
        {
            let mut p = lock(&state.publisher);
            p.pending = None;
            p.last = None;
        }
        let _wire = state.wire.lock().await;
        if let Ok((token, _)) = state.svc.token().await {
            let _ = state
                .svc
                .client
                .now_playing_clear(&token, &account::this_device(&app).id)
                .await;
        }
    }
    let _ = app.emit(account::EVENT_ACCOUNT, ());
    Ok(())
}

// ── publishing ──────────────────────────────────────────────────────────────────────────────

fn manga_source_name(manga: &MangaState, source_id: i64) -> String {
    manga
        .source_names()
        .into_iter()
        .find(|(id, _)| *id == source_id)
        .map(|(_, n)| n)
        .or_else(|| yorin_db::manga::source_name(&manga.conn(), source_id).ok().flatten())
        .unwrap_or_else(|| source_id.to_string())
}

/// Hands a snapshot to the writer: it is written after `delay`, and a later snapshot replaces it (the earliest due
/// time stays, so a steady stream of page changes still writes every `delay`).
fn submit<R: Runtime>(app: &AppHandle<R>, snap: Snapshot, delay: Duration) {
    let Some(co) = co(app) else { return };
    let due = Instant::now() + delay;
    let spawn = {
        let mut p = lock(&co.publisher);
        p.last = Some(snap.clone());
        let due = match &p.pending {
            Some((_, earlier)) if *earlier < due => *earlier,
            _ => due,
        };
        p.pending = Some((snap, due));
        !std::mem::replace(&mut p.timer, true)
    };
    if !spawn {
        return;
    }
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        loop {
            let next = lock(&co.publisher).pending.as_ref().map(|(_, due)| *due);
            let due = match next {
                Some(due) => due,
                None => {
                    // Close the timer under the lock so a racing submit starts a new one.
                    let mut p = lock(&co.publisher);
                    if p.pending.is_none() {
                        p.timer = false;
                        return;
                    }
                    continue;
                }
            };
            tokio::time::sleep_until(tokio::time::Instant::from_std(due)).await;
            let snap = {
                let mut p = lock(&co.publisher);
                match p.pending.take() {
                    Some((s, due)) if due <= Instant::now() => s,
                    Some(other) => {
                        p.pending = Some(other);
                        continue;
                    }
                    None => continue,
                }
            };
            publish(&app, &co, snap).await;
        }
    });
}

async fn publish<R: Runtime>(app: &AppHandle<R>, co: &ContinueOn, snap: Snapshot) {
    if !eligible(app, co) || !sharing(app) {
        return;
    }
    let source = {
        let u = &snap.unit;
        let name = match u.kind {
            NowPlayingKind::Media => match app.try_state::<Arc<MediaState>>() {
                Some(m) => crate::media::commands::source_label(&m, u.source_id),
                None => u.source_id.to_string(),
            },
            _ => match app.try_state::<Arc<MangaState>>() {
                Some(m) => manga_source_name(&m, u.source_id),
                None => u.source_id.to_string(),
            },
        };
        NowPlayingOrigin {
            id: u.source_id.to_string(),
            name,
        }
    };
    let data = NowPlayingData {
        kind: snap.unit.kind,
        item_key: snap.unit.item_key.clone(),
        title: snap.unit.title.clone(),
        cover: snap.unit.cover.clone(),
        unit_key: snap.unit.unit_key.clone(),
        unit_label: snap.unit.unit_label.clone(),
        position: snap.position.max(0),
        length: snap.length.max(0),
        provider: (snap.unit.kind == NowPlayingKind::Media).then(|| source.clone()),
        source,
        state: snap.state,
        at: time::now_ms() + offset(co),
    };
    let _wire = co.wire.lock().await;
    let Ok((token, _)) = co.svc.token().await else { return };
    let device = account::this_device(app).id;
    if co.svc.client.now_playing_set(&token, &device, &data).await.is_ok() {
        lock(&co.publisher).last_published = Some(Instant::now());
    }
}

/// The player reported progress (`media_report_progress`): `play`, `tick`, `seek`, `pause`, `episode`, `close`,
/// `threshold`.
pub fn media_progress<R: Runtime>(
    app: &AppHandle<R>,
    episode_id: i64,
    position_ms: i64,
    duration_ms: i64,
    reason: &str,
    watched: bool,
) {
    // Discord presence has its own gate and needs no Yorin account.
    crate::presence::media_progress(app, episode_id, position_ms, duration_ms, reason);
    let Some(co) = co(app) else { return };
    if !eligible(app, &co) || !sharing(app) {
        return;
    }
    let (unit, last) = {
        let conn = lock(&co.svc.db);
        let Ok(Some(unit)) = now_playing::describe_episode(&conn, episode_id) else {
            return;
        };
        let last = watched && now_playing::is_last_episode(&conn, episode_id).unwrap_or(false);
        (unit, last)
    };
    let (state, delay) = match reason {
        "pause" | "close" | "episode" => (NowPlayingState::Paused, Duration::ZERO),
        "seek" => (NowPlayingState::Playing, SEEK_DEBOUNCE),
        "tick" => {
            // The heartbeat: one write a minute while playing.
            let due = lock(&co.publisher)
                .last_published
                .is_none_or(|t| t.elapsed() >= HEARTBEAT);
            if !due {
                return;
            }
            (NowPlayingState::Playing, Duration::ZERO)
        }
        _ => (NowPlayingState::Playing, Duration::ZERO),
    };
    let state = if last && (reason == "close" || reason == "episode" || reason == "pause" || reason == "threshold") {
        NowPlayingState::Finished
    } else {
        state
    };
    submit(
        app,
        Snapshot {
            length: if duration_ms > 0 { duration_ms } else { unit.length },
            unit,
            position: position_ms,
            state,
        },
        delay,
    );
}

/// A chapter was opened (`position` = the page it resumes on) or the page changed.
pub fn reading<R: Runtime>(app: &AppHandle<R>, chapter_id: i64, page: i64, total: i64, read: bool, opened: bool) {
    crate::presence::reading(app, chapter_id, page, total, opened);
    let Some(co) = co(app) else { return };
    if !eligible(app, &co) || !sharing(app) {
        return;
    }
    let (unit, last) = {
        let conn = lock(&co.svc.db);
        let Ok(Some(unit)) = now_playing::describe_chapter(&conn, chapter_id) else {
            return;
        };
        let last = read && now_playing::is_last_chapter(&conn, chapter_id).unwrap_or(false);
        (unit, last)
    };
    let (state, delay) = if last {
        (NowPlayingState::Finished, Duration::ZERO)
    } else if opened {
        (NowPlayingState::Playing, Duration::ZERO)
    } else {
        (NowPlayingState::Playing, PAGE_DEBOUNCE)
    };
    submit(
        app,
        Snapshot {
            unit,
            position: page,
            length: total,
            state,
        },
        delay,
    );
}

/// The reader closed: the record stays at the last page as `paused`.
#[tauri::command]
#[specta::specta]
pub async fn continue_on_reader_closed<R: Runtime>(
    app: AppHandle<R>,
    state: State<'_, Arc<ContinueOn>>,
    chapter_id: u32,
) -> Result<(), AppError> {
    let last = lock(&state.publisher).last.clone();
    if let Some(mut snap) = last {
        let same = {
            let conn = lock(&state.svc.db);
            now_playing::describe_chapter(&conn, chapter_id as i64)
                .ok()
                .flatten()
                .is_some_and(|u| u.unit_key == snap.unit.unit_key && u.item_key == snap.unit.item_key)
        };
        if same && snap.state == NowPlayingState::Playing {
            snap.state = NowPlayingState::Paused;
            submit(&app, snap, Duration::ZERO);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{clock, receives};

    #[test]
    fn showing_gates_receiving_only() {
        assert!(receives(true, true));
        assert!(!receives(true, false));
        assert!(!receives(false, true));
    }

    #[test]
    fn clock_reads_like_the_player() {
        assert_eq!(clock(23 * 60_000 + 41_000), "23:41");
        assert_eq!(clock(3_600_000 + 12 * 60_000 + 5_000), "1:12:05");
        assert_eq!(clock(-5), "0:00");
    }
}
