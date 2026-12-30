#!/usr/bin/env bash
# Fails unless a release IPA carries one of the frozen iOS bundle ids (docs/flutter-rewrite.md section 8) and a build
# number above the last native build: tool/check_ipa_identity.sh <file.ipa> [min build, default 97, the plain and friends line; Nightly passes its own]
set -euo pipefail
ipa="${1:?usage: $0 <file.ipa> [min build]}"
min="${2:-97}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unzip -q "$ipa" 'Payload/*.app/Info.plist' -d "$tmp"
plist="$(ls "$tmp"/Payload/*.app/Info.plist)"
id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
case "$id" in
  app.yorin.ios|app.yorin.ios.friends|app.yorin.ios.nightly) ;;
  *) echo "error: $ipa has bundle id $id, not a frozen release id" >&2; exit 1 ;;
esac
if [ "${build%%.*}" -lt "$min" ]; then
  echo "error: $ipa has build $build, not above the last native build ($((min - 1)))" >&2
  exit 1
fi
echo "ok: $id build $build"
