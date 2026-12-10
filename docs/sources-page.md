# Sources: one page for everything

Today, setting up sources on iOS takes 3–4 screens per media kind, and Android is similar:
- ExtensionsView, ExtensionSettingsView, ManageSourcesView, MediaExtensionsView, MediaRepositoriesView and
  NovelManageSources on iOS;
- ManageSources, Extensions, MediaRepos and ExtensionStores on Android.

Adding a repo leaves you on the repo screen ("I added a repo, how do I install a source?"), and the language
filter is hidden in another screen. This replaces all of them with one **Sources** page per app. Approved boards
(2026-12-09): `docs/design/sources/`.

## Behaviour

1. **One page** with kind chips: All, Manga, Anime, Movies & TV, Novels, Books.
   - **Sections, top to bottom:**
     1. the "From your account" row (`docs/setup-sync.md`);
     2. the updates banner with **Update all**;
     3. **Installed**: extensions, add-ons, plugins and servers together;
     4. **Get more**: available from your repos, filtered by your languages, one-tap **Get**;
     5. **Where they come from**: repos, add-ons, servers, languages.
   - Desktop puts Installed on the left, and Get more and Where they come from on the right.
2. **Health in words on every row.** Working, Update ready, Not loading (with the reason and an action such as
   "Open site"), Slow lately, Can't reach it · Retry, Needs its private link · Add link, Unverified repo. Health
   comes from the existing source-health data; nothing new is measured.
3. **One field: "Search, or paste any link".** A pasted link is detected and opens the **Add** sheet:
   - **Manga, media, novel, Nuvio or SkyStream repo:**
     - **Preview:** name, Signed or Unverified, "Works on this device", and the source count.
     - **Pick list:** your languages first, with popular sources pre-ticked. Sources the device can't run are
       left out and counted.
     - **Buttons:** **Add repo and install N**, or **Only add the repo**.
   - **Aidoku list:** handled like a repo.
   - **Stremio add-on:** shows what it provides (streams, catalogs, subtitles), a "Show its catalogs in Discover"
     switch, and **Install add-on**.
   - **Jellyfin or Emby server:** user and password, or Quick Connect, then **Sign in and add**.
   - **OPDS or Suwayomi server:** sign-in fields, then **Add**.
   - **Unknown:** one plain line says what links work.

   Detection is a pure function with fixture cases.
4. **Big repos** (400+ sources) open on their own page:
   - search within the repo;
   - Popular, A–Z, Newest and Not installed;
   - grouped by language: your languages open (5 rows, then "Show N more"), the others folded with counts;
   - a lazy list, so a repo of any size opens at once;
   - **Install N** at the bottom;
   - installing many runs in the background, with progress on each row.
5. **Movies & TV** (and Anime) start with **How you watch**:
   1. Find: catalogs.
   2. Stream: the number of stream sources.
   3. Faster streams: debrid.

   It also shows the stream order with **Change**. Then come the groups: Add-ons (drag to reorder, on/off),
   Providers and plugins (Nuvio and SkyStream, each folded into one row with a count), Your servers, and Faster
   streams (TorBox).
6. **Source sheet:**
   - health and its fix;
   - **Browse**, **Update** and **Share link**;
   - Pinned and Show in Browse;
   - the main source settings, then "All N settings";
   - About: repo, signed, installed date, titles in your library, synced;
   - **Remove source**.
7. **First run:** "Add your first source" with three ways in: **Copy from your other devices** (or "Sign in to
   copy your setup"), **Paste a link**, and **Where to find sources** (yorin.app). No repos are built in.
8. **Old entry points stay, pointing here:** Browse › Extensions, Media sources hub, Novel sources, Settings ›
   Repositories, onboarding, Manage sources. Migration and Select move into the "…" menu.
9. **TV (Android TV):** the same page as a D-pad list. Paste isn't available there, so Add offers "Copy from your
   account" or "Send a link from your phone" (the existing QR transfer).

## Logic (shared, with fixtures)

- `detectLink(url, fetched?) → kind`: repo formats, add-on, Aidoku list, plugin list, OPDS, Jellyfin, Suwayomi,
  unknown.
- `groupAvailable(sources, languages) → sections`: languages first, popular first, counts, and what is left out
  as not runnable.
- `health(source) → status + action`.

Fixtures: `contracts/fixtures/sources/` (`detect-cases.json`, `group-cases.json`), run by MangaKit,
`crates/yorin-*` and Kotlin tests.

## Plan

1. **Contracts:** fixtures and the pure functions (`yorin:contracts-keeper`), after the setup-sync contract.
2. **iOS:** `yorin:ios-dev`. The page, the Add sheet, the big-repo page, the source sheet, first run, and
   rerouting the old screens. Check: MangaKit tests, app tests, screenshots against the boards.
3. **Desktop:** `yorin:desktop-dev`. It reshapes `lib/sources/ManageSources.svelte` to the two desktop boards and
   adds Novels and Books. It can run in parallel with iOS. Check: `desktop-check`, `desktop-test-rust`,
   `desktop-shots`.
4. **Android and TV:** `yorin:android-dev`, ported from iOS. Check: `gradlew check`, plus phone and TV
   screenshots.
5. **Setup sync** (`docs/setup-sync.md`) plugs its row and sheet into this page.

## Out of scope

- New source formats.
- Built-in repos.
- Changing how sources run.
