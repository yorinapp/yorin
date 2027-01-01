//! "See all": one Home or Discover row as a filtered, paged grid (`docs/see-all.md`). The rules are
//! `yorin_track::see_all`; this asks the row's source for a page. Pages are cached like the rows, and a failed
//! request with no cached copy is an error the page offers to retry.

use std::sync::Arc;

use serde::{de::DeserializeOwned, Deserialize, Serialize};
use specta::Type;
use tauri::State;
use yorin_stremio::{manifest::Catalog, AddonRef};
use yorin_track::{
    anilist, discover as tdiscover,
    model::{iso_date, now_ms, Kind, SearchHit, TrackerId},
    see_all::{self as rules, Filters, GenreSource},
};

use super::{
    discover::{card, discover_because, season_now, DiscoverCard, TTL},
    TrackingState,
};
use crate::{
    commands::AppError,
    media::{commands as media, MediaState},
};

type St<'a> = State<'a, Arc<TrackingState>>;
type Media<'a> = State<'a, Arc<MediaState>>;

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SeeAllOption {
    pub id: String,
    pub label: String,
}

/// The page's header and the filter capsules its row has. An empty list means no capsule.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SeeAllInfo {
    pub title: String,
    /// Who the list is from ("Trakt", "AniList", the add-on).
    pub source: String,
    pub sorts: Vec<SeeAllOption>,
    pub kinds: Vec<SeeAllOption>,
    /// The row's own sort and type, selected on opening.
    pub sort: String,
    pub kind: String,
    pub genres: Vec<SeeAllOption>,
    pub seasons: Vec<SeeAllOption>,
    pub formats: Vec<SeeAllOption>,
    /// The season and year the row opens with ("This season").
    pub season: Option<String>,
    pub year: Option<u32>,
    pub years: Vec<u32>,
    pub decades: Vec<u32>,
    /// Picking a year clears the genre and the other way round.
    pub exclusive: bool,
}

#[derive(Debug, Clone, Default, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SeeAllFilters {
    pub sort: Option<String>,
    pub kind: Option<String>,
    pub year: Option<u32>,
    pub decade: Option<u32>,
    pub genre: Option<String>,
    pub season: Option<String>,
    pub format: Option<String>,
    /// The time, format and genre filters are the user's: the row's preset no longer applies.
    pub custom: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SeeAllPage {
    pub items: Vec<DiscoverCard>,
    pub more: bool,
    /// Rows the source sent; add-on catalogs skip the sum of these.
    pub received: u32,
}

/// What a row id stands for.
enum Row {
    AniList {
        kind: Kind,
        list: &'static str,
    },
    Trakt {
        list: &'static str,
        kind: &'static str,
    },
    Tmdb,
    Because,
    /// An add-on catalog; `cinemeta` has its own filters.
    Catalog {
        addon: Box<AddonRef>,
        catalog: Catalog,
        cinemeta: bool,
    },
}

fn resolve(media_state: &Arc<MediaState>, mode: &str, row: &str) -> Result<Row, AppError> {
    let kind = if mode == "manga" { Kind::Manga } else { Kind::Anime };
    let anilist = |list| Ok(Row::AniList { kind, list });
    let trakt = |list, kind| Ok(Row::Trakt { list, kind });
    match row {
        "trending" => anilist("trending"),
        "season" => anilist("season"),
        "upcoming" => anilist("upcoming"),
        "popular" => anilist("popular"),
        "top" => anilist("top"),
        "trending-shows" => trakt("trending", "show"),
        "trending-movies" => trakt("trending", "movie"),
        "anticipated-movies" => trakt("anticipated", "movie"),
        "recs-shows" => trakt("recommendations", "show"),
        "recs-movies" => trakt("recommendations", "movie"),
        "tmdb-upcoming" => Ok(Row::Tmdb),
        "because" => Ok(Row::Because),
        _ => {
            let (addon, catalog) = media::catalog_row(media_state, row)?;
            let cinemeta =
                addon.manifest.id == rules::CINEMETA_ID && matches!(catalog.id.as_str(), "top" | "imdbRating");
            Ok(Row::Catalog {
                addon: Box::new(addon),
                catalog,
                cinemeta,
            })
        }
    }
}

fn label(id: &str) -> &'static str {
    match id {
        "trending" => "Trending",
        "popular" => "Popular",
        "anticipated" => "Anticipated",
        "newest" => "Newest",
        "score" | "rating" => "Top rated",
        "movie" => "Movies",
        "show" => "Shows",
        _ => "",
    }
}

fn options(ids: &[&str]) -> Vec<SeeAllOption> {
    ids.iter()
        .map(|id| SeeAllOption {
            id: (*id).into(),
            label: label(id).into(),
        })
        .collect()
}

fn genre_options(source: GenreSource) -> Vec<SeeAllOption> {
    rules::genre_menu(source)
        .into_iter()
        .map(|(id, label)| SeeAllOption {
            id: id.into(),
            label: label.into(),
        })
        .collect()
}

fn pairs(list: &[(&str, &str)]) -> Vec<SeeAllOption> {
    list.iter()
        .map(|(id, label)| SeeAllOption {
            id: (*id).into(),
            label: (*label).into(),
        })
        .collect()
}

/// The season and year a row opens with.
fn preset(list: &str) -> Option<(&'static str, u32)> {
    (list == "season").then(|| {
        let (season, year) = season_now();
        (season, year as u32)
    })
}

fn current_year() -> u32 {
    iso_date(now_ms())
        .and_then(|d| d.get(..4).and_then(|y| y.parse().ok()))
        .unwrap_or(2027)
}

/// The header and filters of a row's See all page.
#[tauri::command]
#[specta::specta]
pub async fn discover_see_all_info(
    state: St<'_>,
    media_state: Media<'_>,
    mode: String,
    row: String,
) -> Result<SeeAllInfo, AppError> {
    let found = resolve(media_state.inner(), &mode, &row)?;
    let (title, source, source_id, list, sort, kind) = match &found {
        Row::AniList { kind, list } => {
            let (title, sort) = match *list {
                "trending" => ("Trending now", "trending"),
                "season" => ("This season", "popular"),
                "upcoming" => ("Coming soon", "popular"),
                "popular" => ("Popular right now", "popular"),
                _ => ("All-time favourites", "score"),
            };
            let source_id = if *kind == Kind::Manga {
                "anilist-manga"
            } else {
                "anilist"
            };
            (title.to_string(), "AniList".into(), source_id, *list, sort, "")
        }
        Row::Trakt { list, kind } => {
            let title = match (*list, *kind) {
                ("trending", "show") => "Trending shows",
                ("trending", _) => "Trending movies",
                ("anticipated", _) => "Anticipated movies",
                (_, "show") => "Recommended shows",
                _ => "Recommended movies",
            };
            (title.into(), "Trakt".into(), "trakt", *list, *list, *kind)
        }
        Row::Tmdb => ("In cinemas soon".into(), "TMDB".into(), "tmdb", "upcoming", "", ""),
        Row::Because => {
            let seed = discover_because(state, mode.clone())
                .await?
                .into_iter()
                .find_map(|c| c.because);
            let title = seed.map_or_else(|| "Because you liked".into(), |s| format!("Because you liked {s}"));
            (title, "From what you track".into(), "because", "", "", "")
        }
        Row::Catalog {
            addon,
            catalog,
            cinemeta,
        } => {
            let title = if catalog.name.is_empty() {
                catalog.id.clone()
            } else {
                catalog.name.clone()
            };
            let what = if catalog.kind == "movie" { "Movies" } else { "Shows" };
            let sort = if catalog.id == "imdbRating" {
                "rating"
            } else {
                "popular"
            };
            let source_id = if *cinemeta { "cinemeta" } else { "addon" };
            (title, format!("{what} · {}", addon.name()), source_id, "", sort, "")
        }
    };
    let caps = rules::capabilities(source_id, list);
    let menu = rules::year_menu(current_year());
    let genres = match &found {
        // Other add-ons filter by their own genre names.
        Row::Catalog {
            catalog,
            cinemeta: false,
            ..
        } => catalog
            .genre_options()
            .into_iter()
            .map(|g| SeeAllOption {
                id: g.clone(),
                label: g,
            })
            .collect(),
        _ => caps.genre.map(genre_options).unwrap_or_default(),
    };
    let preset = preset(list);
    Ok(SeeAllInfo {
        title,
        source,
        sorts: options(caps.sorts),
        kinds: options(caps.kinds),
        sort: sort.into(),
        kind: kind.into(),
        genres,
        seasons: if caps.season {
            pairs(rules::ANILIST_SEASONS)
        } else {
            vec![]
        },
        formats: if caps.format {
            pairs(rules::ANILIST_FORMATS)
        } else {
            vec![]
        },
        season: preset.map(|(s, _)| s.into()),
        year: preset.map(|(_, y)| y),
        years: if caps.year {
            (menu.last_year..=menu.first_year).rev().collect()
        } else {
            vec![]
        },
        decades: if caps.decade { menu.decades } else { vec![] },
        exclusive: caps.exclusive,
    })
}

/// A page from the cache, or fetched and cached; on a failure the last copy, else the error.
async fn cached<T, F>(state: &TrackingState, key: &str, fetch: F) -> Result<T, AppError>
where
    T: Serialize + DeserializeOwned,
    F: std::future::Future<Output = yorin_track::Result<T>>,
{
    let key = format!("seeall:{key}");
    if let Some(v) = state.cached::<T>(&key, TTL) {
        return Ok(v);
    }
    match fetch.await {
        Ok(v) => {
            state.store(&key, &v);
            Ok(v)
        }
        Err(e) => state.stale(&key).ok_or_else(|| e.into()),
    }
}

fn cards(hits: &[SearchHit], kind: Kind) -> Vec<DiscoverCard> {
    hits.iter().map(|h| card(h, kind, None)).collect()
}

fn page_of(items: Vec<DiscoverCard>, more: bool, received: u32) -> SeeAllPage {
    SeeAllPage {
        items: rules::dedupe(items, |c| match &c.card {
            Some(m) => m.url.clone(),
            None => format!("{}|{}", c.url, c.title),
        }),
        more,
        received,
    }
}

/// One page of a row's full list. `page` is 1-based; `loaded` is the sum of `received` so far (add-on catalogs).
#[tauri::command]
#[specta::specta]
pub async fn discover_see_all(
    state: St<'_>,
    media_state: Media<'_>,
    mode: String,
    row: String,
    filters: SeeAllFilters,
    page: u32,
    loaded: u32,
) -> Result<SeeAllPage, AppError> {
    let page = page.max(1);
    let found = resolve(media_state.inner(), &mode, &row)?;
    let genre = filters.genre.clone().filter(|g| !g.is_empty());
    match found {
        Row::AniList { kind, list } => {
            let mut f = Filters {
                sort: filters.sort.unwrap_or_default(),
                year: filters.year,
                decade: filters.decade,
                genre,
                season: filters.season,
                format: filters.format,
                ..Default::default()
            };
            if let Some((season, year)) = preset(list).filter(|_| !filters.custom) {
                f.season = Some(season.into());
                f.year = Some(year);
            }
            let browse = rules::anilist_browse(&f, kind == Kind::Manga, list, page);
            let key = format!("al:{mode}:{browse:?}");
            let ctx = state.ctx();
            let hits: Vec<SearchHit> = cached(&state, &key, anilist::browse(&ctx, kind, &browse)).await?;
            let got = hits.len() as u32;
            Ok(page_of(
                cards(&hits, kind),
                rules::more(rules::ANILIST_PAGE, got, page, None),
                got,
            ))
        }
        Row::Trakt { list, kind } => {
            let f = Filters {
                sort: match filters.sort {
                    Some(s) if list != "recommendations" => s,
                    _ => list.into(),
                },
                kind: match filters.kind {
                    Some(k) if list != "recommendations" => k,
                    _ => kind.into(),
                },
                year: filters.year,
                decade: filters.decade,
                genre,
                ..Default::default()
            };
            let Some(url) = rules::trakt_url(&f, page) else {
                return Ok(page_of(vec![], false, 0));
            };
            let session = (list == "recommendations")
                .then(|| state.session(TrackerId::Trakt))
                .flatten();
            let user = session.as_ref().map(|s| s.user_id.as_str()).unwrap_or_default();
            let key = format!("trakt:{user}:{url}");
            let media_kind = f.media_kind();
            let ctx = state.ctx();
            let (hits, got): (Vec<SearchHit>, usize) = cached(
                &state,
                &key,
                yorin_track::trakt::page(&ctx, session.as_ref(), media_kind, url),
            )
            .await?;
            let size = rules::capabilities("trakt", list).page_size;
            let more = list != "recommendations" && rules::more(size, got as u32, page, None);
            Ok(page_of(cards(&hits, media_kind), more, got as u32))
        }
        Row::Tmdb => {
            let Some(key) = state.tmdb_key() else {
                return Err(AppError::Source("Add your TMDB key in Settings first.".into()));
            };
            let today = iso_date(now_ms()).unwrap_or_default();
            let url = rules::tmdb_upcoming_url(&today, genre.as_deref(), page);
            let ctx = state.ctx();
            // The cache key is the URL with `{key}` still in it.
            let (hits, got, pages): (Vec<SearchHit>, usize, u32) = cached(
                &state,
                &format!("tmdb:{url}"),
                tdiscover::tmdb_upcoming(&ctx, &key, &url),
            )
            .await?;
            let size = rules::capabilities("tmdb", "upcoming").page_size;
            Ok(page_of(
                cards(&hits, Kind::Movie),
                rules::more(size, got as u32, page, Some(pages)),
                got as u32,
            ))
        }
        Row::Because => {
            let items = if page == 1 {
                discover_because(state, mode).await?
            } else {
                vec![]
            };
            let got = items.len() as u32;
            Ok(page_of(items, false, got))
        }
        Row::Catalog {
            addon,
            catalog,
            cinemeta,
        } => {
            if loaded > 0 && !catalog.pages_with_skip() {
                return Ok(page_of(vec![], false, 0));
            }
            let (target, extras) = if cinemeta {
                let request = rules::cinemeta_request(
                    &Filters {
                        sort: filters.sort.unwrap_or_else(|| {
                            if catalog.id == "imdbRating" {
                                "rating"
                            } else {
                                "popular"
                            }
                            .into()
                        }),
                        kind: catalog.kind.clone(),
                        year: filters.year,
                        decade: None,
                        genre,
                        ..Default::default()
                    },
                    loaded,
                );
                let target = Catalog {
                    id: request.catalog.clone(),
                    ..catalog.clone()
                };
                (target, request.extras)
            } else {
                let mut extras = vec![];
                if let Some(g) = genre {
                    extras.push(("genre", g));
                }
                if loaded > 0 {
                    extras.push(("skip", loaded.to_string()));
                }
                (catalog.clone(), extras)
            };
            let pairs: Vec<(&str, &str)> = extras.iter().map(|(n, v)| (*n, v.as_str())).collect();
            let items: Vec<DiscoverCard> = media::catalog_cards(media_state.inner(), &addon, &target, &pairs)
                .await?
                .into_iter()
                .map(DiscoverCard::from)
                .collect();
            let got = items.len() as u32;
            let more = catalog.pages_with_skip() && rules::more(0, got, page, None);
            Ok(page_of(items, more, got))
        }
    }
}
