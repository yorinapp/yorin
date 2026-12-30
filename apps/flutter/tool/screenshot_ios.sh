#!/usr/bin/env bash
# iPhone screenshots on the shared "Yorin Test" simulator, set up exactly like the native reference set in
# apps/flutter/design-reference/ios (iPhone 17 Pro, iOS 27 runtime, native resolution, status bar 9:41 with full
# battery and signal, light or dark appearance), so the Flutter app can be captured the same way and compared.
#
#   tool/screenshot_ios.sh capture <App.app|bundle-id> <name> [light|dark] [-- launch arguments...]
#       boots and sets up the simulator, installs the .app (when a path is given), launches it with the arguments,
#       waits SHOT_WAIT seconds (default 6) and writes <SHOT_DIR>/<name>-<appearance>.png
#   tool/screenshot_ios.sh setup [light|dark]     boot (create if missing), appearance, status bar
#   tool/screenshot_ios.sh install <App.app>
#   tool/screenshot_ios.sh launch <bundle-id> [launch arguments...]   (terminates a running copy first)
#   tool/screenshot_ios.sh shot <name> [light|dark]                   the screen as it is now
#   tool/screenshot_ios.sh shutdown                                   clears the status bar and shuts the simulator down
#
# SHOT_DIR defaults to apps/flutter/design-reference/flutter-ios. Every simctl call runs through the repo's build
# slot (ios lane), as the house rules require; set YORIN_IN_SLOT=1 if the caller already holds it.
# Example (Flutter debug build for the simulator):
#   flutter build ios --simulator --debug
#   tool/screenshot_ios.sh capture build/ios/iphonesimulator/Runner.app library light
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
flutter_dir="$(cd "$here/.." && pwd)"
SIM_NAME="${SIM_NAME:-Yorin Test}"
SIM_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
SHOT_DIR="${SHOT_DIR:-$flutter_dir/design-reference/flutter-ios}"
SHOT_WAIT="${SHOT_WAIT:-6}"

# Run the whole command inside one build-slot job (nested slot calls would wait on themselves).
if [ -z "${YORIN_IN_SLOT:-}" ]; then
  slot="$(git -C "$flutter_dir" rev-parse --path-format=absolute --git-common-dir)/yorin-build-slot"
  if [ -x "$slot" ]; then
    exec env YORIN_IN_SLOT=1 "$slot" ios bash "$0" "$@"
  fi
fi

usage() { sed -n '2,20p' "$0" >&2; exit 64; }

udid() {
  xcrun simctl list devices -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS" in runtime:
        for d in devices:
            if d["name"] == name and d.get("isAvailable", True):
                print(d["udid"]); sys.exit(0)
' "$SIM_NAME"
}

newest_ios_runtime() {
  xcrun simctl list runtimes -j | python3 -c '
import json, sys
rs = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
rs.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(rs[-1]["identifier"])'
}

device() {
  local id
  id="$(udid)"
  if [ -z "$id" ]; then
    id="$(xcrun simctl create "$SIM_NAME" "$SIM_TYPE" "$(newest_ios_runtime)")"
  fi
  echo "$id"
}

setup() {
  local appearance="${1:-light}" id
  id="$(device)"
  xcrun simctl boot "$id" 2>/dev/null || true
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl ui "$id" appearance "$appearance"
  xcrun simctl status_bar "$id" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName "" --batteryState charged --batteryLevel 100
  echo "$id"
}

shot() {
  local name="$1" appearance="${2:-light}" id
  id="$(device)"
  mkdir -p "$SHOT_DIR"
  # PNG at the simulator's native resolution (1206 x 2622 on an iPhone 17 Pro), status bar included.
  xcrun simctl io "$id" screenshot --type=png "$SHOT_DIR/$name-$appearance.png" >/dev/null
  echo "$SHOT_DIR/$name-$appearance.png"
}

bundle_id_of() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Info.plist"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  setup) setup "${1:-light}" >/dev/null; echo "ready: $SIM_NAME" ;;
  install) [ -d "${1:-}" ] || usage; id="$(device)"; xcrun simctl install "$id" "$1" ;;
  launch)
    [ -n "${1:-}" ] || usage
    id="$(device)"; bundle="$1"; shift
    xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
    xcrun simctl launch "$id" "$bundle" "$@" >/dev/null ;;
  shot) [ -n "${1:-}" ] || usage; shot "$1" "${2:-light}" ;;
  capture)
    [ $# -ge 2 ] || usage
    target="$1"; name="$2"; appearance="light"; shift 2
    if [ $# -gt 0 ] && [ "$1" != "--" ]; then appearance="$1"; shift; fi
    [ "${1:-}" = "--" ] && shift
    id="$(setup "$appearance")"
    if [ -d "$target" ]; then
      xcrun simctl install "$id" "$target"
      bundle="$(bundle_id_of "$target")"
    else
      bundle="$target"
    fi
    xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
    xcrun simctl launch "$id" "$bundle" "$@" >/dev/null
    sleep "$SHOT_WAIT"
    shot "$name" "$appearance" ;;
  shutdown)
    id="$(udid)"
    if [ -n "$id" ]; then
      xcrun simctl status_bar "$id" clear 2>/dev/null || true
      xcrun simctl shutdown "$id" 2>/dev/null || true
    fi ;;
  *) usage ;;
esac
