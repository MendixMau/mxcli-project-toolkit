#!/usr/bin/env bash
# Fixture for #956: bin/plan-render.sh (prototype) — coverage-ledger Table 1 rendered from the build plan's
# usage: tests/wave2/test-plan-render.sh bin/plan-render.sh   (run-all.sh resolves the subject from this line)
# `claims:`. Input: three fork field builds captured verbatim (tests/wave2/fixtures/plan-render/CAPTURE.md).
#
#   tests/wave2/test-plan-render.sh /path/to/bin/plan-render.sh
#
# Asserts: the field fidelity numbers (50/50, 72/72, not comparable), the engine verdict on the rendered copy,
# that the default mode writes nothing in the project, that --write refuses a hand Table 1 outside the markers,
# creates a ledger where none exists, is idempotent, keeps hand text outside the markers, and that --check
# reports drift. Positive control: on master the script does not exist (every case fails).
set -uo pipefail
PR="${1:?usage: test-plan-render.sh /path/to/plan-render.sh}"
PR="$(cd "$(dirname "$PR")" && pwd)/$(basename "$PR")"
FX="$(cd "$(dirname "$0")" && pwd)/fixtures/plan-render"
WORK="$(mktemp -d /tmp/planrender.XXXXXX)"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
mk() {
  local d="$WORK/$1"; mkdir -p "$d/analysis/idea/knowledge-base"
  cp -r "$FX/$2/architecture" "$d/"; cp -r "$FX/$2/brd" "$d/analysis/idea/knowledge-base/brd"
  printf '# PROJECT.md — fixture\n' > "$d/PROJECT.md"; echo "$d"
}
sum_tree() { find "$1/architecture" -type f -exec cat {} + | cksum; }

echo "== T1: single-brd — 50 of 50 hand pairs, engine UNCLAIMED 0, read-only =="
P="$(mk t1 single-brd)"; B="$(sum_tree "$P")"; OUT="$("$PR" "$P")"; RC=$?
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC"
case "$OUT" in *"compare: 50 of 50 hand (pointer, row) pair(s) reproduced (1 table(s))"*) ok "50 of 50" ;; *) bad "$(printf '%s' "$OUT" | grep compare)" ;; esac
case "$OUT" in *"0 by an exact pointer, 579 only through 50 wildcard(s)"*) ok "wildcard-only claims counted apart" ;; *) bad "wildcard split missing" ;; esac
case "$OUT" in *"engine F001-purchase-requests.brd.json"*"UNCLAIMED 0"*) ok "engine UNCLAIMED 0 on the rendered copy" ;; *) bad "$(printf '%s' "$OUT" | grep engine)" ;; esac
[ "$B" = "$(sum_tree "$P")" ] && ok "default mode wrote nothing under architecture/" || bad "read-only mode changed architecture/"

echo "== T2: per-brd-dirs — 72 of 72 over 5 per-BRD ledgers =="
P="$(mk t2 per-brd-dirs)"; OUT="$("$PR" "$P")"
n=0; for x in "8 of 8" "23 of 23" "18 of 18" "8 of 8" "15 of 15"; do case "$OUT" in *"compare: $x "*) n=$((n+1)) ;; esac; done
[ "$(printf '%s\n' "$OUT" | grep -c 'compare: \([0-9]*\) of \1 hand')" -eq 5 ] && ok "5 ledgers fully reproduced (72 pairs)" || bad "$(printf '%s' "$OUT" | grep compare)"
[ "$(printf '%s\n' "$OUT" | grep -c 'engine .*UNCLAIMED 0 ')" -eq 5 ] && ok "engine UNCLAIMED 0 in each" || bad "$(printf '%s' "$OUT" | grep engine)"

echo "== T3: a plan with no claims: — not comparable, nothing claimed =="
# The field case (a 6-module migration whose plan had no claims:) is not committed: its capture may carry client
# names. Same shape here: the single-brd plan with every claims: block removed, its hand ledger kept.
P="$(mk t3 single-brd)"
awk '/^claims:/ { skip = 1; next } skip && /^[[:space:]]+\// { next } { skip = 0; print }' "$P/architecture/build-plan.md" > "$WORK/nc" && mv "$WORK/nc" "$P/architecture/build-plan.md"
OUT="$("$PR" "$P")"
case "$OUT" in *"0 claim pointer(s)"*"not comparable: the plan has no claims:"*) ok "not comparable stated" ;; *) bad "$OUT" ;; esac

echo "== T4: --write refuses a hand Table 1 outside the markers =="
P="$(mk t4 per-brd-dirs)"; B="$(sum_tree "$P")"; OUT="$("$PR" "$P" --write)"
[ "$(printf '%s\n' "$OUT" | grep -c 'refused: .*hand Table 1')" -eq 5 ] && ok "5 files refused" || bad "$OUT"
[ "$B" = "$(sum_tree "$P")" ] && ok "no hand ledger changed" || bad "a hand ledger was overwritten"

echo "== T5: --write on a project with no ledger: create, idempotent, keeps hand text, --check sees drift =="
P="$(mk t5 single-brd)"; rm "$P/architecture/coverage-ledger.md"
"$PR" "$P" --write >/dev/null
L="$P/architecture/coverage-ledger.md"
grep -q 'plan-render:ledger BEGIN' "$L" && grep -q '^## NON-BUILDABLE' "$L" && ok "ledger created with block + Table 2 heading" || bad "no ledger written"
A="$(cksum < "$L")"; "$PR" "$P" --write >/dev/null; [ "$A" = "$(cksum < "$L")" ] && ok "second --write changes nothing" || bad "not idempotent"
"$PR" "$P" --write --check >/dev/null; [ $? -eq 0 ] && ok "--check up to date → 0" || bad "--check on unchanged inputs ≠ 0"
printf '\n| `/x/0` | category | hand reason kept |\n' >> "$L"
awk 'f==0 && /^Row 02$/ { print "Row 03"; f=1; next } { print }' "$P/architecture/build-plan.md" > "$WORK/bp" && mv "$WORK/bp" "$P/architecture/build-plan.md"
"$PR" "$P" --write --check >/dev/null; [ $? -eq 1 ] && ok "--check after a plan change → 1" || bad "--check missed drift"
"$PR" "$P" --write >/dev/null
grep -q 'hand reason kept' "$L" && ok "hand text outside the markers kept" || bad "hand text lost"
"$PR" "$P" --check >/dev/null 2>&1; [ $? -eq 2 ] && ok "--check without --write refused (exit 2)" || bad "--check alone accepted"

echo "== T6 (review of #962): broken markers refused; every hand table compared; CRLF plan; --keep . refused; unrouted ledger form =="
P="$(mk t6a single-brd)"; L="$P/architecture/coverage-ledger.md"
printf '\n<!-- plan-render:ledger BEGIN x -->\nhand stuff\n' >> "$L"
OUT="$("$PR" "$P" --write)"; RC=$?
[ "$RC" -eq 2 ] && ok "dangling BEGIN → exit 2" || bad "dangling BEGIN exit $RC"
grep -q 'hand stuff' "$L" && ok "hand text after a dangling BEGIN kept" || bad "hand text deleted"
P="$(mk t6b single-brd)"
printf '\n## BUILDABLE more\n\n| pointer | type | title | slice | writeMode | acceptance | status |\n|---|---|---|---|---|---|---|\n| `/useCases/0/*` | x | x | x | row 9 | x | CLAIMED |\n' >> "$P/architecture/coverage-ledger.md"
OUT="$("$PR" "$P")"
case "$OUT" in *"compare: 50 of 51 hand (pointer, row) pair(s) reproduced (2 table(s))"*) ok "second hand table compared too" ;; *) bad "$(printf '%s' "$OUT" | grep compare)" ;; esac
case "$OUT" in *"DOUBLE-CLAIMED 0"*) ok "rendered copy drops every hand table" ;; *) bad "$(printf '%s' "$OUT" | grep engine)" ;; esac
P="$(mk t6c single-brd)"; awk '{ printf "%s\r\n", $0 }' "$P/architecture/build-plan.md" > "$WORK/crlf" && mv "$WORK/crlf" "$P/architecture/build-plan.md"
OUT="$("$PR" "$P")"
case "$OUT" in *"50 claim pointer(s)"*) ok "CRLF plan: 50 claims read" ;; *) bad "$(printf '%s' "$OUT" | grep plan:)" ;; esac
P="$(mk t6d single-brd)"; B="$(sum_tree "$P")"; ( cd "$P" && "$PR" . --keep . >/dev/null 2>&1 ); RC=$?
[ "$RC" -eq 2 ] && [ "$B" = "$(sum_tree "$P")" ] && ok "--keep = project refused, nothing overwritten" || bad "--keep . rc $RC"
P="$(mk t6e single-brd)"; rm "$P/architecture/coverage-ledger.md"; mkdir -p "$P/architecture/modules/M"; printf '# l\n' > "$P/architecture/modules/M/coverage-ledger.md"
OUT="$("$PR" "$P" --write)"
case "$OUT" in *"NOT ROUTED"*) ok "canonical per-module ledger named NOT ROUTED" ;; *) bad "$OUT" ;; esac
[ ! -e "$P/architecture/coverage-ledger.md" ] && ok "no second ledger created" || bad "second ledger created"

rm -rf "$WORK"
echo ""
echo "test-plan-render: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
