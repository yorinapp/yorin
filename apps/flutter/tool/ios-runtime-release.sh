#!/usr/bin/env bash
# The extension runtime in a Flutter iPhone RELEASE build, as the native app's release does (apps/ios/scripts/
# build-ipas.sh): the Java VM's static libraries are linked into Runner (java.home and the host jars are the signed
# in-app download, so nothing is bundled), and the download's address and public key are the ones apps/ios/project.yml
# sets. Run it before `flutter build ipa` / `flutter build ios --release`:
#
#   tool/ios-runtime-release.sh            fetch the libraries (tools/ios-runtime/fetch.sh device), write the settings
#   tool/ios-runtime-release.sh --no-fetch use the libraries already in $YORIN_IOS_RUNTIME_DIR
#
# Writes ios/Flutter/YorinRuntime.generated.xcconfig (git-ignored), which Flutter/YorinRuntime.xcconfig includes, and
# FAILS when the runtime can't be linked: a release without it would silently lose "Extensions on this iPhone" for
# everybody who updates from the native app. The release workflow calls this (docs: apps/flutter/README.md).
set -euo pipefail
app="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(git -C "$app" rev-parse --show-toplevel)"
project="$repo/apps/ios/project.yml"

if [ "${1:-}" != "--no-fetch" ]; then
  "$repo/tools/ios-runtime/fetch.sh" device
fi

url="$(sed -nE 's/^ *YORIN_RUNTIME_MANIFEST_URL: *(.*[^ ]) *$/\1/p' "$project" | head -1)"
key="$(sed -nE 's/^ *YORIN_RUNTIME_PUBLIC_KEY: *(.*[^ ]) *$/\1/p' "$project" | head -1)"
if [ -z "$url" ] || [ -z "$key" ]; then
  echo "tool/ios-runtime-release.sh: YORIN_RUNTIME_MANIFEST_URL or YORIN_RUNTIME_PUBLIC_KEY missing in apps/ios/project.yml" >&2
  exit 1
fi

# --release: the VM only (no development signing key, no bundled files), like build-ipas.sh's `device --release`.
YORIN_RUNTIME_MANIFEST_URL="$url" "$app/tool/ios-runtime-dev.sh" --release
out="$app/ios/Flutter/YorinRuntime.generated.xcconfig"
if [ ! -f "$out" ] || ! grep -q '^YORIN_JVM_LDFLAGS\[sdk=iphoneos' "$out"; then
  echo "tool/ios-runtime-release.sh: the extension runtime is not prepared (tools/ios-runtime/README.md); refusing to build a release without it" >&2
  rm -f "$out"
  exit 1
fi
echo "YORIN_RUNTIME_PUBLIC_KEY = $key" >> "$out"
grep -q '^YORIN_RUNTIME_MANIFEST_URL' "$out" || { echo "tool/ios-runtime-release.sh: manifest URL not written" >&2; rm -f "$out"; exit 1; }
echo "Release build will link the extension runtime (download: $url)." >&2
