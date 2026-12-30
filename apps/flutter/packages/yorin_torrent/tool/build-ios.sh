#!/bin/bash
# Builds YorinTorrent.xcframework (apps/ios/scripts/build-torrent-core.sh) and copies it to ios/Frameworks, where
# the podspec vendors it. Run it before `pod install` / `flutter build ios`:
#
#   tool/build-ios.sh            # device and simulator slices
#   tool/build-ios.sh ios        # device only (release)
#   tool/build-ios.sh sim        # simulator only (the podspec rebuilds both slices if one is missing)
#
# Needs: rustup targets aarch64-apple-ios aarch64-apple-ios-sim, and Xcode.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
ios="$(cd "$here/../../../ios" && pwd)"
"$ios/scripts/build-torrent-core.sh" "$@"
rm -rf "$here/ios/Frameworks/YorinTorrent.xcframework"
mkdir -p "$here/ios/Frameworks"
cp -R "$ios/TorrentCore/build/YorinTorrent.xcframework" "$here/ios/Frameworks/"
echo "$here/ios/Frameworks/YorinTorrent.xcframework"
