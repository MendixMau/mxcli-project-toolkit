#!/usr/bin/env bash
# Usage: bash test-verify-watchdog-pipe.sh [path-to-verify-module.sh]
#
# Fixture for #908: module-close waited ~12 min on an orphaned `sleep 1200` left by the watchdog in
# project-bin/verify-module.sh (with_timeout). The sleep inherited the stdout of whatever read the
# pipe, so `verify-module ... | cat` / `$(...)` did not see EOF until it expired.
# Root cause: a watchdog cancelled the instant it starts (a fast instrument) can take TERM after
# `sleep &` forked but before `s=$!` ran; the trap then did `kill ""` and exit 0, orphaning the sleep.
# The functions under test are lifted verbatim out of the subject (no app, no mxcli needed).
#   W1  fast instrument, 1100 s budget, reader on a pipe: EOF within 5 s, over 60 runs
#   W2  same through $(...)
#   W3  no `sleep 1100` watchdog child survives those runs
#   W4  a slow instrument under a 2 s budget is killed (budget respected, rc 2 = FAULT) and dies
#   W5  the sleep never holds the reader's pipe even if it leaks (stdout/stderr -> /dev/null, by inspection)
# Hand-written stubs are fine here: the assertions are about process lifetime, not tool-output parsing.
set -uo pipefail
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUT="${1:-$TK/project-bin/verify-module.sh}"
[ -f "$SUT" ] || { echo "usage: $0 /path/to/verify-module.sh" >&2; exit 2; }
PASS=0; FAIL=0
ok()  { echo "  ok   — $1"; PASS=$((PASS + 1)); }
bad() { echo "  FAIL — $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/         /'; FAIL=$((FAIL + 1)); }

# Lift _kill_tree and with_timeout (from `_kill_tree() {` to the closing `}` of with_timeout).
FN="$(awk '/^_kill_tree\(\) \{/{p=1} p{print} p&&/^with_timeout\(\) \{/{w=1} w&&/^}/{exit}' "$SUT")"
[ -n "$FN" ] || { bad "could not lift with_timeout from $SUT"; echo "SCORE: 0/1"; exit 1; }
eval "$FN"

BUDGET=1100
leaked() { command -v pgrep >/dev/null 2>&1 && pgrep -f "sleep $BUDGET" 2>/dev/null | head -1; }  # portability-ok: guarded
pre="$(leaked)"
cleanup() { command -v pkill >/dev/null 2>&1 && pkill -f "sleep $BUDGET" 2>/dev/null; true; }  # portability-ok: guarded
trap cleanup EXIT

slow=0; i=0
while [ $i -lt 60 ]; do
  s=$SECONDS
  ( with_timeout "$BUDGET" true; echo done ) | cat >/dev/null
  [ $((SECONDS - s)) -gt 5 ] && slow=$((slow + 1))
  i=$((i + 1))
done
[ "$slow" -eq 0 ] && ok "W1 60 fast runs through a pipe: EOF each time within 5 s" || bad "W1 $slow of 60 runs waited more than 5 s for the pipe"

s=$SECONDS; out="$( with_timeout "$BUDGET" true; echo done )"; el=$((SECONDS - s))
[ "$out" = done ] && [ "$el" -le 5 ] && ok "W2 \$(...) returns in ${el}s" || bad "W2 \$(...) took ${el}s, out=$out"

if command -v pgrep >/dev/null 2>&1; then  # portability-ok: guarded, skipped without pgrep
  sleep 1
  [ -z "$pre" ] && [ -z "$(leaked)" ] && ok "W3 no watchdog sleep survives" || bad "W3 a watchdog sleep is still running" "$(pgrep -f "sleep $BUDGET")"  # portability-ok: diagnostic only, guarded by the pgrep check above
else
  ok "W3 skipped (no pgrep)"  # portability-ok: skip message
fi

s=$SECONDS; with_timeout 2 sleep 45 >/dev/null 2>&1; rc=$?; el=$((SECONDS - s))
[ "$rc" -eq 2 ] && [ "$el" -le 8 ] && ok "W4 slow instrument killed at its budget, rc 2 (FAULT) after ${el}s" || bad "W4 rc=$rc after ${el}s (want 2, <=8s)"

if grep -q 'sleep "\$secs" >/dev/null 2>&1' "$SUT"; then ok "W5 watchdog sleep writes to /dev/null"; else bad "W5 watchdog sleep still inherits stdout/stderr"; fi

echo "SCORE: $PASS/$((PASS + FAIL))"
[ "$FAIL" -eq 0 ]
