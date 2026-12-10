# Setup sync

When you sign in to your Yorin account on a new device, it should end up set up like your others: the same
repos, extensions, plugins, add-ons, servers and source settings, as far as that platform can run them. Today
account sync carries only the library, progress and categories, so every device is set up by hand. Whatever a
device can't set up by itself shows up in one notice that says why.

## Behaviour

1. **Setting:** Settings › Account › **Sync sources and extensions**, on by default. When it is off, the device
   neither pushes nor applies setup rows.
2. **What syncs** (one row per item, the same last-write-wins rule as library rows):
   - extension and source repos: manga (Mihon APK index, Yorin JS index, Aidoku list), media (`shiori`,
     `zangetsu`), novel (LNReader), Nuvio;
   - installed manga extensions and sources, media sources, novel plugins and Nuvio providers, each with the repo
     it came from;
   - Stremio add-ons, by transport URL;
   - server entries without their passwords or tokens: OPDS, Jellyfin, Suwayomi;
   - source choices: enabled languages, pinned sources, hidden sources;
   - per-source and per-plugin settings, except values marked secret.
3. **Never synced** (as today, see "Open questions"): tracker logins, debrid keys, server passwords and tokens,
   media-source secret settings, and the real URLs behind `stremio-secret://` add-ons. Those rows sync as
   placeholders, and the device asks for the secret.
4. **Applying setup, after each pull.** The device works through the setup rows it doesn't have yet:
   - **Repos, add-ons, languages, pins:** added at once.
   - **Extensions, sources and plugins whose format this platform runs:** installed unattended from their repo.
     The usual checks still apply: SHA-256 where the format has one, the repo's signing key, trust on first use
     for `zangetsu`.
   - **Android APK extensions:** installed silently with the Private or Shizuku installer. With the system
     installer, they wait in the notice behind an **Install all** button, which runs the system prompts one
     after another.
   - **Settings:** applied once the source is installed.
   - **Formats this platform can't run** (APK extensions on iOS and desktop, Aidoku lists on Android): kept and
     pushed back unchanged, never dropped, so the device that can run them keeps them.
5. **Removing syncs too.** Uninstalling an extension or removing a repo or add-on on one device writes a
   tombstone, and the other devices remove it as well. That keeps one setup everywhere. The first sync on a
   device with its own setup merges both setups and never removes anything.
6. **The notice.** One in-app notice per sync that changed something: "Set up 14 of 17 from your account".
   It opens a sheet in four groups:
   - **Needs you:** sign-in or key needed, or Android install taps. Each row has an action that opens the right
     screen.
   - **Failed:** download, checksum or repo errors. Each row has a reason and **Retry**.
   - **Not available on this device:** shown once, then folded into a quiet count.
   - **Set up:** a collapsed list.

   The same list lives under Settings › Account › **Setup from your account**, so nothing depends on catching
   the notice. A source that loads but breaks (Android `Broken`, Aniyomi `Failed`) is listed under **Failed**.
7. **First sign-in on a device that already has setup:** push everything, then pull. Same as library rows.

## Layout

Two screens are new and get boards on the Yorin UI canvas before any code (YOR-15). Proposed:

```
┌ Set up from your account ─────────────┐
│ 14 of 17 ready                        │
│ NEEDS YOU                             │
│  🔑 Torrentio add-on    Sign in ›     │
│  ⬇ 6 Android extensions  Install all  │
│ FAILED                                │
│  ⚠ MangaDex  checksum mismatch  Retry │
│ NOT ON THIS DEVICE (2)            ›   │
│ SET UP (14)                       ›   │
└───────────────────────────────────────┘
```

| Platform | How the notice appears |
| --- | --- |
| iOS | the app's existing toast style, then this sheet |
| Android and TV | snackbar, then the sheet; on TV a focusable list |
| Desktop | toast (`ui.toast`), then a sheet |

## Logic

Pure and the same on all three apps (MangaKit, `crates/yorin-account`, Kotlin `yorin.account`):
- `setupKey(item)`;
- `canApply(format, platform)`;
- the merge, which reuses the library rule;
- `plan(rows, local) → {install, remove, needsUser, unavailable}`.

Fixtures in `contracts/fixtures/sync/`:
- `setup-keys.json`: items to keys;
- `setup-merge-cases.json`: incl. a tombstone versus first-sign-in merge;
- `setup-plan-cases.json`: per platform, which rows install, wait for the user, or are unavailable.

## Data, backup, sync

**Server** (`backend`): a new table `setup_items`.
- Columns: account, `setup_key`, `kind`, `data`, `updated_at`, `deleted`.
- RLS by account.
- Cap: 3,000 rows per account.
- `sync_push` and `sync_pull` gain a `setup` array. Old clients don't send it and ignore it in pulls, so this is
  additive. The migration must be live before any client pushes setup rows.

**Keys** (`setup_key`):

| Key | Item |
| --- | --- |
| `repo:<format>:<url>` | a repo |
| `ext:<format>:<pkg>` | an installed manga extension or source |
| `media:<repoUrl>:<key>` | an installed media source |
| `plugin:lnreader:<pluginId>` | an installed novel plugin |
| `nuvio:<repoUrl>:<id>` | an installed Nuvio provider |
| `addon:stremio:<transport_url or placeholder>` | a Stremio add-on |
| `server:<opds\|jellyfin\|suwayomi>:<url>\|<user>` | a server entry |
| `source:<sourceId>` | pinned, hidden and the source's settings, in its `data` |
| `langs` | enabled languages |

`format` is one of:
- `mihon-apk`, `aniyomi-apk`, `yorin-js`, `aidoku`;
- `shiori`, `zangetsu`;
- `lnreader`, `nuvio`.

**Local storage:** each app keeps its mirror in its existing cloud-row table, plus the last plan result for the
sheet.

**Backup:** unchanged. The backup and the TV QR transfer keep their own rules.

## Plan

1. **Approval:** done 2026-12-09; boards in `docs/design/setup-sync/`.
2. **Contracts:** fixtures and the README "Setup" section (`yorin:contracts-keeper`, opus). Check: the fixtures
   parse.
3. **Server:** the `backend` migration and RPCs, with pgTAP or SQL tests (main session). The user applies it to
   the live project; agents never deploy.
4. **iOS first:** `yorin:ios-dev`. Collect, apply, the notice, the sheet, the setting. Check: MangaKit tests plus
   the fixtures.
5. **Android and desktop, in parallel:** `yorin:android-dev` and `yorin:desktop-dev`. Android includes the
   batched installer and the TV list. Check: `gradlew check`, `desktop-test-rust`, `desktop-check`.
6. **End to end:** `yorin:verify` per platform, then by hand: set up iOS, sign in on Android and desktop, and
   compare.

## Out of scope

- Syncing secrets (unless the user decides otherwise below).
- App settings beyond source choices: the backup already carries the portable ones.
- Downloads and reader settings.
- Folder sync. Its four synced source keys stay as they are.

## Decisions (2026-12-09)

1. **Secrets** don't sync in v1: logins, keys, server passwords and secret add-on URLs are asked for once per
   device. An opt-in, end-to-end-encrypted "Include sign-ins and keys" may follow.
2. **Removals sync** (Behaviour, point 5).
3. **Android APKs with the system installer** wait in the notice behind **Install all**; Private and Shizuku
   install silently.
