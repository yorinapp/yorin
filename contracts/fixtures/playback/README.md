# Playback fixtures

Rules: `docs/streaming-reliability.md` ("Playback errors", "Failover"). Pure functions only; phase 2 wires them into
the players.

| File | What | Readers |
| --- | --- | --- |
| `error-policy.json` | `classify` (permanent or transient), `expiringCredentials`, `decide` (retry, rebuild, switchEngine, refreshLink, failover), `watchdog` (start cap and verdict), `stall` | iOS `PlaybackPolicy`, Android `PlaybackPolicy`, desktop `yorin_media_core::playback` |
| `failover.json` | The streams failover tries next after one fails; `byKind`: other providers go extensions, then add-ons, then torrents | iOS `FailoverCandidates`, Android `FailoverCandidates`; desktop `failoverOrder` in phase 2 |

`decide` inputs: `kind` (`network`, `timeout`, `reset`, `http`, `decoder`, `unsupported`), `status` (HTTP, or null),
`phase` (`starting`, `playing`), `retriesUsed` (transient retries already made for this stream),
`engineSwitchAvailable`, `urlHasExpiringCredentials`, `linkRefreshed` (the link was refreshed once already).
`delayMs` is 1500 for `retry` and `rebuild`, else 0.
