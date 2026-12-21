#!/usr/bin/env bash
# test-fill-agent-stubs.sh — project-bin/fill-agent-stubs.sh (#996 D13).
#
# Scaffolds a project with the REAL init-project.sh (so the stubs are the shipped templates),
# then checks, on both layouts (single-tree; .mpr under app/):
#   - derivable slots (KB_PATH, BRD_PATH/BRD_DIR/BUSINESS_RULES_SOURCE, SOURCE_PATH,
#     PROJECT_MD_PATH, STAGE_HTML_PATH, TEST_DIR, gate commands) are filled from what exists;
#   - a slot whose path does not exist (ARCHITECTURE_DIR) stays open;
#   - judgement slots (APP_PURPOSE, GLOSSARY, CUSTOMER_INDUSTRY, SME_*, GOTCHAS) are NEVER filled
#     and are listed as REMAINING;
#   - --dry-run writes nothing; a re-run is a no-op; the {{DOUBLE_BRACE}} prose is untouched.
#
# usage: test-fill-agent-stubs.sh [path-to-fill-agent-stubs.sh]
export MXTK_LEAKGUARD_DENYFILE="${TMPDIR:-/tmp}/mxtk-fixture-denylist.$$"
export MXTK_NO_GUIDE=1
TKR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TKR/project-bin/fill-agent-stubs.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/fillstubs.XXXXXX") || exit 2
trap 'rm -rf "$WORK" "$MXTK_LEAKGUARD_DENYFILE"' EXIT
export MXTK_ROOT="$TKR"

for layout in single two; do
  echo "== layout: $layout"
  P="$WORK/$layout"; mkdir -p "$P"
  [ "$layout" = two ] && { mkdir -p "$P/app"; : > "$P/app/Loan.mpr"; } || : > "$P/Loan.mpr"
  bash "$TKR/bin/init-project.sh" "$P" </dev/null >/dev/null 2>&1
  mkdir -p "$P/analysis/knowledge-base/brd" "$P/tests/e2e"
  echo '{}' > "$P/analysis/knowledge-base/brd/F001.brd.json"
  cp "$SUBJECT" "$P/bin/fill-agent-stubs.sh"; chmod +x "$P/bin/fill-agent-stubs.sh"
  A="$P/.claude/agents"
  BEFORE="$(cat "$A"/*.md | cksum)"
  OUT="$(cd "$P" && bash bin/fill-agent-stubs.sh --dry-run 2>&1)"
  [ "$BEFORE" = "$(cat "$A"/*.md | cksum)" ] && ok "--dry-run writes nothing" || bad "--dry-run wrote"
  grep -q "^Would fill:" <<<"$OUT" && ok "--dry-run reports what it would fill" || bad "no dry-run report: $OUT"
  OUT="$(cd "$P" && bash bin/fill-agent-stubs.sh 2>&1)"; RC=$?
  [ "$RC" = 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
  grep -q "KB at analysis/knowledge-base/, BRDs at analysis/knowledge-base/brd/, decisions in PROJECT.md" "$A/ba-agent.md" && ok "ba-agent: KB/BRD/PROJECT.md paths filled (relative to root)" || bad "ba-agent paths: $(grep -n 'Where the truth' "$A/ba-agent.md")"
  grep -q "analysis/knowledge-base/brd/" "$A/mdl-agent.md" && ok "mdl-agent: business rules source filled" || bad "mdl-agent BUSINESS_RULES_SOURCE"
  grep -qF 'tests/e2e/' "$A/test-agent.md" && ! grep -q "{{TEST_DIR}}" "$A/test-agent.md" && ok "test-agent: TEST_DIR filled" || bad "TEST_DIR"
  grep -q '{{ARCHITECTURE_DIR}}' "$A/architect-agent.md" && ok "ARCHITECTURE_DIR stays open (no architecture/ yet)" || bad "ARCHITECTURE_DIR was invented"
  for slot in APP_PURPOSE GLOSSARY CUSTOMER_INDUSTRY SME_NAME_AND_SCOPE PROJECT_SPECIFIC_GOTCHAS DEMO_USER; do
    grep -q "{{$slot" "$A"/*.md && continue; bad "judgement slot $slot was filled"
  done; ok "judgement slots all still open"
  grep -q "REMAINING" <<<"$OUT" && grep -q "APP_PURPOSE" <<<"$OUT" && grep -q "GLOSSARY" <<<"$OUT" && ok "remaining slots are listed by name" || bad "remaining list: $OUT"
  grep -q "DOUBLE_BRACE" "$A/ba-agent.md" && ok "{{DOUBLE_BRACE}} prose untouched" || bad "DOUBLE_BRACE damaged"
  AFTER="$(cat "$A"/*.md | cksum)"
  OUT="$(cd "$P" && bash bin/fill-agent-stubs.sh 2>&1)"
  [ "$AFTER" = "$(cat "$A"/*.md | cksum)" ] && grep -q "Filled 0 slot" <<<"$OUT" && ok "second run is a no-op" || bad "second run changed things: $OUT"
  mkdir -p "$P/architecture"; (cd "$P" && bash bin/fill-agent-stubs.sh >/dev/null 2>&1)
  grep -q '{{ARCHITECTURE_DIR}}' "$A/architect-agent.md" && bad "ARCHITECTURE_DIR not filled once the folder exists" || ok "ARCHITECTURE_DIR filled once architecture/ exists"
done
echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
