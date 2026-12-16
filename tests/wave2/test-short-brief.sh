#!/usr/bin/env bash
# usage: bash tests/wave2/test-short-brief.sh [/path/to/short-brief.sh]
#
# Pins project-bin/short-brief.sh on the fictional Lending fixture (the A/B record is
# fixtures/short-brief/AB.md). Cases: only this module's State=todo rows (no BRIEF row, no other
# module's rows); decision sections carried; unchecked open question carried, checked one dropped;
# test-plan/ready-check text left out; far fewer words than the full brief; both exit-2 paths.
set -uo pipefail
TOOLKIT="$(cd "$(dirname "$0")/../.." && pwd)"
SB="${1:-$TOOLKIT/project-bin/short-brief.sh}"
case "$SB" in /*) ;; *) SB="$PWD/$SB" ;; esac
FX="$TOOLKIT/tests/wave2/fixtures/short-brief"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sbrief.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
has() { grep -qF -e "$2" <<<"$1"; }
echo "== subject: $SB"
OUT="$(bash "$SB" "$FX" Lending 2>"$WORK/err")"; rc=$?
[ "$rc" = 0 ] && ok "exit 0" || bad "exit $rc"
for r in LND-1 LND-2 LND-3 LND-4 LND-5 LND-6; do has "$OUT" "$r " && ok "row $r" || bad "row $r missing"; done
for x in "LND-0" "NTF-" "RPT-"; do has "$OUT" "$x" && bad "leaked $x" || ok "no $x"; done
for x in "Loan_Member" "CopiesAvailable" "Loan_Checkout (loan-checkout.html)" "Member.Status must be Active" "Associations that MUST be set" "OQ-1" "read own (Loan_Member"; do
  has "$OUT" "$x" && ok "carries: $x" || bad "missing: $x"; done
for x in "Test plan" "Ready-check" "wiring sweep" "Journey" "Document folder plan"; do has "$OUT" "$x" && bad "leaked section: $x" || ok "left out: $x"; done
FULL=$(wc -w <"$FX/architecture/modules/Lending/module-brief.md"); SHORT=$(printf '%s' "$OUT" | wc -w)
[ "$SHORT" -lt $((FULL / 2)) ] && ok "short ($SHORT) < half of full ($FULL)" || bad "short $SHORT not < half of $FULL"
# checked open question is dropped, none left -> "none unchecked"
cp -R "$FX" "$WORK/p"; sed -i.bak 's/^- \[ \] OQ-1/- [x] OQ-1/' "$WORK/p/architecture/modules/Lending/module-brief.md"
O2="$(bash "$SB" "$WORK/p" Lending 2>/dev/null)"
has "$O2" "none unchecked" && ! has "$O2" "OQ-1" && ok "checked question dropped" || bad "checked question kept"
# built rows drop out
sed -i.bak 's/| LND-1 \(.*\)| todo |/| LND-1 \1| built |/' "$WORK/p/architecture/build-plan.md"
O3="$(bash "$SB" "$WORK/p" Lending 2>/dev/null)"
has "$O3" "LND-1 " && bad "built row listed" || ok "built row dropped"
E="$(bash "$SB" "$FX" Notifications 2>&1 >/dev/null)"; rc=$?
[ "$rc" = 2 ] && has "$E" "module-brief.md" && ok "rows but no brief: exit 2 naming the brief" || bad "no-brief: rc=$rc $E"
bash "$SB" "$FX" NoSuch >/dev/null 2>&1; [ "$?" = 2 ] && ok "module with no todo row exit 2" || bad "no-row exit"
rm -f "$WORK/p/architecture/build-plan.md"; bash "$SB" "$WORK/p" Lending >/dev/null 2>&1; [ "$?" = 2 ] && ok "no plan exit 2" || bad "no plan exit"
echo "== $PASS passed, $FAIL failed"; [ "$FAIL" = 0 ]
