# Streaming reliability

Shared rules for finding, ranking, opening and recovering streams (Stremio add-ons, JS providers, TorBox) on iOS,
Android, desktop and Flutter. Owner, 2026-12-28: no instant failure that jumps to another source. Phase 1: pure
functions and golden fixtures on every platform. Phase 2 (Plan): the players use them.

## Routes

A resource URL is `<base>/<resource>/<type>/<id>[/<extras>].json?<query>`. `base` is the manifest URL without its
fragment, query, `/manifest.json` (any case) and trailing slashes, with `stremio://` read as `https://`. The
manifest's **query string goes on every resource URL** (add-ons keep the user's key there). Fixture: `contracts/fixtures/stremio/routes.json`.

## Manifest answers

An add-on answers `resource` for `(type, id)` when **any** `resources` entry with that name matches: its own
`types`/`idPrefixes`, or the manifest's for a string entry or a missing list. An empty or missing list means any.
Fixture: `stremio/manifest-answers.json`.

## Stream facts

From `name`, `title`, `description`, `behaviorHints.filename` and `videoSize`, each platform reads: debrid service
(`rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed`, `unknown` or `none`), cached (`true`, `false`, unknown), size in bytes,
resolution, HDR (`none`, `hdr10`, `hdr10plus`, `dv`), codec (`h264`, `h265`, `av1`, `other`), 10-bit, audio
formats and languages. Cached markers: `⚡`, a service tag with `+` (`[RD+]`), "cached", "instant". Uncached:
`⏳`, `⬇`, "uncached", "not cached" (these win), then "download" in the name, then a service tag without `+`.
Exact rules: `stremio/README.md`; fixture `stremio/stream-facts.json`.

`behaviorHints.proxyHeaders.response` is kept on the stream (for the players' proxies), and an embedded subtitle
keeps its `label`; its language is the first of `lang`, `language`, `languageCode`, `locale`, `label`. Fixture:
`stremio/stream-fields.json`.

## Ranking

`logic-cases.json` → `ranker` keeps its keys, plus:

1. An **uncached debrid** stream sorts after every other stream and is **never autoplayed or failed over to**; the
   picker still lists it.
2. At equal quality, **cached** streams come before the rest (web and unknown).
3. Then **size**: larger first by default (`sizePreference: smaller` flips it), unknown size last; then container.

## TorBox file pick

1 exact path, 2 path ignoring case, 3 file name, 4 file name with `&` read as `and`, 5 file name without extension,
6 the episode (`S01E02`, `1x02`, anime ` - 02 ` with an agreeing `S2`/`Season 2` marker when present), largest
match first. A filename or episode given and nothing matched: **no file**, the caller fails over. Else 7 `fileIdx` when it names a video, 8 the largest video. Fixture:
`torbox/pick.json`; `torbox/expected.json` → `pickFile` follows the same rules.

## Playback errors

Classify (`playback/error-policy.json`): HTTP 401/403/404/410/426 (all 4xx but 408 and 429), decoder and
unsupported-format errors are **permanent**; network, timeout, reset, 5xx, 408 and 429 are **transient**.

- Transient: retry the same stream at the same position after **1500 ms**, at most **2** times; the second retry
  rebuilds the engine. Then fail over.
- Permanent 403/410 on a URL with expiring credentials (`token`, `sig`, `signature`, `expires`, `exp`, `X-Amz-*`):
  **refresh the stream from its add-on once**.
- Permanent while starting, with another engine available: **switch engine once** (not for 404/410: the file is
  gone).
- Otherwise fail over. A mirror-health failure is recorded **only on failover**.

**Start watchdog**: fail after **20 s without buffer growth**, hard cap **60 s** (**90 s** for MPEG-TS, files of
15 GiB or more, and 4K remuxes). **Stall** during playback: first seek 500 ms past the buffered edge, then rebuild
once at the same position, then fail over.

## Failover

Next candidates (`playback/failover.json`): the failed stream's provider first, then the other providers by kind: extension sources (CloudStream, Aniyomi, mediaApi extensions), then add-on streams (web and debrid), then torrents last, each in rank order (`byKind`).
Skip streams already tried, uncached debrid, and a stream with the same `infoHash` and `fileIdx` as one already tried
from the same provider (it would fail the same way).

## Plan

Phase 1 (branches `contracts/streaming-reliability`, `flutter/streaming-core`): the fixtures, pure functions and
tests on every platform; desktop's failover rule waits for `failoverOrder` (`desktop/player-redesign`).

Phase 2, per platform:

1. **Player policy**: retry before failover, engine switch, link refresh, watchdog, stall rule, mirror health only on
   failover. iOS switches engines both ways at start; desktop recovers mid-play (errors after the first frame are
   ignored today).
2. **Timeouts**: add-ons 25 s, JS providers 30 s; the anime id lookup has its own 8 s budget before the provider timer
   starts, and when one anime id ref returns no streams the next ref is tried. Autoplay keeps "first playable +
   grace".
3. **User-Agent**: add-on calls send `Yorin/<version>`; streams without one get a browser UA; on 403/428 retry once
   with a plain UA and remember the host for the session.
4. **TorBox**: resolved links cached 15 min by hash + file, with in-flight dedupe; `NoVideo` from the pick fails over.
5. **Loopback proxies** (iOS, Flutter, desktop): pin redirects, retry one upstream request on timeout, reset or 5xx,
   pass `proxyHeaders.response` to the players.
6. **Ranking extras**: Android ranks Hi10p down (from `tenBit` + `h264`); the ranker gets the stream facts from the
   Stremio mapping on every platform.
7. **Subtitles**: filename from the URL when the add-on gives none; OpenSubtitles hash for local and debrid files.
