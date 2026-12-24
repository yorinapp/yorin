#!/bin/bash
# Provides llama.cpp (the on-device AI models' runtime, docs/translation-engine.md) as Vendor/llama.xcframework.
#
# It is built from the official ggml-org/llama.cpp source at the pinned tag with the project's own
# build-xcframework.sh (iOS device + iOS simulator slices, Metal on), because the official release asset has no
# simulator slice. The result is cached in ~/Library/Caches/yorin-llama-cpp/<tag> and copied into the git-ignored
# Vendor/. Needs cmake and Xcode. Runs before `xcodegen generate` (project.yml preGenCommand); the first run takes a
# few minutes, later runs only copy.
set -euo pipefail

# llama.cpp release tag, pinned. Mirror it in docs/translation-engine.md when changing.
TAG="b13568"

root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$HOME/Library/Caches/yorin-llama-cpp/$TAG"
out="$root/Vendor/llama.xcframework"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if [ ! -d "$cache/llama.xcframework" ]; then
  command -v cmake >/dev/null || { echo "llama-cpp: cmake is needed (brew install cmake)" >&2; exit 1; }
  mkdir -p "$cache"
  work="$(mktemp -d "${TMPDIR:-/tmp}/llama-cpp.XXXXXX")"
  trap 'rm -rf "$work"' EXIT
  echo "llama-cpp: building $TAG from source (first run only)" >&2
  git clone --quiet --depth 1 --branch "$TAG" https://github.com/ggml-org/llama.cpp "$work/src"
  (cd "$work/src" && ./build-xcframework.sh ios-sim ios-device >"$work/build.log" 2>&1) || {
    tail -30 "$work/build.log" >&2
    exit 1
  }
  rm -rf "$cache/llama.xcframework"
  cp -R "$work/src/build-apple/llama.xcframework" "$cache/llama.xcframework"
fi

mkdir -p "$root/Vendor"
rm -rf "$out"
cp -R "$cache/llama.xcframework" "$out"
echo "llama-cpp: $TAG ready" >&2
