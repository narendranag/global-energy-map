#!/usr/bin/env bash
# ci-lib.sh — what scripts/ci-changes.sh, ci-green.sh, test-change.sh and e2e-deploy.sh share: this repo's
# .github/ci/config and the one definition of "content". Sourced, never run. Copied with them, versioned by FLEET_CI.
#
# After `ci_load_config`:
#   CI_SKIP CI_KEEP CORE_PATHS FLEET_CI   from the config (CI_CONFIG overrides the path, for tests)
#   CI_APP_DIR                            the folder holding the app when it is not the repo root (empty: the root)
#   ci_is_code <path>                     true when the path is not content (KEEP wins over SKIP)
# For an app in a subfolder the repo-level scripts (this one, ci-green.sh, ci-changes.sh, test-change.sh) stay in the
# repo's scripts/ and the app-level ones (e2e-deploy.sh, mutate-review.sh, ...) are in <CI_APP_DIR>/scripts/, which
# source this file from the repo's scripts/ (see their first lines). The config is always at the repo root.
# Exit codes follow the fleet's: 1 failed · 2 usage · 3 a tool is missing · 5 no config.
# shellcheck disable=SC2034 # used by the scripts that source this
EX_FAIL=1 EX_USAGE=2 EX_DEPS=3 EX_CONFIG=5
CI_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ci_load_config() {
  local cfg="${CI_CONFIG:-$CI_LIB_DIR/../.github/ci/config}"
  [ -f "$cfg" ] || {
    echo "$(basename "$0"): no CI config at $cfg" >&2
    exit "$EX_CONFIG"
  }
  CI_SKIP='' CI_KEEP='' CORE_PATHS='' FLEET_CI='' CI_APP_DIR=''
  # shellcheck source=/dev/null
  . "$cfg"
  export CI_SKIP CI_KEEP CORE_PATHS FLEET_CI CI_APP_DIR
}

# True when $1 matches one of the globs in $2. `read -ra`, not an unquoted expansion: that would glob against the cwd.
ci_matches() {
  local f="$1" pat pats
  read -ra pats <<<"$2"
  for pat in "${pats[@]}"; do
    # shellcheck disable=SC2254 # globs on purpose
    case "$f" in $pat) return 0 ;; esac
  done
  return 1
}

# True when the path is not content: it matches CI_KEEP, or it does not match CI_SKIP.
ci_is_code() {
  ci_matches "$1" "$CI_KEEP" || ! ci_matches "$1" "$CI_SKIP"
}
