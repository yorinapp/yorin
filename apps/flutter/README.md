# yorin

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Building Android

Android has two product flavors, as apps/android: `plain` (app.yorin) and `friends` (app.yorin.friends). Pass the
flavor on every Android build or run; the flavor does not pick the Dart entry point, `-t` does:

- `flutter run --flavor plain`, `flutter build apk --flavor plain`
- `flutter run --flavor friends -t lib/main_friends.dart`, `flutter build apk --flavor friends -t lib/main_friends.dart`

APKs land in `build/app/outputs/flutter-apk/app-<flavor>-release.apk`. There is no `default-flavor` in pubspec.yaml
because the iOS Runner has no matching schemes, so a default flavor would break `flutter run` on iOS.

## Build config (Yorin account, TMDB, League)

The Yorin account's backend URL and publishable key, the TMDB read token and the Friends League backend are not in
the source. The native iPhone app reads them at build time from git-ignored xcconfigs
(`apps/ios/Config/Account.local.xcconfig`, `apps/ios/Secrets.xcconfig`, `apps/ios/Config/Friends.local.xcconfig`);
the Flutter app gets the same values as dart-defines:

```sh
tool/build_defines.sh          # or `just flutter-defines` from the repo root
flutter run --dart-define-from-file=dart_defines.local.json
flutter run -t lib/main_friends.dart --dart-define-from-file=dart_defines.friends.local.json   # YorinFriends
```

The script parses the xcconfigs as Xcode does (`//` comments, `https:/$()/host` becomes `https://host`), takes each
file from this checkout or, in a worktree, from the main checkout (`git --git-common-dir`), and writes the git-ignored
`dart_defines.local.json` (account, TMDB) and `dart_defines.friends.local.json` (plus the League and
`YORIN_SOCIAL=true`). It prints only which keys are set, never their values. Without the files the keys are empty
and the app hides Yorin account and cloud sync ("Accounts aren't set up in this build"), as native does.

No flag is needed: the build adds the config itself, as the native app's Info.plist gets it from the xcconfigs.
- iOS: the Runner's "Run Script" phase sources `tool/xcode_dart_defines.sh` before `xcode_backend.sh build`. It runs
  `tool/build_defines.sh` and appends the keys to `DART_DEFINES` (through `tool/merge_dart_defines.py`), so Xcode
  builds and archives, `flutter build ipa` and `flutter run` all have them. `FLUTTER_TARGET=lib/main_friends.dart`
  picks the Friends file.
- Android: `android/app/build.gradle.kts` runs `tool/build_defines.sh` and adds the keys to the `dart-defines`
  property the Flutter Gradle plugin reads. `-t lib/main_friends.dart` picks the Friends file. On Windows the script
  is skipped (the xcconfigs live only on the Mac) and Gradle reads the JSON files in `apps/flutter`. Android builds
  usually run on the Windows PC (`tools/remote-build.sh`, lane `android`); its git snapshot leaves ignored files
  behind, so `remote-build.sh` runs `tool/build_defines.sh` on the Mac, sends `dart_defines*.local.json` over ssh to
  `<YORIN_REMOTE_DIR>/.defines/<worktree>/` and copies them into the PC's build copy after checkout. A build made on
  the PC by hand (not through `remote-build.sh`) needs those files copied there first.

Both warn when the build ends up without `YORIN_ACCOUNT_URL` (an Xcode `warning:` in the Run Script phase, a Gradle
warning), since that build can't sign in. A build made before this pipeline existed has no account: rebuild and
reinstall it.

In both, a `--dart-define` given on the command line wins over the file. `just flutter-run [plain|friends]` still
passes `--dart-define-from-file`, which gives the same values.

For a side-by-side check with the native app built from a worktree, run `apps/ios/scripts/link-local-config.sh` once.
It symlinks the main checkout's git-ignored xcconfigs into the worktree (`build-ipas.sh` runs it too), so the native
worktree build has the Yorin account as well. A build made before the config was in place (an `.app` or `.ipa` from
before the Run Script phase, or with empty xcconfigs) has no account: rebuild it, don't just reinstall it.

The signed-in session lives in secure storage under `yorin.account.session`. On iOS and macOS the first launch after
the Flutter app replaces the native one reads the native `KeychainTokenStore` item once (service `<bundleId>.account`,
account `session`), keeps it and deletes the old item, so an update keeps the user signed in
(`lib/data/account/plugins/secure_token_store.dart`).

## Extensions on this iPhone (iOS dev builds)

Mihon and Aniyomi extensions run on iOS in the app's own Java VM, as in the native app
(`docs/ios-on-device-extensions.md`). The plugin `packages/yorin_extensions` has the native `LocalExtensionJVM` and
`LocalRuntimeDownload`; Runner compiles the native `YorinJVM.m` (a link to `apps/ios/App/LocalExtensions/JVM`), empty
unless the VM is linked. By default no build links it, and Settings › Sources shows "not in this build". With the
runtime prepared (`tools/ios-runtime/README.md`), `just flutter-ios-runtime` (or `tool/ios-runtime-dev.sh
[--download|--off]`) writes the git-ignored `ios/Flutter/YorinRuntime.generated.xcconfig` from
`tools/ios-runtime/dev-build-settings.sh`, and the next `flutter run`/`flutter build ios` links it for the Simulator
and devices. `--dart-define=YORIN_EXT_DEMO=<repository link>` (debug) installs an extension and logs its popular
titles (`[ext-demo]` lines).

### Release builds link the runtime too

A release IPA must link the VM or everybody who updates from the native iPhone app loses "Extensions on this iPhone".
`tool/ios-runtime-release.sh` does what the native `apps/ios/scripts/build-ipas.sh` does: it fetches the pinned link
libraries (`tools/ios-runtime/fetch.sh device`, `--no-fetch` to skip), writes the git-ignored
`ios/Flutter/YorinRuntime.generated.xcconfig` with the VM only (`dev-build-settings.sh device --release`: no
development key, nothing bundled; java.home and the host jars are the signed in-app download), and takes the
download address and public key from `apps/ios/project.yml`, so the two apps cannot drift. It exits non-zero when the
runtime is not prepared, so a release never ships without it silently. Run it right before `flutter build ipa`
(or `flutter build ios --release`) in the release workflow; remove the generated file afterwards for dev builds
(`tool/ios-runtime-dev.sh --off`).

## In-place update from the native apps

The first launch after the update (same app ids and signing keys) is made safe in `lib/data/importer/`:

- **Backup first.** Before anything is imported or migrated, the native files are copied to
  `<app support>/pre-flutter-migration/<time>/` (Android: `databases/*`, `shared_prefs/`; iOS: `tachiyomi.sqlite` and a
  dump of the UserDefaults). A folder counts only with its `manifest.json`; an existing one is never overwritten.
  Android records the path in the `android_import_backup_path` setting.
- **Native files are never deleted or changed** by the importers (iOS copies `Extensions`, `novels/downloads` and
  custom covers; Android reads copies of its databases and no longer removes them after a few launches). The one
  exception on iOS is unavoidable: `tachiyomi.sqlite` is opened and migrated in place, which is why the backup comes first.
- **Verify.** Counts from the old data (library per category, chapters read, history, categories, tracker links,
  extension repos, sources, saved chapters and downloads, settings, trusted extensions) are compared with the new data
  (`MigrationReport`, logged and saved as `verification.json` next to the backup). On a mismatch a blocking alert shows
  the numbers and the backup folder with Retry import / Continue anyway. On Android a held import leaves the done
  marker unset.
- **Idempotent.** A re-run merges (restore matches on source and url, settings never overwrite) and reuses the first backup.
- Android preferences without a Flutter setting (migration options, "hide in-library items", per-orientation columns,
  e-ink flash, ...) are kept raw in the `android_legacy_prefs` setting; trusted extensions wait in
  `android_pending_trusted_extensions` until the extension host takes them.
