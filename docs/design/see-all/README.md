# See all: approved boards

The "Proposed: See all" boards from the Yorin UI canvas (https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG),
approved by the maintainer on 2027-01-01 with the four proposed answers: one genre at a time, "In cinemas soon" on
TMDB discover/movie, decades in the Year menu, three posters per row on iPhone. Feature doc: `docs/see-all.md`.

`.dc.html` files are canvas artboards (inline styles are the layout); read them as specs.

| Prefix | Platform | Boards |
| --- | --- | --- |
| `i-iphone-seeall-*` | iPhone & iPad (also the Flutter app) | shelf with See all, grid, genre menu, loading, empty, error, end |
| `a-phone-seeall-*` | Android phone | the same, genre as a bottom sheet |
| `a-tv-seeall-*` | Android TV | See all tile at the row end, grid with focus, genre side panel, states |
| `d-seeall-*` | Desktop | shelf link, grid with segmented sort, year and genre popovers, states |
