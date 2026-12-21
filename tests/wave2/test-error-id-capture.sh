#!/usr/bin/env bash
# Usage: bash test-error-id-capture.sh [path-to-page-audit-rules.js]
#
# Fixture for the Mendix 11.18+ runtime Error ID capture in page-audit's live/renders-content rule.
# From Studio Pro 11.18 an unexpected runtime error's client dialog shows a short random ID, and
# the matching runtime log line starts with it. The rule now adds two OPTIONAL finding fields,
# errorId and errorLog; a dialog without an ID (pre-11.18, or a modelled message) must produce
# a finding identical to before, byte for byte.
#
# GOLDEN INPUT: PENDING a real 11.18 capture. The dialog and log strings below use the format
# from the public release notes (docs.mendix.com/releasenotes/studio-pro/11.18/), NOT a capture.
# Replace them with a captured dialog + runtime log line on the first field run. The pre-11.18
# dialog text is the stock Mendix message already used by page-audit-rules.js's mutant probe.

set -uo pipefail

SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/page-audit-rules.js"
if [ ! -f "$SUT" ]; then
  echo "SKIP: subject not found at $SUT"
  echo "SCORE: 0/0 — nothing to test"
  exit 0
fi
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
E2E="$(cd "$(dirname "$SUT")" && pwd)"
CFG="$E2E/project.config.template.js"
[ -f "$CFG" ] || CFG="$HERE/../../project-tests/e2e/project.config.template.js"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/error-id.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/e2e" "$WORK/.mxcli"; : > "$WORK/Fixture.mpr"
cp "$SUT" "$WORK/tests/e2e/page-audit-rules.js"
cp "$CFG" "$WORK/tests/e2e/project.config.js"
# Release-notes form of a runtime log ("[Error ID: …]" after the log prefix): an unrelated line,
# a line holding the ID only as a substring (must NOT match), the ID's line, and a different ID.
printf '%s\n' \
  '2026-12-01 10:00:00.000 INFO - Core: Mendix Runtime successfully started' \
  '2026-12-01 10:00:04.000 INFO - Core: request hash 00a1b2c3d499 unrelated' \
  '2026-12-01 10:00:05.123 ERROR - Connector: [Error ID: a1b2c3d4] An error has occurred while handling the request.' \
  '2026-12-01 10:00:09.000 ERROR - Connector: [Error ID: ffff0000] some other failure' \
  > "$WORK/.mxcli/runtime.log"

IFS= read -r -d '' JS <<'JSEOF' || true
const path = require('path');
const R = require('./page-audit-rules.js');
const rule = R.LIVE_RULES.find(r => r.id === 'live/renders-content');
const out = (k, v) => console.log(k + ' ' + JSON.stringify(v));
// Parser
out('ID_NOTES', R.extractErrorId('An error occurred, please contact your system administrator. Error ID: a1b2c3d4'));
out('ID_CASE', R.extractErrorId('Something went wrong\nerror id a1B2c3D4E5'));
out('ID_PRE', R.extractErrorId('An error occurred, please contact your system administrator'));
out('ID_SHORT', R.extractErrorId('Error ID: abc12'));
out('ID_LONG', R.extractErrorId('Error ID: ' + 'a'.repeat(16) + '1'));
out('ID_NULL', R.extractErrorId(null));
out('ID_WORD', R.extractErrorId('Error ID: unknown'));
out('ID_PROSE', R.extractErrorId('Error ID: please contact support'));
// Log lookup
const files = R.runtimeLogCandidates(process.env.WORK, path.join(process.env.WORK, 'Fixture.mpr'), {});
out('CANDS', files.map(f => path.relative(process.env.WORK, f)));
const log = R.findErrorLogLines('a1b2c3d4', files);
out('LOG', log.map(h => [path.relative(process.env.WORK, h.file), h.line.slice(h.line.indexOf('['), h.line.indexOf(']') + 1)]));
out('LOG_MISS', R.findErrorLogLines('deadbeef', files));
out('LOG_NONE', R.findErrorLogLines('a1b2c3d4', [path.join(process.env.WORK, 'nope.log')]));
// Rule: pre-11.18 dialog, unchanged
const base = { textLength: 900, widgetCount: 12, errorDialog: true, lists: [],
  errorDialogText: 'An error occurred, please contact your system administrator' };
out('RULE_PRE', rule.evaluate({ qn: 'M.P', probe: base }));
// Rule: 11.18 dialog, ID only (no log reachable) and ID + log
const withId = Object.assign({}, base, { errorDialogText: base.errorDialogText + '. Error ID: a1b2c3d4' });
const r1 = rule.evaluate({ qn: 'M.P', probe: withId });
out('RULE_ID', { ok: r1.ok, keys: Object.keys(r1.findings[0]), errorId: r1.findings[0].errorId });
const r2 = rule.evaluate({ qn: 'M.P', probe: Object.assign({}, withId, { errorId: 'a1b2c3d4', errorLog: log }) });
out('RULE_LOG', { ok: r2.ok, keys: Object.keys(r2.findings[0]), n: r2.findings[0].errorLog.length });
JSEOF
OUT="$(cd "$WORK/tests/e2e" && printf '%s' "$JS" | WORK="$WORK" PROJECT_ROOT="$WORK" node - 2>&1)"
get() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p"; }

[ "$(get ID_NOTES)" = '"a1b2c3d4"' ] && ok "release-notes form 'Error ID: a1b2c3d4' → a1b2c3d4" || bad "release-notes form" "$(get ID_NOTES)"
[ "$(get ID_CASE)" = '"a1B2c3D4E5"' ] && ok "case-insensitive label, no colon, 10 chars" || bad "tolerant label" "$(get ID_CASE)"
[ "$(get ID_PRE)" = 'null' ] && ok "pre-11.18 dialog → no ID" || bad "pre-11.18 dialog" "$(get ID_PRE)"
[ "$(get ID_SHORT)" = 'null' ] && [ "$(get ID_LONG)" = 'null' ] && [ "$(get ID_NULL)" = 'null' ] \
  && ok "5 chars, 17 chars and null text → no ID" || bad "length bounds" "$(get ID_SHORT) $(get ID_LONG) $(get ID_NULL)"
printf '%s' "$(get CANDS)" | grep -q '".mxcli/runtime.log"' && printf '%s' "$(get CANDS)" | grep -q 'run-local.log' \
  && ok "log candidates include .mxcli/runtime.log beside the model and app-restart's start log" || bad "candidates" "$(get CANDS)"
[ "$(get ID_WORD)" = 'null' ] && [ "$(get ID_PROSE)" = 'null' ] && ok "'Error ID: unknown' / 'Error ID: please contact support' → no ID (a digit is required)" || bad "prose captured as ID" "$(get ID_WORD) $(get ID_PROSE)"
[ "$(get LOG)" = '[[".mxcli/runtime.log","[Error ID: a1b2c3d4]"]]' ] && ok "the ID's log line, and only it, is found (substring line 00a1b2c3d499 skipped)" || bad "log lookup" "$(get LOG)"
[ "$(get LOG_MISS)" = '[]' ] && [ "$(get LOG_NONE)" = '[]' ] && ok "unknown ID / unreadable log → []" || bad "log miss" "$(get LOG_MISS) $(get LOG_NONE)"
EXPECT_PRE='{"ok":false,"findings":[{"where":"M.P","line":null,"what":"runtime error dialog on screen: An error occurred, please contact your system administrator"}],"detail":"900 chars of text, 12 mx widgets"}'
[ "$(get RULE_PRE)" = "$EXPECT_PRE" ] && ok "pre-11.18 dialog: rule output unchanged (no errorId/errorLog keys)" || bad "pre-11.18 rule output changed" "$(get RULE_PRE)"
[ "$(get RULE_ID)" = '{"ok":false,"keys":["where","line","what","errorId"],"errorId":"a1b2c3d4"}' ] \
  && ok "11.18 dialog, no log: finding gains errorId only, verdict unchanged" || bad "ID-only finding" "$(get RULE_ID)"
[ "$(get RULE_LOG)" = '{"ok":false,"keys":["where","line","what","errorId","errorLog"],"n":1}' ] \
  && ok "11.18 dialog + log: finding gains errorId and errorLog" || bad "ID+log finding" "$(get RULE_LOG)"
printf '%s\n' "$OUT" | grep -qi 'error\b.*at \|SyntaxError\|Cannot find' && bad "node threw" "$OUT"

echo ""
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
