# See all

Every Home and Discover row gets a **See all** link that opens the row's full list as a poster grid that keeps
loading as you scroll, with filters for sort, type, year and genre, like Stremio's catalog pages. Boards:
`docs/design/see-all/` (approved 2027-01-01).

## Behaviour
1. Every row backed by a list gets See all: AniList rows (Trending now, This season, Coming soon, Popular right now,
   All-time favourites), Trakt (trending, popular, anticipated, recommended), TMDB (In cinemas soon), Cinemeta and
   add-on catalogs, Because you watched. Continue watching and the airing schedule keep their own screens.
2. The page opens with the row's own settings (its list and type) and the grid already shows what the row showed.
3. The filter bar shows only what the row's source can do (`capabilities` in the fixture); never a disabled capsule.
   Sort and Movies/Shows where the source has them, Year (single years and, where the source can, decades), Genre
   (one at a time). A Clear button appears once a year or genre is set. Cinemeta takes a year or a genre: picking
   one clears the other, and Top rated clears the year. AniList rows keep the iOS bar: Sort, Year, Season, Format,
   Genre; a decade clears the season and a season clears the decade.
4. Pages load as the last posters come into view; loading shows skeleton posters; duplicates are dropped; the end
   shows "End of the list · N titles". Empty: "No titles match these filters" with Clear filters. Failure: "Couldn't
   load <row>" with Retry (the loaded posters stay).
5. Posters open the title like the row does. iPhone shows 3 columns (minimum width about 104 pt).
6. "In cinemas soon" (row and page) uses TMDB discover/movie: from today to 90 days on, theatrical releases, by
   popularity.
7. TV: a focusable "See all" tile ends each row; the grid is D-pad first; Genre opens a side panel; Back closes it.
   Desktop: segmented Sort, Year and Genre popovers with keyboard navigation and a filter field.

## Logic
Pure functions pinned by `contracts/fixtures/discover/see-all-cases.json`: capabilities per row, genre names per
source, the Year menu, the request URL per page (Trakt, TMDB, Cinemeta), AniList decade ranges, and when to stop
paging. Each app runs the cases in its tests.

## Data, backup, sync
None: nothing is stored. Existing row caches may keep the first page.

## Parity
iOS, Android phone and TV, desktop and the Flutter app. features.ts: area Discover, "See all for every row, with
filters", available on ios, android, tv, desktop once shipped.

## Out of scope
Several genres at once; filters Trakt has but add-ons lack (ratings, runtime, certification); saved filter presets.
