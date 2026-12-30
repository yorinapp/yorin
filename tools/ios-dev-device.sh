#!/usr/bin/env bash
# Yorin Dev on a connected iPhone or iPad: the plain build (no Friends) from committed code (HEAD) under its own bundle ID
# (app.yorin.ios.dev, "Yorin Dev", nightly icon), so it installs next to Yorin and Yorin Friends and never replaces
# them. Builds incrementally: a fixed copy of apps/ios is refreshed with rsync --checksum (unchanged files keep their
# timestamps) and a fixed DerivedData folder is reused, so only changed files compile.
#   tools/ios-dev-device.sh            build, install and launch on the first connected iPhone
#   YORIN_DEV_TEAM=<team id> ...       signing team (default: the first paid team Xcode knows)
#   YORIN_DEV_DEVICE=<udid> ...        a specific device
#   YORIN_DEV_PREBUILD=1 ...           build only, for any registered device (no device needed); the next install is quick
set -euo pipefail
repo="$(git rev-parse --show-toplevel)"
common="$(git rev-parse --path-format=absolute --git-common-dir)"
work="${YORIN_DEV_DIR:-$HOME/Library/Caches/yorin-ios-dev}"
src="$work/src"
dd="$work/DerivedData"
bundle=app.yorin.ios.dev
mkdir -p "$src" "$dd"

team="${YORIN_DEV_TEAM:-$(cat "$HOME/.yorin/ios-dev-team" 2>/dev/null || true)}"
if [ -z "$team" ]; then
  team="$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null | python3 -c '
import re, sys
text = sys.stdin.read()
for block in re.findall(r"\{[^{}]*\}", text):
    if "isFreeProvisioningTeam = 0" in block:
        m = re.search(r"teamID = (\w+);", block)
        if m:
            print(m.group(1)); break
')"
fi
[ -n "$team" ] || { echo "No paid team in Xcode yet: sign in under Xcode > Settings > Accounts, quit Xcode once, or set YORIN_DEV_TEAM." >&2; exit 1; }

if [ -n "${YORIN_DEV_PREBUILD:-}" ]; then device=; udid=; else
json="$(mktemp)"
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true
read -r device udid < <(python3 - "$json" "${YORIN_DEV_DEVICE:-}" <<'PY'
import json, sys
want = sys.argv[2]
found = []
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw, conn = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if hw.get("reality") != "physical" or hw.get("deviceType") not in ("iPhone", "iPad"):
        continue
    if want and want not in (d["identifier"], hw.get("udid")):
        continue
    # "connected" first; else paired and reachable ("available (paired)": the tunnel comes up on first use).
    if want or conn.get("tunnelState") == "connected":
        found.insert(0, d)
    elif conn.get("pairingState") == "paired" and conn.get("tunnelState") == "disconnected":
        found.append(d)
if found:
    print(found[0]["identifier"], found[0]["hardwareProperties"].get("udid"))
PY
) || true
rm -f "$json"
[ -n "${udid:-}" ] || { echo "No connected iPhone or iPad (unlock it and trust this Mac)." >&2; exit 1; }
fi

# Committed code only, so another agent's unfinished work can't break the build.
stage="$work/stage"; rm -rf "$stage"; mkdir -p "$stage"
git -C "$repo" archive HEAD apps/ios contracts shared | tar -x -C "$stage"
rsync -a --checksum --delete --exclude Tachiyomi.xcodeproj --exclude /apps/ios/build/ --exclude /apps/ios/Vendor/ --exclude '.build/' \
  --exclude 'Config/*.local.xcconfig' --exclude Secrets.xcconfig "$stage/" "$src/"
# Local, untracked config files (never read here) and the prebuilt TorrentCore and Vendor frameworks come from the worktree.
for f in "$repo"/apps/ios/Config/*.local.xcconfig "$repo/apps/ios/Secrets.xcconfig"; do
  [ -e "$f" ] && ln -sf "$f" "$src/apps/ios/${f#"$repo/apps/ios/"}"
done
[ -d "$repo/apps/ios/TorrentCore/build" ] && rsync -a "$repo/apps/ios/TorrentCore/build/" "$src/apps/ios/TorrentCore/build/"
[ -d "$repo/apps/ios/Vendor" ] && rsync -a "$repo/apps/ios/Vendor/" "$src/apps/ios/Vendor/"
[ -d "$repo/shared/novel-runtime/dist" ] && rsync -a --checksum "$repo/shared/novel-runtime/dist/" "$src/shared/novel-runtime/dist/"
rm -rf "$stage"

cd "$src/apps/ios"
if [ ! -d Tachiyomi.xcodeproj ] || [ project.yml -nt Tachiyomi.xcodeproj ]; then xcodegen generate --quiet; fi

# Extensions on this iPhone (beta): the Java VM and its files, when prepared (tools/ios-runtime/dev-build-settings.sh).
# YORIN_DEV_RUNTIME=release builds it like the public IPAs: VM only, the runtime downloaded from ios-runtime-N and
# checked with the release key (to try the real download on a phone).
runtime=()
while IFS= read -r setting; do runtime+=("$setting"); done < <("$repo/tools/ios-runtime/dev-build-settings.sh" device ${YORIN_DEV_RUNTIME:+--$YORIN_DEV_RUNTIME})
[ ${#runtime[@]} -gt 0 ] && echo "Linking the extension runtime into Yorin Dev." >&2

YORIN_SLOT_DIR="$common" YORIN_SLOT_WHERE=ios-dev-device "$common/yorin-build-slot" xcodebuild build -project Tachiyomi.xcodeproj -scheme Yorin -configuration Debug \
  -destination generic/platform=iOS -derivedDataPath "$dd" -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic PRODUCT_BUNDLE_IDENTIFIER="$bundle" \
  YORIN_DISPLAY_NAME="Yorin Dev" ASSETCATALOG_COMPILER_APPICON_NAME=NightlyIcon YORIN_URL_SCHEME=yorin-dev \
  ${runtime[@]+"${runtime[@]}"} -quiet
app="$(ls -d "$dd"/Build/Products/Debug-iphoneos/*.app | head -1)"
[ -n "${YORIN_DEV_PREBUILD:-}" ] && { echo "Yorin Dev $(git -C "$repo" rev-parse --short HEAD) is built; run again with a device connected to install it."; exit 0; }
xcrun devicectl device install app --device "$device" "$app" >/dev/null
xcrun devicectl device process launch --device "$device" --terminate-existing "$bundle" >/dev/null
echo "Yorin Dev $(git -C "$repo" rev-parse --short HEAD) is running on the iPhone."
