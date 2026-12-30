#!/usr/bin/env bash
# Builds libyorin_aidoku_jni.so for the given ABIs into <out>/<abi>/: the same build as torrent-core's, for this crate.
#   aidoku-core/build-android.sh <out dir> arm64-v8a armeabi-v7a [x86_64 x86]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export YORIN_JNI_CRATE=$here YORIN_JNI_LIB=libyorin_aidoku_jni.so
exec bash "$here/../torrent-core/build-android.sh" "$@"
