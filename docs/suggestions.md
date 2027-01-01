# Suggestions

Shared spec for the series page's suggestions on iOS, Android (phone and TV), desktop and the Flutter app. Owner,
2026-12-28, from a Discord request: suggestions as good as Wammy's, which "also show suggestions for an extension where
Komikku returns none". Today every app has one AniList-only "More like this" row, and a tap searches every source.

Two rows replace it, under the series header and above the chapters, one collapsible **Suggestions** section:

1. **From <source>**: titles from the series' own source, which works for every extension that can search.
2. **Recommended**: community recommendations from AniList, MangaUpdates and MyAnimeList, merged into one row.

## Behaviour

**From <source>** (manga and anime sources; not Stremio, CloudStream engine or local files):

1. The extension's own related list first, when its API has one (Komikku-style `fetchRelatedMangaList`; most
   extensions don't). An extension that throws "unsupported" is remembered and not asked again this session.
2. Then **keyword searches** in the same source, at most 3 at a time and 6 in all: the full title, the original or
   alternative title, then title words (punctuation stripped, stopwords, numbers and one-letter words dropped, longest
   first). Each search uses the source's default filters; an empty answer is tried once with no filters.
3. Merge: drop the series itself, dedupe by URL and by normalised title, rank by how many searches found a title, then
   by the order the source gave. Up to 20 in the row; See all is the full list (below).
4. Results are that source's own entries: a tap opens their page directly; long press (right-click on desktop) adds
   to the library. Titles already in the library carry the usual In library mark.

**Recommended**:

1. Ids from the series' trackers first (AniList, MyAnimeList, MangaUpdates). Otherwise one AniList search scored over
   title, English, romaji and synonyms (no match under the threshold = no AniList row); its `idMal` feeds MyAnimeList.
   MangaUpdates searches by title when untracked.
2. Providers run in parallel: AniList recommendations (rating order, down-voted dropped), MangaUpdates
   (`recommendations` and `category_recommendations`), MyAnimeList through Jikan. Anime titles use AniList ANIME and
   Jikan anime recommendations; Movies & TV keep TMDB/Trakt as today.
3. Merge by AniList↔MAL id links, then normalised title. Score: the sum of each provider's rank weight, plus a bonus
   per extra provider that agrees. Each card shows small provider marks (AL, MU, MAL). Up to 20 in the row.
4. A tap opens a small sheet: **Open in <source>** (the series' own source, else the pinned or last used one) as the
   main action, **Search all sources** under it (smart search: a single confident match opens directly, else the
   global search results), and **View on AniList/MangaUpdates/MAL**. The last choice is remembered per mode.
5. Each provider fails alone: partial results show, with a one-line note per failed provider ("MangaUpdates didn't
   answer · Retry"). Empty and failed read differently.

**Both rows**: nothing loads until the section is visible: expanded and scrolled into view. Collapsed or expanded is
remembered and applies to every series. **See all** opens a full page on the row it was tapped from: From <source> as
a grid, Recommended grouped by provider. Loading is a row of skeleton cards whose covers fade in, never a spinner; an
empty row says why in one line ("Nothing similar on Example Source"); a failed row shows one line with **Retry** and
the other row stays. Titles already in the library carry the In library mark in both rows and in See all.

**Full list** (2027-01-01, from a Discord request: another app showed 151 suggestions where Yorin showed 20): the row
stays at 20, but See all is the whole list. From <source> keeps asking each keyword query for its next pages while
the user scrolls (up to 5 pages per query; an empty or repeated page ends that query), merged by the same rule, up
to 300. Recommended shows every merged recommendation, up to 300. The two lists are separate pages (a
second Discord request): **Suggestions** holds From <source> only and **Recommendations** holds Recommended only, no
tab switch between them; each row's See all opens its own page. The series page's overflow menu (⋮; the title menu
on desktop, the actions panel on TV) has both items, **Suggestions** and **Recommendations**, each following its
setting: a row that is off has no menu item, and with Suggestions off both are gone.

**Settings** (Settings › Library, next to the other series page items): **Suggestions** on by default, and under it
**From the source** and **Recommended**, each on by default. A row that is off is neither shown nor loaded; with both
off the section is gone, as with the main switch off.

**Platforms**: iPad shows the same rows in the iPad title page's side panel. Desktop opens a small menu on a
recommendation (the same three actions), not a sheet; right-click on a From <source> card adds to the library. TV
uses a side panel with focus on Open.

## Approval

Approved by the maintainer on 2026-12-29 on the Yorin UI canvas (https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG):
the "Proposed: Suggestions" rows on the iPhone & iPad, Android, Android TV and Desktop pages (`i-iphone-sugg-*`,
`a-phone-sugg-*`, `a-tv-sugg-*`, `d-sugg-*`; copies and board list in `docs/design/suggestions/`). Decisions: iPad
uses the title page's side panel with the same rows (no board of its own); desktop opens a small menu, not a sheet,
on a recommendation; See all opens on the row it was tapped from. Added with the approval: the settings switches and
remembered collapse, skeletons with cover fade-in and no spinners, the In library mark, one-line error with Retry per
row, and loading only once the section is visible.

## Layout

Boards on the Yorin UI canvas (YOR-15): Proposed: Suggestions on the iPhone & iPad, Android, Android TV and Desktop
pages (series page with both rows, the tap sheet, See all, loading, empty and partial failure, dark and light).

## Logic

Pure functions with a fixture case each (`contracts/fixtures/suggestions/`): `keywords(title, altTitles)`,
`mergeSourceResults(searches)`, `matchAniList(candidates, title, synonyms)`, `mergeRecommendations(providers)`.

## Data, backup, sync

No schema change. Caches outside backups: Recommended 7 days by resolved ids, From <source> 1 day by source and url,
empty answers 1 day. Settings (device-local, not in backups or sync, like the other series page
preferences): Suggestions on/off, default on (replaces "More like this"); From the source on/off, default on;
Recommended on/off, default on, with its providers (AniList, MangaUpdates, MyAnimeList; all on); English titles
(kept); the section's collapsed state (default expanded), remembered across series and launches.

## Parity

iOS, Android (phone and TV), desktop and the Flutter app. `docs/PARITY.md` row "Suggestions"; features.ts: Library ›
"Suggestions from the source and AniList, MangaUpdates and MyAnimeList", available on all four once shipped.

## Plan

1. Fixtures and pure functions on every platform (contracts-keeper).
2. iOS (reference), then Android, desktop and Flutter in parallel, each against the approved boards.
3. Checks per platform; screenshots replace the Current boards.

## Out of scope

Library-wide recommendation search; MangaDex's third-party similar dataset; recommendations inside the reader.

## Open questions

- Keyword searches send up to 6 requests to one site per series page: fine with the cap and the 1-day cache?
  Recommendation: yes, and only when the section is open.

## Sources

- Wammy (Apache-2.0): `RelatedMangasRow`, `fetchRelatedMangasFromSource`, `RecommendationsViewModel`.
- Komikku (Apache-2.0): `Source.getRelatedMangaList`, `exh/recs`, smart search.
- AniList, MangaUpdates v1 and Jikan v4 public APIs (no login).
