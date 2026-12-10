# Novels: web novels, light novels and books

A fourth section, **Novels**, next to Manga, Anime and Movies & TV, for reading text: web novels from LNReader
plugins, light novels and regular books (EPUB, later PDF, OPDS servers and free public-domain catalogues). It covers
iOS, Android and desktop. **Status: approved 2026-12-07** (all six decisions as recommended; the shared reader is provisional). No code exists yet. Each section below can be
read on its own (`graphify section "<heading>"`).

## Summary

- **One reader on every platform.** A small TypeScript bundle (`shared/novel-reader`) renders chapters in a web
  view: the desktop's own web view, `WKWebView` on iOS and `WebView` on Android. Each app draws its own native chrome
  (toolbars, settings sheet) around it. Pagination, themes, the reading position "to the line" and text cleanup are
  then the same code everywhere, so they cannot drift.
- **Web novels** come from LNReader plugins, which are MIT, TypeScript compiled to JS, and use cheerio. A shared
  shim (`shared/novel-runtime`) gives them LNReader's `@libs/*` modules and a vendored cheerio. It runs on each app's
  existing JS engine (JavaScriptCore, QuickJS, rquickjs). Users add plugin repos themselves; none ship built in.
- **Own tables** (`novel_*`), not a new `media.kind`. Backups put novels at top-level fields 7701–7703, outside
  anything Mihon or Aniyomi reads. Folder sync gets a `novels/` file, and account sync a `novel` kind.
- **Phases:** 0 shared foundations → 1 desktop → 2 iOS and Android in parallel → 3 books (search, OPDS,
  Gutenberg, Standard Ebooks, PDF, Hardcover) on all three. Each phase ships on its own.
- **Android TV: ➖** (reading long text at 10 feet is not a use case; TV shows no Novels tile).

## What exists today

Surveyed with graphify and one scout per platform on 2026-12-07. Paths: iOS relative to `apps/ios`, Android to
`apps/android` (`A` = `app/src/main/java`), desktop to `apps/desktop`.

| Area | iOS | Android | Desktop |
| --- | --- | --- | --- |
| Modes | `App/Media/MediaMode.swift` (`manga, anime, moviesTV`) | `A/mihon/feature/media/ui/MediaPreferences.kt` (`MediaMode`), `MediaModeChip.kt`, `MediaTabHost.kt` | `src/lib/nav.ts` (`modes`), `src/lib/ds/tokens/tokens.ts` (`ModeId`), `src/lib/types/title.ts` (`modeOf`) |
| Schema | `Packages/MangaKit/Sources/MangaData/Schema.swift`, `Media/MediaSchema.swift` (`v100`, `v101`), `Sync/MediaSyncSchema.swift` (`v102`) | `data-media/src/main/sqldelight/shiori/data/media/` (own `media.db`) | `crates/yorin-db/migrations/` (001–012 exported from iOS, `desktop/900–909`) |
| JS engines | `Sources/ExtensionRuntime` (manga, `parseHtml` via SwiftSoup), `Sources/MediaRuntime/MediaJSContext.swift` | `A/mihon/feature/jssources/JsRuntime.kt` (QuickJS), `A/mihon/feature/media/runtime/MediaJsContext.kt` | `crates/yorin-js` (manga, `parseHtml` on `yorin-html`), `crates/yorin-media-src` (media, repo + manager) |
| Text reading | none | `core/archive/.../EpubReader.kt` (EPUB as images only) | none |
| Local import | `App/Local/LocalImport.swift` (cbz, zip, folders) | SAF via `core/archive` | `src-tauri/src/manga/local.rs` |
| Trackers | `App/Tracking/` (AniList, MAL, Kitsu, MangaUpdates), `TrackerImportView.swift` | `A/eu/kanade/tachiyomi/data/track/`, `A/mihon/feature/trackerimport/` | `crates/yorin-track` (`import.rs`, `discover.rs`) |
| Backup | `MangaData/Backup/BackupFieldPlan.swift`, `BackupShioriExtras.swift` | `A/eu/kanade/tachiyomi/data/backup/models/MediaBackupFields.kt`, `AnimeBackupCreator.kt`, `AnimeRestorer.kt` | `crates/yorin-backup/src/model.rs` |
| Folder sync | `Sources/MangaSync`, `MangaData/Sync` | (account sync only) | `crates/yorin-sync` (`folder.rs`, `merge.rs`) |
| Account sync | `MangaData/Cloud/CloudRow.swift` (`parseItem`: `manga:`/`media:`) | `feature-account/.../cloud.sq`, `A/mihon/feature/account` | `crates/yorin-account/src/merge.rs` |
| What's new | `App/WhatsNew/ReleaseNotes.swift`, `FeatureSwitch.swift` | `A/mihon/feature/whatsnew/` | `src/lib/whatsnew/releases.ts` |

What this means for the plan:

- Each app hard-codes its three modes, so Novels is a **fourth mode**, not a new media kind.
- No app has a text reader.
- The desktop already has **designs** for Novels: `docs/design/desktop-2026-12/` (`TitleNovel.dc.html`, the
  sidebar tile in `VibrantSidebar.dc.html`). They use the Novels accent `#FFC27A` and the Newsreader book serif.
  Every platform builds on them.
- Account sync is limited by the server's check `kind in ('manga','anime','movie','tv')` in
  `backend/yorin/supabase/migrations/20261202000001_accounts.sql` (lines 78 and 298).
- iOS `CloudRow.parseItem` already skips unknown prefixes. Android and desktop still have to be checked (phase 0).

## Behaviour

1. **Section.** Novels is a fourth mode wherever the mode chip or sidebar is: Library, Recents (History and Updates),
   Browse (Discover and Sources) and Search. It uses the same `enabledModes` setting as the other modes, and it is off
   until it is turned on in What's new or Settings (`FeatureSwitch.novels`).
2. **Kinds of entry.** Each entry is a *web novel* (plugin), *light novel* (plugin or EPUB, tagged by the user or
   from AniList's `format: NOVEL`) or *book* (EPUB, PDF, OPDS, Gutenberg). The kind only changes labels and filters;
   the reader is the same for all.
3. **Chapters.** Plugin chapters come from `parseNovel` (and `parsePage` for paged plugins). EPUB chapters are the
   spine items, named from the table of contents. Chapters can be grouped by volume (a plugin name such as
   "Vol. 3 Ch. 12", or EPUB TOC level 1). Read state, bookmarks and Mark previous as read work as for manga.
4. **Reading position.** A locator `{chapter, block, offset, progression}`:
   - `block` is the index of a paragraph-level element after cleanup, and `offset` a character offset inside it.
   - Opening a chapter puts that exact line at the top in both paged and scroll mode, at any font or size.
   - `progression` (0–1) drives the "15% · about 3 h left" labels. Time left = words left ÷ 230 words per minute,
     adjusted to the reader's own measured speed after 10 minutes of reading.
   - A chapter counts as read once the last block has been visible, or on a page turn past the chapter's end.
5. **Offline.** Downloading a chapter saves its raw HTML. Downloading a volume saves a range of chapters. EPUBs live
   whole in app storage, and downloads use the existing Downloads screen.
6. **Updates.** A library update calls `parseNovel` for plugin entries and adds the new chapters to Updates, just as
   for manga. Books never update.
7. **Sources.** Users add plugin repos at runtime (by URL or deep link). Yorin ships no repo and names no site.
   - A Cloudflare challenge opens the web view for the user to solve, under the house rule against bypassing it.
   - `customJS` from plugins is never run. `customCSS` is ignored in v1.
8. **Text-to-speech** comes later. The block model already gives each sentence a position, so it can be added
   without changing the data.

## Layout

All screens use each app's design system (AppTheme first). A new token `accent.novels = #FFC27A` goes into
`App/Theme/AppTheme.swift`, then desktop `src/lib/ds/tokens/{tokens,palettes}.ts`, then the Android theme. Everything
must work in light and dark, with Dynamic Type and font scale, 44 pt / 48 dp targets, and focus rings and shortcuts on
desktop. Covers are 2:3 with a serif title fallback when a book has no cover.

**Home and mode switch.**
- On desktop, a fourth sidebar tile appears, as in `VibrantSidebar.dc.html`. Home rows: Continue reading (cover,
  chapter, % and time left), New chapters, Discover (AniList light novels, Open Library trending), and
  Recently added.
- On iOS and Android, a fourth segment is added to the mode chip and the iPad sidebar or tablet rail.

**Library.** The same grid as Manga, with a progress bar per cover and a badge (`Ch. 48/312` or `62%`). Filter
chips: Web novel · Light novel · Book · Downloaded · Unread. Categories and smart categories work as for manga
(their own `novel_category` set).
- Loading shows skeleton covers.
- An empty library shows: "No novels yet. Add a plugin repo or import an EPUB." with two buttons.

**Title page** (desktop is `TitleNovel.dc.html`; phones stack the same blocks):

```
┌──────────────────────────────────────────────────────────────┐
│ [cover]  Light novel · Ongoing                               │
│          Novel Title (serif, 2 lines max)                    │
│          by Author · Vol. 6 · 312 ch · ~9 min/ch             │
│          [ Continue · Ch. 48 ]  [Reading ▾]  [↓]  [⋯]        │
│          ███████░░░░░░░ 15% · about 3 h left                 │
│ Synopsis in the book serif, three lines…            More     │
│ Fantasy · Adventure            Source: <plugin> · EPUB · OPDS│
├──────────────────────────────────────────────────────────────┤
│ Chapters                          Oldest first ▾   Search    │
│ ▾ Volume 1 · 24 chapters                                     │
│    1  Chapter title                     2026-11-02   ✓       │
│   48  Chapter title                     ● 40%                │
│ ▸ Volume 2 · 31 chapters                                     │
└──────────────────────────────────────────────────────────────┘
```

- iOS: a large cover header, with chapters in a `List` that has swipe actions (read, bookmark, download).
- Android: the same layout in Compose, using `GroupedRows`.
- Desktop: two columns at ≥1200 px wide, with the reader preview panel from the mockup. Right-click menus on rows.
- Long titles wrap to two lines and then truncate, and the full title appears on long-press or hover.
- An error shows the plugin's message and a Retry button. Offline, only downloaded chapters are shown, under the
  heading "Offline: downloaded chapters".

**Reader.** While reading, nothing is on screen except the text and a thin progress line. A tap in the middle (a
click, or Esc, on desktop) shows the chrome.

```
 chrome hidden                         chrome shown
┌───────────────────────────────┐    ┌───────────────────────────────┐
│                               │    │ ‹  Novel title · Ch. 48    Aa │
│   Chapter 48                  │    │───────────────────────────────│
│   The Title of the Chapter    │    │   …text…                      │
│                               │    │                               │
│   Text in the reading font,   │    │                               │
│   about 60–70 characters a    │    │───────────────────────────────│
│   line, generous leading…     │    │ ‹ Ch. 47  ━━━━━●━━━━  Ch. 49 ›│
│                               │    │ 40% · 6 min left in chapter   │
│ ───────────────────── 40%     │    └───────────────────────────────┘
└───────────────────────────────┘
```

- **Navigation:**
  - Paged mode: tap zones on the left and right thirds. On desktop, ←/→, Space/PageDown, `[`/`]` for chapters
    and `+`/`-` for size. On Android, the volume keys (optional).
  - Scroll mode: continuous within a chapter. The next chapter loads at the end with a transition card, as in the
    manga reader.
- **Measure** is capped at 68 characters, so on a wide desktop window the text stays centred with wide margins.

**Reader settings sheet** (`Aa`): a sheet on iOS, a bottom sheet on Android, a side panel on desktop.

```
┌─────────────────────────────────────────┐
│ Theme   (Paper) (Sepia) (Night) (Black) │
│ Font    Newsreader ▾      A−  18  A+    │
│ Spacing ─────●──────  Margins S [M] L   │
│ Layout  [Paged] Scroll    Justify  ◯    │
│ Follow system light/dark          ●     │
└─────────────────────────────────────────┘
```

- Themes are the mockup's: Night `#17131F`/`#E9DFCB`, Sepia `#F2E6CF`/`#3B2E1E`, Paper `#FBF8F1`/`#1E1F55` and
  Black `#000`/`#C9C6B4`. All four pairs pass 4.5:1.
- Fonts: Newsreader (default) and Atkinson Hyperlegible, both OFL and bundled, plus the system serif and sans.
- Settings are global, with an optional per-title override (as `viewer_flags` for manga).
- Reduce motion turns page curls into crossfades.

**Source browse.** The same as media source browse: Popular and Latest tabs, a search field, and a filter sheet
built from the plugin's `filters` (LNReader filter types map to our filter sheet, like ScanCore's `toFilterSheet`).
Lists show skeleton cards while loading. A failed plugin shows its error, Retry, and "Open in web view".

**Manage sources.** A "Novels" tab in the existing Manage sources and Sources hub, with repos, installed plugins,
updates and a broken state. The existing add-repo sheet takes the repo URL. From phase 3, OPDS servers sit in the
existing Servers section.

## Logic and the shared code

**`shared/novel-reader`** is a new top-level folder for TypeScript built with esbuild into
`dist/novel-reader.{js,css}`. The built files are committed, and each app copies them in at build time: iOS
Resources through XcodeGen, Android `assets/`, and the desktop's `$lib` import. It contains:

- `sanitize.ts`: chapter HTML in, blocks out. It keeps `p`, `h1–h6`, `blockquote`, `li`, `img`, `hr`, `ruby`,
  `em`/`strong`/`sup`/`sub`, and links inside the book. Everything else is dropped, including scripts, styles, forms
  and iframes. Text is NFC-normalised, and empty paragraphs and "next chapter" boilerplate are collapsed.
- `paginate.ts`: CSS multi-column pagination. In scroll mode, one column.
- `locator.ts`: block and offset to a screen position and back, plus `progression`.
- `bridge.ts`: the messages exchanged with the host. The host sends `open {html, baseUrl, locator, settings}`, then
  `settings` and `goto`. The reader sends `position`, `chapterEnd`, `tapCentre` and `linkTapped`.

Because sanitising happens only inside the bundle, the block indices are identical on every platform by
construction. The apps store the raw HTML and treat locators as opaque. Tests run once, in Node (vitest):
`contracts/fixtures/novels/blocks/*.html` → `expected.json`, plus locator round trips at three font sizes.

**`shared/novel-runtime`** is the LNReader host shim:

- `prelude.js`: `require` and `@libs/fetch` (`fetchApi`, `fetchText`; no `fetchProto`),
  `@libs/novelStatus`, `@libs/filterInputs`, `@libs/defaultCover`, `@libs/isAbsoluteUrl`, `@libs/storage`, plus
  web APIs (`URL`, `URLSearchParams`, `Headers`, `FormData`, `AbortController`, `TextEncoder`/`TextDecoder`,
  `atob`/`btoa`, timers) on a small `__novelHost` (`http`, `setTimer`, `storageGet`/`storageSet`, `log`).
- `vendor.js`: built from pinned npm versions of cheerio, htmlparser2, dom-serializer, domutils, css-select, entities,
  dayjs and `@noble/ciphers` for `@libs/aes`. Each is MIT, BSD-2 or ISC (`vendor-licenses.txt`).
- Both files are SHA-256 pinned, as `media-prelude.js` is. A Node harness (`shared/novel-runtime/harness`) replays
  recorded HTTP, so plugin parsing is tested without the network.
- Written for Yorin; where it follows ScanCore's `resources/plugins/runtime.js` closely, the file carries
  `// Adapted from https://github.com/medium-gh/scancore … (MIT)` with its copyright.

**Native per platform**: the engine wrapper (one context per plugin, 60 s per call), the repo index, the installed
store and the EPUB parser.

**EPUB parsing** is native: the zip, `container.xml`, the OPF, `nav.xhtml` or NCX, and the cover. It produces
metadata, the spine, the TOC and the cover for the library without a web view. Fixtures:
`contracts/fixtures/novels/epub/` holds two tiny CC0 EPUBs we write ourselves (EPUB 2 with NCX, EPUB 3 with nav and
ruby) and their `expected.json`. The reader loads spine XHTML and images through a custom scheme:
- iOS: `WKURLSchemeHandler`.
- Android: `WebViewAssetLoader` / `shouldInterceptRequest`.
- Desktop: a Tauri protocol next to `src-tauri/src/manga/protocol.rs`.

**Identities (fixtures in `contracts/fixtures/novels/ids.json`):**

| Source | Source id | Entry url |
| --- | --- | --- |
| LNReader plugin | `md5("lnreader|" + pluginId)`, first 8 bytes big-endian, sign bit cleared (the Stremio rule) | the plugin's `path` |
| Local EPUB/PDF | `md5("novel/local")` | `sha256:<hex of the file>` (the same file matches across devices) |
| OPDS server | `md5("opds/" + serverURL + "/" + user)` | the entry's Atom `id` |
| Gutenberg | `md5("novel/gutenberg")` | the ebook number |
| Tracker import (unmatched) | `md5("novel/tracker")` | `anilist:<id>` or `mal:<id>` |
| Plugin book file (see "Book files") | the plugin's source id | `<novel path>#file:<file url>` (the normalised file url) |

## Book files

An LNReader-format plugin may offer a novel as one whole file, an EPUB or a PDF, next to its chapters. This is
optional: a plugin without it works as before. The runtime only checks the list; each app downloads and imports the
file natively. Fixtures: `contracts/fixtures/novels/plugins/example/plugin-bookfiles.js` with
`expected-bookfiles.json`, and `contracts/fixtures/novels/bookfiles/` (signature samples).

### Behaviour

1. **Where.** On a plugin novel's page, when the source's `describe()` has `bookFiles: true`, a "Book files" action
   calls `getBookFiles` and lists the files: the name (else the last part of the url), the format and the size when
   given. The action is hidden for other sources; an empty list shows "This source has no book files for this novel."
2. **Download.** Picking a file downloads it in the background with progress (a fraction when the size is known,
   else the bytes so far) and a cancel button, through the existing Downloads screen. Cancel or failure leaves
   nothing behind: no entry and no partial file.
3. **Result.** The file becomes its own library entry of kind *book*, next to the web novel (not merged into it),
   and opens in the normal reader (EPUB) or the PDF reader. Downloading the same format for the same novel again
   replaces that entry's file and keeps the entry, its categories and its read state where the chapters still match.
4. **Errors** use the plugin error kinds (`plugin`, `http`, `challenge`); a file that is not what it claims (an HTML
   error page, a ZIP that is not an EPUB) shows "The source sent a file that is not an EPUB/PDF."

### Formats (2026-12-08: any book file, the content decides)

Book files are not limited to EPUB and PDF. This section replaces the `format` rule and signature step 7 below.

- **Plugin `format`** is a hint. The runtime keeps it, lower-cased and trimmed, when it is one of `epub`, `pdf`,
  `mobi`, `azw`, `azw3`, `fb2`, `fb2.zip`, `djvu`, `cbz`, `cbr`, `txt`, `rtf`, `docx`; any other value or none is left
  out, and the entry is kept (no longer dropped). The sheet shows the hint, or the url's extension, or "File".
- **Detection** on the finished temporary file, in this order; the content wins over the hint:
  1. HTML (after an optional BOM and white space the file starts with `<!doctype html`, `<html`, `<head` or `<body`,
     any case) → rejected: "The site sent a web page instead of the book (<final host>, HTTP <status>). It may be a
     waiting page, a sign-in or a check: open the novel's page in the browser and try again." A page between the
     link and the file is the plugin's to resolve (its `getBookFiles` can open the book page at download time and
     return the file's own address); the app never extracts links from such pages.
  2. `%PDF-` within the first 1024 bytes → `pdf`.
  3. `BOOKMOBI` at offset 60 → `mobi` (also .azw/.azw3, same container); `TPZ0`/`TPZ3` at offset 0 → `azw`.
  4. `AT&TFORM` at offset 0 → `djvu`.
  5. `{\rtf` at offset 0 → `rtf`.
  6. `Rar!\x1a\x07` at offset 0 → `cbr`.
  7. A ZIP (`PK\x03\x04`): a `mimetype` entry equal to `application/epub+zip` → `epub`; an entry ending in `.fb2`
     → `fb2.zip`; `word/document.xml` → `docx`; otherwise, when at least half of the file entries are images
     (`.jpg .jpeg .png .webp .gif .avif`, any case; folder entries not counted) → `cbz`; else, or when the ZIP cannot
     be read, rejected ("an archive that is not a book").
  8. `<FictionBook` within the first 4096 bytes (XML) → `fb2`.
  9. At least one byte, no NUL byte in the first 4096 bytes and valid UTF-8 there (a character cut by the 4096
     limit counts as valid) → `txt`. An empty file is never text.
  10. Anything else → rejected: "Unknown file type."
- **Stored** under book storage with the detected format's extension; the entry keeps the detected format.
- **Reading**: `epub` and `pdf` open in Yorin's readers. Every other format is a library book whose page shows the
  format and offers "Open in another app" (the system's default app or a chooser: macOS/Windows/Linux default app,
  iOS share sheet "Open in…", Android `ACTION_VIEW` with a content URI) and, on desktop, "Show in folder". Reading
  `txt`, `fb2` and `mobi` inside Yorin is a later step.
- **Fixtures**: `contracts/fixtures/novels/bookfiles/` gets one tiny sample per detected format plus an HTML page and an
  unknown binary; `signature-cases.json` gains `{file, hint, expected}` rows where `expected` is a format or
  `reject:html` / `reject:archive` / `reject:unknown`. Reference detector: `shared/novel-runtime/harness/detect.mjs`.

### Resolving a file at download time (`resolveBookFile`)

Some catalogues list a *candidate* rather than the file: a link that redirects to a short-lived address, a details
page that carries a fresh one-time token, or a landing page with the real link. The plugin resolves it; the app
downloads.

- **Plugin API (optional).** `resolveBookFile(candidate: BookFile, novelPath: string): Promise<BookFile>`. `describe()`
  adds `resolveBookFile: true` when the plugin has it. A plugin without it keeps the direct download.
- **When.** Each time the user starts a download, right before it, never cached (tokens are short-lived). The call
  runs with the usual 60 s limit and the plugin's normal HTTP (guard, cookies, browser mode). The plugin may fetch
  and parse the catalogue's pages (cheerio) and return metadata only; it never downloads or Base64-encodes the file.
- **Runtime check** of the returned object: the same rules as a `getBookFiles` entry (url required and absolute
  http(s) after resolving against `site`; optional format hint, name, size, headers). A result that fails gives a
  `plugin` error "The source could not resolve this file." Calling it on a plugin without the method is the `plugin`
  error "This source does not resolve book files."; an error the plugin throws is reported like any other call.
- **Download** of the resolved entry: unchanged (headers, cookies to the site's host only, Referer, at most 5
  redirects followed by hand with the guard on every hop, cookies kept across same-site hops, `authorization` and
  other credentials never sent to another origin, size cap, progress, cancel, atomic move). Then format detection.
- **Progress (`@libs/progress`).** `const { reportProgress } = require("@libs/progress")`;
  `reportProgress({ phase, message?, remainingSeconds? })` with `phase` one of `preparing | checking | waiting |
  resolving | downloading`. The runtime accepts it only while a `resolveBookFile` call runs (anywhere else, or after the
  call ended or was cancelled, it does nothing and never throws), strips control characters and limits `message` to
  120 characters of plain text, rounds and clamps `remainingSeconds` to 0 to 60, and drops anything else (unknown
  phase, other fields). It reaches the host through the optional `__novelHost.progress(json)`; a host without it
  ignores progress and everything else works. The sheet renders it inside the download row ("Waiting for the download
  link \u2014 12s"); the plugin owns the wording and the numbers, the app owns the look. No other UI control exists.
- **Cancel and registration.** The download is registered (cancel handle, one at a time per file) before the plugin
  is called, so Cancel and a second press reach it while it resolves. Cancel calls `__novelRuntime.cancel()`: the
  call's timers are cleared, its pending answers are ignored, nothing more is reported, the native download never
  starts. The 60 s call limit also cancels it.
- **Browser check while resolving.** A `challenge` error keeps the row and the candidate. The sheet confirms the
  check at the address that showed it (the hidden confirmation once, then the visible window once per attempt), the
  cookies and User-Agent are stored, and the same download restarts (`resolveBookFile` again, then the native download),
  at most twice per press. A native answer that is a check page of any protection (not only Cloudflare) right after a
  solved window puts the host into browser mode. Anything still blocked is a per-row failure with Retry; the sheet
  never falls back to the list and never runs two downloads of one file.
- **Effective site.** A plugin whose base URL is a setting declares a placeholder `site` (`*.invalid`, `*.example`,
  `*.test`, `*.localhost`). Everything that shows or uses the site (the Referer and cookie scope of a download, check
  windows, "Open in browser", the source's subtitle) uses the effective site: the declared one unless it is a
  placeholder, else the origin of the novel's, candidate's or file's absolute address, else a real host the plugin
  requested.
- **Diagnostics.** `YORIN_NOVEL_TRACE=1` writes redacted lines (hosts as `host-1`, no query values, cookies, tokens
  or headers) to `<app log dir>/novel-trace.log` and stderr; see `shared/novel-runtime/README.md`.
- **Waiting pages.** The plugin may fetch a waiting page with `fetchApi` and read a non-2xx HTML body; it returns the
  final link when its own selector matches. If it finds no link and the page is a check, it fails and the runtime
  reports the usual challenge. The app never treats a 403/503 page as a file. Browser mode returns the server's HTML
  (the page's `fetch()` text), not the rendered DOM; a link that exists only after the page's script runs is not
  reachable yet. A restricted "load this URL in the hidden web view and return the rendered HTML" operation would
  cover it (the plugin parses the HTML itself; no selector in the app); not built.
- **The app never extracts links from pages.** A web page as the final answer is rejected with the host and status
  (see Formats); so are sign-in pages, check pages, access-limit pages and redirects to private addresses. Nothing is
  solved or bypassed: a check is the visible check window, as everywhere.
- **Fixtures** (`example.test` only): `plugins/example/plugin-resolve.js` with recorded responses for three generic
  patterns, and `bookfiles/download-cases.json` for the native downloader:
  1. redirect engine: `/download/1` → `302 Location: /files/book.epub` (native redirect, no resolve needed);
  2. fresh-token engine: the details page holds `/get?id=123&token=<value>`; `resolveBookFile` fetches it and returns
     that url (a second call sees a new token);
  3. landing-page engine: an HTML page with a link the plugin selects (`a.download-link`) to `/files/book.pdf`.
  4. waiting page (`plugin-waiting.js`, `expected-waiting.json`): a stale candidate refreshed from the book's page, a
     keyed link with a new key per download, a countdown reported 3, 2, 1, a non-2xx page that holds the link, a 503
     check page without it, cancel during the countdown.
  Rejection cases: a sign-in page, a check page, a redirect to `127.0.0.1` / `192.168.1.2`, six redirects, HTML served
  as `application/pdf`, and a file whose bytes match no format. Reference downloader:
  `shared/novel-runtime/harness/download.mjs`; the case format is in `contracts/fixtures/novels/README.md`.

### Logic

**Plugin API.** `getBookFiles(novelPath: string): Promise<BookFile[]>`, with
`BookFile = { url: string; format: 'epub' | 'pdf'; name?: string; size?: number; headers?: Record<string, string> }`.

**Runtime** (`shared/novel-runtime`):

- `describe()` adds `bookFiles: true` only when the plugin has a `getBookFiles` function; otherwise the key is absent.
- `invoke('getBookFiles', [novelPath])` returns the checked list. A plugin without the method gives
  `{"error":{"message":"This source has no book files.","kind":"plugin"}}`; an error the plugin throws is reported
  like any other call. A result that is not an array gives `[]`.
- Each entry is checked in order; an entry that fails a required check is dropped, and an optional field that fails
  is left out:
  - `url` (required): a string, trimmed. A relative path is resolved against the plugin's `site` the way `resolveUrl`
    resolves paths (`site` without trailing `/` + `/` + the path without leading `/`); a protocol-relative `//host/…`
    takes the site's scheme. The result must parse as an absolute `http:` or `https:` URL with a host, and is
    returned normalised (scheme and host lower case, default port dropped, `.`/`..` folded, unsafe characters
    percent-encoded).
  - `format` (required): a string; trimmed and lower-cased it must be `epub` or `pdf`, and is returned that way.
  - `name`: a string. Control characters are removed, it is split on `/` and `\`, and the last part that is not
    empty, `.` or `..` is kept, trimmed; longer than 200 characters it is cut to 200 (never inside a surrogate pair)
    and trimmed again. Left out when nothing remains.
  - `size`: kept only when it is a number that is a non-negative safe integer (0 to 2^53 − 1, bytes).
  - `headers`: an object; each pair is kept only when the name is an HTTP token and the value a string without CR, LF
    or NUL. `Cookie`, `Host` and `Content-Length` (any case) are always dropped: the host sets them. Names are
    returned lower-cased. Left out when no pair remains.
  - Duplicates by the normalised `url` are dropped (the first wins), and at most 20 entries are returned.

**Download** (native in each app, never through JS: no `fetchFile`, no bridge `http`):

1. `GET` the entry's `url`, streamed to a temporary file in the app's cache, hashing (SHA-256) as it goes.
2. Request headers: the entry's `headers`; a `Referer` of the plugin's `site` when the entry has none; the app's
   usual plugin `User-Agent` when the entry has none; and cookies from the app's cookie store for the plugin's site
   (the ones a solved web-view challenge left), sent only to that site's host and its subdomains, never to another
   host.
3. Redirects: at most 5, every hop `http:` or `https:`. Each hop is checked again (address, cookies). On a hop to
   another origin, an `authorization` header from the entry is dropped.
4. Addresses: refuse `localhost` and any host whose resolved address (each hop; the connected address where the
   platform exposes it) is loopback (`127.0.0.0/8`, `::1`), private (`10/8`, `172.16/12`, `192.168/16`,
   `fc00::/7`), link-local (`169.254/16`, `fe80::/10`), unspecified (`0.0.0.0`, `::`), shared `100.64/10` or
   multicast; IPv4-mapped IPv6 is checked as IPv4.
5. A non-2xx answer is an `http` error (`challenge` when it looks like a browser check, the same test as the runtime).
6. Size: at most 500 MiB (524 288 000 bytes). Abort before reading when `Content-Length` is larger, and as soon as
   the bytes received pass the limit.
7. Signature, on the finished temporary file, against the entry's declared `format` (a mismatch is rejected):
   - EPUB: the file starts with `PK\x03\x04`, and the ZIP holds an entry named `mimetype` whose content, ASCII white
     space trimmed, is `application/epub+zip`. The entry is read from the ZIP, wherever it is and however it is
     compressed.
   - PDF: `%PDF-` begins within the first 1024 bytes (at offset 0 to 1019).
8. Atomic move: rename the temporary file into the app's book storage (same volume), only after the signature
   passes; then import. A failure, a cancel or an app exit removes the temporary file; temporary files left by a
   crash are removed at the next start.

**Import**: like a local EPUB/PDF (same parser, chapters and PDF locator), except the identity:

- source id: the plugin's source id (`md5("lnreader|" + pluginId)`), so the entry is listed under that source;
- url: the plugin novel's `path` + `#file:` + the entry's normalised `url`, so each listed file (one per volume, an EPUB
  and a PDF of the same book) is its own book entry; downloading the same file again replaces that entry's file;
- kind: `book`; `file_sha256`: the hex digest of the file (kept, as for local books);
- title, author and cover: from the file; each one the file lacks is taken from the plugin novel (`parseNovel`).

Backup and sync carry the entry like any other book entry; the file itself is never in a backup or a sync.

**The book takes the page's place (2026-12-08).** Two library rows for one book is bad: a catalogue entry that only
offers files (W) stayed in the library next to the book downloaded from it (B). Fixture:
`contracts/fixtures/novels/download/replace-cases.json` (the exact rules and cases).

1. After a successful download and import from W into B, when W has no readable chapters of its own (no stored file
   and no chapters: its page state's reader is `none`, `page/page-states.json`), B takes W's place: B is in the
   library; when W was, B gets W's categories (union with its own) and W's date added; each of W's tracks moves to B
   when B has none for that tracker (else it stays with W); W's catalog details link (`novel_external_id` provider
   `details`) is copied to B when B has no `details` row; then W leaves the library (favourite off, categories
   cleared). W's row is kept, so its source page still resolves and a later download finds the same B. A W with
   chapters (a web novel that also offers files) keeps everything: both stay.
2. B is always in the library after a download, whether or not W was: the user downloaded it from W's page, it is a
   book they own. This was already so on desktop and Android (the import adds the entry, and adds back one the user
   removed); iOS added only a new entry and now adds back a removed one too.
3. Navigation: when B took W's place, the title page opens B in W's place in the navigation history (Back goes where
   W's page came from). Otherwise W's page stays; its Book files sheet marks the file downloaded and Open goes to B.
4. One-time cleanup at startup (a stored per-device flag; the rules are idempotent anyway): every W in the library that
   is files-only and has downloaded book entries of the same source whose url starts with `<W path>#file:` gets rule 1
   with all of them (each B gets the categories and the date added; the tracks go to the first B, by id, without that
   tracker); W leaves the library.
5. Library and updates no longer show W (it is out of the library). Opened from a source, W's page shows its files and
   marks the downloaded ones, with Open going to B (unchanged).

## Plugin settings

See `shared/novel-runtime/README.md`, "Plugin settings". Each app: Browse › source › ⋯ › Settings (only when
`pluginSettings` is non-empty), one row per key in declared order (text field, switch, picker, checkboxes), saved on
change into that plugin's storage, plus "Reset to defaults". Saved values are local to the device (not in backup or
sync). The source reloads after a change.

## Browser mode (sites whose check is tied to the browser)

Some protections (Cloudflare, DDoS-Guard and look-alikes) tie the "passed" state to the browser itself, so copying
its cookies and User-Agent into the app's HTTP client loops back to the check. For those hosts the app sends the
plugin's requests through a real web view instead. Nothing is solved automatically: the user passes the check in the
visible window as today.

**Checks that pass by themselves**: most of these checks are a script the site runs in the visitor's browser
("Checking your browser…") and pass without any click when a real browser runs it. So on a challenge the app first
loads the blocked URL in the hidden web view and waits up to 15 s for a page that is no longer a check (title and
body no longer match the challenge markers, or a new cookie for the host). If it passes, the request is retried
(through the hidden web view when the host is in browser mode) and the user sees nothing. Only when it does not pass
(a checkbox, a CAPTCHA, or a timeout) is the visible check window shown, as today. The app never clicks, types or
solves anything itself: it only lets the site's own script run in a real browser engine.

**When**: a host enters browser mode when, after the user closed the check window with a new cookie, the next plugin
request to that host shows the check again (cookie replay failed). The state is per host, kept on the device (not in
backup/sync), shown in the source's Settings as "Load through browser" (switch, also settable by hand) and cleared
there. Hosts are only ever those a plugin requested.

**How** (each platform, own code):
1. One hidden web view per host (shared cookie store with the check window), parked on the host's origin (the URL that
   showed the check), the same User-Agent as the check window.
2. A plugin request to that host runs inside the page as `fetch(url, {method, headers, body, credentials: "include",
   redirect: "follow"})`; the page returns `{status, url, headers, bodyBase64}` to the host through a one-request
   token. Cookie/Host/Content-Length headers are left to the browser. Requests to other hosts are unchanged.
3. The result goes back to the runtime as a normal `http` reply; if it is a check again, the runtime reports a
   challenge with that url and the app shows the check window (then retries).
4. Limits: 60 s per request (the call limit), 20 MiB per response through the page; one request at a time per host;
   the hidden web view is closed after 5 min idle.
5. The network guard still applies (the host and every redirect hop must be public addresses); OPDS servers are
   never in browser mode.

**Book files from a browser-mode host**: downloaded natively with the web view's own download API (WKDownload,
Android DownloadListener with the web view's cookies and User-Agent, WebView2 download / WebKitGTK download), still to
a temp file with the size cap, signature check and import rules of "Book files" — never through JS.

## Reader customisation (2026-12-08)

The reader becomes customisable down to the detail, the same on every app: one settings model in
`shared/novel-reader` (`settings` message, validated by `normalizeSettings`), one sheet per app with the same groups
and order, every value in the backup as a `novels.*` key. Defaults keep today's look; old keys keep working.

### Settings (shared reader; ranges are what `normalizeSettings` clamps to)

**Text**
- `font`: `newsreader`, `atkinson`, `system-serif`, `system-sans`, `custom` (a font file the user imports: TTF, OTF,
  WOFF, WOFF2; kept on the device, its family name in `customFontName`; the file is not in backups).
- `fontSize` 12…40 px (was 14…28); `fontWeight` 300…700 in steps of 100 (400).
- `lineSpacing` 1.0…2.5 (1.6); `paragraphSpacing` 0…2 em in 0.1 steps (today's value); `paragraphIndent` 0…3 em (0).
- `letterSpacing` −0.05…0.2 em (0); `wordSpacing` 0…0.5 em (0).
- `align`: `start`, `justify` (`justify` bool still read: true → `justify`); `hyphenate` bool (true when justified).

**Page**
- `marginH` 0…160 px and `marginV` 0…120 px (the `margin` s/m/l presets set them: 16/32/56 and 24).
- `maxWidth`: line length in characters, 40…120, or 0 for none (70).
- `columns`: `1`, `2`, `auto` (two when the page is wider than about 2 × maxWidth; paged mode only).
- `mode`: `paged`, `scroll`; `pageTurn`: `slide`, `fade`, `none` (`none` when reduceMotion).

**Colours**
- `theme`: `paper`, `sepia`, `night`, `black`, `custom`; `customBg`, `customFg`, `customLink` (`#RRGGBB`; text
  contrast against the background is kept at 4.5:1 by darkening/lightening the text, and the sheet warns).
- `dim` 0…60 % (a dark overlay, for night reading below the screen's lowest brightness).
- `followSystem` with `dayTheme` and `nightTheme` (any theme, including `custom`).

**Content**
- `images`: `show`, `hide`; `publisherStyles` (EPUB only): `on`, `off` (off = Yorin's typography wins).
- `chapterTitle` bool: show the chapter title at the top of each chapter (the duplicate-heading rule still applies).

**Reading (host side, keys in the same model; the reader reports what it needs)**
- `status`: `none`, `percent`, `page` (page x of y in the chapter), `timeLeft` (minutes left in the chapter at the
  reader's measured pace); `clock` bool; `battery` bool (iOS/Android); `header` bool (chapter title bar).
- `tapZones`: `edges` (left/right third), `sides` (left/right half), `off`; `invertTaps` bool;
  `volumeKeys` bool (Android); `keepAwake` bool (iOS/Android).
- `autoScroll`: speed 0 (off)…10; in paged mode it turns the page every `autoPageSeconds` (5…120).
- **Read aloud**: the platform's speech (AVSpeechSynthesizer, Android TextToSpeech, the web view's speechSynthesis
  on desktop): play/pause, speed 0.5…2.0, voice, the sentence being read highlighted and kept in view, continuing
  into the next chapter. Keys `ttsRate`, `ttsVoice`.

**Profiles**: up to 5 named sets of all of the above (`novels.profiles`, JSON), applied in one tap. Per-novel
settings are out of scope (they would need a schema change).

### Layout of the sheet (each app, same order)
Tabs or sections: Text · Page · Colours · Content · Reading · Profiles, each with a live preview line at the top of
the sheet. Sliders show their value; steppers for sizes; colour pickers for custom colours; "Reset this section".
Desktop also binds `+`/`-` (size), `[`/`]` (margins), `T` (theme cycle), `A` (read aloud), `F` (full screen).

### Data, backup
Every key above is a `novels.<key>` in `ShioriExtras` field 5 (table in `docs/media-backup-format.md`); unknown or
invalid keys are skipped on restore. Not synced between devices (the reader look is per device), as today.
Fixture: `contracts/fixtures/novels/reader/settings-cases.json` (input → normalised output) read by the reader tests
and by each app's settings mapping.

### Reader contract (built in `shared/novel-reader`, 2026-12-08)
The model, ranges, defaults and messages are in `shared/novel-reader/README.md` ("Settings", "Read aloud"). Choices
made while building it: `sides` tap zones keep a centre strip (40–60 %) for the chrome; the reader's own
`followSystem` default is off (a host that only sends `theme` keeps working) and hosts may send `systemDark` with the
app's appearance; `publisherStyles: on` applies the EPUB's stylesheet (`open.css`) cut down to element selectors and
typographic properties, since sanitised chapters keep no classes; the reader reports `page`/`pages`, `progress`,
`wordsLeft`, `wpm` and `minutesLeft` in `position` (the host saves `wpm` and sends it back as a seed); auto-scroll and
auto page turns run inside the reader; read aloud is `tts` messages (native hosts speak and send `highlight`,
desktop asks the reader to speak with `engine: 'web'`).

## Details from catalogs (2026-12-08)

Like an anime page, a novel's title page gets rich information from public catalogs, matched automatically. Goodreads has
no API and is never used. Fixtures: `contracts/fixtures/novels/details/` (`match-cases.json`, `link-cases.json`,
`cache-cases.json`, `parse-cases.json`, `fill-cases.json`, `responses/*`). Desktop reference: `yorin_novel::details`
(`crates/yorin-novel/src/details.rs`), `src-tauri/src/novels/details.rs`, `src/lib/novels/details.ts`.

### Which catalog
- **Book** entry (url `sha256:` with a file, a plugin novel tagged `book`, or any novel of a source whose `describe()`
  has `bookFiles: true`, i.e. a catalogue of books whatever the user's tag): Open Library and Google Books, both asked
  in parallel; both are already used for book search.
- **Light or web novel** (every other entry): AniList, format NOVEL, through the tracker's existing client with the public
  query and no token (`yorin_track::anilist::run`, `isAdult: false`). Queries: `details::anilist_search_query()` and
  `anilist_media_query()` (shared text, copy it).
- **Fallback (2026-12-08):** when the first group gives no confident match, auto-match and the Catalog first cover
  lookup try the other group. "Find details" (the user's own search) asks all three catalogs. "No match" is remembered
  only when every catalog asked answered: a catalog error (offline, HTTP 429) is never cached as a miss.
- Requests are the normal guarded HTTP with the generic `Yorin (https://yorin.app)` user agent, no cookies and never a
  plugin's session or headers. The webview holds no secrets and makes no request (covers go through the app's image route).

### Auto-match (when the title page opens, no link and nothing cached)
1. Query by the entry's main title (the text before the first `:` or `(`) plus the first author when known (Open Library
   `title=`/`author=`, Google `intitle:"…" inauthor:"…"`, AniList `search`). One search per catalog, 10 results.
2. Score every candidate 0 to 100 with **integer maths** (so all platforms get the same number):
   `score = (60 * title + 30 * author + 10 * year) / 100`, integer division.
   - *Title* (0..100), on the words of `normalise(mainTitle)` (NFKC, lowercase, non-alphanumerics to spaces) without a
     leading `the`/`a`/`an`, and after removing a volume marker: a trailing `vol|volume|book|part|bk|no` + number, or a
     bare trailing number of at most 99 when a word precedes it. Equal words 100; the shorter contained in the longer
     `95 * short / long` (words); otherwise `60 * sharedWords / unionWords`. Both sides have a volume and they differ: 0;
     only one side has a volume: `title * 90 / 100`. For AniList the best of the title, english, romaji and native names.
   - *Author* 100 when a surname is shared (entry authors split on `;`, `&`, ` and `, ` / `; a surname is the part before a
     comma, else the last word; words of one letter dropped), 0 when both sides have authors and none match, 50 when
     either side has none (AniList: staff whose role contains "story").
   - *Year* 100 when entry and catalog years are within 1, else 50 (never rejects; the desktop entry has no year, so 50).
   - *Penalty*: minus 50 (floor 0) when the candidate's full normalised title contains a marker the entry's title lacks:
     summary, study guide, analysis, workbook, companion, omnibus, box set, boxed set, boxset, collection, trivia,
     cliffsnotes, sparknotes, critical essays.
3. Accept the best candidate with score >= **80** (the first of equal scores; catalog order Open Library, Google Books).
   An exact title alone (author and year unknown) scores exactly 80, an exact title with a different author 65: rejected.
   Nothing accepted: the page shows "Find details" and the miss is remembered for a day. Never a wrong auto-match.

### The link (no schema change)
- Table `novel_external_id(novel_id, provider, value)`. Tracking and the book sheet already use providers `anilist`,
  `mal`, `hardcover`, `openlibrary`, `isbn` for **their** links; the details link never touches those.
- Provider **`details`**, value `<catalog>:<id>:<auto|manual>` with catalog `openlibrary` (work id `OL100W`),
  `googlebooks` (volume id) or `anilist` (media id); **`none:manual`** means the user unlinked. Split on the first two `:`.
  A value that does not parse counts as no row.
- Rules (`link-cases.json`): auto-match writes only when there is **no row**; a manual choice or an unlink is never
  overridden by auto-match; a manual choice replaces anything; unlink writes `none:manual` and deletes the cache, and the
  page then never auto-matches again (the user can still "Find details").
- The row travels with backups and account sync like the other external ids (a union by provider). A platform that does
  not know `details` must keep it.

### The cache (not in backups)
- A file per novel in the app's cache folder (desktop `<cache>/novels/details/<novel id>.json`):
  `{fetchedAt, details}` with `details` null for "no match". Nothing in the database but the link.
- Linked: fresh for **30 days**, then stale: shown at once and refreshed in the background (failure keeps the old copy).
  A cache for another catalog/id is ignored. No link: a remembered "no match" is fresh for **1 day**.
- One request per catalog on a page open that needs it, none while fresh. Refreshing a linked entry: Open Library
  `search.json?q=key:/works/<id>` plus `/works/<id>.json` for the description (the search has none), Google
  `volumes/<id>`, AniList `Media(id:)`.

### The model (`parse-cases.json` pins the parsers; the recorded answers are in `responses/`)
`catalog, id, title, authors, year (first published), coverUrl (large), description (plain text: `<br>`, `</p>` to line
breaks, tags removed, entities decoded), genres (at most 8, no repeats; Google categories split on `/`), rating (0 to 5, one
decimal; AniList `averageScore / 20`), ratingCount, pages, publisher, series {name, position}, isbn (13 preferred),
linkUrl (Open Library work page, Google `infoLink` as https, AniList `siteUrl`)`. Series come only from a trailing
bracket in the catalog's title (`(Name #2)`, `(Name, Book 2)`, `(Name Vol. 3)`) or a Google subtitle that is only that.

### Covers per source: "Catalog first" (`cover-cases.json`)
A setting in each source's Settings sheet (desktop `NovelSettingsSheet.svelte`, above "Load through browser"), **Covers**:
`Source` (default) or `Catalog first`. Stored locally per source id (desktop `<app data>/novels/cover-modes.json`), like the
other per-source settings: not in backups, not synced (the plugin settings are not either).
- **Source**: the plugin's cover; the catalog cover only when the plugin's is missing or fails to load (title page, where the
  details are). No lookups at all for grids.
- **Catalog first**: wherever a novel of that source shows a cover (browse and search grids, library, home shelves, history,
  title page) the matched catalog cover when there is one, else the plugin's. The precedence is pinned by `cover-cases.json`
  (mode x plugin cover ok/missing/failed x catalog match/matchFailed/none/pending -> shown `entry`/`catalog`/`placeholder`;
  `pickCover` in `src/lib/novels/details.ts`).
- **Lazy lookup** for cards without a match: when a card first scrolls into view (200 px early) it asks for its novel; at most
  **2 lookups in flight**, in the order asked; a novel is asked once (a result, "no match" included, is kept for the session
  and in a cache file `<cache>/novels/covers.json` keyed `<source id>|<url>` for 30 days); a failed lookup is retried only
  when the card becomes visible again. A lookup is the auto-match of this section (same scoring, same threshold); a novel with
  a details link uses the cached cover of the link; an unlinked novel shows the plugin's. Until the answer arrives a card keeps
  the plugin cover or the generated placeholder at the same size, so nothing jumps. Sources on `Source` ask nothing
  (`LookupQueue` in `src/lib/novels/coverQueue.ts`, tested against `queue.maxInFlight`).

### The page (`fill-cases.json`)
The plugin's or user's own fields are never overwritten in the database; the page shows them first and fills gaps:
- description: the entry's if it has at least 60 characters, else the catalog's when longer;
- genres: the entry's, else the catalog's first 8; cover: the entry's, with the catalog cover as the fallback when it is
  missing or fails to load (a book without a cover shows the catalog cover).
- A **Details** block under the head: rating stars (nearest half) and rows Rating (`4.2 · 1,203 ratings`), Pages, First
  published, Publisher, Series (`Book 2 of Wayfarers`, `Book 2.5 of …`, `Wayfarers series` without a position), ISBN, then
  `From Open Library` / `From Google Books` / `From AniList` linking to `linkUrl` and "matched automatically" or "your match"
  with the catalog's title. Only the rows with a value; no rows, only the source line.
- States: loading skeleton for the block; no match (`No details from catalogs yet.` + **Find details**); unlinked (same
  with `Details are unlinked.`); offline or error (quiet one line, **Retry**, no toast); long text (the synopsis keeps its
  clamp and "More"). The More menu has **Change match…** (**Find details…** when unlinked) and, when linked, **Unlink
  details**.
- **Change match** sheet: a search field filled with the entry's title, results of this kind's catalogs (likeliest first by
  the same score) with cover, title, author, year and catalog, **Use this** (a manual link; the current one says Current),
  a note when a catalog did not answer, retry on failure. Typing searches after a short pause.

## Design pass: title page and reader (2026-12-08)
The user asked for a reading experience that "looks amazing" and has every option people expect, above all for
chapter books and EPUBs with chapters. One design for all three apps (desktop builds it first, iOS and Android port
it); the house look (night indigo, moon cream, gold `#FFC27A` accent, Outfit UI, Newsreader book serif) stays.

### Title page (every entry: web novel, light novel, EPUB, PDF, other files)
```
┌─────────────────────────────── backdrop: the cover, blurred + dimmed, fading into the page ─────────────────┐
│ ┌──────┐  BOOK · COMPLETED                                                                                 │
│ │cover │  Two Harbours                       (serif, 2 lines max)                                          │
│ │ 2:3  │  Wayfarers, book 2                  (series, when known)                                          │
│ │      │  Kai Fixture  ·  ★ 4.5 (1,203)  ·  2014  ·  352 pages  ·  EPUB  ·  about 6 h                       │
│ └──────┘  [ ▶ Continue · 5. The Stair ]  [ In library ▾ ]  [ Track ]  [ ⋯ ]                               │
│           ━━━━━━━━━━━░░░░░░░░  38% · chapter 5 of 14 · 3 h 40 min left                                     │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
  About                                           │  Details   (catalog card: rating, pages, published,
  synopsis (5 lines, More), genre chips           │             publisher, series, ISBN, From <catalog>)
  Contents   14 chapters · 6 h        [search][⋯] │  Your reading  (started, last read, bookmarks n,
   ✓ 1  Dusk                        12 min        │                 highlights n; each opens the reader list)
   ✓ 2  The Stair                    9 min        │  Source     (name, open in browser / file location)
   ● 5  A Letter         38% ·      14 min ▶      │
     6  Low Tide                     11 min       │
```
1. **Hero:** blurred cover backdrop (like the anime page's art), kicker `KIND · STATUS`, serif title, series line,
   one meta line (author links to search; rating, year, pages or chapter count, format, total reading time; each part
   only when known). One primary button: **Start reading**, **Continue · <chapter>** or **Read again** (finished).
   Secondary: In library (categories), Track, Download (web novels with downloads), More. Progress bar + one line
   under it only once started.
2. **No "Reader preview" block** on the title page (it moves into the reader's settings sheet as its live preview).
3. **Body:** two columns at ≥ 1100 px (main + 340 px side), one column below. Main: About, then **Contents**. Side:
   Details (catalog), Your reading, Source.
4. **Contents for books too:** an EPUB shows its own table of contents (nav/NCX), nested levels indented (max 3,
   deeper folded into the parent), each row: read state (✓ read, ● current with %, blank), title, estimated minutes.
   Entries without a TOC fall back to the spine with "Section n". PDFs show the outline when there is one, else
   nothing. Web/light novels keep the chapter list (volumes collapsible, search, sort, unread/downloaded filter,
   select mode) restyled to the same rows (date instead of minutes, download state icon).
   This changes `page-states.json`: books with chapters get `chapterList: true` and a new `contents: "toc" | "chapters"
   | "outline" | "none"`; per-chapter downloads/updates stay web-only.
5. The current row is highlighted (accent bar) and scrolled into view; hover/focus shows ▶ to open there.
6. States: skeleton hero + rows while loading, "No contents in this book" one line, errors with Retry.

### Reader
```
 ‹  Two Harbours · 5. A Letter                                   ☰  ⌕  🔖  Aa  ⋯      (auto-hides)
                         FIVE
                      A Letter                  (chapter opening: number kicker, serif title, space above)
     T here was a letter on the table, folded twice…   (drop cap, first line small caps; books default)
                          ⁂                     (scene breaks: hr, "* * *", "***" → ornament)
 5. A Letter                                                    p. 4 of 12 · 7 min left in chapter
 ◀ ─────|────|──●─|─────|────|──── ▶   whole-book scrubber with chapter ticks (books) / chapter scrubber (web)
```
1. **Chrome:** top bar (back, book · chapter, Contents ☰, Search ⌕, Bookmark 🔖, Aa settings, More: read aloud,
   auto-page, full screen, book details). Bottom bar: scrubber (books: the whole book with chapter ticks and a
   tooltip naming the chapter; web novels: the chapter), prev/next chapter, the position line. Both hide while
   reading, return on tap/move/Esc.
2. **Running header and footer** in paged mode (chapter title left, `p. 4 of 12 · 7 min left` right), quiet text in
   the page margins; settings `showHeader`/`showFooter` (default on).
3. **Contents panel** (left side sheet; tabs **Contents · Bookmarks · Highlights**): the same TOC/chapter rows as the
   title page, current item highlighted and scrolled to; bookmarks with snippet, chapter and date; highlights with
   colour, text and note. Click jumps; Delete removes.
4. **Search in the book** (⌘F / Ctrl+F): EPUB and local files search every chapter; web novels search downloaded
   chapters plus the open one (says so). Results grouped by chapter with the match in context; Enter/↓ next.
   In the page, matches are marked and the current one scrolled to.
5. **Bookmarks:** the toggle saves the current locator; a ribbon shows at the page's top-right when the page holds a
   bookmark. (Chapter bookmarks from Mihon stay as they are.)
6. **Highlights and notes:** selecting text opens a small bar: 4 colours (yellow, green, blue, pink), Note, Copy,
   Read aloud from here. Tapping a highlight reopens it (change colour, edit note, delete).
7. **Footnotes** open in a popover (EPUB `noteref`/`epub:type="footnote"` and plain `#fn` links), never a jump.
8. **Typography (books):** chapter opening as above; drop cap (`dropCap`, default on for books, off for web novels);
   scene-break ornament; images fit the page with captions; wide tables scroll sideways; justify + hyphenation default
   on for books.
9. **Page turns:** `pageTransition` slide | fade | none (default slide; none when reduce motion is on). Two-page
   spread on wide windows in paged mode (`columns: auto` → 2 at ≥ 1200 px).
10. **End of a chapter** (scroll mode): a card "Next: 6. Low Tide · 11 min" that continues on scroll/click; the chapter
   is marked read when its end is reached. **End of the book:** "You finished Two Harbours" with Rate (the linked
   tracker), Mark finished, Read again, Back to the book.
11. **Keyboard (desktop):** ←/→ and Space page, [ ] chapter, T contents, B bookmark, ⌘F search, A settings, R read
   aloud, F full screen, Esc closes the top layer, ? lists them.
12. **Settings sheet** keeps its sections (Text · Page · Colours · Content · Reading · Profiles) with the live preview
   page at the top (the old title-page preview); new keys `dropCap`, `pageTransition`, `showHeader`, `showFooter`
   go into the shared settings contract (`settings-cases.json`), with backup keys like the others.

### Page turning and status

(2026-12-08, from the Moon+ Reader comparison.) All in the shared reader and the settings sheet; keys in `docs/media-backup-format.md`.

- **Page turns:** none, slide, cover (the next page slides over the current one), fade, curl (a light CSS 3D flip, a
  slide without 3D) and scroll-by-page (vertical); speed fast/normal/slow; no animation under reduced motion; a swipe
  goes the way the page moves.
- **Tap zones:** Left/right, Wide sides, Bottom half (next), a 3x3 grid and Off. The grid maps its nine cells to back,
  next, menu, bookmark or nothing (centre = menu by default) and is edited by clicking a cell.
- **Status bars:** header and footer each have left, centre and right slots; a slot shows nothing, the chapter or book
  title, page in the chapter ("4 / 12"), page in the book ("142 / 356"), percent of book or chapter, time left in the
  chapter or book, the clock or the battery (where the host knows it). Defaults: header left = chapter title; footer =
  page in chapter, page in book, time left in the chapter. They also show in scroll mode, as a quiet bar.
- **Book pages** are an estimate: words per page measured on the open chapter under the current layout, applied to every
  chapter's word count; they hold while reading and change with font, size and margins; web novels count the chapters
  the host knows and show a `~`. The scrubber tooltip reads "p. 142 · Chapter 5: The Bell".
- **Settings sheet:** a "Turning" section (animation with a live preview, speed, tap zones with the cell editor, swap
  taps) and a "Status" section (header/footer toggles, slot pickers, a mini page preview). Volume-key page turning is
  shown only on hosts that have it (not desktop).

### Annotations (bookmarks with a location, highlights, notes)
New table `novel_annotation`: `_id`, `novel_id`, `chapter_url`, `locator` (the reader's locator JSON), `kind`
(0 bookmark, 1 highlight), `color` (0–3), `text` (the quoted text, ≤ 1000 chars), `note`, `created_at`,
`updated_at`. iOS GRDB migration first, desktop re-exports the schema, Android migration. Backup:
`BackupNovel` field 19 `annotations` (repeated `BackupNovelAnnotation`; 17 and 18 are taken by `externalIds` and
`viewerFlags`); restore merges by
(`chapter_url`, `locator`, `kind`), newest `updated_at` wins. Not in account sync in this pass.
Fixtures: `contracts/fixtures/novels/annotations/` (backup round trip, merge cases).

### Order
1. Fixtures and the shared reader (`shared/novel-reader`: chapter opening, drop cap, ornaments, header/footer,
   transitions, spread, search marking, highlight rendering and the selection bar messages, footnote popover).
2. Desktop: title page and reader (no schema), screenshots light/dark at 1024×700 and 1600×1000, reviewed.
3. Annotations: schema + backup through `yorin:contracts-keeper` (iOS migration first), then desktop.
4. iOS and Android port 1–3 in parallel.

## Data, backup, sync

**Tables.** They are written as a GRDB migration `v110-novels` in `MangaData/Novels/NovelSchema.swift` (the desktop
takes it with `just desktop-export-schema`). Android gets its own `novel.db` (module `data-novel`, as `data-media`), so
Mihon's migrations never collide.

- `novel` (id, source, url, title, author, artist, description, genres, status, cover_url, kind
  `0 web · 1 light · 2 book`, favorite, date_added, last_update, initialized, viewer_flags, chapter_flags, file_path
  null)
- `novel_chapter` (novel_id, url, name, number, volume, date_upload, date_fetch, read, bookmark, locator TEXT, progress
  REAL, last_read, downloaded)
- `novel_history`, `novel_category`, `novel_categories`, `novel_external_id` (anilist, mal, hardcover, openlibrary,
  isbn)
- `novel_track` (as `media_track`)
- `novel_source_repo` (url, name, kind `lnreader`)
- `novel_sync_changes` (triggers, as `v102-media-sync`)

**Backup.** New top-level fields, which Mihon, J2K and Aniyomi all skip:

| Field | Message |
| --- | --- |
| 7701 | `BackupNovel` (repeated): 1 source, 2 url, 3 title, 4 author, 5 artist, 6 description, 7 genres (repeated), 8 status, 9 coverUrl, 10 kind, 11 dateAdded, 12 favorite, 13 categories (order values), 14 chapters, 15 history, 16 tracks, 17 externalIds, 18 viewerFlags |
| 7702 | `BackupCategory` (repeated): novel categories, with field 3 = local id |
| 7703 | `BackupNovelSource` (repeated): 1 name, 2 source id |
| `ShioriExtras` 6 | `novelRepos` (repeated `{1 url, 2 name}`) |

- `BackupNovelChapter` carries: 1 url, 2 name, 3 number, 4 volume, 5 read, 6 bookmark, 7 locator, 8 progress,
  9 dateFetch, 10 dateUpload, 11 lastRead.
- Settings travel as `novels.*` keys in `ShioriExtras` 5.
- Repos are **not** added to `MediaSourceRepo` (field 4), because older apps would install them as media repos.
- Lean by default: only chapters with state are written.
- Book files and OPDS credentials are never written to a backup. A restored local book shows "File missing: import
  it again". When the user imports it again, it matches by `sha256`.
- Restore rules are the media ones (match on source and url; read is OR-ed; the later `last_read` wins the locator).
- The rows go into `docs/media-backup-format.md` and `BackupFieldPlan.swift`.
- New fixture `contracts/fixtures/backup/novels_small.tachibk` plus `novels_expected.json`. Stock Mihon must still
  restore its manga from it.
- New tracker id **Hardcover = 7702** (77xx range; Trakt is 7701).

**Folder sync.** `Shiori Sync/novels/<installID>.json.gz` follows `docs/media-sync.md`'s rules:

- Keys are per field and the last writer wins.
- The locator is last-writer-wins and carries the device that set it, which gives the label "Continue on iPad ·
  Ch. 48".
- Read state: seen-style OR on a tie.
- Categories match by `sync_uuid`; trackers merge per field.
- Older builds never look in `novels/`.

New merge cases go in `contracts/fixtures/sync/` (desktop `crates/yorin-sync/src/merge.rs` gets `merge_novels`).

**Account sync.**
- `item_key = novel:<source>:<url>`, `kind = 'novel'`, and `unit_key` = the chapter url.
- Progress `data = {read, locator, progress}`. For the server's tie-break on equal times, `position_ms` carries
  `round(progress × 1,000,000)`.
- Category kind `novel`.
- This needs a **server migration** (`backend/yorin/supabase/migrations/2026…_novel_kind.sql`) that widens the two
  `kind` checks. It is written by an agent and **deployed by the user**, never by an agent.
- Every app must ignore item keys it does not know (phase 0 task).
- New `merge-cases.json` entries: a novel locator tie, and an older progress losing.

## Plan

Effort is counted in **agent batches**: one agent run that ends in one reviewed, checked commit on one platform.

### Phase 0: shared foundations (no user-visible change, ships inside the next normal releases)

| Task | Where | Agent (model) | Check |
| --- | --- | --- | --- |
| Unknown item keys and kinds are skipped, not deleted, in account sync; folder sync ignores unknown folders | iOS `CloudRow.swift` (already does), Android `feature-account` + `A/mihon/feature/account`, desktop `crates/yorin-account/src/merge.rs` | `yorin:android-dev`, `yorin:desktop-dev` (sonnet), 1 batch each | a `merge-cases.json` case with a `novel:` row |
| Server migration that widens the `kind` checks | `backend/yorin/supabase/migrations` | main session (opus) writes it; **the user deploys** | `backend/yorin/tests/sync_diff.sql` |
| `shared/novel-runtime` (prelude, vendor build, licences, Node harness, sha256) | new | `yorin:desktop-dev` (sonnet), 2 batches | harness passes recorded fixtures for a test plugin we write ourselves (`contracts/fixtures/novels/plugins/example`) |
| `shared/novel-reader` (sanitize, paginate, locator, bridge) | new | main session (opus) designs; `yorin:desktop-dev` (sonnet) builds, 3 batches | vitest on `contracts/fixtures/novels/blocks` and the locator cases |
| Backup field plan, novel ids and EPUB fixtures | `contracts/fixtures/{backup,novels}`, `docs/media-backup-format.md` | `yorin:contracts-keeper` (opus), skill `yorin:contract-change`, 1 batch | YOR-5: iOS MediaCoreTests and MediaFixtureExportTests, Android unit tests, desktop `cargo test` |
| Schema `v110-novels` (tables only, no UI) and export | iOS `MangaData/Novels/NovelSchema.swift`, `Schema.swift`; desktop `just desktop-export-schema` | `yorin:ios-dev` (sonnet), 1 batch | `swift test` MangaDataTests, `desktop-test-rust` |
| `shared/` is public (the export is a `git archive` of `main`): no private paths or site names in it | `shared/` | main session | `yorin:public-safety-check` |

About 10 batches. The contracts work runs first; the two `shared/` packages and the schema then run in parallel.

### Phase 1: Novels on desktop (reader, local EPUB, LNReader plugins, AniList/MAL)

Desktop goes first, which deviates from YOR-8 (see Decisions).

| Task | Files | Agent | Batches |
| --- | --- | --- | --- |
| `crates/yorin-novel`: rquickjs engine per plugin (pattern of `yorin-media-src/src/engine.rs`), LNReader repo index (`plugins.json`), manager, filters | new crate | `yorin:desktop-dev` (sonnet) | 2 |
| EPUB parser (zip, OPF, nav/NCX, cover) | `crates/yorin-novel/src/epub.rs` | same | 1 |
| Repository, Tauri commands, the `yorin-book://` protocol, downloads | `src-tauri/src/novels/{mod,commands,protocol}.rs`, `crates/yorin-downloads` | same | 2 |
| Fourth mode: `nav.ts`, `tokens.ts` `ModeId`, `title.ts` `Kind`, Sidebar tile, Home rows | `src/lib/…`, `src/routes/(app)/+page.svelte` | same | 1 |
| Library, categories, smart categories, title page, source browse, Manage sources tab, global search section | `src/routes/(app)/{library,title/[kind]/[id],sources,search}`, `src/lib/novels/*` | same | 3 |
| Reader host (route `src/routes/novel-reader`), settings panel, keyboard | new | same | 2 |
| Updates, History, library update | `src/routes/(app)/{updates,history}`, `crates/yorin-core/src/library_update.rs` | same | 1 |
| Backup 7701–7703, folder sync `novels/`, account sync `novel` | `crates/yorin-backup`, `crates/yorin-sync`, `crates/yorin-account` | same | 2 |
| AniList (`format: NOVEL`) and MAL (`light_novel`, `novel`) binding and import | `crates/yorin-track/src/{anilist,mal,import}.rs` | same | 1 |
| What's new, feature switch, `docs/PARITY.md` rows | `src/lib/whatsnew/releases.ts` | same | 0.5 |

About 15 batches. Checks: `just desktop-check`, `just desktop-test-rust` (`-j 4`, through the shared heavy-build
lock), `just desktop-shots` light and dark, reviewed with skill `yorin:ui-ux`, then a final review in the main session. **Parity:** Novels rows go into
`docs/PARITY.md` as 📅 on iOS and Android, and NEXUS tasks are created for phase 2.

### Phase 2: iOS and Android (in parallel; one heavy build at a time, YOR-4)

| Task | iOS (`yorin:ios-dev`, sonnet) | Android (`yorin:android-dev`, sonnet) |
| --- | --- | --- |
| Runtime | `Sources/NovelRuntime/` (JSContext, `__novelHost` on `SourceRuntime/Fetch.swift`), repo + installed store | `A/mihon/feature/novels/runtime/` (QuickJS as `MediaJsContext.kt`, http via `MediaBridgeHttp.kt`) |
| EPUB | `Sources/NovelCore/Epub.swift` (the zip code from `LocalImport`) | `core/archive` (extend `EpubReader.kt` for text) |
| Data | `MangaData/Novels/*` records and queries | `data-novel` module (SQLDelight), domain `shiori/domain/novel` |
| Mode and UI | `MediaMode.swift` + `.novels`, `RootView`/`SidebarShell`, `App/Novels/{Library,Detail,Browse,ReaderHost,ReaderSettingsSheet}.swift`, `Routes.swift` cases | `MediaPreferences.kt` `NOVELS`, `MediaModeChip.kt`, `A/mihon/feature/novels/ui/*`, `NovelReaderActivity` (WebView + Compose chrome) |
| Import | `LocalImportSheet.swift` (+ `.epub`), Files and iCloud | SAF picker |
| Lists | Recents (`RecentsLogic.swift`), `GlobalSearchView.swift`, `ManageSourcesView.swift`, `LibraryUpdater` | `MediaUpdatesViewModel`, `SearchSections.kt` (+ `NOVELS`), `ManageSourcesScreen.kt`, `SmartCategories.kt` |
| Backup and sync | `BackupFieldPlan.swift`, `Backup.swift`, `MangaSync` novels file, `CloudRow` `novel:` | `Backup.kt` 7701–7703, `NovelBackupCreator`/`NovelRestorer`, account `novel` rows |
| Trackers | `App/Tracking/AniList.swift`, `MyAnimeList.swift`, `TrackerImportView.swift` | `data/track/anilist`, `myanimelist`, `A/mihon/feature/trackerimport/` |
| What's new | `ReleaseNotes.swift`, `FeatureSwitch.swift` | `A/mihon/feature/whatsnew/` |

About 15 batches per platform. iOS runs first in each pair of batches, so it stays the reference for behaviour.
Checks (every heavy build or test queues on the shared lock: `lockf -t 5400 "$(git rev-parse
--path-format=absolute --git-common-dir)/yorin-heavy-build.lock" <command>`):
- iOS: `just test-ios "Yorin Test"` on the shared simulator (created once if missing, shut down afterwards, never
  deleted), `leak-guard`, and screenshots in light and dark.
- Android: `./gradlew` unit tests for both flavors and screencaps.
- Both: every contracts fixture (YOR-5).

Android TV gets a ➖ row in `docs/PARITY.md`.

### Phase 3: books (iOS first, then Android and desktop ported in parallel with `yorin:port-from-ios`)

| Task | Notes | Batches per platform |
| --- | --- | --- |
| OPDS 1.2 (Atom) and 2.0 (JSON) client in Servers | Navigation and acquisition feeds, OpenSearch, Basic auth (credentials in Keychain, EncryptedSharedPreferences or the OS keychain), page-streaming ignored. Presets: Calibre-Web (`/opds`), Kavita (`/api/opds/<key>`), Komga (`/opds/v1.2/catalog`), Standard Ebooks (Patrons Circle email). Fixtures `contracts/fixtures/novels/opds/` | 2 |
| Project Gutenberg | Its OPDS 2 feed. Downloads are rate-limited (one at a time, a pause of 2 s or more), per its robot policy | 0.5 |
| Book search and metadata | Open Library (`search.json`, covers), Google Books (`volumes`, works without a key), AniList for light novels. A single "Find a copy" action looks in Gutenberg, OPDS servers and plugin search | 1.5 |
| Discover rows | AniList trending light novels, Open Library trending, Gutenberg popular | 1 |
| PDF | iOS PDFKit, Android `PdfRenderer`, desktop pdf.js (Apache-2.0). Position is the page index; no reflow | 1.5 |
| Hardcover tracker | GraphQL `api.hardcover.app/v1/graphql`, with a personal API token pasted in Settings (there is no OAuth). Covers `user_books` status, progress and rating, plus import | 1.5 |

About 8 batches per platform. Audiobookshelf has no OPDS of its own (see Risks), so it gets no preset.

## Parity

`docs/PARITY.md` has a "Novels" section (one row per feature, TV ➖). The public list, `apps/web/src/lib/features.ts`,
has the matching area **Novels** with these entries, each available on iPhone, Android and desktop and not on
Android TV: Novel sources, Novel reader, Your own books, Book servers, Book discovery, New chapters, Novel tracking,
Novels in backups and sync.

## Risks and licences

- **Plugin compatibility.** Some plugins use APIs beyond the core, such as forks' extra `@libs`, `webStorageUtilized`
  or `fetchProto`. A plugin that calls a missing module fails with "needs <module>", shown in Manage sources.
  Compatibility will be measured by hand against the official repo in a dev build, never in CI.
- **Engines.** JavaScriptCore has no `require`; QuickJS-NG and dokar QuickJS differ slightly. The prelude polyfills
  what ScanCore found missing (`Array.prototype.at`, `structuredClone`, …), and the Node harness plus one smoke test
  per platform catch drift.
- **Legal.** We ship no plugin, no repo and no site names (the leak check enforces it); the test plugin targets a
  fixture site we record ourselves.
- **Web view memory** on old Android devices with long chapters: render a window of about 200 blocks around the
  position, and virtualise in scroll mode.
- **Account sync** depends on a server migration the user deploys. Until it is live, novel rows are kept local, and
  the app says "Novels sync after the next server update".
- **Between phases 1 and 2** a desktop backup restored on a phone drops its novels; What's new says so.
- **Licences:**
  - LNReader plugins and app: MIT. No plugin code is copied; users install plugins.
  - ScanCore: MIT; adapted parts get a header (`apps/android/AGENTS.md` rule).
  - Vendored libraries: cheerio (MIT), htmlparser2 (MIT), the fb55 `dom*`, `css-*`, `entities` and `nth-check`
    packages (BSD-2-Clause), boolbase (ISC), dayjs (MIT), `@noble/ciphers` (MIT).
  - Fonts: Newsreader and Atkinson Hyperlegible, both OFL.
  - pdf.js: Apache-2.0.
  - Open Library data: no key needed, and requests send a generic `Yorin (https://yorin.app)` User-Agent with no user
    details. Gutenberg catalogue data is public domain. Standard Ebooks books are CC0, but their OPDS feed needs
    Patrons Circle.
- **Checked 2026-12-07:**
  - Audiobookshelf has no OPDS feed of its own (its feature request #1953 is open); users can point the generic OPDS
    client at a third-party bridge. No Audiobookshelf preset.
  - Kavita serves OPDS 1.x (plus OPDS-PS) at `/api/opds/<api key>`; no OPDS 2.0 found. The OPDS 1.2 client covers it.
  - Hardcover `status_id`: 1 want to read, 2 currently reading, 3 read, 4 paused, 5 did not finish, 6 ignored
    (docs.hardcover.app, User Books schema).

## Out of scope (v1)

Fixed-layout EPUB, DRM, comics in EPUB (those stay in the manga reader), highlights and notes, dictionary lookup,
translation, text-to-speech (later; the block model is ready), LNReader backup import, Android TV, the website beyond
its features list, and the Friends build (nothing social here).

## Decisions

Approved by the maintainer on 2026-12-07 as recommended. Decision 2 is provisional: the shared reader ships first,
and switching to native text engines stays open once the maintainer has used it. Keep the reader behind the `bridge.ts`
messages so a native engine could replace it without touching data, locators or sync.


1. **Phase order: desktop first** (deviates from YOR-8). *Recommend yes.* The reader runs in a web view, which is the
   desktop's home ground. The designs exist only for desktop, and ScanCore, the reference host, is a desktop app.
   Because the reader and plugin shim are shared bundles, iOS gets the same behaviour, not a port. The iOS schema
   still comes first (phase 0), so YOR-8's data rule holds.
2. **One shared web-view reader instead of native text engines** (TextKit 2, Compose text). *Recommend the shared
   reader:* positions are identical by construction and the work is a third of building three engines. Cost:
   less native text selection feel, and web view memory on low-end Android.
3. **Own `novel_*` tables and backup fields 7701–7703** instead of `media.kind = 4`. *Recommend own tables:* media
   rows go into Aniyomi's anime fields, so Aniyomi would show novels as broken anime, and episodes have no locator.
4. **Plugin source id without the repo URL** (`md5("lnreader|"+id)`). *Recommend yes:* a mirror or fork of the
   repo keeps the user's library. The risk is two forks with the same id behaving differently, which is rare and
   fixed by reinstalling.
5. **Hardcover by personal token** (no OAuth exists). *Recommend yes*, with the token kept in secure storage only.
6. **Android TV ➖.** *Recommend yes*; revisit if users ask.

## Sources

- LNReader plugin API and repo manifest format: the LNReader project (github.com/LNReader/lnreader), its plugin docs and `Plugin` types
  (MIT, checked 2026-12-07).
- ScanCore LNReader host: github.com/medium-gh/scancore `resources/plugins/{prelude,runtime}.js`,
  `vendor-licenses.txt`, `src/plugins/PluginSource.h` (MIT).
- Hardcover API: docs.hardcover.app (GraphQL endpoint, `user_books.status_id`).
- OPDS: komga.org/docs/guides/opds (v1.2 catalog URL); wiki.kavitareader.com/guides/features/opds.
- Standard Ebooks feeds and Patrons Circle access: standardebooks.org/feeds.
- Project Gutenberg OPDS (OPDS 2 in testing, XML feeds due to retire in 2027) and robot policy:
  gutenberg.org/ebooks/offline_catalogs.html, gutenberg.org/policy/robot_access.html.
- Desktop Novels designs: `docs/design/desktop-2026-12/README.md`.
