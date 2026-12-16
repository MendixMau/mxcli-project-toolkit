#!/usr/bin/env bash
# usage: bash tests/wave2/test-register-command.sh [path/to/register.sh]
# Fixture for bin/register.sh: add/confirm decision rows in the format gate-check.sh parses.
# Scored on gate-check's "N ✋ decision(s) assumed by auto-mode" count (fictional project).
set -uo pipefail
SUT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/bin/register.sh}"
[ -f "$SUT" ] || { echo "SKIP: $SUT not found"; echo "SCORE: 0/0"; exit 0; }
GATE="$(dirname "$SUT")/gate-check.sh"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }
T="$(mktemp -d "${TMPDIR:-/tmp}/regcmd.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fresh() {
  rm -rf "$T/p"; mkdir -p "$T/p"
  cat > "$T/p/PROJECT.md" <<'EOT'
# Orchard Tracker

**Entry mode:** requirements-driven
**Interview mode:** auto

## Decisions

| Stage | Decision | Status | Notes |
|---|---|---|---|
| 3 | Use a single Orchards module | ASSUMED | consentBy: auto-mode · consentAt: 2026-12-01 |
| 4 | Build crates before harvests | ASSUMED | consentBy: auto-mode · consentAt: 2026-12-01 |
| 7 | Cut over on a Saturday | CONFIRMED | consentBy: the product owner · consentAt: 2026-12-02 |

## Open questions

| # | Question | Raised at | Status |
|---|---|---|---|
| 1 | Use a single Orchards module? | 3 | ASSUMED |
EOT
}
count() { bash "$GATE" "$T/p" 2>&1 | sed -n 's/^\([0-9]*\) ✋ decision.*/\1/p' | head -1; }

fresh
n0="$(count)"; [ "$n0" = 2 ] && ok "baseline: 2 awaiting a person" || bad "baseline count" "$n0"

out="$(bash "$SUT" confirm "$T/p" --match "single Orchards" --by "the product owner" 2>&1)"; rc=$?
n1="$(count)"
[ $rc = 0 ] && [ "$n1" = 1 ] && ok "confirm drops the count 2 -> 1" || bad "confirm count" "rc=$rc n=$n1 $out"
grep -qF '| 3 | Use a single Orchards module | CONFIRMED | consentBy: the product owner · consentAt:' "$T/p/PROJECT.md" \
  && ok "confirmed row keeps the 4-cell register shape" || bad "row shape" "$(sed -n 10p "$T/p/PROJECT.md")"
grep -qF '| 1 | Use a single Orchards module? | 3 | ASSUMED |' "$T/p/PROJECT.md" \
  && ok "Open-questions table untouched" || bad "open-questions row changed"

fresh; bash "$SUT" confirm "$T/p" --line 11 --by "the product owner" >/dev/null 2>&1
[ "$(count)" = 1 ] && grep -qF 'CONFIRMED | consentBy: the product owner' <(sed -n 11p "$T/p/PROJECT.md") \
  && ok "--line selects the row gate-check printed" || bad "--line"

# comma form (interview-protocol.md) and a multi-word existing value
fresh
sed -i 's/^| 3 | .*/| 3 | Use a single Orchards module | ASSUMED | consentBy: auto-mode, consentAt: 2026-12-01; rejected: two modules |/' "$T/p/PROJECT.md"
bash "$SUT" confirm "$T/p" --line 10 --by "process owner" >/dev/null 2>&1
[ "$(sed -n 10p "$T/p/PROJECT.md")" = '| 3 | Use a single Orchards module | CONFIRMED | consentBy: process owner, consentAt: '"$(date -u +%Y-%m-%d)"'; rejected: two modules |' ] \
  && ok "comma form: comma and trailing text kept" || bad "comma form" "$(sed -n 10p "$T/p/PROJECT.md")"
fresh
sed -i 's/^| 4 | .*/| 4 | Build crates before harvests | ASSUMED | consentBy: pending sponsor review · src: kickoff · consentAt: 2026-12-01 |/' "$T/p/PROJECT.md"
bash "$SUT" confirm "$T/p" --line 11 --by "process owner" >/dev/null 2>&1
grep -qF "consentBy: process owner · src: kickoff · consentAt:" <(sed -n 11p "$T/p/PROJECT.md") && ! grep -q 'sponsor' "$T/p/PROJECT.md" \
  && ok "multi-word value replaced whole" || bad "multi-word" "$(sed -n 11p "$T/p/PROJECT.md")"

fresh; bash "$SUT" confirm "$T/p" --match "u" --by "the product owner" >/dev/null 2>&1; rc=$?
[ $rc != 0 ] && [ "$(count)" = 2 ] && ok "ambiguous/zero selector refused, register unchanged" || bad "selector" "rc=$rc"
fresh; bash "$SUT" confirm "$T/p" --match "no such row" --by "the product owner" >/dev/null 2>&1
[ $? != 0 ] && ok "no-match refused" || bad "no-match"
fresh; bash "$SUT" confirm "$T/p" --line 10 --by auto-mode >/dev/null 2>&1
[ $? != 0 ] && [ "$(count)" = 2 ] && ok "confirming 'by auto-mode' refused" || bad "auto-mode confirm"

fresh; bash "$SUT" add "$T/p" --stage 4 --decision "Seed data comes from a CSV" --assumed --by auto-mode >/dev/null 2>&1
[ "$(count)" = 3 ] && ok "add --assumed by auto-mode raises the count 2 -> 3" || bad "add assumed" "$(count)"
bash "$SUT" add "$T/p" --stage 3 --decision "Keep the pilot to one region" --confirmed --by "the product owner" >/dev/null 2>&1
[ "$(count)" = 3 ] && grep -qF '| 3 | Keep the pilot to one region | CONFIRMED |' "$T/p/PROJECT.md" \
  && ok "add --confirmed lands in the table, count unchanged" || bad "add confirmed"
bash "$SUT" add "$T/p" --stage 3 --decision "bad | pipe" --confirmed --by "the product owner" >/dev/null 2>&1
[ $? != 0 ] && ok "pipe in decision text refused" || bad "pipe"
bash "$SUT" add "$T/p" --stage 3 --decision "x" --confirmed --by auto-mode >/dev/null 2>&1
[ $? != 0 ] && ok "CONFIRMED by auto-mode refused" || bad "confirmed auto-mode"

echo "SCORE: $PASS/$((PASS+FAIL))"; [ "$FAIL" = 0 ]
