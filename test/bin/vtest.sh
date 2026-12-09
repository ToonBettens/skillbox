#!/usr/bin/env bash
#
# vtest.sh - Run skillbox's headless SKILL tests (no PDK needed).
#
# Usage:
#   vtest.sh                 run test_all.il (all boxes)
#   vtest.sh path/to/x.il    run another test script
#   vtest.sh -g x.il         run it with graphics on a virtual display (GUI tests)
#
# Without CDSLIB in test/site.conf the tests use the fake PDK mockPDK
# (test/bin/mockpdk.sh, built on first use).
# Logs go to test/logs/<script>-<timestamp>.log. Exit status: 0 = all passed.

set -euo pipefail

TEST="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(dirname "$TEST")"
# site.conf: every VAR=value in it is exported, so Virtuoso (getShellEnvVar) sees it
[[ -f "$TEST/site.conf" ]] && { set -a; source "$TEST/site.conf"; set +a; }

# Load Virtuoso if it is not in PATH yet (the shell may not run direnv).
if ! command -v virtuoso >/dev/null && [[ -f "$ROOT/.envrc" ]]; then set +u; source "$ROOT/.envrc"; set -u; fi

gui=()
[[ "${1:-}" == "-g" ]] && { gui=(-g); shift; }
script="${1:-$ROOT/test_all.il}"
mkdir -p "$TEST/logs"
log="$TEST/logs/$(basename "${script%.*}")-$(date +%Y%m%d-%H%M%S).log"

# No CDSLIB in site.conf: use the fake PDK (built on first use).
if [[ -z "${CDSLIB:-}" ]]; then
  "$TEST/bin/mockpdk.sh"
  CDSLIB="$TEST/run/mockpdk.cds.lib"
  export VTEST_TECHLIB="${VTEST_TECHLIB:-mockPDK}"
fi

args=(-l "$log" -t "${VTEST_TIMEOUT:-600}" ${gui[@]+"${gui[@]}"})
[[ -n "${CDSLIB:-}" ]] && args+=(-c "$CDSLIB")

set +e
"$TEST/bin/vrun.sh" "${args[@]}" "$script"
status=$?
set -e

echo "---- results ($log) ----"
# Log lines carry a stream prefix (\o output, \e error, \w warning, \i input).
sed -n -E 's/^\\[oew] ?//; /^(== |  (PASS|FAIL|SKIP) )|\*Error\*|^vrun:/p' "$log" || true
exit $status
