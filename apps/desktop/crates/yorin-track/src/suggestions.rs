//! The Recommended row of the series page's Suggestions (`docs/suggestions.md`): AniList, MangaUpdates (v1) and
//! MyAnimeList (through Jikan v4) are asked in parallel, each failing alone, and merged by the shared rules in
//! `yorin_media_core::suggestions`. All three are public APIs: no login.

use std::collections::{HashMap, HashSet};

use serde_json::{json, Value};
use yorin_media_core::suggestions::{
    match_anilist, merge_recommendations, AniListCandidate, MergedRecommendation, Provider, Recommendation, FULL_CAP,
};

use crate::{
    http::{check, HttpRequest},
    mangaupdates,
    model::{Kind, TrackError},
    Ctx, Result,
};

const ANILIST: &str = "https://graphql.anilist.co";
const JIKAN: &str = "https://api.jikan.moe/v4";
const RECS: u32 = 25;

/// The ids already known for the series (from its trackers).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Ids {
    pub anilist: Option<i64>,
    pub mal: Option<i64>,
    pub mangaupdates: Option<i64>,
}

/// What the Recommended row is for. `kind` is `Manga` or `Anime`.
#[derive(Debug, Clone)]
pub struct Request<'a> {
    pub kind: Kind,
    pub title: &'a str,
    pub alt_titles: &'a [String],
    pub ids: Ids,
}

#[derive(Debug, Clone, Default)]
pub struct Outcome {
    pub items: Vec<MergedRecommendation>,
    /// The providers that did not answer (shown as "<name> didn't answer · Retry").
    pub failed: Vec<Provider>,
    /// The ids after resolving, for the cache key.
    pub ids: Ids,
}

fn media_type(kind: Kind) -> &'static str {
    if kind.reads() {
        "MANGA"
    } else {
        "ANIME"
    }
}

pub fn kind_key(kind: Kind) -> &'static str {
    if kind.reads() {
        "manga"
    } else {
        "anime"
    }
}

/// The page of a title on a provider.
pub fn provider_url(provider: Provider, kind: Kind, id: i64) -> String {
    match provider {
        Provider::AniList => format!("https://anilist.co/{}/{id}", kind_key(kind)),
        Provider::MangaUpdates => format!("https://www.mangaupdates.com/series.html?id={id}"),
        Provider::MyAnimeList => format!("https://myanimelist.net/{}/{id}", kind_key(kind)),
    }
}

fn text(v: &Value) -> Option<String> {
    v.as_str().map(str::trim).filter(|s| !s.is_empty()).map(str::to_string)
}

fn anilist_names(m: &Value) -> (String, Vec<String>) {
    let title = text(&m["title"]["romaji"])
        .or_else(|| text(&m["title"]["english"]))
        .or_else(|| text(&m["title"]["native"]))
        .unwrap_or_default();
    let mut alts: Vec<String> = [&m["title"]["english"], &m["title"]["native"]]
        .into_iter()
        .filter_map(text)
        .collect();
    alts.extend(m["synonyms"].as_array().into_iter().flatten().filter_map(text));
    (title, alts)
}

/// AniList's `Media` nodes as match candidates.
pub fn parse_candidates(data: &Value) -> Vec<AniListCandidate> {
    data["Page"]["media"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|m| AniListCandidate {
            id: m["id"].as_i64().unwrap_or(0),
            id_mal: m["idMal"].as_i64(),
            romaji: text(&m["title"]["romaji"]),
            english: text(&m["title"]["english"]),
            native: text(&m["title"]["native"]),
            synonyms: m["synonyms"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(text)
                .collect(),
        })
        .filter(|c| c.id > 0)
        .collect()
}

/// AniList's recommendation nodes, in the order given (rating order); down-voted ones stay for the merge to drop.
pub fn parse_anilist(data: &Value) -> Vec<Recommendation> {
    data["Media"]["recommendations"]["nodes"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|n| {
            let m = &n["mediaRecommendation"];
            let id = m["id"].as_i64().filter(|id| *id > 0)?;
            let (title, alt_titles) = anilist_names(m);
            (!title.is_empty()).then(|| Recommendation {
                id,
                mal_id: m["idMal"].as_i64(),
                title,
                alt_titles,
                cover: text(&m["coverImage"]["large"]),
                rating: n["rating"].as_i64(),
            })
        })
        .collect()
}

/// MangaUpdates' `recommendations`, then its `category_recommendations`.
pub fn parse_mangaupdates(series: &Value) -> Vec<Recommendation> {
    let mut seen = HashSet::new();
    ["recommendations", "category_recommendations"]
        .iter()
        .flat_map(|k| series[*k].as_array().into_iter().flatten())
        .filter_map(|r| {
            let id = r["series_id"].as_i64().filter(|id| *id > 0)?;
            let title = text(&r["series_name"])?;
            seen.insert(id).then(|| Recommendation {
                id,
                title,
                ..Default::default()
            })
        })
        .collect()
}

/// Jikan's recommendation entries, most voted first as it sends them.
pub fn parse_jikan(body: &Value) -> Vec<Recommendation> {
    body["data"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|r| {
            let e = &r["entry"];
            let id = e["mal_id"].as_i64().filter(|id| *id > 0)?;
            Some(Recommendation {
                id,
                title: text(&e["title"])?,
                cover: text(&e["images"]["jpg"]["image_url"]),
                ..Default::default()
            })
        })
        .collect()
}

async fn anilist(ctx: &Ctx<'_>, query: &str, variables: Value) -> Result<Value> {
    let req = HttpRequest::new("POST", ANILIST)
        .header("Accept", "application/json")
        .json(&json!({ "query": query, "variables": variables }));
    let resp = check("AniList", ctx.http.send(req).await?)?;
    let body = resp.json();
    if body["errors"].as_array().is_some_and(|e| !e.is_empty()) {
        return Err(TrackError::Api("AniList returned an error".into()));
    }
    Ok(body["data"].clone())
}

/// The best AniList match for the title, scored over the title, English, romaji and synonyms.
async fn find_anilist(ctx: &Ctx<'_>, kind: Kind, title: &str, alts: &[String]) -> Result<Option<(i64, Option<i64>)>> {
    let q = "query ($search: String, $type: MediaType) { Page (perPage: 10) { media(search: $search, type: $type) { id idMal title { romaji english native } synonyms } } }";
    let data = anilist(ctx, q, json!({ "search": title, "type": media_type(kind) })).await?;
    Ok(match_anilist(&parse_candidates(&data), title, alts).map(|m| (m.id, m.id_mal)))
}

async fn anilist_recs(ctx: &Ctx<'_>, kind: Kind, id: i64) -> Result<Vec<Recommendation>> {
    let q = format!(
        "query ($id: Int, $type: MediaType) {{ Media(id: $id, type: $type) {{ recommendations(perPage: {RECS}, sort: RATING_DESC) {{ nodes {{ rating mediaRecommendation {{ id idMal title {{ romaji english native }} synonyms coverImage {{ large }} }} }} }} }} }}"
    );
    let data = anilist(ctx, &q, json!({ "id": id, "type": media_type(kind) })).await?;
    Ok(parse_anilist(&data))
}

async fn find_mangaupdates(ctx: &Ctx<'_>, title: &str, alts: &[String]) -> Result<Option<i64>> {
    let hits = mangaupdates::search(ctx, None, Kind::Manga, title).await?;
    let candidates: Vec<AniListCandidate> = hits
        .iter()
        .map(|h| AniListCandidate {
            id: h.remote_id,
            romaji: Some(h.title.clone()),
            ..Default::default()
        })
        .collect();
    Ok(match_anilist(&candidates, title, alts).map(|m| m.id))
}

async fn mangaupdates_recs(ctx: &Ctx<'_>, id: i64) -> Result<Vec<Recommendation>> {
    let req = HttpRequest::get(format!("{}/series/{id}", mangaupdates::API)).header("Accept", "application/json");
    let resp = ctx.http.send(req).await?;
    if resp.status == 404 {
        return Ok(vec![]);
    }
    Ok(parse_mangaupdates(&check("MangaUpdates", resp)?.json()))
}

async fn jikan_recs(ctx: &Ctx<'_>, kind: Kind, mal_id: i64) -> Result<Vec<Recommendation>> {
    let req = HttpRequest::get(format!("{JIKAN}/{}/{mal_id}/recommendations", kind_key(kind)))
        .header("Accept", "application/json");
    let resp = ctx.http.send(req).await?;
    if resp.status == 404 {
        return Ok(vec![]);
    }
    Ok(parse_jikan(&check("MyAnimeList", resp)?.json()))
}

/// The Recommended row: ids from the trackers first, otherwise AniList's best match (its `idMal` feeds MyAnimeList)
/// and MangaUpdates' by title; providers run in parallel and fail alone.
pub async fn recommended(ctx: &Ctx<'_>, req: &Request<'_>) -> Outcome {
    let mut ids = req.ids;
    let mut failed = vec![];
    if ids.anilist.is_none() {
        match find_anilist(ctx, req.kind, req.title, req.alt_titles).await {
            Ok(Some((id, mal))) => {
                ids.anilist = Some(id);
                ids.mal = ids.mal.or(mal);
            }
            Ok(None) => {}
            Err(_) => failed.push(Provider::AniList),
        }
    }
    if ids.mangaupdates.is_none() && req.kind.reads() {
        match find_mangaupdates(ctx, req.title, req.alt_titles).await {
            Ok(id) => ids.mangaupdates = id,
            Err(_) => failed.push(Provider::MangaUpdates),
        }
    }
    let skip_anilist = failed.contains(&Provider::AniList);
    let (al, mu, mal) = tokio::join!(
        async {
            match ids.anilist {
                Some(id) if !skip_anilist => Some(anilist_recs(ctx, req.kind, id).await),
                _ => None,
            }
        },
        async {
            match ids.mangaupdates {
                Some(id) => Some(mangaupdates_recs(ctx, id).await),
                None => None,
            }
        },
        async {
            match ids.mal {
                Some(id) => Some(jikan_recs(ctx, req.kind, id).await),
                None => None,
            }
        },
    );
    let mut lists = HashMap::new();
    for (provider, result) in [
        (Provider::AniList, al),
        (Provider::MangaUpdates, mu),
        (Provider::MyAnimeList, mal),
    ] {
        match result {
            Some(Ok(list)) => {
                lists.insert(provider, list);
            }
            Some(Err(_)) => failed.push(provider),
            None => {}
        }
    }
    failed.sort();
    failed.dedup();
    Outcome {
        items: merge_recommendations(&lists, FULL_CAP),
        failed,
        ids,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{http::MockHttp, oauth::Clients};

    const AL_SEARCH: &str = r#"{"data":{"Page":{"media":[
      {"id":11,"idMal":501,"title":{"romaji":"Lantern Atelier","english":null,"native":null},"synonyms":[]},
      {"id":12,"idMal":502,"title":{"romaji":"Lantern Atelier Gaiden","english":null,"native":null},"synonyms":[]}]}}}"#;
    const AL_RECS: &str = r#"{"data":{"Media":{"recommendations":{"nodes":[
      {"rating":40,"mediaRecommendation":{"id":21,"idMal":601,"title":{"romaji":"Brushfire Saga","english":"Brushfire Saga","native":null},"synonyms":[],"coverImage":{"large":"https://img.example/21.jpg"}}},
      {"rating":-3,"mediaRecommendation":{"id":22,"idMal":602,"title":{"romaji":"Disliked","english":null,"native":null},"synonyms":[],"coverImage":{"large":null}}},
      {"rating":5,"mediaRecommendation":null}]}}}}"#;
    const MU_SEARCH: &str = r#"{"results":[{"record":{"series_id":9001,"title":"Lantern Atelier"}}]}"#;
    const MU_SERIES: &str = r#"{"series_id":9001,"recommendations":[{"series_name":"Brushfire Saga","series_id":9100,"weight":9},{"series_name":"Copper Familiar","series_id":9101,"weight":4}],
      "category_recommendations":[{"series_name":"Copper Familiar","series_id":9101,"weight":2},{"series_name":"Glass Garden","series_id":9102,"weight":1}]}"#;
    const JIKAN_RECS: &str = r#"{"data":[{"entry":{"mal_id":601,"title":"Brushfire Saga","images":{"jpg":{"image_url":"https://img.example/m601.jpg"}}},"votes":12},
      {"entry":{"mal_id":603,"title":"The Spell Weaver","images":{"jpg":{"image_url":null}}},"votes":7}]}"#;

    fn ctx<'a>(http: &'a MockHttp, clients: &'a Clients) -> Ctx<'a> {
        Ctx { http, clients }
    }

    fn request(alts: &[String]) -> Request<'_> {
        Request {
            kind: Kind::Manga,
            title: "Lantern Atelier",
            alt_titles: alts,
            ids: Ids::default(),
        }
    }

    #[test]
    fn parsers_read_the_recorded_answers() {
        let al = parse_anilist(&serde_json::from_str::<Value>(AL_RECS).unwrap()["data"]);
        assert_eq!(al.len(), 2, "a null recommendation is skipped");
        assert_eq!((al[0].id, al[0].mal_id, al[0].rating), (21, Some(601), Some(40)));
        assert_eq!(al[0].alt_titles, vec!["Brushfire Saga".to_string()]);
        let mu = parse_mangaupdates(&serde_json::from_str(MU_SERIES).unwrap());
        assert_eq!(mu.iter().map(|r| r.id).collect::<Vec<_>>(), vec![9100, 9101, 9102]);
        let jk = parse_jikan(&serde_json::from_str(JIKAN_RECS).unwrap());
        assert_eq!((jk[1].id, jk[1].cover.clone()), (603, None));
    }

    #[tokio::test]
    async fn merges_the_three_providers_and_marks_agreement() {
        let http = MockHttp::new()
            .on_body("POST", "graphql", "$search", 200, AL_SEARCH)
            .on_body("POST", "graphql", "recommendations", 200, AL_RECS)
            .on("POST", "series/search", 200, MU_SEARCH)
            .on("GET", "/series/9001", 200, MU_SERIES)
            .on("GET", "/manga/501/recommendations", 200, JIKAN_RECS);
        let clients = Clients::defaults();
        let out = recommended(&ctx(&http, &clients), &request(&[])).await;
        assert!(out.failed.is_empty());
        assert_eq!(
            (out.ids.anilist, out.ids.mal, out.ids.mangaupdates),
            (Some(11), Some(501), Some(9001))
        );
        let first = &out.items[0];
        assert_eq!(first.title, "Brushfire Saga");
        assert_eq!(
            first.providers,
            vec![Provider::AniList, Provider::MangaUpdates, Provider::MyAnimeList]
        );
        assert!(out.items.iter().all(|m| m.title != "Disliked"));
        assert!(out.items.iter().any(|m| m.title == "Glass Garden"));
    }

    #[tokio::test]
    async fn a_failed_provider_does_not_hide_the_others() {
        let http = MockHttp::new()
            .on_body("POST", "graphql", "$search", 200, AL_SEARCH)
            .on_body("POST", "graphql", "recommendations", 200, AL_RECS)
            .on("POST", "series/search", 200, MU_SEARCH)
            .on("GET", "/series/9001", 503, "{}")
            .on("GET", "/manga/501/recommendations", 429, "{}");
        let clients = Clients::defaults();
        let out = recommended(&ctx(&http, &clients), &request(&[])).await;
        assert_eq!(out.failed, vec![Provider::MangaUpdates, Provider::MyAnimeList]);
        assert_eq!(out.items.len(), 1);
        assert_eq!(out.items[0].providers, vec![Provider::AniList]);
    }

    #[tokio::test]
    async fn tracker_ids_skip_the_searches_and_unknown_series_is_empty() {
        let http = MockHttp::new()
            .on_body("POST", "graphql", "recommendations", 200, AL_RECS)
            .on("GET", "/anime/700/recommendations", 404, "{}");
        let clients = Clients::defaults();
        let req = Request {
            kind: Kind::Anime,
            title: "x",
            alt_titles: &[],
            ids: Ids {
                anilist: Some(5),
                mal: Some(700),
                mangaupdates: None,
            },
        };
        let out = recommended(&ctx(&http, &clients), &req).await;
        assert!(out.failed.is_empty());
        assert_eq!(out.items.len(), 1);
        assert!(http.sent().iter().all(|r| !r.url.contains("series/search")));
    }

    #[tokio::test]
    async fn no_anilist_match_means_no_anilist_row() {
        let http = MockHttp::new()
            .on_body(
                "POST",
                "graphql",
                "$search",
                200,
                r#"{"data":{"Page":{"media":[{"id":3,"title":{"romaji":"Something Else Entirely"},"synonyms":[]}]}}}"#,
            )
            .on("POST", "series/search", 200, r#"{"results":[]}"#);
        let clients = Clients::defaults();
        let out = recommended(&ctx(&http, &clients), &request(&[])).await;
        assert!(out.items.is_empty() && out.failed.is_empty());
        assert_eq!(out.ids, Ids::default());
    }
}
