#!/usr/bin/env bash
# Waits until another job of this workflow run finishes, for release workflows whose flavors build in parallel:
# the job that publishes waits for the other flavor's build, then downloads its artifact.
#   wait-for-job.sh "<job name>" [timeout minutes, default 90]
# Needs GH_TOKEN (github.token with actions: read). Fails when that job fails, is cancelled or never finishes.
set -euo pipefail
name=$1
deadline=$(( $(date +%s) + ${2:-90} * 60 ))
url="repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/attempts/$GITHUB_RUN_ATTEMPT/jobs?per_page=100"
while :; do
  state=$(gh api "$url" --jq ".jobs[] | select(.name == \"$name\") | \"\(.status) \(.conclusion // \"\")\"" | head -n1)
  case "$state" in
    "completed success") echo "$name: done"; exit 0 ;;
    completed*) echo "::error::$name ended as ${state#completed }"; exit 1 ;;
    "") echo "::error::no job named '$name' in this run"; exit 1 ;;
  esac
  if (( $(date +%s) > deadline )); then
    echo "::error::$name has not finished after ${2:-90} minutes"
    exit 1
  fi
  echo "$name: ${state% } …"
  sleep 30
done
