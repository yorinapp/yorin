# Yorin Web. The build context is the repository root (`Dockerfile.dockerignore` keeps it small).

FROM node:24-bookworm-slim AS web
WORKDIR /src/apps/web-app
COPY apps/web-app/package.json apps/web-app/pnpm-lock.yaml ./
RUN corepack enable && CI=true pnpm install --frozen-lockfile
# The design system, app styles, fonts and icon are the desktop app's (scripts/assets.mjs).
COPY apps/desktop/src/app.css /src/apps/desktop/src/app.css
COPY apps/desktop/src/lib/ds /src/apps/desktop/src/lib/ds
COPY apps/desktop/static/favicon.svg /src/apps/desktop/static/favicon.svg
COPY apps/desktop/static/fonts /src/apps/desktop/static/fonts
COPY apps/web-app ./
RUN pnpm build

FROM rust:1-bookworm AS server
WORKDIR /src/apps/desktop
COPY apps/desktop/Cargo.toml apps/desktop/Cargo.lock ./
COPY apps/desktop/crates crates
# The media runtime embeds its source shims.
COPY contracts/source-shims /src/contracts/source-shims
COPY shared/novel-runtime/dist /src/shared/novel-runtime/dist
# The Tauri app isn't part of this image.
RUN sed -i 's|^members = .*|members = ["crates/*"]|' Cargo.toml \
  && CARGO_BUILD_JOBS=4 cargo build --profile web -p yorin-web

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --system --uid 10001 yorin \
  && mkdir /data && chown yorin /data
COPY --from=server /src/apps/desktop/target/web/yorin-web /usr/local/bin/yorin-web
COPY --from=web /src/apps/web-app/build /app/web
ENV YORIN_DATA=/data YORIN_WEB_DIR=/app/web YORIN_WEB_PORT=5180
USER yorin
VOLUME /data
EXPOSE 5180
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s CMD curl -fsS "http://127.0.0.1:${YORIN_WEB_PORT}/health" || exit 1
CMD ["yorin-web"]
