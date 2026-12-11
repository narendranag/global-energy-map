#!/usr/bin/env bash
# mutate-review.sh — mutation review of the lines a change touches in the repo's core paths (docs/TESTING.md,
# "Strength"). Coverage says a line ran; this says whether a test would notice it changing.
#
# Usage: scripts/mutate-review.sh [--full] [--anyway] [BASE]
#   The repo's stage decides whether it runs (docs/STAGES.md): STAGE= in .github/ci/config, else its GitHub topic
#   stage-<name>, else pilot. Policy by stage: prototype, internal, hobby: off · pilot, production: core (survivors
#   block). MUTATE_AT_<STAGE>=off|advisory|core in .github/ci/config changes one (advisory: runs, survivors don't block).
#   --anyway runs an off stage as advisory. Whole-suite (static) mutants, each re-running every test (one file took
#   43 min), are skipped unless --full: run that before a production release, from the main session, in the background.
#   BASE defaults to the merge-base of HEAD with origin/main. The changed files are BASE..HEAD, kept when they match
#   CORE_PATHS in .github/ci/config (shell globs, space separated). No CORE_PATHS, or no core file changed: exit 0.
#   An app in a subfolder (CI_APP_DIR in .github/ci/config) keeps this script in <dir>/scripts/ and works in <dir>/: the
#   Stryker config, the report and the --mutate ranges are relative to it, and CORE_PATHS is relative to the repo root.
#
# TypeScript (pnpm, StrykerJS): the new-side line ranges of `git diff -U0 BASE HEAD` become
#   --mutate 'file:start-end,…'; run with --incremental and the vitest runner. A stryker.config.json
#   and a vitest.mutate.config.ts (the normal config with isolate: true, since Stryker's per-test coverage loses mutants
#   when modules are shared across files, and maxWorkers: 2) are written when missing.
#   One run per machine: a lock in ~/.local/state/claude-computer/mutate.lock (another run: exit 1, wait and run again,
#   never kill it). Concurrency is MUTATE_CONCURRENCY, else one Stryker runner per 24 GB of memory (1 to 4). It refuses
#   to start past MUTATE_MAX_WORKERD orphaned workerd on the machine (parent gone; 50) or at critical memory pressure,
#   and stops the run if its own workerd (in .stryker-tmp) pass it (checked every 2 s). Stryker runs
#   in its own process group; however the script ends (done, Ctrl-C, TERM), the group is stopped and any workerd left
#   in .stryker-tmp is killed. Run it once and let it finish: no `timeout` around it, no `pkill` and rerun. The JSON report is read back and printed:
#     file:line mutator original → replacement
#         covered by: <test names>            one per Survived mutant
#     not covered (…)                          NoCoverage mutants, listed apart: an unexpected one is a fault in the run
#     a summary count
# Python (a pyproject.toml with [tool.mutmut]): the changed lines are mapped to their enclosing functions and each runs
#   as `mutmut run "<module>.x_<function>*"`; then `mutmut results`, survivors printed with `mutmut show`.
#   Methods are `xǁClassǁmethod` in mutmut 3's naming. Mutants whose tests live in other files show as survivors.
#
# Exit codes: 0 every mutant was killed, or nothing to mutate · 1 a mutant survived or was not covered (read each one),
# or the run itself failed · 2 usage · 3 a tool is missing (the command to install it is printed) · 5 no config
set -euo pipefail
# ci-lib.sh is next to this script, or, for an app in a subfolder (<dir>/scripts/), in the repo's own scripts/.
ci_dir="$(dirname "${BASH_SOURCE[0]}")"
[ -f "$ci_dir/ci-lib.sh" ] || ci_dir="$(git -C "$ci_dir" rev-parse --show-toplevel)/scripts"
# shellcheck source=/dev/null
. "$ci_dir/ci-lib.sh"

full="" anyway="" base=""
usage() { echo "usage: scripts/mutate-review.sh [--full] [--anyway] [BASE]" >&2; exit "$EX_USAGE"; }
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) sed -n '2,/^set -/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//' ; exit 0 ;;
    --full) full=1 ;;
    --anyway) anyway=1 ;;
    -*) usage ;;
    *) [ -z "$base" ] || usage; base="$1" ;;
  esac
  shift
done
say() { echo "mutate-review: $*" >&2; }

ci_load_config
cd "$(git rev-parse --show-toplevel)"
# An app in a subfolder (CI_APP_DIR): Stryker, vitest and pnpm work in its folder, so the changed files are read relative to
# it; CORE_PATHS stays relative to the repo root, like CI_SKIP and CI_KEEP.
prefix=""
if [ -n "$CI_APP_DIR" ]; then
  cd "$CI_APP_DIR"
  prefix="$CI_APP_DIR/"
fi

# ---- Stage and policy (docs/STAGES.md) -----------------------------------------------------------------------------
stage="${STAGE:-}" stage_from="STAGE in .github/ci/config"
if [ -z "$stage" ]; then
  stage="$("${MUTATE_GH:-gh}" repo view --json repositoryTopics -q '.repositoryTopics[].name' 2>/dev/null | sed -n 's/^stage-//p' | head -1 || true)"
  stage_from="GitHub topic stage-$stage"
fi
if [ -z "$stage" ]; then
  stage=pilot stage_from="no stage topic yet: treated as pilot (stage apply sets it)"
fi
case "$stage" in
  prototype | internal | hobby) policy=off ;;
  pilot | production) policy=core ;;
  *) say "unknown stage '$stage' ($stage_from): prototype, internal, hobby, pilot or production"; exit "$EX_CONFIG" ;;
esac
override_var="MUTATE_AT_$(printf '%s' "$stage" | tr '[:lower:]' '[:upper:]')"
[ -z "${!override_var:-}" ] || policy="${!override_var}"
case "$policy" in off | advisory | core) ;; *) say "$override_var must be off, advisory or core: got '$policy'"; exit "$EX_CONFIG" ;; esac
if [ "$policy" = off ]; then
  if [ -z "$anyway" ]; then
    echo "mutate-review: stage $stage ($stage_from): mutation review is off. --anyway runs it as advisory; $override_var=core turns it on."
    exit 0
  fi
  policy=advisory
fi
say "stage $stage ($stage_from): $policy$([ -n "$full" ] && echo ', whole-suite mutants included')"
[ "$stage" != production ] || [ -n "$full" ] || say "production: run with --full before a release"

if [ -z "$base" ]; then
  base="$(git merge-base HEAD origin/main 2>/dev/null || true)"
  [ -n "$base" ] || { say "no origin/main to take the merge-base with: pass BASE"; exit "$EX_USAGE"; }
fi
git rev-parse --verify -q "$base^{commit}" >/dev/null || { say "$base is not a commit"; exit "$EX_USAGE"; }

if [ -z "${CORE_PATHS// /}" ]; then
  echo "mutate-review: no CORE_PATHS in .github/ci/config: nothing to review (list the auth, scope, keys and payments paths there)"
  exit 0
fi

ts_files=() py_files=()
while IFS= read -r f; do
  [ -n "$f" ] || continue
  ci_matches "$prefix$f" "$CORE_PATHS" || continue
  case "$f" in
    *.d.ts | *.test.* | *.spec.*) ;;
    *.ts | *.tsx | *.mts | *.cts | *.js | *.jsx | *.mjs | *.cjs) ts_files+=("$f") ;;
    *.py) py_files+=("$f") ;;
  esac
done < <(git diff --name-only --no-renames --relative --diff-filter=ACMR "$base" HEAD)

if [ ${#ts_files[@]} -eq 0 ] && [ ${#py_files[@]} -eq 0 ]; then
  echo "mutate-review: no core paths changed since $(git rev-parse --short "$base")"
  exit 0
fi

rc=0

# ---- One run per machine, cleaned up however it ends -------------------------------------------------------------
# Stryker runs × vitest workers × isolate: true start a workerd per test file. On 2026-11-30 a run stopped from outside
# (timeout, pkill -f stryker) left its workerd orphaned, a retry doubled them, and 556 workerd took a 16 GB Mac down.
# So: one run per machine (a lock), concurrency from memory, a preflight on stray workerd and memory pressure, and on
# any exit the run's process group stopped and every workerd left in .stryker-tmp killed.
lock_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-computer/mutate.lock"
run_pid=""
have_lock=""

# Pids of workerd whose working folder is in this app's Stryker sandboxes (never a dev server in the app folder itself).
workerd_in_sandbox() {
  local sandbox="$PWD/.stryker-tmp/" p d
  for p in $(pgrep -x workerd || true); do
    if [ -d /proc/self ]; then
      d="$(readlink "/proc/$p/cwd" 2>/dev/null)" || continue
    else
      d="$(lsof -a -d cwd -p "$p" -Fn 2>/dev/null | sed -n 's/^n//p')" || continue
    fi
    case "$d/" in "$sandbox"*) echo "$p" ;; esac
  done
}

kill_sandbox_workerd() {
  local left
  left="$(workerd_in_sandbox)"
  [ -n "$left" ] || return 0
  say "stopping $(printf '%s\n' "$left" | wc -l | tr -d ' ') workerd left in .stryker-tmp"
  # shellcheck disable=SC2086 # one pid per word
  kill -KILL $left 2>/dev/null || true
}

# shellcheck disable=SC2329 # run by the EXIT trap
cleanup() {
  local code=$?
  trap - EXIT INT TERM
  if [ -n "$run_pid" ]; then
    kill -TERM -- "-$run_pid" 2>/dev/null && sleep "${MUTATE_TERM_GRACE:-1}"
    kill -KILL -- "-$run_pid" 2>/dev/null || true
  fi
  if [ -n "$have_lock" ]; then
    kill_sandbox_workerd
    rm -rf "$lock_dir"
  fi
  exit "$code"
}

guard_machine() {
  mkdir -p "$(dirname "$lock_dir")"
  if ! mkdir "$lock_dir" 2>/dev/null; then
    local holder
    holder="$(cat "$lock_dir/pid" 2>/dev/null || true)"
    if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
      say "another mutation run is using this machine (pid $holder in $(cat "$lock_dir/where" 2>/dev/null || echo '?'))."
      say "Wait for it and run again; never kill it to start another."
      exit "$EX_FAIL"
    fi
    say "taking over a lock left by a run that is gone (pid ${holder:-?})"
    rm -rf "$lock_dir"
    mkdir "$lock_dir"
  fi
  have_lock=1
  echo $$ >"$lock_dir/pid"
  echo "$PWD" >"$lock_dir/where"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  kill_sandbox_workerd # a run of this app killed before it could clean up
  # Orphans only (parent gone): a dev server or another brain's test run has a parent and is not counted.
  local count max="${MUTATE_MAX_WORKERD:-50}"
  count="$(pgrep -P 1 -x workerd | wc -l | tr -d ' ')"
  if [ "$count" -gt "$max" ]; then
    say "$count orphaned workerd are running on this machine (more than $max): a killed run left them behind."
    say "See them with: pgrep -lP 1 -x workerd; stop them before mutating."
    exit "$EX_FAIL"
  fi
  if [ "$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo 1)" = 4 ]; then
    say "memory pressure is critical on this machine: not starting. Close something and run again."
    exit "$EX_FAIL"
  fi
}

# MUTATE_CONCURRENCY, or one Stryker test runner per 24 GB of memory, 1 to 4 (a 16 GB Mac gets 1).
stryker_concurrency() {
  local n="${MUTATE_CONCURRENCY:-}" mem
  if [ -n "$n" ]; then
    case "$n" in '' | *[!0-9]* | 0) say "MUTATE_CONCURRENCY must be a whole number from 1: got '$n'"; return 1 ;; esac
    echo "$n"
    return 0
  fi
  mem="$(sysctl -n hw.memsize 2>/dev/null || awk '/^MemTotal:/ { printf "%d", $2 * 1024 }' /proc/meminfo 2>/dev/null || echo 0)"
  n=$((mem / (24 * 1024 * 1024 * 1024)))
  [ "$n" -ge 1 ] || n=1
  [ "$n" -le 4 ] || n=4
  echo "$n"
}

# ---- TypeScript: StrykerJS ---------------------------------------------------------------------------------------
review_ts() {
  # file:start-end for every hunk that has added or changed lines (a pure deletion has none to mutate).
  local ranges
  ranges="$(git diff -U0 --no-color --no-renames --relative "$base" HEAD -- "${ts_files[@]}" | awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / {
      plus = $3; sub(/^\+/, "", plus)
      n = split(plus, p, ",")
      start = p[1]; count = (n > 1) ? p[2] : 1
      if (count > 0) printf "%s:%d-%d\n", file, start, start + count - 1
    }')"
  if [ -z "$ranges" ]; then
    echo "mutate-review: the core TypeScript changes only delete lines: nothing to mutate"
    return 0
  fi
  local mutate
  mutate="$(printf '%s\n' "$ranges" | paste -sd, -)"

  command -v pnpm >/dev/null || {
    say "pnpm is not installed"
    return "$EX_DEPS"
  }
  if ! pnpm exec stryker --version >/dev/null 2>&1; then
    say "StrykerJS is not installed here: pnpm add -D @stryker-mutator/core @stryker-mutator/vitest-runner"
    return "$EX_DEPS"
  fi

  if [ ! -f stryker.config.json ]; then
    cat >stryker.config.json <<'JSON'
{
  "$schema": "./node_modules/@stryker-mutator/core/schema/stryker-schema.json",
  "plugins": ["@stryker-mutator/vitest-runner"],
  "testRunner": "vitest",
  "vitest": { "configFile": "vitest.mutate.config.ts" },
  "coverageAnalysis": "perTest",
  "reporters": ["json"],
  "jsonReporter": { "fileName": "reports/mutation/mutation.json" },
  "ignorePatterns": ["node_modules", "dist", ".wrangler", "video", "reports", ".stryker-tmp"],
  "timeoutMS": 60000
}
JSON
    say "wrote stryker.config.json"
  fi
  if [ ! -f vitest.mutate.config.ts ]; then
    [ -f vitest.config.ts ] || { say "no vitest.config.ts to build vitest.mutate.config.ts from"; return "$EX_CONFIG"; }
    cat >vitest.mutate.config.ts <<'TS'
import { defineConfig, mergeConfig } from "vitest/config";
import base from "./vitest.config";

// Mutation runs isolated: Stryker's per-test coverage loses mutants when modules are shared across files.
// At most 2 workers: each Stryker runner × each worker × each test file starts a workerd.
export default mergeConfig(
  base,
  defineConfig({ test: { isolate: true, maxWorkers: 2, env: { TEST_ISOLATED: "1" } } }),
);
TS
    say "wrote vitest.mutate.config.ts"
  fi

  local report=reports/mutation/mutation.json
  rm -f "$report"
  guard_machine
  if [ -f test/support.ts ] && grep -q 'shared ??=' test/support.ts && ! grep -q 'disposeShared' test/support.ts; then
    say "warning: test/support.ts keeps one miniflare per module and never stops it: under the isolated mutation run every"
    say "test file leaks one workerd. Copy disposeShared (test/support.ts), the TEST_ISOLATED afterAll (test/setup.ts) and"
    say "env: { TEST_ISOLATED: \"1\" } (vitest.mutate.config.ts) from the fleet's web template."
  fi
  local concurrency
  concurrency="$(stryker_concurrency)" || return "$EX_USAGE"
  say "mutating $(printf '%s\n' "$ranges" | wc -l | tr -d ' ') range(s) in ${#ts_files[@]} file(s) since $(git rev-parse --short "$base"), concurrency $concurrency"
  local rc_run=0
  # Its own process group (set -m), so cleanup stops Stryker, its vitest workers and every workerd under them together.
  local static=(--ignoreStatic) # whole-suite mutants only with --full
  [ -z "$full" ] || static=()
  set -m
  pnpm exec stryker run --mutate "$mutate" --incremental --concurrency "$concurrency" --testRunner vitest "${static[@]}" </dev/null >&2 &
  run_pid=$!
  set +m
  # Watch the run: a test setup that starts a miniflare per file and never stops it grows workerd by the minute, so the
  # run is stopped when the machine passes MUTATE_MAX_WORKERD, not only checked at the start.
  local count max="${MUTATE_MAX_WORKERD:-50}"
  while kill -0 "$run_pid" 2>/dev/null; do
    count="$(workerd_in_sandbox | wc -l | tr -d ' ')"
    if [ "$count" -gt "$max" ]; then
      say "$count workerd running in this run (more than $max): stopping the run. The tests start a miniflare per file and never stop it:"
      say "add disposeShared from the template's test/support.ts and test/setup.ts (TEST_ISOLATED)."
      kill -TERM -- "-$run_pid" 2>/dev/null || true
      wait "$run_pid" 2>/dev/null || true
      return "$EX_FAIL"
    fi
    sleep "${MUTATE_POLL_SECS:-2}" &   # MUTATE_POLL_SECS / MUTATE_TERM_GRACE: shorter only in tests
    wait $! || true
  done
  wait "$run_pid" || rc_run=$?
  if [ ! -f "$report" ]; then
    say "stryker exited $rc_run and wrote no $report: the run failed"
    return "$EX_FAIL"
  fi
  command -v node >/dev/null || {
    say "node is not installed"
    return "$EX_DEPS"
  }
  REPORT="$report" node --input-type=module - <<'JS'
import { readFileSync } from "node:fs";

const report = JSON.parse(readFileSync(process.env.REPORT, "utf8"));
const tests = new Map();
for (const [file, entry] of Object.entries(report.testFiles ?? {})) {
  for (const t of entry.tests ?? []) tests.set(t.id, t.name || file);
}
const flat = (s) => s.replace(/\s+/g, " ").trim();
const clip = (s) => (s.length > 80 ? `${s.slice(0, 77)}...` : s);
// The original text: the source between the mutant's start and end (lines and columns are 1-based).
function original(source, loc) {
  const lines = source.split("\n");
  const { start, end } = loc;
  if (start.line === end.line) return lines[start.line - 1].slice(start.column - 1, end.column - 1);
  const mid = lines.slice(start.line, end.line - 1);
  return [lines[start.line - 1].slice(start.column - 1), ...mid, lines[end.line - 1].slice(0, end.column - 1)].join("\n");
}

const survived = [];
const uncovered = [];
const counts = {};
for (const [file, entry] of Object.entries(report.files ?? {})) {
  for (const m of entry.mutants ?? []) {
    counts[m.status] = (counts[m.status] ?? 0) + 1;
    if (m.status !== "Survived" && m.status !== "NoCoverage") continue;
    const row = {
      file,
      line: m.location.start.line,
      text: `${file}:${m.location.start.line} ${m.mutatorName} ${clip(flat(original(entry.source ?? "", m.location)))} → ${clip(flat(m.replacement ?? ""))}`,
      by: [...new Set((m.coveredBy ?? []).map((id) => tests.get(id) ?? id))],
    };
    (m.status === "Survived" ? survived : uncovered).push(row);
  }
}
const order = (a, b) => (a.file === b.file ? a.line - b.line : a.file < b.file ? -1 : 1);
survived.sort(order);
uncovered.sort(order);

if (survived.length > 0) console.log("survived (no test noticed the change):");
for (const r of survived) {
  console.log(r.text);
  const shown = r.by.slice(0, 5).join("; ");
  console.log(`    covered by: ${shown || "(no test names in the report)"}${r.by.length > 5 ? ` (+${r.by.length - 5} more)` : ""}`);
}
if (uncovered.length > 0) {
  console.log("not covered (if the code has tests, check the run: an unexpected NoCoverage is a fault in the run):");
  for (const r of uncovered) console.log(r.text);
}
const total = Object.values(counts).reduce((a, b) => a + b, 0);
console.log(
  `mutate-review: ${total} mutants: ${counts.Killed ?? 0} killed, ${counts.Timeout ?? 0} timed out, ${survived.length} survived, ${uncovered.length} not covered`,
);
process.exit(survived.length + uncovered.length > 0 ? 1 : 0);
JS
}

# ---- Python: mutmut ----------------------------------------------------------------------------------------------
review_py() {
  if ! grep -qE '^\[tool\.mutmut\]' pyproject.toml 2>/dev/null; then
    say "Python files changed in the core paths, but pyproject.toml has no [tool.mutmut]: skipped (docs/TESTING.md, Other stacks)"
    return 0
  fi
  local mm=(mutmut)
  if command -v uv >/dev/null && [ -f uv.lock ]; then mm=(uv run mutmut); fi
  if ! "${mm[@]}" --help >/dev/null 2>&1; then
    say "mutmut is not installed here: uv add --dev mutmut  (or pip install mutmut)"
    return "$EX_DEPS"
  fi
  command -v python3 >/dev/null || {
    say "python3 is not installed"
    return "$EX_DEPS"
  }
  # One "<module>.x_<function>*" glob per changed function (methods: "<module>.xǁClassǁmethod*").
  local globs
  globs="$(python3 -I - "$base" "${py_files[@]}" <<'PY'
import ast
import re
import subprocess
import sys

base, files = sys.argv[1], sys.argv[2:]
SEP = chr(0x1C1)  # mutmut 3 joins a method's class and name with this letter


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def module_name(path):
    mod = re.sub(r"\.py$", "", path)
    mod = re.sub(r"^src/", "", mod)
    mod = re.sub(r"/__init__$", "", mod)
    return mod.replace("/", ".")


def changed_lines(path):
    lines = set()
    for m in re.finditer(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", git("diff", "-U0", "--no-color", "--no-renames", base, "HEAD", "--", path), re.M):
        start, count = int(m.group(1)), int(m.group(2) or 1)
        lines.update(range(start, start + count))
    return lines


def functions(tree):
    """(glob suffix, first line, last line) of each module-level function and each method, innermost class last."""
    out = []

    def walk(body, classes):
        for node in body:
            if isinstance(node, ast.ClassDef):
                walk(node.body, classes + [node.name])
            elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                first = min([node.lineno] + [d.lineno for d in node.decorator_list])
                name = "x" + SEP + SEP.join(classes) + SEP + node.name if classes else "x_" + node.name
                out.append((name, first, node.end_lineno))

    walk(tree.body, [])
    return out


for path in files:
    lines = changed_lines(path)
    if not lines:
        continue
    tree = ast.parse(git("show", f"HEAD:./{path}"))
    funcs = functions(tree)
    seen = set()
    for line in sorted(lines):
        hit = [f for f in funcs if f[1] <= line <= f[2]]
        if not hit:
            print(f"# {path}:{line} is outside any function: mutmut does not mutate it", file=sys.stderr)
            continue
        name = hit[0][0]
        if name not in seen:
            seen.add(name)
            print(f"{module_name(path)}.{name}*")
PY
)"
  if [ -z "$globs" ]; then
    echo "mutate-review: the changed Python lines are outside any function: nothing for mutmut to mutate"
    return 0
  fi
  local g
  while IFS= read -r g; do
    say "mutmut run \"$g\""
    "${mm[@]}" run "$g" >&2 || say "mutmut run \"$g\" exited $?"
  done <<<"$globs"

  local results survivors=0 uncovered=0 name
  results="$("${mm[@]}" results 2>&1 || true)"
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    survivors=$((survivors + 1))
    echo "$name survived"
    "${mm[@]}" show "$name" 2>&1 | head -14 | sed 's/^/    /' || true
  done < <(printf '%s\n' "$results" | sed -n 's/^[[:space:]]*\([^[:space:]:]*\): survived.*$/\1/p')
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ "$uncovered" -eq 0 ]; then
      echo "not covered (if the code has tests, check the run: an unexpected 'no tests' is a fault in the run):"
    fi
    uncovered=$((uncovered + 1))
    echo "$name"
  done < <(printf '%s\n' "$results" | sed -n 's/^[[:space:]]*\([^[:space:]:]*\): no tests.*$/\1/p')
  echo "mutate-review: mutmut: $survivors survived, $uncovered not covered"
  [ $((survivors + uncovered)) -eq 0 ]
}

if [ ${#ts_files[@]} -gt 0 ]; then
  r=0
  review_ts || r=$?
  [ "$r" -le "$rc" ] || rc=$r
fi
if [ ${#py_files[@]} -gt 0 ]; then
  r=0
  review_py || r=$?
  [ "$r" -le "$rc" ] || rc=$r
fi
if [ "$rc" -eq 1 ] && [ "$policy" = advisory ]; then
  echo "mutate-review: advisory at stage $stage: read the survivors above; they don't block"
  rc=0
fi
exit "$rc"
