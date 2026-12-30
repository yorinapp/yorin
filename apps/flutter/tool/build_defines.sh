#!/usr/bin/env bash
# Writes the git-ignored dart-define files the Flutter app is built with, from the same git-ignored xcconfigs the
# native iPhone app reads at build time, so both apps talk to the same backends. Values are never printed.
#
#   tool/build_defines.sh            writes apps/flutter/dart_defines.local.json         (plain Yorin)
#                                    and   apps/flutter/dart_defines.friends.local.json  (YorinFriends: + League)
#
# Then build or run with the file:
#   flutter run --dart-define-from-file=dart_defines.local.json
#   flutter run --flavor friends -t lib/main_friends.dart --dart-define-from-file=dart_defines.friends.local.json
#
# Sources (as Config/Plain.xcconfig and Config/Friends.xcconfig include them):
#   apps/ios/Config/Account.local.xcconfig   YORIN_ACCOUNT_URL, YORIN_ACCOUNT_KEY   (Yorin account, both builds)
#   apps/ios/Secrets.xcconfig                TMDB_READ_TOKEN                        (both builds)
#   apps/ios/Config/Friends.local.xcconfig   FRIENDS_SUPABASE_URL, FRIENDS_SUPABASE_KEY (Friends file only)
# Each file is taken from this checkout when it is there, else from the main checkout (found through
# `git --git-common-dir`; worktrees under .claude/worktrees have no git-ignored files). YORIN_IOS_DIR overrides
# where apps/ios is; YORIN_DEFINES_OUT overrides the output folder. A missing file leaves its keys empty, and the
# app then hides what needs them (as native does).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
flutter_dir="$(cd "$here/.." && pwd)"
out_dir="${YORIN_DEFINES_OUT:-$flutter_dir}"

ios_dirs=()
if [ -n "${YORIN_IOS_DIR:-}" ]; then
  ios_dirs+=("$YORIN_IOS_DIR")
else
  ios_dirs+=("$flutter_dir/../ios")
  common="$(git -C "$flutter_dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -n "$common" ]; then
    main="$(dirname "$common")"
    [ -d "$main/apps/ios" ] && ios_dirs+=("$main/apps/ios")
  fi
fi

# The first existing copy of a file under one of the apps/ios folders (empty when none).
find_file() {
  local rel="$1" dir
  for dir in "${ios_dirs[@]}"; do
    if [ -f "$dir/$rel" ]; then
      printf '%s' "$dir/$rel"
      return
    fi
  done
}

account="$(find_file Config/Account.local.xcconfig)"
secrets="$(find_file Secrets.xcconfig)"
friends="$(find_file Config/Friends.local.xcconfig)"

python3 -I - "$out_dir" "$account" "$secrets" "$friends" <<'PY'
import json, os, re, sys

out_dir, account, secrets, friends = sys.argv[1:5]

def parse(path):
    """KEY = value lines of an xcconfig, as Xcode reads them: `//` starts a comment, `$()` expands to nothing."""
    values = {}
    if not path:
        return values
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            line = line.split("//", 1)[0].strip()
            if not line or line.startswith("#"):
                continue
            match = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)(\[[^\]]*\])?\s*=\s*(.*)$", line)
            if not match or match.group(2):
                continue
            values[match.group(1)] = match.group(3).replace("$()", "").strip()
    return values

def pick(values, *keys):
    return {key: values.get(key, "") for key in keys}

plain = {}
plain.update(pick(parse(account), "YORIN_ACCOUNT_URL", "YORIN_ACCOUNT_KEY"))
plain.update(pick(parse(secrets), "TMDB_READ_TOKEN"))
friends_defines = dict(plain)
friends_defines.update(pick(parse(friends), "FRIENDS_SUPABASE_URL", "FRIENDS_SUPABASE_KEY"))
friends_defines["YORIN_SOCIAL"] = "true"

def write(name, defines):
    path = os.path.join(out_dir, name)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(defines, handle, indent=2, sort_keys=True)
        handle.write("\n")
    state = ", ".join(f"{key} {'set' if value else 'empty'}" for key, value in sorted(defines.items()))
    print(f"{name}: {state}")

write("dart_defines.local.json", plain)
write("dart_defines.friends.local.json", friends_defines)
PY
