# Source resilience: bot checks, blocks, rate limits, empty lists

The pure rules behind `docs/research/source-resilience.md` ("Changes, by priority" 1, 2, 3, 5 and 8). iOS,
Android, desktop and Flutter implement them the same way and run these files. Hosts are invented
(`example.org`, `example.net`); never put a real site here. `reference.mjs` is a plain reference implementation
that every case passes: `node contracts/fixtures/sources/resilience/reference.mjs`.

| File | Pins |
| --- | --- |
| `timings.json` | the numbers below; read them, do not copy them |
| `classify-cases.json` | `classify(response) -> outcome` |
| `solved-cases.json` | `challengeSolved(cookies, url, before?, now) -> bool` |
| `gate-cases.json` | the per-host challenge gate, as timed event sequences |
| `rate-limit-cases.json` | the per-host rate-limit pause, as timed event sequences |
| `empty-cases.json` | `listState(page, itemCount, hasSite)` |

Timings: `hiddenAttemptSeconds` 10, `dismissCooldownSeconds` 300, `defaultRetryAfterSeconds` 30,
`minRetryAfterSeconds` 1, `maxRetryAfterSeconds` 300, `downloadRetriesAfterPause` 1, `bodySniffBytes` 16384.

## 1. `classify`

Input `{status, headers, body}` (+ the clock `now` for an HTTP-date). Header names and the values compared below
ignore case; `body` is the first `bodySniffBytes` of the body, lower-cased for matching. Output `{kind}`, one of
`ok`, `challenge`, `blocked`, `rateLimited` (with `retryAfterSeconds`), `httpError` (with `status`). First match wins:

1. 100–399 → `ok` (check words inside a normal page mean nothing).
2. 403, 429 or 503 with `cf-mitigated: challenge` → `challenge`.
3. 520–527 (Cloudflare's origin errors: the site is down) → `httpError`, whatever the body says: their pages carry
   `cf-error-details` too.
4. Any other status ≥ 400 whose body is a **block page** → `blocked`. A block page has a block mark
   (`sorry, you have been blocked`, `you are unable to access`, `cf-error-details`, `error code: 1020`,
   `access denied | `) and no check mark. No check is offered for it.
5. 403, 429 or 503 whose body has a **check mark** (`just a moment`, `cf-chl`, `challenge-platform`, `turnstile`)
   → `challenge`.
6. 403 or 503 from a Cloudflare `server` (value contains `cloudflare`) with a `text/html` content type →
   `challenge`. Not for 429 and not for JSON.
7. 429, or 503 with a `Retry-After` header (any value) → `rateLimited`.
8. Otherwise → `httpError`.

Rules 2, 4 and 5 are the same marks as `contracts/fixtures/novels/cloudflare` (its `none` is `httpError` or `rateLimited` here).

`retryAfterSeconds`: `Retry-After` trimmed is either digits only (seconds) or an IMF-fixdate HTTP-date
(`Wed, 30 Dec 2026 10:01:30 GMT`; seconds from `now`, rounded up). Missing or anything else (fractions, negative
numbers, words) → 30. Then clamp to 1…300.

## 2. `challengeSolved`

True when some cookie has the exact name `cf_clearance`, a non-empty value that differs from `before` (the
clearance the app held for the host when the check began; absent = none), is not expired (`expires`, Unix
seconds, must be later than `now`; absent = session cookie, fine), and its domain covers the URL's host: with a
leading dot removed, the domain equals the host or the host ends with `.` + domain (case-insensitive; port and
path ignored). A subdomain's cookie does not cover its parent.

## 3. The challenge gate (one per host)

State per host: `idle`, `hidden` (a hidden WebView is trying, since `startedAt`), `visible` (the sheet is shown),
`cooldown` (until a time). A queue of waiting request ids. Before each event, a cooldown whose time has come
(`t >= until`) turns back to `idle`. Events and answers:

| Event | idle | hidden / visible | cooldown |
| --- | --- | --- | --- |
| `request {id}` | `send` | `wait` (queued) | `fail`, `challengeDismissed` |
| `challenge {id}` (an answer classified `challenge`) | `startHidden` (queued; phase `hidden`) | `wait` (queued) | `fail`, `challengeDismissed` |
| `challenge {id, retried: true}` (it was retried after a clearance and met the check again) | queue it, then as `unsolved` | same | `fail`, `challengeDismissed` |
| `tick` | `none` | `showSheet` once, when `hidden` and `t - startedAt >= 10`; else `none` | `none` |
| `cleared` (`challengeSolved` became true, from the hidden or visible WebView or the user's own WebView) | `retry {ids: []}` | `retry {ids}` (queue in order), → `idle` | `retry {ids: []}`, cooldown cleared → `idle` |
| `dismissed` (the user closed the sheet) / `unsolved` (the sheet closed or timed out still on a check) | `none` | in `visible`: `failQueued {ids, error: challengeDismissed, cooldownUntil: t + 300}`, → `cooldown`; in `hidden`: `none` | `none` |

For a retried challenge the cooldown applies whatever the phase was. Retried ids go out again as new requests.
The hidden WebView uses the request's User-Agent; the sheet shows only after the 10 s (rule 2 of the research).
Desktop never opens the sheet on its own (its windows popped up over whatever the user was doing): when the hidden
attempt fails it goes `showSheet` → `unsolved` at once, so the request fails with `challengeDismissed`, the host
cools down, and the screen's Open check banner opens the window when the user asks.

## 4. Rate-limit pause (one per host)

`pausedUntil` per host. `request {id, kind}` with `kind` `browse` or `download`: no pause or `t >= pausedUntil`
→ `send`; paused: a download → `waitUntil {until}` (it is then sent as attempt 1), browsing → the rate-limit fail.
`response {id, kind, attempt, status, headers}` is classified (rules 1–8 above, body ignored); not
`rateLimited` → `done`. `rateLimited` → `pausedUntil = max(pausedUntil, t + retryAfterSeconds)`, then a download
with `attempt <= 1` → `retryAt {at: pausedUntil}`, everything else → the rate-limit fail.

The rate-limit fail is `{action: fail, error: rateLimited, pausedUntil, message: {key: source.error.rateLimited,
seconds: ceil(pausedUntil - t)}}`.

## 5. Empty lists

For browse, search and latest when the load did not throw: `itemCount > 0` → `results`; empty on `page > 1` →
`endOfList`; empty first page of a source with a web address (`hasSite`) → `emptyFirstPage` with actions
`retry`, `openInWebView` and hint `source.empty.checkInWebView`; without one → `empty` with `retry`. These are
states shown in place of the list, not errors.

## Text keys

Each app maps the keys to its own strings; English:

| Key | Text |
| --- | --- |
| `source.error.rateLimited` | Too many requests. Try again in {seconds} s. |
| `source.error.challengeDismissed` | {site} wants a site check. Open it in WebView to continue. |
| `source.error.blocked` | {site} blocks the app's network. Try DoH or another network. |
| `source.empty.checkInWebView` | No results. Check the site in WebView; if it works there, report the source. |
