#!/usr/bin/env bash
# Sets the iOS Runner's identity for a build: tool/ios_identity.sh plain|friends|nightly|dev
# Writes ios/Flutter/YorinIdentity.generated.xcconfig (git-ignored); `dev` removes it (back to app.yorin.ios.fdev).
# The ids are frozen (apps/ios/project.yml, docs/flutter-rewrite.md section 8): installed native apps update in place.
# Friends also builds with -t lib/main_friends.dart.
set -euo pipefail
cd "$(dirname "$0")/.."
out=ios/Flutter/YorinIdentity.generated.xcconfig
case "${1:-}" in
  plain) id=app.yorin.ios name="Yorin" scheme=yorin ;;
  friends) id=app.yorin.ios.friends name="Yorin Friends" scheme=yorin ;;
  nightly) id=app.yorin.ios.nightly name="Yorin Nightly" scheme=yorin-nightly ;;
  dev) rm -f "$out"; echo "Runner identity: dev (app.yorin.ios.fdev)"; exit 0 ;;
  *) echo "usage: $0 plain|friends|nightly|dev" >&2; exit 2 ;;
esac
cat > "$out" <<XC
// Written by tool/ios_identity.sh $1. Do not commit.
YORIN_BUNDLE_ID = $id
YORIN_DISPLAY_NAME = $name
YORIN_URL_SCHEME = $scheme
XC
echo "Runner identity: $1 ($id)"
