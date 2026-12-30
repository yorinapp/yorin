# Source resilience: how other apps handle bot checks, and what Yorin should change

Research, 2026-12-29. Read from shallow clones of each app's main branch; behaviour only, no code copied
(GPL apps especially). Paperback's app and Tachimanga have no public source; Hayase streams torrents and has
no site-check handling, so neither is in the tables.

## 1. Bot checks (Cloudflare)

| App (licence) | Detection | Solve | User sees |
| --- | --- | --- | --- |
| Mihon (Apache-2.0) | `cf-mitigated: challenge` + Cloudflare `Server` | Global interceptor: hidden WebView, 30 s, one solve per host (others wait), stops early on the interactive event, POST solved on the site root; old `cf_clearance` dropped | "Failed to bypass Cloudflare" + help link; prompts to update an outdated WebView |
| Aniyomi (Apache-2.0) | 403/503 + Cloudflare `Server` | Same hidden WebView, 30 s | Same |
| Kotatsu (GPL-3.0) | Status/body; tells *captcha* from *blocked* | Hidden WebView for 20 s, then a per-source notification ("CAPTCHA required", Solve / Disable); the visible browser closes itself on a new clearance and detects redirect loops | Per-source captcha state; background jobs report it |
| LNReader (MIT) | `cf-mitigated`, or Cloudflare 403/429/503 with a challenge `<title>` | Visible "Site check" sheet, one per origin and queued; closes when the page loads; 5 min timeout; 5 min cooldown after a dismiss or a solve that didn't help | "%{site} wants to confirm you are human…"; setting "Show site checks" |
| Aidoku (GPL-3.0) | Cloudflare 403/503 + challenge DOM ids | Invisible WKWebView; checks for a captcha at 3 s and 6 s, then shows a popup; 12 s timeout unless the popup is open; one solve per host; retries once | Popup only when needed |
| Suwatte (GPL-3.0) | Source throws a typed error | Manual, at a URL the source declares | "Resolve & Retry" card, retries on close |
| CloudStream (GPL-3.0) | Cloudflare 403/503 | Opt-in per extension; headless WebView with the WebView's own UA; cookies cached per host | Nothing |
| Shosetsu (GPL-3.0) | Mihon-style | Mihon-style, 30 s | Toast |
| IReader (Apache-2.0) | Classifies JS check / Turnstile / captcha / managed / blocked (1020) / rate-limited (1015) | Strategy chain: WebView, then an optional FlareSolverr-style service (desktop) | Settings screen for solvers |
| Seanime (GPL-3.0) | Left to extensions | Extensions get a headless Chrome API (30 s) | — |

## 2. Login, cookies, user agent

| App | Behaviour |
| --- | --- |
| Mihon/Aniyomi | WebView and OkHttp share Android's CookieManager, so logins persist; WebView menu has Clear cookies. Default UA is Chrome-on-Android with the installed WebView's major version (at least 149), editable in Advanced |
| Kotatsu | Sources can throw "auth required": a Sign in button opens a login browser. Per-source UA, per-source mirror/domain |
| Suwatte | WebView login; every cookie is offered to the source, which says when the user is signed in, and the sheet closes itself |
| Aidoku | UA read from a real WKWebView (`navigator.userAgent`); webview cookies copied to the shared store |
| LNReader | Settable UA; the clearance is tied to the UA that earned it, so the check page uses the request's UA |
| CloudStream | Never overrides the WebView UA |

## 3. Rate limits and 429s

| App | Behaviour |
| --- | --- |
| Mihon/Aniyomi | Limits the extension declares (permits per period, per host); no 429 handling of its own |
| Kotatsu | 429 → "Too many requests. Try again after %s" from `Retry-After` |
| Shosetsu | Delay between requests to each host, with jitter; obeys a 429's `Retry-After` |
| Seanime | Cooldown per host from `Retry-After`, capped |
| Aidoku | Downloads retry 429/5xx with `Retry-After` or backoff |

## 4. Errors, updates, extras

- **Empty vs error:** Mihon shows Retry, Open in WebView and Help both on errors *and* on an empty list. Its
  message tells offline from unknown host from HTTP code. Kotatsu puts a Solve, Sign in or Alternatives button
  under each kind of error. LNReader's empty chapter says "check it in WebView; if it loads there, report the plugin".
- **Updates:** Mihon checks the stores at launch and sends one notification. CloudStream updates plugins on its own
  ("Updated N plugins"). LNReader shows an update badge and has Update all.
- **Extras:** DoH (Mihon, LNReader, CloudStream: "Useful for bypassing ISP blocks"); Kotatsu's optional
  image-proxy fallback for blocked image hosts, and its alternatives search; Mihon's "WebView too old" prompt.

## Yorin today (origin/main)

- **Android (native):** Mihon's current interceptor (`cf-mitigated`, hidden, 30 s, per-host lock). `SourceHealth`
  sorts errors into kinds including Cloudflare. Mihon's empty screen and DoH. Media/anime source screen opens the
  WebView and sends its UA back on return. Novel JS plugins pass `challengePassed(host, ua)`. No 429 handling.
- **iOS:** No automatic solver, on purpose (`AppModel.swift`): challenge → error "…is showing a Cloudflare check.
  Open it in WebView to pass it." + `ChallengeNotes` diagnostics. Per-host browser UA (`WebViewUserAgents`).
  Browser mode (`WebViewBrowserTransport`) fetches from a hidden page when cookies alone fail. Retry and Open in
  WebView only on *errors*; an empty list says only "No results found". Default UA is fixed iPhone Safari. No 429 handling.
- **Desktop:** Same detection, plus novel browser mode (`yorin-novel/src/browser.rs`) that also counts 429 and
  non-Cloudflare check pages. Visible challenge window that the **user must close**. `yorin-net` has a rate limiter.
- **Flutter:** Same detection (`cloudflare.dart`), a visible solver that closes itself on a new `cf_clearance`,
  browser transport, DoH and UA setting carried from Android. Dart HTTP sends the **iPhone Safari UA on Android
  too**; the Kotlin extension host uses Mihon's interceptor with the WebView UA. JS sources have declared rate
  limits; no `Retry-After` handling.

## Changes, by priority

1. **Empty result = possible block** (all four apps). An empty first page from a source with a site offers
   Retry + Open in WebView (+ "If it works there, report the source"), as Mihon does. This is the "says no
   results but the site works" report.
2. **Silent first, then visible** (iOS, desktop, Flutter). A hidden WebView for about 10 s with the request's UA,
   and the visible sheet only if the page still shows a check (Aidoku/Kotatsu). Most checks pass on their own.
   Android already does the hidden part and should show the sheet after it, not fail.
3. **One check per origin, queued, with a cooldown** (all). One solve per host, other requests wait; a 5 min
   cooldown after a dismiss or a solve that didn't help (LNReader). This avoids sheets popping up during
   library updates.
4. **Close on clearance** (desktop). Close the challenge window when a new `cf_clearance` appears, as Flutter and
   iOS do, and catch redirect loops (Kotatsu's three page loads without a clearance).
5. **429 handling** (all). Parse `Retry-After`, cool the host down (capped), retry downloads once, and show "Too many
   requests, try again in N s" instead of an HTTP code.
6. **Platform-true default UA** (Flutter on Android, iOS). Chrome-on-Android with the WebView's major version on
   Android, and the real WKWebView UA on iOS, so client and WebView match before any check.
7. **Background check state** (Android, Flutter, then iOS). Record "check needed" per source when a background
   update hits one; one quiet notification or a badge per source, with Solve / Mute (Kotatsu), not a failed update.
8. **Blocked ≠ check** (all, in the message). iOS, desktop and Flutter already spot Cloudflare's 1020 block page
   and Android just shows "HTTP 403". All four should say "This site blocks the app's network (try DoH or
   another network)" and not offer a check that can't be passed.

Later: WebView-too-old prompt (Android, Flutter-Android); an opt-in image-proxy fallback; an optional local
solver service on desktop (IReader-style), off by default.
