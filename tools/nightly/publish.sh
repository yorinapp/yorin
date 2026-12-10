#!/usr/bin/env bash
# Publishes a built nightly to yorinapp/yorin-nightly (docs/RELEASING-NIGHTLY.md). Maintainer-run, or on request.
#   tools/nightly/publish.sh --confirm [--tag TAG] [--dry-run]
# Refuses to run without --confirm. --dry-run prints every command and changes nothing (it still needs --confirm).
# Creates the release (assets, notes.md, latest.json, marked latest), then merges the Yorin Nightly app entry into
# yorinapp/yorin-ios sidestore/yorin.json (clone in build-out/nightly/ios-repo, plain push, never forced) and pushes the
# icon to yorin-nightly's main (clone in build-out/nightly/repo), all as Yorin <yorinapp@users.noreply.github.com>.
# Never use the GitHub web UI or API contents calls for the commit: they carry the account's real email.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
repo=yorinapp/yorin-nightly
confirm=0 dry=0 tag=""
while [ $# -gt 0 ]; do
  case "$1" in
    --confirm) confirm=1; shift ;;
    --dry-run) dry=1; shift ;;
    --tag) tag="$2"; shift 2 ;;
    *) echo "usage: publish.sh --confirm [--tag TAG] [--dry-run]" >&2; exit 2 ;;
  esac
done
[ "$confirm" = 1 ] || { echo "publish.sh: this publishes a public release on $repo. Pass --confirm to go on (and --dry-run to only see the commands)." >&2; exit 1; }

nightly="$root/build-out/nightly"
if [ -z "$tag" ]; then
  for d in "$nightly"/nightly-*; do [ ! -d "$d" ] || { [ -z "$tag" ] || [ "$d" -nt "$nightly/$tag" ]; } && tag="${d##*/}"; done
fi
[ -n "$tag" ] || { echo "publish.sh: no build in $nightly; run just nightly" >&2; exit 1; }
out="$nightly/$tag"
for f in version.env notes.md latest.json; do [ -f "$out/$f" ] || { echo "publish.sh: $out/$f missing; run just nightly" >&2; exit 1; }; done
[ -f "$out/sidestore/yorin-nightly-app.json" ] || echo "publish.sh: no SideStore entry (iOS not built); the SideStore source stays as it is"
# shellcheck disable=SC1091
. "$out/version.env"

run() { if [ "$dry" = 1 ]; then printf '+'; printf ' %q' "$@"; printf '\n'; else "$@"; fi; }

assets=()
for f in "$out"/YorinNightly*; do assets+=("$f"); done
[ ${#assets[@]} -gt 0 ] || { echo "publish.sh: no YorinNightly* assets in $out" >&2; exit 1; }

if grep -q 'TODO' "$out/notes.md"; then echo "publish.sh: notes.md still has its TODO; write the notes, then run feeds.mjs again" >&2; exit 1; fi
# Public-safety: the notes go public.
if grep -Eqi 'friends|/Users/|secret|apps/ios/Secrets|\.local\.' "$out/notes.md"; then
  echo "publish.sh: notes.md mentions Friends, a private path or a secret; fix it first (docs/nightly.md step 3)" >&2; exit 1
fi

run gh release create "$tag" --repo "$repo" --target main --title "Yorin Nightly $NIGHTLY_VERSION" \
  --notes-file "$out/notes.md" --latest "${assets[@]}" "$out/latest.json"

# The nightly app entry goes into the existing SideStore source (yorinapp/yorin-ios sidestore/yorin.json), replacing
# only the app with bundle ID app.yorin.ios.nightly; the icon goes to yorin-nightly's own main.
frag="$out/sidestore/yorin-nightly-app.json"
if [ -f "$frag" ]; then
  git_as=(git -c user.name=Yorin -c user.email=yorinapp@users.noreply.github.com)
  merge='const fs=require("fs");const[f,a]=process.argv.slice(1);const s=JSON.parse(fs.readFileSync(f,"utf8"));const n=JSON.parse(fs.readFileSync(a,"utf8"));const i=s.apps.findIndex(x=>x.bundleIdentifier===n.bundleIdentifier);if(i<0)s.apps.push(n);else s.apps[i]=n;fs.writeFileSync(f,JSON.stringify(s,null,2)+"\n");'

  ios="$nightly/ios-repo"
  if [ "$dry" = 1 ] || [ ! -d "$ios/.git" ]; then run git clone "git@github.com:yorinapp/yorin-ios.git" "$ios"; fi
  run git -C "$ios" pull -q --ff-only origin main
  run node -e "$merge" "$ios/sidestore/yorin.json" "$frag"
  run git -C "$ios" add sidestore/yorin.json
  if [ "$dry" = 1 ] || ! git -C "$ios" diff --cached --quiet; then
    run "${git_as[@]}" -C "$ios" commit -q -m "SideStore source: Yorin Nightly $NIGHTLY_VERSION"
    [ "$dry" = 1 ] || git -C "$ios" log -1 --format='%an <%ae> / %cn <%ce>'
    run git -C "$ios" push origin HEAD:main
  else
    echo "SideStore source unchanged"
  fi

  icon="$out/sidestore/yorin-nightly-icon.png"
  clone="$nightly/repo"
  if [ -f "$icon" ]; then
    if [ "$dry" = 1 ] || [ ! -d "$clone/.git" ]; then run git clone "git@github.com:$repo.git" "$clone"; fi
    run git -C "$clone" pull -q --ff-only origin main
    run mkdir -p "$clone/sidestore"
    run cp "$icon" "$clone/sidestore/yorin-nightly-icon.png"
    run git -C "$clone" add sidestore
    if [ "$dry" = 1 ] || ! git -C "$clone" diff --cached --quiet; then
      run "${git_as[@]}" -C "$clone" commit -q -m "Nightly icon for the SideStore source"
      run git -C "$clone" push origin HEAD:main
    fi
  fi
fi
