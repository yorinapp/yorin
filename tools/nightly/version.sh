#!/usr/bin/env bash
# Prints the nightly version, Android versionCode and tag as KEY=value lines (eval-able):
#   NIGHTLY_NEXT=0.22.13                       the version the next release will have (patch + 1)
#   NIGHTLY_VERSION=0.22.13-nightly.20261209   (second build of the day: ...20261209.2)
#   NIGHTLY_DATE=20261209
#   NIGHTLY_N=1                                build of the day
#   NIGHTLY_VERSION_CODE=26120901              yyMMddNN, always goes up
#   NIGHTLY_TAG=nightly-20261209               (second build: nightly-20261209-2)
# N comes from the tags of the releases on yorinapp/yorin-nightly (`gh release list`, read-only); a missing repo or
# no gh means N=1. docs/nightly.md, docs/RELEASING-NIGHTLY.md.
#   tools/nightly/version.sh [--date YYYYMMDD] [--next X.Y.Z] [--tags-file FILE]
# --tags-file takes existing tags (one per line) instead of asking GitHub, for tests.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
date_str="$(date +%Y%m%d)" next="" tags_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --date) date_str="$2"; shift 2 ;;
    --next) next="$2"; shift 2 ;;
    --tags-file) tags_file="$2"; shift 2 ;;
    *) echo "usage: version.sh [--date YYYYMMDD] [--next X.Y.Z] [--tags-file FILE]" >&2; exit 2 ;;
  esac
done
[[ "$date_str" =~ ^[0-9]{8}$ ]] || { echo "version.sh: bad date $date_str" >&2; exit 2; }

if [ -z "$next" ]; then
  gradle="$repo_root/apps/android/app/build.gradle.kts"
  cur="$(sed -n 's/^ *versionName = "\(.*\)"/\1/p; s/^ *versionName = if .* else "\(.*\)"$/\1/p' "$gradle" | head -1)"
  cur="${cur%%-*}"
  [[ "$cur" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || { echo "version.sh: can't read versionName (got '$cur'); pass --next" >&2; exit 1; }
  next="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.$((BASH_REMATCH[3] + 1))"
fi

if [ -n "$tags_file" ]; then
  tags="$(cat "$tags_file")"
else
  tags="$(gh release list --repo yorinapp/yorin-nightly --limit 200 --json tagName --jq '.[].tagName' 2>/dev/null || true)"
fi
n=1
while IFS= read -r t; do
  if [ "$t" = "nightly-$date_str" ]; then [ "$n" -ge 2 ] || n=2
  elif [[ "$t" =~ ^nightly-$date_str-([0-9]+)$ ]]; then [ "$n" -gt "${BASH_REMATCH[1]}" ] || n=$((BASH_REMATCH[1] + 1)); fi
done <<< "$tags"
[ "$n" -lt 100 ] || { echo "version.sh: 100 builds in one day" >&2; exit 1; }

version="$next-nightly.$date_str"; tag="nightly-$date_str"
if [ "$n" -gt 1 ]; then version="$version.$n"; tag="$tag-$n"; fi
printf 'NIGHTLY_NEXT=%s\nNIGHTLY_VERSION=%s\nNIGHTLY_DATE=%s\nNIGHTLY_N=%s\nNIGHTLY_VERSION_CODE=%s%02d\nNIGHTLY_TAG=%s\n' \
  "$next" "$version" "$date_str" "$n" "${date_str:2}" "$n" "$tag"
