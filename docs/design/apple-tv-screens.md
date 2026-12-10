# Apple TV screens (v1)

Screen design for plan step 4 of `docs/apple-tv.md`. The Android TV app (`mihon/feature/tv`) is the reference for
content and order; this is its tvOS-native form. Always dark.

## Tokens

Sizes are tvOS points (1920 × 1080). Android TV's `TvDimens` are dp on a 960 × 540 canvas, so ×2.

| Token | Value | Android TV |
| --- | --- | --- |
| Safe margins | 80 pt sides, 60 pt top/bottom (Apple HIG) | 48 / 27 dp |
| Poster card | 300 pt wide, 2:3 | 150 dp |
| Still / episode card | 512 pt wide, 16:9 | 256 dp |
| Card gap | 40 pt | 20 dp |
| Hero | 636 pt tall | 318 dp |
| Background | `#0C0C10`; surface `#17171D`; raised `#2A2A33`; text `#F2F2F5`; secondary `#B9B9C6` | `TvTheme` |
| Accent | Each mode's accent from `AppTheme` (Anime, Movies & TV); Home uses the app accent | `TvAccents` |
| Type | Title 76 bold, headline 48 semibold, row title 38 semibold, body 29, caption 25; nothing under 23 | `tvTypography` ×~1.45 |

Add these as a `TVTheme` next to `AppTheme` (`App/TV/TVTheme.swift`), never hard-coded in views.

## Shared components

- **TVPosterCard**: `Button` + `.buttonStyle(.card)` (system lift, parallax, shadow). Poster through the shared
  downsampling pipeline at the card's pixel size. The title is under the card, one line, and only shown when focused,
  as tvOS does. A progress bar (accent) sits along the bottom edge when there's resume progress.
- **TVRow**: row title, then `ScrollView(.horizontal) { LazyHStack }` with `.focusSection()`. Focus is restored to the
  last focused card when returning to the row. Prefetch the next 6 posters. Never a `GeometryReader` per card.
- **TVHero**: backdrop with a left-to-right scrim, title logo (or title text), one line of metadata, a 3-line
  overview, and the buttons **Play** (default focus) and **More info**. Auto-advances every 8 s while it has no focus.
- **States**: loading uses skeleton cards in the row shape, never a centred spinner; an empty row is hidden; an
  empty page shows one line plus one action; an error says what failed plus **Try again**; offline shows a banner
  above the content and cached rows stay.

## Screens

```
Home                                                   Title page
┌─────┬────────────────────────────────────────┐      ┌──────────────────────────────────────────┐
│ ◉   │  HERO backdrop ……………………………………………… │      │ backdrop + scrim                          │
│ ⌕   │  Title · 2024 · 24 ep · ★ 8.4           │      │ TITLE LOGO                                │
│ ▤   │  [ ▶ Play ] [ More info ]               │      │ 2024 · TV · 24 ep · ★8.4 · genres         │
│ ▶   │ Continue watching                        │      │ overview (3 lines, Select = full text)    │
│ ◫   │ [▣][▣][▣][▣][▣] →                        │      │ [▶ Resume E5] [Sources] [+Library] [Track]│
│ ⌗   │ Trending anime                           │      │ Seasons  (S1) (S2) (S3)                    │
│ ⚙   │ [▣][▣][▣][▣][▣] →                        │      │ Episodes [▭ E1][▭ E2][▭ E3] →             │
└─────┴────────────────────────────────────────┘      │ Cast     (○)(○)(○)(○) →                    │
                                                       └──────────────────────────────────────────┘
```

1. **Home**: hero (trending across modes), then Continue watching, then the discover rows of Android TV's
   `TvHomePage` in the same order. First run without a library: no Continue watching row, and the hero shows a
   "Get your library: Sign in with your phone · Receive from iPhone" card.
2. **Search**: the system `.searchable` keyboard (tvOS dictation and the iPhone keyboard come free), the scope chips
   All · Anime · Movies & TV as a focusable row under the field, then result rows per scope. With an empty query:
   recent searches (up to 10, plus **Clear**). No results: "No results for “x”" plus "Try another source" when a
   source failed.
3. **Library**: a filter row (All · Anime · Movies & TV · category chips), then a poster grid (`LazyVGrid`, 5
   columns), sorted by last watched. Long press on a card opens a context menu: Mark watched, Remove from library.
   Empty: "Your library is empty" with **Receive from iPhone**.
4. **Anime / Movies & TV**: the same layout as Home, filtered to the mode, with the mode's accent on focus rings and
   the progress bar.
5. **Title page**: the first focus is **Play**/**Resume E5** (the next unwatched episode). Then Sources (the stream
   picker), Add to library ✓, and Track (trackers sheet). Seasons are a chip row, and selecting one swaps the
   episode row. Episode cards show the still, "E5 · Title", runtime and a watched check. Menu from anywhere on the
   page goes back.
6. **Stream picker** (`docs/stream-picker.md`, TV variant): a full-height panel sliding in from the right, 760 pt
   wide. It holds the filter chips row, Best match, then provider groups that grow as providers answer. "Needs a
   phone" streams (WebView) are not listed. Menu closes it.
7. **Player**: `AVPlayerViewController` (system transport bar, Siri Remote scrubbing, info panel). It adds the
   `transportBarCustomMenuItems` Sources, Subtitles, Audio and Speed, and the system "skip" content proposal for
   Next episode in the last 30 s. On finish: the next-episode card with a 10 s countdown.
8. **Sources** (menu section): installed media sources and add-ons as a list with enable switches. Adding a repo is
   done on the phone and arrives via sync or Send to TV; the TV shows a line that says so.
9. **Settings**: grouped list: Account (sign-in QR, sync now, sign out), Receive from iPhone, Playback (preferred
   quality, subtitle language, autoplay next), Storage (clear image cache, "Apple TV may clear Yorin's storage"
   note), About (version, licences).

## Focus and remote

- Left at a row's first card moves to the side menu; Right in the menu enters content at the last focused item.
- Menu: on a page it goes back one level, at a section root it goes to the side menu, and in the menu tvOS exits
  the app.
- Play/Pause on a focused card opens the title page and starts playback (the Resume episode).
- Long press on a card opens its context menu. Nothing is hover-only or swipe-only.
- Reduce motion: no hero auto-advance and no parallax (the system handles the card lift).

## Check

Screenshots on the "Yorin TV Test" simulator for every screen in loading, empty, error and full states. Review them
against the `yorin:ui-ux` checklist, then run Instruments (Animation Hitches) on a Home row scroll.
