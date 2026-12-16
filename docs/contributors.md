# Contributors

A Contributors page in every app and on yorin.app: the people who wrote code for Yorin or gave it an idea, each with
where they are from and what they did ("Least Magician · Reddit · Suggested Discord Rich Presence"). Status: plan,
waiting for approval (YOR-15).

## Behaviour

1. **One source of truth:** `contracts/contributors.json`, edited by hand. Each entry: `id` (stable slug), `name`
   (shown), `handle` (as on the platform), `platform` (`github` | `reddit` | `discord` | `other`), `url` (profile
   link or `null`), `since` (ISO date of the first contribution), `contributions[]` of `{ text, feature? }`;
   `feature` is an optional feature id (e.g. `discord-presence`) so a screen can find its credit.
2. **Bundled at build time** in each app and the website, so the page works offline and on first run.
3. **Refreshed when the page opens** (recommended): fetch the public raw file
   (`raw.githubusercontent.com/yorinapp/yorin/main/contracts/contributors.json`), cache it, show it if it parses
   and has `version: 1`; any failure keeps the bundled or cached list silently. No background fetches. This lets a
   new name, or a person who withdraws consent, take effect without an app update.
4. **How people get in:** the public repo has only squashed commits by "Yorin", so GitHub's contributor API can't list
   anyone. A name is added to the JSON when a PR of theirs is merged (code) or an idea or report of theirs ships
   (ideas), in the same commit, after they agree to be listed.
5. **Order:** two groups, Code then Ideas and reports (a person with both appears under Code with every
   contribution); within a group, oldest `since` first.
6. A row opens `url` in the browser; with `url: null` it has no link and no arrow. Android TV shows the handle and
   platform as text (no browser).
7. **Feature credit:** the Discord settings footer shows "Suggested by Least Magician" (linked if `url` is set), read
   from the entry whose contribution has `feature: "discord-presence"`. Only this one for now; recommended, because
   it thanks the person where the feature lives and costs one lookup.
8. Page footer: "Want to be listed? Send a pull request on GitHub, or an idea on Discord or Reddit."

## Layout

Settings › About › **Contributors** (a row under Source code; on desktop, a section of the About page). Website: a
"People" section at the top of `/credits` (it already thanks the artists in the screenshots). Boards: "Proposed:
Contributors" on the iPhone & iPad, Android and Desktop pages of https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG
(ct-iPhoneAbout, ct-iPhoneContributors, ct-iPhoneContributorsLight, ct-AndroidAbout, ct-AndroidContributors,
ct-AndroidContributorsLight, ct-DesktopAbout, ct-DesktopAboutLight, ct-DesktopDiscordFooter).

Boards approved by the maintainer on 2026-12-15. Avatars (added on approval): an entry may carry an optional
`avatar` image URL the person shared; the row loads it at runtime with the usual image cache, shows the initial in a
circle while loading or if it fails, and the image is never bundled or committed (it may be someone else's artwork).
An avatar must come from `styles.redditmedia.com`, `avatars.githubusercontent.com` or `cdn.discordapp.com` (https);
the desktop and website parser sets any other host to null (the website CSP pins these hosts, the desktop loads the
image through its image route). iOS and Android should apply the same rule.

## Logic

Parse (unknown `platform` → `other`, entries without `id` or `name` dropped), group, sort: MangaKit, a Kotlin
object, desktop TS (reused by the website), pinned by `contracts/fixtures/contributors/` (input → expected groups).

## Data, backup, sync

None: no tables, no backup fields, no sync. The cache is one file per app.

## Parity

iOS, Android (TV: no links), desktop, web. `docs/PARITY.md` row under Settings and app: "Contributors page".
`features.ts`: area "Settings and app", name "Contributors page", available on all four.

## Plan

1. Fixtures and parser (`yorin:contracts-keeper`, opus). Check: the runners on all three.
2. iOS (`yorin:ios-dev`, sonnet): `AboutView` row, Contributors view, refresh. Check: `swift test`, plain `Yorin` +
   leak-guard.
3. In parallel: Android (`yorin:android-dev`), desktop (`yorin:desktop-dev`), website `/credits`
   (`yorin:web-dev`, sonnet). Checks: `gradlew check`, `desktop-check`, `web-check`.
4. Discord footer line, with the Discord presence work on each app.
5. PARITY row, `features.ts`, Current boards; `yorin:verify`.

## Out of scope

Automatic import from GitHub, translators (Weblate credits them), Mihon's
upstream authors (credited through "Based on Mihon" and the licences).

## Open questions

- **Least Magician's exact handle and link.** `url` stays `null` until the maintainer confirms it, so no app links
  to a stranger's profile. Recommendation: confirm and ask them (below) before the first release that shows it.
- **Consent.** Only public handles, and only with the person's agreement (a reply in the thread is enough);
  recommendation: ask every person before adding them, and remove on request (the refresh makes that quick).
- **Existing PR authors** on the public repo: list them now? Recommendation: yes, after asking them.

## Sources

- GitHub REST "List repository contributors" counts commit authors only, so squashed export commits hide people.
