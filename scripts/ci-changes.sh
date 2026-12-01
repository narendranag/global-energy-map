#!/usr/bin/env bash
# ci-changes.sh — whether this CI run needs its code jobs, for a repo whose workflow has lanes (kit's does). The app
# templates have one job and no lanes, so they carry it but do not call it.
#
# Compares HEAD with the newest commit on this branch that already has a green `ci` run and is an ancestor of HEAD,
# so a green run always vouches for everything up to its commit: a commit after a red one is checked against the
# last green one and runs whatever the red one needed. No green run on this branch that is an ancestor of HEAD (none
# yet, only other branches', or gh failing), HEAD itself already green, or a run started by hand: everything runs.
# Writes to $GITHUB_OUTPUT:
#   code=true  something other than content changed: the workflow's code jobs run
#
# What counts as content is CI_SKIP and CI_KEEP in .github/ci/config (shell `case` globs, `*` crosses `/`; KEEP wins
# over SKIP: Markdown a build, a test or a content collection reads is code). A repo may add lanes beside `code`
# (kit adds `web`: one more output set in the loop below, one more `needs`/`if` on the jobs it gates).
#
# Needs: git with enough history (checkout fetch-depth: 0), gh and GH_TOKEN (`${{ github.token }}`, with
# `permissions: actions: read`). Env: EVENT (github.event_name), BRANCH (head_ref or ref_name), BASE_BRANCH
# (base_ref or the default branch; its green runs count too), GITHUB_REPOSITORY, GITHUB_OUTPUT.
set -euo pipefail
# shellcheck source=ci-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/ci-lib.sh"
ci_load_config
out="${GITHUB_OUTPUT:-/dev/stdout}"
all() {
  echo "ci-changes: $1; everything runs"
  printf 'code=true\n' >>"$out"
  exit 0
}

case "${EVENT:-push}" in workflow_dispatch) all "$EVENT" ;; esac

# Green runs on this branch and, when BASE_BRANCH names another, on that one too: a pull request's first run has
# none of its own, but the commit it branched from on main usually has one, an ancestor like any other. Of the green
# commits that are ancestors of HEAD, the nearest (fewest commits behind HEAD) is the base.
green_runs() {
  gh run list ${GITHUB_REPOSITORY:+--repo "$GITHUB_REPOSITORY"} --workflow ci.yml --branch "$1" \
    --status success --limit 30 --json headSha --jq '.[].headSha' 2>/dev/null || true
}
base=""
if [ -n "${BRANCH:-}" ]; then
  greens="$(green_runs "$BRANCH")"
  if [ -n "${BASE_BRANCH:-}" ] && [ "$BASE_BRANCH" != "$BRANCH" ]; then
    greens="$greens $(green_runs "$BASE_BRANCH")"
  fi
  best=""
  for sha in $greens; do
    git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
    d="$(git rev-list --count "$sha..HEAD")"
    if [ -z "$best" ] || [ "$d" -lt "$best" ]; then base="$sha" best="$d"; fi
  done
fi
[ -n "$base" ] || all "no green run to compare with"
[ "$base" != "$(git rev-parse HEAD)" ] || all "HEAD already has a green run"

code=false
# --no-renames: a file renamed out of code into notes shows as a delete and an add, not as the notes file alone.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if ci_is_code "$f"; then
    code=true
    break
  fi
done < <(git diff --name-only --no-renames "$base" HEAD)

echo "ci-changes: since ${base:0:9}: code=$code"
printf 'code=%s\n' "$code" >>"$out"
