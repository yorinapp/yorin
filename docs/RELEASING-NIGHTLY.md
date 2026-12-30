# Releasing Yorin Nightly

The plan is `docs/nightly.md`. Nightlies are built on the maintainer's Mac (and PC), never in GitHub Actions, and
published to `yorinapp/yorin-nightly`. Run them only when asked in that session (YOR-2). Plain app only, no Friends.

Nightly on Android phones and tablets and on iPhone is now the new Flutter app, updating in place from the native
Nightly (same ids, key and asset names; build number `yyMMddNN`, gated in `build.sh` above the last native nightly,
26122201). `just nightly` builds it by default; `YORIN_NIGHTLY_APP=native` keeps the native apps available.
`build.sh` runs `tool/ios_identity.sh nightly`, `tool/ios-runtime-release.sh` (fails when the extension runtime isn't
prepared) and `tool/check_ipa_identity.sh` for the Flutter iOS build. Desktop is unchanged.

## One-time setup (maintainer)

```sh
gh repo create yorinapp/yorin-nightly --public \
  --description "Yorin Nightly: beta builds for testers" --add-readme
```

Then the nightly repo's README can point at the SideStore source, the releases and `yorin.app`. The first commit is made
by hand or by `publish.sh` (always as `Yorin <yorinapp@users.noreply.github.com>`, section 0 of `docs/RELEASING.md`).
The updater key `~/.yorin/desktop-updater.key` and the Android release key are already on the Mac.

## A nightly

1. Clean tree, checks green, public-safety check on the notes.
2. `just nightly` (or `just nightly --only android,desktop`, `--dry-run` to print the commands). It runs
   `tools/nightly/build.sh` and `tools/nightly/feeds.mjs`:
   - `version.sh`: `<next>-nightly.<YYYYMMDD>[.N]`, Android versionCode `yyMMddNN`, tag `nightly-<YYYYMMDD>[-N]`; N
     comes from the existing releases of `yorinapp/yorin-nightly` (read-only `gh`; no repo yet means N=1). `<next>` is
     the current version with the patch + 1 (`--next X.Y.Z` overrides).
   - `build.sh`, through `yorin-build-slot`: the heavy builds go to the Windows PC and the Mac only signs.
     - Android: `-Pyorin.nightly.unsigned=true` (the one release build the slot sends to the PC; without the PC it
       builds here); the unsigned APKs come back, then zipalign and `apksigner` with the release key on the Mac, and
       the certificate digest is checked against the keystore's.
     - Windows desktop: the NSIS installer is built on the PC through `tools/remote-build.sh` without the updater key,
       fetched back and signed on the Mac with `tauri signer sign` (the key path is read from
       `~/.yorin/desktop-updater.key`, never printed). No PC: the step is skipped; build it there and pass
       `build.sh --import <dir>` (files named `YorinNightly_<ver>_<os>_<arch>.*` plus their `.sig`).
     - iOS (unsigned IPA) and macOS arm64 and x64 desktop build on the Mac.
   - Assets land in `build-out/nightly/<tag>/`: `YorinNightly-<ver>-{universal,arm64,armeabi-v7a}.apk`,
     `YorinNightly.ipa`, `YorinNightly_<ver>_macos_{arm64,x64}.{dmg,app.tar.gz,app.tar.gz.sig}`, and
     `latest.json`, `sidestore/yorin-nightly-app.json` (the Yorin Nightly app entry), `notes.md`.
3. Edit `notes.md` (plain words, no private paths, no Friends; the `TODO` line must go), then `just nightly-feeds`.
4. `just nightly-publish --confirm` (add `--dry-run` first to see every command). It creates the release
   (`gh release create <tag> --repo yorinapp/yorin-nightly --latest`) with the assets, notes and `latest.json`, then
   merges the app entry into the existing SideStore source, `sidestore/yorin.json` in `yorinapp/yorin-ios` (clone in
   `build-out/nightly/ios-repo`; only the app `app.yorin.ios.nightly` is replaced, everything else stays; a normal
   push, never forced), and pushes the nightly icon to `yorin-nightly`'s `sidestore/` (clone in
   `build-out/nightly/repo`). `make_sidestore_source.py` (the stable release) keeps that entry when it rewrites
   `yorin.json`.

The apps read `https://github.com/yorinapp/yorin-nightly/releases/latest/download/latest.json` (desktop), the latest
release (Android) and the regular SideStore source (`links.iosSource`, yorin-ios `sidestore/yorin.json`), where Yorin Nightly is listed next to Yorin (iOS).

## What the platforms must provide

- **Android:** `-Pyorin.nightly=true` (app id `app.yorin.nightly`, name "Yorin Nightly", nightly icons), with
  `-Pyorin.nightly.versionName` and `-Pyorin.nightly.versionCode`, on `:app:assembleRelease` (or `YORIN_ANDROID_TASK`);
  universal and per-ABI APKs in `app/build/outputs/apk/release/`.
- **iOS:** scheme `YorinNightly` in `apps/ios/scripts/build-ipas.sh`, reading `YORIN_NIGHTLY_VERSION` (marketing
  version), `YORIN_NIGHTLY_BUILD` (build number) and `YORIN_NIGHTLY_LABEL` (the full nightly version), writing
  `build-out/ios/YorinNightly.ipa`.
- **Desktop:** `apps/desktop/src-tauri/tauri.nightly.conf.json` (name, `app.yorin.desktop.nightly`, the nightly
  updater endpoint); `build.sh` merges it after `tauri.libmpv.conf.json` and a generated `{"version": ...}` config.

Icons: `brand/nightly/` (`node brand/nightly/generate.mjs` regenerates them).
