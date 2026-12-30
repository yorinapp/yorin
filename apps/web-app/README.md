# Yorin Web

Watch anime from Yorin media sources (mediaApi 1, the desktop app's) in a browser, self-hosted. Watching only: no
library, accounts, sync or manga. Sources are your choice: the app ships none.

- **Server:** `apps/desktop/crates/yorin-web` (axum) over the desktop's media runtime, ranker and header proxy. The
  browser only ever talks to it: playlists, segments, keys, subtitles and covers go through `/proxy`, and only links
  the server signed are served.
- **Web app:** this folder (SvelteKit, static), with the desktop design system copied in by `scripts/assets.mjs`.

## Run it locally

```sh
cd apps/web-app && pnpm install && pnpm build
cd ../desktop && CARGO_BUILD_JOBS=4 cargo build -p yorin-web
cd ../web-app && YORIN_WEB_DIR=build ../desktop/target/debug/yorin-web
```

Open http://localhost:5180, go to **Sources**, paste a repository link and install what you want. For UI work,
`pnpm dev` serves on http://localhost:5181 and sends `/api` and `/proxy` to the running server.

Checks: `pnpm check`, and `cargo test -p yorin-web` / `cargo clippy -p yorin-web --all-targets` in `apps/desktop`.

## Settings

| Variable | Default | |
| --- | --- | --- |
| `YORIN_WEB_PASSWORD` | unset | The one password. Unset: no sign-in, and the server listens on localhost only. |
| `YORIN_DATA` | `./data` | Repositories, installed sources, their settings and the session key. |
| `YORIN_WEB_PORT` | `5180` | |
| `YORIN_WEB_DIR` | `./web` | The built web app. |

`GET /health` answers `ok`. Put it behind HTTPS: the password and the session cookie must not travel in the clear.
There is one password and no accounts, so anyone who has it can add repositories, whose scripts run on the server
(in a JavaScript sandbox that can only make web requests to public addresses). Share it accordingly.

## Deploy on Coolify

1. New resource, **Docker Compose**, from this repository (a private repository needs Coolify's GitHub app or a
   deploy key).
2. Base directory `/apps/web-app`, compose file `/docker-compose.yml`.
3. Set the environment variable `YORIN_WEB_PASSWORD`.
4. Give the `yorin-web` service your domain, on port 5180 (`https://watch.example.com:5180`).
5. Deploy. The first build compiles the server and takes several minutes. The data stays in the `yorin-web-data`
   volume.

Without Coolify: `YORIN_WEB_PASSWORD=… docker compose -f apps/web-app/docker-compose.yml up --build`, after
publishing the port in the compose file.

A source host that blocks your server's address (data centres are often challenged) shows as that source's error;
there is no browser window on the server to pass a check.
