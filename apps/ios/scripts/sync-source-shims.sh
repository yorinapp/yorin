#!/usr/bin/env bash
# Copies contracts/source-shims/{common,paperback,mana,suwatte,seanime,ireader}/*.js and shims.sha256 into
# SourceShims' resources, after checking them against shims.sha256. Run after changing a shim, then commit the copies.
# SourceShimFixtureTests fails when a copy differs from its pin.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
src="$here/../../contracts/source-shims"
dest="$here/Packages/MangaKit/Sources/SourceShims/Resources"

(cd "$src" && shasum -a 256 -c shims.sha256 >/dev/null)
mkdir -p "$dest"
for path in common/shim-base.js common/manga-base.js paperback/paperback-shim.js mana/mana-shim.js \
    suwatte/suwatte-shim.js seanime/seanime-shim.js seanime/ts-strip.js ireader/ireader-shim.js; do
    cp "$src/$path" "$dest/$(basename "$path")"
done
cp "$src/shims.sha256" "$dest/shims.sha256"
echo "Copied source shims"
