# Novel fixtures

Golden fixtures for the Novels section (`docs/NOVELS_PLAN.md`, "Logic and the shared code" and "Data, backup,
sync"). Every platform that implements a piece must read the matching file in a test (YOR-5). Everything here is
written for Yorin: CC0, our own text, no real book and no real novel site (`novels.example`, `books.example`).

| Path | What it pins | Owner |
| --- | --- | --- |
| `ids.json` | source ids, local book urls, item and unit keys | this folder |
| `epub/*.epub`, `epub/*.expected.json` | native EPUB parsing: metadata, cover, spine, TOC, chapter list | this folder |
| `epub/src/<name>/`, `epub/build.py` | the unzipped sources and the reproducible build | this folder |
| `plugins/example/plugin-bookfiles.js`, `expected-bookfiles.json` | the optional `getBookFiles` plugin method: `describe().bookFiles` and the checked file list | `shared/novel-runtime` |
| `plugins/example/plugin-waiting.js`, `expected-waiting.json`, `http-waiting.json` | `resolveBookFile` with `@libs/progress`: a stale candidate refreshed, a keyed link, a countdown 3, 2, 1, a non-2xx page holding the link, a 503 check without it, cancel (`example.test`) | `shared/novel-runtime` |
| `plugins/example/plugin-resolve.js`, `expected-resolve.json`, `http-resolve.json` | the optional `resolveBookFile` plugin method (`example.test`): `describe().resolveBookFile` and the checked entry | `shared/novel-runtime` |
| `cloudflare/check-cases.json` | a Cloudflare check vs its hard block page ("Sorry, you have been blocked") vs a plain 403: what opens the check window, what is a refusal (kind `blocked`, Try again and Open in browser), what is an HTTP error (2026-12-09) | `shared/novel-runtime` |
| `bookfiles/` | format detection for a downloaded book file (one sample per format, HTML, archives, unknown bytes) and the native downloader's cases | this folder |
| `opds/` | OPDS 1.2 (Atom) and 2.0 (JSON) feeds, OpenSearch, URL resolution and Basic auth: the model every platform must produce | this folder |
| `blocks/`, locator cases | sanitised blocks and locator round trips, read only by `shared/novel-reader` (vitest) | `shared/novel-reader` |
| `reader/settings-cases.json` | reader settings: defaults, `normalizeSettings` (clamps, steps, old `justify`/`margin` keys), custom-colour contrast, `novels.profiles` | `shared/novel-reader` |
| `details/*.json`, `details/responses/*` | details from catalogs (2026-12-08): auto-match scores, per-source cover precedence (`cover-cases.json`) and the lazy lookup queue, the `details` link rules, cache TTLs, parsers over recorded Open Library / Google Books / AniList answers, how the page fills gaps | this folder |
| `download/replace-cases.json` | what a book-file download does to the plugin entry it came from: a files-only entry is replaced by the book (library, categories, date added, tracks, `details` link, navigation) and the one-time startup cleanup (2026-12-08) | this folder |
| `annotations/` | bookmarks with a location, highlights and notes: `BackupNovel.19` round trip and the restore merge (2026-12-08) | this folder |
| `../sync/novel-merge-cases.json` | account-sync merge cases for `kind = 'novel'` rows | `contracts/fixtures/sync` |

## Which test reads what

Each platform reads the fixtures in these tests (keep this table current when a test is added or renamed).

| Fixture | iOS (`MangaKit`) | Android | Desktop |
| --- | --- | --- | --- |
| `ids.json` | `NovelIDsTests` (`NovelCoreTests`) | `NovelIdsTest` (`data-novel`) | `ids::tests` in `crates/yorin-novel/src/ids.rs` |
| `epub/*` | `EpubTests` (`NovelCoreTests`) | `EpubBookTest` (`core/archive`) | `epub::tests` in `crates/yorin-novel/src/epub.rs` |
| `opds/*` | `OpdsTests` (`NovelCoreTests`) | `OpdsFixturesTest` (`app`) | `opds::tests` in `crates/yorin-novel/src/opds.rs` |
| `plugins/example` (recorded plugin runs) | `NovelPluginFixtureTests` (`NovelRuntimeTests`) | `NovelRuntimeTest` (`app`, via `NovelTestSupport`) | `crates/yorin-novel/tests/plugins.rs` |
| `plugins/example/expected-bookfiles.json` (book files) | `NovelPluginFixtureTests.replaysTheBookFilesPlugin` (`NovelRuntimeTests`) | `NovelRuntimeTest` (`app`) | `book_files_plugin_replays_to_the_expected_results` in `crates/yorin-novel/tests/plugins.rs` |
| `plugins/example/expected-settings.json` (plugin settings) | `NovelPluginSettingsTests` (`NovelRuntimeTests`: replay per seeded storage, per-plugin-id isolation) | `NovelRuntimeTest` (`app`) | `settings_plugin_replays_to_the_expected_results`, `settings_are_isolated_per_plugin_id` in `crates/yorin-novel/tests/plugins.rs` |
| `plugins/example/expected-resolve.json` (resolve at download time) | `NovelPluginFixtureTests.resolvePluginReplaysToTheExpectedResults` (`NovelRuntimeTests`; `FixtureTransport` answers repeated requests in turn) | `resolveBookFile replays to the expected results` (`NovelRuntimeTest`) | `resolve_plugin_replays_to_the_expected_results` in `crates/yorin-novel/tests/plugins.rs` (the replayer answers repeated requests in turn, the last repeating) |
| `plugins/example/expected-waiting.json` (waiting pages, fresh links, progress, cancel; `plugin-waiting.js`, `http-waiting.json`) | `NovelPluginFixtureTests.waitingPluginReplaysWithProgressToTheExpectedResults`, `cancellingAResolveStopsItsTimersAndItsProgress` (`NovelRuntimeTests`) | `waiting pages replay with progress events and the expected requests`, `cancelling a resolve stops its timers, its progress and its requests` (`NovelRuntimeTest`) | `waiting_plugin_replays_with_progress_to_the_expected_results`, `cancelling_a_resolve_stops_its_timers_and_its_progress` in `crates/yorin-novel/tests/plugins.rs`; the runtime harness `shared/novel-runtime/harness/runtime.test.mjs` (`just novel-runtime-test`) |
| `cloudflare/check-cases.json` (check vs block, 2026-12-09) | `NovelBrowserDataTests.cloudflareCheckCases` (`NovelRuntimeTests`: `CloudflareChallenge.isBlockPage`/`isChallenge`, `looksLikeCheck`, `isCheckPage`); the plugin cases `novel/refused`, `novel/forbidden` in `errorKindsAreTyped` | `NovelCloudflareCasesTest` (`app`: `NovelBookFileDownloader.isBlockPage`/`looksLikeChallenge`/`isCheckPage`, `NovelBrowserPolicy.afterReplay`); `failures map to the host contract's kinds` (`NovelRuntimeTest`) | `cloudflare_check_cases` in `crates/yorin-net/src/lib.rs` (`is_block_page`, `is_challenge`) and `crates/yorin-novel/src/browser.rs` (`is_check_page`, `classify_refusal`); `http_errors_have_kinds` in `crates/yorin-novel/tests/plugins.rs`; the runtime harness (`cloudflare check cases: …`) |
| `bookfiles/signature-cases.json` (format detection; rewritten 2026-12-08 as `{file, hint, expected}`) | `BookFileDetectorTests.replaysTheSignatureCases` (`NovelCoreTests`) | `signature cases` (`NovelBookFileTest`, `NovelBookDetector`) | `signature_cases_match_the_contract` in `crates/yorin-novel/src/bookfile.rs` (`detect_book`) |
| `bookfiles/download-cases.json` (native downloader) | `NovelBookFileDownloadCasesTests.replaysTheDownloadCases` (`NovelRuntimeTests`, through `StubURLProtocol`) | `download cases` (`NovelBookFileTest`, `NovelBookFileDownloader` over a fake OkHttp transport) | `download_cases_match_the_contract` in `crates/yorin-novel/src/bookfile.rs` (`follow`, `classify_refusal`, `detect_book` over a fake server) |
| `reader/settings-cases.json` (reader settings, 2026-12-08) | `NovelReaderSettingsTests` (`MangaDataTests`: defaults, every case, contrast, profiles) and `NovelSettingsBackupTests` | `NovelReaderSettingsTest` (cases, contrast, profiles) and `NovelSettingsBackupTest` | `test/settings.test.ts` in `shared/novel-reader`; desktop: `src/lib/novels/prefs.test.ts` (vitest) and `yorin_novel::reader_prefs` tests (backup restore) |
| `page/page-states.json` (title-page states, 2026-12-08) | `NovelPageStateTests` (every case; `NovelCoreTests`) and `NovelPageTogetherTests` (together; `AppTests`); **pending**: the `contents` field and EPUB `chapterList: true` (2026-12-08 title-page pass) | `NovelPageStateTest` (every case) and `NovelImporterTogetherTest` (together; `app`); **pending**: the `contents` field and EPUB `chapterList: true` (2026-12-08 title-page pass) | `src/lib/novels/pageState.test.ts` (vitest, every case) and `a_downloaded_file_is_a_separate_book_and_the_web_novel_stays_as_it_was` in `crates/yorin-novel/tests/service.rs` (together) |
| `details/*` (details from catalogs, 2026-12-08) | `NovelDetailsTests` in `NovelCoreTests` (every file, plus `LookupQueue`) | `NovelDetailsFixturesTest` (`app`: match, link, cache, parse, series, text, fill, cover cases and the lookup queue) | `details::tests` in `crates/yorin-novel/src/details.rs` (match, link, cache, parse, text and series cases) and `src/lib/novels/details.test.ts` (`fill-cases.json`, `cover-cases.json`) and `coverQueue.test.ts` (queue; vitest) |
| `download/replace-cases.json` (2026-12-08) | `NovelBookPlaceTests` (`MangaDataTests`: `casesFollowTheRules`, `casesThroughTheDatabase`) | `NovelBookPlaceRepositoryTest` (`data-novel`: `cases follow the rules` over `NovelBookPlace` in `domain`, and `cases through the database`) | `place::tests::book_place_cases` in `crates/yorin-novel/src/place.rs`, `download_replace_cases_through_the_database` and `a_downloaded_file_takes_a_files_only_entrys_place_in_the_library` in `crates/yorin-novel/tests/service.rs` |
| `annotations/*` (2026-12-08) | `NovelAnnotationTests` (`MangaDataTests`) | `NovelAnnotationBackupTest` (`app`), `NovelAnnotationRepositoryTest` (`data-novel`) | `annotation_backup_cases` in `crates/yorin-backup/src/novel_model.rs`, `annotation_merge_cases` and `annotations_round_trip_through_a_backup` in `crates/yorin-backup/tests/novels.rs` |
| `../sync/novel-merge-cases.json` | `NovelMergeFixtureTests` (`YorinAccountTests`) | `MergeFixturesTest` (`feature-account`) | `novel_merge_fixtures` in `crates/yorin-account/src/merge.rs` |

## `ids.json`

- **Source id:** md5 of the UTF-8 key, the first 8 bytes read big-endian, sign bit cleared. That is the Stremio
  rule (`docs/MEDIA_SERVERS.md`); the first case, `stremio/all/1` → `8425771932667600381`, must equal
  `yorin_backup::STREMIO_SOURCE_ID` and Android's `MediaSources.STREMIO_ID`, so a reader can check its helper
  against a known value first. Ids are decimal strings (they exceed 2^53).
- **Keys:** `lnreader|<pluginId>`, `novel/local`, `opds/<serverURL>/<user>` (the server URL as saved: trimmed,
  without a trailing slash; the user empty when anonymous), `novel/gutenberg`, `novel/tracker` (a novel imported from an AniList/MAL list before it is matched; url `anilist:<id>` or `mal:<id>`).
- **Local book url:** `sha256:<lowercase hex of the whole file>`, so the same file matches on every device. One
  case hashes the committed `epub/epub2-ncx.epub`, which is stored uncompressed and so rebuilds byte for byte.
- **Item key:** `novel:<sourceId>:<url>`. A url may hold colons (`sha256:…`, `urn:uuid:…`): split on the first two
  colons only.
- **Unit key:** `ch:<chapter url>`, the account-sync key for chapters (`../sync/README.md`). A local book's chapter
  url is its spine item's zip path.

## `epub/`

| Book | Tests |
| --- | --- |
| `epub2-ncx.epub` | EPUB 2, OPF at `OEBPS/content.opf`, NCX TOC (one entry with a `#fragment`), cover from `<meta name="cover">`, a cover page with `linear="no"`, 3 chapters. Every entry stored. |
| `epub3-nav.epub` | EPUB 3, OPF at `EPUB/package.opf`, `nav.xhtml` with a nested TOC (2 volumes) and a landmarks nav to ignore, cover from `properties="cover-image"`, two `dc:title`s (main and subtitle), two `dc:identifier`s (the `unique-identifier` one is second), ruby with and without `rp`, an inline image (`../images/map.png`), a footnote (`epub:type="noteref"`) into a `linear="no"` notes file. Entries deflated. |

`<name>.expected.json` holds what the native parser must produce. All hrefs are **zip paths** (resolved against
the file that holds them, `..` folded, percent-decoded), TOC hrefs keep their `#fragment`.

- `metadata`: `title` (the `title-type` main one, else the first `dc:title`), `author` (the first `dc:creator`
  whose role is `aut` or has no role), `language` (the first `dc:language`), `identifier` (the `dc:identifier` the
  package's `unique-identifier` names).
- `cover`: EPUB 3 `properties="cover-image"`, else EPUB 2 `<meta name="cover" content="<manifest id>">`, else null.
- `spine`: every `itemref` in order, `linear` false only for `linear="no"`.
- `toc`: the `nav epub:type="toc"` (EPUB 3; any other nav is ignored), else the NCX `navMap`. `level` starts at 1.
- `chapters`, the list the apps show and store as `novel_chapter` rows:
  1. the linear spine items, in spine order; `number` is the 1-based position, `href` the item's zip path;
  2. `name`: the first TOC entry, depth first, whose href without its fragment is that item; else the item's
     `<title>`; else its file name without the extension;
  3. `volume`: for an entry below level 1, the title of its level-1 ancestor; for a level-1 entry that has
     children, its own title; otherwise null.

Ruby, footnotes and images inside chapters are for the reader; their blocks are pinned by `shared/novel-reader`, not
here.

Rebuild after editing a source: `python3 -I contracts/fixtures/novels/epub/build.py`. It writes `mimetype` first and
stored, then the rest in sorted order with a fixed time, and prints each file's sha256. If `epub2-ncx.epub`
changes, update its case in `ids.json`. Readers test the committed `.epub` files; they never rebuild them.

## `plugins/example/` book files

`plugin-bookfiles.js` (id `example-bookfiles`) implements `getBookFiles`; its recorded file lists
(`responses/bookfiles-*.json`, served from `novels.example/api/<path>/files` in `http.json`) mix valid entries on
`files.example.org` and `cdn.example.org` with ones the runtime must drop or clean: a bad scheme (`ftp:`,
`javascript:`, `data:`), unknown formats, a duplicate url in other case, `Cookie`/`Host`/`Content-Length` headers, a
path-like or 300-character name, a fractional, negative, string or unsafe size, and 25 volumes (only 20 kept).
`expected-bookfiles.json` is `{plugin, describe, calls}` like the other expected files (run every call with
`invoke` and compare), plus `withoutBookFiles`: `plugin.js`, which has no `getBookFiles`, must give the `plugin`
error "This source has no book files.". `format` is only a hint: an unknown one (`kepub`, a number) is left out and
the entry kept (2026-12-08). The rules are in `docs/NOVELS_PLAN.md`, "Book files".

`plugin-waiting.js` (id `example-waiting`, `https://example.test`) uses `@libs/progress`. `expected-waiting.json`:
`calls` (fresh runtime and replayer each) have `events` (the `reportProgress` updates the host receives, in order, timers
at any speed) and `requests` (the plugin's own requests, in order: the stale `/dl/old` is never among them); `sequences`
(a keyed link gets a new key per call); `cancel` (cancel after `afterEvents` updates: the timers stop, no more events or
requests, no result). A host without the progress hook must return the same results. `download-cases.json` adds the
refreshed and keyed addresses (only the new one is requested), a waiting page served as the file (`reject:html`) and
resolved addresses on a private network, link-local range or loopback (`reject:private-address`).

`plugin-resolve.js` (id `example-resolve`, site `https://example.test`) adds `resolveBookFile` for three generic
patterns: a redirect engine (`/download/1`, returned unchanged; the downloader follows the 302), a fresh-token engine
(the details page `/book/123` holds `/get?id=123&token=…`; two recordings, so two calls see two tokens) and a
landing-page engine (`/landing/7`, link `a.download-link` → `/files/book.pdf`). It replays `http-resolve.json`, where
**several recordings for the same request are answered in turn** (the n-th request gets the n-th, the last one
repeats). `expected-resolve.json` holds `describe`, `calls` (each on a fresh runtime and replayer), `sequences` (steps
run in order on one runtime and one replayer: the two-token case) and `withoutResolve` (`plugin-bookfiles.js` has no
`resolveBookFile`: the `plugin` error "This source does not resolve book files."). A result that fails the entry
check is the `plugin` error "The source could not resolve this file."; a browser check on the details page is a
`challenge` like any call.

## `bookfiles/`

Tiny files for the native format detection an app runs on a finished book-file download before it moves and imports
it (`docs/NOVELS_PLAN.md`, "Book files" > "Formats"), and the native downloader's cases. The reference
implementations are `shared/novel-runtime/harness/detect.mjs` and `download.mjs` (`detect.test.mjs` reads both
files).

**`signature-cases.json`** lists `{file, hint, expected, sha256, why}`: given `file` downloaded for an entry whose
plugin `format` hint is `hint` (null: none), detection returns `expected`, a format or `reject:html` /
`reject:archive` / `reject:unknown`. The content always wins; the hint is never compared. In this order:

1. HTML: after an optional UTF-8 BOM and white space (space, tab, CR, LF, FF) the file starts with `<!doctype html`,
   `<html`, `<head` or `<body` (any case) → `reject:html`;
2. `%PDF-` wholly within the first 1024 bytes → `pdf`;
3. `BOOKMOBI` at offset 60 → `mobi` (azw3 too); `TPZ0`/`TPZ3` at offset 0 → `azw`;
4. `AT&TFORM` at 0 → `djvu`; 5. `{\rtf` at 0 → `rtf`; 6. `Rar!\x1a\x07` at 0 → `cbr` (RAR 4 and 5);
7. `PK\x03\x04` at 0, read from the central directory: an entry named `mimetype` whose content (stored or deflated,
   anywhere in the ZIP), ASCII white space trimmed, is `application/epub+zip` → `epub`; an entry ending in `.fb2` (any
   case) → `fb2.zip`; an entry `word/document.xml` → `docx`; at least one file entry (names ending in `/` are folders,
   not counted) and at least half of them ending in `.jpg .jpeg .png .webp .gif .avif` (any case) → `cbz`; anything
   else, or a ZIP that cannot be read → `reject:archive`;
8. `<FictionBook` within the first 4096 bytes → `fb2`;
9. at least one byte, no NUL in the first 4096 bytes, and those bytes valid UTF-8 (a character cut by the 4096 limit
   counts as valid, see `long.txt`) → `txt`; an empty file is never text;
10. else `reject:unknown`.

| File | Detected |
| --- | --- |
| `valid.epub`, `mimetype-late.epub` | `epub` (the second has `mimetype` last and deflated) |
| `valid.pdf`, `late-header.pdf` | `pdf` |
| `sample.mobi`, `sample.azw`, `sample.djvu`, `sample.rtf`, `sample.cbr` | `mobi`, `azw`, `djvu`, `rtf`, `cbr` |
| `sample.fb2.zip`, `sample.docx`, `sample.cbz`, `half-images.zip` | `fb2.zip`, `docx`, `cbz`, `cbz` (exactly half images) |
| `sample.fb2`, `sample.txt`, `long.txt` | `fb2`, `txt`, `txt` |
| `fake.epub`, `fake.pdf`, `html-page.html` | `reject:html` |
| `wrong-mimetype.epub`, `plain.zip`, `notes.zip` | `reject:archive` |
| `too-late.pdf`, `empty.pdf`, `latin1.txt`, `unknown.bin` | `reject:unknown` |

**`download-cases.json`** is a fake server per case: `{name, start, hint, headers?, responses: [{url, status,
headers, bodyFile | body}], expected, requests, final?}`. Serve each GET by exact url (`bodyFile` is a file here,
`body` inline UTF-8); a url without a response must never be requested. Start at `start` with the entry's `headers`;
`expected` is the detected format or `reject:<reason>` (reasons listed in the file: `html`, `challenge`, `http`,
`private-address`, `too-many-redirects`, `bad-scheme`, `too-large`, `archive`, `unknown`); `requests` lists every
request in order (`headers`: a value that must be sent, `null` for one that must not); `final` is the host and status
the "web page instead of the book" message names. Rules: redirects (3xx with `Location`) followed by hand, at most 5
(a sixth is `too-many-redirects`), each target resolved against the current url and checked before it is requested
(`http`/`https` only; `localhost` and loopback, private, link-local, unspecified, shared `100.64/10` and multicast
literals refused, IPv4-mapped IPv6 checked as IPv4; the apps also check resolved addresses); `authorization` dropped on
a hop to another origin; a non-2xx answer is `challenge` when it passes the runtime's browser-check test, else `http`;
`Content-Length` or the body over 524 288 000 bytes is `too-large`; then detection. Cases: the redirect engine
(`/download/1` → 302 → `/files/book.epub`), the resolved fresh-token and landing-page addresses, a cross-origin
redirect, exactly five redirects (followed), a sign-in page, a check page, a 404, redirects to `127.0.0.1`,
`192.168.1.2` and `[::ffff:127.0.0.1]`, a `localhost` start, six redirects, an `ftp:` redirect, HTML served as
`application/pdf`, unknown bytes and an oversized `Content-Length`.

`valid.epub` (a real EPUB 3 from `src/valid/`, stored, byte-stable) and `valid.pdf` (a real one-page PDF) also open in
the readers. Rebuild with `python3 -I contracts/fixtures/novels/bookfiles/build.py` and update the `sha256` values in
`signature-cases.json` if a file changes (`mimetype-late.epub` and the deflated samples may differ with another
zlib). Readers test the committed files; they never rebuild them.

## `opds/`

Recorded feeds we wrote ourselves (invented titles, `books.example`, no real server). `<feed>.expected.json` is
`{"fetchedFrom": <the URL the file was fetched from>, "feed": <the normalised model>}`; a reader gives its parser the
file and `fetchedFrom` and compares the result with `feed` (every key, `null` where the model says so).

| File | Shape | What it pins |
| --- | --- | --- |
| `opds1-root.xml` | OPDS 1.2 navigation feed | `sort/new`, `sort/popular` and `subsection` links, relative and `../` hrefs, `summary`, `content` (text and xhtml), an OpenSearch description link, an entry that is only a web page (dropped) |
| `opds1-new.xml` | OPDS 1.2 acquisition feed | `next` and `previous`, a templated search link, several authors, `dc:language` and `dcterms:language`, `image` and `image/thumbnail` covers, the legacy `x-stanza-cover-image` rels, EPUB and PDF links, a sample link (dropped), a kepub link (kept, never chosen), an absolute download on another host, an entry with only a purchase link (dropped), an entry with almost nothing |
| `opds1-search.xml` | OpenSearch description | which `Url` is the catalog search; `opds1-search.expected.json` also holds `expansions` |
| `opds1-search-results.xml` | OPDS 1.2 search results | the feed a search returns (one entry, thumbnail only) |
| `opds2-catalog.json` | OPDS 2.0 start page | `navigation`, `groups` (with a `self` link as "more", publications and navigation inside), a templated search link `{?query}` |
| `opds2-publications.json` | OPDS 2.0 publications | `next` / `previous` / `first` / `last`, author as string, object and array, `language` as string and array, `images` of several widths, `rel` as string and array, an id from the `self` link, no id at all, a borrow-only publication (dropped) |
| `resolve.json` | URL cases | `{base, href, resolved}`: relative, `../`, absolute path, query-only, protocol-relative, `data:`, an empty href (`null`), and a `{template}` that must survive |
| `basic-auth.json` | `Authorization` cases | `{user, password, header}` |

**The model** (camelCase; every URL absolute):

- `feed`: `title`, `navigation` (`[{title, href, summary}]`), `publications`, `groups` (`[{title, href, navigation,
  publications}]`, OPDS 2 only), `next`, `previous`, `search` (`{description, template}` or `null`).
- `publication`: `id`, `title`, `authors` (names, in order), `summary`, `language`, `cover`, `thumbnail`,
  `acquisitions` (`[{href, type}]`).

**Rules** (what the expected files follow):

1. The format is sniffed from the first non-blank character: `{` is OPDS 2, `<` is OPDS 1 (an Atom `feed`); anything
   else, or an HTML page, is "not an OPDS catalog".
2. URLs resolve against the URL the feed was fetched from after redirects (RFC 3986, `xml:base` is ignored). A `{…}`
   variable of a URI template is kept as it is.
3. **OPDS 1 entries.** An entry with at least one acquisition link is a publication; otherwise its first link of type
   `application/atom+xml` whose `rel` is not `self`, `alternate`, `start`, `up`, `next`, `previous`, `first`, `last`,
   `search` or an image is a navigation link (`title` from the entry, `summary` from `summary`, else `content`);
   otherwise it is dropped.
4. **Acquisitions** are the links whose `rel` is `http://opds-spec.org/acquisition` or
   `http://opds-spec.org/acquisition/open-access`. Sample, preview, buy, borrow and subscribe links are dropped, and a
   publication with none left is dropped. `type` is kept as given. OPDS 2 `rel` may be a string or an array.
5. **Cover and thumbnail.** OPDS 1: `http://opds-spec.org/image` (or `x-stanza-cover-image`) is the cover and
   `…/image/thumbnail` (or `x-stanza-cover-image-thumbnail`) the thumbnail, each `null` when absent. OPDS 2: of the
   `images`, the widest is the cover and the narrowest the thumbnail (one image, or all of one width, is only the
   cover); without `images`, links with the OPDS 1 image rels are used.
6. **`id`**: the Atom `id`; OPDS 2 `metadata.identifier`, else the `self` link of the publication, else `null`. A
   client that needs a key and finds `null` uses the first acquisition's `href`. Authors are the Atom `author/name`s,
   or `metadata.author` as a string, an object with `name`, or an array of those.
7. **`summary`** is plain text: tags dropped, block boundaries (`p`, `div`, `br`, `li`, headings) and runs of white
   space one space, trimmed; `null` when empty. OPDS 1 takes `summary`, else `content`; OPDS 2 `metadata.description`.
   `language` is the first `dc:language` (OPDS 2: the string, or the first of the array).
8. **Paging.** `next` is `rel="next"`, `previous` is `rel="previous"` (or `prev`). Pages are followed one at a time;
   OPDS-PS page streaming is ignored.
9. **Search.** A `rel="search"` link of type `application/opensearchdescription+xml` is `search.description`; any other
   search link whose href holds `{` is `search.template`. An OpenSearch description's template is its `Url` of type
   `application/atom+xml` (the one with `opds-catalog` first), else `application/opds+json`, resolved against the
   description's URL. Expansion (`opds1-search.expected.json`): `{searchTerms}` and `{query}` are the terms
   percent-encoded (everything except `A-Z a-z 0-9 - . _ ~`), `{startPage?}` and `{page}` the page (1), `{startIndex}`
   is 1, every other variable is empty; a RFC 6570 list `{?query,page}` or `{&query}` writes `?query=…&page=…` for the
   variables it knows and nothing for the rest.
10. **Basic auth.** `Authorization: Basic base64(user:password)` (UTF-8), nothing when both are empty. It goes only
    to the server's own origin (scheme, host and port): never to a cover or download on another host, and a redirect
    to another origin is not followed with it. Credentials are never logged or put in a backup. Presets (the address
    is the catalog's start page; the source id is `md5("opds/" + that address + "/" + user)`): Calibre-Web
    `<url>/opds`, Kavita `<url>/api/opds/<API key>` (the key signs in, so no password), Komga
    `<url>/opds/v1.2/catalog`, Standard Ebooks `https://standardebooks.org/feeds/opds` (the username is the Patrons
    Circle e-mail, the password empty).
11. **Which file is downloaded.** An EPUB (`application/epub+zip`) first, a PDF second; others (kepub, mobi, azw3) are
    not read. Among EPUBs a link with `epub3.images` in its address wins, then `epub.images`, then any other, then
    `noimages`. The book's library url is the entry's id, and its file hash is kept too.

**Project Gutenberg** is not a fixture feed: its OPDS 2 feed is for testing and on request only (checked
2026-12-07, `gutenberg.org/ebooks/offline_catalogs.html`), so the clients read the OPDS 1 catalog
`https://www.gutenberg.org/ebooks/search.opds/` (`?sort_order=downloads` for Popular, `?query=` for search; a book is
`/ebooks/<number>.opds`, its entry id `urn:gutenberg:<number>:<n>`). A list page's entries are navigation links to
`/ebooks/<number>.opds` with the author as `summary`; the book's own page has the acquisition links. Requests run one
at a time, two seconds apart. The library url is the ebook number.

**PDF books** use the same book table: one chapter whose url is `book.pdf`, a locator `{"chapter": <chapterKey>,
"page": <0-based page index>}` and progress `(page + 1) / total`.

## `reader/settings-cases.json`

The reader look (`docs/NOVELS_PLAN.md`, "Reader customisation"; keys and ranges in `docs/media-backup-format.md`,
`novels.*`). `defaults` are the stored keys and their defaults. A case starts from the defaults, applies `prev` (when
given) and then `input`, both with the same rules; the stored keys must then equal `defaults` overlaid with
`expected`. Rules each app's settings mapping and restore must follow:

- Unknown keys, wrong types and unknown enum values keep the previous value; numbers clamp to the range and snap to
  their step, half up (towards +infinity).
- Old keys: `justify` (bool) sets `align`; `margin` (`s`/`m`/`l`) sets `marginH` 16/32/56 and `marginV` 24. An
  explicit `align`, `marginH` or `marginV` in the same input wins. Switching `align` to `justify` turns `hyphenate`
  on unless the same input sets it.
- `maxWidth` 0 (or below) means none; 1…39 clamps to 40. `columns` takes `1`, `2` (number or string) or `auto` and
  is stored as a string. Colours take `#RGB` or `#RRGGBB` and are stored as upper-case `#RRGGBB`.
- Runtime keys (`lang`, `dir`, `reduceMotion`, `fontFaces`, `systemDark`, `wpm`) are never stored.

`contrast.cases` pins the custom-colour adjustment (the sheet's warning shows when `ratio` < 4.5); `profiles.cases`
pins `novels.profiles`.
