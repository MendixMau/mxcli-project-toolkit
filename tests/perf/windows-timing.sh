#!/usr/bin/env bash
# windows-timing.sh — wall-clock baseline for the toolkit's hot scripts, run in CI on
# windows-latest (Git Bash) and ubuntu-latest side by side (.github/workflows/windows-timing.yml).
#
# WHY. Users on Windows report the toolkit is slow: "too many bash commands and file
# reads/updates". The per-start costs were measured on Windows once (#585: ~58 ms per `$(...)`
# subshell, ~86 ms per external program); the per-script totals were only ESTIMATED from Linux
# process counts. This measures them on a real Windows runner, before anything is optimised, so
# each later optimisation is compared against a number instead of a guess.
#
# MEASUREMENT ONLY. Never judges speed and never fails on slowness. A step that exits with a code
# it does not normally use is recorded as ERROR in the table and the remaining steps still run;
# the script exits 1 at the end only then, so a broken instrument is visible.
#
# What it touches: a throwaway project under a fresh temp dir (scaffolded by bin/init-project.sh
# with MXTK_NO_GUIDE=1, so no browser), HOME pointed at a temp dir inside it, MXTK_NO_FETCH=1 so
# gate-check makes no network call. Nothing needs mxcli, mxbuild, a Mendix licence or a secret.
# render-routing.sh --check reads the toolkit checkout and writes nothing.
#
# Usage: bash tests/perf/windows-timing.sh [out.tsv]      (N runs per step: MXTK_PERF_N, default 3)
# Output: a TSV (default $RUNNER_TEMP or the temp dir, path printed) and a markdown table, to
# $GITHUB_STEP_SUMMARY when set, else stdout.
#
# Process counts: on Linux, when strace is already installed, one extra run per step is traced and
# its execve / fork counts are reported. On Windows there is no equivalent available to a Git Bash
# script, so those columns read "n/a" there — the microbenchmark rows give the per-start cost.

set -uo pipefail

TK="$(cd "$(dirname "$0")/../.." && pwd)"
# Git Bash: RUNNER_TEMP (and an out path built from it) arrive as D:\a\_temp — make them POSIX.
if command -v cygpath >/dev/null 2>&1; then
  [ -z "${RUNNER_TEMP:-}" ] || RUNNER_TEMP="$(cygpath -u "$RUNNER_TEMP")"
  [ -z "${1:-}" ] || set -- "$(cygpath -u "$1")"
fi
N="${MXTK_PERF_N:-3}"
WORK="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/mxtk-perf.XXXXXX")"
PROJ="$WORK/proj"
OUT="${1:-$WORK/windows-timing.tsv}"
LOGDIR="$(dirname "$OUT")/logs"
mkdir -p "$PROJ" "$WORK/home" "$(dirname "$OUT")" "$LOGDIR"

export HOME="$WORK/home"
export MXTK_NO_GUIDE=1 MXTK_NO_FETCH=1
export GIT_AUTHOR_NAME=perf GIT_AUTHOR_EMAIL=perf@example.invalid
export GIT_COMMITTER_NAME=perf GIT_COMMITTER_EMAIL=perf@example.invalid
export GIT_TERMINAL_PROMPT=0

case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) PLATFORM="windows-gitbash" ;;
  Darwin) PLATFORM="macos" ;;
  *) PLATFORM="linux" ;;
esac

# Milliseconds since the epoch. EPOCHREALTIME is bash 5 (Git Bash ships 5.x) and costs no process;
# the date fallback is for an old bash only.
now_ms() {
  if [ -n "${EPOCHREALTIME:-}" ]; then
    local t="${EPOCHREALTIME/,/.}"; local s="${t%.*}" f="${t#*.}000"
    printf '%s' "$(( s * 1000 + 10#${f:0:3} ))"
  else
    printf '%s' "$(( $(date +%s) * 1000 ))"
  fi
}
secs() { printf '%d.%03d' "$(( $1 / 1000 ))" "$(( $1 % 1000 ))"; }

STRACE=""
if [ "$PLATFORM" = linux ] && command -v strace >/dev/null 2>&1 \
   && strace -f -o /dev/null true >/dev/null 2>&1; then STRACE=1; fi

printf 'step\tn\tmedian_s\tmin_s\tmax_s\texit_codes\tstatus\texecs\tforks\tnote\n' > "$OUT"
ERRORS=0

# measure <name> "<allowed exit codes, space-separated>" <note> -- <command...>
# Runs the command N times from $PROJ, output to a log. Allowed codes are the ones the script
# uses for a verdict (gate-check exits 3 on PENDING); anything else is ERROR.
measure() {
  local name="$1" allowed="$2" note="$3"; shift 4
  local i t0 t1 rc codes="" status="ok" ms=() log
  log="$LOGDIR/$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '_').log"
  : > "$log"
  for ((i = 1; i <= N; i++)); do
    t0="$(now_ms)"
    ( cd "$PROJ" && "$@" ) >> "$log" 2>&1
    rc=$?
    t1="$(now_ms)"
    ms+=( $(( t1 - t0 )) )
    codes="${codes:+$codes,}$rc"
    case " $allowed " in *" $rc "*) ;; *) status="ERROR"; ;; esac
  done
  [ "$status" = ERROR ] && { ERRORS=$((ERRORS + 1)); printf '\n--- %s: unexpected exit (%s); log tail:\n' "$name" "$codes"; tail -n 20 "$log"; }
  local sorted; sorted="$(printf '%s\n' "${ms[@]}" | sort -n)"
  local med min max
  min="$(printf '%s\n' "$sorted" | head -n 1)"
  max="$(printf '%s\n' "$sorted" | tail -n 1)"
  med="$(printf '%s\n' "$sorted" | sed -n "$(( (N + 1) / 2 ))p")"
  local ex="n/a" fk="n/a"
  if [ -n "$STRACE" ] && [ "$(type -t "$1")" = file ]; then   # strace cannot run a shell function
    local tr="$WORK/strace.out"
    ( cd "$PROJ" && strace -f -qq -e trace=execve,clone,clone3,fork,vfork -o "$tr" "$@" ) >/dev/null 2>&1
    ex="$(grep -c 'execve(.*= 0$' "$tr" 2>/dev/null || true)"
    fk="$(grep -cE '(clone|clone3|fork|vfork)\(.*= [1-9][0-9]*$' "$tr" 2>/dev/null || true)"
    rm -f "$tr"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$N" "$(secs "$med")" "$(secs "$min")" \
    "$(secs "$max")" "$codes" "$status" "$ex" "$fk" "$note" >> "$OUT"
  printf '%-44s median %ss  (exit %s, %s)\n' "$name" "$(secs "$med")" "$codes" "$status"
}

# ---- Process-start microbenchmark ------------------------------------------------------------
bench_subshell() { local i x; for ((i = 0; i < 100; i++)); do x=$(true); done; }
bench_exec()     { local i; for ((i = 0; i < 100; i++)); do /usr/bin/env true; done; }
measure "100x \$(true) subshell"  "0" "per start = median/100" -- bench_subshell
measure "100x /usr/bin/env true"  "0" "per start = median/100" -- bench_exec

# ---- Throwaway project ----------------------------------------------------------------------
( cd "$PROJ" && git init -q && git commit -q --allow-empty -m init ) >/dev/null 2>&1
t0="$(now_ms)"
bash "$TK/bin/init-project.sh" "$PROJ" > "$LOGDIR/init-project.log" 2>&1; rc=$?
t1="$(now_ms)"
st=ok; [ "$rc" = 0 ] || { st=ERROR; ERRORS=$((ERRORS + 1)); tail -n 20 "$LOGDIR/init-project.log"; }
printf 'init-project.sh (scaffold, once)\t1\t%s\t%s\t%s\t%s\t%s\tn/a\tn/a\tsingle run, not repeated\n' \
  "$(secs $((t1 - t0)))" "$(secs $((t1 - t0)))" "$(secs $((t1 - t0)))" "$rc" "$st" >> "$OUT"
( cd "$PROJ" && git add -A && git commit -q --no-verify -m scaffold ) >/dev/null 2>&1

# One untimed sync so the timed ones are the "nothing to update" case.
bash "$TK/bin/sync-project.sh" "$PROJ" > "$LOGDIR/sync-warmup.log" 2>&1
( cd "$PROJ" && git add -A && git commit -q --no-verify -m sync ) >/dev/null 2>&1

measure "sync-project.sh (nothing to update)" "0" "after one warm-up sync" -- bash "$TK/bin/sync-project.sh" "$PROJ"
measure "gate-check.sh (fresh project)" "0 1 3" "MXTK_NO_FETCH=1; PENDING verdicts expected" -- bash "$TK/bin/gate-check.sh" "$PROJ"

# check-page-shell.sh on three synthetic pages with wireframes (no .mpr needed: it reads MDL text).
mkdir -p "$PROJ/design/wireframes" "$PROJ/mdlsource"
for p in One Two Three; do
  printf '<html><body><main><div class="wf-head"><h1>%s</h1></div></main></body></html>\n' "$p" \
    > "$PROJ/design/wireframes/$p.html"
  printf "CREATE OR REPLACE PAGE Perf.%s\n  (Title: '%s', Layout: Atlas_Core.Atlas_Default, Folder: 'F')\n  { HEADER hdr { DYNAMICTEXT h1 (Content: '%s', RenderMode: H1) } }\n" \
    "$p" "$p" "$p" > "$PROJ/mdlsource/$p.mdl"
done
SHELL_CHECK="$PROJ/bin/check-page-shell.sh"; [ -f "$SHELL_CHECK" ] || SHELL_CHECK="$TK/project-bin/check-page-shell.sh"
measure "check-page-shell.sh (3 pages)" "0 1" "violations allowed; timing only" -- bash "$SHELL_CHECK" mdlsource/One.mdl mdlsource/Two.mdl mdlsource/Three.mdl

measure "render-routing.sh --check" "0" "reads the toolkit checkout" -- bash "$TK/bin/render-routing.sh" --check

# ---- Report ---------------------------------------------------------------------------------
{
  printf '### Toolkit timing — %s\n\n' "$PLATFORM"
  printf '%s · bash %s · N=%s runs per step (median) · process counts: %s\n\n' \
    "$(uname -srm 2>/dev/null)" "${BASH_VERSION:-?}" "$N" "$([ -n "$STRACE" ] && echo "strace, one extra run (shell-function rows n/a)" || echo "n/a (no strace on this runner)")"
  printf '| Step | Median s | Min s | Max s | Exit codes | Status | execve | forks | Note |\n'
  printf '|---|---:|---:|---:|---|---|---:|---:|---|\n'
  tail -n +2 "$OUT" | while IFS=$'\t' read -r s n med mn mx c st ex fk note; do
    printf '| %s | %s | %s | %s | %s | %s | %s | %s | %s |\n' "$s" "$med" "$mn" "$mx" "$c" "$st" "$ex" "$fk" "$note"
  done
  printf '\nTSV: `%s`\n' "$OUT"
} > "$WORK/summary.md"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$WORK/summary.md" >> "$GITHUB_STEP_SUMMARY"; fi
cat "$WORK/summary.md"
echo "Logs: $LOGDIR"

[ "$ERRORS" -eq 0 ] || { echo "windows-timing: $ERRORS step(s) exited unexpectedly — see ERROR rows" >&2; exit 1; }
exit 0
