# Yorin Server

One extension server for the sources a Yorin app can't run itself: Mihon manga extensions (through Suwayomi) and
CloudStream extensions, more engines later. On desktop it is a switch in Settings that runs it on a port, for this
computer or the home network; every Yorin app can connect to it as a "Yorin server". Later the same server ships on
its own (a download and a Docker image) for people who host it, as they host Suwayomi today. Owner, 2026-12-14:
"we can toggle and it runs on a port … ship this server separately like suwayomi later so we can host it."
Trigger: yorinapp/yorin-desktop#1, a Mihon repository that desktop can't add.

## Behaviour

1. **What it is.** A separate GPL-3.0 program (it bundles CloudStream's GPL library), in Kotlin on the JVM, with its
   own Java runtime. Yorin apps stay Apache-2.0 and only talk to it over HTTP. Its API is the CloudStream add-on's
   "Bridge interface v1" (`docs/cloudstream-companion.md`) plus a Suwayomi path, so the clients reuse what they have.
2. **Engines**, each switched on separately on the server:
   - **CloudStream.** The Android add-on's engine, built for the JVM: CloudStream's library (it has a JVM target),
     each `.cs3` converted to a jar with dex2jar when installed, and stand-ins for the few Android classes extensions
     call (log, base64, preferences). Extensions that need a WebView or Android UI fail with a clear message.
   - **Mihon (via Suwayomi).** The server downloads the official, unmodified Suwayomi-Server (MPL-2.0) on first use,
     runs it headless on a private loopback port, and proxies it under `/<token>/suwayomi/`. Adding a Mihon
     repository on a client sets Suwayomi's extension repositories.
3. **One port, one token.** Default port 4610 (changeable). `GET /yorin.json` answers without a token: name,
   version, `apiVersion`, the engines that are on. Everything else lives under `/<token>/`, as in Bridge v1, so
   Stremio add-on URLs work without headers. The token is 43 random URL-safe characters, kept until the user resets it.
4. **Access.** Off by default. "This computer only" binds 127.0.0.1. "Share on my network" binds the LAN, advertises
   Bonjour `_yorin._tcp`, and shows the address and a QR code (address + token). No internet exposure and no HTTPS in
   this version: the guide points to Tailscale, as the Suwayomi guide does.
5. **On desktop (built in).** Settings › Yorin server: the switch, the engines (with download sizes), the access
   choice, the address with QR, and status (starting, running, failed with the log's last lines). The server is
   downloaded on first switch-on (not in the installer), its checksum checked, started as a child process with the
   app and stopped when the app quits; "Keep running in the background" (tray) is a later option. Desktop connects
   to its own server automatically.
6. **Connecting from an app.** "Yorin server" in the add-server list on iOS, Android and desktop: found on the
   network (Bonjour), scanned (QR), or typed. Connecting adds the server's Suwayomi sources (the existing Suwayomi
   client with base `<url>/<token>/suwayomi`, no auth) and each CloudStream extension as a managed Stremio add-on
   (the Android managed-add-on rules). With a Yorin server connected, pasting a Mihon or CloudStream repository link
   anywhere adds it to the server, then shows its extensions to install, which fixes yorin-desktop#1.
7. **Offline server.** Its sources and add-ons stay and show as Paused, as with the Android add-on; the library and
   progress are kept.

## Layout

Approved by the owner on 2026-12-14 ("approve for server"): the "Proposed: Yorin Server" boards on the Yorin UI
canvas (https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG), copied to `docs/design/yorin-server/`:
`ys-DesktopSettings`, `ys-DesktopSettingsOff`, `ys-DesktopFailed`, `ys-iPhoneConnect`, `ys-iPhoneServer`,
`ys-AndroidConnect`, `ys-TvConnect`. On iPhone, extensions also run on the device itself (beta,
`docs/ios-on-device-extensions.md`); connecting a server stays for desktop-grade speed and self-hosting.

## Logic

- Client side, pure and tested on every app: parse `yorin.json`, build the Suwayomi base and add-on keys
  (`yorin-server://<serverId>/<internalName>`), server id as for Suwayomi (`md5("yorin/<url>")`, the Stremio rule),
  classify a pasted link as Mihon or CloudStream repository; also the QR link
  `yorin://server?url=…&token=…&id=…`, the URLs per engine and the connection states. Fixture folder
  `contracts/fixtures/yorin-server/` (synthetic data; `pairing`, `server-info`, `urls`, `connection`, `repo-links`).
- Server side: the Bridge v1 and Stremio mapping tests from the Android add-on, run on the JVM, plus proxy and
  Suwayomi start-up tests.

## Data, backup, sync

No new tables. A server record like a Suwayomi record (`{ serverId, name, url, addedAt, engines }`), stored where
Suwayomi records are; the token in secure storage only (Keychain, Keystore prefs, the desktop keychain), never in
backups, sync or logs. Library titles from it use the existing Suwayomi and Stremio source ids, so nothing new is
backed up. Desktop's own server settings (port, engines, access) are desktop settings.

## Parity

Connecting: iOS, Android (phone and TV), desktop. Hosting: desktop only (an accepted exception, YOR-14: iOS can't
run it, Android has the add-on). `docs/PARITY.md` row "Yorin server" (`yorin-server`). `features.ts`: area Sources,
"Yorin server", "Run Mihon and CloudStream extensions on your computer and use them on every device"; ios ✅,
android ✅, desktop ✅ once shipped.

## Plan

1. **Spike, 1 week (server, opus):** the example CloudStream extension on the JVM through dex2jar and stand-ins;
   Suwayomi headless as a child process behind the proxy, with a repository set from outside. Go or no-go.
2. **Server, 2–3 weeks:** one GPL repository with modules `engine` (shared with the Android add-on), `android` and
   `server`; tests on the JVM; jlink runtime; release builds for macOS, Windows, Linux.
3. **Fixtures (`yorin:contracts-keeper`, opus)**, then **clients**: iOS first (`yorin:ios-dev`), then Android and
   desktop in parallel (`yorin:android-dev`, `yorin:desktop-dev`); check `yorin:verify` on each.
4. **Desktop host (`yorin:desktop-dev`), 1–2 weeks, parallel with 3:** download and checksum, child process,
   keychain token, Settings screen, Bonjour.
5. **Later:** standalone download and Docker image, guide at yorin.app/guides/yorin-server.

## Out of scope

Internet access and HTTPS, accounts or several users, hosting on Android or iOS, keeping
the server running with Yorin closed.

## Decisions (owner, 2026-12-14: "go with your options")

1. **One repository.** After the spike the Android add-on (`yorin-cloudstream`) and the server become one GPL repo
   `yorin-server` sharing the engine; the add-on ships as `yorin-cloudstream` until then (GitHub's rename keeps links).
2. **Suwayomi** is downloaded on demand on desktop and included in the Docker image.
3. **Port 4610** by default; Suwayomi's 4567 stays free.
4. **Aniyomi anime extensions** (owner, 2026-12-15) are in scope after Mihon's index_v2 support: the shared
   extension host loads them beside Mihon's, on iPhone (on device), desktop (through the server) and Android, and
   their episodes and videos reach the apps like other anime sources.
5. **Mihon through the server uses the server's own Mihon host by default** (2026-12-15, after the maintainer's
   test: Suwayomi listed nothing for an index_v2 repository). Every app adds Mihon and Aniyomi repositories through
   `mihon/call` and shows the sources like regular ones; Suwayomi stays an optional engine.

## Sources

- Suwayomi-Server configuration (`server.conf`, headless): https://github.com/Suwayomi/Suwayomi-Server/wiki/Configuring-Suwayomi%E2%80%90Server
- Suwayomi-Server releases and GraphQL at `/api/graphql`: https://github.com/Suwayomi/Suwayomi-Server
- CloudStream on a desktop JVM through dex2jar and Android stubs (unofficial): https://identichosting.duckdns.org/errorcode26/cloudstream-desktop-unofficial
- CloudStream JVM plans and WebView limits: https://gitdab.com/recloudstream/cloudstream/issues/1163
- Yorin's Suwayomi client and API: `docs/SUWAYOMI.md`; Bridge interface v1: `docs/cloudstream-companion.md`
