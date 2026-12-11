#!/usr/bin/env bash
# test-change.sh — the test-change check (docs/TESTING.md, "Order and honesty" 3). A commit that modifies or deletes
# lines in an existing test file, a snapshot or a test config, or adds a skip, `.only`, todo or xfail, must carry a `Test-change: <why>` trailer, a real git
# trailer in the message's last paragraph. Adding tests is free: a new file, or lines added to an old one, passes.
#
# Usage: scripts/test-change.sh [BASE [HEAD]]
#   Checks each commit in BASE..HEAD (merge commits are skipped) against its own diff. HEAD defaults to HEAD. With no
#   BASE (a new branch, an all-zero "before" from a push event, a sha this clone doesn't have) it is the merge-base
#   of HEAD with origin/main, so only the branch's own commits are checked; with no origin/main, every commit.
#
# Prints each offending commit and file. Exit codes: 0 every commit passes · 1 one or more need a trailer ·
# 2 usage / not a commit. Run by the pre-push gate on the pushed range and by CI as its first step (fetch-depth: 0).
set -euo pipefail
# shellcheck source=ci-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/ci-lib.sh"

[ $# -le 2 ] || { echo "usage: scripts/test-change.sh [BASE [HEAD]]" >&2; exit "$EX_USAGE"; }
base="${1:-}"
head="${2:-HEAD}"
git rev-parse --verify -q "$head^{commit}" >/dev/null || { echo "test-change: $head is not a commit" >&2; exit "$EX_USAGE"; }

# A test file, by path: test directories, the *.test.* and *.spec.* naming, snapshots, and the runners' configs.
is_test_path() {
  case "$1" in
    test/* | tests/* | Tests/* | e2e/* | __tests__/* | */test/* | */tests/* | */Tests/* | */e2e/* | */__tests__/*) return 0 ;;
    *.test.* | *.spec.* | *Tests.swift) return 0 ;;
    __snapshots__/* | */__snapshots__/* | *.snap) return 0 ;;
    vitest*.config.* | playwright*.config.* | jest*.config.* | */vitest*.config.* | */playwright*.config.* | */jest*.config.*) return 0 ;;
  esac
  return 1
}

if [ -z "$base" ] || [ "${base//0/}" = "" ] || ! git rev-parse --verify -q "$base^{commit}" >/dev/null; then
  base="$(git merge-base "$head" origin/main 2>/dev/null || true)"
fi
if [ -n "$base" ]; then range="$base..$head"; else range="$head"; fi

# What an added line may not do without a trailer: skip, focus, defer or expect failure (vitest, jest, Playwright,
# pytest, XCTest, Swift Testing).
SKIP_RE='\.(skip|only|todo|fixme|skipIf|runIf)\b|(^|[^A-Za-z_])(xit|xdescribe|xtest|fit|fdescribe)\(|@pytest\.mark\.(skip|skipif|xfail)|pytest\.(skip|xfail)\(|XCTSkip|\.disabled'
bad=0
for c in $(git rev-list --no-merges --reverse "$range"); do
  # One line per changed file: status, deleted lines ("-" for a binary file), path. Status first from name-status,
  # counts from numstat; --no-renames shows a moved test as a delete plus an add, so a move needs a trailer too.
  files=""
  while IFS=$'\t' read -r st path; do
    [ -n "$path" ] || continue
    is_test_path "$path" || continue
    case "$st" in
      D) files="$files$path (deleted)"$'\n' ;;
      M)
        del="$(git diff-tree --no-commit-id -r --no-renames --numstat "$c" -- "$path" | cut -f2)"
        if [ "$del" = "-" ] || [ "${del:-0}" -gt 0 ]; then files="$files$path"$'\n'; continue; fi ;;
    esac
    # Weakening by addition: a new skip, `.only`, todo or xfail deletes no line, so added lines are read too.
    case "$st" in
      A | M)
        added="$(git diff-tree --no-commit-id -r --no-renames -p -U0 "$c" -- "$path" | grep -E '^\+[^+]' || true)"
        if grep -qE "$SKIP_RE" <<<"$added"; then files="$files$path (adds a skip or .only)"$'\n'; fi ;;
    esac
  done < <(git diff-tree --no-commit-id -r --no-renames --root --name-status "$c")
  [ -n "$files" ] || continue
  why="$(git log -1 --format='%(trailers:key=Test-change,valueonly)' "$c" | tr -d '[:space:]')"
  [ -z "$why" ] || continue
  bad=1
  printf 'test-change: %s "%s" changes existing tests and has no Test-change: trailer\n' \
    "$(git rev-parse --short=9 "$c")" "$(git log -1 --format=%s "$c")" >&2
  printf '%s' "$files" | sed 's/^/    /' >&2
done
if [ "$bad" -ne 0 ]; then
  echo "test-change: add Test-change: <why the test had to change> to each commit's last paragraph, in the same block as" >&2
  echo "  any Co-Authored-By line (no blank line between them), or git does not read it as a trailer" >&2
  exit "$EX_FAIL"
fi
echo "test-change: ok ($range)"
