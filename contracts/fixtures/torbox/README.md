# TorBox fixtures

Recorded TorBox API answers (`*.json` beside `expected.json`) and what each platform must read from them
(`expected.json`, `docs/TORBOX.md`). `pick.json` is the file pick on its own (`docs/streaming-reliability.md`, "TorBox
file pick"): the torrent lists are inline, `fileId` null means no file (the caller fails over).

Readers: iOS `TorBoxTests`, Android `TorBoxFixturesTest`, desktop `crates/yorin-torbox/tests/fixtures.rs`, Flutter
`test/features/media_providers/torbox`.
