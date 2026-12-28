## Yorin 0.23.3 (96)

Steadier streaming, plus fixes for downloads, backups and sources.

### Fixed

- **Downloads:** downloads no longer disappear until a reinstall; the downloads folder is looked for again instead of being remembered as not found. Queued downloads of a source that hasn't loaded yet stay queued after a restart.
- **Downloads:** a chapter whose folder can't be created fails alone, not the whole queue, and a chapter that ends with missing pages shows an error. An unreadable folder keeps the old list.
- **Backups:** a backup from another Mihon-based app restores even when it uses one of our field numbers for other data, and missing fields take defaults. It used to say the file is corrupted.
- **Sources:** a library series the source can no longer find (old link, 404) is looked up again by its title.
- **Sources:** sources send a browser version that follows the installed WebView.
- **Source health:** a source is no longer marked broken over one stored series, and a failed check is ignored when real browsing just worked.
- **Streaming:** a stream that hiccups is retried, or recovered mid-play, before the player moves to another one. Add-ons get more time to answer, anime add-on lookups try another id when one finds nothing, TorBox picks the right episode in a season pack, and links that aren't cached yet are never autoplayed.
