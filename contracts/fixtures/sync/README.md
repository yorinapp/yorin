# Yorin cloud sync contract

How every Yorin app (iOS, Android/TV, desktop) talks to the `yorin` Supabase project for accounts and sync. The
plan is `docs/ACCOUNTS_PLAN.md`; the schema is `backend/yorin/supabase/migrations/`. Every app must pass
`merge-cases.json` here (its own test reading this file). Apps with Novels also pass `novel-merge-cases.json`, a
separate file in the same shape, so the existing tests are untouched. Apps with setup sync pass the three
`setup-*.json` files ("Setup" below).

## Project

| | |
| --- | --- |
| URL | the official project is `https://slbxukvxtlcyyhywrtjn.supabase.co`; builds get it from untracked config (`backend/yorin/README.md`, "Run your own backend") |
| Key | the project's **publishable (anon) key**. Public by design, but it comes only from each build's untracked config, never from the code. |
| Redirect | `yorin://auth-callback` (apps), `https://yorin.app/auth/callback` (web) |

Every request: `apikey: <key>`; signed in: `Authorization: Bearer <access_token>`.

Rate limits (`backend/yorin/README.md`): a call over a limit gets HTTP 429 with `{code: "PT429", message:
"rate_limited: …"}` (the device-login function: `{error: "rate_limited", message}`). Show the message and try again
at the next sync; don't retry in a loop.

## Closed beta

Anyone can sign in, but only **approved** accounts may sync or use the friends features. The server answers
`sync_pull`, `sync_push`, `friend_list`, `request_friend`, `accept_friend`, and inserts into `recommendations` and
`activity`, for any other account with **HTTP 403**:

```json
{"code": "PT403", "message": "beta_waitlist: this account is on the Yorin beta waitlist", "details": "beta_waitlist", "hint": "redeem_invite"}
```

`details` (and the start of `message`) is `beta_waitlist` or `beta_blocked`. Profile, devices, `touch_device`, export
and delete account work for everyone.

- **Status:** `POST /rest/v1/rpc/beta_status` returns `"approved"`, `"waitlist"` or `"blocked"`. Call it after sign-in
  and before the first sync; a `beta_*` error from any call means the same.
- **Waitlist (and blocked):** stop syncing, don't retry in a loop. Show a calm "You're on the waitlist" state in
  Settings › Account with an invite-code field (blocked: "Sync isn't available for this account", no field). Local
  use is unaffected. Check again on app start and from Sync now (or about once a minute on focus), not after
  every local change.
- **Invite code:** `POST /rest/v1/rpc/redeem_invite` with `{p_code}` (any case; spaces and dashes are ignored).
  Returns `"approved"` (also when already approved), `"invalid"`, `"expired"`, `"used_up"` or `"blocked"`, or 429
  `rate_limited` after 10 tries an hour. On `"approved"`, sync at once.
- Accounts are also approved from the admin app or automatically (an optional cap on approved accounts).

## Auth

- **Sign in:** OAuth with PKCE. Open `GET /auth/v1/authorize?provider=google|discord&redirect_to=yorin://auth-callback&code_challenge=…&code_challenge_method=s256`
  in the system browser (`ASWebAuthenticationSession`, Custom Tabs, the desktop's default browser).
  - The callback returns `?code=…`.
  - Exchange it with `POST /auth/v1/token?grant_type=pkce` and body `{auth_code, code_verifier}`. This gives
    `access_token`, `refresh_token`, `expires_in` and `user`.
  - An SDK (supabase-swift, supabase-kt) may do all of this.
- **Refresh:** `POST /auth/v1/token?grant_type=refresh_token` with `{refresh_token}`, about 60 s before expiry.
- **Storage:** tokens go in the Keychain, EncryptedSharedPreferences, or the desktop's OS keyring. Never in plain
  files or logs.
- **Sign out:** `POST /auth/v1/logout`, then drop the tokens. Local data stays.
- **Delete account:** `POST /functions/v1/delete-account` with `{confirm:"DELETE"}`, then sign out locally.
- **Export my data:** `GET /functions/v1/export-account` returns all the account's data as a JSON download. Offer
  it next to Delete account.
- **Device last seen:** after each successful sync, `POST /rest/v1/rpc/touch_device` with
  `{p_id: <install id>, p_app_version}`.

### QR login ("Sign in with your phone")

**New device** (TV, desktop, another phone):
1. `POST /functions/v1/device-login` with `{action:"start", device_name, platform}` (platform is `ios`,
   `android`, `tv` or `desktop`). It returns `{code, pair_code, expires_at}`.
2. Show a QR code of `yorin://login?code=<code>` and the 4-digit `pair_code`.
3. Every 2 s, `POST {action:"poll", code}` until the status is `approved` (stop on `expired`, after 5 min).
4. Then `POST /auth/v1/verify` with `{type:"magiclink", token_hash}`. That returns the device's own session.

**Phone** (signed in):
1. Scan the QR code, or open the `yorin://login` link.
2. Show "Sign in on <device_name>?" with the pair code.
3. On Approve, `POST {action:"approve", code}` with its own Bearer token.

## Profile and device

- `GET /rest/v1/profiles?user_id=eq.<uid>` returns `{display_name, avatar_url, friend_code, share_activity}`.
- `PATCH /rest/v1/profiles?user_id=eq.<uid>` changes the name or `share_activity`.
- On sign-in, `POST /rest/v1/devices` with `Prefer: resolution=merge-duplicates` and body
  `{id: <stable install id>, name, platform, app_version, last_seen: now}`.

## Sync

### Keys

These are the same keys as the backup format (`docs/media-backup-format.md`) and the iOS folder sync:

| | Key |
| --- | --- |
| `item_key` for manga | `manga:<sourceId>:<url>` |
| `item_key` for anime, movies and TV | `media:<sourceId>:<url>` |
| `item_key` for novels and books (library `kind = 'novel'`) | `novel:<sourceId>:<url>`; the url may hold colons (`sha256:<hex>` for a local book), so split on the first two only. Cases: `contracts/fixtures/novels/ids.json`. |
| `unit_key` for a chapter | `ch:<chapter url>` (novel chapters too) |
| `unit_key` for an episode | `ep:<season>:<episode number>`. Sub/dub and different URLs of one episode share a key (the Android `episodeKey` rule). Movies use `ep:0:1`. |
| `category_key` | `<kind>:<lowercased name>` |

`sourceId` is the decimal string id. URLs are the source's relative URL, as stored.

### Row data (`data` JSON)

- **library:** `{title, cover, source_id, url, favorite, categories: [category_key], external_ids: {anilist, mal, tmdb, imdb}, added_at}`
  - Unknown fields are kept and sent back unchanged.
  - A novel row (`kind = 'novel'`) may carry `novel_kind`: `web`, `light` or `book`. A device that has to create the
    novel uses it; without it (older clients, other platforms) a `sha256:` url, Project Gutenberg's source id or an
    OPDS server's source id is a `book`, else the kind the device's other novels of that source have, else `web`.
  - `favorite: false` with `deleted: false` means "known but not in the library" (it still holds progress).
  - `pinned_at`: when the title was pinned to the top of the library, ms since epoch; `0` = not pinned. Written by
    every build since 2026-12-22, `0` when not pinned or not in the library. Pinning and unpinning are changes of
    the row (stamped like favorite and categories). Rules and cases: `contracts/fixtures/library/README.md`.
- **progress:**
  - chapters: `{read: bool, last_page: int, chapter_number: float, name, read_at}`
  - episodes: `{watched: bool, position_ms: int, duration_ms: int, episode_number: float, season: int, name, seen_at}`
  - novel chapters: `{read: bool, locator: string, progress: float 0…1, position_ms: int, chapter_number: float,
    name, read_at}`. The locator is opaque (made by `shared/novel-reader`); `position_ms = round(progress ×
    1,000,000)` exists only so the server's tie-break on equal times works as for episodes.
  - `read_at` / `seen_at`: when this chapter was last read or this episode last watched, in ms since epoch (the
    device's history time). Send it whenever the device has a history entry for the unit.
  - **History:** when a progress row is applied (incoming wins) and carries `read_at` / `seen_at`, the device
    upserts its own history entry for that chapter or episode with that time, but never moves a later local
    history time backwards. That way Recents and Continue reading/watching show the last thing done on any device,
    in order.
- **categories:** `{name, order: int, kind}`; `kind` is `manga`, `anime` or `novel`.
  - Media categories (`kind = 'anime'`, shared by anime, movies and TV) also carry `section`: `anime`, `movies` or
    `""` (shown in both libraries). Always written for that kind since 2026-12-22, never for the others; changing
    it is a change of the row.

### Push and pull

- **Push:** `POST /rest/v1/rpc/sync_push` with `{p_changes: {library: [...], progress: [...], categories: [...]}}`
  (2000 rows at most per call, all arrays together; `setup: [...]` too, see "Setup").
  - Per account the server keeps at most 20,000 library rows, 100,000 progress rows and 1,000 categories. A push
    that would add rows past a cap is refused whole with HTTP 413 `{code: "PT413", message: "quota_exceeded: …",
    details: "quota_exceeded"}`; updates to existing rows still go through. Show the message; don't retry in a loop.
  - Each row carries its keys, `kind` (library only), `data`, `updated_at` (ISO 8601 UTC, ms) and `deleted`.
  - The server keeps the stored row unless the incoming `updated_at` is newer. For progress, on equal times the
    larger `position_ms` wins.
- **Pull:** `POST /rest/v1/rpc/sync_pull` with `{p_cursor, p_limit: 1000}`. It returns
  `{library, progress, categories, setup, cursor, more, server_time}` (`setup` since `20261209000001`; clients
  without setup sync ignore it).
  - Apply each row with the same merge rule as the server (below), store `cursor`, and repeat while `more`.
  - Start with cursor `0`.
- **Order of a sync:**
  1. Pull to the end.
  2. Push the local rows changed since the last successful sync (their local `updated_at` is later than the
     sync's `pushed_until` mark).
  3. Pull once more.
- **When:**
  - on app start;
  - on returning to the foreground;
  - 10 s after a change (debounced);
  - from Settings › Account › Sync now.
  - Background work isn't needed.
- **Clock:** `server_time` from a pull gives an offset; stamp local changes with `now + offset`, so a device with
  a wrong clock can't win forever.
- **First sign-in with local data:** push everything (merge, never wipe), then pull.
- **Sign-out:** keep local data; forget the cursor and the account.

### Merge rule (client and server)

An incoming row **replaces** the local one when:
1. there is no local row, or
2. `incoming.updated_at > local.updated_at`, or
3. for progress rows only: the times are equal and `incoming.data.position_ms > local.data.position_ms` (missing
   counts as 0).

Otherwise the local row stays. Tombstones (`deleted: true`) follow the same rule: a newer tombstone removes the
item or progress locally, and an older one is ignored. A row that arrives deleted with no local row is ignored.

Applying to the app's own data:
- **Library rows:** title, cover, favorite and categories, and the external ids if the app has none. `pinned_at`
  when the row has it (absent: the local pin stays; not a number or negative: 0); a row with `favorite: false`
  leaves the title unpinned.
- **Category rows:** name and order; for media categories `section` when the row has it (absent: the local section
  stays; anything but `anime` or `movies` is shared).
- **Progress rows:** read and watched marks and the position. A watched episode stays watched unless the newer row
  says `watched: false`. A novel chapter takes the row's `read`, `locator` and `progress` together.
- **Unknown item keys:** a row whose `item_key` prefix or `kind` the app does not know (an older build seeing
  `novel:`) is skipped, never applied to manga or media, and never pushed back.

`merge-cases.json` lists cases as `{name, table, local, incoming, expect}`, where `expect` is `"incoming"` or
`"local"`.

## Setup

Repos, installed extensions and sources, media sources, novel plugins, Nuvio providers, Stremio add-ons, server
entries and source choices sync as **setup rows**, so a new device ends up set up like the others, as far as its
platform can run them. The design is `docs/setup-sync.md`; the server table is `setup_items`
(`backend/yorin/supabase/migrations/20261209000001_setup_items.sql`). The setting Settings › Account › **Sync
sources and extensions** (on by default) gates it: when off, the device neither pushes setup rows nor applies them.

Fixtures, all in this folder:
- `setup-keys.json`: URL normalisation, items to keys and back, keys that don't parse;
- `setup-merge-cases.json`: the merge, in the shape of `merge-cases.json`, plus the first-sign-in cases;
- `setup-plan-cases.json`: `plan(rows, local, platform)` per platform.

Each app reads all three from this folder in its own test, as it reads `merge-cases.json`: every `normalize`,
`keys`, `invalid` and `unknown` case; every merge case (including `first_sync` and `restamp`); every plan case with
the platform it names, whichever app runs it (the plan is pure, so iOS also checks the Android cases). The backend
runs the server half of the merge cases (`backend/yorin/tests/setup_test.sql`).

### Row

`{setup_key, kind, data, updated_at, deleted}`, pushed as `p_changes.setup` and pulled as `setup` (with `rev`).

| Field | |
| --- | --- |
| `setup_key` | the key below, at most 1024 characters |
| `kind` | the key's first segment: `repo`, `ext`, `media`, `plugin`, `nuvio`, `addon`, `server`, `source`, `langs` |
| `data` | a JSON object (below), at most 256 kB (262,144 bytes) as the server's JSON text |
| `updated_at`, `deleted` | as library rows |

### Keys

A key is `<kind>` or `<kind>:<rest>`; the kind never contains a colon. Per kind:

| Key | Item | How `<rest>` splits |
| --- | --- | --- |
| `repo:<format>:<url>` | a repo | first colon: format, then the URL (which may hold colons) |
| `ext:<format>:<pkg>` | an installed manga extension or source | first colon: format, then the package |
| `media:<repoUrl>:<id>` | an installed media source (`shiori`, `zangetsu`) | **last** colon: the URL before, the id after |
| `plugin:lnreader:<pluginId>` | an installed novel plugin | first colon: format, then the plugin id |
| `nuvio:<repoUrl>:<id>` | an installed Nuvio provider | **last** colon: the URL before, the id after |
| `addon:stremio:<url>` | a Stremio add-on, by transport URL or its placeholder | first colon: `stremio`, then the URL |
| `server:<server>:<url>\|<user>` | a server entry; `<server>` is `opds`, `jellyfin` or `suwayomi` | first colon: server, then the **last** `\|`: the URL before, the user after (may be empty) |
| `source:<sourceId>` | one source's choices and settings | the decimal source id (`-?[0-9]+`), as in library keys |
| `langs` | the enabled languages | none |

- **Escaping:** the media and Nuvio `<id>` and the server `<user>` are written with `%` as `%25`, `:` as `%3A` and
  `|` as `%7C` (and only those), so the split above is exact; readers decode them. Every other part is written as
  is. A `<format>` or `<server>` is `[a-z0-9-]+`.
- **Formats:** `mihon-apk`, `aniyomi-apk`, `yorin-js`, `aidoku`, `shiori`, `zangetsu`, `lnreader`, `nuvio`. Repos use
  all eight; `ext:` uses the manga ones (`mihon-apk`, `aniyomi-apk`, `yorin-js`, `aidoku`); media sources are under
  `media:`, novel plugins under `plugin:`. Android's `media_source_repo.kind = "aniyomi"` is `aniyomi-apk`.
- **Packages:** `<pkg>` is the extension's package as the format names it: the APK package name, the Yorin JS
  index's `pkg`, the Aidoku source id (desktop's `desktop_extension.pkg` holds it as `aidoku:<id>`: the key is
  `ext:aidoku:<id>`, without the second prefix).
- **Repo URLs** are the URL each platform's repo list stores, normalised: the index document (`index.json`,
  `index.min.json`, `media.json` or the Zangetsu manifest, `plugins.json`, `manifest.json`); `mihon-apk` keeps
  Mihon's form. The same normalised URL is the `repo_url` in item rows, so an item finds its repo row.
- **URL normalisation**, for every URL in a key and every `repo_url`, in this order:
  1. trim surrounding whitespace;
  2. it must be `<scheme>://<authority>…` with an authority; otherwise the key is invalid;
  3. lowercase the scheme;
  4. drop the user info (everything up to the last `@` of the authority), so `user:password@` never syncs;
  5. lowercase the host; drop the port when it is the scheme's default (`http` 80, `https` 443); keep others;
  6. drop the fragment (`#…`) and an empty query (a lone `?`);
  7. remove every trailing `/` from the path (`https://example.org/` becomes `https://example.org`);
  8. keep the path's case and percent-encoding, and the query, exactly as given.
- A key that doesn't follow its kind's grammar (no URL, no `|`, a non-decimal source id, a known kind with the
  wrong number of parts, an empty format or id) is **invalid**, and so is a row whose `kind` isn't its key's first
  segment. A key whose kind is unknown is not invalid: it is kept and never applied (below).

### `data` per kind

All fields are optional for readers (missing ones are treated as empty); writers send the ones listed.

| Kind | `data` |
| --- | --- |
| `repo` | `{url, name, kind, signing_key?}`: `url` exactly as the device stores it (used to fetch; the key holds the normalised form), `kind` is `manga`, `media` or `novel`, `signing_key` the repo's signing key fingerprint (APK and Aniyomi repos) |
| `ext` | `{repo_url, name, lang, version}`; `version` is the version name (Aidoku: its version number as a string) |
| `media` | `{repo_url, key, name, settings}`; `key` is the script id (`__SOURCE_ID`), the same as the key's `<id>` |
| `plugin` | `{repo_url, name, version}` |
| `nuvio` | `{repo_url, id, name, version, enabled}` |
| `addon` | `{transport_url, manifest_json, position, enabled, needs_secret}`; `transport_url` is the add-on's URL, or its `stremio-secret://` placeholder; `manifest_json` the manifest as stored (a string) |
| `server` | `{url, user, name}`: the URL as the device stores it, the user name (empty without one), a display name |
| `source` | `{pinned, hidden, settings, kind?}`; `kind` is `manga`, `media` or `novel` when known |
| `langs` | `{codes, show_every?}`: the enabled language codes in the user's order, as the apps store them, and "Show every language" (`sources/language-groups.json`); a missing `show_every` leaves the device's own |

`settings` is an object of setting key → JSON value (the values the source's settings screen stores).

- **Unknown fields** in `data` are kept and sent back unchanged, as for library rows.
- **Unknown kinds and formats** (a newer client's `repo:cloudstream:…`, `widget:…`) are kept byte for byte in the
  device's mirror, re-pushed unchanged whenever the device re-pushes its rows, and never applied.
- **A tombstone is written only when the user removes the item on this device** (uninstalls, removes the repo,
  add-on or server). A row is never tombstoned because this device doesn't have the item, can't run its format or
  doesn't know its kind; such rows stay as they are, for the devices that run them.

### Secrets never appear

No setup row, key or `data` holds a secret. Writers drop, before pushing:
- server passwords and tokens: Jellyfin and Emby access tokens and passwords, Suwayomi and OPDS passwords
  (`server` data is only `{url, user, name}`); user info in any URL (normalisation step 4);
- in `settings`: media-source settings with `type: "secret"` or `secret: true`; Aidoku `text` settings with
  `secure: true` and Aidoku login values; and, for formats that don't mark secrets (`yorin-js`, `mihon-apk`,
  `aniyomi-apk`, `lnreader`), any setting whose key contains, case-insensitively, `password`, `passwd`, `token`,
  `secret`, `apikey`, `api_key`, `cookie` or `session`;
- the real URL of a configured Stremio add-on: the row carries its `stremio-secret://<host>/<hex>` placeholder
  (`docs/media-stremio.md`) as the key's URL and as `transport_url`, with `needs_secret: true`. The placeholder
  travels; the device that lacks the real URL asks for it;
- tracker logins, debrid keys (TorBox, Real-Debrid) and cookies are never setup rows at all.

### Merge

The library rule, unchanged: an incoming row replaces the local one when there is no local row or its
`updated_at` is newer; equal times keep the local row; a newer tombstone removes the item, an older one is ignored,
and a tombstone with no local row is ignored. The server applies the same rule (`sync_push`).

**First sign-in** (this device has no cursor for the account yet) merges and never removes: during that first
sync an incoming tombstone never removes a live local row, whatever its time. When the tombstone is as new as the
local row or newer, the device stamps its row with the current (server-offset) time and pushes it in the same sync,
so the account gets it back (an older tombstone already loses to it). Live rows on both sides follow the usual
rule.

`setup-merge-cases.json` has `{name, table: "setup", local, incoming, expect}` like `merge-cases.json`, plus
`first_sync: true` on the first-sign-in cases and `restamp: true` where the device must re-stamp and re-push its
local row. The backend test runs every case without `first_sync` through `sync_push`; a `first_sync` case is a
client rule only.

**Catching up:** a device that starts syncing setup on an account it already syncs (the first build with setup sync,
or the setting turned back on) has a cursor past older setup rows. It walks `POST /rest/v1/rpc/setup_pull` with
`{p_cursor: 0, p_limit: 1000}` until `more` is false (same paging as `sync_pull`, only `setup` rows) once, applies
the rows with the normal rule, then carries on with `sync_pull` as before.

### Apply plan

After each pull (and after a catch-up) the device runs `plan(rows, local, platform)`, pure and the same on every
app:

- `rows`: the setup rows to look at (the mirror rows not yet applied, including the ones that just changed);
  `updated_at` is not used.
- `local`: `{installed: [setup keys of items this device has], sources: [installed source ids]}`. `installed`
  holds keys of `repo`, `ext`, `media`, `plugin`, `nuvio`, `addon` and `server` items only.
- `platform`: `{os: "ios" | "android" | "desktop", installer?}`; `installer` (Android and TV) is `private`,
  `shizuku`, `packageinstaller` or `legacy`; missing counts as the system installer.

It returns `{install, update, remove, needsUser, unavailable, failed, later}`. Each row lands in at most one list,
by the first rule that matches:

1. `deleted`: the key is in `installed` → `remove`; otherwise nothing (tombstones are never shown).
2. The key is invalid → `failed` (reason `invalid`).
3. Its kind, or a known kind's format or server, is unknown → `unavailable` (reason `unknown`).
4. The format is not in this platform's column of the table below → `unavailable` (reason `platform`).
5. The key is in `installed` → `update` (apply the row's state, such as settings, `enabled` or `position`;
   nothing is downloaded).
6. A required field is missing or empty → `failed` (reason `invalid`): `repo_url` for `ext`, `media`, `plugin`,
   `nuvio`; `transport_url` for `addon`; `url` for `server`.
7. `addon` with `needs_secret: true` → `needsUser` (reason `secret`).
8. `server`: `jellyfin`, or `opds` / `suwayomi` with a non-empty user → `needsUser` (reason `sign_in`); without a
   user → `install`.
9. `ext:mihon-apk` on Android: installer `private` or `shizuku` → `install`, else `needsUser` (reason
   `system_installer`). `ext:aniyomi-apk`: `shizuku` → `install`, else `needsUser` (`system_installer`): Aniyomi
   APKs never install privately (`ExtensionInstaller.downloadAndInstall(allowPrivate = false)` falls back to the
   system installer).
10. `source:<id>`: the id is in `sources` → `install` (apply pins, hidden and settings); otherwise `later` (applied
    once that source is installed; not shown).
11. Everything else → `install`.

`install`, `update`, `remove` and `later` are lists of keys; `needsUser`, `unavailable` and `failed` are lists of
`{key, reason}`. Every list is sorted by key (code-point order). Download, checksum, signature and repo errors happen
when the device carries out `install`; it adds those rows to `failed` with its own reason, not the plan. The notice
counts `install` (and those later failures); `update` and `later` are silent.

`setup-plan-cases.json` has `{name, platform, local, rows, expect}`, where `rows` are `{setup_key, kind, data,
deleted?}` and a list missing from `expect` is empty.

### Formats per platform

What each app runs today (checked in the code, 2026-12-09). Setup rows of a format outside a platform's column are
`unavailable` there (plan rule 4).

| Format | iOS | Android and TV | Desktop |
| --- | --- | --- | --- |
| `mihon-apk` | no | yes (`ExtensionManager`; silent with Private or Shizuku) | no |
| `aniyomi-apk` | no | yes (`AniyomiExtensionManager`, `media_source_repo.kind = "aniyomi"`; silent only with Shizuku) | no |
| `yorin-js` | yes (`ExtensionRuntime`, JavaScriptCore) | yes (`mihon.feature.jssources`, QuickJS) | yes (`yorin-js`, `desktop_extension` rows) |
| `aidoku` | yes (`AixRuntime`) | no (the repo screen says "Aidoku source lists: use Yorin on iPhone or the desktop app") | yes (`yorin-aidoku`, `aidoku:<id>` rows in `desktop_extension`) |
| `shiori`, `zangetsu` | yes (`MediaRepoFormat`) | yes (`MediaRepoFormat`) | yes (`yorin-media-src` `RepoFormat`) |
| `lnreader` | yes (`NovelRuntime`) | yes (`mihon.feature.novels.runtime`) | yes (`yorin-novel`) |
| `nuvio` | yes (`App/Media/Nuvio`) | yes (`mihon.feature.media.nuvio`) | yes (`yorin-nuvio`) |

Add-ons (`stremio`) and servers (`opds`, `jellyfin`, `suwayomi`) are on all three apps: Suwayomi servers are not
desktop-only (iOS `SuwayomiHub`, Android `SuwayomiServers`, desktop `manga/suwayomi.rs`).

### Server

`setup_items` per account, read-only through REST (RLS: own rows), written only by `sync_push`. At most **3,000**
setup rows per account, tombstones included: a push that would add rows past it is refused whole with HTTP 413
`{code: "PT413", message: "quota_exceeded: …", details: "quota_exceeded"}`; updates to existing rows still go
through. A row whose `data` is over 256 kB is refused (SQLSTATE 23514); writers leave out a `manifest_json` that big.
The same key twice in one push counts once (the newest copy; the first listed on a tie). Tombstones are kept 90
days, as for the other tables. Older apps don't send `setup` and ignore it in pulls.

## Now playing (Continue on)

Each signed-in device keeps one `now_playing` row (`device_id`, `user_id`, `data`, `at`) that says what it is playing
or reading right now; the other devices of the account show it as a "Continue on" card (`docs/continue-on.md`). It
is not a sync table: not pulled with a cursor, not merged, not in backups. Last write wins (one row per device).

### Record (`data` JSON)

| Field | Type | |
| --- | --- | --- |
| `kind` | `"manga"`, `"media"` or `"novel"` | |
| `itemKey` | string | the sync library key (`manga:<sourceId>:<url>`, `media:<sourceId>:<url>`, see Keys) |
| `title` | string | |
| `cover` | string, optional | cover URL |
| `unitKey` | string | the sync unit key (`ch:<chapter url>`, `ep:<season>:<number>`) |
| `unitLabel` | string | for display: `"S1 E4"`, `"Ch. 12"` |
| `position` | int | media: milliseconds; manga and novels: the 0-based page index |
| `length` | int | media: duration in ms; reading: page count; `0` when unknown |
| `source` | `{id, name}` | `id` is the decimal source id (as in `itemKey`), `name` for "<Source> isn't installed" |
| `provider` | `{id, name}`, optional | media only: the add-on or server that played it |
| `state` | `"playing"`, `"paused"` or `"finished"` | `finished`: the last unit of the title is done, the card goes away |
| `at` | int | when the device wrote it, ms since epoch (server-offset clock, as for sync) |

Unknown fields are ignored. With the row the client gets `deviceId` (the row's `device_id`) and `deviceName` (from
`devices.name`); the choice function takes records as that `data` plus those two fields.

### Choice rules

`continueOnPick(records, thisDeviceId, nowMs, localProgress, dismissed) -> cards`, the same on every platform:

1. Keep only each device's newest record (largest `at`; on a tie the first listed). The rules below apply to that
   record, so a device whose newest record is `finished` has no card.
2. Drop records from `thisDeviceId` and records with `state: finished`.
3. A `playing` record whose `at` is more than 3 minutes before `nowMs` (no heartbeat) counts as `paused` at its
   `position`; its card is a paused card. Exactly 3 minutes is still playing.
4. Drop paused records (including those from rule 3) whose `at` is more than 7 days before `nowMs`. Exactly 7 days is
   kept.
5. Drop a record when `localProgress` has an entry `{itemKey, unitKey, position, updatedAt}` for the same `itemKey`
   and `unitKey` with `updatedAt > record.at` and `position >= record.position` (you already continued here). The
   comparison uses the record's own `position`, not the running clock.
6. Drop records listed in `dismissed` (`{deviceId, at}`, both equal). A newer record from that device shows again.
7. Order: playing before paused, then newer `at` first, then `deviceId` ascending. At most 3 cards.

Each card carries the record (with the state of rule 3) and its position for display,
`estimatedPosition(record, nowMs)`:
- `playing` media: `position + max(0, nowMs − at)`, capped at `length` when `length > 0`;
- everything else (paused, finished, and reading of any state): `position`. Pages never advance on their own.

`contracts/fixtures/logic-cases.json`, group `continueOn`: `pick` cases `{name, thisDevice, now, records,
localProgress, dismissed, expect}` with `expect` the ordered cards as `{deviceId, state, unitKey, position}`
(`position` is the estimate at `now`), and `estimate` cases `{name, now, record, expect}`.

## What is never synced

- Tracker tokens and logins.
- The real URLs of configured Stremio add-ons (only their `stremio-secret://` placeholders sync, as setup rows) and
  other source settings with credentials ("Setup", "Secrets never appear").
- Server passwords and tokens, debrid keys.
- Downloads.
- App settings beyond source choices (Setup carries enabled languages, pinned and hidden sources, source settings).

The QR transfer (TV) still moves those device to device, except the Reading plan's device-only values: the reading
lock's PIN, `unlockedUntil` and the PIN reset time stay on the device that set them, in no sync, backup or transfer
(`contracts/fixtures/reading-plan/README.md`, "Device-only"). The plan's daily counts, goal mode, lock setting and
met days travel with the other habit and personal settings (same file, "Data").

## Friends

| What | Request |
| --- | --- |
| My code | `profiles.friend_code` (8 letters and digits) |
| Add by code | `POST /rest/v1/rpc/request_friend` with `{p_code}`. Returns `"requested"`, `"accepted"` (they had asked you), `"not_found"` or `"self"`. |
| List | `POST /rest/v1/rpc/friend_list`. Returns `[{user_id, display_name, avatar_url, status, incoming, created_at}]`. |
| Accept | `POST /rest/v1/rpc/accept_friend` with `{p_user}` |
| Remove or decline | `DELETE /rest/v1/friendships?or=(and(requester.eq.<me>,addressee.eq.<them>),and(requester.eq.<them>,addressee.eq.<me>))` |
| Recommend | `POST /rest/v1/recommendations` with `{recipient, kind, item: {title, cover, item_key, external_ids, source_id, url}, note}` |
| Inbox | `GET /rest/v1/recommendations?recipient=eq.<me>&order=created_at.desc&limit=50` |
| Mark a recommendation seen | `PATCH /rest/v1/recommendations?id=eq.<id>` with `{seen: true}` |
| Feed | `GET /rest/v1/activity?order=created_at.desc&limit=50` returns your own events and friends' (only if they share). |
| Post to the feed | `POST /rest/v1/activity` with `{kind: added\|finished\|started\|rated, item}`, only when `share_activity` is on. |

Opening a recommended title:
1. Use `item.source_id` and `item.url` when that source is installed.
2. Otherwise search by external id or title: AniList for anime, Cinemeta for movies and TV, the search screen for
   manga.
