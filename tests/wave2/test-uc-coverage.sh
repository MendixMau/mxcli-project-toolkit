#!/usr/bin/env bash
# Fixture for #951: bin/uc-coverage.sh — BRD use cases checked BACKWARD against journey
# requirement pointers and the latest docs/report.json verdicts. NOTE only: exit 0 always.
#
#   tests/wave2/test-uc-coverage.sh /path/to/bin/uc-coverage.sh
#
# Inputs: the shipped worked examples examples/brd/F101-purchase-requests.brd.json and
# examples/journeys/full.journey.json (validate-journeys.js reports 0 problems on that pair),
# copied verbatim. docs/report.json rows are synthetic, in the schema of skills/report-schema.md
# (journey, verdict, notAResult) — the captured tests/wave2/fixtures/stage6-report/report.json
# holds no journey rows. No field run is claimed here.
set -uo pipefail
UCC="${1:?usage: test-uc-coverage.sh /path/to/bin/uc-coverage.sh}"
UCC="$(cd "$(dirname "$UCC")" && pwd)/$(basename "$UCC")"
TK="$(cd "$(dirname "$UCC")/.." && pwd)"
WORK="$(mktemp -d /tmp/uccov.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
unset JOURNEY_DIR

mk() {   # $1 name, $2 "nested" → BRDs under analysis/app (the two-tree layout)
  local d="$WORK/$1" kb="$WORK/$1"
  [ "${2:-}" = nested ] && kb="$d/analysis/app"
  mkdir -p "$kb/knowledge-base/brd" "$d/journeys" "$d/docs"
  printf '# PROJECT.md — fixture\n' > "$d/PROJECT.md"
  cp "$TK/examples/brd/F101-purchase-requests.brd.json" "$kb/knowledge-base/brd/"
  cp "$TK/examples/journeys/full.journey.json" "$d/journeys/"
  echo "$d"
}
J="$(jq -r .id "$TK/examples/journeys/full.journey.json")"
report() { printf '{"schemaVersion":"1.2","aborted":%s,"checks":%s}\n' "$2" "$3" > "$1/docs/report.json"; }

echo "== T1: one use case pointed at, one not; no report.json — PASS half NOT MEASURED =="
P="$(mk t1)"; OUT="$("$UCC" "$P")"; RC=$?
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC"
case "$OUT" in *"1 of 2 BRD use cases have >=1 journey pointer"*) ok "pointer denominator" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"PASS runs NOT MEASURED"*) ok "absent report is NOT MEASURED, not 0" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"NO JOURNEY  F101/UC002"*"F101#/useCases/1"*) ok "uncovered use case named with its pointer" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"F101/UC001"*) bad "covered use case listed" ;; *) ok "covered use case not listed" ;; esac
# Non-use-case pointers in the same journey (#/security/…, #/pages/…) cover nothing.
grep -q '#/pages/' "$P/journeys/full.journey.json" && ok "input carries non-use-case pointers" || bad "fixture input changed"

echo "== T2: the journey's rows all pass — 1 of 2 PASS =="
P="$(mk t2)"; report "$P" null "[{\"journey\":\"$J\",\"verdict\":\"pass\"},{\"journey\":\"$J\",\"verdict\":\"pass\"},{\"journey\":null,\"verdict\":\"fail\"}]"
OUT="$("$UCC" "$P")"
case "$OUT" in *"1 of 2 have a PASS run"*) ok "PASS counted; a non-journey fail does not count against it" ;; *) bad "$OUT" ;; esac

echo "== T3: one failing row — NO PASS, verdict named =="
P="$(mk t3)"; report "$P" null "[{\"journey\":\"$J\",\"verdict\":\"pass\"},{\"journey\":\"$J\",\"verdict\":\"fail\"}]"
OUT="$("$UCC" "$P")"
case "$OUT" in *"0 of 2 have a PASS run"*) ok "mixed rows are not a pass" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"NO PASS     F101/UC001"*"$J (fail)"*) ok "NO PASS line names journey and verdict" ;; *) bad "$OUT" ;; esac

echo "== T4: an empty row set is not a pass; an aborted run is no result =="
P="$(mk t4)"; report "$P" null '[]'
OUT="$("$UCC" "$P")"
case "$OUT" in *"0 of 2 have a PASS run"*"$J (not in report)"*) ok "journey absent from report is not a pass" ;; *) bad "$OUT" ;; esac
report "$P" '"signal SIGINT"' "[{\"journey\":\"$J\",\"verdict\":\"pass\",\"notAResult\":true}]"
OUT="$("$UCC" "$P")"
case "$OUT" in *"ABORTED run"*) ok "aborted report reads NOT MEASURED" ;; *) bad "$OUT" ;; esac

echo "== T5: two-tree layout (BRDs under analysis/app) =="
P="$(mk t5 nested)"; OUT="$("$UCC" "$P")"
case "$OUT" in *"1 of 2 BRD use cases"*) ok "nested BRDs found" ;; *) bad "$OUT" ;; esac

echo "== T6: no journeys at all — every use case listed, still exit 0 =="
P="$(mk t6)"; rm -f "$P/journeys/"*.json; OUT="$("$UCC" "$P")"; RC=$?
case "$OUT" in *"0 of 2 BRD use cases"*"0 journey file(s)"*) ok "zero journeys stated" ;; *) bad "$OUT" ;; esac
[ "$RC" -eq 0 ] && ok "NOTE never fails" || bad "exit $RC"

rm -rf "$WORK"
echo ""
echo "test-uc-coverage: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
