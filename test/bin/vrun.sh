#!/usr/bin/env bash
#
# vrun.sh - Run a SKILL script in a clean, headless Virtuoso session and exit.
#
# No .cdsinit (any location), no .cdsenv, no CSF lookup config, and an empty
# temporary working directory (so no ./cds.lib, ./.cdsenv, ./.cadence ...).
# The exit status is 0 if the script loaded without error, 1 if it raised one.
#
# GUI mode (-g): Virtuoso runs with graphics on a private Xvfb display. A script
# that must wait for the event loop (timers, redraws) sets "vrunAsync = t" while
# loading and later calls vrunFinish(ok) itself; otherwise the run ends right
# after loading, as in headless mode. The env var VRUN_OUTDIR names a directory
# for screenshots etc. (the log's directory).
#
# Usage:
#   vrun.sh [options] script.il [-- extra virtuoso args]
#
# Options:
#   -c, --cdslib FILE   Make the libraries of FILE (a cds.lib) available
#                       (written as "INCLUDE FILE" into the temp cds.lib).
#   -l, --log FILE      Write the Virtuoso log to FILE (default: inside temp dir).
#   -t, --timeout SEC   Kill Virtuoso if it runs longer than SEC seconds.
#   -H, --clean-home    Also use an empty HOME (shields ~/.cadence etc.).
#                       Note: "~" in your script then points to that empty dir.
#   -k, --keep          Keep the temporary working directory afterwards.
#   -g, --gui           Run with graphics on a virtual display (xvfb-run).
#   -h, --help          Show this help.
#
# Examples:
#   vrun.sh check.il
#   vrun.sh -c ~/projects/myproj/cds.lib -t 300 layout_tests.il
#   vrun.sh -l run.log check.il -- -logtime

set -euo pipefail

usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; }

cdslib="" log="" timeout_s="" clean_home=0 keep=0 gui=0 script=""
extra=()

while (($#)); do
  case "$1" in
    -c|--cdslib)     cdslib="$2"; shift 2 ;;
    -l|--log)        log="$2"; shift 2 ;;
    -t|--timeout)    timeout_s="$2"; shift 2 ;;
    -H|--clean-home) clean_home=1; shift ;;
    -k|--keep)       keep=1; shift ;;
    -g|--gui)        gui=1; shift ;;
    -h|--help)       usage; exit 0 ;;
    --)              shift; extra=("$@"); break ;;
    -*)              echo "vrun: unknown option $1" >&2; usage >&2; exit 2 ;;
    *)               [[ -z "$script" ]] || { echo "vrun: only one script allowed" >&2; exit 2; }
                     script="$1"; shift ;;
  esac
done

[[ -n "$script" ]] || { usage >&2; exit 2; }
[[ -f "$script" ]] || { echo "vrun: script not found: $script" >&2; exit 2; }
# Load Virtuoso from the repo's .envrc if it is not in PATH yet.
envrc="$(dirname "$(realpath "$0")")/../../.envrc"
if ! command -v virtuoso >/dev/null && [[ -f "$envrc" ]]; then set +u; source "$envrc"; set -u; fi
command -v virtuoso >/dev/null || { echo "vrun: 'virtuoso' not in PATH" >&2; exit 2; }

script="$(realpath "$script")"
[[ -z "$cdslib" ]] || cdslib="$(realpath "$cdslib")"
[[ -z "$log" ]] || log="$(realpath -m "$log")"

workdir="$(mktemp -d "${TMPDIR:-/tmp}/vrun.XXXXXX")"
cleanup() { if ((keep)); then echo "vrun: kept $workdir" >&2; else rm -rf "$workdir"; fi; }
trap cleanup EXIT

# Library definitions (optional)
if [[ -n "$cdslib" ]]; then
  echo "INCLUDE $cdslib" > "$workdir/cds.lib"
else
  : > "$workdir/cds.lib"
fi

# Wrapper: load the user script, catch any error, always exit with a status.
cat > "$workdir/vrun_wrapper.il" <<EOF
; vrunFinish(ok): record the result and exit. Virtuoso does not reliably
; pass exit()'s code on, so vrun.sh reads the status file instead.
procedure(vrunFinish(ok)
  let((port)
    unless(ok printf("\nvrun: *** script raised an error ***\n"))
    when(port = outfile("$workdir/vrun.status")
      fprintf(port "%d\n" if(ok 0 1))
      close(port))
    exit(if(ok 0 1))
  )
)
vrunAsync = nil
let((ok)
  ok = errset(load("$script") t)
  when(!ok || !vrunAsync vrunFinish(ok))
)
EOF

: "${log:=$workdir/CDS.log}"
export VRUN_OUTDIR="$(dirname "$log")"

env_cmd=(env -u csfLookupConfig CDS_LOAD_ENV=False)
((clean_home)) && env_cmd+=(HOME="$workdir")

run_cmd=(virtuoso -nocdsinit -replay "$workdir/vrun_wrapper.il" -log "$log" ${extra[@]+"${extra[@]}"})
((gui)) || run_cmd=("${run_cmd[0]}" -nograph "${run_cmd[@]:1}")
# timeout wraps virtuoso itself (not xvfb-run, which would orphan it);
# -k: SIGKILL 10 s later if virtuoso ignores SIGTERM
[[ -z "$timeout_s" ]] || run_cmd=(timeout -k 10 "$timeout_s" "${run_cmd[@]}")
if ((gui)); then
  command -v xvfb-run >/dev/null || { echo "vrun: -g needs xvfb-run" >&2; exit 2; }
  # VRUN_XVFB_ARGS: e.g. add "-fbdir DIR" to dump the screen as DIR/Xvfb_screen0 (xwd)
  run_cmd=(xvfb-run -a -s "${VRUN_XVFB_ARGS:--screen 0 1600x1000x24}" "${run_cmd[@]}")
fi

echo "vrun: running $script (log: $log)" >&2
set +e
( cd "$workdir" && "${env_cmd[@]}" "${run_cmd[@]}" < /dev/null )
status=$?
set -e

# The status file written by the wrapper is authoritative; no file = the
# wrapper never finished (crash, timeout, error before load).
if ((status != 124 && status != 137)); then
  if [[ -f "$workdir/vrun.status" ]]; then
    file_status="$(tr -dc 0-9 < "$workdir/vrun.status")"
    ((file_status == 0)) || status=1
  else
    echo "vrun: wrapper did not finish (no status file)" >&2
    ((status != 0)) || status=1
  fi
fi

rm -f "$log.cdslck"   # lock file Virtuoso leaves next to the log when killed

case $status in
  0)   echo "vrun: OK" >&2 ;;
  124|137)
       status=124
       echo "vrun: TIMEOUT after ${timeout_s}s" >&2
       # a modal dialog waiting for input is the usual cause in GUI mode
       grep -o 'Displaying modal dbox.*' "$log" 2>/dev/null | tail -1 | sed 's/^/vrun: last /' >&2 || true ;;
  *)   echo "vrun: FAILED (exit $status)" >&2 ;;
esac
((keep)) || [[ "$log" != "$workdir/"* ]] || echo "vrun: (log removed with temp dir; use -l or -k to keep it)" >&2
exit $status
