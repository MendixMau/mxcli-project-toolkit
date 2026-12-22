#!/usr/bin/env bash
# Fixture: the process map is OWED, not optional, once the questions pile up.
# skills/process-map.md "When": more than ~10 BRD open questions, or more than ~10 ASSUMED
# decisions in the register, makes the map due at Stage 2 close (pass 1) and Stage 3 (pass 2);
# a skip is recorded as `Waived artifact process-map: <reason>` or a Decisions row naming
# "process map" and "skipped". bin/gate-check.sh process_map_owed() enforces it at Stage 2 and 3.
#
# Field case (a requirements-driven field build, 2026-12-22): one BRD with 12 open questions, 66 ASSUMED Decisions rows, no
# design/process-model.json, no skip line — every gate passed and the map was never drawn.
#
# Positive control: against origin/master's gate-check.sh (before this check) A1 (x3), A2, B3 and
# C2 fail — Stage 2 and 3 PASS with no map; B, C1, C3, D and E pass on both.
#
# usage: bash tests/wave2/test-process-map-owed.sh /path/to/gate-check.sh
set -uo pipefail
GATE="${1:?usage: test-process-map-owed.sh /path/to/gate-check.sh}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pmowed.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
export MXTK_NO_FETCH=1 MXTK_NO_REPORT_OPEN=1 MXTK_NO_GUIDE=1

# mkproj <name> <n-questions> <n-assumed> — a Stage-3-complete requirements project (shape as in
# test-interaction-model-gate.sh) whose one BRD carries <n-questions> open questions and whose
# Decisions table carries <n-assumed> ASSUMED rows next to one CONFIRMED Stage-3 row.
mkproj() {
  local d="$WORK/$1" nq="$2" na="$3" k i qs=""
  k="$d/knowledge-base"
  mkdir -p "$d/architecture" "$d/design/wireframes" "$k/brd" "$k/reports"
  for i in $(seq 1 "$nq"); do
    qs="$qs${qs:+,}{ \"id\": \"OQ-$i\", \"question\": \"Question $i?\", \"status\": \"ASSUMED\" }"
  done
  cat > "$k/brd/F001-orders.brd.json" <<JSON
{ "id": "F001", "title": "Orders", "modules": ["Sales"], "actors": ["Manager"],
  "useCases": [ { "id": "UC001", "title": "View order list", "actors": ["Manager"],
                  "mainFlow": ["Open the order list", "Pick an order"],
                  "acceptanceCriteria": ["Every open order is listed"] } ],
  "openQuestions": [ $qs ] }
JSON
  printf '# Validation\n\n## Stop condition\n\nClean — fixture\n' > "$k/reports/validation-report.md"
  {
    printf '# PROJECT.md — fixture\nToolkit commit: none\nEntry mode: requirements-driven\n\n## Decisions\n\n'
    printf '| Stage | Decision | Status | Notes |\n|---|---|---|---|\n'
    printf '| 2 | BRDs signed off | CONFIRMED 2026-12-01 | fixture |\n'
    printf '| 3 | Module structure: one module | CONFIRMED 2026-12-01 | matches the BRD |\n'
    for i in $(seq 1 "$na"); do printf '| 3 | Assumption %s | ASSUMED | risk: none |\n' "$i"; done
    printf '\n## Open questions\n\n| # | Question | Raised at | Status |\n|---|---|---|---|\n'
  } > "$d/PROJECT.md"
  printf '# fit-gap\nrow\n' > "$d/architecture/fit-gap.md"
  printf '# bp\nx\n' > "$d/architecture/blueprint.md"
  sleep 1
  printf '<html>\n' > "$d/architecture/blueprint.html"
  printf '<html>\n' > "$d/design/design-system.html"
  printf '<html><body><div class="wf-contract"><p>Page parameter: none — list page</p></div></body></html>\n' \
    > "$d/design/wireframes/Order_Overview.html"
  echo "$d"
}
run() { "$GATE" --no-html "$1" "$2" 2>&1; }
line() { printf '%s\n' "$1" | grep "^Stage $2 " | head -1; }
owed() { case "$1" in *"process map owed"*) return 0 ;; esac; return 1; }

echo "== A: 12 open questions, no model, no skip line — FAIL at Stage 3 and Stage 2 =="
P="$(mkproj a 12 2)"
OUT="$(run "$P" 3)"; L="$(line "$OUT" 3)"
case "$L" in *": FAIL"*"process map owed"*) ok "A1 stage 3 FAILs: process map owed" ;; *) bad "A1 stage 3: $L" ;; esac
case "$L" in *"12 BRD open question(s) and 2 ASSUMED decision(s)"*) ok "A1 FAIL names both counts" ;; *) bad "A1 counts: $L" ;; esac
case "$L" in *"Steps 1-4"*"--waive artifact/process-map"*"skipped"*) ok "A1 FAIL names both ways out" ;; *) bad "A1 remedy: $L" ;; esac
OUT="$(run "$P" 2)"; L="$(line "$OUT" 2)"
case "$L" in *": FAIL"*"process map owed"*) ok "A2 stage 2 FAILs: pass 1 is due at Stage 2 close" ;; *) bad "A2 stage 2: $L" ;; esac

echo "== B: same project plus a skip line — no process-map FAIL =="
P="$(mkproj b1 12 2)"
printf '\nWaived artifact process-map: reviewer walks the questions in a workshop instead\n' >> "$P/PROJECT.md"
L="$(line "$(run "$P" 3)" 3)"
owed "$L" && bad "B1 waiver line ignored: $L" || ok "B1 Waived artifact process-map line discharges it"
case "$L" in *": PASS"*) ok "B1 stage 3 PASS" ;; *) bad "B1 stage 3: $L" ;; esac
P="$(mkproj b2 12 2)"
awk '/^\| 3 \| Module structure/ { print "| 2 | Process map skipped — one reviewer, questions walked in a call | CONFIRMED 2026-12-02 | |" } { print }' \
  "$P/PROJECT.md" > "$P/x" && mv "$P/x" "$P/PROJECT.md"
grep -q 'Process map skipped' "$P/PROJECT.md" || bad "B2 setup: skip row not written"
L="$(line "$(run "$P" 3)" 3)"
owed "$L" && bad "B2 Decisions skip row ignored: $L" || ok "B2 Decisions row 'Process map skipped' discharges it"
L="$(line "$(run "$P" 2)" 2)"
owed "$L" && bad "B2 stage 2 still owes it: $L" || ok "B2 stage 2: no process-map FAIL"
case "$L" in *": PASS"*) ok "B2 stage 2 PASS" ;; *) bad "B2 stage 2: $L" ;; esac
P="$(mkproj b3 12 2)"
printf '\nThe process map was skipped, see notes.\n' >> "$P/PROJECT.md"
L="$(line "$(run "$P" 3)" 3)"
owed "$L" && ok "B3 prose outside the Decisions table is not a skip line" || bad "B3 prose accepted as skip: $L"

echo "== C: few questions and few ASSUMED — nothing owed; ASSUMED alone can make it due =="
P="$(mkproj c1 3 2)"
L="$(line "$(run "$P" 3)" 3)"
owed "$L" && bad "C1 3 questions / 2 ASSUMED: $L" || ok "C1 3 questions, 2 ASSUMED: no process-map FAIL"
case "$L" in *": PASS"*) ok "C1 stage 3 PASS" ;; *) bad "C1 stage 3: $L" ;; esac
P="$(mkproj c2 3 11)"
L="$(line "$(run "$P" 3)" 3)"
case "$L" in *": FAIL"*"3 BRD open question(s) and 11 ASSUMED decision(s)"*) ok "C2 11 ASSUMED rows alone make it due" ;; *) bad "C2 stage 3: $L" ;; esac
P="$(mkproj c3 10 10)"
L="$(line "$(run "$P" 3)" 3)"
owed "$L" && bad "C3 10 and 10 is not more than 10: $L" || ok "C3 exactly 10 / 10: not owed"

echo "== D: a model present — behaviour unchanged =="
P="$(mkproj d1 12 2)"
printf '{"schema":"process-model/1"}\n' > "$P/design/process-model.json"
L="$(line "$(run "$P" 3)" 3)"
case "$L" in *": FAIL"*"process-model.json exists but design/process-map.html does not"*) ok "D1 model without render: the existing FAIL" ;; *) bad "D1 stage 3: $L" ;; esac
owed "$L" && bad "D1 owed check fired over a present model" || ok "D1 no owed FAIL when the model exists"
sleep 1; printf '<html>map</html>\n' > "$P/design/process-map.html"
L="$(line "$(run "$P" 3)" 3)"
case "$L" in *": PASS"*) ok "D2 model plus fresh render: PASS" ;; *) bad "D2 stage 3: $L" ;; esac

echo "== E: adoption past Stage 3 — not owed there =="
P="$(mkproj e1 12 2)"
printf '\nAdopted at stage: 5 — joined with the design already done\n' >> "$P/PROJECT.md"
OUT="$(run "$P" 3)"; L="$(line "$OUT" 3)"
owed "$L" && bad "E1 adopted project still owes it: $L" || ok "E1 adopted at 5: no process-map FAIL at stage 3"

echo "process-map-owed: $PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]
