#!/usr/bin/env bash
# Retakes the native reference set: builds this driver (never the app), sets the "Yorin Test" simulator up through
# tool/screenshot_ios.sh, and runs the scenarios in light and dark. The plain native app must already be installed
# (apps/ios: xcodegen generate; xcodebuild build -scheme Yorin -configuration Debug for the simulator; simctl install).
#   run.sh [light|dark|both] [-only-testing:Shots/ReferenceShots/test1Manga ...]
# SHOT_DUMP=<folder> also writes each screen's accessibility tree there.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../../tool/screenshot_ios.sh"
out="$here/../ios"
which="${1:-both}"; shift || true
if [ -z "${YORIN_IN_SLOT:-}" ]; then
  slot="$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)/yorin-build-slot"
  [ -x "$slot" ] && exec env YORIN_IN_SLOT=1 "$slot" ios bash "$0" "$which" "$@"
fi
cd "$here"
command -v xcodegen >/dev/null && xcodegen generate >/dev/null || /opt/homebrew/bin/xcodegen generate >/dev/null
for appearance in light dark; do
  [ "$which" = both ] || [ "$which" = "$appearance" ] || continue
  udid="$("$tool" setup "$appearance" >/dev/null; xcrun simctl list devices | sed -n 's/.*Yorin Test (\([0-9A-F-]*\)).*/\1/p' | head -1)"
  TEST_RUNNER_SHOT_DIR="$out" TEST_RUNNER_SHOT_SUFFIX="$appearance" TEST_RUNNER_SHOT_DUMP="${SHOT_DUMP:-}" \
    xcodebuild test -project YorinShots.xcodeproj -scheme Shots -destination "platform=iOS Simulator,id=$udid" \
      "$@" 2>&1 | grep -E 'Test Case|error:|\*\* TEST' || true
done
