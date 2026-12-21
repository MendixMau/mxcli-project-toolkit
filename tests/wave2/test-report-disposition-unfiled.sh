#!/usr/bin/env bash
# test-report-disposition-unfiled.sh — #923 (WARN stage). report-disposition-check.sh read CLEAN
# when ANY register row carried the newest report's date: on a day with an earlier filed pass, a
# later report's new findings read PASS at the Stage 5/6 gate, unfiled. This release adds a WARN
# line naming the unfiled report when no register row's Source pass names its basename; the
# verdict and exit code stay date-based (they become the FINDING in a later release).
#
# Usage: bash tests/wave2/test-report-disposition-unfiled.sh [path-to-report-disposition-check.sh]
#        gate-check.sh is taken from <toolkit>/bin.
#
# Covers (A fails on master: no WARN line):
#   A  two same-day rows naming ANOTHER report → WARN names ui-review-<D>.html; exit 0, CLEAN (unchanged)
#   B  one row whose Source pass names ui-review-<D>.html#24 → no WARN, exit 0
#   C  control, no row dated <D> → exit 1 FINDING (unchanged), no WARN
#   D  structured docs/report.json, same-day rows naming another pass → WARN; a row naming report.json → none
#   G  gate-check: the Report disposition line stays PASS and carries the WARN text
# Input: the report and register are synthetic (the report is skill-authored HTML grepped for
# verdict words, the register is close-the-loop.md's pipe table) — no tool output is parsed.
set -uo pipefail

TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/report-disposition-check.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
GATE="$TOOLKIT/bin/gate-check.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/disp923.XXXXXX")" || exit 2
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home" MXTK_NO_FETCH=1 MXTK_NO_GUIDE=1; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 — missing '$3' in: $(printf '%s' "$2" | tail -4)" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 — unexpected '$3'" ;; *) ok "$1" ;; esac; }
echo "== subject: $SUBJECT"

D=2026-12-10
HDR='| Date | Module/Cluster | Source pass | Defect class | Severity | Finding | Disposition |
|---|---|---|---|---|---|---|'
mkproj() {  # mkproj <name> <register rows...>
  P="$WORK/$1"; shift; mkdir -p "$P/design/ui-reviews" "$P/docs"
  printf '%s\n' '<table>' '<tr><td>24 | minor | FINDING: label truncated on the order list</td></tr>' \
    '<tr><td>25 | minor | FINDING: empty state missing on the approvals page</td></tr>' '</table>' \
    > "$P/design/ui-reviews/ui-review-$D.html"
  { printf '%s\n' "$HDR"; for r in "$@"; do printf '%s\n' "$r"; done; } > "$P/docs/improvement-register.md"
}
run() { OUT="$(bash "$SUBJECT" "$P" 2>&1)"; RC=$?; }

echo "-- A: same-day rows from another pass"
mkproj a "| $D | Sales | ui-review-$D-morning.html | layout | minor | other finding X | fixed |" \
         "| $D | Sales | ui-review-$D-morning.html | layout | minor | other finding Y | fixed |"
run
[ "$RC" -eq 0 ] && ok "exit 0 — verdict unchanged this release" || bad "exit $RC (expected 0): $OUT"
has "still CLEAN by date" "$OUT" "CLEAN — 2 register row(s) dated $D"
has "WARN names the unfiled report" "$OUT" "WARN — no docs/improvement-register.md row names ui-review-$D.html in its Source pass"
has "rows-naming count printed" "$OUT" "rows naming this report 0"

echo "-- B: a row names the report"
mkproj b "| $D | Sales | ui-review-$D-morning.html | layout | minor | other finding X | fixed |" \
         "| $D | Sales | ui-review-$D.html#24 | layout | minor | label truncated | fixed |"
run
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
hasnt "no WARN when a row names it" "$OUT" "WARN"

echo "-- C: control, no row dated the report"
mkproj c "| 2026-12-01 | Sales | ui-review-2026-12-01.html | layout | minor | old | fixed |"
run
[ "$RC" -eq 1 ] && ok "exit 1 FINDING — unchanged" || bad "exit $RC (expected 1): $OUT"
has "FINDING line unchanged" "$OUT" "FINDING — design/ui-reviews/ui-review-$D.html reports findings/gaps"
hasnt "no WARN on the FINDING path" "$OUT" "WARN"

echo "-- D: structured docs/report.json"
mkproj d "| $D | Sales | ui-review-$D-morning.html | layout | minor | other finding X | fixed |"
sleep 1
printf '{"run":{"finishedAt":"%sT10:00:00Z"},"checks":[],"instruments":[],"nextSteps":[{"id":"n1"}]}\n' "$D" > "$P/docs/report.json"
run
[ "$RC" -eq 0 ] && ok "structured: exit 0 — unchanged" || bad "structured exit $RC: $OUT"
has "structured: WARN names report.json or the HTML" "$OUT" "row names report.json or ui-review-$D.html"
printf '| %s | Sales | report.json | journeys | major | n1 | fix queued |\n' "$D" >> "$P/docs/improvement-register.md"
run
[ "$RC" -eq 0 ] && hasnt "structured: a row naming report.json clears the WARN" "$OUT" "WARN" || bad "structured exit $RC: $OUT"

echo "-- G: gate-check verdict unchanged"
mkproj g "| $D | Sales | ui-review-$D-morning.html | layout | minor | other finding X | fixed |"
G="$(bash "$GATE" --no-html "$P" 2>&1)"
L="$(printf '%s\n' "$G" | grep '^Report disposition (findings filed?):')"
has "gate line stays PASS" "$L" "Report disposition (findings filed?): PASS"
has "gate line carries the WARN" "$L" "WARN — no docs/improvement-register.md row names ui-review-$D.html"

echo ""
echo "test-report-disposition-unfiled: $PASS ok, $FAIL failed"
[ "$FAIL" -eq 0 ]
