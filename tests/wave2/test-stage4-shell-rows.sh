#!/usr/bin/env bash
# Fixture for #995: gate-check Stage 4 NOTES (never fails) a build plan with BUILD rows but no
# scaffold, security or navigation row; `Waived artifact build-plan-shell: <reason>` excuses it.
# NOTE not FAIL on purpose: a FAIL would flip already-approved plans from PASS after sync-project.sh.
# usage: tests/wave2/test-stage4-shell-rows.sh /path/to/gate-check.sh
set -uo pipefail
GATE="${1:?usage: test-stage4-shell-rows.sh /path/to/gate-check.sh}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/s4shell.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
HDR='| # | Kind | Step | Produces | Depends on | Skills | State |\n|---|---|---|---|---|---|---|\n'
TAIL="| 90 | HARNESS | bin/verify-module.sh Orders, then LOOK + CONFIRM | | 1 | none | |\n| 91 | HARNESS | process-coherence-pass.md on Orders | | | none | |\n| 92 | RUN | \`gate-check.sh <project> 5\` | | | none | |\n"
# plan <name> <extra BUILD rows, \n-joined> [extra PROJECT.md line] -> Stage 4 verdict line
plan() {
  local d="$WORK/$1"; mkdir -p "$d/knowledge-base/brd" "$d/architecture/modules/Orders"
  printf 'Toolkit commit: none\n%s\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n| 4 | Build plan approved | CONFIRMED | |\n' "${3:-}" > "$d/PROJECT.md"
  printf '{"id":"F001","modules":["Core"],"useCases":[]}\n' > "$d/knowledge-base/brd/F001.brd.json"
  printf "# Plan\n\n$HDR| 1 | BUILD | 10-orders.mdl | Order entity | | none | |\n$2$TAIL" > "$d/architecture/build-plan.md"
  printf '# Orders brief\n' > "$d/architecture/modules/Orders/module-brief.md"
  "$GATE" --no-html "$d" 2>&1 | grep '^Stage 4 ' | head -1
}
NOTE='no BUILD row for:'
V="$(plan none '')"
case "$V" in *PASS*"$NOTE scaffold, security, navigation"*) ok "S1 no shell rows: PASS, noting all three" ;; *) bad "S1: $V" ;; esac
V="$(plan scaf '| 2 | BUILD | 00 project scaffold | | | none | |\n')"
case "$V" in *PASS*"$NOTE security, navigation"*) ok "S2 scaffold present: noted security + navigation only" ;; *) bad "S2: $V" ;; esac
V="$(plan all '| 2 | BUILD | 00 project scaffold | | | none | |\n| 3 | BUILD | project security and roles | | | none | |\n| 4 | BUILD | navigation shell | | | none | |\n')"
case "$V" in *PASS*) case "$V" in *"$NOTE"*) bad "S3 false note: $V" ;; *) ok "S3 all three rows: no note" ;; esac ;; *) bad "S3: $V" ;; esac
V="$(plan waived '' 'Waived artifact build-plan-shell: scaffold, security and navigation are built by the marketplace starter')"
case "$V" in *PASS*"build-plan-shell finding waived"*) case "$V" in *"$NOTE"*) bad "S4 waived but still noted: $V" ;; *) ok "S4 waiver excuses it and says so" ;; esac ;; *) bad "S4: $V" ;; esac
V="$(plan notfail '')"; case "$V" in *PASS*) ok "S5 the note never turns Stage 4 into a FAIL" ;; *) bad "S5: $V" ;; esac
echo "passed $PASS, failed $FAIL"; [ "$FAIL" = 0 ]
