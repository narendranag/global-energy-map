#!/usr/bin/env bash
# skip-check.sh — a skipped E2E test must be on the allowlist, with a reason (docs/TESTING.md, "Order and honesty" 3).
# Reads Playwright's JSON report and fails on any test whose status is `skipped` that e2e/skip-allowlist.json doesn't
# list. A skip in the source (`test.skip`, `test.fixme`, `skipIf`, a runtime `test.skip()` per browser) still needs the
# `Test-change:` trailer (scripts/test-change.sh); this is the check on the run itself, which also catches a skip that
# only happens at run time.
#
# Usage: scripts/skip-check.sh [RESULTS_JSON] [ALLOWLIST_JSON]
#   RESULTS_JSON    default playwright-report/results.json (the `json` reporter in playwright.config.ts, CI only)
#   ALLOWLIST_JSON  default e2e/skip-allowlist.json: an array of {spec, title, project, reason}; absent = empty list
#     spec     the test file as Playwright's report names it, relative to testDir (e2e/): "critical.spec.ts"
#              (a leading "e2e/" is accepted)
#     title    the test's own title, without its describe blocks
#     project  the Playwright project (browser) it is skipped in: "webkit"; one entry per project
#     reason   why, in a sentence; required
#   An entry that matches no skipped test in this run is printed as a note, never a failure: the suite may run in
#   other projects or other modes, and a test that stopped being skipped is a reason to delete the entry.
#
# Exit codes: 0 every skip is listed (or there are none) · 1 an unlisted skip, a bad allowlist, or no readable report ·
# 2 usage · 3 jq is missing
set -euo pipefail

[ $# -le 2 ] || { echo "usage: scripts/skip-check.sh [RESULTS_JSON] [ALLOWLIST_JSON]" >&2; exit 2; }
report="${1:-playwright-report/results.json}"
allow="${2:-e2e/skip-allowlist.json}"
command -v jq >/dev/null || { echo "skip-check: jq is not installed" >&2; exit 3; }

# Unlike flaky-report.sh, a missing report is a failure: this runs after an E2E step that passed, which wrote one.
[ -f "$report" ] || { echo "skip-check: no $report: the E2E step wrote no JSON report, so skips can't be checked" >&2; exit 1; }
jq -e . "$report" >/dev/null 2>&1 || { echo "skip-check: cannot read $report" >&2; exit 1; }

list='[]'
if [ -f "$allow" ]; then
  list="$(jq -c . "$allow" 2>/dev/null)" || { echo "skip-check: $allow is not valid JSON" >&2; exit 1; }
fi
# Each entry needs all four fields as non-empty strings: an entry without a reason is no allowance.
bad="$(jq -r '
  if type != "array" then "the list must be a JSON array"
  else to_entries[] | select(
    (.value | type != "object")
    or ([.value.spec, .value.title, .value.project, .value.reason] | any(type != "string" or (gsub("\\s"; "") == "")))
  ) | "entry \(.key + 1) needs spec, title, project and reason, all non-empty strings"
  end' <<<"$list")"
if [ -n "$bad" ]; then
  echo "skip-check: $allow is malformed:" >&2
  while IFS= read -r line; do echo "  $line" >&2; done <<<"$bad"
  exit 1
fi

result="$(jq -r --argjson allow "$list" '
  def norm: sub("^e2e/"; "");
  [ .. | objects | select(has("specs")) | .specs[] as $s | $s.tests[]? | select(.status == "skipped")
    | { spec: ($s.file | norm), title: $s.title, project: (.projectName // "") } ] | unique as $skipped
  | ($allow | map(.spec |= norm)) as $ok
  | ($skipped | map(select(. as $t | $ok | any(.spec == $t.spec and .title == $t.title and .project == $t.project) | not))) as $bad
  | ($ok | map(select(. as $e | $skipped | any(.spec == $e.spec and .title == $e.title and .project == $e.project) | not))) as $stale
  | "skipped=\($skipped | length)",
    ($bad[] | "UNLISTED\t\(.spec)\t\(.title)\t\(.project)"),
    ($stale[] | "STALE\t\(.spec)\t\(.title)\t\(.project)")' "$report")" || { echo "skip-check: cannot read $report" >&2; exit 1; }

skipped="$(sed -n 's/^skipped=//p' <<<"$result")"
unlisted="$(grep '^UNLISTED' <<<"$result" || true)"
stale="$(grep '^STALE' <<<"$result" || true)"

if [ -n "$stale" ]; then
  echo "skip-check: allowlist entries with no skipped test in this run (fine if they belong to another mode; else delete them):"
  while IFS=$'\t' read -r _ spec title project; do echo "  $spec > $title [$project]"; done <<<"$stale"
fi
if [ -n "$unlisted" ]; then
  echo "skip-check: skipped tests that $allow doesn't list (add {spec, title, project, reason}, or un-skip them):" >&2
  while IFS=$'\t' read -r _ spec title project; do echo "  $spec > $title [$project]" >&2; done <<<"$unlisted"
  exit 1
fi
echo "skip-check: $skipped skipped, all on the allowlist"
