//! Discord Rich Presence (docs/discord-presence.md): what plays or is read on this computer, on the Discord profile.
//!
//! The Continue on hooks (`continue_on::media_progress` / `reading`) feed it before their account gate, so it needs
//! no Yorin account. The rules are the pure `yorin_presence::discord_activity`; this file only gathers the event from
//! the database, and a worker thread owns the Discord IPC socket: it sends on change, at most once per 4 s (page turns
//! at most once per 15 s), clears on stop, close and quit, and reconnects quietly when Discord starts later. No login,
//! no token, no client secret.

use std::{
    collections::HashMap,
    sync::{
        mpsc::{channel, RecvTimeoutError, Sender},
        Arc, Mutex,
    },
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use discord_rich_presence::{
    activity::{self, ActivityType as WireType, StatusDisplayType},
    DiscordIpc, DiscordIpcClient,
};
use serde::Serialize;
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, Runtime};
use yorin_db::rusqlite::{params, Connection, OptionalExtension};
use yorin_presence::{discord_activity, Activity, ActivityType, Event, Kind, Playback, Settings, APPLICATION_ID};
use yorin_track::{anilist, http::Http, oauth::Clients, Ctx};

use crate::{manga::MangaState, media::MediaState, prefs::Prefs};

const EVENT: &str = "discord-status";
/// Discord allows 5 updates per 20 s.
const MIN_GAP: Duration = Duration::from_secs(4);
/// Page turns settle first.
const PAGE_GAP: Duration = Duration::from_secs(15);
const RETRY: Duration = Duration::from_secs(10);
/// A video paused this long leaves the profile.
const PAUSE_LIMIT: Duration = Duration::from_secs(10 * 60);
/// Timestamps drift with every progress tick; a smaller change is not one.
const DRIFT_MS: i64 = 2500;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub enum DiscordStatus {
    /// Presence is switched off.
    Off,
    Connected,
    /// Switched on, but no Discord client answers.
    NotRunning,
}

enum Msg {
    Set { activity: Option<Activity>, slow: bool },
    Enabled(bool),
    Quit(Sender<()>),
}

struct Current {
    key: (u8, i64),
    event: Event,
    /// The cover lookup for this title has started (once per title shown, not per progress tick).
    lookup: bool,
}

/// What AniList said about a title: its cover and whether it is 18+.
#[derive(Clone)]
struct Resolved {
    url: String,
    adult: bool,
}

pub struct Presence {
    tx: Mutex<Sender<Msg>>,
    status: Arc<Mutex<DiscordStatus>>,
    current: Mutex<Option<Current>>,
    /// Resolved covers for this run, by AniList id and by normalised title (`None`: AniList has no strong match).
    covers: Mutex<HashMap<String, Option<Resolved>>>,
}

fn lock<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub fn start<R: Runtime>(app: &AppHandle<R>) {
    let (tx, rx) = channel();
    let status = Arc::new(Mutex::new(DiscordStatus::Off));
    let enabled = app.state::<Arc<Prefs>>().get().discord.enabled;
    app.manage(Arc::new(Presence {
        tx: Mutex::new(tx.clone()),
        status: status.clone(),
        current: Mutex::new(None),
        covers: Mutex::new(HashMap::new()),
    }));
    let handle = app.clone();
    let shared = status.clone();
    let spawned = std::thread::Builder::new()
        .name("discord-presence".into())
        .spawn(move || {
            let mut worker = Worker::new(shared, Box::new(move || drop(handle.emit(EVENT, ()))));
            worker.run(rx, enabled);
        });
    if let Err(e) = spawned {
        tracing::warn!("Discord presence thread: {e}");
    }
}

fn presence<R: Runtime>(app: &AppHandle<R>) -> Option<Arc<Presence>> {
    app.try_state::<Arc<Presence>>().map(|s| s.inner().clone())
}

fn send(p: &Presence, msg: Msg) {
    let _ = lock(&p.tx).send(msg);
}

/// The player reported progress. Closing the player or changing the episode clears the profile.
pub fn media_progress<R: Runtime>(
    app: &AppHandle<R>,
    episode_id: i64,
    position_ms: i64,
    duration_ms: i64,
    reason: &str,
) {
    let Some(p) = presence(app) else { return };
    if !app.state::<Arc<Prefs>>().get().discord.enabled {
        return;
    }
    if reason == "close" || reason == "episode" {
        *lock(&p.current) = None;
        send(
            &p,
            Msg::Set {
                activity: None,
                slow: false,
            },
        );
        return;
    }
    let key = (0u8, episode_id);
    let mut event = match lock(&p.current).as_ref().filter(|c| c.key == key) {
        Some(c) => c.event.clone(),
        None => match load_episode(app, episode_id) {
            Some(e) => e,
            None => return,
        },
    };
    event.playback = if reason == "pause" {
        Playback::Paused
    } else {
        Playback::Playing
    };
    event.position_ms = position_ms;
    if duration_ms > 0 {
        event.duration_ms = duration_ms;
    }
    apply(app, &p, key, event, false);
}

/// A chapter was opened (`page` 0-based) or the page changed.
pub fn reading<R: Runtime>(app: &AppHandle<R>, chapter_id: i64, page: i64, total: i64, opened: bool) {
    let Some(p) = presence(app) else { return };
    if !app.state::<Arc<Prefs>>().get().discord.enabled {
        return;
    }
    let key = (1u8, chapter_id);
    let mut event = match lock(&p.current).as_ref().filter(|c| c.key == key && !opened) {
        Some(c) => c.event.clone(),
        None => match load_chapter(app, chapter_id) {
            Some(e) => e,
            None => return,
        },
    };
    event.page = Some(page + 1);
    event.page_count = Some(total);
    apply(app, &p, key, event, !opened);
}

/// The reader closed.
pub fn reader_closed<R: Runtime>(app: &AppHandle<R>) {
    let Some(p) = presence(app) else { return };
    if lock(&p.current).as_ref().is_some_and(|c| c.key.0 == 1) {
        *lock(&p.current) = None;
        send(
            &p,
            Msg::Set {
                activity: None,
                slow: false,
            },
        );
    }
}

fn apply<R: Runtime>(app: &AppHandle<R>, p: &Arc<Presence>, key: (u8, i64), mut event: Event, slow: bool) {
    let rules = app.state::<Arc<Prefs>>().get().discord.rules();
    // A cover already resolved this run is used at once; otherwise the logo goes out first.
    fill_from_cache(p, &mut event);
    let activity = discord_activity(&event, &rules, now_ms());
    let lookup = lock(&p.current).as_ref().is_some_and(|c| c.key == key && c.lookup);
    *lock(&p.current) = Some(Current { key, event, lookup });
    send(p, Msg::Set { activity, slow });
    start_lookup(app, p, &rules);
}

// ── covers: AniList's, for titles whose own cover is not an AniList / TMDB URL ────────────────────

fn tracker_kind(kind: Kind) -> yorin_track::Kind {
    match kind {
        Kind::Episode | Kind::Movie => yorin_track::Kind::Anime,
        Kind::Manga => yorin_track::Kind::Manga,
        Kind::Novel => yorin_track::Kind::Novel,
    }
}

/// The cache keys of an event: the tracker link when it has one, then the title.
fn cover_keys(event: &Event) -> (Option<String>, String) {
    let kind = tracker_kind(event.kind);
    let tag = match kind {
        yorin_track::Kind::Manga => "manga",
        yorin_track::Kind::Novel => "novel",
        _ => "anime",
    };
    let id = event
        .anilist_id
        .filter(|i| *i > 0)
        .map(|i| format!("id:{}:{i}", if kind.reads() { "manga" } else { "anime" }));
    (
        id,
        format!("title:{tag}:{}", yorin_core::titles::normalise(&event.title)),
    )
}

fn fill_from_cache(p: &Presence, event: &mut Event) {
    if event.resolved_cover.is_some() {
        return;
    }
    let (id, title) = cover_keys(event);
    let covers = lock(&p.covers);
    let hit = id
        .as_ref()
        .and_then(|k| covers.get(k))
        .or_else(|| covers.get(&title))
        .cloned()
        .flatten();
    if let Some(r) = hit {
        event.adult |= r.adult;
        event.resolved_cover = Some(r.url);
    }
}

/// Does this event want a lookup at all? Only a shown title that wants covers and has no public cover of its own.
fn wants_cover(event: &Event, rules: &Settings) -> bool {
    rules.enabled
        && rules.show_titles
        && rules.show_covers
        && !event.title.trim().is_empty()
        && event.resolved_cover.is_none()
        && !event.cover.as_deref().is_some_and(yorin_presence::public_cover)
        && !(rules.hide_adult && event.adult)
}

/// Off the hot path: look the title up on a task, then update the profile when the cover arrives.
fn start_lookup<R: Runtime>(app: &AppHandle<R>, p: &Arc<Presence>, rules: &Settings) {
    let (key, event) = {
        let mut cur = lock(&p.current);
        let Some(c) = cur.as_mut() else { return };
        if c.lookup || !wants_cover(&c.event, rules) {
            return;
        }
        c.lookup = true;
        (c.key, c.event.clone())
    };
    let Some(manga) = app.try_state::<Arc<MangaState>>() else {
        return;
    };
    let http = crate::tracking::NetHttp(manga.net.clone());
    let (app, p) = (app.clone(), p.clone());
    tauri::async_runtime::spawn(async move {
        let found = resolve_cover(&http, &event).await;
        let Some((keys, resolved)) = found else { return };
        {
            let mut covers = lock(&p.covers);
            for k in keys {
                covers.insert(k, resolved.clone());
            }
        }
        let rules = app.state::<Arc<Prefs>>().get().discord.rules();
        let activity = {
            let mut cur = lock(&p.current);
            let Some(c) = cur.as_mut().filter(|c| c.key == key) else {
                return;
            };
            fill_from_cache(&p, &mut c.event);
            discord_activity(&c.event, &rules, now_ms())
        };
        send(&p, Msg::Set { activity, slow: false });
    });
}

/// The tracker link first (an AniList id the title already has), else an AniList search by title with a strong
/// match only. `None` on a network error (tried again next time the title opens); `Some` with `None` when AniList
/// has no match (remembered for this run). Returns the cache keys to store the answer under.
async fn resolve_cover(http: &dyn Http, event: &Event) -> Option<(Vec<String>, Option<Resolved>)> {
    let clients = Clients::defaults();
    let ctx = Ctx {
        http,
        clients: &clients,
    };
    let (id_key, title_key) = cover_keys(event);
    let kind = tracker_kind(event.kind);
    let to_resolved = |c: anilist::Cover| Resolved {
        url: c.url,
        adult: c.adult,
    };
    if let (Some(key), Some(id)) = (id_key.clone(), event.anilist_id.filter(|i| *i > 0)) {
        match anilist::cover_by_id(&ctx, id).await {
            Ok(Some(c)) => return Some((vec![key], Some(to_resolved(c)))),
            Ok(None) => {}
            Err(_) => return None,
        }
    }
    match anilist::cover_search(&ctx, kind, &event.title).await {
        Ok(found) => Some((vec![title_key], found.map(to_resolved))),
        Err(_) => None,
    }
}

/// Settings › Discord changed: connect or disconnect, and show the current title under the new rules.
pub fn settings_changed<R: Runtime>(app: &AppHandle<R>) {
    let Some(p) = presence(app) else { return };
    let prefs = app.state::<Arc<Prefs>>().get().discord;
    send(&p, Msg::Enabled(prefs.enabled));
    if prefs.enabled {
        let rules = prefs.rules();
        let activity = {
            let mut cur = lock(&p.current);
            if let Some(c) = cur.as_mut() {
                fill_from_cache(&p, &mut c.event);
            }
            cur.as_ref().and_then(|c| discord_activity(&c.event, &rules, now_ms()))
        };
        send(&p, Msg::Set { activity, slow: false });
        start_lookup(app, &p, &rules);
    } else {
        *lock(&p.current) = None;
    }
}

/// Quit: clears the profile and closes the socket (waits briefly for it).
pub fn quit<R: Runtime>(app: &AppHandle<R>) {
    let Some(p) = presence(app) else { return };
    let (done, wait) = channel();
    if lock(&p.tx).send(Msg::Quit(done)).is_err() {
        return;
    }
    let _ = wait.recv_timeout(Duration::from_secs(2));
}

#[tauri::command]
#[specta::specta]
pub fn discord_status<R: Runtime>(app: AppHandle<R>) -> DiscordStatus {
    presence(&app).map(|p| *lock(&p.status)).unwrap_or(DiscordStatus::Off)
}

/// The reader closed (works without a Yorin account, unlike Continue on's own command).
#[tauri::command]
#[specta::specta]
pub fn discord_reader_closed<R: Runtime>(app: AppHandle<R>) {
    reader_closed(&app);
}

// ── gathering the event ─────────────────────────────────────────────────────────────────────

fn load_episode<R: Runtime>(app: &AppHandle<R>, episode_id: i64) -> Option<Event> {
    let media = app.try_state::<Arc<MediaState>>()?;
    let mut event = {
        let conn = media.conn();
        episode_event(&conn, episode_id)?
    };
    // The source's own adult flag; the title's AniList `isAdult` isn't stored, so only add-ons marked NSFW count.
    if let Some(source) = episode_source(&media, episode_id) {
        event.adult |= media
            .sources
            .installed()
            .iter()
            .any(|i| i.id() == source && i.entry.nsfw);
    }
    Some(event)
}

fn episode_source(media: &MediaState, episode_id: i64) -> Option<i64> {
    let conn = media.conn();
    conn.query_row(
        "SELECT m.source_id FROM media_episode e JOIN media m ON m._id = e.media_id WHERE e._id = ?",
        [episode_id],
        |r| r.get::<_, i64>(0),
    )
    .ok()
}

fn episode_event(conn: &Connection, episode_id: i64) -> Option<Event> {
    let row = conn
        .query_row(
            "SELECT m._id, m.kind, m.title, m.thumbnail_url, m.year, e.name, e.episode_number, e.season_number, \
             e.duration_ms FROM media_episode e JOIN media m ON m._id = e.media_id WHERE e._id = ?",
            [episode_id],
            |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, Option<String>>(3)?,
                    r.get::<_, Option<i64>>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, f64>(6)?,
                    r.get::<_, f64>(7)?,
                    r.get::<_, i64>(8)?,
                ))
            },
        )
        .optional()
        .ok()
        .flatten()?;
    let (media_id, kind, title, cover, year, name, number, season, duration) = row;
    let anilist_id = conn
        .query_row(
            "SELECT CAST(value AS INTEGER) FROM media_external_id WHERE media_id = ? AND provider = 'anilist'",
            [media_id],
            |r| r.get::<_, i64>(0),
        )
        .optional()
        .ok()
        .flatten();
    let generic = name.trim().is_empty()
        || name
            .trim()
            .to_lowercase()
            .strip_prefix("episode")
            .is_some_and(|rest| rest.trim().chars().all(|c| c.is_ascii_digit() || c == '.'));
    Some(Event {
        kind: if kind == 2 { Kind::Movie } else { Kind::Episode },
        title,
        season: (season >= 0.0).then_some(season),
        episode: (number >= 0.0).then_some(number),
        unit_title: (!generic).then_some(name),
        year: year.filter(|y| *y > 0),
        duration_ms: duration,
        cover,
        anilist_id,
        ..Event::default()
    })
}

fn load_chapter<R: Runtime>(app: &AppHandle<R>, chapter_id: i64) -> Option<Event> {
    let manga = app.try_state::<Arc<MangaState>>()?;
    let conn = manga.conn();
    let (title, cover, source, manga_id, name, number) = conn
        .query_row(
            "SELECT m.title, m.thumbnail_url, m.source, m._id, c.name, c.chapter_number \
             FROM chapters c JOIN mangas m ON m._id = c.manga_id WHERE c._id = ?",
            [chapter_id],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, Option<String>>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, i64>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, f64>(5)?,
                ))
            },
        )
        .optional()
        .ok()
        .flatten()?;
    let anilist_id = conn
        .query_row(
            "SELECT remote_id FROM manga_sync WHERE manga_id = ? AND sync_id = 2 AND remote_id > 0",
            params![manga_id],
            |r| r.get::<_, i64>(0),
        )
        .optional()
        .ok()
        .flatten();
    let marker = format!("\"{source}\"");
    let adult = yorin_db::manga::installed_extensions(&conn)
        .map(|list| list.iter().any(|e| e.nsfw && e.sources_json.contains(&marker)))
        .unwrap_or(false);
    Some(Event {
        kind: Kind::Manga,
        title,
        episode: (number >= 0.0).then_some(number),
        unit_title: Some(name),
        opened_at_ms: Some(now_ms()),
        cover,
        anilist_id,
        adult,
        ..Event::default()
    })
}

// ── the worker: owns the socket ────────────────────────────────────────────────────────────

struct Worker {
    status: Arc<Mutex<DiscordStatus>>,
    changed: Box<dyn Fn() + Send>,
    client: Option<DiscordIpcClient>,
    enabled: bool,
    desired: Option<Activity>,
    slow: bool,
    sent: Option<Activity>,
    last_send: Option<Instant>,
    retry_at: Instant,
    paused_since: Option<Instant>,
}

/// The same thing on the profile, ignoring clock drift in the timestamps.
fn same(a: &Option<Activity>, b: &Option<Activity>) -> bool {
    match (a, b) {
        (None, None) => true,
        (Some(a), Some(b)) => {
            let near = |x: Option<i64>, y: Option<i64>| match (x, y) {
                (None, None) => true,
                (Some(x), Some(y)) => (x - y).abs() <= DRIFT_MS,
                _ => false,
            };
            a.kind == b.kind
                && a.details == b.details
                && a.state == b.state
                && a.large_image == b.large_image
                && a.small_image == b.small_image
                && a.buttons == b.buttons
                && near(a.start_ms, b.start_ms)
                && near(a.end_ms, b.end_ms)
        }
        _ => false,
    }
}

impl Worker {
    fn new(status: Arc<Mutex<DiscordStatus>>, changed: Box<dyn Fn() + Send>) -> Self {
        Worker {
            status,
            changed,
            client: None,
            enabled: false,
            desired: None,
            slow: false,
            sent: None,
            last_send: None,
            retry_at: Instant::now(),
            paused_since: None,
        }
    }

    fn set_status(&self, next: DiscordStatus) {
        let mut s = lock(&self.status);
        if *s != next {
            *s = next;
            drop(s);
            (self.changed)();
        }
    }

    fn dirty(&self) -> bool {
        self.enabled && self.client.is_some() && !same(&self.desired, &self.sent)
    }

    fn due(&self) -> Instant {
        match self.last_send {
            Some(t) => t + if self.slow { PAGE_GAP } else { MIN_GAP },
            None => Instant::now(),
        }
    }

    fn run(&mut self, rx: std::sync::mpsc::Receiver<Msg>, enabled: bool) {
        if enabled {
            self.enable();
        }
        loop {
            let now = Instant::now();
            let mut wake = now + Duration::from_secs(60);
            if self.enabled && self.client.is_none() {
                wake = wake.min(self.retry_at);
            }
            if self.dirty() {
                wake = wake.min(self.due());
            }
            if let Some(t) = self.paused_since {
                wake = wake.min(t + PAUSE_LIMIT);
            }
            match rx.recv_timeout(wake.saturating_duration_since(now)) {
                Ok(Msg::Set { activity, slow }) => {
                    let paused = activity
                        .as_ref()
                        .is_some_and(|a| a.small_image == yorin_presence::ASSET_PAUSED);
                    let was_paused = self
                        .desired
                        .as_ref()
                        .is_some_and(|a| a.small_image == yorin_presence::ASSET_PAUSED);
                    self.paused_since = match (paused, was_paused) {
                        (true, true) => self.paused_since,
                        (true, false) => Some(Instant::now()),
                        _ => None,
                    };
                    self.desired = activity;
                    self.slow = slow;
                }
                Ok(Msg::Enabled(true)) => self.enable(),
                Ok(Msg::Enabled(false)) => self.disable(),
                Ok(Msg::Quit(done)) => {
                    self.disable();
                    let _ = done.send(());
                    return;
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => {
                    self.disable();
                    return;
                }
            }
            self.tick();
        }
    }

    fn enable(&mut self) {
        self.enabled = true;
        self.retry_at = Instant::now();
        self.set_status(DiscordStatus::NotRunning);
        self.tick();
    }

    /// Off: clear the profile at once and close the socket.
    fn disable(&mut self) {
        self.enabled = false;
        self.desired = None;
        self.paused_since = None;
        if let Some(mut c) = self.client.take() {
            if self.sent.is_some() {
                let _ = c.clear_activity();
            }
            let _ = c.close();
        }
        self.sent = None;
        self.last_send = None;
        self.set_status(DiscordStatus::Off);
    }

    fn tick(&mut self) {
        if !self.enabled {
            return;
        }
        if self.paused_since.is_some_and(|t| t.elapsed() >= PAUSE_LIMIT) {
            self.desired = None;
            self.paused_since = None;
        }
        if self.client.is_none() && Instant::now() >= self.retry_at {
            let mut client = DiscordIpcClient::new(APPLICATION_ID);
            match client.connect() {
                Ok(()) => {
                    self.client = Some(client);
                    self.sent = None;
                    self.set_status(DiscordStatus::Connected);
                }
                Err(_) => {
                    self.retry_at = Instant::now() + RETRY;
                    self.set_status(DiscordStatus::NotRunning);
                }
            }
        }
        if self.dirty() && Instant::now() >= self.due() {
            self.flush();
        }
    }

    fn flush(&mut self) {
        let Some(client) = self.client.as_mut() else { return };
        let result = match &self.desired {
            Some(a) => client.set_activity(wire(a)),
            None => client.clear_activity(),
        };
        match result {
            Ok(()) => {
                self.sent = self.desired.clone();
                self.last_send = Some(Instant::now());
            }
            Err(_) => {
                // Discord went away: wait for it quietly.
                self.client = None;
                self.sent = None;
                self.retry_at = Instant::now() + RETRY;
                self.set_status(DiscordStatus::NotRunning);
            }
        }
    }
}

fn wire(a: &Activity) -> activity::Activity<'_> {
    let assets = activity::Assets::new()
        .large_image(a.large_image.as_str())
        .large_text(a.large_text.as_str())
        .small_image(a.small_image.as_str())
        .small_text(a.small_text.as_str());
    let mut out = activity::Activity::new().details(a.details.as_str()).assets(assets);
    if let Some(s) = &a.state {
        out = out.state(s.as_str());
    }
    if let Some(start) = a.start_ms {
        let mut t = activity::Timestamps::new().start(start / 1000);
        if let Some(end) = a.end_ms {
            t = t.end(end / 1000);
        }
        out = out.timestamps(t);
    }
    if !a.buttons.is_empty() {
        out = out.buttons(
            a.buttons
                .iter()
                .map(|b| activity::Button::new(b.label.as_str(), b.url.as_str()))
                .collect(),
        );
    }
    match a.kind {
        ActivityType::Watching => out
            .activity_type(WireType::Watching)
            .status_display_type(StatusDisplayType::Details),
        ActivityType::Playing => out.activity_type(WireType::Playing),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn act(start: Option<i64>) -> Option<Activity> {
        Some(Activity {
            kind: ActivityType::Watching,
            details: "Title".into(),
            state: None,
            start_ms: start,
            end_ms: None,
            large_image: "logo".into(),
            large_text: "Title · Yorin".into(),
            small_image: "yorin".into(),
            small_text: "Yorin · yorin.app".into(),
            buttons: vec![],
        })
    }

    /// A fake Discord on a unix socket: the handshake, then SET_ACTIVITY frames. Checks what the worker puts on the
    /// wire, that identical updates are skipped, and that stop and quit clear the profile.
    #[cfg(unix)]
    #[test]
    fn the_worker_speaks_the_discord_ipc() {
        use std::io::{Read, Write};
        use std::os::unix::net::UnixListener;

        let dir = std::env::temp_dir().join(format!("yorin-discord-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::env::set_var("XDG_RUNTIME_DIR", &dir);
        std::env::set_var("TMPDIR", &dir);
        let listener = UnixListener::bind(dir.join("discord-ipc-0")).unwrap();
        let (frames_tx, frames_rx) = channel::<serde_json::Value>();
        std::thread::spawn(move || {
            let (mut sock, _) = listener.accept().unwrap();
            loop {
                let mut head = [0u8; 8];
                if sock.read_exact(&mut head).is_err() {
                    return;
                }
                let op = u32::from_le_bytes(head[..4].try_into().unwrap());
                let len = u32::from_le_bytes(head[4..].try_into().unwrap()) as usize;
                let mut body = vec![0u8; len];
                sock.read_exact(&mut body).unwrap();
                let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
                let reply = if op == 0 {
                    serde_json::json!({"cmd": "DISPATCH", "evt": "READY", "data": {}})
                } else {
                    serde_json::json!({"cmd": json["cmd"], "evt": null, "data": {}, "nonce": json["nonce"]})
                };
                let _ = frames_tx.send(json);
                let bytes = serde_json::to_vec(&reply).unwrap();
                let mut out = 1u32.to_le_bytes().to_vec();
                out.extend((bytes.len() as u32).to_le_bytes());
                out.extend(bytes);
                sock.write_all(&out).unwrap();
            }
        });

        let status = Arc::new(Mutex::new(DiscordStatus::Off));
        let (tx, rx) = channel();
        let shared = status.clone();
        let worker = std::thread::spawn(move || Worker::new(shared, Box::new(|| {})).run(rx, true));
        let next = |what: &str| {
            frames_rx
                .recv_timeout(Duration::from_secs(5))
                .unwrap_or_else(|_| panic!("{what}"))
        };
        assert_eq!(next("handshake")["client_id"], APPLICATION_ID);
        let playing = Some(Activity {
            kind: ActivityType::Watching,
            details: "Frieren".into(),
            state: Some("S1 · E5".into()),
            start_ms: Some(1_800_000_000_000),
            end_ms: Some(1_800_001_440_000),
            large_image: "logo".into(),
            large_text: "Title · Yorin".into(),
            small_image: "yorin".into(),
            small_text: "Yorin · yorin.app".into(),
            buttons: vec![],
        });
        tx.send(Msg::Set {
            activity: playing.clone(),
            slow: false,
        })
        .unwrap();
        let set = next("set activity");
        assert_eq!(set["cmd"], "SET_ACTIVITY");
        let a = &set["args"]["activity"];
        assert_eq!(a["details"], "Frieren");
        assert_eq!(a["type"], 3);
        assert_eq!(a["timestamps"]["start"], 1_800_000_000);
        assert_eq!(a["timestamps"]["end"], 1_800_001_440);
        assert_eq!(a["assets"]["large_image"], "logo");
        assert_eq!(a["assets"]["large_text"], "Title · Yorin");
        assert_eq!(a["assets"]["small_text"], "Yorin · yorin.app");
        assert_eq!(*lock(&status), DiscordStatus::Connected);
        // The same activity a moment later (clock drift only) sends nothing; a stop clears it.
        let mut drifted = playing.clone();
        drifted.as_mut().unwrap().start_ms = Some(1_800_000_001_000);
        tx.send(Msg::Set {
            activity: drifted,
            slow: false,
        })
        .unwrap();
        tx.send(Msg::Set {
            activity: None,
            slow: false,
        })
        .unwrap();
        let cleared = next("clear");
        assert_eq!(cleared["cmd"], "SET_ACTIVITY");
        assert!(cleared["args"].get("activity").is_none_or(|v| v.is_null()));
        // Quit with something on the profile clears it again before closing.
        tx.send(Msg::Set {
            activity: playing,
            slow: false,
        })
        .unwrap();
        next("set again");
        let (done, wait) = channel();
        tx.send(Msg::Quit(done)).unwrap();
        wait.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(next("clear on quit")["args"]
            .get("activity")
            .is_none_or(|v| v.is_null()));
        worker.join().unwrap();
        assert_eq!(*lock(&status), DiscordStatus::Off);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_titles_without_a_public_cover_are_looked_up() {
        let rules = Settings {
            enabled: true,
            ..Settings::default()
        };
        let event = Event {
            kind: Kind::Manga,
            title: "Dandadan".into(),
            cover: Some("https://my-source.example/c.jpg".into()),
            ..Event::default()
        };
        assert!(wants_cover(&event, &rules));
        let own = Event {
            cover: Some("https://s4.anilist.co/c.jpg".into()),
            ..event.clone()
        };
        assert!(!wants_cover(&own, &rules));
        let adult = Event {
            adult: true,
            ..event.clone()
        };
        assert!(!wants_cover(&adult, &rules));
        assert!(wants_cover(
            &adult,
            &Settings {
                hide_adult: false,
                ..rules.clone()
            }
        ));
        assert!(!wants_cover(
            &event,
            &Settings {
                show_covers: false,
                ..rules.clone()
            }
        ));
        assert!(!wants_cover(
            &event,
            &Settings {
                show_titles: false,
                ..rules
            }
        ));
    }

    #[test]
    fn cache_keys_prefer_the_tracker_link_then_the_title() {
        let mut e = Event {
            kind: Kind::Manga,
            title: "Dandadan!".into(),
            anilist_id: Some(132029),
            ..Event::default()
        };
        assert_eq!(
            cover_keys(&e),
            (Some("id:manga:132029".into()), "title:manga:dandadan".into())
        );
        e.kind = Kind::Novel;
        e.anilist_id = None;
        assert_eq!(cover_keys(&e), (None, "title:novel:dandadan".into()));
    }

    #[test]
    fn timestamp_drift_is_not_a_change() {
        assert!(same(&act(Some(1_000_000)), &act(Some(1_001_000))));
        assert!(!same(&act(Some(1_000_000)), &act(Some(1_010_000))));
        assert!(!same(&act(None), &act(Some(1))));
        assert!(same(&None, &None));
        assert!(!same(&act(None), &None));
    }
}
