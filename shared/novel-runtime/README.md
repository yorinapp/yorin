# novel-runtime

The host shim that lets [LNReader](https://github.com/LNReader/lnreader)-format plugins (the plugin API is MIT) run on any bare
JavaScript engine: JavaScriptCore (iOS), QuickJS-NG and dokar QuickJS (Android), and the desktop's engine. Each app
embeds the files in `dist/`, creates one engine context per plugin, and talks to it through a tiny host object. No
plugin, repo or site name is shipped here; the test plugin targets the fake site `https://novels.example`.

Adapted from ScanCore's plugin host (https://github.com/medium-gh/scancore, MIT, Copyright (c) ScanCore
contributors); the adapted files carry that header. Plugins' `customJS` and `customCSS` are never run.

## Files

| File | What |
| --- | --- |
| `src/prelude.js` | `globalThis`/`self`/`window` and the ES built-ins a bare engine may lack (only installed when missing). |
| `src/runtime.js` | Web APIs (`URL`, `URLSearchParams`, `Headers`, `FormData`, `AbortController`, `TextEncoder`/`TextDecoder`, `atob`/`btoa`, timers, `fetch`, `console`), a CommonJS `require`, the `@libs/*` modules and the dispatcher. |
| `vendor/` | `package.json` + lockfile pin cheerio 1.0.0 (the version LNReader's plugin toolchain resolves), htmlparser2 9.1.0, dayjs 1.11.13 and @noble/ciphers 2.2.0; `build.mjs` bundles them with esbuild. |
| `dist/` | Committed outputs: `prelude.js`, `runtime.js`, `vendor.js` (IIFE exposing `var __vendor`), `vendor-licenses.txt` and `SHA256SUMS`. |
| `harness/` | Node runner and tests: the dist files in a fresh `vm` context, with a fake host that replays recorded HTTP from `contracts/fixtures/novels/plugins/example/` (several recordings for the same request are answered in turn, the last one repeating). `detect.mjs` and `download.mjs` are the reference book-file detector and downloader. |

Modules a plugin can `require`: `@libs/fetch` (`fetchApi`, `fetchText`, `fetchFile`; no `fetchProto`/`fetchViaWebview`; like LNReader's, they add `Accept: */*`, `Accept-Language: *` and `Sec-Fetch-Mode: cors` unless the plugin sets them, since some sites answer 403 without; the global `fetch` adds nothing),
`@libs/novelStatus`, `@libs/filterInputs`, `@libs/defaultCover` (empty string), `@libs/isAbsoluteUrl`, `@libs/utils`
(`isUrlAbsolute`), `@libs/storage` (`storage` is kept by the host; `localStorage`/`sessionStorage` are empty stubs),
`@libs/pluginError`, `@libs/aes` (`gcm`), `@/types/constants`, `@/types/filters`, `urlencode`, `cheerio`,
`htmlparser2`, `dayjs`. Anything else fails with `{error:{kind:"missingModule", message:"needs <module>"}}`.

## Host contract

Evaluate, in order and in the same context: `prelude.js`, `vendor.js`, `runtime.js`. Before `runtime.js`, define the
global `__novelHost`:

| Member | Meaning |
| --- | --- |
| `http(requestJSON, cb)` | `requestJSON` is a JSON string `{url, method, headers (lowercase names), body?, bodyBase64?, encoding?}`. Call `cb(res)` once, with an object or a JSON string: `{status, url, headers, bodyBase64}` or `{status, url, headers, body}` (`body` is already-decoded text, so a host may use `encoding` such as `gbk` itself), or `{error: "message"}` on a network failure. `url` is the final URL after redirects. |
| `setTimer(id, ms)` / `clearTimer(id)` | One-shot timers. When one fires, the host calls the global `__fireTimer(id)`. Re-using an `id` re-arms it. |
| `storageGet(key)` | The JSON string last stored under `key` (per plugin), or `null`. |
| `storageSet(key, json)` | Stores `json`; `""` deletes the key. |
| `storageKeys()` / `storageClear()` | Keys of this plugin; remove all of them. |
| `log(level, msg)` | `console.*`; `level` is `debug`, `info`, `warn` or `error`. |
| `progress(json)` | Optional. `{phase, message?, remainingSeconds?}` (already sanitised) of the running `resolveBookFile`, from `require("@libs/progress").reportProgress`. A host without it loses only the progress text. |

The engine must run its promise job queue after each host callback. The 60 s limit per call is the host's.

`runtime.js` then defines `__novelRuntime`, which returns JSON strings:

- `load(source, pluginId)`: evaluates a compiled plugin bundle (CommonJS, `exports.default = plugin` or a class).
  Returns `{"ok":true}` or an error. A new `load` replaces the previous plugin.
- `describe()`: `{id, name, version, site, filters, pluginSettings, hasPages}` (`filters` and `pluginSettings` as the
  plugin declares them, or `{}`), plus `imageRequestInit` when the plugin declares one and `bookFiles: true` when it
  has `getBookFiles` (both keys are absent otherwise).
- `invoke(method, argsJSON, cb)`: `argsJSON` is a JSON array of positional arguments; `cb(json)` is called once.
- `cancel()`: stops the running `resolveBookFile` call: its timers are cleared, its pending HTTP answers ignored, later
  progress dropped, and `cb` is never called for it (the host stops waiting for it itself). A no-op otherwise.

| Method | Arguments | Result (JSON) |
| --- | --- | --- |
| `popularNovels` | `[pageNo, {showLatestNovels?, filters?}]` (`filters` is `{key: {type, value}}`; missing keys use the plugin's defaults) | `NovelItem[]` |
| `searchNovels` | `[term, pageNo]` | `NovelItem[]` |
| `parseNovel` | `[path]` | `SourceNovel` (with `chapters`, and `totalPages` for paged plugins) |
| `parsePage` | `[path, page]` | `{chapters}` |
| `parseChapter` | `[path]` | the chapter HTML as a JSON string |
| `getFilterSuggestions` | `[filterKey, query]` | `FilterOption[]` |
| `resolveUrl` | `[path, isNovel?]` | a URL string (the plugin's own `resolveUrl`, or `site + "/" + path`) |
| `getBookFiles` | `[path]` | `BookFile[]`, checked (below); a plugin without it gives a `plugin` error "This source has no book files." |

A success result is the plugin's value, serialised as is. A failure is `{"error":{"message":"...","kind":"..."}}`
with `kind` one of `missingModule` (a `require` of a module not listed above), `challenge` (a browser check such as
Cloudflare was seen: status 403/429/503 with a challenge page, or a `Just a moment...` title), `blocked` (the site
answered with its own refusal page, Cloudflare's "Sorry, you have been blocked": no check passes it, so hosts offer
Try again and Open in browser instead of the check window; message `The site refused the request.`, with `url`;
rules and cases in `contracts/fixtures/novels/cloudflare`), `http` (network failure or a non-2xx status through
`fetchText`), or `plugin` (anything else the plugin threw). A plugin's own error after a block page (its
`checkResponse` 403, say) is `blocked` too, unless a check was also seen. Hosts should test for a top-level `error`
object; a host that does not know `blocked` should treat it as `http`.

## Book files

Optional plugin method `getBookFiles(novelPath): Promise<BookFile[]>`, with
`BookFile = {url, format?, name?, size?, headers?}`: the whole novel as a file. The runtime only checks the list; the
app downloads the file natively (never through JS), detects its format from the bytes and imports it as a book. The
full rules, for the runtime and for the apps' download, detection and import, are in `docs/NOVELS_PLAN.md`, "Book
files" (and its "Formats" section). What `invoke` returns:

- entries whose `url` (relative paths resolved against `site` as `resolveUrl` does) is absolute `http(s)`; any other
  entry is dropped;
- `format` is a hint only: kept, trimmed and lower-cased, when it is one of `epub`, `pdf`, `mobi`, `azw`, `azw3`,
  `fb2`, `fb2.zip`, `djvu`, `cbz`, `cbr`, `txt`, `rtf`, `docx`; any other value or none is left out and the entry is
  kept;
- `name` as its last path part (no `/`, `\`, control characters), trimmed, at most 200 characters; `size` only as a
  non-negative safe integer; `headers` only string-to-string pairs with token names (lower-cased), never `cookie`,
  `host` or `content-length`; each optional field left out when invalid;
- de-duplicated by the normalised url, at most 20; a non-array result is `[]`.

Optional `resolveBookFile(candidate, novelPath): Promise<BookFile>` turns a listed candidate into the file's own
address right before each download (never cached): a details page with a one-time token, a landing page with the real
link. `describe()` has `resolveBookFile: true` only when the plugin has it. `invoke('resolveBookFile', [candidate,
novelPath])` returns the one entry, checked with the same rules as a `getBookFiles` entry; a result that fails (no
object, no usable `http(s)` url) is the `plugin` error "The source could not resolve this file."; a plugin without the
method gives the `plugin` error "This source does not resolve book files."; an error the plugin throws (HTTP, browser
check) is reported like any other call. A candidate that is not an object reaches the plugin as `{}`.

`@libs/progress` (`reportProgress({phase, message?, remainingSeconds?})`, phases `preparing`, `checking`, `waiting`,
`resolving`, `downloading`) is available to every plugin but only acts while `resolveBookFile` runs: `message` is
plain text of at most 120 characters (control characters removed), `remainingSeconds` is rounded and clamped to 0 to
60, anything else is dropped; outside a call, after it ended or after `cancel()` it does nothing. It is delivered
through `__novelHost.progress` when the host has it. Browser-mode hosts answer a request with the server's HTML (the
page's `fetch()` text), not the rendered page.

Diagnostics (desktop): `YORIN_NOVEL_TRACE=1` writes redacted trace lines to `<app log dir>/novel-trace.log`.

Fixtures: `plugins/example/plugin-waiting.js` → `expected-waiting.json` over `http-waiting.json` (progress events,
fresh links, waiting pages, cancel); `plugins/example/plugin-bookfiles.js` → `expected-bookfiles.json` (its `withoutBookFiles` case runs
`plugin.js`, which has no `getBookFiles`); `plugins/example/plugin-resolve.js` → `expected-resolve.json` over
`http-resolve.json`. The harness also holds reference implementations of the apps' native side:
`harness/detect.mjs` (format detection, over `bookfiles/signature-cases.json`) and `harness/download.mjs` (the
downloader's redirects, address guard and rejections, over `bookfiles/download-cases.json`), tested in
`harness/detect.test.mjs`.

## Plugin settings

A plugin may declare `pluginSettings`: `{key: {value, label, type}}` (`type` as in LNReader: `Text`, `Switch`,
`Select` with `options: [{label, value}]`, `CheckboxGroup` with `options`; unknown types are shown as `Text`). The
apps detect settings from `describe().pluginSettings` (not from a repository's `hasSettings` flag) and show a settings
screen per source. A saved value is written with `storageSet(key, JSON.stringify({created: <ISO date>, value}))` in
that plugin's storage, so it is per plugin id (two plugins may use the same key). `storage.get(key)` returns the
saved value, or the declared `value` when nothing is saved; "Reset" deletes the key. Fixture:
`plugins/example/plugin-settings.js` → `expected-settings.json` (each case seeds the storage first).

## Embedding `dist/`

Files are copied at build time, never edited: iOS Resources (through XcodeGen), Android `assets/`, desktop
`include_str!`. Verify them against `dist/SHA256SUMS` (`shasum -a 256 -c SHA256SUMS`, or the same check in code),
as `media-prelude.js` is pinned.

## Rebuild and test

```
just novel-runtime-build   # npm ci in vendor/, esbuild, copies src/, rewrites dist/SHA256SUMS
just novel-runtime-test    # node --test harness/
```

After editing `src/`, rebuild and commit `dist/` together with the new `SHA256SUMS`; a test fails when they disagree.
To change a vendored version, edit `vendor/package.json`, run `npm install --prefix vendor`, commit the lockfile, and
rebuild; `dist/vendor-licenses.txt` is regenerated from `node_modules`.

Compatibility with real plugins is measured by hand in a dev build, never in CI.
