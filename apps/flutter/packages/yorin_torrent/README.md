# yorin_torrent

The torrent streaming engine of Yorin as a Flutter FFI plugin. The engine is the Rust crate
`apps/ios/TorrentCore` (librqbit through `apps/desktop/crates/yorin-torrent`, a loopback HTTP server the players
read from, no listening port, one file, deleted on close). This plugin builds that same crate for Android and iOS and
exposes its C API (`apps/ios/TorrentCore/include/YorinTorrentFFI/yorin_torrent.h`) to Dart. The crate is not copied or
changed: there is one engine for the iPhone app and Flutter.

```dart
final torrent = YorinTorrent.tryOpen();            // null where the library is not bundled
await torrent?.init(cacheDir);                     // once per launch; empties the cache folder
final stream = await torrent!.openMagnet(magnet);  // or open(infoHash: ..., fileIdx: ..., sources: [...])
player.open(stream.url);                           // http://127.0.0.1:<port>/..., with ranges
final status = await torrent.status(stream.id);    // phase, peers, down/up bytes per second, have/length
await torrent.close(stream.id);                    // removes the torrent and its data
```

Every native call blocks, so the Dart API runs each in a short-lived isolate (the library keeps its state per
process). The app itself talks to the engine through `TorrentEngine`
(`lib/features/media_providers/torrent/torrent_engine.dart`), whose `FfiTorrentEngine` uses the same C ABI and
library name, so it finds the library this plugin bundles; `UnavailableTorrentEngine` stays only where the library is
missing.

## Library names

| Platform | Library | How Dart finds it |
| --- | --- | --- |
| Android | `libyorin_torrent.so` in the APK's `lib/<abi>/` | `DynamicLibrary.open` |
| iOS | `YorinTorrent.xcframework`, static, linked into the app | `DynamicLibrary.process()` (`ios/Classes/yorin_torrent_keep.c` keeps the symbols) |
| macOS, Linux, Windows | not bundled by this plugin | the app falls back to `UnavailableTorrentEngine`; the desktop app has its own Rust engine |

## Android

Needs, on the machine that builds the app (the Mac, or the Windows PC that builds Android):

- Rust with `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`
- `cargo install cargo-ndk --locked`
- the Android NDK (`ANDROID_NDK_HOME`, or any `ndk/<version>` under the SDK)

Gradle runs `tool/build-android.sh` as `buildTorrentCore` before every build of the plugin. It runs
`cargo ndk ... rustc --lib --release --locked --crate-type cdylib` in `apps/ios/TorrentCore` (the crate already
builds `staticlib` and `rlib`; this adds the shared library without editing `Cargo.toml`), copies
`libyorin_torrent_core.so` to `android/build/jniLibs/<abi>/libyorin_torrent.so` and the plugin packages that folder
(by its path next to `build.gradle.kts`, not the plugin's build directory, which the app moves under
`apps/flutter/build`).
Segments are linked 16 KB-aligned for Android 15 devices.

- `YORIN_TORRENT_ABIS="arm64-v8a"` (space separated) limits the ABIs; `flutter build apk --target-platform ...` is
  honoured too. The default is `arm64-v8a armeabi-v7a x86_64`.
- Without cargo or cargo-ndk the build fails (an APK without the engine silently hides every torrent).
  `-Pyorin.torrent=false` skips the engine on purpose; the app then says torrent streaming isn't available.
- Cargo runs with `CARGO_BUILD_JOBS=4` unless set.
- The first build is long (librqbit and its dependencies); later ones take seconds.

The player reads `http://127.0.0.1`, which Android blocks for cleartext by default: the app's
`network_security_config` must allow cleartext to `127.0.0.1` and `localhost` (see wiring in the integrator notes).

## iOS

```sh
packages/yorin_torrent/tool/build-ios.sh        # device and simulator slices
packages/yorin_torrent/tool/build-ios.sh ios    # device only
packages/yorin_torrent/tool/build-ios.sh sim    # simulator only
```

This runs `apps/ios/scripts/build-torrent-core.sh` (needs `rustup target add aarch64-apple-ios aarch64-apple-ios-sim`
and Xcode) and copies `YorinTorrent.xcframework` into `ios/Frameworks/`, which `yorin_torrent.podspec` vendors
(`vendored_frameworks`, static). The app needs both slices (it links the one for the SDK it builds for): when one is missing, `pod install` (run by
`flutter build ios`) runs the script for both, and fails with a pointer to it if that doesn't work. The
simulator slice is arm64 only (Apple silicon hosts). Rebuild after any change in `apps/ios/TorrentCore` or
`apps/desktop/crates/yorin-torrent`.

## Using it from the app

1. `pubspec.yaml`: `yorin_torrent: {path: packages/yorin_torrent}` (the app already depends on `ffi`).
2. Run `tool/build-ios.sh` once before the first iOS build; Android builds it by itself.
3. `providers.dart` already offers `FfiTorrentEngine.tryOpen() ?? const UnavailableTorrentEngine()`.

## Not run

Nothing here was compiled when written: no cargo, Gradle or Xcode run. Check first: `tool/build-android.sh arm64-v8a`
(cargo-ndk's handling of `rustc --crate-type cdylib` with a crate whose manifest lists no `cdylib`), then
`tool/build-ios.sh sim`.
