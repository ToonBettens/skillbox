#!/usr/bin/env bash
#
# mockpdk.sh - Build the fake PDK library "mockPDK" (once) for PDK-less work.
#
# Usage:
#   mockpdk.sh        build test/run/mockPDK if it is missing
#   mockpdk.sh -f     rebuild it
#
# Writes test/run/mockpdk.cds.lib ("DEFINE mockPDK ..."), which vtest.sh
# includes (and setups that use skillbox's test harness). Source: Virtuoso's own sample2007.tf, see test/mockpdk/.

set -euo pipefail
TEST="$(cd "$(dirname "$0")/.." && pwd)"
RUN="$TEST/run"
LIB="$RUN/mockPDK"
CDSLIB_FILE="$RUN/mockpdk.cds.lib"

[[ "${1:-}" == "-f" ]] && rm -rf "$LIB"
mkdir -p "$RUN"
echo "DEFINE mockPDK $LIB" > "$CDSLIB_FILE"
[[ -f "$LIB/tech.db" ]] && exit 0

# Patched copy of Virtuoso's sample techfile:
#  - techDisplays: "valid" column nil -> t, else the layers are not in the
#    Palette and cannot be drawn (only NIMP/PIMP, which have no entry, can)
#  - mfgGridResolution 0.005 -> 0.0005 (a fine grid, like an advanced node;
#    a setup using mockPDK should set snap spacing 0.0005)
#  - multi-patterning, to try the Mpt box: processNode (masks need one),
#    METAL1 2 masks, METAL2 3 masks
if ! command -v virtuoso >/dev/null && [[ -f "$TEST/../.envrc" ]]; then set +u; source "$TEST/../.envrc"; set -u; fi
SAMPLE="$(cds_root virtuoso)/tools/dfII/samples/techfile/sample2007.tf"
[[ -f "$SAMPLE" ]] || { echo "mockpdk: sample techfile not found: $SAMPLE" >&2; exit 1; }
TF="$RUN/mockpdk-sample2007.tf"
sed -E -e 's/^(\s*\(\s*\S+\s+drawing\s+\S+(\s+\S+){4}\s+)nil(\s*\))/\1t\3/' \
       -e 's/^(\s*\(\s*)0\.005000(\s*\))/\10.000500\2/' \
       -e '0,/^controls\(/s//controls(\n processNode(0.007)/' \
       -e 's/^(\s*\(\s*METAL1\s+1\s+M1)(\s*\))/\1 2\2/' \
       -e 's/^(\s*\(\s*METAL2\s+2\s+M2)(\s*\))/\1 3\2/' "$SAMPLE" > "$TF"

echo "mockpdk: building $LIB" >&2
MOCKPDK_DIR="$LIB" MOCKPDK_TF="$TF" "$TEST/bin/vrun.sh" -l "$RUN/mockpdk-build.log" -t 300 "$TEST/mockpdk/build.il" \
  || { echo "mockpdk: build failed, see $RUN/mockpdk-build.log" >&2; rm -rf "$LIB"; exit 1; }
grep -h 'build.il:' "$RUN/mockpdk-build.log" | grep -v '^\\i' | sed 's/^\\o //' >&2
