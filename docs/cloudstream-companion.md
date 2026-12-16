# CloudStream companion

Users want CloudStream extensions (`.cs3`). They are compiled Android code linked against CloudStream's GPL-3.0
library, so Yorin can't load them itself without becoming GPL (`docs/CLOUDSTREAM_SKYSTREAM.md`). Instead, a small
separate GPL-3.0 Android app, **Yorin CloudStream add-on** ("the companion"), loads them and serves them to Yorin as
ordinary Stremio add-ons on the device. Yorin stays Apache-2.0 and gains no new player or source code: it already
speaks the Stremio add-on protocol on every platform.

## Behaviour

1. **Adding a CloudStream repository** (Extensions › Plugins › Add, a `repo.json` with `.cs3` entries, or a
   `cloudstreamrepo://` link). Without the companion, Yorin shows a sheet: "CloudStream extensions need the
   CloudStream add-on" with **Install** (and a line on what it is). Install downloads the companion APK from its
   GitHub release, checks its signing certificate, and hands it to Android's installer like an extension. After the
   install the repository is added. With the companion, it is added at once.
2. **Repositories and extensions are managed in Yorin.** The Plugins page lists CloudStream repositories next to
   Nuvio and SkyStream ones (badge "CloudStream"), with their extensions: install, update, remove, settings. Yorin
   sends each action to the companion, which downloads and loads the `.cs3`.
3. **Each installed extension becomes a Stremio add-on** in Yorin (Settings › Sources › Add-ons), added and removed
   automatically, marked "via CloudStream add-on", not editable by hand. From there everything is existing Yorin:
   its home rows on Discover, search, title pages, episodes, Where to watch, the player.
4. **The companion has no launcher icon.** Its only screen is an extension's own settings (some extensions have
   them), opened from Yorin.
5. **Removing the companion** marks its add-ons "CloudStream add-on not installed" with Install; nothing else breaks.
   Library items from them keep their progress.
6. **Updates.** Yorin's update check also checks the companion's latest release and offers it like an extension
   update. Extensions update from their repositories as Plugins does today.

## How it works

- **Server.** The companion runs a small HTTP server on `127.0.0.1` (random port) while Yorin is bound to it, with a
  random token in every path: `http://127.0.0.1:<port>/<token>/<extension>/manifest.json`. Other apps can't use it
  without the token; nothing listens on the network.
- **Handshake.** Yorin binds the companion's `BridgeService`, guarded by a signature permission (both apps are signed
  with Yorin's release key, so only Yorin can bind). The service returns port and token and takes the repository and
  extension commands. Binding also keeps the server alive; no notification needed.
- **Mapping** (one manifest per extension):

| CloudStream (`MainAPI`) | Stremio resource |
| --- | --- |
| `mainPage` rows, `getMainPage` | `catalog` per row (`skip` for pages) |
| `search` | `catalog` with `search` extra |
| `load` (movie, series, anime; episodes) | `meta` with `videos`, ids `cs3:<extension>:<url, base64url>` (`idPrefixes`) |
| `loadLinks` (`ExtractorLink`) | `stream`: url, quality and source in the name, headers in `behaviorHints.proxyHeaders` |
| subtitle callbacks | `subtitles` |

- **Engine.** CloudStream's `library` module and plugin loader (GPL-3.0, reused as is), with Android-side helpers
  extensions expect (WebView resolver, Cloudflare cookie solver) as real implementations, since the companion is a
  normal Android app. Extensions run in the companion's process and sandbox: they can't read Yorin's data or logins.

## Layout

Approved 2026-12-14 (YOR-15): `docs/design/cloudstream-companion/` (install sheet dark and light, repository page,
Settings › Sources with the "add-on not installed" state, TV dialog). The companion's settings screen reuses the
extension's own UI.

## Bridge interface v1

Both apps are built against this; change it only with a version bump.

- **Packages.** Companion `app.yorin.cloudstream` (Nightly: `app.yorin.cloudstream.nightly`). Both apps declare the
  permission `app.yorin.cloudstream.permission.BRIDGE` (`protectionLevel="signature"`, declared in both so the
  install order doesn't matter) and Yorin uses it.
- **Handshake.** Companion `ContentProvider`, authority `app.yorin.cloudstream.bridge` (`.nightly.bridge`),
  `readPermission` = the permission. `query(content://<authority>/handshake)` returns one row: `port` (int), `token`
  (string, 32+ random URL-safe chars, new each process start), `apiVersion` (int, 1), `versionName`.
- **Keep-alive.** Yorin binds the exported service with action `app.yorin.cloudstream.BRIDGE` (permission-guarded)
  while it may use the bridge; the server runs while anything is bound. Unbound, the companion may stop it.
- **HTTP**, on `127.0.0.1:<port>` only, every path under `/<token>/`; a wrong token is 404. JSON, UTF-8.
  - `GET status` → `{ "apiVersion": 1, "versionName": "1.0.0" }`
  - `GET repos` → `[{ "url", "name", "description", "extensions": [Extension] }]`; `Extension` = `{ "internalName",
    "name", "version", "installedVersion" (null when not installed), "tvTypes": [..], "language", "iconUrl",
    "description", "status" (CloudStream's), "hasSettings", "error" (null or a short message) }`
  - `POST repos` `{ "url" }` → the repo (`400 { "error" }` when it isn't a CloudStream repository);
    `DELETE repos?url=…` (removes its extensions too)
  - `POST extensions/install` / `POST extensions/update` `{ "repoUrl", "internalName" }` → the Extension;
    `DELETE extensions/<internalName>`
  - `GET addons` → `[{ "internalName", "name", "manifestUrl" }]`, one per installed extension that loaded.
  - Stremio add-on per extension under `x/<internalName>/`: `manifest.json`, `catalog/…`, `meta/…`, `stream/…`,
    `subtitles/…` (mapping above; ids `cs3:<internalName>:<base64url of the CloudStream url>`).
- **Settings.** Yorin starts the companion activity with action `app.yorin.cloudstream.SETTINGS`, extra
  `internalName`.
- **Yorin side.** Add-ons from `GET addons` are kept in sync (added, removed) and marked managed (not editable by
  hand). Without the companion they stay, shown as Paused.

## Logic

- Yorin side, plain Kotlin: classifying a link as CloudStream (exists in `SkyStream.kt`; the refusal becomes the
  install sheet), and the add-on sync rule (companion's extension list → add-ons to add or remove). Unit tests.
- Companion side: the MainAPI → Stremio mapping, tested against an **example extension** we write from CloudStream's
  plugin template (example site served by the test server; no real extensions or sites anywhere, as with plugins).
- The bridge needs no `contracts/fixtures` change: the shared format is the Stremio protocol, already pinned. The
  backup field has its own fixtures (`contracts/fixtures/backup/cloudstream_*`).

## Data, backup, sync

No new Yorin tables. CloudStream repositories are stored like Nuvio repositories with format `cloudstream`; the
add-ons are regular add-on rows with a `managedBy` marker. Backups keep the repository URLs and the internal names of
the installed extensions in top-level 7705 (`docs/media-backup-format.md`, "CloudStream repositories (7705)"); a
restore writes Yorin's saved list and then reconciles at once (Bridge v1 `repos`, `addRepo`, `install`), which adds the
repositories to the companion and reinstalls the extensions; without the companion the list stays and the same reconcile
runs when it appears. The companion keeps its own `.cs3` cache and
extension settings; it isn't backed up.

## Parity

Android and Android TV only, an accepted exception (YOR-14): iOS can't run Android code, and desktop would need a
bundled Java runtime (see Later). `docs/PARITY.md` row "CloudStream extensions (companion add-on)": Android ✓, TV ✓,
iOS ✗ (can't), desktop ✗ (later). `features.ts`: area Sources, "CloudStream extensions", android/tv yes, ios no,
desktop planned.

## Plan

1. **Boards** for the two Yorin screens (main session, `yorin:ui-ux`); approval.
2. **Companion repository** `yorinapp/yorin-server` (public, GPL-3.0; the repo was `yorinapp/yorin-cloudstream` and was renamed, and the companion now ships from its releases): app `app.yorin.cloudstream`, engine,
   server, `BridgeService`, example extension and tests, release workflow. The regular add-on is signed with Yorin's release key by `.github/workflows/sign-cloudstream-addon.yml` in yorinapp/yorin (the key lives only there) and attached to the server release. `yorin:android-dev`
   (sonnet), reviewed in the main session.
3. **Yorin Android** in parallel once the service interface is fixed: install sheet and installer (reusing
   `ExtensionInstallService`), handshake, add-on sync, Plugins page, update check. `yorin:android-dev` (sonnet).
4. **Verify** on the emulator (Android 11 and 16) with the example extension: add repository → install → home rows,
   search, title page, play. `yorin:verify` (haiku) for unit tests.
5. Docs: this file, `CLOUDSTREAM_SKYSTREAM.md` decision updated, PARITY and features.

Rough size: 2–4 weeks, most of it the companion.

## Later (not this version)

- **Desktop**: the same engine as a sidecar on a bundled Java runtime, with `.cs3` converted to JVM classes
  (dex2jar) and stand-ins for Android classes; desktop adds it as an add-on. It could also serve iPhones on the same
  Wi-Fi.
- **iOS**: no on-device route (no dex, no JIT; an embedded interpreter-only JVM is huge, slow and GPL). Only through a
  bridge running elsewhere (the desktop sidecar above, or a self-hosted server) added as a Stremio add-on, which iOS
  already supports.

## Out of scope

Shipping, naming or linking any extension or repository; CloudStream's own app features (its sync, accounts);
extensions that need CloudStream's app UI beyond settings.

## Open questions

1. **Legal check.** Separate GPL app talking JSON over HTTP is the usual "separate programs" case, but have someone
   confirm before the first release. Recommendation: yes, a short check.
2. **Signing.** Sign the companion with Yorin's release key (enables the signature permission). Nightly has its own
   key, so a Nightly companion is needed for Nightly. Recommendation: same key, plus a Nightly build.
3. **Name.** "Yorin CloudStream add-on" uses CloudStream's name descriptively. Recommendation: keep it, with "not
   affiliated" in its README.

## Sources

- CloudStream repository and plugin format: `recloudstream/cloudstream`, `recloudstream/plugin-template`, csdocs.
- Stremio add-on protocol (catalog, meta, stream, subtitles, `idPrefixes`, `proxyHeaders`): `Stremio/stremio-addon-sdk` docs.
- Projects that run `.cs3` outside CloudStream (FlexNet, Cloudstream-Web, CloudstreamWEB, a Linux port) all bundle the library.
- GPL and separate programs: FSF GPL FAQ ("plug-ins", "aggregate").
