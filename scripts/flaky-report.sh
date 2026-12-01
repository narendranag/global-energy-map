#!/usr/bin/env bash
# flaky-report.sh — a test that passed only on retry is flaky, and flaky is broken (docs/TESTING.md, "Speed and
# reliability" 2). Reads Playwright's JSON report and, for each test whose status is `flaky`, opens a GitHub issue
# labelled `flaky`, or comments on the open one for that test, with its file, title, browsers and the run's URL.
# Never raises retries and never fails a test: it only reports.
#
# Usage: scripts/flaky-report.sh [RESULTS_JSON]       (default playwright-report/results.json)
#   Reads RUN_URL (the run's address; else built from GITHUB_SERVER_URL, GITHUB_REPOSITORY and GITHUB_RUN_ID).
#   `gh` needs GH_TOKEN and `issues: write`; CI runs this after the E2E step, on main only (the workflow says why).
#
# One issue per test: titled "Flaky: <test title>", found with `gh issue list --label flaky --search` and then
# matched on the exact title, since the search is fuzzy. The same test flaky in two browsers is one issue.
# Exit codes: 0 nothing to report, or reported · 1 `gh` or the report failed · 2 usage · 3 a tool is missing
set -euo pipefail

[ $# -le 1 ] || { echo "usage: scripts/flaky-report.sh [RESULTS_JSON]" >&2; exit 2; }
report="${1:-playwright-report/results.json}"
for t in jq gh; do command -v "$t" >/dev/null || { echo "flaky-report: $t is not installed" >&2; exit 3; }; done

# No report: the E2E step did not get as far as writing one (an earlier step failed). Nothing to say.
[ -f "$report" ] || { echo "flaky-report: no $report, nothing to report"; exit 0; }

run="${RUN_URL:-}"
if [ -z "$run" ] && [ -n "${GITHUB_RUN_ID:-}" ]; then
  run="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/$GITHUB_RUN_ID"
fi
[ -n "$run" ] || run="(no run URL)"

# file, title, browsers: one row per flaky test. Suites nest (describe blocks), so walk every suite that has specs.
rows="$(jq -r '
  [ .. | objects | select(has("specs")) | .specs[] as $s | $s.tests[]? | select(.status == "flaky")
    | { file: $s.file, title: $s.title, project: (.projectName // "") } ]
  | group_by([.file, .title])[]
  | [.[0].file, .[0].title, ([.[].project] | unique | map(select(. != "")) | join(", "))]
  | @tsv' "$report")" || { echo "flaky-report: cannot read $report" >&2; exit 1; }

[ -n "$rows" ] || { echo "flaky-report: no flaky tests"; exit 0; }

label_made=0
while IFS=$'\t' read -r file title browsers; do
  issue_title="Flaky: $title"
  body="$(printf 'This test passed only on retry.\n\n- Test: %s\n- File: %s\n- Browsers: %s\n- Run: %s\n\nFlaky is broken: find the cause and fix it. Do not raise retries.' \
    "$title" "$file" "${browsers:-unknown}" "$run")"
  found="$(gh issue list --label flaky --state open --search "$title in:title" --json number,title \
    | jq -r --arg t "$issue_title" '[.[] | select(.title == $t)][0].number // empty')"
  if [ -n "$found" ]; then
    gh issue comment "$found" --body "$body" >/dev/null
    echo "flaky-report: commented on #$found: $title"
  else
    if [ "$label_made" -eq 0 ]; then
      # Idempotent: an existing label is left as it is.
      gh label create flaky --description "A test that passed only on retry" --color FBCA04 >/dev/null 2>&1 || true
      label_made=1
    fi
    gh issue create --label flaky --title "$issue_title" --body "$body" >/dev/null
    echo "flaky-report: opened an issue: $title"
  fi
done <<<"$rows"
