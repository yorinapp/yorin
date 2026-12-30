#!/bin/bash
# Builds llama.xcframework for the Flutter app's iOS build from the pinned official llama.cpp source
# (tool/llama-version.env) with llama.cpp's own build-xcframework.sh, and copies it to ios/Frameworks, where the
# podspec vendors it. The official release zip has no simulator slice, so the app builds both slices from source.
# Run it before `pod install` / `flutter build ios`:
#
#   tool/build-ios.sh            # device and simulator slices
#
# Needs: Xcode and CMake 3.28+ (Homebrew's is found in /opt/homebrew/bin). YORIN_LLAMA_SRC: an unpacked source
# tree of the same tag instead of the download.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=llama-version.env
source "$here/tool/llama-version.env"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
command -v cmake >/dev/null || { echo "cmake not found (brew install cmake)" >&2; exit 1; }

work="$here/build/llama-$YORIN_LLAMA_TAG"
mkdir -p "$work"
if [ -n "${YORIN_LLAMA_SRC:-}" ]; then
  src="$YORIN_LLAMA_SRC"
else
  tarball="$work/$YORIN_LLAMA_TAG.tar.gz"
  if [ ! -f "$tarball" ]; then
    curl -fL --retry 3 -o "$tarball.part" "https://github.com/ggml-org/llama.cpp/archive/refs/tags/$YORIN_LLAMA_TAG.tar.gz"
    mv "$tarball.part" "$tarball"
  fi
  echo "$YORIN_LLAMA_SHA256  $tarball" | shasum -a 256 -c - >/dev/null || {
    echo "llama.cpp $YORIN_LLAMA_TAG: sha256 mismatch" >&2; rm -f "$tarball"; exit 1; }
  src="$work/llama.cpp-$YORIN_LLAMA_TAG"
  [ -d "$src" ] || tar -xzf "$tarball" -C "$work"
fi

(cd "$src" && ./build-xcframework.sh ios-sim ios-device)
rm -rf "$here/ios/Frameworks/llama.xcframework"
mkdir -p "$here/ios/Frameworks"
cp -R "$src/build-apple/llama.xcframework" "$here/ios/Frameworks/"
echo "$YORIN_LLAMA_TAG" > "$here/ios/Frameworks/llama.version"
echo "$here/ios/Frameworks/llama.xcframework"
