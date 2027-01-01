//! The AniList entry behind a typed search. Seanime's streaming providers look titles up by `media.id`, so their
//! search carries the entry as `options.media`, as in the desktop app.

use std::time::Duration;

use serde_json::{json, Value};
use yorin_media_core::{
    anime_match::{self, AnimeCandidate, AnimeIdentity},
    titles::MATCH_ACCEPT,
};
use yorin_net::{Net, Request};

const API: &str = "https://graphql.anilist.co";
const QUERY: &str = "query ($search: String) { Page(perPage: 20) { media(search: $search, type: ANIME, sort: \
                     SEARCH_MATCH, isAdult: false) { id idMal title { romaji english native } synonyms format \
                     episodes seasonYear startDate { year } } } }";

/// The `media` for `query`: the entry the words name, else AniList's first answer. `None` when AniList has nothing or
/// can't be asked.
pub async fn media_for_search(net: &Net, query: &str) -> Option<Value> {
    if query.is_empty() {
        return None;
    }
    let mut request = Request::get(API)
        .header("Content-Type", "application/json")
        .header("Accept", "application/json");
    request.method = "POST".into();
    request.body = Some(
        json!({ "query": QUERY, "variables": { "search": query } })
            .to_string()
            .into_bytes(),
    );
    request.timeout = Some(Duration::from_secs(12));
    let response = net.send(request).await.ok()?;
    if !(200..300).contains(&response.status) {
        return None;
    }
    let body: Value = serde_json::from_slice(&response.body).ok()?;
    media_of(body["data"]["Page"]["media"].as_array()?, query)
}

fn media_of(found: &[Value], query: &str) -> Option<Value> {
    let words = AnimeCandidate {
        title: query.to_string(),
        ..Default::default()
    };
    let identities: Vec<AnimeIdentity> = found.iter().map(identity).collect();
    // Reversed, so that of equal scores AniList's earlier answer wins.
    let named = identities
        .iter()
        .rev()
        .map(|i| (anime_match::score(i, &words), i))
        .max_by_key(|(score, _)| *score)
        .filter(|(score, _)| *score >= MATCH_ACCEPT)
        .map(|(_, i)| i);
    named.or(identities.first()).map(AnimeIdentity::media_object)
}

fn identity(entry: &Value) -> AnimeIdentity {
    let text = |v: &Value| v.as_str().map(str::trim).filter(|t| !t.is_empty()).map(str::to_string);
    AnimeIdentity {
        anilist_id: entry["id"].as_i64().unwrap_or(0),
        mal_id: entry["idMal"].as_i64(),
        romaji: text(&entry["title"]["romaji"]),
        english: text(&entry["title"]["english"]),
        native: text(&entry["title"]["native"]),
        synonyms: entry["synonyms"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(text)
            .collect(),
        year: entry["startDate"]["year"]
            .as_i64()
            .or_else(|| entry["seasonYear"].as_i64()),
        format: text(&entry["format"]),
        episodes: entry["episodes"].as_i64(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_search_takes_the_entry_the_words_name_else_anilists_first() {
        let found = [
            json!({ "id": 1, "title": { "romaji": "Example Show Specials" } }),
            json!({ "id": 2, "idMal": 7, "title": { "romaji": "Example Show" }, "startDate": { "year": 2023 } }),
        ];
        let named = media_of(&found, "example show").unwrap();
        assert_eq!((named["id"].as_i64(), named["idMal"].as_i64()), (Some(2), Some(7)));
        assert_eq!(named["startDate"]["year"].as_i64(), Some(2023));
        assert_eq!(media_of(&found, "exam").unwrap()["id"].as_i64(), Some(1));
        assert_eq!(media_of(&[], "exam"), None);
    }
}
