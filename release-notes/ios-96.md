## Yorin 0.23.3 (96)

Steadier streaming and a source health fix.

### Fixed

- **Sources:** a source is no longer marked broken over one stored series, and a failed health check is ignored when real browsing just worked.
- **Streaming:** a stream that hiccups is retried, or recovered mid-play, before the player moves to another one. Add-ons get more time to answer, anime add-on lookups try another id when one finds nothing, TorBox picks the right episode in a season pack, and links that aren't cached yet are never autoplayed.
