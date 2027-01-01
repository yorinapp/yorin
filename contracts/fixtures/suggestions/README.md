# Suggestions fixtures

The pure rules behind the series page's Suggestions section (`docs/suggestions.md`, Logic). `cases.json` holds the
inputs and the expected answer (`expect`) of every case; every title, id and URL is made up. Readers:

- iOS: `apps/ios/Packages/MangaKit/Sources/MediaCore/Suggestions.swift`, test `Tests/MediaCoreTests/SuggestionsTests.swift`
- Android: `apps/android/app/src/main/java/mihon/feature/suggestions/Suggestions.kt`, test `SuggestionsTest.kt`
- Desktop: `apps/desktop/crates/yorin-media-core/src/suggestions.rs`, test `tests/suggestions.rs`
- Flutter: `apps/flutter/lib/domain/suggestions/suggestions.dart`, test `test/contracts/suggestions_cases_test.dart`

Each reader also checks that its constants equal `limits` and its stopword list equals `stopwords`.

## Normalised title

Lowercase; drop the apostrophes `'` and `’`; every character that is not a Unicode letter or decimal digit becomes a
space; collapse runs of spaces; trim. "The Lantern Keeper's Daughter!" → `the lantern keepers daughter`. Lengths are
counted in Unicode code points. Both merges and the AniList match use this one function.

## keywords(title, altTitles)

The queries for the From <source> searches, in order, at most `limits.maxSearches` (6):

1. The full title (trimmed, as written).
2. The first alternative title whose normalised form differs from every query so far (blank ones skipped). Only one.
3. The words of the normalised title: drop stopwords (`stopwords`), words made only of digits, one-letter words and
   repeats; longest first, equal lengths in title order. Words are lowercase.

A query whose normalised form is empty or equals an earlier query's is skipped. An empty title starts at step 2.
The full list also asks each query for its next pages while the user scrolls, up to `limits.fullPages` (5) pages
per query; an empty or repeated page ends that query. After each round the titles already shown keep their order and
place; titles new to the list are added after them in merge order, so nothing moves while the user scrolls. The searches run at most `limits.maxConcurrent` (3) at a time; the retry without filters on an empty answer is the
app's job, not part of this function.

## mergeSourceResults(self, searches, library)

`searches` is a list of result lists in query order; when the extension has its own related list it is simply the
first list (decision: it gets no extra weight). Entries with a blank URL are skipped. The series itself is dropped
when its URL matches or its normalised title equals the series' normalised title. An entry joins an earlier entry
with the same URL, else with the same normalised title; the first one seen keeps its URL and title. `hits` is the
number of distinct searches that found it (twice in one list counts once). Order: `hits` descending, then first
seen (list order, then position). At most `limits.rowCap` (20) for the row; a case with `"cap": "full"` is the full
list (See all, the series menu's Suggestions), at most `limits.fullCap` (300). `inLibrary` is true when the kept URL is in
`library`; library titles are marked, not removed (the spec says they carry the In library mark).

## matchAniList(candidates, title, synonyms)

The series' names are its title and synonyms; a candidate's names are `romaji`, `english`, `native` and `synonyms`
(nulls and blanks skipped), all normalised. A pair scores 1.0 when equal with spaces removed; otherwise, when both
spaceless strings have at least 2 code points, the Sørensen–Dice coefficient of their character bigrams (multiset:
`2 * shared / (bigramsA + bigramsB)`), else 0. A candidate's score is its best pair. The best candidate wins, ties to
the earlier one (AniList's order); a best score under `limits.anilistThreshold` (0.8) means no match (`null`).
`score` in `expect` is rounded to 3 places; compare within 0.001.

## mergeRecommendations(providers)

Providers are read in the fixed order `anilist`, `mangaupdates`, `myanimelist` (a missing key is an empty list), each
list in the provider's own order (AniList asked with rating order). Per item:

1. Drop it when `rating` is present and below 0 (down-voted), or when a group already has this provider's `id`.
2. Its MAL id is `malId` for AniList items and `id` for MyAnimeList items (MangaUpdates has none).
3. It joins the first group, without an item from this provider yet, that has the same MAL id; else the first such
   group sharing a normalised title (title or `altTitles`), unless both have MAL ids and they differ. Else it starts a
   new group.
4. Its weight is `max(1, limits.rankWeightTop - position)` (25 - position), position counting the provider's kept items
   from 0.

A group's score is the sum of its weights plus `limits.agreeBonus` (10) per provider beyond the first. Order: score
descending, then group creation order; at most 20 in the row, `limits.fullCap` (300) in the full list. A group shows the first item's title, the first non-null `cover`,
the ids per provider (`malId` from either AniList or MyAnimeList) and `providers` in the fixed order.

## Caches (outside backups)

- Recommended: key `suggestions:rec:<kind>:al<id>:mal<id>:mu<id>` with `-` for a missing id, `kind` `manga` or `anime`
  (MAL ids repeat between the two); no resolved id = no key (`null`), nothing cached. Lives 7 days (604800 s).
- From <source>: key `suggestions:src:<sourceId>:<url>`. Lives 1 day (86400 s).
- An empty answer lives 1 day on either row.
- Fresh when `0 <= now - storedAt < ttl` (seconds); a time in the future is stale.
