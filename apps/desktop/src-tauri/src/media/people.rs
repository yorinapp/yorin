//! The title page's extras beyond the add-on meta: cast with photos and roles, directors and writers, season posters
//! and the title logo. Cinemeta gives three cast names and no photos, so the page asked for more:
//! - TMDB (with the user's own key, Settings › Discover): credits, crew, season posters, logos.
//! - TVmaze (no key, TV shows by IMDb id): cast with photos and characters, season posters.
//! - AniList (anime): characters with images and roles, the staff for directors, and the side panel's facts
//!   (format, season, source material, score, next episode) from the same request; ani.zip for a full-size
//!   backdrop (TVDB fanart) and the title's pages on other sites.
//!
//! The same answers also fill [`TitleInfo`] (the title page's info panel) and the full-size poster and backdrop.
//!
//! Every fetch is best effort: a failure leaves the page with what the add-on had.

use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use specta::Type;

use super::{
    commands::{CastMember, Link, Rating},
    MediaState, Secrets,
};

const TMDB: &str = "https://api.themoviedb.org/3";
const TMDB_IMG: &str = "https://image.tmdb.org/t/p/";
const TVMAZE: &str = "https://api.tvmaze.com";
const ANIZIP: &str = "https://api.ani.zip/mappings";

/// One season's own art and name, for the season cards. `number` 0 is Specials.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SeasonArt {
    pub number: i32,
    /// Nil when it is only the generic "Season 2".
    pub name: Option<String>,
    pub poster_url: Option<String>,
}

/// The next episode to air, when a service knows it.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, Type)]
#[serde(default, rename_all = "camelCase")]
pub struct NextAiring {
    pub number: f64,
    pub season: Option<f64>,
    /// When it airs (epoch ms; AniList and TVmaze know the time).
    pub at_ms: Option<f64>,
    /// The day it airs (`2026-12-12`) when only the date is known (TMDB).
    pub date: Option<String>,
}

/// The title page's info panel: only what a service answered is set. Dates are ISO (`2023-09-29`, `2023-09`,
/// `2023`); ratings are out of 10 with their source.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, Type)]
#[serde(default, rename_all = "camelCase")]
pub struct TitleInfo {
    /// `TV`, `Movie`, `OVA`, `TV short`…
    pub format: Option<String>,
    /// Planned episodes (AniList, TMDB), not only the ones out yet.
    pub episodes: Option<u32>,
    pub seasons: Option<u32>,
    pub episode_minutes: Option<u32>,
    /// `Fall 2023` (anime).
    pub season: Option<String>,
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub next_episode: Option<NextAiring>,
    /// What an anime is based on: `Manga`, `Light novel`, `Original`…
    pub source_material: Option<String>,
    pub country: Option<String>,
    pub language: Option<String>,
    /// The title in its own language (`葬送のフリーレン`).
    pub native_title: Option<String>,
    pub romaji_title: Option<String>,
    pub english_title: Option<String>,
    pub synonyms: Vec<String>,
    pub studios: Vec<String>,
    pub networks: Vec<String>,
    pub ratings: Vec<Rating>,
    pub certification: Option<String>,
    pub tagline: Option<String>,
    pub awards: Option<String>,
}

impl TitleInfo {
    /// [`TitleInfo::fill`] by value.
    pub fn filled(mut self, other: TitleInfo) -> Self {
        self.fill(other);
        self
    }

    /// Fills what `self` lacks from `other` (ratings: the sources `self` has no score from).
    pub fn fill(&mut self, other: TitleInfo) {
        macro_rules! opt {
            ($($f:ident),*) => { $( if self.$f.is_none() { self.$f = other.$f; } )* };
        }
        macro_rules! list {
            ($($f:ident),*) => { $( if self.$f.is_empty() { self.$f = other.$f; } )* };
        }
        opt!(
            format,
            episodes,
            seasons,
            episode_minutes,
            season,
            start_date,
            end_date,
            next_episode,
            source_material,
            country,
            language,
            native_title,
            romaji_title,
            english_title,
            certification,
            tagline,
            awards
        );
        list!(synonyms, studios, networks);
        for r in other.ratings {
            if !self.ratings.iter().any(|x| x.source == r.source) {
                self.ratings.push(r);
            }
        }
    }
}

/// What the page gets on top of the meta.
#[derive(Debug, Clone, Default)]
pub struct Extras {
    pub cast: Vec<CastMember>,
    pub directors: Vec<String>,
    pub writers: Vec<String>,
    pub logo_url: Option<String>,
    pub seasons: Vec<SeasonArt>,
    /// The full-size poster and backdrop for the title page (cards keep the small one).
    pub poster_url: Option<String>,
    pub backdrop_url: Option<String>,
    pub info: TitleInfo,
    /// Pages on other sites (IMDb, TMDB, TVDB…) found on the way.
    pub links: Vec<Link>,
}

impl Extras {
    /// Fills what `self` lacks from `other`.
    pub fn merge(&mut self, other: Extras) {
        if self.cast.is_empty() {
            self.cast = other.cast;
        }
        if self.directors.is_empty() {
            self.directors = other.directors;
        }
        if self.writers.is_empty() {
            self.writers = other.writers;
        }
        if self.seasons.is_empty() {
            self.seasons = other.seasons;
        }
        self.logo_url = self.logo_url.take().or(other.logo_url);
        self.poster_url = self.poster_url.take().or(other.poster_url);
        self.backdrop_url = self.backdrop_url.take().or(other.backdrop_url);
        self.info.fill(other.info);
        for l in other.links {
            if !self.links.iter().any(|x| x.label == l.label) {
                self.links.push(l);
            }
        }
    }
}

fn text(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

/// "Season 3" and "Specials" say nothing the card doesn't: only real names are kept.
fn season_name(name: Option<String>, number: i32) -> Option<String> {
    let n = name?;
    let lower = n.to_lowercase();
    let generic = lower == format!("season {number}") || lower == "specials" || lower == format!("series {number}");
    (!generic).then_some(n)
}

fn dedupe(list: Vec<String>) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for s in list {
        if !out.iter().any(|x| x.eq_ignore_ascii_case(&s)) {
            out.push(s);
        }
    }
    out
}

fn names(v: &Value) -> Vec<String> {
    v.as_array()
        .into_iter()
        .flatten()
        .filter_map(|x| text(x, "name"))
        .collect()
}

/// A score on `scale` as a rating out of 10 (one decimal).
fn rating(value: Option<f64>, scale: f64, source: &str) -> Option<Rating> {
    value.filter(|v| *v > 0.0).map(|v| Rating {
        value: (v / scale * 100.0).round() / 10.0,
        source: source.into(),
    })
}

/// `SCREAMING_CASE` enum → `Sentence case` (`LIGHT_NOVEL` → `Light novel`); short codes stay (`TV`, `OVA`).
fn enum_text(raw: Option<&str>) -> Option<String> {
    let r = raw?.trim();
    if r.is_empty() {
        return None;
    }
    Some(match r {
        "TV" | "OVA" | "ONA" => r.to_string(),
        "TV_SHORT" => "TV short".into(),
        "MUSIC" => "Music video".into(),
        _ => {
            let lower = r.replace('_', " ").to_lowercase();
            let mut c = lower.chars();
            c.next()
                .map(|f| f.to_uppercase().collect::<String>() + c.as_str())
                .unwrap_or_default()
        }
    })
}

fn country_name(code: &str) -> String {
    match code {
        "JP" => "Japan",
        "KR" => "South Korea",
        "CN" => "China",
        "TW" => "Taiwan",
        "US" => "United States",
        "GB" => "United Kingdom",
        "FR" => "France",
        "DE" => "Germany",
        "CA" => "Canada",
        "ES" => "Spain",
        "IT" => "Italy",
        "IN" => "India",
        _ => return code.to_string(),
    }
    .to_string()
}

fn language_name(code: &str) -> String {
    match code {
        "en" => "English",
        "ja" => "Japanese",
        "ko" => "Korean",
        "zh" | "cn" => "Chinese",
        "fr" => "French",
        "de" => "German",
        "es" => "Spanish",
        "it" => "Italian",
        "pt" => "Portuguese",
        "hi" => "Hindi",
        "nl" => "Dutch",
        "sv" => "Swedish",
        "da" => "Danish",
        "no" => "Norwegian",
        "pl" => "Polish",
        "ru" => "Russian",
        "tr" => "Turkish",
        "th" => "Thai",
        _ => return code.to_string(),
    }
    .to_string()
}

/// AniList's fuzzy date as ISO, as far as it is known.
fn fuzzy_date(v: &Value) -> Option<String> {
    let y = v["year"].as_i64()?;
    Some(match (v["month"].as_i64(), v["day"].as_i64()) {
        (Some(m), Some(d)) => format!("{y:04}-{m:02}-{d:02}"),
        (Some(m), None) => format!("{y:04}-{m:02}"),
        _ => format!("{y:04}"),
    })
}

fn date(v: &Value, key: &str) -> Option<String> {
    text(v, key).map(|d| d.chars().take(10).collect())
}

/// TMDB's `/{movie|tv}/{id}?append_to_response=credits,images,release_dates|content_ratings`.
pub fn parse_tmdb(root: &Value) -> Extras {
    let img = |path: Option<String>, size: &str| path.map(|p| format!("{TMDB_IMG}{size}{p}"));
    let cast = root["credits"]["cast"]
        .as_array()
        .into_iter()
        .flatten()
        .take(30)
        .filter_map(|c| {
            Some(CastMember {
                name: text(c, "name")?,
                role: text(c, "character"),
                photo_url: img(text(c, "profile_path"), "w185"),
            })
        })
        .collect();
    let crew: Vec<&Value> = root["credits"]["crew"].as_array().into_iter().flatten().collect();
    let jobs = |wanted: &[&str]| -> Vec<String> {
        dedupe(
            crew.iter()
                .filter(|c| text(c, "job").is_some_and(|j| wanted.contains(&j.as_str())))
                .filter_map(|c| text(c, "name"))
                .collect(),
        )
    };
    let mut writers = jobs(&["Screenplay", "Writer", "Story", "Novel"]);
    // A show's creators are its writers here (TV credits rarely list a "Writer" for the whole show).
    let creators: Vec<String> = root["created_by"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|c| text(c, "name"))
        .collect();
    if !creators.is_empty() {
        writers = dedupe([creators, writers].concat());
    }
    let logos: Vec<&Value> = root["images"]["logos"].as_array().into_iter().flatten().collect();
    let logo = logos
        .iter()
        .find(|l| text(l, "iso_639_1").as_deref() == Some("en"))
        .or_else(|| logos.iter().find(|l| l["iso_639_1"].is_null()))
        .or_else(|| logos.first())
        .and_then(|l| text(l, "file_path"));
    let seasons = root["seasons"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|s| {
            let number = s["season_number"].as_i64()? as i32;
            Some(SeasonArt {
                number,
                name: season_name(text(s, "name"), number),
                poster_url: img(text(s, "poster_path"), "w342"),
            })
        })
        .collect();
    let is_tv = root.get("first_air_date").is_some() || root.get("number_of_seasons").is_some();
    let us = |list: &Value| -> Option<Value> {
        list["results"]
            .as_array()?
            .iter()
            .find(|r| text(r, "iso_3166_1").as_deref() == Some("US"))
            .cloned()
    };
    let certification = if is_tv {
        us(&root["content_ratings"]).and_then(|r| text(&r, "rating"))
    } else {
        us(&root["release_dates"]).and_then(|r| {
            r["release_dates"]
                .as_array()?
                .iter()
                .find_map(|d| text(d, "certification"))
        })
    };
    let next = &root["next_episode_to_air"];
    let original = text(root, if is_tv { "original_name" } else { "original_title" });
    let shown = text(root, if is_tv { "name" } else { "title" });
    let ended = matches!(text(root, "status").as_deref(), Some("Ended" | "Canceled"));
    let info = TitleInfo {
        episodes: root["number_of_episodes"].as_u64().map(|n| n as u32),
        seasons: root["number_of_seasons"].as_u64().map(|n| n as u32),
        episode_minutes: root["runtime"]
            .as_u64()
            .or_else(|| root["episode_run_time"][0].as_u64())
            .filter(|m| *m > 0)
            .map(|m| m as u32),
        start_date: date(root, if is_tv { "first_air_date" } else { "release_date" }),
        end_date: if is_tv && ended {
            date(root, "last_air_date")
        } else {
            None
        },
        next_episode: next["episode_number"].as_f64().map(|number| NextAiring {
            number,
            season: next["season_number"].as_f64(),
            date: date(next, "air_date"),
            ..Default::default()
        }),
        country: root["origin_country"][0]
            .as_str()
            .map(country_name)
            .or_else(|| text(&root["production_countries"][0], "name")),
        language: text(root, "original_language").map(|l| language_name(&l)),
        native_title: original.filter(|o| Some(o) != shown.as_ref()),
        studios: names(&root["production_companies"]).into_iter().take(3).collect(),
        networks: names(&root["networks"]).into_iter().take(3).collect(),
        ratings: rating(root["vote_average"].as_f64(), 10.0, "TMDB")
            .into_iter()
            .collect(),
        certification,
        tagline: text(root, "tagline"),
        ..Default::default()
    };
    Extras {
        cast,
        directors: jobs(&["Director"]),
        writers: writers.into_iter().take(6).collect(),
        logo_url: img(logo, "w500"),
        seasons,
        poster_url: img(text(root, "poster_path"), "w780"),
        backdrop_url: img(text(root, "backdrop_path"), "original"),
        info,
        links: root["id"]
            .as_i64()
            .map(|id| Link {
                label: "TMDB".into(),
                url: format!("https://www.themoviedb.org/{}/{id}", if is_tv { "tv" } else { "movie" }),
            })
            .into_iter()
            .collect(),
    }
}

/// TVmaze's `/shows/{id}?embed[]=cast&embed[]=seasons&embed[]=nextepisode`.
pub fn parse_tvmaze(root: &Value) -> Extras {
    let e = &root["_embedded"];
    let cast = e["cast"]
        .as_array()
        .into_iter()
        .flatten()
        .take(30)
        .filter_map(|c| {
            let person = &c["person"];
            Some(CastMember {
                name: text(person, "name")?,
                role: text(&c["character"], "name"),
                photo_url: text(&person["image"], "medium"),
            })
        })
        .collect();
    let seasons = e["seasons"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|s| {
            let number = s["number"].as_i64()? as i32;
            Some(SeasonArt {
                number,
                name: season_name(text(s, "name"), number),
                poster_url: text(&s["image"], "medium"),
            })
        })
        .collect();
    let next = &e["nextepisode"];
    let channel = if root["network"].is_object() {
        &root["network"]
    } else {
        &root["webChannel"]
    };
    let info = TitleInfo {
        episode_minutes: root["averageRuntime"]
            .as_u64()
            .or_else(|| root["runtime"].as_u64())
            .map(|m| m as u32),
        start_date: text(root, "premiered"),
        end_date: text(root, "ended"),
        next_episode: next["number"].as_f64().map(|number| NextAiring {
            number,
            season: next["season"].as_f64(),
            at_ms: text(next, "airstamp")
                .and_then(|t| chrono::DateTime::parse_from_rfc3339(&t).ok())
                .map(|t| t.timestamp_millis() as f64),
            date: text(next, "airdate"),
        }),
        country: text(&channel["country"], "name"),
        language: text(root, "language"),
        networks: text(channel, "name").into_iter().collect(),
        ratings: rating(root["rating"]["average"].as_f64(), 10.0, "TVmaze")
            .into_iter()
            .collect(),
        ..Default::default()
    };
    Extras {
        cast,
        seasons,
        poster_url: text(&root["image"], "original"),
        info,
        links: root["externals"]["thetvdb"]
            .as_i64()
            .map(|id| Link {
                label: "TVDB".into(),
                url: format!("https://thetvdb.com/dereferrer/series/{id}"),
            })
            .into_iter()
            .collect(),
        ..Default::default()
    }
}

/// AniList's `characters` and `staff` edges.
pub fn parse_anilist(media: &Value) -> Extras {
    let role = |r: Option<String>| {
        r.map(|r| match r.as_str() {
            "MAIN" => "Main".to_string(),
            "SUPPORTING" => "Supporting".to_string(),
            "BACKGROUND" => "Background".to_string(),
            _ => r,
        })
    };
    let cast = media["characters"]["edges"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|c| {
            Some(CastMember {
                name: text(&c["node"]["name"], "full")?,
                role: role(text(c, "role")),
                photo_url: text(&c["node"]["image"], "large").or_else(|| text(&c["node"]["image"], "medium")),
            })
        })
        .collect();
    let staff: Vec<(String, String)> = media["staff"]["edges"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|s| Some((text(s, "role")?, text(&s["node"]["name"], "full")?)))
        .collect();
    let with = |words: &[&str]| -> Vec<String> {
        dedupe(
            staff
                .iter()
                .filter(|(r, _)| words.iter().any(|w| r.to_lowercase().starts_with(w)))
                .map(|(_, n)| n.clone())
                .collect(),
        )
    };
    let t = &media["title"];
    let romaji = text(t, "romaji");
    let english = text(t, "english").filter(|e| Some(e) != romaji.as_ref());
    let next = &media["nextAiringEpisode"];
    let info = TitleInfo {
        format: enum_text(media["format"].as_str()),
        episodes: media["episodes"].as_u64().map(|n| n as u32),
        episode_minutes: media["duration"].as_u64().map(|n| n as u32),
        season: match (enum_text(media["season"].as_str()), media["seasonYear"].as_i64()) {
            (Some(s), Some(y)) => Some(format!("{s} {y}")),
            _ => None,
        },
        start_date: fuzzy_date(&media["startDate"]),
        end_date: fuzzy_date(&media["endDate"]),
        next_episode: next["episode"].as_f64().map(|number| NextAiring {
            number,
            at_ms: next["airingAt"].as_f64().map(|s| s * 1000.0),
            ..Default::default()
        }),
        source_material: enum_text(media["source"].as_str()),
        country: media["countryOfOrigin"].as_str().map(country_name),
        native_title: text(t, "native"),
        romaji_title: romaji,
        english_title: english,
        synonyms: media["synonyms"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .map(str::to_string)
            .take(4)
            .collect(),
        studios: names(&media["studios"]["nodes"]),
        ratings: rating(
            media["averageScore"].as_f64().or_else(|| media["meanScore"].as_f64()),
            100.0,
            "AniList",
        )
        .into_iter()
        .collect(),
        ..Default::default()
    };
    Extras {
        cast,
        directors: with(&["director"]),
        writers: with(&["original creator", "original story", "series composition", "script"])
            .into_iter()
            .take(6)
            .collect(),
        poster_url: text(&media["coverImage"], "extraLarge").or_else(|| text(&media["coverImage"], "large")),
        backdrop_url: text(media, "bannerImage"),
        info,
        ..Default::default()
    }
}

/// ani.zip's mappings: TVDB fanart (a full 16:9 backdrop, unlike AniList's banner strip) and the title's pages on
/// other sites.
pub fn parse_anizip(root: &Value) -> Extras {
    let image = |kind: &str| {
        root["images"]
            .as_array()
            .into_iter()
            .flatten()
            .find(|i| text(i, "coverType").as_deref() == Some(kind))
            .and_then(|i| text(i, "url"))
    };
    let m = &root["mappings"];
    let id = |key: &str| {
        m.get(key)
            .and_then(|v| {
                v.as_i64()
                    .map(|n| n.to_string())
                    .or_else(|| v.as_str().map(str::to_string))
            })
            .filter(|s| !s.is_empty())
    };
    let movie = text(m, "type").as_deref() == Some("MOVIE");
    let links = [
        (
            "IMDb",
            id("imdb_id").map(|i| format!("https://www.imdb.com/title/{i}/")),
        ),
        (
            "TMDB",
            id("themoviedb_id")
                .map(|i| format!("https://www.themoviedb.org/{}/{i}", if movie { "movie" } else { "tv" })),
        ),
        (
            "TVDB",
            id("thetvdb_id").map(|i| format!("https://thetvdb.com/dereferrer/series/{i}")),
        ),
        ("Kitsu", id("kitsu_id").map(|i| format!("https://kitsu.app/anime/{i}"))),
        ("AniDB", id("anidb_id").map(|i| format!("https://anidb.net/anime/{i}"))),
    ]
    .into_iter()
    .filter_map(|(label, url)| {
        Some(Link {
            label: label.into(),
            url: url?,
        })
    })
    .collect();
    Extras {
        backdrop_url: image("Fanart"),
        links,
        ..Default::default()
    }
}

async fn get_json(state: &MediaState, url: String) -> Option<Value> {
    let mut request = yorin_net::Request::get(url).header("Accept", "application/json");
    request.timeout = Some(Duration::from_secs(10));
    let r = state.net.send(request).await.ok()?;
    if !(200..300).contains(&r.status) {
        return None;
    }
    serde_json::from_slice(&r.body).ok()
}

fn tmdb_key() -> Option<String> {
    super::Keychain
        .get(crate::tracking::discover::TMDB_ACCOUNT)
        .filter(|k| !k.trim().is_empty())
}

async fn tmdb(state: &MediaState, key: &str, is_tv: bool, imdb: Option<&str>, tmdb_id: Option<i64>) -> Option<Extras> {
    let path = if is_tv { "tv" } else { "movie" };
    let id = match tmdb_id {
        Some(id) => id,
        None => {
            let found = get_json(
                state,
                format!("{TMDB}/find/{}?api_key={key}&external_source=imdb_id", imdb?),
            )
            .await?;
            found[if is_tv { "tv_results" } else { "movie_results" }][0]["id"].as_i64()?
        }
    };
    let root = get_json(
        state,
        format!(
            "{TMDB}/{path}/{id}?api_key={key}&append_to_response=credits,images,{}&include_image_language=en,null",
            if is_tv { "content_ratings" } else { "release_dates" }
        ),
    )
    .await?;
    Some(parse_tmdb(&root))
}

async fn tvmaze(state: &MediaState, imdb: &str) -> Option<Extras> {
    let show = get_json(state, format!("{TVMAZE}/lookup/shows?imdb={imdb}")).await?;
    let id = show["id"].as_i64()?;
    let root = get_json(
        state,
        format!("{TVMAZE}/shows/{id}?embed[]=cast&embed[]=seasons&embed[]=nextepisode"),
    )
    .await?;
    Some(parse_tvmaze(&root))
}

/// Movies and TV from the add-ons: TMDB when there is a key, then TVmaze for shows (cast and seasons TMDB didn't give).
pub async fn stremio_extras(state: &MediaState, is_tv: bool, imdb: Option<&str>, tmdb_id: Option<i64>) -> Extras {
    let mut out = match tmdb_key() {
        Some(key) => tmdb(state, &key, is_tv, imdb, tmdb_id).await.unwrap_or_default(),
        None => Extras::default(),
    };
    // TVmaze also knows the network and the next episode's air time: asked for every show.
    if is_tv {
        if let Some(imdb) = imdb {
            if let Some(maze) = tvmaze(state, imdb).await {
                out.merge(maze);
            }
        }
    }
    out
}

/// An anime's characters, staff, facts and full-size art from AniList, with ani.zip's fanart and links.
pub async fn anilist_extras(state: &MediaState, anilist_id: i64) -> Extras {
    let q = "query ($id: Int) { Media(id: $id, type: ANIME) { \
             title { romaji english native } synonyms format episodes duration season seasonYear \
             startDate { year month day } endDate { year month day } source countryOfOrigin averageScore meanScore \
             coverImage { extraLarge large } bannerImage nextAiringEpisode { episode airingAt } \
             studios(isMain: true) { nodes { name } } \
             characters(sort: [ROLE, RELEVANCE, ID], perPage: 18) { edges { role node { name { full } image { large medium } } } } \
             staff(sort: [RELEVANCE, ID], perPage: 12) { edges { role node { name { full } } } } } }";
    let (answer, zip) = futures_util::future::join(
        super::anilist::query(state, q, json!({ "id": anilist_id })),
        get_json(state, format!("{ANIZIP}?anilist_id={anilist_id}")),
    )
    .await;
    let mut out = match answer {
        Ok(data) => parse_anilist(&data["Media"]),
        Err(_) => Extras::default(),
    };
    if let Some(zip) = zip {
        // The fanart fills the hero; AniList's banner is a thin strip that blurs when it is cropped to it.
        let zip = parse_anizip(&zip);
        out.backdrop_url = zip.backdrop_url.or(out.backdrop_url.take());
        out.links = zip.links;
    }
    out
}

/// The AniList id behind another site's id (`kitsu_id`, `mal_id`, `imdb_id`), from ani.zip.
pub async fn anilist_id_from(state: &MediaState, key: &str, value: &str) -> Option<i64> {
    let root = get_json(
        state,
        format!(
            "{ANIZIP}?{key}={}",
            url::form_urlencoded::byte_serialize(value.as_bytes()).collect::<String>()
        ),
    )
    .await?;
    root["mappings"]["anilist_id"].as_i64()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tmdb_cast_crew_logo_and_seasons() {
        let root = json!({
            "created_by": [{ "name": "Vince Gilligan" }],
            "credits": {
                "cast": [
                    { "name": "Bryan Cranston", "character": "Walter White", "profile_path": "/b.jpg" },
                    { "name": "Aaron Paul", "character": "", "profile_path": null }
                ],
                "crew": [
                    { "name": "Ann Director", "job": "Director" },
                    { "name": "Ann Director", "job": "Director" },
                    { "name": "Will Writer", "job": "Screenplay" },
                    { "name": "Ed Editor", "job": "Editor" }
                ]
            },
            "images": { "logos": [
                { "iso_639_1": "de", "file_path": "/de.png" },
                { "iso_639_1": "en", "file_path": "/en.png" }
            ] },
            "seasons": [
                { "season_number": 0, "name": "Specials", "poster_path": "/s0.jpg" },
                { "season_number": 1, "name": "Season 1", "poster_path": "/s1.jpg" },
                { "season_number": 2, "name": "The Return", "poster_path": null }
            ]
        });
        let e = parse_tmdb(&root);
        assert_eq!(e.cast.len(), 2);
        assert_eq!(e.cast[0].role.as_deref(), Some("Walter White"));
        assert_eq!(
            e.cast[0].photo_url.as_deref(),
            Some("https://image.tmdb.org/t/p/w185/b.jpg")
        );
        assert_eq!(e.cast[1].role, None);
        assert_eq!(e.directors, vec!["Ann Director"]);
        assert_eq!(e.writers, vec!["Vince Gilligan", "Will Writer"]);
        assert_eq!(e.logo_url.as_deref(), Some("https://image.tmdb.org/t/p/w500/en.png"));
        assert_eq!(e.seasons.len(), 3);
        assert_eq!(e.seasons[0].name, None);
        assert_eq!(e.seasons[1].name, None);
        assert_eq!(e.seasons[2].name.as_deref(), Some("The Return"));
        assert_eq!(e.seasons[2].poster_url, None);
    }

    #[test]
    fn tvmaze_cast_and_seasons() {
        let root = json!({ "_embedded": {
            "cast": [{ "person": { "name": "Bryan Cranston", "image": { "medium": "https://m/b.jpg" } },
                       "character": { "name": "Walter White" } }],
            "seasons": [{ "number": 1, "name": "", "image": { "medium": "https://m/s1.jpg" } }]
        } });
        let e = parse_tvmaze(&root);
        assert_eq!(e.cast[0].name, "Bryan Cranston");
        assert_eq!(e.cast[0].role.as_deref(), Some("Walter White"));
        assert_eq!(e.cast[0].photo_url.as_deref(), Some("https://m/b.jpg"));
        assert_eq!(e.seasons[0].number, 1);
        assert_eq!(e.seasons[0].poster_url.as_deref(), Some("https://m/s1.jpg"));
    }

    #[test]
    fn anilist_characters_and_staff() {
        let media = json!({
            "characters": { "edges": [
                { "role": "MAIN", "node": { "name": { "full": "Frieren" }, "image": { "medium": "https://a/f.jpg" } } }
            ] },
            "staff": { "edges": [
                { "role": "Director", "node": { "name": { "full": "Keiichirou Saitou" } } },
                { "role": "Original Creator (Story)", "node": { "name": { "full": "Kanehito Yamada" } } },
                { "role": "Music", "node": { "name": { "full": "Evan Call" } } }
            ] }
        });
        let e = parse_anilist(&media);
        assert_eq!(e.cast[0].role.as_deref(), Some("Main"));
        assert_eq!(e.directors, vec!["Keiichirou Saitou"]);
        assert_eq!(e.writers, vec!["Kanehito Yamada"]);
    }

    #[test]
    fn anilist_info_and_full_size_art() {
        let media = json!({
            "title": { "romaji": "Sousou no Frieren", "english": "Frieren: Beyond Journey's End", "native": "葬送のフリーレン" },
            "synonyms": ["Frieren at the Funeral"], "format": "TV", "episodes": 28, "duration": 24,
            "season": "FALL", "seasonYear": 2023,
            "startDate": { "year": 2023, "month": 9, "day": 29 }, "endDate": { "year": 2024, "month": 3, "day": null },
            "source": "MANGA", "countryOfOrigin": "JP", "averageScore": 89,
            "coverImage": { "extraLarge": "https://a/xl.jpg", "large": "https://a/l.jpg" },
            "bannerImage": "https://a/banner.jpg",
            "nextAiringEpisode": { "episode": 5, "airingAt": 1700000000 },
            "studios": { "nodes": [{ "name": "Madhouse" }] }
        });
        let e = parse_anilist(&media);
        assert_eq!(e.poster_url.as_deref(), Some("https://a/xl.jpg"));
        assert_eq!(e.backdrop_url.as_deref(), Some("https://a/banner.jpg"));
        let i = e.info;
        assert_eq!(i.format.as_deref(), Some("TV"));
        assert_eq!(i.season.as_deref(), Some("Fall 2023"));
        assert_eq!(i.start_date.as_deref(), Some("2023-09-29"));
        assert_eq!(i.end_date.as_deref(), Some("2024-03"));
        assert_eq!(i.source_material.as_deref(), Some("Manga"));
        assert_eq!(i.country.as_deref(), Some("Japan"));
        assert_eq!(i.native_title.as_deref(), Some("葬送のフリーレン"));
        assert_eq!(i.studios, vec!["Madhouse"]);
        assert_eq!(i.ratings[0].value, 8.9);
        assert_eq!(i.ratings[0].source, "AniList");
        let next = i.next_episode.unwrap();
        assert_eq!(next.number, 5.0);
        assert_eq!(next.at_ms, Some(1_700_000_000_000.0));
        assert_eq!(enum_text(Some("LIGHT_NOVEL")).as_deref(), Some("Light novel"));
    }

    #[test]
    fn anizip_fanart_and_links() {
        let root = json!({
            "images": [
                { "coverType": "Banner", "url": "https://t/banner.jpg" },
                { "coverType": "Fanart", "url": "https://t/fanart.jpg" }
            ],
            "mappings": { "type": "TV", "imdb_id": "tt22248376", "themoviedb_id": "209867", "thetvdb_id": 424536,
                          "kitsu_id": 46474, "anidb_id": null }
        });
        let e = parse_anizip(&root);
        assert_eq!(e.backdrop_url.as_deref(), Some("https://t/fanart.jpg"));
        let labels: Vec<&str> = e.links.iter().map(|l| l.label.as_str()).collect();
        assert_eq!(labels, ["IMDb", "TMDB", "TVDB", "Kitsu"]);
        assert_eq!(e.links[1].url, "https://www.themoviedb.org/tv/209867");
    }

    #[test]
    fn tmdb_info_certification_and_art() {
        let movie = json!({
            "id": 27205, "title": "Inception", "original_title": "Inception", "release_date": "2010-07-15",
            "runtime": 148, "vote_average": 8.369, "original_language": "en", "origin_country": ["US"],
            "poster_path": "/p.jpg", "backdrop_path": "/b.jpg", "tagline": "Your mind is the scene of the crime.",
            "production_companies": [{ "name": "Legendary" }, { "name": "Syncopy" }],
            "release_dates": { "results": [
                { "iso_3166_1": "DE", "release_dates": [{ "certification": "12" }] },
                { "iso_3166_1": "US", "release_dates": [{ "certification": "" }, { "certification": "PG-13" }] }
            ] }
        });
        let e = parse_tmdb(&movie);
        assert_eq!(e.poster_url.as_deref(), Some("https://image.tmdb.org/t/p/w780/p.jpg"));
        assert_eq!(
            e.backdrop_url.as_deref(),
            Some("https://image.tmdb.org/t/p/original/b.jpg")
        );
        assert_eq!(e.info.certification.as_deref(), Some("PG-13"));
        assert_eq!(e.info.ratings[0].value, 8.4);
        assert_eq!(e.info.native_title, None);
        assert_eq!(e.info.language.as_deref(), Some("English"));
        assert_eq!(e.info.country.as_deref(), Some("United States"));
        assert_eq!(e.info.episode_minutes, Some(148));
        assert_eq!(e.links[0].url, "https://www.themoviedb.org/movie/27205");

        let show = json!({
            "id": 1396, "name": "Breaking Bad", "original_name": "Breaking Bad", "first_air_date": "2008-01-20",
            "last_air_date": "2013-09-29", "status": "Ended", "number_of_seasons": 5, "number_of_episodes": 62,
            "episode_run_time": [47], "networks": [{ "name": "AMC" }],
            "content_ratings": { "results": [{ "iso_3166_1": "US", "rating": "TV-MA" }] },
            "next_episode_to_air": null
        });
        let i = parse_tmdb(&show).info;
        assert_eq!(i.certification.as_deref(), Some("TV-MA"));
        assert_eq!(i.end_date.as_deref(), Some("2013-09-29"));
        assert_eq!(i.networks, vec!["AMC"]);
        assert_eq!(
            (i.seasons, i.episodes, i.episode_minutes),
            (Some(5), Some(62), Some(47))
        );
    }

    #[test]
    fn tvmaze_next_episode_and_network() {
        let root = json!({
            "premiered": "2022-01-01", "averageRuntime": 50, "language": "English",
            "rating": { "average": 8.1 }, "image": { "original": "https://m/orig.jpg" },
            "network": { "name": "HBO", "country": { "name": "United States" } },
            "externals": { "thetvdb": 12 },
            "_embedded": { "nextepisode": { "season": 2, "number": 3, "airstamp": "2026-12-12T02:00:00+00:00" } }
        });
        let e = parse_tvmaze(&root);
        assert_eq!(e.poster_url.as_deref(), Some("https://m/orig.jpg"));
        assert_eq!(e.info.networks, vec!["HBO"]);
        assert_eq!(e.info.ratings[0].source, "TVmaze");
        let next = e.info.next_episode.unwrap();
        assert_eq!((next.season, next.number), (Some(2.0), 3.0));
        assert_eq!(next.at_ms, Some(1_797_040_800_000.0));
    }

    #[test]
    fn info_fill_keeps_what_is_there() {
        let mut a = TitleInfo {
            country: Some("Japan".into()),
            ratings: vec![Rating {
                value: 8.0,
                source: "IMDb".into(),
            }],
            ..Default::default()
        };
        a.fill(TitleInfo {
            country: Some("US".into()),
            format: Some("TV".into()),
            ratings: vec![
                Rating {
                    value: 9.0,
                    source: "IMDb".into(),
                },
                Rating {
                    value: 8.9,
                    source: "AniList".into(),
                },
            ],
            ..Default::default()
        });
        assert_eq!(a.country.as_deref(), Some("Japan"));
        assert_eq!(a.format.as_deref(), Some("TV"));
        assert_eq!(a.ratings.len(), 2);
        assert_eq!(a.ratings[0].value, 8.0);
    }
}
