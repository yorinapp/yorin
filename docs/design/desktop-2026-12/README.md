# Desktop design, December 2026

The design work behind desktop 0.1.15 (the "vibrant" redesign) and the planned **Novels** section. The originals
were made on a Claude design canvas; this folder is the copy that stays with the repo.

## mockups/

`.dc.html` files: one artboard each, written in the canvas's Design Component format (`{{hole}}` values,
`<sc-for>` loops, `<sc-if>` branches, and a small `class Component extends DCLogic` at the bottom that computes the
values). They need the canvas runtime to render, so read them as specs: the markup and inline styles are the layout,
the script at the bottom holds the sample data and the interactions. Colours: night indigo `#0B0A1C`/`#1E1F55`, moon
cream `#F3EAD3`, gold `#FFC27A`; section accents Manga `#FF5FA2`, Anime `#8B7CFF`, Movies & TV `#4FD1C5`, Novels
`#FFC27A`. Fonts: Outfit (UI), Newsreader (book serif for novels).

| File | What it is |
| --- | --- |
| `Main.dc.html`, `CalmReader.dc.html`, `VibrantAnime.dc.html`, `ProTool.dc.html` | The first four directions (A cinematic dark, B calm reader, C vibrant anime, D pro tool) |
| `VibrantSidebar.dc.html` | E: the chosen direction's Home with section tiles for **Manga, Anime, Movies & TV and Novels** |
| `VibrantSourcesMenu.dc.html` | F: E with one Sources menu for every section, search in the top bar, Settings at the bottom (what shipped) |
| `Library.dc.html` | Library: categories, filter chips, Up next, poster grid |
| `TitleAnime.dc.html`, `TitleMovie.dc.html` | Title pages for anime/series and movies |
| **`TitleNovel.dc.html`** | **Novel title page: book cover, serif title, chapters by volume, reader preview with Night/Sepia/Paper/Black themes and text size** |
| `Sources.dc.html`, `Settings.dc.html` | Unified Sources page and Settings › Appearance |
| `canvas.json` | The canvas layout (positions and titles of the artboards) |

## screenshots/

The real desktop app after the redesign (1440×900, dark unless named `light`), taken from the browser mock: Home,
Library, title pages and their side panels, Sources, Settings, Filter/Sort/Display and Customize. Use them to match the
shipped style when designing new screens such as the Novels section and reader.
