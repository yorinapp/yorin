# Sources fixtures

Cases for the pure logic behind the Sources page (`docs/sources-page.md`). Every platform runs the same files:
MangaKit (`SourcesFixtureTests`), and later the desktop crates and the Kotlin tests. Addresses are synthetic
(`https://example.org/...`); never put a real repository or site here.

## `detect-cases.json`: `detectLink(url, fetched?) -> kind`

`{ name, url, fetched?, expect }`. `fetched` is what the link answered, as text (JSON or XML); absent means the
address alone decides. The body wins over the address. `expect` is one of:

`mangaRepo`, `aidokuList`, `mediaRepo`, `novelRepo`, `nuvioRepo`, `skystreamRepo`, `stremioAddon`,
`jellyfinServer`, `opdsServer`, `suwayomiServer`, `unsupported` (Aniyomi or Mihon extensions), `unknown`.

Rules, in order:
1. `stremio://` is an add-on; `cloudstreamrepo:` is a SkyStream repo; anything that is not an http(s) link with a
   host is `unknown`.
2. An Aniyomi address (`index.pb`, or a repository named after Aniyomi) is `unsupported`.
3. With a body: XML with an Atom `feed` and OPDS is `opdsServer`. A JSON array is `unsupported` (`pkg` and `apk`),
   `mediaRepo` (`kind: "media"`), `mangaRepo` (`pkg` and `file`), `skystreamRepo` (`internalName`, `packageName`
   or `apiVersion`), or `novelRepo` (`id`, `url` and `site`). A JSON object is `nuvioRepo` (`scrapers`),
   `skystreamRepo` (`pluginLists`), `aidokuList` (`sources` with `downloadURL`; an empty `sources` too) or
   `mediaRepo` (`sources` with a script address), `stremioAddon` (`id`, `version`, `name` and `resources` or
   `catalogs`), `jellyfinServer` (`ProductName` Jellyfin or Emby, or `ServerName`, `Id` and `Version`),
   `opdsServer` (`publications`, `navigation`, or `metadata` and `links`) or `suwayomiServer` (`name` says
   Suwayomi). Anything else falls through to the address.
4. By address: the last path part `manifest.json` (add-on), `index.min.json` (Aidoku), `media.json`, `repo.json`
   (SkyStream), `plugins.json` or `plugins.min.json` (novels), `index.json` (manga); `.cs3` or `.sky`; a path with `/opds`; port 4567 or
   `/api/graphql` (Suwayomi); port 8096 or 8920, or a host naming Jellyfin or Emby. Otherwise `unknown`.

## `group-cases.json`: `groupAvailable(sources, languages, order?) -> sections`

`{ name, languages, order?, sources, expect: { leftOut, total, sections } }`.
- Installed sources are skipped; sources with `runnable: false` are left out and counted in `leftOut`.
- Sections: the user's languages first, in their order (open), then the others by size (largest first, then code;
  folded). A picked language with nothing on offer has no section. Language codes compare without case; `multi`,
  `all` and an empty code are `all`.
- Inside a section: `popular` order lists popular first, `az` ignores popularity, `newest` lists the most recently
  updated first; ties by name (lowercased, by code unit), then ID.
- `visible` is 5 for an open section (or fewer), 0 for a folded one; `more` is `count - visible`; `ticked` are the
  popular sources of open sections (the pre-ticked ones in the Add sheet).
