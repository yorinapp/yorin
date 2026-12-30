# Yorin Nightly

Beta builds for testers. "Yorin Nightly" installs next to the regular app on iPhone, Android, Android TV and desktop.
It is built on the maintainer's machines, not in GitHub Actions, and published to one public repo,
`yorinapp/yorin-nightly`. Each nightly app updates itself from there. Yorin Bot announces each build in the Discord
beta channel. Only the plain app gets a nightly; there is no Friends nightly.

**Since 2026-12-29 Nightly on Android phones and tablets and on iPhone and iPad is the new Flutter app (`apps/flutter`,
flavor `nightly`)**, updating in place over the native Nightly: same ids (`app.yorin.nightly`,
`app.yorin.ios.nightly`), same signing key, same URL scheme, same asset names, and all data kept (the app imports the
native data on first launch). This rehearses the later switch of `app.yorin` and `app.yorin.ios`. Android TV and
desktop Nightly stay native. The Flutter build number is the same `yyMMddNN`, which is above every native nightly
(the newest, `nightly-20261222`, is 26122201). `just nightly` builds the Flutter app by default;
`YORIN_NIGHTLY_APP=native just nightly` builds the native apps.

## Behaviour

1. **Side by side.** A nightly has its own app ID and data, so it never replaces or touches the regular app:

   | Platform | Nightly app ID | Regular app ID (unchanged) |
   | --- | --- | --- |
   | Android and TV | `app.yorin.nightly` | `app.yorin` |
   | iOS | `app.yorin.ios.nightly` | `app.yorin.ios` |
   | Desktop | `app.yorin.desktop.nightly` | `app.yorin.desktop` |

   Once the first nightly ships, these IDs are frozen like the others (YOR-7).
2. **Name and icon.** The name is "Yorin Nightly", with the icon from the approved board: the regular icon plus a
   marker. The Android TV banner and the desktop icons use the same marker. About shows "Nightly 2026-12-09 ·
   `<short commit>`".
3. **Version.**
   - The version is `<next version>-nightly.<YYYYMMDD>`, for example `0.23.0-nightly.20261209`.
   - The Android versionCode is `yyMMddNN`, where `NN` is the build of the day, so it always goes up.
   - A second build on the same day gets `.2`.
4. **Updates.** Each app checks only `yorinapp/yorin-nightly`:
   - **Android:** the in-app updater reads that repo's latest release.
   - **iOS:** the existing SideStore source (`sidestore/yorin.json` in `yorinapp/yorin-ios`, the one the website
     links) lists "Yorin Nightly" next to Yorin; its download points at the release asset in `yorin-nightly`. There is
     no separate nightly source. The stable release generator keeps the nightly entry.
   - **Desktop:** Tauri's updater reads that repo's `latest.json`. It uses the same updater key, but the endpoint is
     the nightly repo's.
5. **Accounts.** A nightly signs in to the same Yorin account and syncs like the regular app. A nightly must not ship
   a sync or backup format the live server or the regular apps can't read: `contracts/` changes ship in a nightly
   only once the server side is live.
6. **Feedback.** Settings › About gets "Report a nightly bug", which opens the Discord beta channel.
7. **Never on the website.** yorin.app keeps linking only the regular builds.

## Building and publishing

There is one task, `just nightly`. It runs only when the maintainer asks for it in that session (YOR-2), or the
maintainer runs it themselves:

1. Check the tree is clean and the code checks pass, then run the public-safety check on everything that goes into
   the release notes.
2. Build through `yorin-build-slot`:
   - **Android:** the universal APK and per-ABI APKs, signed with the release key, which lives only on the Mac.
   - **iOS:** an unsigned IPA (SideStore re-signs it).
   - **Desktop:** macOS (arm64 and x64) on the Mac and Windows on the PC; Linux (AppImage and .deb) if the Docker
     build works, otherwise a later step.
3. Write short release notes from the changes since the last nightly: plain words, no private paths, no Friends.
4. Run `gh release create nightly-<YYYYMMDD>[-N]` on `yorinapp/yorin-nightly`, marked as latest, with all assets,
   `latest.json`; the SideStore source in `yorin-ios` gets the new nightly entry.

   Asset names: `YorinNightly*.apk`, `YorinNightly.ipa`, `YorinNightly_<ver>_*.dmg|exe|AppImage`.

**Signing gaps.**
- The macOS build isn't notarised locally, so the first open needs right-click › Open. That is said in the notes and
  in the bot's install text.
- The Windows build has the same SmartScreen warning as today.

## Yorin Bot (`yorinapp/yorin-bot`)

- Watch `yorinapp/yorin-nightly` next to the three release repos.
- Post each new nightly to **#beta-releases** only, pinging the **Beta Testers** role: version, date, notes and
  download buttons per platform. Nightlies never go to #releases or #announcements, and never change
  #install-guide.
- `/nightly` gives install steps for the beta: SideStore source, APK and desktop.
- The bot creates #beta-releases and the Beta Testers role itself on start (idempotent), with a pinned Join beta /
  Leave beta card. The maintainer only pushes the bot change; Coolify deploys it.

## Plan

1. **Icon:** approved 2026-12-09 (option A, amber striped corner strip; board `nightly-Icon` on the canvas Ideas page). Generate the nightly icon set (`yorin:ios-dev`).
2. **Repo and pipeline:**
   - create `yorinapp/yorin-nightly` (maintainer, or on request);
   - write `tools/nightly/` and `just nightly`, with a dry-run mode that builds and writes the release locally.
3. **iOS target `YorinNightly`** (`yorin:ios-dev`), with the update URLs from a build setting. **Android flavour or
   build type `nightly`** (`yorin:android-dev`). **Desktop config overlay `tauri.nightly.conf.json`**
   (`yorin:desktop-dev`). The three run in parallel.
4. **Bot:** the nightly watcher and `/nightly` (in `yorinapp/yorin-bot`), checked with `npm run check`.
5. **First run:** a dry run, then the first real nightly when asked.

## Out of scope

Friends nightlies, a TestFlight or Play beta track, a nightly on the website, automatic nightly scheduling (builds
run when asked).
