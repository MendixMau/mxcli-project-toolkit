#!/usr/bin/env bash
# usage: bash tests/wave2/test-page-audit-visit.sh [project-tests/e2e/page-audit.js]
#
# Fixture for page-audit's per-page worker (makeVisitPage), the unit the parallel sweep shards.
#  1. A DOM probe that throws must give ONE "not measured" fault row PER live rule. (Regression in the
#     first parallel cut: a `return out` where the serial loop had `continue` stopped after the first rule,
#     so a page with a dead probe reported 1 fault row instead of N, and the sweep still looked complete.)
#  2. Serial (one page object, all pages) and two workers sharing a queue produce identical rows.
# The page is a stub: navigation, screenshot and settle are stubbed (SETTLE_MODE=fixed); the DOM probe
# is the only varied input. Nothing here needs a browser or a running app.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUT="${1:-$HERE/../../project-tests/e2e/page-audit.js}"
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; exit 0; }
E2E="$(cd "$(dirname "$SUT")" && pwd)"
CFG="$E2E/project.config.template.js"; [ -f "$CFG" ] || CFG="$HERE/../../project-tests/e2e/project.config.template.js"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/page-audit-visit.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/e2e"; : > "$WORK/Fixture.mpr"
cp "$SUT" "$WORK/tests/e2e/page-audit.js"; cp "$E2E/page-audit-rules.js" "$E2E/settle.js" "$E2E/scope-ensure.js" "$WORK/tests/e2e/"
cp "$CFG" "$WORK/tests/e2e/project.config.js"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1  [$2]"; }

IFS= read -r -d '' JS <<'JSEOF' || true
process.env.SETTLE_MODE = 'fixed';
const PA = require('./page-audit.js'); const R = require('./page-audit-rules.js');
const nav = { map: new Map([['M.P1', { item: 'One' }], ['M.P2', { item: 'Two' }], ['M.P3', { item: 'Three' }]]) };
const qns = ['M.P1', 'M.P2', 'M.P3'];
const mkPerPage = () => qns.map((page) => ({ page, findings: [] }));
const loc = () => { const l = { first: () => l, nth: () => l, count: async () => 1, waitFor: async () => {}, click: async () => {} }; return l; };
const stub = (probe) => ({
  locator: loc, waitForTimeout: async () => {}, waitForLoadState: async () => {}, screenshot: async () => {},
  evaluate: async (fn) => { if (fn === PA.DOM_PROBE) { if (probe === 'throw') throw new Error('probe boom'); return probe; } return { busy: [], size: 1 }; },
});
(async () => {
  const live = R.LIVE_RULES.length;
  const v = PA.makeVisitPage(nav, mkPerPage());
  const rows = await v(stub('throw'), 'M.P1');
  const nm = rows.filter((r) => r.verdict === 'fault' && /not measured: DOM probe threw/.test(r.detail));
  console.log('LIVE ' + live); console.log('NOTMEASURED ' + nm.length);
  console.log('ONEPERRULE ' + (new Set(nm.map((r) => r.id)).size === live));
  // serial vs two workers over a stubbed (non-throwing) probe; rows are compared whole
  const probe = { lists: [], errorDialog: false, headings: [], buttons: [], links: [], images: [], inputs: [], bodyText: 'x' };
  const run = async (workers) => {
    const vp = PA.makeVisitPage(nav, mkPerPage()); const res = new Array(qns.length); let next = 0;
    const w = async (pg) => { for (;;) { const i = next++; if (i >= qns.length) return; res[i] = await vp(pg, qns[i]); } };
    await Promise.all(Array.from({ length: workers }, () => w(stub(probe))));
    return JSON.stringify(res, (k, x) => (k === 'measuredAt' ? undefined : x));
  };
  const a = await run(1), b = await run(2);
  console.log('ROWS ' + JSON.parse(a).flat().length); console.log('SAME ' + (a === b));
})().catch((e) => console.log('ERR ' + e.stack));
JSEOF
OUT="$(cd "$WORK/tests/e2e" && printf '%s' "$JS" | NODE_PATH="${NODE_PATH:-}" timeout 120 node - 2>&1)"
get() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p"; }
if printf '%s\n' "$OUT" | grep -q '^ERR'; then bad "harness error" "$(printf '%s' "$OUT" | head -4)"; else
  L="$(get LIVE)"
  [ -n "$L" ] && [ "$L" -gt 1 ] && [ "$(get NOTMEASURED)" = "$L" ] && ok "dead probe -> one fault row per live rule ($L of $L)" || bad "dead probe rows" "live=$L notmeasured=$(get NOTMEASURED)"
  [ "$(get ONEPERRULE)" = true ] && ok "each live rule appears exactly once" || bad "rule ids" "$(get ONEPERRULE)"
  [ "$(get SAME)" = true ] && [ "$(get ROWS)" -gt 0 ] && ok "serial and 2 workers: identical rows ($(get ROWS) rows)" || bad "serial vs parallel" "same=$(get SAME) rows=$(get ROWS)"
fi
echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]
