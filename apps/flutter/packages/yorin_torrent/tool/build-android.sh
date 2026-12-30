#!/bin/bash
# Builds libyorin_torrent.so (apps/ios/TorrentCore, Rust) for Android into android/build/jniLibs/<abi>/.
# Called by the plugin's Gradle task `buildTorrentCore`; run it by hand to check the toolchain.
#
#   tool/build-android.sh                 # the ABIs in YORIN_TORRENT_ABIS (default: arm64-v8a armeabi-v7a x86_64)
#   tool/build-android.sh arm64-v8a       # one ABI
#
# Needs: rustup targets   aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
#        cargo-ndk        cargo install cargo-ndk --locked
#        the Android NDK  ANDROID_NDK_HOME (or ANDROID_NDK_ROOT, or <ANDROID_HOME>/ndk/<version>)
# The crate builds as it is: `cargo rustc --crate-type cdylib` adds the shared library to its staticlib and rlib.
# Cargo runs with CARGO_BUILD_JOBS (default 4).
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
core="$(cd "$here/../../../ios/TorrentCore" && pwd)"
out="$here/android/build/jniLibs"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-4}"
export PATH="$HOME/.cargo/bin:$PATH"
platform="${YORIN_TORRENT_ANDROID_PLATFORM:-24}"
# Android 15 devices with 16 KB pages need 16 KB-aligned segments.
export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-Wl,-z,max-page-size=16384"

abis=("$@")
[ ${#abis[@]} -gt 0 ] || read -r -a abis <<<"${YORIN_TORRENT_ABIS:-arm64-v8a armeabi-v7a x86_64}"

command -v cargo >/dev/null || { echo "cargo not found: install Rust (rustup.rs)" >&2; exit 1; }
cargo ndk --version >/dev/null 2>&1 || { echo "cargo-ndk missing: cargo install cargo-ndk --locked" >&2; exit 1; }
if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  if [ -n "${ANDROID_NDK_ROOT:-}" ]; then
    export ANDROID_NDK_HOME="$ANDROID_NDK_ROOT"
  else
    sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
    ndk="$(ls -d "$sdk"/ndk/* 2>/dev/null | sort -V | tail -1 || true)"
    [ -n "$ndk" ] || { echo "Android NDK not found: set ANDROID_NDK_HOME" >&2; exit 1; }
    export ANDROID_NDK_HOME="$ndk"
  fi
fi
target_dir="${CARGO_TARGET_DIR:-$core/target}"

for abi in "${abis[@]}"; do
  case "$abi" in
    arm64-v8a) triple=aarch64-linux-android ;;
    armeabi-v7a) triple=armv7-linux-androideabi ;;
    x86_64) triple=x86_64-linux-android ;;
    x86) triple=i686-linux-android ;;
    *) echo "unknown ABI $abi" >&2; exit 2 ;;
  esac
  if command -v rustup >/dev/null && ! rustup target list --installed | grep -qx "$triple"; then
    echo "Rust target $triple missing: rustup target add $triple" >&2
    exit 1
  fi
  echo "== TorrentCore $abi ($triple)"
  (cd "$core" && cargo ndk --target "$abi" --platform "$platform" rustc --locked --release --lib --crate-type cdylib)
  lib="$target_dir/$triple/release/libyorin_torrent_core.so"
  [ -s "$lib" ] || { echo "missing $lib" >&2; exit 1; }
  mkdir -p "$out/$abi"
  cp "$lib" "$out/$abi/libyorin_torrent.so"
done
ls -l "$out"/*/libyorin_torrent.so
