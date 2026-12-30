# Discord presence

Show what you watch or read in Yorin on your Discord profile: "Watching Frieren", "S1 · E5: Phantoms of the Dead" with
the cover and time left, or "Reading Dandadan", "Chapter 152 · page 8/20". Off by default, per device. Discord
application id `1577687117272711278` (public). Status: boards approved 2026-12-15; desktop built (`yorin-presence`, `src-tauri/src/presence.rs`), Android phone built (untested on a device), iOS next.

**v1: desktop (Windows, macOS, Linux), Android phone and iPhone/iPad.** Desktop ships first over the local Discord
IPC. Phones: yes, the Discord Social SDK is generally available on iOS 15.1+ and Android 7+; iOS needs account linking
(OAuth2 + PKCE), Android works without it when the Discord app is installed and signed in. Background behaviour and
size are untested, hence a spike first. Android TV and Apple TV: not in v1.

## Behaviour

1. **Source of truth.** The Continue on hooks already see every play, pause, seek, episode/chapter change and close:
   iOS `MediaPlaybackBuilder.withNowPlaying` (`App/Account/ContinueOn/NowPlayingVideoHooks.swift`),
   `ReaderModel.shareNowPlaying`; Android `NowPlayingVideoHooks` (`MediaPlaybackLauncher.kt`),
   `NowPlayingReadingHooks` (`ReaderViewModel.kt`); desktop `continue_on::media_progress` / `reading`. Today they
   feed only the account publisher, gated on sign-in. They become a fan-out to that publisher and a presence sink
   with its own gate, so presence needs no Yorin account. Incognito already produces no event.
2. **What is shown** (`discordActivity`, below):
   - **Anime / shows:** type Watching, details = title, state = "S1 · E5: <episode title>", start = now − position,
     end = start + duration, so Discord draws the bar and time left.
   - **Movies:** details = title, state = year; same bar.
   - **Paused:** no timestamps, state prefixed "Paused · ", small image `paused`. Paused for 10 min → cleared.
   - **Manga:** details = "Reading <title>", state = "Chapter 152 · page 8/20", start = when the reader opened.
   - **Novels and books:** "Reading <title>", "Chapter 12 · 40%".
   - **Large image:** the title's own cover only if it is an AniList/TMDB URL (public https; never a source's URL).
     Otherwise the sink resolves the title to its AniList entry: first the AniList id the title already has (tracker
     link or mapping), else an AniList GraphQL search by title (type MANGA for manga and novels, ANIME for anime; a
     strong match only: the normalised title equals the romaji, English, native or a synonym), and uses AniList's
     cover (`s4.anilist.co`). `isAdult` from that answer counts for "Hide 18+ titles". The answer is cached per title
     in memory for the run. No match or no network: asset `logo`. The lookup is off the hot path: presence goes out
     first with `logo` (or the cached cover), then updates when the cover arrives, inside the usual rate limit.
     The pure function only takes the result (`resolvedCover`); the lookup lives in the sink.
   - **Branding:** large image tooltip "<title> · Yorin" ("Yorin" when titles are hidden); small image `yorin`
     with tooltip "Yorin · yorin.app" (paused: `paused`, "Paused"). Buttons (Discord allows 2): "Get Yorin" ->
     https://yorin.app always, then "View on AniList" when there is an AniList id and the option is on. Buttons are
     only visible to other people, not on your own profile.
3. **Updates** only on change (play, pause, seek, unit change, page debounced 15 s), newest wins, at most one per 4 s
   (Discord: 5 per 20 s; the SDK returns `RetryAfter`). No heartbeat: timestamps run the clock. Close clears it.
4. **Privacy.** Nothing from incognito or Friends (in either build). "Hide 18+ titles" (default on): an AniList
   `isAdult` title or NSFW source sends nothing. "Show titles" off: "Watching anime" / "Reading manga", logo only.
   Never the source, add-on, server or file name.

## Layout

Settings › **Discord** (after Tracking): "Show on Discord"; "Show titles", "Show covers", "View on AniList button",
"Hide 18+ titles"; Share: Anime and video, Manga, Books. Status: desktop "Connected to Discord" / "Discord isn't
running"; iPhone "Connect Discord", then "Connected as <name>" with Disconnect; Android uses the signed-in Discord app,
else offers Connect. Boards: "Proposed: Discord presence" on the iPhone & iPad, Android and Desktop pages,
https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG. Approved by the maintainer on 2026-12-15 (boards dp-iPhoneSettings, dp-iPhoneSettingsLight, dp-iPhoneCards, dp-AndroidSettings, dp-AndroidSettingsLight, dp-AndroidCards, dp-DesktopSettings, dp-DesktopSettingsLight, dp-DesktopCards).

## Logic

Pure `discordActivity(event, settings, now) -> Activity?` (MangaKit, `crates/yorin-presence`, a Kotlin object):
the rules above, text trimmed to 128 characters. Fixture group `discordPresence` in `logic-cases.json`: episode
playing, paused, movie, manga, novel, titles hidden, adult, kind off, no AniList id, no public cover, long title, resolved cover (used, unknown yet, own cover wins, non-public host, covers off, titles hidden), buttons and tooltips.

## iOS (built)

Rules: `DiscordPresence.activity` in MangaCore (`Sources/MangaCore/DiscordPresence.swift`), tested against every
`discordPresence` fixture case. The sink: `App/Discord` (`DiscordPresenceCenter`: settings, account, rate limits,
AniList cover lookup `AniListCover.swift`; `DiscordSink.swift`; `YorinDiscordBridge.mm`, an Objective-C++ face on the
SDK's header-only C++ wrapper). Fed by `MediaPlaybackBuilder.withNowPlaying` (`NowPlayingVideoHooks.sharePresence`) and
`ReaderModel.shareNowPlaying`, before and without Continue on's sign-in gate; incognito produces no event, Friends
never reach it (`friends` stays false: the hooks carry no League data), and the code is outside `App/Friends`, so the
plain build has it too.

**The SDK is never committed.** `apps/ios/scripts/discord-sdk.sh` runs as XcodeGen's `preGenCommand` (`just gen-ios`).
It looks in `$YORIN_DISCORD_SDK` (the `discord_social_sdk` folder), else the newest
`~/Library/Caches/yorin-discord-sdk/<version>/discord_social_sdk`, and writes the git-ignored
`Config/Discord.local.xcconfig` (included by `Config/PlainApp.xcconfig` and `Config/Friends.xcconfig`): the
`YORIN_DISCORD` Swift and C flag, the framework search path per slice, `-framework discord_partner_sdk`, C++17. A
post-build step ("Embed the Discord SDK") copies and signs the framework. Without the SDK the file is empty, the
bridge compiles to nothing, and Settings > Discord says "Not in this build". `YORIN_DISCORD_SDK=off` forces that.
Apple TV is unaffected. Release CI must provide the SDK (`docs/RELEASING-IOS.md`).

Linking: `Client.Authorize` with a code verifier (PKCE, presence scope only; the SDK opens the browser sheet), then
`GetToken` as a public client, redirect `discord-1577687117272711278:/authorize/callback`. The scheme is registered
in both Info.plists next to `yorin` / `yorin-nightly`. Tokens (access, refresh, expiry) are in the Keychain, this
device only; refreshed when less than a day is left or the SDK reports expiry. No client secret anywhere.

Updates: only on change, newest wins, one per 4 s (and `RetryAfter`), page turns debounced 15 s, paused video cleared
after 10 min, close clears. `RunCallbacks` runs every 100 ms while signing in or connected. Cover: the title's own
AniList/TMDB cover, else AniList's (tracker id first, then a strong title search, cached; the logo goes out first),
and AniList's `isAdult` feeds "Hide 18+ titles" with a genre check and the manga source's NSFW flag.

Background (spike question): the app clears reading and paused-video presence when it enters the background (inside a
background task) and sends it again on return; playing video keeps its presence (the audio background mode keeps the
app and its socket alive). This is deliberate, since iOS suspends the SDK's socket and the profile would go stale.
Whether a presence would survive suspension unaided could not be measured without a Discord login; see the report.

## Data, backup, sync

Only the fixture group. Settings are per device, not synced or backed up; phone tokens in Keychain / Keystore.

## Parity

iOS, Android, desktop; TV ➖. PARITY, Settings and app: `| Discord presence | – | ❌ | ❌ | ❌ | ➖ |
docs/discord-presence.md; TV ➖ |`. `features.ts`, area `app`: id `discord-presence`, name "Discord status", text
"Show what you watch or read on your Discord profile, with cover and time left.", `{ ios, android, desktop: S, tv: N }`
once a task is open.

## Plan

1. Fixtures `discordPresence` (`yorin:contracts-keeper`, opus). Check: the runners on all three.
2. Desktop (`yorin:desktop-dev`, sonnet): `crates/yorin-presence`, IPC through the `discord-rich-presence` crate
   (`discord-ipc-{n}`, Flatpak/Snap paths too), fan-out in `continue_on.rs`, Settings › Discord. Check:
   `desktop-check`, `desktop-test-rust`, a real Discord client.
3. Phone spike, parallel to 2 (`yorin:ios-dev`, `yorin:android-dev`, sonnet): link the Social SDK, measure size, test
   linking, background behaviour (undocumented) and Android without linking.
4. iOS (`yorin:ios-dev`): logic in MangaKit, linking (PKCE, `discord-1577687117272711278:/authorize/callback`),
   settings. Check: `swift test`, plain `Yorin` + leak-guard.
5. Android (`yorin:android-dev`): same, `-Pshiori.social=false`. Check: `gradlew check` on the PC.
6. PARITY row, `features.ts`, Current boards (`yorin:web-dev`, haiku); `yorin:verify`.

## Android build (phone)

Built: `mihon.feature.discord` (rules `DiscordPresenceRules`, the fan-out `DiscordPresence` fed by `NowPlayingVideoHooks`
and `NowPlayingReadingHooks` through `PresenceSink`, Settings › Discord, `DiscordRedirectActivity`). Phone only; TV shows
no page. Same limits as desktop: 4 s between updates, page turns 15 s, a video paused 10 min clears, close clears.

The SDK's AAR is Java plumbing plus a native C++ API (the Java classes only init the context, open the sign-in screen
and bind the Discord app's service), so `app/src/discordOn/cpp` is a JNI layer over `discordpp.h`. The AAR is
**never committed**. Gradle finds `lib/release/discord_partner_sdk.aar` in `-Pyorin.discordSdk=<dir>`, `YORIN_DISCORD_SDK`
or `~/Library/Caches/yorin-discord-sdk/1.11.25595/discord_social_sdk` (`-Pyorin.discordSdk=none` forces it off); with
it, the AAR becomes a dependency, `BuildConfig.DISCORD_SDK` is true and the source set `src/discordOn` (the SDK client,
the JNI layer, the token store) is compiled; without it `src/discordOff` gives a no-op `DiscordClient` and the Settings
page is hidden. Release CI must provide the SDK (`apps/android/RELEASING-SHIORI.md`).

Connection: with the Discord app installed and signed in, presence needs no link (SDK 1.10+, over the app's service);
if that does not answer, Settings offers Connect: OAuth2 with PKCE as a public client (no secret), redirect
`discord-1577687117272711278:/authorize/callback` (`DiscordRedirectActivity` passes it to the SDK). The token is
encrypted with the Android Keystore and kept out of backups. The SDK needs an "engine activity": a stand-in carrying
the application context, swapped for the real activity only while Connect runs. Its manifest asks for a microphone,
Bluetooth and a foreground service for voice; the app's manifest removes them.

## Out of scope

Android TV (the no-account path needs the Discord app on the TV; device-code linking is documented for consoles only);
Apple TV; Join buttons, parties, watch-together. Never: a user token or our own gateway client (self-bots break
Discord's Terms).

## Open questions

1. **Developer Portal (the maintainer).** App name "Yorin"; Rich Presence › Art Assets 1024×1024 PNG with keys
   `yorin` (icon), `logo` (fallback cover), `paused`; enable the Social SDK; OAuth2 redirect
   `discord-1577687117272711278:/authorize/callback`; Public Client **on** (PKCE, no server). The client secret is
   never needed, never shared, never committed. Recommendation: do this before step 3.
2. **Phones:** Recommendation: wrap the C++ SDK in one small C layer that Swift and Kotlin (JNI) both call, so
   step 3–5 carry over.
3. **Discord frames the Social SDK for games**, and its RPC page says IPC commands need auth while the SDK page
   documents presence without it. Recommendation: go ahead with the crate; if Discord closes that, use the SDK there.
4. **Manga activity type:** Playing ("Playing Yorin") or Watching? Recommendation: Playing, with "Reading" in details.

## Sources

On docs.discord.com/developers unless noted.
- `discord-social-sdk/core-concepts/mobile`, `…/platform-compatibility`: phone support, linking rules; no TV.
- `…/development-guides/setting-rich-presence`: no-auth RPC (desktop, Android 1.10+), buttons, image URLs.
- `…/account-linking-on-mobile`: PKCE, public client, 7-day tokens.
- `events/gateway-events`: Watching = 3, start + end draw a time bar, 5 updates per 20 s. `topics/rpc`: IPC.
- support.discord.com article 115002192352: self-bots (user tokens) break the Terms.
