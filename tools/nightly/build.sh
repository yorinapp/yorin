#!/usr/bin/env bash
# Builds Yorin Nightly (docs/nightly.md, docs/RELEASING-NIGHTLY.md) through the build slot and collects the assets in
# build-out/nightly/<tag>/. The plain app only, never Friends.
#   tools/nightly/build.sh [--only android,ios,desktop] [--import DIR] [--dry-run] [--date YYYYMMDD] [--next X.Y.Z]
# --import DIR   copies finished assets (a Windows or Linux desktop build from the PC, already named
#                YorinNightly_<ver>_<os>_<arch>.*) into the release folder.
# --dry-run      prints the commands and writes nothing.
# Writes build-out/nightly/<tag>/version.env (the values of version.sh) for feeds.mjs and publish.sh.
#
# What the platforms provide (the contract; see docs/RELEASING-NIGHTLY.md):
#   Android  ./gradlew -Pshiori.social=false -Pyorin.nightly=true -Pyorin.nightly.versionName=<ver>
#            -Pyorin.nightly.versionCode=<code> :app:assembleRelease  (override the task with YORIN_ANDROID_TASK);
#            app id app.yorin.nightly, signed with the release key (only on this Mac, so YORIN_LOCAL=1);
#            apps/android/app/build/outputs/apk/release/app-{universal,arm64-v8a,armeabi-v7a}-release.apk
#   The Flutter app is the default (apps/flutter, flavor nightly, in place over the native Nightly:
#            same ids and key, build number yyMMddNN); YORIN_NIGHTLY_APP=native builds the native apps instead. Same asset names.
#   iOS      apps/ios/scripts/build-ipas.sh YorinNightly with YORIN_NIGHTLY_VERSION=<next> (MARKETING_VERSION),
#            YORIN_NIGHTLY_BUILD=<code> (CURRENT_PROJECT_VERSION), YORIN_NIGHTLY_LABEL=<ver>; writes build-out/ios/YorinNightly.ipa
#   Desktop  pnpm tauri build --config src-tauri/tauri.nightly.conf.json (+ a generated {"version": <ver>} config),
#            macOS arm64 and x64 here (.dmg and the signed .app.tar.gz)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
only="android,ios,desktop" import="" dry=0 vargs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --only) only="$2"; shift 2 ;;
    --import) import="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --date|--next) vargs+=("$1" "$2"); shift 2 ;;
    *) echo "usage: build.sh [--only android,ios,desktop] [--import DIR] [--dry-run] [--date YYYYMMDD] [--next X.Y.Z]" >&2; exit 2 ;;
  esac
done
for p in ${only//,/ }; do case "$p" in android|ios|desktop|none) ;; *) echo "build.sh: unknown platform $p" >&2; exit 2 ;; esac; done
want() { [[ ",$only," == *",$1,"* ]]; }

eval "$("$here/version.sh" ${vargs[@]+"${vargs[@]}"})"
NIGHTLY_DATE_LABEL="${NIGHTLY_DATE:0:4}-${NIGHTLY_DATE:4:2}-${NIGHTLY_DATE:6:2} · $(git -C "$root" rev-parse --short HEAD)"   # About: "Nightly 2026-12-09 · abc1234"
out="$root/build-out/nightly/$NIGHTLY_TAG"
slot="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)/yorin-build-slot"
echo "Nightly $NIGHTLY_VERSION (code $NIGHTLY_VERSION_CODE), tag $NIGHTLY_TAG -> $out"

run() {
  if [ "$dry" = 1 ]; then printf '+'; printf ' %q' "$@"; printf '\n'; else "$@"; fi
}

# The Flutter app (default) instead of the native ones (YORIN_NIGHTLY_APP=native).
flutter_app=0; [ "${YORIN_NIGHTLY_APP:-flutter}" = flutter ] && flutter_app=1
fl="$root/apps/flutter"
last_native_nightly=26122201   # the newest native Nightly ever published (nightly-20261222, yyMMddNN); the Flutter one must be above it
fdefs=(--dart-define=YORIN_NIGHTLY=true "--dart-define=YORIN_NIGHTLY_LABEL=$NIGHTLY_VERSION" --dart-define=YORIN_UPDATE_REPO=yorinapp/yorin-nightly)
[ ! -f "$fl/dart_defines.local.json" ] || fdefs+=(--dart-define-from-file=dart_defines.local.json)
fdefs_ios=("${fdefs[@]}" --dart-define=YORIN_URL_SCHEME=yorin-nightly --dart-define=YORIN_BUNDLE_ID=app.yorin.ios.nightly)
fdefs+=(--dart-define=YORIN_URL_SCHEME=yorinnightly --dart-define=YORIN_BUNDLE_ID=app.yorin.nightly)
if [ "$flutter_app" = 1 ] && [ "$dry" = 0 ] && [ "$NIGHTLY_VERSION_CODE" -le "$last_native_nightly" ]; then
  echo "build.sh: build number $NIGHTLY_VERSION_CODE isn't above the last native Nightly ($last_native_nightly)" >&2; exit 1
fi

if [ "$dry" = 0 ]; then
  if [ -n "$(git -C "$root" status --porcelain)" ]; then echo "build.sh: the working tree isn't clean (docs/nightly.md, step 1)" >&2; exit 1; fi
  [ -x "$slot" ] || { echo "build.sh: $slot missing (cp tools/build-slot.sh there)" >&2; exit 1; }
  mkdir -p "$out"
  printf '%s\n' "NIGHTLY_NEXT=$NIGHTLY_NEXT" "NIGHTLY_VERSION=$NIGHTLY_VERSION" "NIGHTLY_DATE=$NIGHTLY_DATE" \
    "NIGHTLY_N=$NIGHTLY_N" "NIGHTLY_VERSION_CODE=$NIGHTLY_VERSION_CODE" "NIGHTLY_TAG=$NIGHTLY_TAG" \
    "NIGHTLY_COMMIT=$(git -C "$root" rev-parse --short HEAD)" > "$out/version.env"
fi

if want android; then
  echo "== Android (built unsigned, on the PC when it answers; signed here)"
  # No YORIN_LOCAL: yorin-build-slot lets this one release build go to the PC (-Pyorin.nightly.unsigned=true) and
  # fetches all the APKs back. The release key is only on this Mac, so signing happens below.
  if [ "$flutter_app" = 1 ]; then
    # The universal APK, then one per ABI, all with the same versionCode (no Flutter ABI offset) like native's.
    fbuild="export PATH=/opt/homebrew/bin:\$PATH; cd '$fl' && flutter build apk --release --flavor nightly --build-name '$NIGHTLY_VERSION' --build-number '$NIGHTLY_VERSION_CODE' ${fdefs[*]} -P yorin.inPlace=true"
    run env YORIN_LOCAL=1 YORIN_SLOT_NEED=3.5 "$slot" android bash -c "$fbuild && $fbuild --split-per-abi -P force-version-code-ignoring-abi=true"
    apks="$fl/build/app/outputs/flutter-apk"
  else
  run env YORIN_REMOTE_FETCH_FILES='*.apk output-metadata.json' "$slot" android bash -c "cd '$root/apps/android' && ./gradlew -q -Pshiori.social=false -Pyorin.nightly=true -Pyorin.nightly.unsigned=true -Pyorin.nightly.versionName='$NIGHTLY_VERSION' -Pyorin.nightly.versionCode='$NIGHTLY_VERSION_CODE' ${YORIN_ANDROID_TASK:-:app:assembleRelease}"
  apks="$root/apps/android/app/build/outputs/apk/release"
  fi
  # The release key (RELEASING-SHIORI.md): ~/.yorin/android-release.keystore. Not ~/.android/debug.keystore, which on
  # this Mac is another key (nightly-20261214 was signed with it by mistake, so older Nightlies couldn't update).
  ks="${YORIN_ANDROID_KEYSTORE:-$HOME/.yorin/android-release.keystore}"
  release_cert=b6584c67cf96a6b794b9bf52ba297c5b0b6376a2bdd0924157ed5fe067d0e2ab   # Yorin, Yorin Nightly, the add-on
  bt=""
  for d in "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/build-tools/*; do [ ! -x "$d/apksigner" ] || bt="$d"; done
  if [ "$dry" = 0 ]; then
    [ -n "$bt" ] || { echo "build.sh: no apksigner under \$ANDROID_HOME/build-tools" >&2; exit 1; }
    [ -f "$ks" ] || { echo "build.sh: release keystore $ks missing (it is only on the Mac)" >&2; exit 1; }
    # What the regular app is signed with: the keystore's own certificate.
    want_cert="$(keytool -list -v -keystore "$ks" -storepass "${YORIN_ANDROID_STOREPASS:-android}" -alias "${YORIN_ANDROID_KEYALIAS:-androiddebugkey}" 2>/dev/null | sed -n 's/^[[:space:]]*SHA256:[[:space:]]*//p' | head -1 | tr -d ':' | tr 'A-F' 'a-f')"
    [ -n "$want_cert" ] || { echo "build.sh: can't read the certificate from $ks" >&2; exit 1; }
    [ "$want_cert" = "$release_cert" ] || { echo "build.sh: $ks holds certificate $want_cert, not Yorin's release key $release_cert" >&2; exit 1; }
  else
    bt="\$ANDROID_HOME/build-tools/<latest>"; want_cert="<keystore certificate sha256>"
  fi
  for pair in universal:universal arm64-v8a:arm64 armeabi-v7a:armeabi-v7a; do
    abi="${pair%%:*}" dest="$out/YorinNightly-$NIGHTLY_VERSION-${pair##*:}.apk"
    src="$apks/app-$abi-release-unsigned.apk"
    if [ "$dry" = 0 ] && [ ! -f "$src" ]; then src="$apks/app-$abi-release.apk"; fi
    if [ "$flutter_app" = 1 ]; then
      if [ "$abi" = universal ]; then src="$apks/app-nightly-release.apk"; else src="$apks/app-$abi-nightly-release.apk"; fi
    fi
    [ "$dry" = 1 ] || [ -f "$src" ] || { echo "build.sh: no unsigned APK for $abi in $apks" >&2; exit 1; }
    run "$bt/zipalign" -f -p 4 "$src" "$dest"
    run "$bt/apksigner" sign --ks "$ks" --ks-pass "pass:${YORIN_ANDROID_STOREPASS:-android}" \
      --ks-key-alias "${YORIN_ANDROID_KEYALIAS:-androiddebugkey}" "$dest"
    if [ "$dry" = 1 ]; then
      echo "+ $bt/apksigner verify --print-certs $dest   # the SHA-256 must equal $want_cert"
    else
      got="$("$bt/apksigner" verify --print-certs "$dest" | sed -n 's/^.*[Ss]igner.*certificate SHA-256 digest: *//p' | head -1)"
      [ "$got" = "$want_cert" ] || { echo "build.sh: $dest is signed with $got, not the release key $want_cert" >&2; exit 1; }
      rm -f "$dest.idsig"
    fi
  done
fi

if want ios; then
  echo "== iOS"
  if [ "$flutter_app" = 1 ]; then
    # Yorin Nightly's bundle id and name, the extension runtime linked in (a release without it loses "Extensions on
    # this iPhone"), an unsigned build like native's (SideStore signs it), then the identity check.
    ibuild="export PATH=/opt/homebrew/bin:\$PATH; cd '$fl' && tool/ios_identity.sh nightly && tool/ios-runtime-release.sh && flutter build ios --release --no-codesign --build-name '$NIGHTLY_NEXT' --build-number '$NIGHTLY_VERSION_CODE' ${fdefs_ios[*]}; rc=\$?; tool/ios_identity.sh dev; exit \$rc"
    run env YORIN_SLOT_NEED=3.5 "$slot" ios bash -c "$ibuild"
    run bash -c "t=\$(mktemp -d) && mkdir \$t/Payload && cp -R '$fl/build/ios/iphoneos/Runner.app' \$t/Payload/ && (cd \$t && zip -qry '$out/YorinNightly.ipa' Payload) && rm -rf \$t"
    run "$fl/tool/check_ipa_identity.sh" "$out/YorinNightly.ipa" "$((last_native_nightly + 1))"
  else
  run env YORIN_NIGHTLY_VERSION="$NIGHTLY_NEXT" YORIN_NIGHTLY_BUILD="$NIGHTLY_VERSION_CODE" YORIN_NIGHTLY_LABEL="$NIGHTLY_VERSION" \
    "$slot" ios "$root/apps/ios/scripts/build-ipas.sh" YorinNightly
  run cp "$root/build-out/ios/YorinNightly.ipa" "$out/YorinNightly.ipa"
  fi
fi

if want desktop; then
  echo "== Desktop (macOS arm64 and x64 here, Windows on the PC)"
  d="$root/apps/desktop"
  key="$HOME/.yorin/desktop-updater.key"   # a path only: Tauri reads the key, this script never does
  [ "$dry" = 1 ] || [ -f "$key" ] || { echo "build.sh: $key missing; the updater bundles can't be signed" >&2; exit 1; }
  ver_conf="{\"version\":\"$NIGHTLY_VERSION\"}"
  for pair in aarch64-apple-darwin:arm64:arm64 x86_64-apple-darwin:x64:amd64; do
    IFS=: read -r triple arch mpv <<< "$pair"
    run "$slot" desktop bash -c "cd '$d' && scripts/fetch-libmpv.sh $mpv && corepack pnpm install --frozen-lockfile && YORIN_NIGHTLY_LABEL='$NIGHTLY_DATE_LABEL' TAURI_SIGNING_PRIVATE_KEY='$key' TAURI_SIGNING_PRIVATE_KEY_PASSWORD=\"\${TAURI_SIGNING_PRIVATE_KEY_PASSWORD:-}\" CARGO_BUILD_JOBS=4 corepack pnpm tauri build --target $triple --bundles app,dmg --ci --config src-tauri/tauri.libmpv.conf.json --config src-tauri/tauri.nightly.conf.json --config '$ver_conf'"
    bundle="$d/target/$triple/release/bundle"
    base="YorinNightly_${NIGHTLY_VERSION}_macos_$arch"
    if [ "$dry" = 1 ]; then
      echo "+ cp $bundle/dmg/*.dmg $out/$base.dmg; cp $bundle/macos/*.app.tar.gz{,.sig} -> $out/$base.app.tar.gz{,.sig}"
    else
      cp "$(ls "$bundle"/dmg/*.dmg)" "$out/$base.dmg"
      cp "$(ls "$bundle"/macos/*.app.tar.gz)" "$out/$base.app.tar.gz"
      cp "$(ls "$bundle"/macos/*.app.tar.gz.sig)" "$out/$base.app.tar.gz.sig"
    fi
  done

  # Windows: built on the PC through tools/remote-build.sh (the desktop lane is sent there for this one call) WITHOUT the
  # updater key; the installer comes back and is signed here with `tauri signer sign`. If the PC isn't set up or
  # doesn't answer, build it yourself and use --import.
  if [ "$dry" = 0 ] && ! "$root/tools/remote-build.sh" check >/dev/null 2>&1; then
    echo "build.sh: the Windows PC doesn't answer; skipping Windows (build it there and use --import)" >&2
  else
    win="YorinNightly_${NIGHTLY_VERSION}_windows_x64-setup.exe"
    # Node 25+ no longer ships corepack: without it, run the pnpm that package.json pins through npx.
    pm_spec="$(node -p "require('$d/package.json').packageManager")"
    inner="if command -v corepack >/dev/null; then pm='corepack pnpm'; else pm='npx --yes $pm_spec'; fi; scripts/fetch-libmpv.sh windows-x64 && \$pm install --frozen-lockfile && YORIN_NIGHTLY_LABEL='$NIGHTLY_DATE_LABEL' CARGO_BUILD_JOBS=4 \$pm tauri build --bundles nsis --ci --config src-tauri/tauri.libmpv-windows.conf.json --config src-tauri/tauri.nightly.conf.json --config '$ver_conf' --config '{\"bundle\":{\"createUpdaterArtifacts\":false}}'"
    (cd "$d" && run "$root/tools/remote-build.sh" --fetch target/release/bundle/nsis bash -c "$inner")
    if [ "$dry" = 1 ]; then
      echo "+ cp '$d/target/release/bundle/nsis/Yorin Nightly_${NIGHTLY_VERSION}_x64-setup.exe' $out/$win"
      echo "+ corepack pnpm tauri signer sign -f $key $out/$win   # writes $win.sig"
    else
      # The bundle folder keeps older nightlies' installers: take this version's.
      cp "$d/target/release/bundle/nsis/Yorin Nightly_${NIGHTLY_VERSION}_x64-setup.exe" "$out/$win"
      # `tauri signer sign` reads TAURI_SIGNING_PRIVATE_KEY as the key itself, not a path: pass the file with -f.
      (cd "$d" && env -u TAURI_SIGNING_PRIVATE_KEY corepack pnpm tauri signer sign -f "$key" \
        -p "${TAURI_SIGNING_PRIVATE_KEY_PASSWORD:-}" "$out/$win" >/dev/null)
      [ -f "$out/$win.sig" ] || { echo "build.sh: tauri signer sign wrote no $win.sig" >&2; exit 1; }
    fi
  fi
fi

if [ -n "$import" ]; then
  echo "== Import $import"
  run cp "$import"/YorinNightly_* "$out/"
fi
[ "$dry" = 1 ] || ls -l "$out"
