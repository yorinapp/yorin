//! The pure rules of the series page's Suggestions section (`docs/suggestions.md`; rules in
//! `contracts/fixtures/suggestions/README.md`), shared with iOS and Android `Suggestions` and the Flutter app's
//! `suggestions.dart`, checked against `contracts/fixtures/suggestions/cases.json`.

use std::collections::{HashMap, HashSet};

/// Keyword searches per series page.
pub const MAX_SEARCHES: usize = 6;
/// Keyword searches in flight at once.
pub const MAX_CONCURRENT: usize = 3;
/// Cards in either row.
pub const ROW_CAP: usize = 20;
/// Titles in a full list (See all and the series menu's pages).
pub const FULL_CAP: usize = 300;
/// Pages each keyword query is asked for in the full From <source> list.
pub const FULL_PAGES: u32 = 5;
/// The lowest AniList match score that counts.
pub const ANILIST_THRESHOLD: f64 = 0.8;
/// Score added per extra provider recommending the same title.
pub const AGREE_BONUS: i64 = 10;
/// The weight of a provider's first recommendation; each next one weighs 1 less, never under 1.
pub const RANK_WEIGHT_TOP: i64 = 25;

pub const RECOMMENDED_TTL: i64 = 604_800;
pub const SOURCE_TTL: i64 = 86_400;
pub const EMPTY_TTL: i64 = 86_400;

pub const STOPWORDS: &[&str] = &[
    "a", "an", "and", "the", "of", "to", "in", "on", "at", "for", "with", "by", "from", "or", "is", "are", "was", "be",
    "as", "it", "its", "my", "your", "his", "her", "our", "their", "this", "that", "no", "wa", "ga", "wo", "ni", "de",
    "mo", "na", "ka", "ya",
];

/// Lowercase, apostrophes dropped, everything but letters and digits as spaces, spaces collapsed.
pub fn normalise(text: &str) -> String {
    let spaced: String = text
        .to_lowercase()
        .chars()
        .filter(|c| *c != '\'' && *c != '\u{2019}')
        .map(|c| if c.is_alphabetic() || c.is_numeric() { c } else { ' ' })
        .collect();
    spaced.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// The search queries for the From <source> row, at most [`MAX_SEARCHES`].
pub fn keywords(title: &str, alt_titles: &[String]) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    let mut add = |query: &str| -> bool {
        let query = query.trim();
        let key = normalise(query);
        if key.is_empty() || seen.contains(&key) || out.len() >= MAX_SEARCHES {
            return false;
        }
        seen.insert(key);
        out.push(query.to_string());
        true
    };
    add(title);
    for alt in alt_titles {
        if add(alt) {
            break;
        }
    }
    let mut words: Vec<String> = Vec::new();
    for word in normalise(title).split(' ') {
        let number = !word.is_empty() && word.chars().all(char::is_numeric);
        if STOPWORDS.contains(&word) || number || word.chars().count() < 2 || words.iter().any(|w| w == word) {
            continue;
        }
        words.push(word.to_string());
    }
    words.sort_by_key(|w| std::cmp::Reverse(w.chars().count()));
    for word in &words {
        add(word);
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceEntry {
    pub url: String,
    pub title: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceSuggestion {
    pub url: String,
    pub title: String,
    /// How many searches found it.
    pub hits: usize,
    pub in_library: bool,
}

/// The paging of the full From <source> list: each keyword query's results so far, and which queries still have pages.
#[derive(Debug, Clone)]
pub struct FullSearch {
    queries: Vec<String>,
    lists: Vec<Vec<SourceEntry>>,
    open: Vec<bool>,
    asked: u32,
}

impl FullSearch {
    pub fn new(queries: Vec<String>) -> Self {
        let n = queries.len();
        Self {
            queries,
            lists: vec![Vec::new(); n],
            open: vec![true; n],
            asked: 0,
        }
    }

    /// The next page to ask for and the queries (with their index) to ask it of; `None` when the list is complete.
    pub fn next_page(&self) -> Option<(u32, Vec<(usize, String)>)> {
        if self.asked >= FULL_PAGES {
            return None;
        }
        let open: Vec<(usize, String)> = self
            .queries
            .iter()
            .enumerate()
            .filter(|(i, _)| self.open[*i])
            .map(|(i, q)| (i, q.clone()))
            .collect();
        (!open.is_empty()).then_some((self.asked + 1, open))
    }

    /// Takes the answers to [`Self::next_page`] (`None` for a failed search). An empty page, a repeated one (nothing
    /// the query had not already answered) or a failure ends that query. When every search failed nothing changes, so
    /// the same page can be asked again, and this returns false.
    pub fn add_page(&mut self, answers: Vec<(usize, Option<Vec<SourceEntry>>)>) -> bool {
        if !answers.is_empty() && answers.iter().all(|(_, a)| a.is_none()) {
            return false;
        }
        for (index, answer) in answers {
            let entries = answer.unwrap_or_default();
            let seen: HashSet<&str> = self.lists[index].iter().map(|e| e.url.as_str()).collect();
            if entries.iter().all(|e| seen.contains(e.url.as_str())) {
                self.open[index] = false;
            } else {
                self.lists[index].extend(entries);
            }
        }
        self.asked += 1;
        true
    }

    /// One list per query, in query order, for [`merge_source_results`].
    pub fn lists(&self) -> &[Vec<SourceEntry>] {
        &self.lists
    }
}

/// One list from the related list (if any, first) and the keyword searches: the series dropped, deduped by URL and
/// title, ranked by hits then source order, at most `cap` ([`ROW_CAP`] or [`FULL_CAP`]).
pub fn merge_source_results(
    series: &SourceEntry,
    searches: &[Vec<SourceEntry>],
    library: &HashSet<String>,
    cap: usize,
) -> Vec<SourceSuggestion> {
    struct Group<'a> {
        entry: &'a SourceEntry,
        hits: HashSet<usize>,
    }
    let self_key = normalise(&series.title);
    let mut groups: Vec<Group> = Vec::new();
    let mut by_url: HashMap<&str, usize> = HashMap::new();
    let mut by_title: HashMap<String, usize> = HashMap::new();
    for (index, search) in searches.iter().enumerate() {
        for entry in search {
            if entry.url.trim().is_empty() {
                continue;
            }
            let key = normalise(&entry.title);
            if entry.url == series.url || (!key.is_empty() && key == self_key) {
                continue;
            }
            let found = by_url
                .get(entry.url.as_str())
                .copied()
                .or_else(|| (!key.is_empty()).then(|| by_title.get(&key).copied()).flatten());
            let group = found.unwrap_or_else(|| {
                groups.push(Group {
                    entry,
                    hits: HashSet::new(),
                });
                groups.len() - 1
            });
            groups[group].hits.insert(index);
            by_url.entry(entry.url.as_str()).or_insert(group);
            if !key.is_empty() {
                by_title.entry(key).or_insert(group);
            }
        }
    }
    let mut ranked: Vec<(usize, &Group)> = groups.iter().enumerate().collect();
    ranked.sort_by(|a, b| b.1.hits.len().cmp(&a.1.hits.len()).then(a.0.cmp(&b.0)));
    ranked
        .into_iter()
        .take(cap)
        .map(|(_, g)| SourceSuggestion {
            url: g.entry.url.clone(),
            title: g.entry.title.clone(),
            hits: g.hits.len(),
            in_library: library.contains(&g.entry.url),
        })
        .collect()
}

#[derive(Debug, Clone, Default)]
pub struct AniListCandidate {
    pub id: i64,
    pub id_mal: Option<i64>,
    pub romaji: Option<String>,
    pub english: Option<String>,
    pub native: Option<String>,
    pub synonyms: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AniListMatch {
    pub id: i64,
    pub id_mal: Option<i64>,
    pub score: f64,
}

/// Sørensen–Dice over character bigrams of two normalised titles, spaces removed; equal is 1.
pub fn similarity(a: &str, b: &str) -> f64 {
    let left: Vec<char> = a.chars().filter(|c| *c != ' ').collect();
    let right: Vec<char> = b.chars().filter(|c| *c != ' ').collect();
    if left == right {
        return if left.is_empty() { 0.0 } else { 1.0 };
    }
    if left.len() < 2 || right.len() < 2 {
        return 0.0;
    }
    let mut rest: HashMap<(char, char), usize> = HashMap::new();
    for pair in right.windows(2) {
        *rest.entry((pair[0], pair[1])).or_insert(0) += 1;
    }
    let mut shared = 0usize;
    for pair in left.windows(2) {
        if let Some(count) = rest.get_mut(&(pair[0], pair[1])) {
            if *count > 0 {
                *count -= 1;
                shared += 1;
            }
        }
    }
    (2 * shared) as f64 / (left.len() - 1 + right.len() - 1) as f64
}

/// The AniList search result for this series, or `None` when none reaches [`ANILIST_THRESHOLD`].
pub fn match_anilist(candidates: &[AniListCandidate], title: &str, synonyms: &[String]) -> Option<AniListMatch> {
    let names: Vec<String> = std::iter::once(title)
        .chain(synonyms.iter().map(String::as_str))
        .map(normalise)
        .filter(|n| !n.is_empty())
        .collect();
    let mut best: Option<(&AniListCandidate, f64)> = None;
    for candidate in candidates {
        let theirs: Vec<String> = [&candidate.romaji, &candidate.english, &candidate.native]
            .into_iter()
            .flatten()
            .chain(candidate.synonyms.iter())
            .map(|t| normalise(t))
            .filter(|n| !n.is_empty())
            .collect();
        let mut score = 0.0f64;
        for name in &names {
            for other in &theirs {
                score = score.max(similarity(name, other));
            }
        }
        if best.is_none_or(|(_, s)| score > s) {
            best = Some((candidate, score));
        }
    }
    let (candidate, score) = best?;
    (score >= ANILIST_THRESHOLD).then_some(AniListMatch {
        id: candidate.id,
        id_mal: candidate.id_mal,
        score,
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Provider {
    AniList,
    MangaUpdates,
    MyAnimeList,
}

impl Provider {
    /// The fixed order rows are merged and marks are shown in.
    pub const ALL: [Provider; 3] = [Provider::AniList, Provider::MangaUpdates, Provider::MyAnimeList];

    pub fn key(self) -> &'static str {
        match self {
            Provider::AniList => "anilist",
            Provider::MangaUpdates => "mangaupdates",
            Provider::MyAnimeList => "myanimelist",
        }
    }
}

/// One provider's recommendation; `mal_id` is AniList's `idMal`, `rating` its net votes (below 0 is dropped).
#[derive(Debug, Clone, Default)]
pub struct Recommendation {
    pub id: i64,
    pub mal_id: Option<i64>,
    pub title: String,
    pub alt_titles: Vec<String>,
    pub cover: Option<String>,
    pub rating: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MergedRecommendation {
    pub title: String,
    pub cover: Option<String>,
    pub ids: Vec<(Provider, i64)>,
    pub mal_id: Option<i64>,
    /// The providers that recommend it, in the fixed order.
    pub providers: Vec<Provider>,
    pub score: i64,
}

impl MergedRecommendation {
    pub fn id(&self, provider: Provider) -> Option<i64> {
        self.ids.iter().find(|(p, _)| *p == provider).map(|(_, id)| *id)
    }
}

/// One Recommended list from the providers' lists, at most `cap` ([`ROW_CAP`] or [`FULL_CAP`]).
pub fn merge_recommendations(
    providers: &HashMap<Provider, Vec<Recommendation>>,
    cap: usize,
) -> Vec<MergedRecommendation> {
    struct Group {
        title: String,
        cover: Option<String>,
        ids: HashMap<Provider, i64>,
        mal_id: Option<i64>,
        titles: HashSet<String>,
        weight: i64,
    }
    let mut groups: Vec<Group> = Vec::new();
    for provider in Provider::ALL {
        let mut position: i64 = 0;
        for item in providers.get(&provider).map(Vec::as_slice).unwrap_or_default() {
            if item.rating.is_some_and(|r| r < 0) {
                continue;
            }
            if groups.iter().any(|g| g.ids.get(&provider) == Some(&item.id)) {
                continue;
            }
            let mal = match provider {
                Provider::AniList => item.mal_id,
                Provider::MyAnimeList => Some(item.id),
                Provider::MangaUpdates => None,
            };
            let titles: HashSet<String> = std::iter::once(&item.title)
                .chain(item.alt_titles.iter())
                .map(|t| normalise(t))
                .filter(|n| !n.is_empty())
                .collect();
            let free = |g: &Group| !g.ids.contains_key(&provider);
            let found = mal
                .and_then(|m| groups.iter().position(|g| free(g) && g.mal_id == Some(m)))
                .or_else(|| {
                    groups.iter().position(|g| {
                        free(g)
                            && !g.titles.is_disjoint(&titles)
                            && !matches!((mal, g.mal_id), (Some(a), Some(b)) if a != b)
                    })
                });
            let index = found.unwrap_or_else(|| {
                groups.push(Group {
                    title: item.title.clone(),
                    cover: None,
                    ids: HashMap::new(),
                    mal_id: None,
                    titles: HashSet::new(),
                    weight: 0,
                });
                groups.len() - 1
            });
            let group = &mut groups[index];
            group.ids.insert(provider, item.id);
            group.weight += (RANK_WEIGHT_TOP - position).max(1);
            position += 1;
            group.titles.extend(titles);
            if group.mal_id.is_none() {
                group.mal_id = mal;
            }
            if group.cover.is_none() {
                group.cover = item.cover.clone();
            }
        }
    }
    let mut merged: Vec<(usize, MergedRecommendation)> = groups
        .into_iter()
        .enumerate()
        .map(|(order, g)| {
            let providers: Vec<Provider> = Provider::ALL.into_iter().filter(|p| g.ids.contains_key(p)).collect();
            let score = g.weight + AGREE_BONUS * (providers.len() as i64 - 1);
            let ids = providers.iter().map(|p| (*p, g.ids[p])).collect();
            (
                order,
                MergedRecommendation {
                    title: g.title,
                    cover: g.cover,
                    ids,
                    mal_id: g.mal_id,
                    providers,
                    score,
                },
            )
        })
        .collect();
    merged.sort_by(|a, b| b.1.score.cmp(&a.1.score).then(a.0.cmp(&b.0)));
    merged.into_iter().take(cap).map(|(_, m)| m).collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Row {
    Recommended,
    Source,
}

/// The Recommended cache key, or `None` when no id is resolved. `kind` is `manga` or `anime`.
pub fn recommended_cache_key(
    kind: &str,
    anilist_id: Option<i64>,
    mal_id: Option<i64>,
    mangaupdates_id: Option<i64>,
) -> Option<String> {
    if anilist_id.is_none() && mal_id.is_none() && mangaupdates_id.is_none() {
        return None;
    }
    let part = |v: Option<i64>| v.map_or_else(|| "-".to_string(), |v| v.to_string());
    Some(format!(
        "suggestions:rec:{kind}:al{}:mal{}:mu{}",
        part(anilist_id),
        part(mal_id),
        part(mangaupdates_id)
    ))
}

pub fn source_cache_key(source_id: &str, url: &str) -> String {
    format!("suggestions:src:{source_id}:{url}")
}

/// Seconds a cached row lives.
pub fn ttl(row: Row, empty: bool) -> i64 {
    match (row, empty) {
        (_, true) => EMPTY_TTL,
        (Row::Recommended, false) => RECOMMENDED_TTL,
        (Row::Source, false) => SOURCE_TTL,
    }
}

pub fn is_fresh(stored_at: i64, now: i64, ttl: i64) -> bool {
    (0..ttl).contains(&(now - stored_at))
}
