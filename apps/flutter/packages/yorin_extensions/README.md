# yorin_extensions

Mihon extensions for the Flutter app, through the extension host protocol `call(method, json) -> json` that Yorin
Server and the iOS on-device runtime already speak (`docs/flutter-rewrite.md` section 5).

- Dart: `ExtensionHost` (`call`, `events`), `MethodChannelExtensionHost` over the channels `yorin/extensions`
  (method `call`, arguments `{method, json}`, answering a JSON string) and `yorin/extensions/events`.
- Android (`android/`): loads extension APKs in ART as Mihon does (private copies in `filesDir/exts`, read-only,
  one `DelegateLastClassLoader` each). Mihon's source API, network helpers and host rules are compiled from
  `apps/android` in place (`syncMihonMain` in `android/build.gradle.kts`), not copied. `image` and `cover` download
  through the source's client into the cache and answer `{imageUrl, contentType, path}`; that folder is trimmed to
  256 MB (least recently used first) when the host starts. One host per process, whatever the number of engines.
- iOS (`ios/`): a stub answering every call with `unsupported` until the on-device runtime moves in.

Tests: `flutter test` here (the channel client) and `./gradlew :yorin_extensions:testDebugUnitTest` from
`apps/flutter/android` (the host's JSON layer, a test extension, and Mihon's `extension-host` fixtures test).

Also in the Android plugin:
- **Aidoku** (`yorin/aix`, `android/src/main/kotlin/app/yorin/yorin_extensions/aidoku/`): the contract of
  `packages/yorin_aix/README.md`, answered with the native app's Rust engine `libyorin_aidoku_jni.so`
  (`apps/android/aidoku-core`, built by `buildAidokuCore` in `android/build.gradle.kts` with that crate's
  `build-android.sh`; a missing cargo fails the build, `-Pyorin.torrent=false` skips it and Aidoku then says it is
  unavailable). The JNI class is `mihon.feature.aidoku.AidokuNative`, the same name the library binds to in the native
  app; `AidokuHost` is the network (the app's OkHttp client and cookie jar), settings (`source_<id>` preferences) and log.
- **Tsundoku** (`NovelSources.kt`): a source with `isNovelSource` true and `fetchPageText` is listed with
  `"novel": true` in `sources`; one without `fetchPageText` is not loaded (reason in `NovelSources.NO_READER`). The call
  `pageText` `{source, page}` answers `{text}`.
- **Source ids**: in `sources` the first source with an id wins (the others are left out, with a `log` event). A hosted
  IReader source lists `legacyIds` (strings, the ids it had before `SourceIds.of("ireader", …)`); a `source` argument
  naming one that no source owns reaches that source. The app moves what it saved under a legacy id to `id`.
- **Kotatsu, Shosetsu and IReader** (`hosted/`, sources step 4): `apps/android/source-hosts` is compiled in place like
  Mihon's sources, and `HostedSources` installs and loads them (files under `filesDir/yorin_sources`, read-only) as
  extensions of the host: Kotatsu parsers as manga sources (`HostedCatalogue`), Shosetsu and IReader sources as
  Tsundoku-shaped novel sources (`HostedNovelCatalogue`). Calls: `hosted.repo` `{format: "shosetsu" | "ireader", url}`
  answers `{name, entries: [{id, pkg, name, lang, version, iconUrl, apkUrl?, installed, installedVersion?}]}`;
  `hosted.install` `{format: "kotatsu", url | path, name?}`, `{format: "shosetsu", repoUrl, id}` or `{format: "ireader",
  apkUrl | path}` answers the installed extension like `install`. Errors: `unsupported` (plain-class Kotatsu JAR, not
  an IReader APK, no usable source), `malformed`, `notFound`, `http`, `network`. `uninstall` takes the package name
  (`kotatsu:<file>`, `shosetsu:<id>`, the IReader APK's package). The Kotatsu bridge is dexed by D8 at build time
  (`kotatsuBridgeDex<Variant>`) into `assets/yorin_sources/classes.dex`. iOS answers `unsupported` for all of it.
