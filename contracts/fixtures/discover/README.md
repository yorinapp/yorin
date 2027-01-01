# See all

`see-all-cases.json` pins the full-list page behind a Home/Discover row (feature doc `docs/see-all.md`). Every app
runs these cases in its tests.

- **genres:** one genre list for movie and show rows. `label` is what the menu shows; the other fields are that
  source's name or id. `null` means the source has no such genre: the menu leaves it out for that row, and a
  request with it sends no genre filter.
- **yearMenu:** the Year menu is Any, then the decades (newest first), then every year from next year down to 1950.
  A decade is offered only where `decade` is true.
- **capabilities:** which filter capsules a row shows. `sorts` empty means no Sort capsule, `kinds` empty means no
  Movies/Shows capsule. `exclusive` means picking a year clears the genre and the other way round. `pageSize` is
  the page the app asks for (0: the source decides).
- **requests:** the exact URL for a page. Query parameters keep this order. `{key}` stands for the user's TMDB key
  and is never logged. `null` means there is no such page. Stremio rows (Cinemeta and other add-ons) page by
  `skip` = the number of items already loaded.
- **anilistDecade:** AniList rows take a decade as a `startDate` range; a single year stays `seasonYear`.
- **paging:** when to stop loading more. Items that come back twice (same id) are dropped.
