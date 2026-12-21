#!/usr/bin/env bash
# verify-module.sh — the module-end deep pass. Runs the instruments, never fixes anything.
#
# WHY THIS EXISTS
# Deep verification was always specified and never ran. The most complete spec in the corpus put it
# at "Step 10" of a build — review agents ×6, UI loop, e2e+DB, monkey, OTel, OQL — and step 10.0
# BLOCKED before 10.1 could start, 29 scripts deep, because that project had never once loaded.
# Scheduling deep verification last is the same as not having it. This script makes it ONE command
# so it can run at every module boundary instead of at the end of a project that never arrives.
#
# THE RULE THAT MAKES THE REPORT WORTH READING
#   Instrument fault  ≠  feature failure.
# Every instrument below already distinguishes them: exit 2 means the instrument could not run,
# exit 1 means it ran and found something. This script keeps those apart to the end and refuses to
# print a PASS while any instrument is faulted. A suite that reports "clean" because half of it never
# executed is the exact false green the loop exists to retire.
#
# DIAGNOSTIC ONLY. No mxcli exec, no MDL, no writes to the .mpr. Findings go to a report; a human
# decides what to do with them. (`mxcli test` and `mxcli docker check` DO write to the model and are
# therefore deliberately absent from this chain, however read-only they sound.)
#
# Usage:
#   bin/verify-module.sh <Module> [--skip-monkey] [--skip-journeys] [--quick] [--parallel-runtime]
#
# The model-side instruments (conformance, graph sweep, coverage) always run in parallel — they
# share no state and touch no app. The runtime instruments (journeys, monkey) stay sequential by
# default because they log into the Mendix runtime, and a trial licence caps concurrent sessions:
# racing two logins can produce a spurious refusal that reads as a finding but isn't one (measured
# 2026-08-18, see tests/e2e/journey-runner.js). Pass --parallel-runtime to opt into running them
# concurrently anyway; results are then reported as caveated, never as clean.
#
# design-audit.js (the UI/a11y instrument, harness-architecture.md §6) is NOT in that
# --parallel-runtime bucket — it always runs sequentially, flag or not. journeys and monkey have a
# measured positive control for racing each other; design-audit has none, so it is not assumed
# safe. It also does not need the runtime up: it runs --static-only (model + CSS only, reduced
# evidenceStrength, recorded as such in its own artifact) whenever the app isn't fully verified up,
# and the full rendered pass only once test-stack-up has verified ownership.
#
# Optional inputs, discovered not assumed. Each missing one is a FAULT with a named reason, never a
# silent skip:
#   architecture/modules/<Module>/coverage-ledger.md   requirement traceability
#   analysis/*/brd/*.brd.json | analysis/*/knowledge-base/brd/*.brd.json   the BRD
#   journeys/<Module>.journey.json                     the golden-path walk (N/A, not a FAULT, for a
#                               module with 0 pages in .claude/loop/page-scope.json)
#   tests/e2e/journey-runner.js, tests/e2e/monkey.js   the runtime instruments
#   tests/e2e/design-audit.js   the UI/a11y instrument — rungs 6-7, SEPARATE from the journey
#                               (harness-architecture.md §6); informational, never gates a run
#   tests/e2e/report-normalize.js + report-render.js   the report surfaces — docs/report.json
#                               and docs/verification/report.html, composed by emit_report()
#                               (§2d) — which `trap emit_report EXIT` runs on EVERY exit
#                               path: normal end, early fault, nonexistent module, SIGINT
#                               alike (review-module.sh's pattern), so "aborted" is never
#                               indistinguishable from "never started". Non-gating: their
#                               failure never moves the exit code
# Override any of them: JOURNEY_DIR, JOURNEY_RUNNER, MONKEY_JS, DESIGN_AUDIT_JS, BRD_FILE,
# LEDGER_FILE, REPORT_NORMALIZE_JS, REPORT_RENDER_JS.
#
# Exit: 0 all instruments ran and found nothing · 1 findings · 2 an instrument could not run
#       (SIGINT/SIGTERM exit 2: instruments incomplete). The report is emitted on every exit
#       path, and nothing inside that emission can change the exit status the run earned.

set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
ROOT="$PROJECT_ROOT"
cd "$ROOT" || exit 2
BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# _tool NAME — where does this helper script actually live?
#
# BIN above is the directory THIS script sits in, which is only the project's bin/
# when the script was copied into the project. Run the shared toolkit copy against a
# project instead and BIN is the toolkit's project-bin/ — so a helper the project has
# in its own bin/ is invisible, and the run reports "not installed" for a file that is
# right there. Measured on PROJECT-C 2026-08-19: coverage-check.sh and review-module.sh
# both existed in <project>/bin/ and both came back INSTRUMENT FAULT.
#
# Search order, most specific first:
#   1. <project>/bin  — the project's own, possibly tuned, copy wins
#   2. $BIN           — alongside this script (the installed-copy case)
#   3. $MXTK_ROOT/bin and $MXTK_ROOT/project-bin — the shared toolkit
#   4. find_toolkit_root's bin/ and project-bin/ (_common.sh; the Toolkit root row, #672)
# Echoes the first hit; echoes <project>/bin/NAME when there is none, so the caller's
# own "not found" message names the place a reader would look first.
# Step 3 needs $MXTK_ROOT, and nothing exports it — so the toolkit half of the
# lookup is dead on every run where the caller did not set it by hand. That
# includes the installed-toolkit case this function exists to serve: run the
# toolkit's own copy and $BIN is project-bin/, while coverage-check.sh lives in
# the sibling bin/ — reported "not reachable" with the clone underfoot (measured
# on a project 2026-09-11). Resolve it the way close-task.sh already does, and
# never by hardcoding a clone path: that is how a routing row ends up valid on
# exactly one laptop.
#   a. the "Toolkit root" row of the project's CLAUDE.local.md Wiring block
#   b. the directory this script was installed from, if it still looks like a clone
if [ -z "${MXTK_ROOT:-}" ] && [ -f "$ROOT/CLAUDE.local.md" ]; then
  MXTK_ROOT=$(sed -n 's/^|[[:space:]]*Toolkit root[[:space:]]*|[[:space:]]*`\([^`]*\)`.*/\1/p' \
              "$ROOT/CLAUDE.local.md" | head -1)
fi
if [ -z "${MXTK_ROOT:-}" ]; then
  _self=$(cd "$BIN/.." 2>/dev/null && pwd)
  [ -d "${_self:-/nonexistent}/skills" ] && MXTK_ROOT="$_self"
fi
# Export it: the coverage rung runs coverage-preflight.sh as a child process, and that reads
# MXTK_ROOT from the environment. Derived but unexported, the rung reported INSTRUMENT FAULT
# "coverage-check.sh not found" with the clone resolved a few lines above (card-disbursement
# requirements-driven build, 2026-09-25).
[ -n "${MXTK_ROOT:-}" ] && export MXTK_ROOT

_tool() {
  local n="$1" d
  local tk; tk="$(find_toolkit_root 2>/dev/null || true)"
  for d in "$ROOT/bin" "$BIN" "${MXTK_ROOT:-}/bin" "${MXTK_ROOT:-}/project-bin" \
           "${tk:+$tk/bin}" "${tk:+$tk/project-bin}"; do
    [ -n "$d" ] && [ -x "$d/$n" ] && { printf '%s\n' "$d/$n"; return 0; }
  done
  printf '%s\n' "$ROOT/bin/$n"
}

MODULE="${1:-}"
[ -n "$MODULE" ] && [ "${MODULE#--}" = "$MODULE" ] || {
  sed -n '2,60p' "$0"; exit 2; }
shift

SKIP_MONKEY=0; SKIP_JOURNEYS=0; QUICK=0; PARALLEL_RUNTIME=0
for a in "$@"; do
  case "$a" in
    --skip-monkey)      SKIP_MONKEY=1 ;;
    --skip-journeys)    SKIP_JOURNEYS=1 ;;
    --quick)            QUICK=1; SKIP_MONKEY=1 ;;
    --parallel-runtime) PARALLEL_RUNTIME=1 ;;
    *) echo "unknown arg: $a" >&2; exit 2 ;;
  esac
done

OUTDIR="$ROOT/.claude/loop/verify/$MODULE"
mkdir -p "$OUTDIR"
STAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
SUMMARY="$OUTDIR/summary.tsv"
printf 'instrument\tverdict\trc\telapsed\tlog\n' > "$SUMMARY"

c_ok()   { printf '\033[32m%s\033[0m' "$1"; }
c_bad()  { printf '\033[31m%s\033[0m' "$1"; }
c_warn() { printf '\033[33m%s\033[0m' "$1"; }

FINDINGS=0
FAULTED=0

# Parallel-job bookkeeping for run_launch/run_join_all below. Indexed arrays only — no
# associative arrays — and always declared, even empty: macOS ships bash 3.2, and under
# `set -u`, expanding an array that was never declared at all (as opposed to declared empty)
# throws "unbound variable" on bash <4.4.
JOB_NAMES=(); JOB_LOGS=(); JOB_KINDS=(); JOB_TMOS=(); JOB_T0S=(); JOB_PIDS=()

# The scope of a verdict is GENERATED from what actually ran, never hardcoded.
#
# This existed as a fixed sentence claiming "the golden-path journey and a 24-round crash net",
# printed verbatim after `--skip-journeys --skip-monkey` and on any project where monkey.js is
# simply not installed. That is a false green inside the harness whose entire purpose is to retire
# false greens — see the header of this file. Measured 2026-08-18.
#
# A flag-skip stays exit 0: the operator asked for it. What must not survive is a verdict sentence
# claiming coverage the flag suppressed.
print_scope() {
  awk -F'\t' '
    NR > 1 {
      if      ($2 == "PASS")    pass = pass ? pass ", " $1 : $1
      else if ($2 == "INFO")    info = info ? info ", " $1 : $1
      else if ($2 == "SKIPPED" && $5 ~ /^\(N\/A/) na = na ? na "; " $1 " " $5 : $1 " " $5
      else if ($2 == "SKIPPED") skip = skip ? skip "; " $1 " " $5 : $1 " " $5
    }
    END {
      if (pass) print "  Verified: " pass
      if (info) print "  Ran, informational — does not gate: " info
      if (na)   print "  Not applicable: " na
      if (skip) print "  NOT MEASURED: " skip
      if (skip) print "                These are absent, not green."
    }' "$SUMMARY"
}

# coverage_waiver → the reason of a `Waived artifact coverage-ledger: <reason>` line in the
# register (PROJECT.md at the root or analysis/<name>/), the waiver gate-check.sh Stage 4 honours;
# nothing when there is none. HTML comments are skipped; a line with no reason is not a waiver.
coverage_waiver() {
  local r
  for r in "$ROOT/PROJECT.md" "$ROOT"/analysis/*/PROJECT.md; do
    [ -f "$r" ] || continue
    awk '/<!--/ { c = 1 } c { if ($0 ~ /-->/) c = 0; next }
      { l = $0; gsub(/[*_`>]/, "", l); sub(/^[ \t-]+/, "", l)
        if (tolower(l) ~ /^waived artifact coverage-ledger[ \t]*:/) {
          sub(/^[^:]*:[ \t]*/, "", l); sub(/[ \t]+$/, "", l); if (l != "") { print l; exit } } }' "$r"
  done | head -1
}

# Record a fault for something that could not even be attempted. Same bucket as a crashed
# instrument, because the consequence is identical: that property of the module is UNMEASURED.
fault() {
  local name="$1" why="$2" extra="${3:-}"
  printf '\n\033[1m── %s\033[0m\n' "$name"
  c_warn "  ! INSTRUMENT FAULT"; echo " — $why"
  [ -n "$extra" ] && echo "      $extra"
  printf '%s\tFAULT\t2\t-\t(%s)\n' "$name" "$why" >> "$SUMMARY"
  FAULTED=$((FAULTED+1))
}

# Portable timeout. macOS ships no `timeout(1)`, and coreutils' `gtimeout` is not a safe assumption
# either, so this is a watchdog around a backgrounded child.
#
# A timeout is a FAULT, never a FAIL. "The instrument did not finish" and "the feature is broken" are
# different reports, and collapsing them sends you to debug a page that was never measured. Measured:
# conformance-check once spent ~25s per ledger row (22 rows ≈ 9 min); since the 2026-09-02 watchdog fix
# it is ~1s per row (22 rows: 22.7s, 2026-11-06). These budgets stay generous on purpose — a budget tight enough to clip a healthy run manufactures faults, which is its
# own kind of lie.
#
# Neither the instrument nor its watchdog keeps fds 3/4 (the script's own stdout/stderr, pinned
# for the traps below), and a cancelled watchdog takes its sleep with it (#446): an orphaned
# `sleep 1800` holding fd 3 kept `verify-module.sh | tee` and `$(verify-module.sh)` waiting for
# up to 30 minutes after the verdict was printed.
#
# On timeout the watchdog kills the instrument's whole process tree, not just the PID it
# started (#541): page-scope.sh does its work in a `"$PY" - <<'PY'` child, which survived a
# kill of the bash parent, kept running, and wrote page-scope.json minutes after the rung was
# scored FAULT and the design audit had already read the previous run's file. Descendants are
# listed before anything is killed, so none is reparented out of reach. Where pgrep is absent
# (Git Bash) only the started PID is killed, as before.
_kill_tree() {
  local p="$1" c
  if command -v pgrep >/dev/null 2>&1; then  # portability-ok: guarded; without pgrep only the started PID is killed
    for c in $(pgrep -P "$p" 2>/dev/null); do _kill_tree "$c"; done  # portability-ok: pgrep -P is parent-PID, not grep -P; guarded above
  fi
  kill -9 "$p" 2>/dev/null
}
with_timeout() {
  local secs="$1"; shift
  "$@" 3>&- 4>&- & local child=$!
  # The sleep's own stdout/stderr go to /dev/null so a sleep that does leak can never hold a pipe
  # the caller reads (#908). Root cause of the leak: TERM landing after `sleep &` forked but before
  # `s=$!` ran (a fast instrument is cancelled within microseconds of the watchdog starting) made
  # the trap `kill ""` and exit, orphaning the sleep for the full budget. The trap now only exits
  # once it knows the sleep's pid; if TERM came first it leaves `stop` set and the body kills the
  # sleep itself the moment `$!` is known. Second cause, found by running 80 cancellations: a plain
  # TERM sent to the sleep in the window between its fork and its exec is swallowed by the copy of
  # this subshell's TERM trap it still carries (bash only sets a flag), so the sleep lives on. SIGKILL
  # cannot be caught, hence `kill -9` (a sleep has nothing to clean up).
  ( s=""; stop=""
    trap 'stop=1; if [ -n "$s" ]; then kill -9 "$s" 2>/dev/null; exit 0; fi' TERM
    sleep "$secs" >/dev/null 2>&1 & s=$!
    [ -n "$stop" ] && { kill -9 "$s" 2>/dev/null; exit 0; }
    wait "$s"
    kill -STOP "$child" 2>/dev/null; _kill_tree "$child" ) 3>&- 4>&- & local watchdog=$!
  wait "$child" 2>/dev/null; local rc=$?
  kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null
  # 137 = SIGKILL from the watchdog. Remap to 2 so it lands in the FAULT bucket.
  [ "$rc" -eq 137 ] && return 2
  return "$rc"
}

# _report_result <name> <log> <kind> <tmo> <rc> <secs> — the verdict/print/SUMMARY logic shared
# by run() (sequential) and run_join_all() (parallel), so the two paths cannot drift apart.
_report_result() {
  local name="$1" log="$2" kind="$3" tmo="$4" rc="$5" secs="$6"
  [ "$rc" -eq 2 ] && [ "$secs" -ge "$tmo" ] && \
    echo "TIMED OUT after ${tmo}s — did not finish, so nothing was measured." >> "$log"
  local verdict
  # ORDER IS THE LOGIC HERE. `*:0)` used to come first, which made the two arms below it
  # unreachable for a clean exit: every rc=0 stamped PASS, and `kind=info` could never produce
  # INFO at all. Harmless while every instrument exited nonzero on failure -- and actively
  # dangerous once one didn't. design-audit.js returned 0 on an instrument fault, so a run that
  # resolved zero pages and measured nothing was written to summary.tsv as PASS, and from there
  # into coherence-cadence.sh and build-plan-status.sh. Observed on a real field run:
  # `mode=static-only pages=0 fault=2` reported as PASS. Fault is checked FIRST because "did not
  # run" must never be readable as "ran and was clean".
  #
  # `stack:4` is test-stack-up.sh's "instrument blocked": the port `mxcli run --local` needs is
  # held by another process. Its own header says to record that as blocked, not as a test
  # failure — the app was never measured, so it is a FAULT, not a FINDING. Scoped to the stack
  # rung's kind on purpose: exit 4 means something else elsewhere (conformance-check.sh: NOT
  # APPLICABLE), so it is not a global remap.
  # `note:*` is an informational rung that is never a gate even when it could not measure
  # (canvas facts): checked before `*:2` so its rc 2 is an INFO row, not a FAULT that would
  # turn the module verdict INCOMPLETE. The log says it was unmeasured.
  [ "$kind" = note ] && [ "$rc" -ne 0 ] && \
    echo "NOT MEASURED (exit $rc) — informational rung, does not gate the verdict." >> "$log"
  case "$kind:$rc" in
    note:*)   verdict=INFO ;;
    *:2)      verdict=FAULT ;;
    stack:4)  verdict=FAULT ;;
    info:*)   verdict=INFO ;;
    *:0)      verdict=PASS ;;
    *)        verdict=FINDING ;;
  esac
  case "$verdict" in
    PASS)    c_ok    "  ✓ clean"; echo "  (${secs}s)" ;;
    FINDING) c_bad   "  ✗ findings"; echo " (exit $rc, ${secs}s) — $log"; FINDINGS=$((FINDINGS+1)) ;;
    FAULT)   c_warn  "  ! INSTRUMENT FAULT"; echo " (${secs}s) — did NOT complete: $log"; FAULTED=$((FAULTED+1)) ;;
    INFO)    c_warn  "  · info"; echo " (exit $rc, ${secs}s) — $log" ;;
  esac
  printf '%s\t%s\t%s\t%ss\t%s\n' "$name" "$verdict" "$rc" "$secs" "${log#$ROOT/}" >> "$SUMMARY"
  # Show the tail of anything that was not clean — a log path alone gets ignored.
  [ "$verdict" = PASS ] || tail -12 "$log" | sed 's/^/      /'
}

# run <name> <logfile> <kind> <timeout_s> -- <cmd...>
#   kind=gate   exit 1 => finding, exit 2 => instrument fault
#   kind=info   never fails the pass; recorded for the trend line
#   kind=note   as info, and even exit 2 / timeout stays INFO (never a gate, never a fault)
#   kind=stack  as gate, plus exit 4 (test-stack-up: port held by another process) => fault
# Blocks until the instrument finishes.
run() {
  local name="$1" log="$2" kind="$3" tmo="$4"; shift 5   # the literal --
  printf '\n\033[1m── %s\033[0m  \033[2m(budget %ss)\033[0m\n' "$name" "$tmo"
  local t0; t0=$(date +%s)
  with_timeout "$tmo" "$@" > "$log" 2>&1
  local rc=$?
  local secs=$(( $(date +%s) - t0 ))
  _report_result "$name" "$log" "$kind" "$tmo" "$rc" "$secs"
  return 0
}

# run_launch <name> <logfile> <kind> <timeout_s> -- <cmd...>
# Same contract as run(), but starts the instrument in the background and returns immediately.
# Call run_join_all afterward to wait for every launched job and report it — in launch order, not
# completion order, so the summary stays deterministic across runs.
run_launch() {
  local name="$1" log="$2" kind="$3" tmo="$4"; shift 5   # the literal --
  printf '\n\033[1m▶ %s\033[0m  \033[2m(budget %ss, running in parallel)\033[0m\n' "$name" "$tmo"
  local t0; t0=$(date +%s)
  ( with_timeout "$tmo" "$@" > "$log" 2>&1 ) &
  local n=${#JOB_PIDS[@]}
  JOB_NAMES[$n]="$name"; JOB_LOGS[$n]="$log"; JOB_KINDS[$n]="$kind"
  JOB_TMOS[$n]="$tmo";   JOB_T0S[$n]="$t0";   JOB_PIDS[$n]=$!
}

# run_join_all — wait for every run_launch()ed job and report each one. No-op if nothing was
# launched. The `[ ... ] || return 0` guard is load-bearing, not decorative: it is what keeps the
# `${JOB_PIDS[@]}`-style expansions below from ever running against an empty array under `set -u`.
run_join_all() {
  [ "${#JOB_PIDS[@]}" -gt 0 ] || return 0
  local i rc secs
  for i in "${!JOB_PIDS[@]}"; do
    wait "${JOB_PIDS[$i]}"; rc=$?
    secs=$(( $(date +%s) - JOB_T0S[$i] ))
    printf '\n\033[1m── %s\033[0m  \033[2m(result)\033[0m\n' "${JOB_NAMES[$i]}"
    _report_result "${JOB_NAMES[$i]}" "${JOB_LOGS[$i]}" "${JOB_KINDS[$i]}" "${JOB_TMOS[$i]}" "$rc" "$secs"
  done
  JOB_NAMES=(); JOB_LOGS=(); JOB_KINDS=(); JOB_TMOS=(); JOB_T0S=(); JOB_PIDS=()
}

# _exec — dispatch a runtime instrument to run() or run_launch(), gated by --parallel-runtime.
# One call site so every runtime instrument obeys the same flag without repeating the if/else.
_exec() {
  if [ "$PARALLEL_RUNTIME" -eq 1 ]; then run_launch "$@"; else run "$@"; fi
}

# ── Report emission — on EVERY exit path (harness-architecture.md §5 improvement 1) ─────────
# This is §2d's body, lifted into a function so `trap emit_report EXIT` can run it on the
# paths the old end-of-script placement missed: SIGINT nine minutes into conformance, a
# `set -u` death, any early exit. review-module.sh's pattern, mirrored deliberately. The
# normal path calls it explicitly at the §2d position (so the summary table and the final
# "report:" lines keep their order); the guard makes the trap's second call a no-op.
#
# NON-GATING BY CONSTRUCTION, one step past the design-audit rung: not even its FAULTS gate.
# This step renders the evidence, it does not add any — a module whose instruments all passed
# must not read INCOMPLETE because the renderer hiccupped, and a broken report pipeline is
# report-normalize's own selftest's problem, not this module's. So the rungs run through
# run()/_report_result() as usual (the summary rows and 50-/51- logs stay honest), and the
# FAULTED/FINDINGS counters are restored afterwards so the exit code belongs to the
# instruments alone. On the trap path the exit status is decided before the trap runs — the
# restore is kept anyway for the normal-path call, which happens BEFORE the verdict.
#
# NOTHING IN HERE MAY CALL `exit`. An EXIT trap preserves the script's real exit status
# unless the trap body exits — that is the classic trap bug, and it would let a renderer
# failure overwrite a verdict the instruments earned. prior_rc is captured first (before any
# command in the body can clobber $?) and used only for the honest trap-path message.
RENDER_OK=0
REPORT_EMITTED=0
emit_report() {
  local prior_rc=$?
  local mode="${1:-trap}"
  [ "$REPORT_EMITTED" -eq 0 ] || return 0
  REPORT_EMITTED=1
  local pre_faulted=$FAULTED pre_findings=$FINDINGS
  local norm="${REPORT_NORMALIZE_JS:-$ROOT/tests/e2e/report-normalize.js}"
  local rend="${REPORT_RENDER_JS:-$ROOT/tests/e2e/report-render.js}"
  if [ ! -f "$SUMMARY" ]; then
    # Very-early death: not even the summary exists. There is nothing to normalize and no
    # fault() row to write it into — emit what can be emitted (nothing) and say so, once.
    echo "" >&2
    echo "  report: NOT PRODUCED — this run ended before any instrument wrote to the summary," >&2
    echo "          so there is nothing to normalize. Aborted before start, not clean." >&2
    return 0
  fi
  if [ ! -f "$norm" ] || [ ! -f "$rend" ]; then
    fault "report (normalize + render)" \
          "engine not installed at ${norm#$ROOT/} / ${rend#$ROOT/}" \
          "docs/report.json and docs/verification/report.html were NOT (re)generated. Run bin/sync-project.sh to install the tests/e2e engine, or set REPORT_NORMALIZE_JS / REPORT_RENDER_JS."
  else
    run "report (normalize → docs/report.json)" "$OUTDIR/50-report-normalize.log" info 300 -- \
      node "$norm" --out docs/report.json
    if [ -s "$ROOT/docs/report.json" ]; then
      run "report (render → docs/verification/report.html)" "$OUTDIR/51-report-render.log" info 300 -- \
        node "$rend" --in docs/report.json --out docs/verification/report.html
      [ -s "$ROOT/docs/verification/report.html" ] && RENDER_OK=1
    else
      fault "report (render → docs/verification/report.html)" \
            "normalize wrote no docs/report.json — nothing to render" \
            "See ${OUTDIR#$ROOT/}/50-report-normalize.log for why."
    fi
  fi
  # Restore the counters: the rows above stay in the summary (visible, named), the exit code
  # does not move on their account. See the NON-GATING note at the head of this function.
  FAULTED=$pre_faulted; FINDINGS=$pre_findings
  if [ "$mode" = "trap" ]; then
    # Abnormal end: §3 never runs, so its "report:" lines are printed here — an aborted run
    # must still say where its report landed, or "aborted" reads as "never started".
    echo ""
    if [ "$RENDER_OK" -eq 1 ]; then
      echo "  report: docs/verification/report.html (the human surface) · docs/report.json (machine)"
      echo "          Emitted by the EXIT trap after an early exit (status $prior_rc): it reflects"
      echo "          what the instruments had written when the run ended, NOT a completed pass."
    else
      echo "  report: NOT PRODUCED this run — see the report rows above; the exit status"
      echo "          ($prior_rc) is unaffected (the report renders evidence, it does not add any)."
    fi
  fi
  return 0
}
# The traps write to the SCRIPT's stdout/stderr, pinned here on fds 3/4 — not to whatever
# happens to be redirected when the signal lands. A trap that fires mid-instrument executes
# while run()'s `> "$log" 2>&1` redirection is active, so without this the INTERRUPTED
# message and the whole report emission vanish into the interrupted instrument's log file
# (measured 2026-08-22: SIGINT during the stack rung put all of it in 00-stack.log).
exec 3>&1 4>&2
trap 'emit_report trap 1>&3 2>&4' EXIT
# An interrupted run is still a run that happened, and it must still leave a report saying
# how far it got. Without this, Ctrl-C on the 9-minute conformance rung leaves nothing on
# disk and the next reader cannot tell an aborted verify from a verify nobody started.
# exit 2 is honest — instruments incomplete — and it lands in the EXIT trap above.
trap '{ echo ""; c_warn "  ! INTERRUPTED"; echo " — emitting the partial report"; } 1>&3 2>&4; exit 2' INT TERM

echo "══ verify-module: $MODULE ══  $STAMP"

# ── 0. Stack ────────────────────────────────────────────────────────────────
# First, and separately, because everything downstream reads as "the feature is broken" when it is
# actually "nothing was listening". test-stack-up --check also resolves and PUBLISHES the real port,
# so the runtime instruments below cannot be pointed at a guessed one.
STACK_OK=0
if [ -x "$(_tool test-stack-up.sh)" ]; then
  run "stack (test-stack-up --check)" "$OUTDIR/00-stack.log" stack 60 -- \
    "$(_tool test-stack-up.sh)" --check
  grep -q "^stack (test-stack-up --check)	PASS" "$SUMMARY" && STACK_OK=1
  # "app up with a caveat" is not "app down", and reporting it as one sends the reader
  # to debug a stack that is running fine. test-stack-up exits 1 for BOTH "nothing is
  # listening" and "the app is serving but something around it is wrong" (on 2026-08-19:
  # the Dockerised app could not reach the host mock). Split them: STACK_UP is about
  # whether anything answers, STACK_WHY carries the real reason downstream.
  STACK_UP=0; STACK_WHY=""
  if grep -q "App serving on" "$OUTDIR/00-stack.log" 2>/dev/null; then
    STACK_UP=1
    # Match on CONTENT, not on the leading marker: the log is coloured, so the "!" is
    # preceded by an ANSI escape and "^\s*!" never matches. Strip escapes, then filter.
    STACK_WHY=$(sed $'s/\033\[[0-9;]*m//g' "$OUTDIR/00-stack.log" 2>/dev/null \
                | grep -E "CANNOT|INVALID|not serving|→" | head -4 \
                | sed 's/^[[:space:]]*/      /')
  fi
else
  fault "stack (test-stack-up --check)" "bin/test-stack-up.sh not installed" \
        "Without it the app port is a guess, so no runtime instrument below can be trusted."
fi

# ── 0b. Catalog freshness — refresh a catalog the .mpr has outrun, BEFORE §1 reads it ───────
# `mxcli test … --attach` rewrites the .mpr even when it leaves the model as it found it, so
# "seed with test --attach, then verify the module" — the obvious order — always left the
# graph sweep reading a catalog older than the .mpr: FAULT "catalog is stale", run INCOMPLETE,
# no model defect behind it (#153; card-disbursement build, 2026-09-26: 0 of 666 Unit rows
# differed). The remedy the FAULT names is REFRESH CATALOG FULL (~6s), so run it here, before
# the parallel instruments start and so while nothing in this run holds the catalog. When it
# cannot run (no ./mxcli, refresh fails) nothing changes: graph-sweep's own freshness guard
# still FAULTs on the stale catalog, which is the right verdict for a graph nobody rebuilt.
_vm_mpr="$(find_mpr 2>/dev/null)" || _vm_mpr=""
_vm_db="$(dirname "${_vm_mpr:-.}")/.mxcli/catalog.db"
if [ -n "$_vm_mpr" ] && [ -f "$_vm_db" ] && [ "$_vm_mpr" -nt "$_vm_db" ]; then
  if _vm_mx="$(find_project_mxcli)"; then
    printf '\n\033[1m▶ catalog older than the .mpr — REFRESH CATALOG FULL\033[0m\n'
    if "$_vm_mx" -p "$_vm_mpr" -c 'REFRESH CATALOG FULL' > "$OUTDIR/09-catalog-refresh.log" 2>&1; then
      echo "  refreshed (log: $OUTDIR/09-catalog-refresh.log)"
    else
      c_warn "  ! catalog refresh failed"; echo " — the graph sweep will FAULT on the stale catalog (log: $OUTDIR/09-catalog-refresh.log)"
    fi
  else
    c_warn "  ! catalog older than the .mpr and no ./mxcli to refresh it"; echo " — the graph sweep will FAULT"
  fi
fi

# ── 1. Model-side instruments (no app required) ─────────────────────────────
# These three share no state and touch no app, so they always run in parallel — unlike the
# runtime instruments in §2 there is nothing here to race on and no login session to spend, so
# this needs no opt-in flag.
# Rung budgets in seconds, overridable for big plans or loaded machines (TK-008):
#   VM_TMO_CONFORMANCE (1200)  VM_TMO_GRAPH (300)  VM_TMO_COVERAGE (1200)  VM_TMO_JOURNEYS (900)
#   VM_TMO_PAGESCOPE (900) — was a fixed 300 until #541: ~90 pages at ~4.8 s each needed ~7.5 min
# Coverage was 300 until #446: 12 BRDs on a loaded machine ran 48 s of measurement plus ~290 s
# of phantom pass and timed out with a complete, clean log.
if [ -x "$(_tool conformance-check.sh)" ]; then
  run_launch "conformance (ledger claims vs live model)" "$OUTDIR/10-conformance.log" gate "${VM_TMO_CONFORMANCE:-1200}" -- \
    "$(_tool conformance-check.sh)" --module "$MODULE"
else
  fault "conformance (ledger claims vs live model)" "bin/conformance-check.sh not installed"
fi

if [ -x "$(_tool graph-sweep.sh)" ]; then
  run_launch "graph sweep (orphans + wiring shape)" "$OUTDIR/11-graph.log" gate "${VM_TMO_GRAPH:-300}" -- \
    "$(_tool graph-sweep.sh)" --module "$MODULE"
else
  fault "graph sweep (orphans + wiring shape)" "bin/graph-sweep.sh not installed"
fi

# Coverage needs a BRD and a ledger. If either is missing that is a FAULT and not a pass: "no
# requirements to check against" is precisely the hole that let several projects ship with no
# coverage ledger at all, so coverage-check.sh and the review agent had nothing to run and their
# absence read as silence.
# A ledger is a file OR a per-BRD directory (<Module>/coverage-ledger/<BRD>.md) — LEDGER_FILE
# documents both (conformance-check.sh, coverage-preflight.sh). Testing only `-f` sent a directory
# LEDGER_FILE silently to architecture/coverage-ledger.md (review of #307, 2026-10-13).
# Without LEDGER_FILE, the one shared lookup (mxtk_resolve_ledger, _common.sh — #673; it also
# knows the flat <Module>-coverage-ledger.md this hint missed).
resolve_ledger_hint() {
  local l="${LEDGER_FILE:-}"
  if [ -z "$l" ]; then
    mxtk_resolve_ledger "$ROOT" "$MODULE" || printf '%s\n' "$ROOT/architecture/coverage-ledger.md"
    return 0
  fi
  [ -f "$l" ] || [ -d "$l" ] || l="$ROOT/architecture/coverage-ledger.md"
  printf '%s\n' "$l"
}
LEDGER="$(resolve_ledger_hint)"
BRD="${BRD_FILE:-}"
if [ -z "$BRD" ]; then
  for pat in "$ROOT"/analysis/*/brd/*.brd.json "$ROOT"/analysis/*/knowledge-base/brd/*.brd.json; do
    [ -f "$pat" ] && { BRD="$pat"; break; }
  done
fi
# coverage-check.sh lives in the TOOLKIT's bin/, not in project-bin/, so a wired project does not
# automatically receive a copy. Look in the project first (a hardened local copy wins), then at the
# toolkit itself via $MXTK_ROOT. Faulting with "not installed" when the toolkit is sitting right
# there would be a fault we manufactured ourselves.
COVERAGE_CHECK="${COVERAGE_CHECK:-}"
if [ -z "$COVERAGE_CHECK" ]; then
  for c in "$(_tool coverage-check.sh)" "${MXTK_ROOT:-}/bin/coverage-check.sh" \
           "$(t="$(find_toolkit_root 2>/dev/null)"; printf '%s' "${t:+$t/bin/coverage-check.sh}")"; do
    [ -n "$c" ] && [ -x "$c" ] && { COVERAGE_CHECK="$c"; break; }
  done
fi
if [ -z "$COVERAGE_CHECK" ]; then
  fault "coverage (BRD leaves)" "coverage-check.sh not found" \
        "Looked in bin/ and \$MXTK_ROOT/bin. Set COVERAGE_CHECK=<path>, or copy the toolkit's bin/coverage-check.sh into the project."
else
  # Route through coverage-preflight.sh, which GRADES what is present instead of demanding the
  # ideal artefact. The old form here was `elif [ -f "$LEDGER" ] && [ -n "$BRD" ]` with a blanket
  # FAULT otherwise — which meant the four fallback levels added 2026-08-20 were unreachable from
  # the one command every module review runs, i.e. built and never invoked. That is the same
  # failure as report-normalize.js never being called from this script (improvement-plan Finding 2),
  # and it would have shipped the whole grading layer dead on arrival.
  #
  # The preflight resolves the ledger (all three path shapes) and the BRD itself, so the $LEDGER /
  # $BRD guesses above are passed only as hints. Its exit codes: 0/1 measured (levels 1-2, the
  # engine's own verdict), 3 NOT MEASURED (BRDs but no `claims` — an honest denominator plus the
  # named remedy), 4 NOT APPLICABLE (no BRD at all — nothing produced a spec for this module).
  # 3 and 4 are not passes and not faults; they are graded absences, and the rung says which.
  PREFLIGHT="$(_tool coverage-preflight.sh)"
  # A `Waived artifact coverage-ledger: <reason>` register line — the waiver gate-check.sh Stage 4
  # honours — makes this rung informational: it still runs and prints, it no longer gates. Without
  # it, a plan written before SECTION-WIDE (#641: `F001/microflows/* (5)` in one row) went red on
  # every module verify after sync, with no recorded way out but rewriting the plan mid-build.
  COV_KIND=gate; COV_NAME="coverage (BRD leaves: UNCLAIMED/PHANTOM/DOUBLE)"
  COV_WAIVE="$(coverage_waiver)"
  [ -n "$COV_WAIVE" ] && { COV_KIND=info; COV_NAME="$COV_NAME — waived: $COV_WAIVE"; }
  if [ -n "$PREFLIGHT" ] && [ -x "$PREFLIGHT" ]; then
    run_launch "$COV_NAME" "$OUTDIR/12-coverage.log" "$COV_KIND" "${VM_TMO_COVERAGE:-1200}" -- \
      "$PREFLIGHT" --summary ${MODULE:+--module "$MODULE"}
  elif [ -f "$LEDGER" ] && [ -n "$BRD" ]; then
    # Preflight absent (an older wired project that has not synced). Fall back to the engine
    # directly — level 1 only, which is what this rung did before the grading layer existed.
    run_launch "$COV_NAME" "$OUTDIR/12-coverage.log" "$COV_KIND" "${VM_TMO_COVERAGE:-1200}" -- \
      "$COVERAGE_CHECK" --summary "$BRD" "$LEDGER"
  else
    fault "coverage (BRD leaves)" \
          "coverage-preflight.sh not installed, and no ledger+BRD to measure directly" \
          "Requirement traceability for this module is UNMEASURED, not clean. Run bin/sync-project.sh to install coverage-preflight.sh, which grades what IS present instead of requiring a ledger."
  fi
fi

echo ""
echo "  waiting on model-side instrument(s)..."
run_join_all

# ── 1b. Review: the model-side instruments, as one report.json ──────────────
# INFO, not gate. The rungs above already gate on these same measurements; gating again would
# double-count one finding and make the summary read worse than the model is. What this rung adds is
# the ARTEFACT: a schema-conformant report.json carrying the wiring/orphan findings structurally and
# an explicit journey `fault`, so nobody can read a model-side pass as app-side evidence. run() still
# lands rc 2 in the FAULT bucket even for an info rung — a report that could not be written is a
# hole, not a formality.
#
# --reuse-conformance: conformance was measured at rung 1 (~1s per ledger row). Measuring it
# a second time in the same pass buys nothing. The path is passed unconditionally: if rung 1 faulted
# the file is absent, review says so and FAULTS, which is the truth — nothing was measured — and it
# costs seconds instead of minutes.
# The path names the run's BASE report; a per-BRD ledger writes report-<date>-<BRD>.tsv instead
# (and no base file), and review-module.sh reads every report-<date>*.tsv sibling with it — so
# the reuse finds a per-BRD module's rows rather than FAULTing on "does not exist" (2026-10-13).
if [ -x "$(_tool review-module.sh)" ]; then
  run "review (model vs decided — report.json)" "$OUTDIR/13-review.log" info 600 -- \
    "$(_tool review-module.sh)" "$MODULE" --json-only \
    --out "$OUTDIR/review-report.json" \
    --reuse-conformance "docs/conformance/report-$(date +%Y-%m-%d).tsv"
else
  fault "review (model vs decided — report.json)" "bin/review-module.sh not installed" \
        "No structured report.json for this module; the summary below is the only artefact."
fi

# ── 1c. Canvas facts: how this module's microflows read in Studio Pro ───────
# INFO, never a gate (project-bin/mf-canvas-facts.py header documents the facts). The instrument
# prints facts, not verdicts: in the one app it was measured on, LEFTWARD and TURN occurred in 5%
# of hand-drawn flows and in 6% of the generated ones, and a SENSE fact is a prompt to read the
# true branch. Because it is never a gate, nothing here touches FAULTED: a flow it could not read
# (rc 2), a timeout, no Python (Git Bash) or no .mpr is an INFO row saying NOT MEASURED.
_vm_canvas="$(_tool mf-canvas-facts.py)"
_vm_py="$(resolve_py 2>/dev/null)" || _vm_py=""
_vm_canvas_name="canvas facts (mf-canvas-facts — informational)"
if [ -x "$_vm_canvas" ] && [ -n "$_vm_py" ] && [ -n "$_vm_mpr" ]; then
  run "$_vm_canvas_name" "$OUTDIR/14-canvas-facts.log" note 300 -- \
    "$_vm_py" -I "$_vm_canvas" "$_vm_mpr" --module "$MODULE"
else
  _vm_canvas_why="needs bin/mf-canvas-facts.py (+ mxpatch.py, mxunit_bson.py), Python 3 and the .mpr"
  printf '\n\033[1m── %s\033[0m\n' "$_vm_canvas_name"
  c_warn "  · info"; echo " — NOT MEASURED: $_vm_canvas_why (informational, does not gate)"
  echo "      Run bin/sync-project.sh to install the scripts."
  printf '%s\tINFO\t-\t-\t(NOT MEASURED: %s)\n' "$_vm_canvas_name" "$_vm_canvas_why" >> "$SUMMARY"
fi

# ── 1d. Harness scan: test scripts that sign in without the toolkit's harness (#567) ─────
# INFO, never a gate. A hand-written acceptance script that signs in and never signs out (or
# only GETs /logout) holds a server session per run, and a trial runtime then refuses every
# login (measured-claims.md §4). Project-wide, one grep pass, no app needed.
_vm_hscan="$(_tool harness-scan.sh)"
if [ -x "$_vm_hscan" ]; then
  run "harness scan (hand-rolled test scripts — informational)" "$OUTDIR/15-harness-scan.log" note 60 -- \
    env PROJECT_ROOT="$ROOT" bash "$_vm_hscan"
else
  printf '%s\tINFO\t-\t-\t(NOT MEASURED: bin/harness-scan.sh not installed; run bin/sync-project.sh)\n' \
    "harness scan (hand-rolled test scripts — informational)" >> "$SUMMARY"
fi

# ── 2. Runtime instruments (need the app) ───────────────────────────────────
# F-042 (field build, 2026-08-28): design-audit.js reads .claude/loop/page-scope.json for
# its page denominator, but nothing in any mandatory chain ever GENERATED that file — its
# producer (bin/page-scope.sh) was wired into no step, so the audit either faulted on a
# missing scope or ran against a stale one. Generate/refresh it here, before its consumers: the
# journeys rung (a module with 0 pages in it is N/A, #446) and the design audit. info, not
# gate: a scope refresh that fails leaves the audit to report the missing/stale scope itself.
PAGE_SCOPE_SH="${PAGE_SCOPE_SH:-$(_tool page-scope.sh)}"
if [ -x "$PAGE_SCOPE_SH" ]; then
  run "page scope (denominator for the design audit)" "$OUTDIR/39-page-scope.log" info "${VM_TMO_PAGESCOPE:-900}" -- \
    "$PAGE_SCOPE_SH"
else
  fault "page scope (denominator for the design audit)" "not installed at ${PAGE_SCOPE_SH#$ROOT/}" \
        "Set PAGE_SCOPE_SH, or install bin/page-scope.sh. The design audit's page denominator is whatever stale .claude/loop/page-scope.json says, or nothing."
fi

PAGE_SCOPE_JSON="$ROOT/.claude/loop/page-scope.json"
# _module_pages — this module's page count from THIS run's page scope; empty when unknown (the
# scope did not run clean this time, or does not list the module). Read from counts.perModule.
_module_pages() {
  grep -q "^page scope (denominator for the design audit)	INFO	0	" "$SUMMARY" || return 0
  awk -v m="$MODULE" '/"perModule"/ { on = 1; next } on && /}/ { exit }
    on && $1 == "\"" m "\":" { v = $2; sub(/,$/, "", v); print v; exit }' "$PAGE_SCOPE_JSON" 2>/dev/null
}
MODULE_PAGES="$(_module_pages)"

# Tests this module has in a shape the journey runner does not walk (#446: tests/<module>.test.sh
# playwright-cli scripts, 28 checks passing, reported as "no journeys"). Named, never run here.
OTHER_SHAPE=""
for _t in "$ROOT"/tests/*.test.sh "$ROOT"/tests/*/*.test.sh; do
  [ -f "$_t" ] || continue
  case "$(basename "$_t" | tr '[:upper:]' '[:lower:]')" in
    "$(printf '%s' "$MODULE" | tr '[:upper:]' '[:lower:]')"*) OTHER_SHAPE="$OTHER_SHAPE ${_t#$ROOT/}" ;;
  esac
done

# The e2e harness dependencies (playwright; axe-core for the rendered design audit), probed once,
# from where the harness scripts sit (JOURNEY_RUNNER / MONKEY_JS / DESIGN_AUDIT_JS when set, else
# tests/e2e/). Without them journeys, monkey and the rendered design audit each FAULTed with their
# own wording (#446: 16 of 19 design audit faults); now one row names the one fix and the
# dependent rungs say they were not run. PW_OK gates journeys + monkey, AXE_OK the rendered audit.
PW_FIX="(cd \"$ROOT\" && npm install playwright axe-core && npx playwright install chromium)"
PW_OK=1; AXE_OK=1; _E2E_DIRS=()
for _j in "${JOURNEY_RUNNER:-$ROOT/tests/e2e/journey-runner.js}" "${MONKEY_JS:-$ROOT/tests/e2e/monkey.js}" \
          "${DESIGN_AUDIT_JS:-$ROOT/tests/e2e/design-audit.js}"; do
  [ -f "$_j" ] && _E2E_DIRS+=("$(dirname "$_j")")
done
if [ "${#_E2E_DIRS[@]}" -gt 0 ]; then
  if ! command -v node >/dev/null 2>&1; then
    PW_OK=0; AXE_OK=0; _E2E_MISSING="node"
  else
    _E2E_MISSING="$(node -e 'const p = process.argv.slice(1); for (const m of ["playwright", "axe-core"])
      { try { require.resolve(m, { paths: p }) } catch (e) { console.log(m) } }' "${_E2E_DIRS[@]}" 2>/dev/null | tr '\n' ' ')"
    case "$_E2E_MISSING" in *playwright*) PW_OK=0; AXE_OK=0 ;; esac
    case "$_E2E_MISSING" in *axe-core*) AXE_OK=0 ;; esac
  fi
  _E2E_MISSING="${_E2E_MISSING% }"
  if [ -n "$_E2E_MISSING" ]; then
    _fix="$PW_FIX"; [ "$_E2E_MISSING" = node ] && _fix="install Node.js LTS, then $PW_FIX"
    _dep="the rendered design audit"; [ "$PW_OK" -eq 0 ] && _dep="journeys, monkey and $_dep"
    fault "e2e harness dependency" "not installed: $_E2E_MISSING" \
          "The one fix: $_fix. Not run because of it: $_dep."
  fi
fi

# The login credential, probed once, the way PW_OK is (#659). journey-runner refuses the template
# placeholder password in its own preflight (#278), but monkey.js has no preflight: it logged in as
# the placeholder user three times, then the fallback account, and each rejected attempt counts
# toward the demo account's lockout. Same rule as journey-runner.js's preflight: config.js's
# passSource === 'template placeholder', unless ALLOW_CONFIG_CREDENTIALS=1. An older hand-edited
# config.js without passSource is NOT refused here (it may carry a real password while TEST_PASS
# is unset): its instruments' own preflights decide, as when config.js cannot be loaded. One FAULT row carries the reason; journeys
# and monkey are SKIPPED as its dependents. config.js is only read here (ALLOW_UNVERIFIED_APP=1 lets
# it load without the stack's ownership marker; nothing is contacted). A config.js that cannot be
# read leaves CRED_OK=1: each instrument's own preflight still decides.
CRED_OK=1
# #944: the rendered design audit signs in too, so the probe also runs when it will (stack verified,
# axe-core present, design-audit.js installed), and a BLANK user or password (#929: a project
# credentials() that fails closed to '' when its persona variables are not exported) is refused
# like the placeholder — whatever ALLOW_CONFIG_CREDENTIALS says — unless the app opens already
# signed in (cfg.allowNoLogin, ALLOW_NO_LOGIN=1, #886). On a refusal the design audit runs
# --static-only (it contacts no app) and journeys/monkey are SKIPPED as before.
_cred_users=""
{ [ "$SKIP_JOURNEYS" -eq 0 ] || [ "$SKIP_MONKEY" -eq 0 ]; } && _cred_users="journeys and monkey"
if [ "${STACK_OK:-0}" -eq 1 ] && [ "$AXE_OK" -eq 1 ] && [ -f "${DESIGN_AUDIT_JS:-$ROOT/tests/e2e/design-audit.js}" ]; then
  _cred_users="${_cred_users:+journeys, monkey and }the rendered design audit"
fi
if [ -n "$_cred_users" ]; then
  _cfg_js=""
  for _d in ${_E2E_DIRS[@]+"${_E2E_DIRS[@]}"}; do [ -f "$_d/config.js" ] && { _cfg_js="$_d/config.js"; break; }; done
  if [ -n "$_cfg_js" ] && command -v node >/dev/null 2>&1; then
    _cred="$(ALLOW_UNVERIFIED_APP=1 node -e 'const c = (require(process.argv[1]).cfg) || {};
      const blank = !c.allowNoLogin && ((typeof c.user === "string" && !c.user.trim()) || c.passSource === "unset");
      const ph = c.passSource === "template placeholder" && process.env.ALLOW_CONFIG_CREDENTIALS !== "1";
      console.log(blank ? `blank\t${c.user || ""}` : ph ? `placeholder\t${c.user || ""}` : "ok")' "$_cfg_js" 2>/dev/null | tail -1)"
    case "$_cred" in
      blank*)
        CRED_OK=0
        _u="${_cred#blank?}"; _what="user name"; [ -n "$_u" ] && _what="password for \"$_u\""
        fault "e2e credentials" "not run: persona credentials not set (blank $_what)" \
              "$(printf '%s\n' "SETUP  credentials: the sign-in $_what is blank — $_cred_users would submit a blank login the app rejects, and each rejected attempt counts toward the account lockout." \
                 "      Fix: set TEST_USER / TEST_PASS in git-ignored .env (or the variables your project.config.js credentials() reads) and load it first (\`set -a; . ./.env; set +a\`). An app that opens already signed in sets ALLOW_NO_LOGIN=1." \
                 "      Not run because of it: $_cred_users. No login was attempted.")"
        ;;
      placeholder*)
        CRED_OK=0
        fault "e2e credentials" "credentials: TEST_PASS unset, template placeholder password" \
              "$(printf '%s\n' "SETUP  credentials: TEST_PASS is unset — $_cred_users would log in as \"${_cred#placeholder?}\" with project.config.template.js's placeholder password, then the fallback account; each rejected attempt counts toward the account lockout." \
                 "      Fix: keep the real demo password in git-ignored .env as DEMO_PASSWORD (never in the committed project.config.js), and export TEST_USER / TEST_PASS or DEMO_PASSWORD (e.g. \`set -a; . ./.env; set +a\`), or ALLOW_CONFIG_CREDENTIALS=1 if the placeholder is the real demo password." \
                 "      Not run because of it: $_cred_users. No login was attempted.")"
        ;;
    esac
  fi
fi

JOURNEY_DIR="${JOURNEY_DIR:-$ROOT/journeys}"
JOURNEY_RUNNER="${JOURNEY_RUNNER:-$ROOT/tests/e2e/journey-runner.js}"
MONKEY_JS="${MONKEY_JS:-$ROOT/tests/e2e/monkey.js}"

if [ "$STACK_OK" -eq 0 ] && [ "${STACK_UP:-0}" -eq 0 ]; then
  fault "runtime instruments" "app not serving" \
        "Journeys and monkey did NOT run. This report covers the model only."
elif [ "$STACK_OK" -eq 0 ] && [ "${ALLOW_CAVEATED_STACK:-0}" -ne 1 ]; then
  # The app IS up. Something around it is not, and running anyway would manufacture
  # findings: a journey whose REST feed is unreachable renders an empty grid and captures
  # zero spans, which reads as "the feature is broken" when nothing about the feature was
  # exercised. That false red costs more than the missing run, so it stays blocked — but
  # with the actual reason, not "stack not up".
  fault "runtime instruments" "app is up, but the stack has findings — running now would produce false failures" \
        "$(printf '%s\n' "${STACK_WHY:-      see 00-stack.log}" \
           "      Journeys and monkey did NOT run." \
           "      If this module does not depend on the above, re-run with ALLOW_CAVEATED_STACK=1;" \
           "      results are then reported as caveated, never as clean.")"
else
  if [ "$PARALLEL_RUNTIME" -eq 1 ]; then
    c_warn "  ! PARALLEL RUNTIME"; echo " — journeys/monkey below run concurrently (--parallel-runtime)."
    echo "      A Mendix trial licence caps concurrent sessions: two logins racing on the same"
    echo "      runtime can produce a spurious login refusal (INVALID, not a real FAIL) that has"
    echo "      nothing to do with $MODULE's correctness (measured 2026-08-18, see journey-runner.js)."
    echo "      Results below are reported as caveated, never as clean — if anything reads INVALID,"
    echo "      re-run with the flag omitted before trusting the result."
  fi

  JOURNEY="$JOURNEY_DIR/$MODULE.journey.json"
  # One journey per file under journeys/<Module>/ is the folder form (#542): the runner takes
  # several files, and a module with eight journeys there read FAULT "no journeys/<M>.journey.json".
  # The single file wins when both exist (unchanged); else every journeys/<M>/*.journey.json is
  # walked in one run. A journey whose persona is not TEST_USER reads INVALID with the remedy
  # (the runner's own one-run-per-role rule) — loud, never skipped.
  JOURNEY_FILES=()
  if [ -f "$JOURNEY" ]; then
    JOURNEY_FILES=("$JOURNEY")
  elif [ -d "$JOURNEY_DIR/$MODULE" ]; then
    for _jf in "$JOURNEY_DIR/$MODULE"/*.journey.json; do [ -f "$_jf" ] && JOURNEY_FILES+=("$_jf"); done
    [ "${#JOURNEY_FILES[@]}" -gt 0 ] && JOURNEY="$JOURNEY_DIR/$MODULE/"
  fi
  if [ "$SKIP_JOURNEYS" -eq 1 ]; then
    printf '\n\033[1m── journeys\033[0m\n'; c_warn "  · skipped by flag"; echo ""
    printf 'journeys\tSKIPPED\t0\t-\t(--skip-journeys)\n' >> "$SUMMARY"
  elif [ "${#JOURNEY_FILES[@]}" -eq 0 ] && [ "$MODULE_PAGES" = 0 ]; then
    # A module with no pages (a REST client, a mock service) cannot have a UI journey: the runner
    # knows UI steps only. Not applicable, so neither a fault nor a pass.
    printf '\n\033[1m── journeys\033[0m\n'; c_warn "  · not applicable"; echo " — $MODULE has 0 pages in the page scope"
    printf 'journeys\tSKIPPED\t0\t-\t(N/A: %s has 0 pages in .claude/loop/page-scope.json; its proof is its unit/trace suite, its journey is owed by the first page that calls it)\n' "$MODULE" >> "$SUMMARY"
  elif [ "${#JOURNEY_FILES[@]}" -eq 0 ]; then
    fault "journeys" "no ${JOURNEY#$ROOT/} (nor ${JOURNEY_DIR#$ROOT/}/$MODULE/*.journey.json)" \
          "The golden path for $MODULE is UNTESTED end-to-end. Page-stop specs, if any, check that pages render — not that the journey through them does what was specified.${OTHER_SHAPE:+ Tests exist in another shape, not walked by the runner:$OTHER_SHAPE}"
  elif [ ! -f "$JOURNEY_RUNNER" ]; then
    fault "journeys" "no journey runner at ${JOURNEY_RUNNER#$ROOT/}" \
          "Set JOURNEY_RUNNER, or see the journey-proof.md skill for the harness this expects."
  elif [ "$PW_OK" -eq 0 ]; then
    printf 'journeys\tSKIPPED\t0\t-\t(not run: needs playwright, see the e2e harness dependency row)\n' >> "$SUMMARY"
  elif [ "$CRED_OK" -eq 0 ]; then
    printf 'journeys\tSKIPPED\t0\t-\t(not run: credentials, see the e2e credentials row)\n' >> "$SUMMARY"
  else
    [ "${#JOURNEY_FILES[@]}" -gt 1 ] && echo "  journeys: ${#JOURNEY_FILES[@]} file(s) in ${JOURNEY#$ROOT/}"
    # Persona preflight: a persona that is not a demo user fails every login after ~100 s each
    # (speed-night B: 11 runs, 19 min, unflagged). One `show demo users` first; ONE LINE PER MISSING
    # PERSONA, and the journeys are not started. Unmeasurable (rc 2) is named and does not block.
    _PPF="$BIN/persona-preflight.sh"; _PPF_RC=0
    if [ -f "$_PPF" ]; then
      _PPF_OUT="$(bash "$_PPF" "${JOURNEY_FILES[@]}" 2>&1)" || _PPF_RC=$?
      case "$_PPF_RC" in
        0) echo "  $(printf '%s\n' "$_PPF_OUT" | tail -1)" ;;
        1) fault "journeys" "persona preflight: a persona the journeys log in as is not a usable demo user -- journeys NOT started" \
                 "$(printf '%s\n' "$_PPF_OUT" | sed 's/^/      /')"
           printf '%s\n' "$_PPF_OUT" > "$OUTDIR/19-persona-preflight.log" ;;
        *) echo "  ! persona preflight could not measure (rc $_PPF_RC): $(printf '%s\n' "$_PPF_OUT" | tail -1)" ;;
      esac
    fi
    if [ "$_PPF_RC" -ne 1 ]; then
    _exec "journeys (UI + ordered spans + data effects)" "$OUTDIR/20-journeys.log" gate "${VM_TMO_JOURNEYS:-900}" -- \
      node "$JOURNEY_RUNNER" "${JOURNEY_FILES[@]}"
    # Non-vacuity: a journey that cannot fail is not evidence. Skipped under --quick because it
    # re-walks every step.
    [ "$QUICK" -eq 1 ] || _exec "journeys (positive control — MUST detect a broken precondition)" \
      "$OUTDIR/21-journeys-control.log" gate "${VM_TMO_JOURNEYS:-900}" -- \
      node "$JOURNEY_RUNNER" "${JOURNEY_FILES[@]}" --positive-control
    fi
  fi

  if [ "$SKIP_MONKEY" -eq 1 ]; then
    printf '\n\033[1m── monkey\033[0m\n'; c_warn "  · skipped by flag"; echo ""
    printf 'monkey\tSKIPPED\t0\t-\t(--skip-monkey)\n' >> "$SUMMARY"
  elif [ ! -f "$MONKEY_JS" ]; then
    # Absence is a FAULT; findings stay informational. Those are two different questions and the
    # two sources that own them each answer one:
    #   module-review.md — a monkey pass "skipped because happy-path was green" is NOT
    #     acceptable. Presence is required.
    #   this file, below — letting its findings gate the module "would give it an authority the
    #     measured yield does not support". Authority is not.
    # Recording absence as SKIPPED/rc 0 conflated them, and let a fresh project (where monkey.js is
    # simply not installed) reach a CLEAN verdict having never run a crash net at all.
    fault "monkey" "not installed at ${MONKEY_JS#$ROOT/}" \
          "Set MONKEY_JS, or see journey-proof.md for the harness this expects. Crash-on-input for $MODULE is UNMEASURED — its findings are informational, its absence is not."
  elif [ "$PW_OK" -eq 0 ]; then
    printf 'monkey\tSKIPPED\t0\t-\t(not run: needs playwright, see the e2e harness dependency row)\n' >> "$SUMMARY"
  elif [ "$CRED_OK" -eq 0 ]; then
    printf 'monkey\tSKIPPED\t0\t-\t(not run: credentials, see the e2e credentials row)\n' >> "$SUMMARY"
  else
    # info, not gate: on one project the monkey pass scored 0 fail while its scripted journeys found
    # all 9 real defects. It is a crash net. Letting it gate the module would give it an authority
    # the measured yield does not support.
    _exec "monkey (crash net — informational)" "$OUTDIR/30-monkey.log" info 1800 -- \
      node "$MONKEY_JS" --rounds 24
  fi

  if [ "$PARALLEL_RUNTIME" -eq 1 ]; then
    echo ""
    echo "  waiting on parallel runtime instrument(s)..."
    run_join_all
  fi
fi

# ── 2b. Design audit — a SEPARATE instrument, not a sixth/seventh journey rung ──────────────
# harness-architecture.md §6: design-audit.js's rungs 6/7 compose with the journey and the crash
# net but never gate a run and must never be merged into the 1-5 rung numbering — they pass their
# own positive control but have not yet gone red on real work a human then confirmed was a real
# defect. So kind=info unconditionally below, same trichotomy as everything else (fault/finding/
# pass), just never the thing that turns FAULTED/FINDINGS nonzero on its own findings.
#
# Placed outside the runtime-instruments if/elif/else above on purpose: unlike journeys/monkey it
# does not need the app up at all. --static-only reads the model + CSS only ("the running app was
# not contacted" — design-audit.js) and is explicitly weaker evidence (evidenceStrength:
# static-model+css vs static-model+css+rendered, recorded IN its own artifact, never silently
# upgraded to look like a full run). So it still runs — at reduced strength — when the stack is
# down or only caveated-up; the full rendered pass runs only once test-stack-up has verified
# OWNERSHIP (STACK_OK=1), the same bar journeys/monkey require before trusting what they measure.
DESIGN_AUDIT_JS="${DESIGN_AUDIT_JS:-$ROOT/tests/e2e/design-audit.js}"
if [ ! -f "$DESIGN_AUDIT_JS" ]; then
  fault "design audit (rungs 6-7 — UI/a11y, informational)" "not installed at ${DESIGN_AUDIT_JS#$ROOT/}" \
        "Set DESIGN_AUDIT_JS, or see harness-architecture.md §6 for the instrument this expects. UI/a11y quality for $MODULE is UNMEASURED — it never gates a run even when present."
elif [ "${STACK_OK:-0}" -eq 1 ] && [ "$AXE_OK" -eq 1 ] && [ "$CRED_OK" -eq 1 ]; then
  run "design audit (rungs 6-7 — UI/a11y, informational)" "$OUTDIR/40-design-audit.log" info 900 -- \
    node "$DESIGN_AUDIT_JS"
else
  run "design audit (rungs 6-7 — UI/a11y, static-only — REDUCED EVIDENCE)" "$OUTDIR/40-design-audit.log" info 300 -- \
    node "$DESIGN_AUDIT_JS" --static-only
fi

# ── 2c. The LOOK is not in this chain, and must say so ──────────────────────
# module-review.md stage 4 — every page in the module assessed against wireframe, design system
# or the unaided rubric — is a judgement pass. It is performed by review-agent, never by this
# script, and it will never be performed by this script: a shell script cannot look at a page.
#
# But a report that simply omits it renders green. Absence is not green (report-schema.md rule 5),
# and the escaped defects an end-to-end run misses are overwhelmingly the ones only a person
# looking at the screen would have caught. So the row is emitted UNCONDITIONALLY, on every branch,
# and lands in print_scope's "NOT MEASURED" bucket where a reader cannot mistake it for coverage.
#
# SKIPPED, not FAULT, deliberately: FAULT increments FAULTED and turns every clean verify run into
# exit 2, which would make the honest row unusable and get it deleted within a week. The row's job
# is to be visible, not to gate. What gates it is gate-check.sh, which requires a ui-review-*.html
# per closed module.
printf 'look (module-review.md §4)\tSKIPPED\t0\t-\t(judgement pass — not performed by this chain; review-agent owns it)\n' >> "$SUMMARY"

# ── 2d. Report surface — normalize + render (closes improvement-plan Finding 2) ─────────────
# Every instrument above writes its own artifact; emit_report() composes them into the two
# report surfaces: docs/report.json (report-normalize.js — the machine half, versioned schema)
# and docs/verification/report.html (report-render.js — the human surface check_stage_6
# accepts). Until this rung existed, report-normalize.js was invoked by no orchestrator at all
# (harness-architecture.md §5), so the richest artifact in the harness was unreachable from
# the harness's one command and nothing anywhere produced Stage 6's test surface.
#
# The body lives in emit_report() above — installed as the EXIT trap, so an interrupted or
# early-faulted run still emits (harness-architecture.md §5 improvement 1, closed 2026-08-22).
# This explicit call is the normal-path invocation, at the same position §2d always ran;
# the guard inside makes the trap's later call a no-op, so the step runs exactly once.
emit_report normal

# ── 3. Verdict ──────────────────────────────────────────────────────────────
echo ""
echo "════════════════════════════════════════════════════════"
column -t -s "$(printf '\t')" "$SUMMARY" 2>/dev/null | sed 's/^/  /' || cat "$SUMMARY"
echo "════════════════════════════════════════════════════════"
echo "  logs: ${OUTDIR#$ROOT/}"
if [ "$RENDER_OK" -eq 1 ]; then
  echo "  report: docs/verification/report.html (the human surface) · docs/report.json (machine)"
else
  echo "  report: NOT PRODUCED this run — see the report rows above; the verdict below is"
  echo "          unaffected (the report renders evidence, it does not add any)."
fi

# The last row says the run reached its verdict (#446 review). A summary without it was cut short
# (interrupted, killed, crashed) and is not evidence; readers key on the name `verdict`.
if [ "$FAULTED" -gt 0 ]; then _v=INCOMPLETE; elif [ "$FINDINGS" -gt 0 ]; then _v=FINDINGS; else _v=CLEAN; fi
printf 'verdict\t%s\t-\t-\t(%s fault(s), %s with findings)\n' "$_v" "$FAULTED" "$FINDINGS" >> "$SUMMARY"

if [ "$FAULTED" -gt 0 ]; then
  echo ""
  c_warn "  INCOMPLETE"; echo " — $FAULTED instrument(s) did not run, $FINDINGS with findings."
  echo "  This is NOT a pass with caveats. The unrun checks are absent, not green:"
  echo "  do not read this report as evidence that $MODULE is verified."
  print_scope
  exit 2
fi
if [ "$FINDINGS" -gt 0 ]; then
  echo ""; c_bad "  FINDINGS"; echo " — $FINDINGS instrument(s) reported. Every one that ran did so completely; the model/app disagreed with the claim."
  print_scope
  exit 1
fi
echo ""; c_ok "  CLEAN"; echo " — every instrument that ran found nothing."
print_scope
echo "  It is not a claim about anything unledgered. UI/design quality is listed above as"
echo "  NOT MEASURED and stays that way until module-review.md §4 has been performed."
exit 0
