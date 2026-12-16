# Yorin Server fixtures

Golden cases for the client side of Yorin Server (`docs/yorin-server.md`, "Logic"): how an app reads what the user
scanned, pasted or typed, what it makes of `GET /yorin.json`, which URLs and ids it builds from `{ baseUrl, token }`,
what state a connection check ends in, and whether a pasted repository link is one for the server. This folder is a
contract: iOS, Android (phone and TV) and desktop must all pass every file here, and a change to a rule changes the
fixture first (skill `yorin:contract-change`). Old answers keep their meaning; add cases and fields, never repurpose
one.

Each file has `rules` (the prose rules, the source of truth when a case seems to say otherwise) and cases
`{ name, ..., expect }`. Int64 ids are decimal strings, since they exceed 2^53. All data is synthetic: `10.0.0.x`
and `fd00::` addresses, `example.org` hosts, made-up tokens and server ids. Never put a real server, token or
repository here.

## Readers

| Platform | Code | Test |
| --- | --- | --- |
| Android (phone and TV) | `apps/android/app/src/main/java/mihon/feature/yorinserver/YorinServerRules.kt` | `apps/android/app/src/test/java/mihon/feature/yorinserver/YorinServerFixturesTest.kt` (`./gradlew :app:testDebugUnitTest --tests 'mihon.feature.yorinserver.*'` in `apps/android`; the folder is a Gradle test input) |
| iOS | `apps/ios/Packages/MangaKit/Sources/SourceRuntime/YorinServer/YorinServerRules.swift` | `apps/ios/Packages/MangaKit/Tests/SourceRuntimeTests/YorinServerFixturesTests.swift` (`swift test --package-path apps/ios/Packages/MangaKit --filter YorinServer`) |
| Desktop | not yet: its own step adds the reader and a Rust test in `apps/desktop` | |

## The server side

The shapes come from the server (`yorin-server`, `server/src/main/kotlin/app/yorin/server/`): `GET /yorin.json`
answers without a token with `serverId` (a UUID the server keeps), `name`, `version`, `apiVersion` (1) and `engines`
(`id`, `status`; CloudStream adds `extensions` and `error`, Suwayomi adds `version`, `downloadBytes` and `error`).
Everything else is under `/<token>/`, and a wrong token is a plain 404: Bridge v1 (`status`, `repos`, `addons`), each
CloudStream extension's Stremio add-on at `x/<internalName>/manifest.json`, Suwayomi at `suwayomi/...` (503 while it
isn't running) and the Mihon extension host at `POST mihon/call` (503 without it). The token is 32 random bytes as
43 URL-safe base64 characters.

The QR link `yorin://server?url=<base>&token=<token>&id=<serverId>` is defined here; the server itself hands out
no link. The desktop host builds it (`docs/yorin-server.md`, "Plan" 4).

## `pairing.json`: what the user scanned, pasted or typed

- `cases`: `{ name, input, expect }`. `expect` is `{ baseUrl, token, remoteId, serverIdKey, serverId }` or
  `{ error }`, with `error` one of `errors`. `token` null means the address is known and the access key is typed
  next; `remoteId` is the server's own `serverId` from the QR link, to check against `yorin.json`.
- `tokens`: `{ name, input, expect }` for the typed access key: the trimmed token, or null when it isn't one.

`serverId` is the client's id for the server record, `md5("yorin/<baseUrl>")` by the Suwayomi and Stremio rule
(first 8 bytes big-endian, sign bit cleared), as the plan's "Logic" says; it is not the server's own UUID.

## `server-info.json`: reading `yorin.json`

`supportedApiVersion` is the Bridge apiVersion the clients speak. Cases `{ name, body, expect }`; `body` is the text
answered with 200. `expect.state` is `ok`, `updateYorin` (show "update Yorin") or `invalid` (not a Yorin server).
For `ok`, `engines` lists each known engine `{ id, status, usable, extensions, version, downloadBytes, error,
messageKey }` in the fixed order mihon, suwayomi, cloudstream, and `engineLabels` is the "Mihon, CloudStream" line
of the found-on-network row (boards `ys-iPhoneConnect`, `ys-AndroidConnect`, `ys-TvConnect`). Unknown engines,
statuses and fields are ignored or read as `unknown`, so a newer server with more engines still connects.

## `urls.json`: URLs and ids from `{ baseUrl, token }`

Cases `{ name, baseUrl, token, internalNames, expect }`: the `yorin.json` URL, the Bridge v1 URLs, the Suwayomi base
the existing Suwayomi client is given, the Mihon call URL, and per CloudStream extension its Stremio manifest URL
and managed add-on key `yorin-server://<serverId>/<internalName>`. Covers trailing slashes, IPv6, https without a
port, and names that need percent-encoding. The token is never part of an id: `serverId`, add-on keys and
`suwayomiServerId` (the Suwayomi record's id, from the token-free `<baseUrl>/suwayomi`) stay the same when the user
resets the token, so library titles keep their sources.

## `connection.json`: the state a check ends in

`probes` names the one request sent under the token to check it, per engine; `states` lists the states. Cases
`{ name, saved: { remoteId, hasToken }, info, probe, expect }`, where `info` and `probe` are `{ unreachable: true }`
or `{ status, body }` (`probe` null when none is sent). `expect` is `{ state, messageKey, paused, probeEngine,
readyEngines }`: reachable and right -> `connected`; no answer -> `unreachable`; a wrong token (404) ->
`wrongToken`; an engine off (503) -> `engineOff`; plus `notYorinServer`, `updateYorin`, `differentServer`,
`needsToken`, `starting` and `serverError`. `messageKey` is `yorinServer.state.<state>`; each platform maps it to
its own string. `paused` is the plan's offline rule: the server's sources and add-ons stay and show as Paused.

## `repo-links.json`: a pasted Mihon or CloudStream repository

With a Yorin server connected, a pasted repository link is added to the server. `links`: `{ name, input, expect:
{ kind, repoUrl } }` from the text alone (`cloudstream`, `mihon`, `needsBody` or `none`). `bodies`: `{ name, url,
body, pluginList, expect }` once the address was read (`mihon`, `cloudstream`, `needsPluginList` with
`pluginListUrl`, or `none`). A CloudStream `repo.json` has the same shape as a SkyStream one, so its first plugin list
decides; SkyStream repositories stay with Nuvio on the device.
