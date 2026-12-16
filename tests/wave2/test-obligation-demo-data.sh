#!/usr/bin/env bash
# Usage: bash tests/wave2/test-obligation-demo-data.sh [path-to-gate-check.sh | path-to-obligation-check.sh]
#
# test-obligation-demo-data.sh — the `demo-data` row in bin/lib/obligations.tsv: at Stage 6 every
# role owes proof that the demo start gives it records to act on (skills/fixture-seeding.md
# "Demo data per role"). Producer of the mark: test-agent, per that section.
#
# Scenario (invented project): journeys are green for the Clerk persona; Approver and Auditor have
# nothing seeded in the state they act on. Before this row, no gate line existed at all.
# Subject: obligation-check.sh. Fixture input is a hand-written artifact (a mark the agent writes,
# not tool output), so no capture is required.
set -uo pipefail
ARG="${1:?usage: test-obligation-demo-data.sh /path/to/bin/gate-check.sh (or lib/obligation-check.sh)}"
case "$(basename "$ARG")" in
  obligation-check.sh) OBCHECK="$ARG" ;;
  *) OBCHECK="$(cd "$(dirname "$ARG")" && pwd)/lib/obligation-check.sh" ;;
esac
[ -r "$OBCHECK" ] || { echo "no obligation-check.sh at $OBCHECK"; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ob-demo.XXXXXX")"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }

P="$WORK/p"; mkdir -p "$P/architecture/modules/Claims" "$P/docs/progress"
D=' (derived by gate-check on 2026-12-16; re-run it rather than editing this line).'
REG="$P/PROJECT.md"; ART="$P/docs/progress/demo-data.md"
stage6() { printf '# PROJECT.md\n\n## Current stage\n\n**Stage 6 — Test**, in progress%s\n%s' "$D" "${1:-}" > "$REG"; }
line() { "$OBCHECK" "$P" 2>&1 | grep -E '^Obligation demo-data ' | head -1; }

echo "== T1: Stage 6, no artifact -> PENDING (was: no line at all) =="
stage6
l="$(line)"
case "$l" in *PENDING*test-agent*) ok "no artifact is PENDING" ;; *) bad "expected PENDING, got: $l" ;; esac

echo "== T2: Stage 5 -> NOT YET DUE =="
printf '# PROJECT.md\n\n## Current stage\n\n**Stage 5 — Build**, in progress%s\n' "$D" > "$REG"
l="$(line)"
case "$l" in *"NOT YET DUE"*) ok "not owed before Stage 6" ;; *) bad "expected NOT YET DUE, got: $l" ;; esac

echo "== T3: artifact without a denominator -> FAULT =="
stage6
printf 'Demo data looks fine.\nrole: Clerk — submit=2 rows in Draft\n' > "$ART"
l="$(line)"
case "$l" in *FAULT*) ok "no denominator is FAULT" ;; *) bad "expected FAULT, got: $l" ;; esac

echo "== T4: 3 roles, 2 NOT DONE, no waiver -> INCOMPLETE naming both roles =="
printf 'Demo data per role: 1 of 3 roles proven\nrole: Clerk — submit=2 rows in Draft\nNOT DONE: Approver — approve: 0 rows in Submitted\nNOT DONE: Auditor — audit: 0 rows in Closed\n' > "$ART"
l="$(line)"
case "$l" in *PENDING*) ok "gap is PENDING" ;; *) bad "expected PENDING, got: $l" ;; esac
all="$("$OBCHECK" "$P" 2>&1)"
case "$all" in *"INCOMPLETE:"*Approver*Auditor*) ok "INCOMPLETE names both roles" ;; *) bad "INCOMPLETE did not name both: $all" ;; esac

echo "== T5: one role waived with a reason -> only the other is named =="
stage6 'Waived obligation demo-data/Auditor: read-only role, sees nothing until month end
'
all="$("$OBCHECK" "$P" 2>&1 | grep -E '^Obligation demo-data ')"
case "$all" in *INCOMPLETE:*Approver*) ok "Approver still owed" ;; *) bad "Approver not named: $all" ;; esac
case "$all" in *INCOMPLETE:*Auditor*) bad "waived Auditor still named: $all" ;; *) ok "waived Auditor not named" ;; esac

echo "== T6: both gaps waived -> PASS =="
stage6 'Waived obligation demo-data/Auditor: read-only role, sees nothing until month end
Waived obligation demo-data/Approver: approvals are seeded by the customer on site
'
l="$(line)"
case "$l" in *PASS*) ok "every gap waived is PASS" ;; *) bad "expected PASS, got: $l" ;; esac

echo "== T7: waiver for a different role does not cover the gap =="
stage6 'Waived obligation demo-data/Clerk: not relevant
'
l="$("$OBCHECK" "$P" 2>&1 | grep -E '^Obligation demo-data .*INCOMPLETE')"
[ -n "$l" ] && ok "waiving Clerk leaves Approver/Auditor owed" || bad "wrong-role waiver discharged the gap"

echo "== T8: all roles proven (3 of 3) -> PASS =="
stage6
printf 'Demo data per role: 3 of 3 roles proven\nrole: Clerk — submit=2 rows in Draft\nrole: Approver — approve=3 rows in Submitted\nrole: Auditor — audit=1 row in Closed\n' > "$ART"
l="$(line)"
case "$l" in *PASS*) ok "3 of 3 is PASS" ;; *) bad "expected PASS, got: $l" ;; esac

echo "== T9: N<M with fewer NOT DONE lines than missing roles -> INCOMPLETE (generic shortfall) =="
printf 'Demo data per role: 1 of 3 roles proven\nrole: Clerk — submit=2 rows in Draft\n' > "$ART"
all="$("$OBCHECK" "$P" 2>&1 | grep -E '^Obligation demo-data ')"
case "$all" in *PENDING*INCOMPLETE*|*INCOMPLETE*) ok "unaccounted gap is INCOMPLETE" ;; *) bad "gap passed: $all" ;; esac

echo "== T10: other obligation lines unchanged by the new row =="
others() { "$OBCHECK" "$P" 2>&1 | grep -E '^Obligation ' | grep -vE '^Obligation demo-data ' | sed -E 's/ +/ /g'; }
b="$(others)"; rm -f "$ART"; a="$(others)"
[ -n "$b" ] && [ "$b" = "$a" ] && ok "other rows identical with and without the artifact" || bad "other rows moved"

echo "== T11: 3 of 3 stated, no role lines -> INCOMPLETE, never PASS =="
printf 'Demo data per role: 3 of 3 roles proven\n' > "$ART"
l="$("$OBCHECK" "$P" 2>&1 | grep -E '^Obligation demo-data ')"
case "$l" in *PASS*) bad "bare denominator passed: $l" ;; *INCOMPLETE*) ok "bare denominator is INCOMPLETE" ;; *) bad "unexpected: $l" ;; esac

echo "== T12: Adopted at stage 7 -> ADOPTED =="
stage6 'Adopted at stage: 7
'
rm -f "$ART"
l="$(line)"
case "$l" in *ADOPTED*) ok "below the adoption point is ADOPTED" ;; *) bad "expected ADOPTED, got: $l" ;; esac

echo "== T13: gate-check exit code is unchanged by a PENDING demo-data row =="
GC="$(cd "$(dirname "$OBCHECK")/.." && pwd)/gate-check.sh"
if [ -x "$GC" ]; then
  stage6; rm -f "$ART"
  "$GC" "$P" >/dev/null 2>&1; e1=$?
  printf 'Demo data per role: 1 of 1 roles proven\nrole: Clerk — submit=2 rows in Draft\n' > "$ART"
  "$GC" "$P" >/dev/null 2>&1; e2=$?
  [ "$e1" = "$e2" ] && ok "exit $e1 with the row PENDING and with it PASS" || bad "exit moved: PENDING=$e1 PASS=$e2"
  gout="$("$GC" "$P" 2>&1)"
  grep -qE '^Obligation demo-data ' <<<"$gout" && ok "gate-check prints the row" || bad "gate-check does not print the demo-data row"
fi

echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
