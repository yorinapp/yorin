#!/usr/bin/env bash
# Extensions on this iPhone (docs/ios-on-device-extensions.md) in a Flutter dev build: links the Java VM into Runner
# the way tools/ios-dev-device.sh does for the native Yorin Dev, from the settings tools/ios-runtime/dev-build-settings.sh
# prints for the device and the Simulator. They go into ios/Flutter/YorinRuntime.generated.xcconfig (git-ignored),
# which Flutter/YorinRuntime.xcconfig includes, so `flutter run`, `flutter build ios` and Xcode all pick them up.
#
#   tool/ios-runtime-dev.sh              link the VM and bundle its files (Runner.app/lib, Runner.app/extension-host)
#   tool/ios-runtime-dev.sh --download   link the VM only; the app downloads the files (tools/ios-runtime/package.sh)
#   tool/ios-runtime-dev.sh --off        back to a build without the runtime (removes the generated file)
#
# Prints nothing to link, and writes no file, when the runtime isn't prepared (tools/ios-runtime/README.md).
# Then build as usual, e.g. `flutter run -d <simulator>` or, for a device, `flutter run -d <udid>`.
set -euo pipefail
app="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(git -C "$app" rev-parse --show-toplevel)"
out="$app/ios/Flutter/YorinRuntime.generated.xcconfig"
mode="${1:-}"

if [ "$mode" = "--off" ]; then
  rm -f "$out"
  echo "The Flutter iOS build no longer links the extension runtime." >&2
  exit 0
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
{
  echo "// Written by tool/ios-runtime-dev.sh from tools/ios-runtime/dev-build-settings.sh. Not committed."
  # xcconfig reads // as a comment: values write it as $(SLASH)$(SLASH).
  echo "SLASH = /"
} > "$tmp"
found=0
for target in simulator device; do
  case "$target" in
    simulator) sdk="iphonesimulator*" ;;
    device) sdk="iphoneos*" ;;
  esac
  while IFS= read -r setting; do
    [ -n "$setting" ] || continue
    name="${setting%%=*}"
    value="${setting#*=}"
    value="${value//\/\//\$(SLASH)\$(SLASH)}"
    case "$name" in
      # Not per SDK: the same key for both, and build-wide switches.
      YORIN_RUNTIME_PUBLIC_KEY | ENABLE_USER_SCRIPT_SANDBOXING | ENABLE_DEBUG_DYLIB)
        grep -q "^$name = " "$tmp" || echo "$name = $value" >> "$tmp" ;;
      # The runtime is arm64 only: an x86_64 Simulator slice (flutter build ios --simulator builds both) compiles
      # YorinJVM.m empty and links nothing, so it reports the runtime as not in the build.
      # The bundle step is a script, which sees no per-arch value.
      YORIN_JVM_RUNTIME) echo "$name[sdk=$sdk] = $value" >> "$tmp" ;;
      *) echo "$name[sdk=$sdk][arch=arm64] = $value" >> "$tmp" ;;
    esac
    found=1
  done < <("$repo/tools/ios-runtime/dev-build-settings.sh" "$target" ${mode:+"$mode"})
done

if [ "$found" = 0 ]; then
  echo "The extension runtime isn't prepared (tools/ios-runtime/README.md); the build stays without it." >&2
  rm -f "$out"
  exit 0
fi
# Where the app downloads the runtime from (package.sh's runtime.json: a file:// URL in the Simulator, or a LAN
# http address), when given: YORIN_RUNTIME_MANIFEST_URL=<url> tool/ios-runtime-dev.sh --download
if [ -n "${YORIN_RUNTIME_MANIFEST_URL:-}" ]; then
  echo "YORIN_RUNTIME_MANIFEST_URL = ${YORIN_RUNTIME_MANIFEST_URL//\/\//\$(SLASH)\$(SLASH)}" >> "$tmp"
fi
mv "$tmp" "$out"
trap - EXIT
echo "The Flutter iOS build now links the extension runtime (ios/Flutter/YorinRuntime.generated.xcconfig)." >&2
