#!/usr/bin/env bash
# Usage: bash test-design-audit-control-note.sh [path-to-design-audit.js]
#
# Fixture for #943 in project-tests/e2e/design-audit.js.
#
# The defect: without --positive-control, design-audit pushed the instrument row
# `design-audit-positive-control` with verdict `fault` ("not requested") and counted it in the exit
# code, so every run exited 2. project-bin/verify-module.sh never passes the flag and maps `*:2` to
# FAULT, so its "informational, never gating" design-audit rung was FAULT on every run and every
# module read INCOMPLETE. Fix (maintainer-approved option 3): the row stays `fault` in the JSON
# (absent is not green) with `notRequested: true`, is printed as a NOTE line, and does not set
# exit 2. A control that WAS requested and did not fire still faults (its control rows are `fault`).
#
# Golden input: the CAPTURED `describe --format elk` output test-design-audit-controlbar.sh uses
# (fixtures/design-audit-controlbar/, mxcli v0.32, Mendix 11.8), with two MARKED edits to its
# mdlSource: `Class: 'ds-muted'` on the data grid (as test-design-audit-corpus-fault.sh does) and
# the control bar removed, so the page is fully read and a clean run has no real fault. The theme
# is the captured fixtures/design-audit-css/theme-excerpt.css. Runs --static-only through a stub
# mxcli: no app, no browser.
# Fails on master: case 1 exits 2 there (INSTRUMENT FAULT (1) — the not-requested row alone), and
# case 2 exits 2 instead of 1.

set -uo pipefail

SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/design-audit.js"
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; exit 0; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
E2E="$(cd "$(dirname "$SUT")" && pwd)"
FX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures"
ELK="$FX/design-audit-controlbar/elk-Task_Overview-mx11.8.json"
THEME="$FX/design-audit-css/theme-excerpt.css"
[ -f "$ELK" ] && [ -f "$THEME" ] || { echo "FAIL — golden capture missing"; exit 1; }

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dactlnote.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# $1 case dir, $2 = promoted | unpromoted (is ds-muted in the deployed theme?)
setup() {
  local W="$WORK/$1"
  mkdir -p "$W/tests/e2e/artifacts" "$W/design/wireframes" "$W/deployment/web"
  for f in design-audit.js scope-ensure.js settle.js otel.js; do [ -f "$E2E/$f" ] && cp "$E2E/$f" "$W/tests/e2e/"; done
  : > "$W/Fixture.mpr"
  cat > "$W/tests/e2e/project.config.js" <<'EOF'
'use strict';
const path = require('path');
const root = path.resolve(__dirname, '..', '..');
module.exports = { root, rootSource: 'fixture', mpr: path.join(root, 'Fixture.mpr'), mprName: 'Fixture.mpr',
  id: 'fixture', displayName: 'fixture', otelService: 'fixture', defaultPort: '1', mxcli: './mxcli',
  credentials: () => ({ user: 'u', pass: 'p', fallbackUser: '', fallbackPass: '' }),
  readySelectors: ['.mx-page'], signOutPattern: null, dsCss: path.join(root, 'design', 'ds.css'),
  NAV: {}, TARGETS: {}, PAGE_WIREFRAME: {}, probePage: () => null, exemplars: {}, walkthroughs: [],
  roles: {}, walkthrough: null };
EOF
  # MARKED edits of the capture: one design-system class on the grid; control bar removed.
  node -e 'const fs=require("fs");const d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
    d.mdlSource=d.mdlSource.replace("Selection: Single)","Selection: Single, Class: \x27ds-muted\x27)")
      .replace(/\n    controlbar \{[\s\S]*?\n    \}/,"");
    fs.writeFileSync(process.argv[2],JSON.stringify(d));' "$ELK" "$W/elk.json"
  printf '#!/bin/sh\ncat "%s"\n' "$W/elk.json" > "$W/mxcli"; chmod +x "$W/mxcli"
  cp "$THEME" "$W/deployment/web/theme.compiled.css"
  [ "$2" = promoted ] && echo '.ds-muted { color: #666; }' >> "$W/deployment/web/theme.compiled.css"
  echo '.ds-muted { color: #666; }' > "$W/design/ds.css"
  echo '<html><body></body></html>' > "$W/design/wireframes/task-overview.html"
}
# $1 case dir, rest = extra flags. Sets RC and LOG.
audit() {
  local W="$WORK/$1"; shift
  LOG="$( cd "$W/tests/e2e" && MXCLI="$W/mxcli" node design-audit.js --static-only --page Tasks.Task_Overview "$@" 2>&1 )"
  RC=$?
}
instrow() {
  node -e 'const d=require(process.argv[1]);const i=d.instruments.find(x=>x.name==="design-audit-positive-control");
    console.log(i ? `${i.verdict} notRequested=${!!i.notRequested}` : "absent");' "$1" 2>&1
}

echo "== 1: clean page, --positive-control absent -> exit 0, a NOTE line, the row kept in the JSON =="
setup clean promoted
audit clean
[ "$RC" -eq 0 ] && ok "exit 0 (no real fault; the not-requested control is not an instrument fault)" \
  || bad "exit code" "$RC — $(printf '%s\n' "$LOG" | grep -E 'FAULT|NOTE' | head -2)"
printf '%s\n' "$LOG" | grep -q '^NOTE: design-audit-positive-control not requested' \
  && ok "NOTE line names the not-requested positive control" || bad "no NOTE line" "$LOG"
printf '%s\n' "$LOG" | grep -q 'INSTRUMENT FAULT' && bad "still prints INSTRUMENT FAULT" "$LOG" || ok "no INSTRUMENT FAULT line"
R="$(instrow "$WORK/clean/tests/e2e/artifacts/design-audit.json")"
[ "$R" = "fault notRequested=true" ] && ok "JSON row stays fault, marked notRequested (absent is not green)" || bad "JSON row" "$R"

echo "== 2: a real finding without --positive-control -> exit 1 (finding), not 2 =="
setup finding unpromoted
audit finding
[ "$RC" -eq 1 ] && ok "exit 1: never-promoted ds-muted is a finding" || bad "exit code" "$RC"

echo "== 3: --positive-control requested and a control did not fire -> still exit 2 =="
# Under --static-only the rung 7 mutants need a rendered page and cannot fire: UNPROVEN = fault.
audit clean --positive-control
[ "$RC" -eq 2 ] && ok "exit 2: a requested control that did not fire is an instrument fault" || bad "exit code" "$RC"
printf '%s\n' "$LOG" | grep -q 'control UNPROVEN' && ok "an UNPROVEN control is reported" || bad "no UNPROVEN control" "$LOG"
printf '%s\n' "$LOG" | grep -q '^NOTE: design-audit-positive-control' && bad "NOTE printed although the control was requested" || ok "no not-requested NOTE when requested"
R="$(instrow "$WORK/clean/tests/e2e/artifacts/design-audit-control.json")"
case "$R" in *notRequested=false) ok "requested row is not marked notRequested ($R)" ;; *) bad "requested row" "$R" ;; esac

echo ""
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
