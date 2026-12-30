#!/usr/bin/env bash
# Sets the desktop app version everywhere the release workflow checks it: src-tauri/tauri.conf.json (what the app and
# the updater report), package.json and the Cargo workspace (+ Cargo.lock, and the phone libraries' locks).
#
#   scripts/set-version.sh 0.1.0
#
# Plain x.y.z only: the Windows MSI accepts no pre-release suffix, and the updater compares semver.
set -euo pipefail
v="${1:-}"
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: $0 <major.minor.patch>" >&2; exit 2; }
cd "$(dirname "$0")/.."

# The first "version" key in each JSON file is the top-level one (line 1 is the opening brace).
sed -i.bak -E '1,/"version": "[^"]+"/s/"version": "[^"]+"/"version": "'"$v"'"/' src-tauri/tauri.conf.json
sed -i.bak -E '1,/"version": "[^"]+"/s/"version": "[^"]+"/"version": "'"$v"'"/' package.json
sed -i.bak -E '/^\[workspace\.package\]/,/^\[/s/^version = "[^"]+"/version = "'"$v"'"/' Cargo.toml
rm -f src-tauri/tauri.conf.json.bak package.json.bak Cargo.toml.bak
cargo update --workspace --offline --quiet
# The phone libraries (iOS TorrentCore, Android torrent-core and aidoku-core) build workspace crates, which take
# this version, with --locked. Only those entries' version lines change (a re-resolve would churn unrelated pins).
crates=$(sed -n -E 's/^name = "(yorin-[a-z0-9-]+)"$/\1/p' crates/*/Cargo.toml | sort -u | paste -sd'|' -)
for lock in ../ios/TorrentCore/Cargo.lock ../android/torrent-core/Cargo.lock ../android/aidoku-core/Cargo.lock; do
  sed -i.bak -E '/^name = "('"$crates"')"$/{n;s/^version = "[^"]+"/version = "'"$v"'"/;}' "$lock" && rm -f "$lock.bak"
done

grep -m1 '"version"' src-tauri/tauri.conf.json
grep -m1 '"version"' package.json
grep -m1 '^version' Cargo.toml
echo "Commit, then tag: git tag desktop-v$v"
