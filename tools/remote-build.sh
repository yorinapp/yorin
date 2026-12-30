#!/usr/bin/env bash
# Run a build or test on another machine (the Windows PC) instead of this Mac.
#
# Sends a snapshot of this worktree with git (commits plus uncommitted and untracked files; ignored files stay
# behind, except the Flutter account config, sent separately), checks it out there in a build folder kept per
# worktree (so builds stay incremental), runs the command through that machine's yorin-build-slot (its own lanes and
# memory checks), streams the output back and exits with the command's exit code. Files the command writes under /private/tmp/claude-* (session scratch logs) are copied
# back afterwards. yorin-build-slot calls this by itself for the lanes in YORIN_REMOTE_LANES when the PC is reachable.
#
#   remote-build.sh [--fetch PATH]... <command...>   PATH (relative to the current folder) is copied back afterwards
#   remote-build.sh check                            is the PC reachable, and what does it have?
#
# Config, in ~/.config/yorin/remote-build (KEY=value lines) or the environment (which wins):
#   YORIN_REMOTE_HOST    ssh host, ideally an alias from ~/.ssh/config (e.g. winpc)
#   YORIN_REMOTE_REPO    the yorin clone on that machine, as its Git Bash sees it (e.g. /c/code/yorin)
#   YORIN_REMOTE_LANES   lanes yorin-build-slot sends there (default "android")
#   YORIN_REMOTE_DIR     where the build folders live there (default <repo>-builds)
set -euo pipefail
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/yorin/remote-build"
if [ -f "$cfg" ]; then
  while IFS='=' read -r k v || [ -n "$k" ]; do
    case "$k" in
      YORIN_REMOTE_*)
        v="${v%\"}"; v="${v#\"}"
        [ -z "${!k:-}" ] && export "$k=$v"
        ;;
    esac
  done < "$cfg"
fi
host="${YORIN_REMOTE_HOST:-}"
rrepo="${YORIN_REMOTE_REPO:-}"
if [ -z "$host" ] || [ -z "$rrepo" ]; then
  echo "remote-build: set YORIN_REMOTE_HOST and YORIN_REMOTE_REPO in $cfg" >&2
  exit 2
fi
rdir="${YORIN_REMOTE_DIR:-$rrepo-builds}"
url="${YORIN_REMOTE_GIT_URL:-$host:$rrepo}"
read -r -a runner <<< "${YORIN_REMOTE_SSH:-ssh -o BatchMode=yes -o ConnectTimeout=5 $host}"
q() { printf '%q ' "$@"; }

if [ "${1:-}" = check ]; then
  "${runner[@]}" bash -s <<CHECK
cd $(q "$rrepo") || { echo "no repo at $rrepo"; exit 1; }
echo "repo:    \$(pwd) (\$(git rev-parse --abbrev-ref HEAD) \$(git rev-parse --short HEAD))"
for t in git java python3 python cargo node pnpm just; do printf '%-8s %s\n' "\$t:" "\$(command -v \$t || echo missing)"; done
slot="\$(git rev-parse --path-format=absolute --git-common-dir)/yorin-build-slot"
if [ -x "\$slot" ]; then "\$slot" status; else echo "yorin-build-slot: not installed (cp tools/build-slot.sh .git/yorin-build-slot)"; fi
CHECK
  exit
fi

fetch=()
while [ "${1:-}" = --fetch ]; do fetch+=("$2"); shift 2; done
[ $# -gt 0 ] || { echo "usage: remote-build.sh [--fetch PATH]... <command...> | check" >&2; exit 2; }

top="$(git rev-parse --show-toplevel)"
rel="$(git rev-parse --show-prefix)"
case "$top" in */.claude/worktrees/*) name="${top##*/}" ;; *) name="main" ;; esac
wt="$rdir/$name"

idx=""
rec=""
cleanup() { rm -f ${idx:+"$idx"} ${rec:+"$rec"}; }
trap cleanup EXIT
# Visible in the dev monitor while it runs (own folder: yorin-build-slot never reads it, the job uses PC memory).
gitdir="$(git rev-parse --path-format=absolute --git-common-dir)"
if [ -d "$gitdir/yorin-slots" ]; then
  mkdir -p "$gitdir/yorin-slots/remote"
  rec="$gitdir/yorin-slots/remote/$$"
  python3 - "$rec" "$name" "$top" "$$" "$*" <<'PY' 2>/dev/null || rec=""
import json, sys, time
path, name, cwd, pid, cmd = sys.argv[1:6]
open(path, "w").write(json.dumps({"lane": "pc", "need": 0, "cmd": cmd[:90], "where": name, "cwd": cwd,
                                  "pid": int(pid), "start": time.time()}))
PY
fi

# Snapshot of the working tree, without touching the real index, the stash or any branch.
idx="$(mktemp)"
cp "$(git rev-parse --git-path index)" "$idx"
GIT_INDEX_FILE="$idx" git add -A
tree="$(GIT_INDEX_FILE="$idx" git write-tree)"
commit="$(git commit-tree "$tree" -p HEAD -m "remote build snapshot ($name)")"
git push -q "$url" "$commit:refs/remote-build/$name/$commit"

# The Flutter app's account config (git-ignored dart_defines*.local.json, written from the git-ignored xcconfigs that
# only this Mac has) goes over ssh stdin to a staging folder next to the build folders; the build copy picks it up
# after checkout, so an APK built there signs in like one built here. Values are never printed.
defines_stage="$rdir/.defines/$name"
fl="$top/apps/flutter"
if [ -f "$fl/tool/build_defines.sh" ]; then
  bash "$fl/tool/build_defines.sh" >/dev/null 2>&1 || echo "remote-build: apps/flutter/tool/build_defines.sh failed" >&2
fi
defines=()
for f in dart_defines.local.json dart_defines.friends.local.json; do [ -f "$fl/$f" ] && defines+=("$f"); done
if [ ${#defines[@]} -gt 0 ]; then
  tar -C "$fl" -cf - "${defines[@]}" | "${runner[@]}" "mkdir -p $(q "$defines_stage") && tar -C $(q "$defines_stage") -xf -" \
    || echo "remote-build: could not send the Flutter account config (the build there has no Yorin account)" >&2
fi

# This worktree's absolute path becomes the remote build folder; scratch files come back afterwards.
args=()
for a in "$@"; do args+=("${a//$top/$wt}"); done
scratch=()
while IFS= read -r p; do
  [ -n "$p" ] && scratch+=("$p")
done < <(printf '%s\n' "$@" | grep -oE "/private/tmp/claude-[^ '\";|&)<>]+" | sort -u || true)


mkdirs=""
for p in ${scratch[@]+"${scratch[@]}"}; do mkdirs+="mkdir -p $(q "$(dirname "$p")"); "; done
set +e
"${runner[@]}" bash -s <<RUN
repo=$(q "$rrepo"); wt=$(q "$wt"); commit=$commit
mkdir -p "\$(dirname "\$wt")"
if [ ! -e "\$wt/.git" ]; then git -C "\$repo" worktree add -q --detach "\$wt" \$commit || exit 90; fi
cd "\$wt" || exit 90
git checkout -q --force --detach \$commit && git clean -q -fd || exit 90
# Branches from before the Windows torrent-engine fix (android/windows-build) get it in this build copy only.
t=apps/android/torrent-core/build-android.sh
if [ -f "\$t" ] && ! grep -q windows-x86_64 "\$t" && git -C "\$repo" cat-file -e refs/yorin/windows-fix 2>/dev/null; then
  git -C "\$repo" show "refs/yorin/windows-fix:\$t" > "\$t"
  sed -i 's#commandLine(listOf(script.get().asFile.absolutePath, out.absolutePath) + abis.get())#commandLine(listOf(System.getenv("YORIN_BASH") ?: "bash", script.get().asFile.absolutePath, out.absolutePath) + abis.get())#' apps/android/app/build.gradle.kts
  echo "remote-build: added the Windows torrent-engine fix to the PC copy (this branch does not have it yet)" >&2
fi
for f in apps/android/local.properties apps/android/account.local.properties; do
  if [ -f "\$repo/\$f" ] && [ ! -f "\$f" ]; then cp "\$repo/\$f" "\$f"; fi
done
stage=$(q "$defines_stage")
if [ -d apps/flutter ] && [ -d "\$stage" ]; then
  for f in "\$stage"/dart_defines*.local.json; do if [ -f "\$f" ]; then cp "\$f" apps/flutter/; fi; done
fi
git -C "\$repo" for-each-ref --format='%(refname)' refs/remote-build/$name/ | while read -r r; do
  if [ "\$r" != "refs/remote-build/$name/\$commit" ]; then git -C "\$repo" update-ref -d "\$r"; fi
done
$mkdirs
cd "./"$(q "$rel")
echo "remote-build: on \$(hostname) in \$wt" >&2
slot="\$(git rev-parse --path-format=absolute --git-common-dir)/yorin-build-slot"
if [ -x "\$slot" ]; then YORIN_LOCAL=1 YORIN_SLOT_FROM=mac YORIN_SLOT_WHERE=$(q "$name") "\$slot" $(q "${args[@]}") </dev/null; else $(q "${args[@]}") </dev/null; fi
RUN
code=$?
set -e

# Copy back scratch files and --fetch paths.
for p in ${scratch[@]+"${scratch[@]}"}; do
  mkdir -p "$(dirname "$p")"
  if "${runner[@]}" cat "$(q "$p")" > "$p.remote-tmp" 2>/dev/null; then mv "$p.remote-tmp" "$p"; else rm -f "$p.remote-tmp"; fi
done
for p in ${fetch[@]+"${fetch[@]}"}; do
  "${runner[@]}" tar -C "$(q "$wt/$rel")" -cf - "$(q "$p")" | tar -xf - || echo "remote-build: could not fetch $p" >&2
done
# YORIN_REMOTE_FETCH_TOP (set by yorin-build-slot for assemble builds): folders from the worktree top that replace the
# local copy when the build made them, but only the files matching YORIN_REMOTE_FETCH_FILES (default: the arm64 APKs,
# what the Mac emulator and phones run). One SSH stream over Wi-Fi tops out near 8 MB/s (it waits on round trips),
# so each file comes in YORIN_REMOTE_STREAMS parallel pieces (default 4), zstd-compressed when both sides have it.
files="${YORIN_REMOTE_FETCH_FILES:-*arm64-v8a*.apk output-metadata.json}"
streams="${YORIN_REMOTE_STREAMS:-4}"
zip=""
if command -v zstd >/dev/null 2>&1 && "${runner[@]}" command -v zstd >/dev/null 2>&1; then zip=1; fi
fetch_file() {  # <remote path> <size> <local path>
  local src="$1" size="$2" dst="$3" n="$streams" piece i pids=() ok=0
  [ "$size" -ge $((4 * 1048576)) ] || n=1
  piece=$(( (size + n - 1) / n ))
  for ((i = 0; i < n; i++)); do
    if [ -n "$zip" ]; then
      "${runner[@]}" "tail -c +$((i * piece + 1)) $(q "$src") | head -c $piece | zstd -1 -q -c" < /dev/null | zstd -d -q -c > "$dst.part$i" &
    else
      "${runner[@]}" "tail -c +$((i * piece + 1)) $(q "$src") | head -c $piece" < /dev/null > "$dst.part$i" &
    fi
    pids+=($!)
  done
  for i in "${pids[@]}"; do wait "$i" || ok=1; done
  if [ $ok -eq 0 ]; then
    for ((i = 0; i < n; i++)); do cat "$dst.part$i"; done > "$dst"
    [ "$(wc -c < "$dst" | tr -d ' ')" = "$size" ] || ok=1
  fi
  for ((i = 0; i < n; i++)); do rm -f "$dst.part$i"; done
  return $ok
}
for p in ${YORIN_REMOTE_FETCH_TOP:-}; do
  [ $code -eq 0 ] || break
  list="$("${runner[@]}" "cd $(q "$wt/$p") 2>/dev/null && find . -type f \\( $(for f in $files; do printf -- "-name %s -o " "$(q "$f")"; done) -false \\) -printf '%s %P\\n'")" || continue
  rm -rf "${top:?}/$p" && mkdir -p "$top/$p"
  t0=$SECONDS bad=0
  while read -r size rel_file; do
    [ -n "$rel_file" ] || continue
    mkdir -p "$(dirname "$top/$p/$rel_file")"
    fetch_file "$wt/$p/$rel_file" "$size" "$top/$p/$rel_file" || { bad=1; echo "remote-build: could not copy back $p/$rel_file" >&2; }
  done <<< "$list"
  [ $bad -eq 1 ] || echo "remote-build: copied back $p in $((SECONDS - t0))s ($files; YORIN_REMOTE_FETCH_FILES='*.apk' for all)" >&2
done
exit $code
