#!/usr/bin/env bash
# Keeps the Mac's disk from filling up during builds. The build slot runs this before every job (it is installed as
# <common-dir>/yorin-disk-guard); it does nothing while more than YORIN_DISK_MIN GB (default 30) are free. Below that it
# deletes only rebuildable build output, in this order, until YORIN_DISK_TARGET GB (default 50) are free:
#   1. Xcode's DerivedData (~/Library/Developer/Xcode/DerivedData)
#   2. unavailable simulators
#   3. build output in worktrees under .claude/worktrees that nothing touched in the last 2 hours
#      (apps/ios/build*, apps/android/**/build, apps/android/app/.cxx, apps/desktop/target, apps/flutter/build)
#   4. the same in the main checkout, if idle for 2 hours
#   5. Yorin Dev's DerivedData (~/Library/Caches/yorin-ios-dev/DerivedData), then the rest of the worktrees' output
# Never deletes source, commits, worktrees, Gradle/Cargo/pub caches or anything outside these folders.
#   tools/disk-guard.sh            check and clean if needed
#   tools/disk-guard.sh --report   show free space and what each step would free, delete nothing
set -uo pipefail
min="${YORIN_DISK_MIN:-30}"
target="${YORIN_DISK_TARGET:-50}"
[ "$(uname)" = Darwin ] || exit 0
common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
root="$(dirname "$common")"

free_gb() { df -g / | awk 'NR==2 {print $4}'; }
report=""; [ "${1:-}" = "--report" ] && report=1
f="$(free_gb)"
[ -z "$report" ] && [ "$f" -ge "$min" ] && exit 0

# One cleaner at a time; a second build just goes on.
lock="$common/yorin-disk-guard.lock"
if ! mkdir "$lock" 2>/dev/null; then
  # A lock left by a crashed run (older than an hour) is taken over.
  [ -n "$(find "$lock" -maxdepth 0 -mmin +60 2>/dev/null)" ] || exit 0
fi
trap 'rmdir "$lock" 2>/dev/null' EXIT

say() { echo "disk-guard: $*" >&2; }
size() { du -sg "$@" 2>/dev/null | awk '{s+=$1} END {print s+0}'; }
zap() { # zap <label> <paths...>
  local label="$1"; shift
  local paths=() p
  for p in "$@"; do [ -e "$p" ] && paths+=("$p"); done
  [ ${#paths[@]} -gt 0 ] || return 0
  if [ -n "$report" ]; then say "$label: $(size "${paths[@]}") GB"; return 0; fi
  [ "$(free_gb)" -ge "$target" ] && return 0
  rm -rf "${paths[@]}"
  say "$label deleted, $(free_gb) GB free"
}
outputs() { # build output folders of one checkout
  local w="$1"
  ls -d "$w"/apps/ios/build* "$w"/apps/android/app/.cxx "$w"/apps/desktop/target "$w"/apps/flutter/build 2>/dev/null
  find "$w/apps/android" -maxdepth 3 -type d -name build -not -path "*/src/*" 2>/dev/null
}
idle() { # true when nothing under the checkout (sources and build output) changed in the last 2 hours
  [ -z "$(find "$1" -maxdepth 4 -newermt '-2 hours' -not -path '*/.git*' -print -quit 2>/dev/null)" ]
}

[ -z "$report" ] && say "only $f GB free (below $min): deleting rebuildable build output"
zap "Xcode DerivedData" "$HOME/Library/Developer/Xcode/DerivedData"
if [ -z "$report" ] && [ "$(free_gb)" -lt "$target" ]; then xcrun simctl delete unavailable >/dev/null 2>&1; fi
for w in "$root"/.claude/worktrees/*/; do
  w="${w%/}"; idle "$w" || continue
  # shellcheck disable=SC2046
  zap "build output of idle worktree $(basename "$w")" $(outputs "$w")
done
idle "$root" && zap "build output of the main checkout" $(outputs "$root")
zap "Yorin Dev DerivedData" "$HOME/Library/Caches/yorin-ios-dev/DerivedData"
for w in "$root"/.claude/worktrees/*/; do
  w="${w%/}"
  # A build still running in the slot keeps its folders.
  "$common/yorin-build-slot" status 2>/dev/null | grep -q "$(basename "$w")" && continue
  zap "build output of worktree $(basename "$w")" $(outputs "$w")
done
[ -z "$report" ] && say "done: $(free_gb) GB free"
[ -n "$report" ] && say "$(free_gb) GB free now"
exit 0
