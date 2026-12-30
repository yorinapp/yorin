#!/usr/bin/env bash
# Builds libyorin_torrent_jni.so (or the library of the crate in $YORIN_JNI_CRATE named $YORIN_JNI_LIB, which aidoku-core/build-android.sh sets)
# for the given ABIs into <out>/<abi>/ (the layout of a jniLibs folder).
#   torrent-core/build-android.sh <out dir> arm64-v8a armeabi-v7a [x86_64 x86]
# Needs the Rust targets (rustup target add aarch64-linux-android armv7-linux-androideabi …) and an NDK:
# $ANDROID_NDK_HOME, else the newest under $ANDROID_HOME/ndk. CARGO_BUILD_JOBS defaults to 4 (a 16 GB Mac).
# Runs on macOS, Linux and Windows (Git Bash; the Gradle task starts it with bash there).
set -euo pipefail
win=""
case ${OSTYPE:-} in msys* | cygwin*) win=1 PATH=/usr/bin:$PATH ;; esac
# On Windows, Gradle passes Windows paths and cargo and the NDK need them; this shell works with /c/... paths.
upath() { if [[ -n $win ]]; then cygpath -u "$1"; else printf '%s\n' "$1"; fi; }
wpath() { if [[ -n $win ]]; then cygpath -w "$1"; else printf '%s\n' "$1"; fi; }
here=${YORIN_JNI_CRATE:-$(cd "$(dirname "$0")" && pwd)}
lib=${YORIN_JNI_LIB:-libyorin_torrent_jni.so}
out=$(upath "$1")
shift
min_sdk=26

sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
ndk=${ANDROID_NDK_HOME:-}
if [[ -n $win ]]; then
  sdk=$(upath "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$LOCALAPPDATA/Android/Sdk}}")
  [[ -z $ndk ]] || ndk=$(upath "$ndk")
fi
if [[ -z $ndk || ! -d $ndk/toolchains ]]; then
  ndk=""
  for d in $(ls -d "$sdk"/ndk/*/ 2>/dev/null | sort -V); do
    [[ -d $d/toolchains/llvm ]] && ndk=${d%/}
  done
fi
[[ -n $ndk ]] || { echo "No Android NDK found (set ANDROID_NDK_HOME)" >&2; exit 1; }
case $(uname -s) in
  Darwin) host=darwin-x86_64 ;;
  Linux) host=linux-x86_64 ;;
  MINGW* | MSYS* | CYGWIN*) host=windows-x86_64 ;;
  *) echo "Unsupported build host" >&2; exit 1 ;;
esac
bin=$ndk/toolchains/llvm/prebuilt/$host/bin
cmd="" exe=""
[[ -z $win ]] || cmd=.cmd exe=.exe   # the NDK's clang wrappers on Windows are .cmd files
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-4}
export PATH=$HOME/.cargo/bin:$PATH

for abi in "$@"; do
  case $abi in
    arm64-v8a) target=aarch64-linux-android clang=aarch64-linux-android ;;
    armeabi-v7a) target=armv7-linux-androideabi clang=armv7a-linux-androideabi ;;
    x86_64) target=x86_64-linux-android clang=x86_64-linux-android ;;
    x86) target=i686-linux-android clang=i686-linux-android ;;
    *) echo "Unknown ABI $abi" >&2; exit 1 ;;
  esac
  env_target=$(echo "$target" | tr 'a-z-' 'A-Z_')
  export "CARGO_TARGET_${env_target}_LINKER=$(wpath "$bin/${clang}${min_sdk}-clang$cmd")"
  export "CC_${target//-/_}=$(wpath "$bin/${clang}${min_sdk}-clang$cmd")"
  export "CXX_${target//-/_}=$(wpath "$bin/${clang}${min_sdk}-clang++$cmd")"
  export "AR_${target//-/_}=$(wpath "$bin/llvm-ar$exe")"
  # Crates that generate bindings with bindgen (rquickjs-sys) use the NDK's libclang and sysroot
  libclang=$ndk/toolchains/llvm/prebuilt/$host/lib
  [[ -z $win ]] || libclang=$ndk/toolchains/llvm/prebuilt/$host/bin
  export LIBCLANG_PATH=$(wpath "$libclang")
  export "BINDGEN_EXTRA_CLANG_ARGS_${target//-/_}=--sysroot=$(wpath "$ndk/toolchains/llvm/prebuilt/$host/sysroot")"
  ANDROID_NDK_HOME=$(wpath "$ndk") ANDROID_NDK_ROOT=$(wpath "$ndk")
  export ANDROID_NDK_HOME ANDROID_NDK_ROOT
  cargo build --manifest-path "$(wpath "$here/Cargo.toml")" --release --locked --target "$target" --lib
  mkdir -p "$out/$abi"
  cp "$here/target/$target/release/$lib" "$out/$abi/"
done
