//! Discord Rich Presence rules (docs/discord-presence.md). `discord_activity(event, settings, now)` is pure: it
//! decides what, if anything, the profile shows. The fixture group `discordPresence` in
//! `contracts/fixtures/logic-cases.json` is what iOS and Android pass too.
//!
//! Never in an activity: the source, add-on, server or file name. Only AniList / TMDB cover URLs leave the device.
//! A title without such a cover gets AniList's, looked up by the sink (never here) and passed in as
//! `Event::resolved_cover`.

use serde::{Deserialize, Serialize};

/// The Discord application id (public).
pub const APPLICATION_ID: &str = "1577687117272711278";
/// Discord rejects text over 128 characters.
pub const MAX_TEXT: usize = 128;
/// Art asset keys of the application (`logo` and `paused` may be missing in the Developer Portal).
pub const ASSET_ICON: &str = "yorin";
pub const ASSET_LOGO: &str = "logo";
pub const ASSET_PAUSED: &str = "paused";
/// Branding: tooltips and the button every activity carries.
pub const BRAND: &str = "Yorin";
pub const ICON_TEXT: &str = "Yorin · yorin.app";
pub const WEBSITE: &str = "https://yorin.app";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Episode,
    Movie,
    Manga,
    Novel,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Playback {
    Playing,
    Paused,
}

/// One moment of playback or reading, as the Continue on hooks see it.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Event {
    pub kind: Kind,
    pub title: String,
    pub playback: Playback,
    /// Episodes: season and episode number (either may be missing). Manga and novels: `episode` is the chapter.
    pub season: Option<f64>,
    pub episode: Option<f64>,
    pub unit_title: Option<String>,
    pub year: Option<i64>,
    pub position_ms: i64,
    pub duration_ms: i64,
    /// Manga: 1-based page and page count. Novels: `percent` 0-100.
    pub page: Option<i64>,
    pub page_count: Option<i64>,
    pub percent: Option<i64>,
    /// When the reader opened (ms since the epoch).
    pub opened_at_ms: Option<i64>,
    /// The cover URL the title has; used only when AniList or TMDB serves it.
    pub cover: Option<String>,
    /// The AniList cover the sink resolved for a title whose own `cover` is not public (a tracker link, else a
    /// strong title match). Used only when `cover` is not an AniList / TMDB URL.
    pub resolved_cover: Option<String>,
    pub anilist_id: Option<i64>,
    /// AniList `isAdult`, or an NSFW source.
    pub adult: bool,
    pub incognito: bool,
    /// Anything from Friends (either build).
    pub friends: bool,
}

impl Default for Event {
    fn default() -> Self {
        Event {
            kind: Kind::Episode,
            title: String::new(),
            playback: Playback::Playing,
            season: None,
            episode: None,
            unit_title: None,
            year: None,
            position_ms: 0,
            duration_ms: 0,
            page: None,
            page_count: None,
            percent: None,
            opened_at_ms: None,
            cover: None,
            resolved_cover: None,
            anilist_id: None,
            adult: false,
            incognito: false,
            friends: false,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub enabled: bool,
    pub show_titles: bool,
    pub show_covers: bool,
    pub anilist_button: bool,
    pub hide_adult: bool,
    pub share_video: bool,
    pub share_manga: bool,
    pub share_books: bool,
}

impl Default for Settings {
    /// The plan's defaults, except `enabled`: off until the user turns it on.
    fn default() -> Self {
        Settings {
            enabled: false,
            show_titles: true,
            show_covers: true,
            anilist_button: true,
            hide_adult: true,
            share_video: true,
            share_manga: true,
            share_books: true,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ActivityType {
    Playing,
    Watching,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Button {
    pub label: String,
    pub url: String,
}

/// `start_ms` / `end_ms` are milliseconds since the epoch; Discord takes seconds (the sink divides).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Activity {
    #[serde(rename = "type")]
    pub kind: ActivityType,
    pub details: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub state: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub start_ms: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub end_ms: Option<i64>,
    /// An `https` cover URL (AniList / TMDB) or the asset key `logo`.
    pub large_image: String,
    /// Tooltip of the large image: "<title> · Yorin" (just "Yorin" while titles are hidden).
    pub large_text: String,
    pub small_image: String,
    pub small_text: String,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub buttons: Vec<Button>,
}

/// Hosts whose covers are public and carry no source: AniList and TMDB.
pub fn public_cover(url: &str) -> bool {
    let Some(rest) = url.strip_prefix("https://") else {
        return false;
    };
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    !host.contains('@') && !host.contains(':') && matches!(host, "s4.anilist.co" | "img.anili.st" | "image.tmdb.org")
}

fn trim(text: &str) -> String {
    trim_to(text, MAX_TEXT)
}

fn trim_to(text: &str, max: usize) -> String {
    let text = text.trim();
    if text.chars().count() <= max {
        return text.to_string();
    }
    let mut out: String = text.chars().take(max - 1).collect();
    out.truncate(out.trim_end().len());
    out.push('…');
    out
}

fn number(n: f64) -> String {
    if n.fract() == 0.0 {
        format!("{}", n as i64)
    } else {
        format!("{n}")
    }
}

fn episode_line(e: &Event) -> Option<String> {
    let mut parts = vec![];
    if let Some(s) = e.season.filter(|s| *s >= 0.0) {
        parts.push(format!("S{}", number(s)));
    }
    if let Some(n) = e.episode.filter(|n| *n >= 0.0) {
        parts.push(format!("E{}", number(n)));
    }
    let head = parts.join(" · ");
    let title = e.unit_title.as_deref().map(str::trim).filter(|t| !t.is_empty());
    match (head.is_empty(), title) {
        (true, None) => None,
        (true, Some(t)) => Some(t.to_string()),
        (false, None) => Some(head),
        (false, Some(t)) => Some(format!("{head}: {t}")),
    }
}

fn chapter_line(e: &Event) -> Option<String> {
    let chapter = match (e.episode.filter(|n| *n >= 0.0), e.unit_title.as_deref().map(str::trim)) {
        (Some(n), _) => Some(format!("Chapter {}", number(n))),
        (None, Some(t)) if !t.is_empty() => Some(t.to_string()),
        _ => None,
    };
    let tail = match e.kind {
        Kind::Manga => match (e.page.filter(|p| *p > 0), e.page_count.filter(|c| *c > 0)) {
            (Some(p), Some(c)) => Some(format!("page {p}/{c}")),
            (Some(p), None) => Some(format!("page {p}")),
            _ => None,
        },
        _ => e.percent.map(|p| format!("{}%", p.clamp(0, 100))),
    };
    match (chapter, tail) {
        (Some(c), Some(t)) => Some(format!("{c} · {t}")),
        (Some(c), None) => Some(c),
        (None, Some(t)) => Some(t),
        (None, None) => None,
    }
}

/// What the profile shows for `event`, or `None` for nothing (and the sink clears it). `now_ms` is the wall clock.
pub fn discord_activity(event: &Event, settings: &Settings, now_ms: i64) -> Option<Activity> {
    if !settings.enabled || event.incognito || event.friends {
        return None;
    }
    if settings.hide_adult && event.adult {
        return None;
    }
    let allowed = match event.kind {
        Kind::Episode | Kind::Movie => settings.share_video,
        Kind::Manga => settings.share_manga,
        Kind::Novel => settings.share_books,
    };
    if !allowed {
        return None;
    }
    let reading = matches!(event.kind, Kind::Manga | Kind::Novel);
    let paused = event.playback == Playback::Paused;
    let title = event.title.trim();
    let titled = settings.show_titles && !title.is_empty();

    let (details, state) = if !titled {
        let d = match event.kind {
            Kind::Episode => "Watching anime",
            Kind::Movie => "Watching a movie",
            Kind::Manga => "Reading manga",
            Kind::Novel => "Reading a book",
        };
        (d.to_string(), None)
    } else {
        let state = match event.kind {
            Kind::Episode => episode_line(event),
            Kind::Movie => event.year.map(|y| y.to_string()),
            Kind::Manga | Kind::Novel => chapter_line(event),
        };
        let details = if reading {
            format!("Reading {title}")
        } else {
            title.to_string()
        };
        (details, state)
    };
    let state = match state {
        Some(s) if paused && !reading => Some(format!("Paused · {s}")),
        None if paused && !reading => Some("Paused".to_string()),
        other => other,
    };

    let (start_ms, end_ms) = if reading {
        (event.opened_at_ms, None)
    } else if paused {
        (None, None)
    } else {
        let duration = event.duration_ms.max(0);
        let position = if duration > 0 {
            event.position_ms.clamp(0, duration)
        } else {
            event.position_ms.max(0)
        };
        let start = now_ms - position;
        (Some(start), (duration > 0).then_some(start + duration))
    };

    let cover = [event.cover.as_deref(), event.resolved_cover.as_deref()]
        .into_iter()
        .flatten()
        .find(|c| titled && settings.show_covers && public_cover(c));
    let mut buttons = vec![Button {
        label: "Get Yorin".into(),
        url: WEBSITE.into(),
    }];
    if let Some(id) = event.anilist_id.filter(|id| *id > 0) {
        if titled && settings.anilist_button {
            buttons.push(Button {
                label: "View on AniList".into(),
                url: format!(
                    "https://anilist.co/{}/{id}",
                    if event.kind == Kind::Manga { "manga" } else { "anime" }
                ),
            });
        }
    }
    // The tooltip keeps its " · Yorin" tail: cut the title, not the brand.
    let large_text = if titled {
        let room = MAX_TEXT - " · ".chars().count() - BRAND.chars().count();
        format!("{} · {BRAND}", trim_to(title, room))
    } else {
        BRAND.to_string()
    };
    let small_paused = paused && !reading;

    Some(Activity {
        kind: if reading {
            ActivityType::Playing
        } else {
            ActivityType::Watching
        },
        details: trim(&details),
        state: state.map(|s| trim(&s)),
        start_ms,
        end_ms,
        large_image: cover.map(str::to_string).unwrap_or_else(|| ASSET_LOGO.to_string()),
        large_text,
        small_image: if small_paused { ASSET_PAUSED } else { ASSET_ICON }.to_string(),
        small_text: if small_paused { "Paused" } else { ICON_TEXT }.to_string(),
        buttons,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn covers_are_public_https_hosts_only() {
        assert!(public_cover("https://s4.anilist.co/file/x.jpg"));
        assert!(public_cover("https://image.tmdb.org/t/p/w500/a.jpg"));
        assert!(!public_cover("http://s4.anilist.co/x.jpg"));
        assert!(!public_cover("https://s4.anilist.co@evil.example/x.jpg"));
        assert!(!public_cover("https://my-addon.example/poster.jpg"));
        assert!(!public_cover("https://s4.anilist.co.evil.example/x.jpg"));
    }

    fn base() -> (Event, Settings) {
        let event = Event {
            kind: Kind::Manga,
            title: "Dandadan".into(),
            ..Event::default()
        };
        let settings = Settings {
            enabled: true,
            ..Settings::default()
        };
        (event, settings)
    }

    #[test]
    fn cover_choice_own_public_then_resolved_then_logo() {
        let (mut e, s) = base();
        let anilist = "https://s4.anilist.co/resolved.jpg";
        let large = |e: &Event, s: &Settings| discord_activity(e, s, 0).unwrap().large_image;
        assert_eq!(large(&e, &s), "logo");
        e.resolved_cover = Some(anilist.into());
        assert_eq!(large(&e, &s), anilist);
        // A source's cover is never sent, whatever it is next to.
        e.cover = Some("https://my-source.example/c.jpg".into());
        assert_eq!(large(&e, &s), anilist);
        // The title's own public cover wins over a resolved one.
        e.cover = Some("https://image.tmdb.org/t/p/w500/a.jpg".into());
        assert_eq!(large(&e, &s), "https://image.tmdb.org/t/p/w500/a.jpg");
        // A resolved cover must itself be public, and respects the covers and titles options.
        e.cover = None;
        e.resolved_cover = Some("https://my-source.example/c.jpg".into());
        assert_eq!(large(&e, &s), "logo");
        e.resolved_cover = Some(anilist.into());
        assert_eq!(
            large(
                &e,
                &Settings {
                    show_covers: false,
                    ..s.clone()
                }
            ),
            "logo"
        );
        assert_eq!(
            large(
                &e,
                &Settings {
                    show_titles: false,
                    ..s
                }
            ),
            "logo"
        );
    }

    #[test]
    fn branding_tooltips_and_buttons() {
        let (mut e, s) = base();
        e.anilist_id = Some(132029);
        let a = discord_activity(&e, &s, 0).unwrap();
        assert_eq!(
            (a.large_text.as_str(), a.small_text.as_str()),
            ("Dandadan · Yorin", "Yorin · yorin.app")
        );
        let labels: Vec<_> = a.buttons.iter().map(|b| b.label.as_str()).collect();
        assert_eq!(labels, ["Get Yorin", "View on AniList"]);
        assert_eq!(a.buttons[0].url, "https://yorin.app");
        e.title = "A".repeat(300);
        let a = discord_activity(&e, &s, 0).unwrap();
        assert_eq!(a.large_text.chars().count(), MAX_TEXT);
        assert!(a.large_text.ends_with("… · Yorin"));
    }
}
