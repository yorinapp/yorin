## Yorin 0.23.6 (99)

More wiki repository links work, Seanime TypeScript extensions run, and Mana books open in Books.

### New

- **Seanime:** extensions written in TypeScript now run, for manga, streaming and torrents.
- **Mana books:** Mana book sources open in Books, for HTML and text chapters.

### Improved

- **Repository links:** links from the community wiki that keep their list on a gh-pages branch, a versioned plugins branch or behind a repo.json now add, for Aidoku, LNReader, Mana, Paperback and Mihon repositories.
- **Seanime:** extensions get the page-reading helpers they expect.

### Fixed

- **Torrent extensions:** Hayase and Seanime extensions that need AniDB episode ids now find results.
- **Suwatte:** searches with several options work again instead of failing, and sources that need a Cloudflare check show it.
- **Mana:** sources that use UTC dates no longer fail.
- **Paperback:** sources whose site answers with binary data load again.
- **Site errors:** a site that is down is shown as down, not as blocking the app on your network.
- **IReader and Tsundoku:** sources for the same site no longer mix up, and saved novels follow their source.
- **Aidoku:** pages a source passes through unchanged load again, and AVIF pages display on 64-bit devices.
- **Repository preview:** sources marked as mixed are shown as 18+.
