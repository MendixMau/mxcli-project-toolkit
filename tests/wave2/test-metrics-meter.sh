#!/bin/bash
# test-metrics-meter.sh — `metrics-trend.sh --meter` (#970): time and writes per module and per step,
# read from the metrics ledger only. The ledger is built by the REAL writer (metrics-ledger.sh exec /
# record --module), never hand-typed, so the reader is proven against the rows the field produces.
# Fictional project: Orders (3 execs), Billing (2), one exec after the last close.
# Hand count:   Orders  n=3 writes=2 s=35 (gate-failed that was restored is no write) | Billing n=2 writes=1 s=30 | open n=1 writes=1 s=7 | all 6/4/72
# usage: bash test-metrics-meter.sh [path-to-metrics-trend.sh]

TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/metrics-trend.sh}"
LEDGERSH="$(dirname "$SUBJECT")/metrics-ledger.sh"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mmeter.XXXXXX") || exit 2
trap 'rm -rf "$WORK"' EXIT
echo "== subject: $SUBJECT"
P="$WORK/proj"; mkdir -p "$P/bin" "$P/.claude/loop"
cp "$SUBJECT" "$P/bin/metrics-trend.sh"; cp "$LEDGERSH" "$P/bin/metrics-ledger.sh"; : > "$P/Example.mpr"
T="$P/bin/metrics-trend.sh"; L="$P/bin/metrics-ledger.sh"

out=$(bash "$T" --meter 2>&1); rc=$?
[ "$rc" = 2 ] && ok "no ledger exits 2" || bad "no ledger exited $rc"

ex() { MXTK_STEP_KV="$4" bash "$L" exec --script "$1" --gate pass --result "$2" --elapsed "$3" --restored "${5:-0}" >/dev/null 2>&1; }
ex 010-orders-domain.mdl "✅ applied" 10 "lint=1;check=2;exec=6;gate=1"
ex 011-orders-pages.mdl  "✅ applied" 20 "lint=2;check=3;exec=14;gate=1"
ex 012-orders-bad.mdl    "❌ gate failed" 5 "lint=1;exec=3;gate=1" 1
bash "$L" record --module Orders >/dev/null 2>&1
ex 020-billing-domain.mdl "✅ applied" 30 "lint=3;exec=25;gate=2"
ex 021-billing-blocked.mdl "🚫 blocked" 0 ""
bash "$L" record --module Billing >/dev/null 2>&1
ex 030-reports.mdl "✅ applied" 7 "exec=7"
bash "$L" record >/dev/null 2>&1   # score-only row: neither an exec nor a module boundary

out=$(bash "$T" --meter 2>&1); rc=$?
[ "$rc" = 0 ] && ok "meter exits 0" || bad "meter exited $rc"
echo "$out" | sed 's/^/    | /'
row() { printf '%s\n' "$out" | awk -v k="$1" 'index($0,k)==1'; }
case "$(row Orders)" in *" 3 "*" 2 "*" 35 "*"check=5 exec=23 gate=3 lint=4"*) ok "Orders: 3 execs, 2 writes (restored gate-failed is not one), 35 s, steps summed" ;; *) bad "Orders row: $(row Orders)" ;; esac
case "$(row Billing)" in *" 2 "*" 1 "*" 30 "*"exec=25 gate=2 lint=3"*) ok "Billing: 2 execs, 1 write (blocked is not a write), 30 s" ;; *) bad "Billing row: $(row Billing)" ;; esac
case "$(row '(not yet closed)')" in *" 1 "*" 1 "*" 7 "*) ok "post-close exec reported as not yet closed" ;; *) bad "open row: $(row '(not yet closed)')" ;; esac
case "$out" in *"6 execs, 4 writes"*) ok "totals 6/4/72 match the hand count" ;; *) bad "totals line" ;; esac
case "$out" in *"NOT AVAILABLE: tokens, tool calls"*"6 ledger rows"*) ok "unlogged data printed NOT AVAILABLE with denominator" ;; *) bad "NOT AVAILABLE line" ;; esac
case "$out" in *"Example"*|*".mdl"*) bad "script names leaked into the meter view" ;; *) ok "no script names in output (paste-safe)" ;; esac
out=$(bash "$T" --meter --since 2999-01-01 2>&1)
case "$out" in *"no rows since"*) ok "--since beyond the ledger: no rows message" ;; *) bad "since: $out" ;; esac
# partial and a NOT-restored gate-failed count as writes; rolled-back does not
ex 039-gf.mdl "❌ gate failed" 6 "exec=6" 0
ex 040-p.mdl "⚠️ partial" 4 "exec=4"
ex 041-r.mdl "↩ rolled back" 3 "exec=3"
out=$(bash "$T" --meter 2>&1)
case "$(row '(not yet closed)')" in *" 4 "*" 3 "*" 20 "*) ok "partial and unrestored gate-failed are writes, rolled back is not" ;; *) bad "partial: $(row '(not yet closed)')" ;; esac
# module closed twice -> one line
bash "$L" record --module Orders >/dev/null 2>&1
out=$(bash "$T" --meter 2>&1)
[ "$(printf '%s\n' "$out" | grep -c '^Orders ')" = 1 ] && ok "double close merges into one Orders line" || bad "double close: $out"
case "$(row Orders)" in *" 7 "*" 5 "*" 55 "*) ok "merged Orders sums both buckets" ;; *) bad "merged: $(row Orders)" ;; esac
# short row + old 19-column header
W2="$WORK/old"; mkdir -p "$W2/bin" "$W2/.claude/loop"; cp "$T" "$W2/bin/"
printf 'ts\tscript\tgate\tresult\telapsed_s\tmxbuild_errors\tlint_rc\tlint_total\trestored\tscore\tsecurity\tquality\tarchitecture\tperformance\tnaming\tdesign\tother\tviolations\tmodel_commit\n' > "$W2/.claude/loop/metrics-ledger.tsv"
printf '2026-01-01T00:00:00\ta.mdl\tpass\tapplied\t9\n2026-01-01T00:01:00\tb.mdl\n' >> "$W2/.claude/loop/metrics-ledger.tsv"
o2=$(bash "$W2/bin/metrics-trend.sh" --meter 2>&1); rc=$?
[ "$rc" = 0 ] && ok "19-column header + short row: no crash" || bad "old/short rc=$rc: $o2"
case "$o2" in *"2 execs, 1 writes"*) ok "old/short ledger counted 2 execs, 1 write" ;; *) bad "old/short: $o2" ;; esac
echo "== $PASS passed, $FAIL failed"; [ "$FAIL" = 0 ]
