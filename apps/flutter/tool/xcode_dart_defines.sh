# Sourced by the Runner's "Run Script" build phase (ios/Runner.xcodeproj), just before
# `xcode_backend.sh build`: adds the build config (Yorin account, TMDB, League) to DART_DEFINES, so every Xcode
# build, archive, `flutter build ipa` and `flutter run` has it, with or without `--dart-define-from-file`. The native
# app gets the same values the same way: Info.plist build settings from the git-ignored xcconfigs.
#
# It runs tool/build_defines.sh (which reads apps/ios/Config/Account.local.xcconfig and friends from this checkout or
# the main checkout and writes the git-ignored dart_defines*.local.json), picks the Friends file when FLUTTER_TARGET
# is lib/main_friends.dart, and appends each key the build doesn't already define (a `--dart-define` given on the
# command line wins). Values are never printed. POSIX sh: the phase runs /bin/sh.

yorin_flutter_dir="${SRCROOT:-$(pwd)}/.."
if [ -x "$yorin_flutter_dir/tool/build_defines.sh" ]; then
  "$yorin_flutter_dir/tool/build_defines.sh" >/dev/null 2>&1 || echo "warning: tool/build_defines.sh failed; the build has no Yorin account config"
fi
case "${FLUTTER_TARGET:-}" in
  *main_friends.dart) yorin_defines_file="$yorin_flutter_dir/dart_defines.friends.local.json" ;;
  *) yorin_defines_file="$yorin_flutter_dir/dart_defines.local.json" ;;
esac
if [ -f "$yorin_defines_file" ]; then
  DART_DEFINES="$(/usr/bin/python3 -I "$yorin_flutter_dir/tool/merge_dart_defines.py" "${DART_DEFINES:-}" "$yorin_defines_file")"
  export DART_DEFINES
fi
# Loud, not silent: a build without the account says "Accounts aren't set up in this build" and can't sign in.
if ! /usr/bin/python3 -I -c 'import base64, sys
sys.exit(0 if any(base64.b64decode(e).decode("utf-8", "replace").startswith("YORIN_ACCOUNT_URL=") and len(base64.b64decode(e)) > 18 for e in sys.argv[1].split(",") if e) else 1)' "${DART_DEFINES:-}" 2>/dev/null; then
  echo "warning: no YORIN_ACCOUNT_URL in this build: Yorin account sign-in is off (see apps/flutter/README.md, Build config)"
fi
unset yorin_flutter_dir yorin_defines_file
