#!/usr/bin/env bash
# Packages the extension runtime as the signed download the app fetches (docs/ios-on-device-extensions.md):
# one zip per target with home/ (java.home) and jars/ (the extension host), a manifest with each zip's size and
# SHA-256, and runtime.json, that manifest signed with Ed25519 (sign-manifest.swift).
#
#   package.sh <version> <output folder> [key file]
#
# Reads $YORIN_IOS_RUNTIME_DIR/<target>/{home,jars} (dev-build-settings.sh lists them). The key file defaults to
# $YORIN_IOS_RUNTIME_DIR/dev-signing.key, made on first use: a development key, whose public half
# dev-build-settings.sh passes to Simulator and Yorin Dev builds. A release signs with the release key instead.
# Serve the output folder (or point the app at file://<output>/runtime.json in the Simulator) and set
# YORIN_RUNTIME_MANIFEST_URL, or the manga.localExtensions.runtimeURL default, to runtime.json.
set -euo pipefail
version="${1:?version}"; out="${2:?output folder}"
root="${YORIN_IOS_RUNTIME_DIR:-$HOME/Library/Caches/yorin-ios-runtime}"
key="${3:-$root/dev-signing.key}"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$out"; out="$(cd "$out" && pwd)"
if [ ! -f "$key" ]; then
  swift "$here/sign-manifest.swift" --new-key "$key" > "$root/dev-signing.pub"
fi
entries=""
for target in device simulator; do
  [ -d "$root/$target/home" ] && [ -d "$root/$target/jars" ] || continue
  zip="runtime-$version-$target.zip"
  rm -f "$out/$zip"
  # Deflated, no extra attributes; the app's unzip (SourceRuntime ZipArchive) reads stored and deflated entries.
  (cd "$root/$target" && zip -q -r -X -9 "$out/$zip" home jars)
  size=$(stat -f %z "$out/$zip")
  sha=$(shasum -a 256 "$out/$zip" | cut -d' ' -f1)
  installed=$(( $(du -sk "$root/$target/home" "$root/$target/jars" | awk '{s+=$1} END {print s}') * 1024 ))
  entries="$entries${entries:+,}\"$target\":{\"url\":\"$zip\",\"size\":$size,\"sha256\":\"$sha\",\"installedSize\":$installed}"
  echo "$target: $zip $(( size / 1000000 )) MB"
done
[ -n "$entries" ] || { echo "No runtime in $root" >&2; exit 1; }
printf '{"format":1,"version":"%s","archives":{%s}}' "$version" "$entries" > "$out/manifest.json"
swift "$here/sign-manifest.swift" "$key" "$out/manifest.json" "$out/runtime.json"
echo "Signed: $out/runtime.json"
