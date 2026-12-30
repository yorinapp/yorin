#!/bin/bash
# In a git worktree (.claude/worktrees/<task>), links the git-ignored build config the app reads at build time from
# the main checkout, so a worktree build has the same Yorin account, League and TMDB setup as the main one:
#
#   Config/Account.local.xcconfig   (Yorin account: AccountController.api is nil without it)
#   Config/Friends.local.xcconfig   (League backend, YorinFriends)
#   Secrets.xcconfig                (TMDB)
#
# A file this checkout already has is left alone; nothing is copied or printed, only symlinked (the links are
# git-ignored like the files). Run by build-ipas.sh; run it by hand before building a worktree from Xcode.
set -euo pipefail

ios="$(cd "$(dirname "$0")/.." && pwd)"
common="$(git -C "$ios" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
[ -n "$common" ] || exit 0
main_ios="$(dirname "$common")/apps/ios"
[ "$(cd "$main_ios" 2>/dev/null && pwd)" != "$ios" ] || exit 0

for rel in Config/Account.local.xcconfig Config/Friends.local.xcconfig Secrets.xcconfig; do
  if [ ! -e "$ios/$rel" ] && [ -f "$main_ios/$rel" ]; then
    ln -s "$main_ios/$rel" "$ios/$rel"
    echo "linked $rel from the main checkout"
  fi
done
