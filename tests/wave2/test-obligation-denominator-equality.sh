#!/usr/bin/env bash
# Usage: bash tests/wave2/test-obligation-denominator-equality.sh [path-to-gate-check.sh]
#   (or bin/lib/obligation-check.sh directly; a bin/<x>.sh argument maps to bin/lib/ beside it)
#
# #898: _ob_has_denominator checked that SOME "N of M" appeared, never that N = M, so
# "3 of 8 pages looked at" discharged the look and "5 of 40 elements" the wiring sweep.
# Now a stated denominator must be met: N = M, or M - N `NOT DONE` lines. Owed (PENDING +
# INCOMPLETE line), not FAULT: the mark is honest, the pass is partial.
# Golden input: the first-line shapes are the ones the skills prescribe (skills/must-haves.md:
# "13 of 13 rows ticked or NOT DONE with a reason" and its `<#> NOT DONE — <reason>` lines;
# skills/wiring-sweep.md "N of N"; module-review.md "N of N pages"). Dated 2026-08-01 so the
# PROOF-OF-LOOK rule (reports from 2026-08-23) does not apply: this fixture tests denominators only.
# Mutation check: run with MUTATE=1 to neuter _ob_denom_shortfall in a temp copy; the "not PASS"
# cases must then FAIL (proves they test the new code, not a coincidence).
set -uo pipefail
ARG="${1:?usage: test-obligation-denominator-equality.sh /path/to/bin/gate-check.sh}"
case "$(basename "$ARG")" in
  obligation-check.sh) OBCHECK="$ARG" ;;
  *) OBCHECK="$(cd "$(dirname "$ARG")" && pwd)/lib/obligation-check.sh" ;;
esac
[ -r "$OBCHECK" ] || { echo "no obligation-check.sh at $OBCHECK"; exit 2; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
if [ "${MUTATE:-0}" = 1 ]; then
  cp "$(dirname "$OBCHECK")"/*.sh "$(dirname "$OBCHECK")"/*.tsv "$WORK/" 2>/dev/null
  cp "$OBCHECK" "$WORK/obligation-check.sh"
  sed -i 's/^_ob_denom_shortfall() {/_ob_denom_shortfall() { return 1/' "$WORK/obligation-check.sh"
  OBCHECK="$WORK/obligation-check.sh"
fi
PASS=0; FAIL=0; N=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
proj() { N=$((N+1)); local p="$WORK/p$N"
  mkdir -p "$p/architecture/modules/Shop" "$p/design/ui-reviews" "$p/.claude/loop/sweep/Shop" "$p/docs/progress/must-haves"
  : > "$p/architecture/modules/Shop/brief.md"; printf '%s' "$p"; }
look()  { printf '%s\n' "$2" > "$1/design/ui-reviews/ui-review-2026-08-01.html"; }
sweep() { printf '%s\n' "$2" > "$1/.claude/loop/sweep/Shop/sweep.md"; }
mh()    { printf '%s\n' "$2" > "$1/docs/progress/must-haves/Shop.md"; }
line()  { bash "$OBCHECK" "$1" 2>&1 | grep -E "^Obligation +$2 +(PASS|FAIL|PENDING|FAULT)"; }
has()   { case "$3" in *"$2"*) ok "$1" ;; *) bad "$1 — wanted '$2', got: ${3:-<none>}" ;; esac; }

echo "mismatched denominator is not PASS"
d="$(proj)"; look "$d" '3 of 8 pages looked at — Shop'; has "look 3 of 8" "PENDING — 0 of 1" "$(line "$d" look)"
d="$(proj)"; sweep "$d" '5 of 40 elements swept'; has "sweep 5 of 40" "PENDING — 0 of 1" "$(line "$d" sweep)"
has "INCOMPLETE line names 5 of 40" "5 of 40" "$(bash "$OBCHECK" "$d" 2>&1 | grep -E 'INCOMPLETE')"
d="$(proj)"; mh "$d" '13 of 13 rows ticked or NOT DONE with a reason'; has "must-haves 13 of 13" "PASS — 1 of 1" "$(line "$d" must-haves)"
d="$(proj)"; mh "$d" '9 of 13 rows ticked or NOT DONE with a reason'; has "must-haves 9 of 13" "PENDING — 0 of 1" "$(line "$d" must-haves)"
d="$(proj)"; sweep "$d" '9 of 5 elements swept'; has "N above M is not covered either" "PENDING" "$(line "$d" sweep)"
d="$(proj)"; sweep "$d" '5/40 elements swept'; has "slash form" "PENDING" "$(line "$d" sweep)"

echo "matching denominator is PASS"
d="$(proj)"; look "$d" '8 of 8 pages looked at — Shop'; has "look 8 of 8" "PASS — 1 of 1" "$(line "$d" look)"
d="$(proj)"; sweep "$d" '40 of 40 elements swept'; has "sweep 40 of 40" "PASS — 1 of 1" "$(line "$d" sweep)"
d="$(proj)"; sweep "$d" '0 of 0 elements — page has none'; has "0 of 0" "PASS — 1 of 1" "$(line "$d" sweep)"
d="$(proj)"; sweep "$d" 'swept 2026/11/17: 40 of 40 elements'; has "date with slashes ignored" "PASS — 1 of 1" "$(line "$d" sweep)"

echo "partial with a NOT DONE line per missing item is PASS"
d="$(proj)"; sweep "$d" '38 of 40 elements swept
NOT DONE: e12 — modal opens on a rung the harness cannot reach
NOT DONE: e31 — file picker'; has "2 missing, 2 NOT DONE" "PASS — 1 of 1" "$(line "$d" sweep)"
d="$(proj)"; sweep "$d" '38 of 40 elements swept
NOT DONE: e12 — modal'; has "2 missing, 1 NOT DONE" "PENDING" "$(line "$d" sweep)"
d="$(proj)"; mh "$d" '11 of 13 rows ticked or NOT DONE with a reason
12 NOT DONE — no design to count against
13 NOT DONE — no design supplied'; has "must-haves reason lines" "PASS — 1 of 1" "$(line "$d" must-haves)"

echo "unchanged: no denominator is still FAULT; skeleton keeps its own reading"
d="$(proj)"; sweep "$d" 'swept everything, trust me'; has "no denominator" "FAULT" "$(line "$d" sweep)"
mkdir -p "$d/docs"; d="$(proj)"; mkdir -p "$d/docs"
printf 'Criteria 1 of 6 .. 6 of 6\nSkeleton proven 2026-09-04 — 6 of 6 rows\n' > "$d/docs/skeleton-proof.md"
has "skeleton header above verdict line" "PASS — 1 of 1" "$(line "$d" skeleton)"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
