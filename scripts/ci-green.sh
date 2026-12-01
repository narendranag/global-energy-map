#!/usr/bin/env bash
# ci-green.sh — the deploy gate: refuse unless CI vouches for the exact commit about to be deployed (docs/CI.md,
# "The deploy gate" 1-2).
#
#   1. The tree is clean and HEAD is origin/main (after `git fetch origin main`): only main, pushed, ships.
#   2. The nearest ancestor of HEAD with a successful `ci` run on main (event push or workflow_dispatch, never a pull
#      request's run) is the base. HEAD passes if it is the base, or if everything since the base is content
#      (CI_SKIP and CI_KEEP in .github/ci/config; KEEP wins). Otherwise it refuses and prints the command that starts a
#      run. This covers cancelled runs, red-then-content, renames, force-pushes and GitHub's path-filter limits.
#
# Needs: git, gh (logged in). Exit codes: 0 vouched · 1 refused · 3 gh missing · 5 no .github/ci/config.
set -euo pipefail
# shellcheck source=ci-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/ci-lib.sh"
ci_load_config

refuse() { echo "ci-green: $*" >&2; exit "$EX_FAIL"; }
start="gh workflow run ci.yml --ref main"

command -v gh >/dev/null || { echo "ci-green: gh is not installed" >&2; exit "$EX_DEPS"; }
[ -z "$(git status --porcelain)" ] || refuse "uncommitted changes; commit and push first"
git fetch -q origin main 2>/dev/null || refuse "cannot fetch origin/main"
head="$(git rev-parse HEAD)"
[ "$head" = "$(git rev-parse origin/main)" ] ||
  refuse "HEAD ${head:0:9} is not origin/main $(git rev-parse --short=9 origin/main): deploy main, pushed (git switch main; git pull)"

# Successful ci runs on main that started from a push or by hand. A pull request's run is of its merge commit, on a
# different branch name, and never counts.
greens="$(gh run list --workflow ci.yml --branch main --status success --limit 50 --json headSha,event \
  --jq '.[] | select(.event == "push" or .event == "workflow_dispatch") | .headSha' 2>/dev/null || true)"

base="" best=""
for sha in $greens; do
  git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
  d="$(git rev-list --count "$sha..HEAD")"
  if [ -z "$best" ] || [ "$d" -lt "$best" ]; then base="$sha" best="$d"; fi
done
[ -n "$base" ] || refuse "no successful ci run on main behind ${head:0:9}; wait for the run, or start one: $start"

if [ "$base" = "$head" ]; then
  echo "ci-green: CI passed on ${head:0:9}"
  exit 0
fi
# --no-renames: a file renamed out of code into notes shows as a delete and an add, not as the notes file alone.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if ci_is_code "$f"; then
    refuse "$f changed since the last green commit ${base:0:9}; wait for CI on ${head:0:9}, or start a run: $start"
  fi
done < <(git diff --name-only --no-renames "$base" HEAD)
echo "ci-green: CI passed on ${base:0:9}; only content since ($best commits)"
