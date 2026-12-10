# Continue on

See what you are watching or reading right now (or last) on your other Yorin devices, and continue it here with one
tap at the same position: an episode paused at 23:41 on the phone shows on the TV as "Continue from 23:41 · iPhone".
Same behaviour on iPhone/iPad, Android, Android TV and desktop (Apple TV when it exists). Plain feature: it ships in
both builds, since the Yorin account does.

## Behaviour

1. **Connected = same Yorin account.** Each signed-in device publishes one small **now-playing record** (below).
   Folder sync's position hint stays as it is (offline, slower, no account) and keeps feeding the title-page hint;
   it does not drive the "Continue on" card.
2. **When a device publishes** (only while signed in and the setting is on):
   - video: on play, pause, seek, episode change, stop/close, and a **60 s heartbeat** while playing;
   - reading (manga, novels): on opening a chapter, chapter change, closing the reader, and a page change debounced
     to **15 s**;
   - on finishing the last unit of a title it publishes `state: finished` (the card disappears everywhere).
   The heartbeat is slow on purpose: a playing record carries `state: playing`, so receivers show a running clock
   (`position + (now − at)`, capped at the duration) without frequent writes.
3. **How it arrives.** While an app is in the foreground it subscribes to its account's now-playing rows over
   Supabase Realtime and also reads them once on start and on resume. Background: nothing (no push in v1). If the
   socket fails it polls every 30 s while in the foreground. Target: the other device shows the card within ~3 s.
4. **Card.** At the top of Home (iOS Recents, Android library top/Home, Android TV home first row, desktop Home): one
   card per other device that passes the choice rules, newest first, at most 3. Text: "Playing on iPhone ·
   23:41" (playing, pulsing dot) or "Continue from 23:41 · iPhone" (paused, up to 7 days old), with title, episode/chapter, cover
   and a progress bar. **Tap** opens the player/reader at that position. **Dismiss** (×, long-press on TV, context
   menu on desktop) hides that record until the other device publishes a newer one.
5. **Title-page hint.** The existing "Continue from page 14 · iPad" hint takes the newest of the folder-sync hint and
   the now-playing record for that title. The Android TV title page gets the hint too (PARITY gap).
6. **Missing source.** Media titles are keyed by metadata id, so if the record's add-on/server isn't installed the
   episode resolves on the installed providers as usual, with the position kept; a one-line note says "Playing from
   <other provider>; <original> isn't installed here". Manga/novels need their source: the card stays, tap shows
   "<Source> isn't installed on this device" with **Install** (opens Sources/extensions filtered to it) and **Find on
   another source** (the existing migrate/search flow). Never a silent no-op (today's Handoff case on iOS).
7. **Privacy and control.** Settings › Account › "Share what I'm playing with my devices", on by default, per
   device. Off: this device stops publishing and deletes its row; it still shows cards from others. Rows are only
   readable by the owner (RLS), expire after 30 days, and go with the device or the account.

## Layout

Boards (skill `yorin:ui-ux`, YOR-15) are on their own canvas, "Yorin Continue on design", because "Yorin UI" was
still being filled by another session; they move into "Yorin UI" as **Proposed: Continue on** once that exists. Boards:
phone Recents light and dark (iOS reference; Android uses the same layout), phone title-page hint with the
missing-source sheet, Settings › Account, Android TV Home row (focused) and title page hint, desktop Home.
**Approved by the maintainer on 2026-12-08** (doc, boards and the open-question recommendations); copies in
`docs/design/continue-on/`. States: playing, paused, stale (hidden), dismissed, missing source, signed out
(nothing shown). No UI code before the boards are approved.

## Logic

One pure function per platform (MangaKit `YorinAccount`, `crates/yorin-account`, a Kotlin object in
`feature-account`): `continueOnPick(records, thisDevice, now, localProgress, dismissed) -> [Card]`.

- drop this device's own record, `state: finished`, and records older than 7 days (paused) / 3 minutes without a
  heartbeat (playing → treated as paused at the last position);
- drop a record when local progress for the same title and unit is newer and at or past its position (you already
  continued here);
- drop dismissed records (`deviceId + updatedAt` match);
- one card per device; order: playing before paused, then newest `at`; tie → device id;
- `estimatedPosition(record, now)` for the running clock.

Fixture group `continueOn` in `contracts/fixtures/logic-cases.json` (runners exist on all three platforms): own
device, finished, stale paused, silent playing, local progress ahead, local progress behind, dismissed then
republished, three devices ordering, tie, position estimate capped at duration.

## Data, backup, sync

- **Backend** (`backend/yorin/supabase/migrations/20261208000001_now_playing.sql`, prepared only; the maintainer
  deploys, YOR-2): table `now_playing` (PK `device_id` → `devices.id` on delete cascade, `user_id`, `data jsonb`
  ≤ 4 kB, `at timestamptz` stamped by the server), RLS own-only read, no direct writes. RPCs
  `now_playing_set(p_device, p_data)` (beta gate, 60 writes / minute per account, own device only, `state` checked)
  and `now_playing_clear(p_device)`. A trigger broadcasts each change on the private Realtime topic
  `now_playing:<user id>` (events `set` {device_id, data, at ms} and `clear` {device_id}); a policy on
  `realtime.messages` lets only the owner join. Broadcast rather than Postgres Changes: delete events can't be
  filtered per user there, and Supabase recommends broadcast at scale. A daily cron job deletes rows older than 30
  days. Test: `backend/yorin/tests/now_playing_test.sql` (in `run.sh`).
- **Record** (`data`, documented in `contracts/fixtures/sync/README.md`): `kind` (manga/media/novel), `itemKey` (the
  sync library key), `title`, `cover`, `unitKey` + `unitLabel` ("S1 E4", "Ch. 12"), `position` (ms or page),
  `length`, `source` {id, name}, `provider` (add-on/server, media), `state` (playing/paused/finished), `at`.
- **Not** in backups, not a sync table, no local migration: the app keeps the last fetched rows in memory and the
  dismissed set in preferences.
- **Realtime client:** no app uses Realtime yet and none uses the Supabase SDK, so each platform gets a small
  Phoenix-channel client beside its `AccountAPI`: connect to `/realtime/v1/websocket` with the access token, join
  `realtime:now_playing:<user id>` with `config.private = true`, handle `broadcast` events `set`/`clear`, 25 s
  heartbeat, refresh the token on expiry. Free plan: 200 concurrent connections, so subscribe only in the foreground.

## Parity

All apps: iOS, Android, Android TV, desktop. `docs/PARITY.md`: new row "Continue on another device (live)" under
Backup and sync; the existing handoff-hint row gets ✅ for Android/TV once the folder-sync hint lands.
`apps/web/src/lib/features.ts` (arrives with branch `docs/features-parity-line`): area "Sync", name "Continue on
another device", `soon` on all platforms until shipped.

## Plan

1. Approve this doc and the boards (main session, `yorin:ui-ux`).
2. Fixtures and record format: `yorin:contracts-keeper` (opus) — `continueOn` cases, README record section; check:
   logic-case runners on iOS, Android, desktop.
3. Backend migration, RPCs and test (main session, in parallel with 2): check `backend/yorin/tests` against a local
   Supabase if one runs, otherwise review only. Not deployed.
4. iOS reference: `yorin:ios-dev` (sonnet) — publisher hooks (`PlayerModel.persistProgress`, `ReadingPositionSync.pageSaved`),
   realtime client, `continueOnPick`, card in Recents/media library, hint merge, missing-source sheet, setting;
   check `swift test` (MangaKit) + `build-ios`.
5. In parallel after 4: `yorin:android-dev` (phone + TV: `PlayerViewModel.saveProgress`,
   `ReaderViewModel.writeChapterProgress`, TV home row, `TvTitlePage` hint) and `yorin:desktop-dev`
   (`media/commands.rs` progress, `record_read`, Home card, `ContinueHint.svelte` merge); checks `gradlew` unit tests,
   `desktop-check` + `desktop-test-rust`. One heavy build at a time.
6. End-to-end on real devices: phone → TV, phone → desktop, desktop → phone (needs the backend deployed by the
   maintainer). Then PARITY row and `features.ts`.

## Status and testing

**Status (2026-12-09).** Built on all three apps and merged to local `main` (not pushed):
- Fixtures (`continueOn` in `contracts/fixtures/logic-cases.json`) pass on iOS, Android and desktop.
- Backend migration `20261208000001_now_playing.sql` is **live** on project `yorin`. It was checked read-only: table
  and RLS, the 2 RPCs, broadcast trigger, Realtime topic policy and cleanup cron.
- Passing checks:
  - iOS: `swift test` (YorinAccount) and `build-ios`.
  - Android: `gradlew check` (plain) and the Friends `assembleDebug`.
  - Desktop: fmt, clippy, `cargo test`, `desktop-check`.
- Not yet verified:
  - The live path between devices.
  - The screens compared with the boards in `docs/design/continue-on/`.
  - iOS on a simulator or device.

**Builds for testing.** Every build needs the account backend compiled in, or Settings has no Yorin Account section:
- Android: `apps/android/account.local.properties`. Desktop: `apps/desktop/account.local.json`. Both are git-ignored
  and present in the main checkout.
- iOS gets it from its xcconfig as usual.
- Build Android **on this Mac** (`YORIN_REMOTE_LANES=none`). The PC signs with another key, and its APK will not
  install over the debug-signed `app.yorin` on the maintainer's phone and TV. Install with
  `adb install -r <arm64 APK>` on the phone (Redmi, USB) and `<armeabi-v7a APK>` on the TV box (Wi-Fi adb).
- Desktop: `just desktop-dev`, with Node 24 on PATH.

**Test (maintainer, real devices).** Do the setup first, then run each test in the table:
1. Sign in to the same account on every device.
2. Check that Settings › Yorin Account › "Share what I'm playing with my devices" is on.

| # | Do | Expect |
| --- | --- | --- |
| 1 | Play an episode on the phone | Within ~5 s: a "Continue on" card on the TV (first Home row) and on desktop (Home, under the banner): "Watching now on <phone>", pulsing dot, the running time. |
| 2 | Tap that card on the TV, then on desktop | The player opens the same episode at the phone's position (± a few seconds). |
| 3 | Pause on the phone, wait 1 min | The cards switch to paused: "Continue from 23:41 · <phone>", no dot. |
| 4 | Play on desktop, check the phone | The card is in Library (manga) or the media library (top) on the phone. Tapping it resumes there. |
| 5 | Read a manga chapter on one device, turn pages | After ~15 s the other devices show "Ch. N · page P"; tap opens the reader on that page. |
| 6 | Open the title page of what another device plays | The "Continue from … · <device>" hint is first. On TV it is focused. |
| 7 | Play something whose source is not installed on the other device | Manga: the missing-source sheet (Install / Find). Media: Where to watch with "<source> isn't installed here". |
| 8 | Finish the last episode or chapter | Its card disappears on the other devices. |
| 9 | Hide a card (✕, TV long-press) | It stays hidden until that device publishes a newer record. |
| 10 | Turn the share setting off on one device | Its card disappears elsewhere, and it stops publishing. |
| 11 | Incognito on (iOS) | Nothing is published. |

When a card does not show:
- Rows land in `public.now_playing` (one per device).
- Check with a read-only `select device_id, data->>'state', at from now_playing`.
- Rows but no live card: the socket failed. The 30 s poll still shows it.
- No rows: the publisher did not write.

**Open (handover to the main session).** Task "Continue on" in NEXUS (01a25691). Its checklist items 3 and 6 are
still open. Work through these in order:
- [ ] **Build and install from `main`**:
  - iOS on the maintainer's iPhone;
  - Android phone + TV, built on this Mac (see "Builds for testing");
  - desktop with `just desktop-dev`.
- [ ] **UI check against the boards** (`yorin:ui-ux` step 3):
  - capture each screen in light and dark;
  - compare with `docs/design/continue-on/` (Main, RecentsDark, TitleHint, Settings, TvHome, TvTitle, Desktop);
  - fix real differences per platform.
- [ ] **Device test with the maintainer**: the table above, phone → TV, phone → desktop, desktop → phone. Fix what
  fails. Ticks checklist item 3.
- [ ] **Website**: add the `apps/web/src/lib/features.ts` entry, in plain language:
  - area "Backup and sync", name "Continue on your other devices";
  - ios, android, tv and desktop shipped.

  Then run `just web-check`. With the `docs/PARITY.md` row (already in), this ticks checklist item 6.
- [ ] **Merge `novels/build`** into `main` when that work is ready. It holds `20261207000001_novel_kind.sql`, which is
  already live; without it `supabase db push --remote` refuses, and the workaround is a temporary copy of that file.
- [ ] **Canvas**: copy the boards into the "Yorin UI" canvas, under "Proposed: Continue on". After shipping, move
  them to "Current".
- [ ] **Push** only when the maintainer asks (skill `yorin:ship`). Then set the task to review.

**Decisions made while building.**
- iOS has no novels and does not publish in incognito.
- Reading records are always `paused` on iOS and Android.
- Desktop: the cards sit under the Home banner, and updates arrive only while the window is focused.
- A media card whose source is missing:
  - iOS and Android open Where to watch;
  - desktop falls back to a same-named title from an installed provider, with a toast.
- Novel cards on desktop always show the missing-source dialog.

## Out of scope

Push the other way ("Play on TV" from the phone, building on Send to TV) — v2. System notifications and widgets.
Background push. Sharing with friends (that is the social build). Apple TV until its app exists.

## Open questions

1. **Android hint dependency.** The Android folder-sync hint (`ContinueElsewhere.kt`) is only on the unmerged
   branches `novels/build` and `android/tv-scaling`. Recommendation: land those first and build the Android hint
   merge and the TV hint on top; the Android card does not wait.
2. **Default on?** Recommendation: on, since rows are own-only and expire; the setting is one tap away.
3. **Realtime cost on the free plan.** ~1 message per heartbeat per other foreground device — tiny now. If
   connections near 200, fall back to polling-only (already built as the socket fallback).

## Sources

- Supabase Realtime limits (connections per plan, presence rate, one billed message pool):
  https://supabase.com/docs/guides/realtime/limits
- Supabase Realtime benchmarks (Postgres Changes with RLS cost, Broadcast re-stream at scale):
  https://supabase.com/docs/guides/realtime/benchmarks
- Plex forums: progress is saved only on exit, so a paused item restarts elsewhere — why we publish on pause:
  https://forums.plex.tv/t/plex-server-not-resuming-movies-when-viewer-turns-off-or-switches-to-other-device/710053
