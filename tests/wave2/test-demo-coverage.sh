#!/usr/bin/env bash
# Fixture for #954: tests/e2e/demo-coverage.js (toolkit: project-tests/e2e/demo-coverage.js) and its Stage 6
# MANUAL line in bin/gate-check.sh.
#
#   tests/wave2/test-demo-coverage.sh [project-tests/e2e/demo-coverage.js]   (defaults to the toolkit copy)
#
# Golden input is CAPTURED (fixtures/demo-coverage/CAPTURE.md): the raw counts and reports of two fork field
# runs (invented demo apps) and the page HTML of six of those pages. D1-D4 re-render the captured counts (no
# browser); D5 counts the captured HTML in Chromium when Playwright resolves, else SKIP; D6 only the http402 licence
# text reads `blocked: … licence session limit`, "Sign in failed." reads reason unknown, a wrong password neither;
# G1-G4 read the gate line.
# Positive control: on master the script and the gate line do not exist.
set -uo pipefail
# No argument: the toolkit's own copy. run-all.sh resolves .sh/.md/.py subjects only, so it runs this with none.
DC="${1:-$(cd "$(dirname "$0")/../.." && pwd)/project-tests/e2e/demo-coverage.js}"
DC="$(cd "$(dirname "$DC")" && pwd)/$(basename "$DC")"
TK="$(cd "$(dirname "$DC")/../.." && pwd)"
FX="$(cd "$(dirname "$0")" && pwd)/fixtures/demo-coverage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/demo-cov.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
command -v node >/dev/null || { echo "node not found"; exit 1; }
render() { node "$DC" --from "$1" --out "$WORK/out.txt" --skip "${2:-$WORK/none.tsv}" >/dev/null 2>&1; echo $?; }

echo "== D1/D2: the captured counts re-render to the captured reports, exit 1 =="
for app in booking-c booking-b; do
  rc="$(render "$FX/$app.json")"
  [ "$rc" = 1 ] && ok "D-$app exit 1 (empty lists)" || bad "D-$app exit $rc, expected 1"
  # The RESULT line's remedy text names where to look; upstream names skills/fixture-seeding.md, the capture the fork's skill.
  diff <(grep -v '^RESULT' "$WORK/out.txt") <(grep -v '^RESULT' "$FX/$app.txt") >/dev/null && ok "D-$app report equals the field run's (all but the RESULT remedy text)" \
    || bad "D-$app report differs: $(diff <(grep -v '^RESULT' "$WORK/out.txt") <(grep -v '^RESULT' "$FX/$app.txt") | head -4 | tr '\n' ' ')"
  grep -q '^RESULT: FAIL — [0-9]* empty list(s): seed them (skills/fixture-seeding.md)' "$WORK/out.txt" && ok "D-$app remedy names the upstream skill" || bad "remedy: $(grep '^RESULT' "$WORK/out.txt")"
done
grep -qx 'empty: cfo1 Approvals (inboxGrid)' "$FX/booking-c.txt" && ok "D1 the capture names the CFO's empty inbox (the judge's P1)" || bad "no 'empty: cfo1 Approvals' line"

echo "== D3: a skip line with a reason allows an empty list; one without a reason is ignored =="
printf 'cfo1\tApprovals\tCFO has no request over 25,000 in this test\ndirector1\tApprovals\n' > "$WORK/skip.tsv"
render "$FX/booking-c.json" "$WORK/skip.tsv" >/dev/null
grep -q '^allowed-empty: cfo1 Approvals (inboxGrid) — CFO has no request' "$WORK/out.txt" && ok "reasoned skip -> allowed-empty" || bad "no allowed-empty line"
grep -q '^empty: cfo1 Approvals' "$WORK/out.txt" && bad "skipped list still reported empty" || ok "skipped list not reported empty"
grep -q '^empty: director1 Approvals' "$WORK/out.txt" && grep -q '^skip line ignored' "$WORK/out.txt" && ok "skip without a reason ignored, said out loud" || bad "reasonless skip honoured or silent"

echo "== D4: roles with items everywhere -> PASS, exit 0; a page not opened -> NOT DONE, exit 1 =="
node -e 'const j=require(process.argv[1]); j.roles=j.roles.filter(r=>["requester1","requester2","requester3"].includes(r.role)); require("fs").writeFileSync(process.argv[2], JSON.stringify(j))' "$FX/booking-c.json" "$WORK/req.json"
rc="$(render "$WORK/req.json")"
[ "$rc" = 0 ] && grep -q '^RESULT: PASS' "$WORK/out.txt" && ok "3 roles with items: PASS, exit 0" || bad "exit $rc: $(tail -1 "$WORK/out.txt")"
cp "$WORK/out.txt" "$WORK/pass.txt"
node -e 'const j=require(process.argv[1]); j.roles[0].pages[1].why="menu: no visible, uncovered menu item"; require("fs").writeFileSync(process.argv[2], JSON.stringify(j))' "$WORK/req.json" "$WORK/nd.json"
rc="$(render "$WORK/nd.json")"
[ "$rc" = 1 ] && grep -q '^NOT DONE: requester1 My requests' "$WORK/out.txt" && ok "NOT DONE, exit 1" || bad "NOT DONE case exit $rc"

echo "== D6: a sign-in the licence refused is blocked: <role> licence session limit, not a wrong password =="
# The refusal texts are the Mendix runtime's own login-page strings (http402, httpdefault, http401); the reason line is
# the shape upstreamLib's login() throws. The role's other fields are the captured run's.
for case in "402|The current license does not allow more users to sign in.|blocked" "560|Sign in failed.|unknown" \
            "401|The username or password you entered is incorrect.|plain"; do
  code="${case%%|*}"; rest="${case#*|}"; msg="${rest%|*}"; want="${rest##*|}"
  MSG="$msg" node -e 'const j=require(process.argv[1]); const r=j.roles[1]; r.signedIn=false; r.pages=[];
    r.why="sign-in as "+r.login+" was refused: "+process.env.MSG; require("fs").writeFileSync(process.argv[2], JSON.stringify(j))' \
    "$WORK/req.json" "$WORK/cap.json"
  rc="$(render "$WORK/cap.json")"
  if [ "$want" = blocked ]; then
    [ "$rc" = 1 ] && grep -q '^NOT DONE: blocked: requester2.* licence session limit — ' "$WORK/out.txt" && ! grep -q '^RESULT: PASS' "$WORK/out.txt" \
      && ok "http $code: 'NOT DONE: blocked: requester2 licence session limit', exit 1" || bad "http $code: exit $rc, $(grep -m1 '^NOT DONE' "$WORK/out.txt")"
  elif [ "$want" = unknown ]; then
    [ "$rc" = 1 ] && grep -q '^NOT DONE: requester2.* (sign-in) — sign-in failed (reason unknown' "$WORK/out.txt" && ! grep -q 'licence session limit' "$WORK/out.txt" \
      && ok "http $code (generic 'Sign in failed.'): reason unknown, not a licence limit" || bad "http $code: exit $rc, $(grep -m1 '^NOT DONE' "$WORK/out.txt")"
  else
    [ "$rc" = 1 ] && grep -q '^NOT DONE: requester2.* (sign-in) — ' "$WORK/out.txt" && ! grep -q 'blocked:\|reason unknown' "$WORK/out.txt" \
      && ok "http $code (wrong password): plain sign-in NOT DONE, not blocked" || bad "http $code: exit $rc, $(grep -m1 '^NOT DONE' "$WORK/out.txt")"
  fi
done
head -1 "$WORK/out.txt" | grep -q ' of 3 roles' && ok "the refused role still counts in the role denominator" || bad "head: $(head -1 "$WORK/out.txt")"

echo "== D5: countLists on the captured page HTML =="
{ node - "$DC" "$FX/html" <<'JS'
const [dc, dir] = process.argv.slice(2);
let pw; try { pw = require(process.env.PLAYWRIGHT_PATH || 'playwright'); } catch (e) { console.log('SKIP'); process.exit(0); }
const { countLists } = require(dc); const fs = require('fs');
const want = { 'booking-c-cfo1-Dashboard': 'recentGrid=0 waitingGrid=0', 'booking-c-cfo1-Approvals': 'inboxGrid=0',
  'booking-c-requester1-Dashboard': 'recentGrid=4', 'booking-c-admin1-Dashboard': '', 'booking-b-desk1-Deskqueue': 'handOutList=0 onLoanList=0',
  'booking-b-employee1-Myloans': 'loanRequestDataGrid=2' };   // the counts the live field runs recorded
(async () => {
  let b; try { b = await pw.chromium.launch(); } catch (e) { console.log('SKIP'); return; }
  const p = await b.newPage();
  for (const [f, w] of Object.entries(want)) {
    await p.setContent('<style>.hide-desktop{display:none}</style>' + fs.readFileSync(dir + '/' + f + '.html', 'utf8'));
    const got = (await p.evaluate(countLists)).map(l => l.name + '=' + l.items).join(' ');
    console.log((got === w ? 'ok ' : 'bad ') + f + ': ' + got + (got === w ? '' : ' (want ' + w + ')'));
  }
  await b.close();
})();
JS
} > "$WORK/d5.txt" 2>&1 || true
if grep -qx SKIP "$WORK/d5.txt"; then echo "  SKIP D5: no Playwright/Chromium here"
else while IFS= read -r l; do case "$l" in ok*) ok "D5 ${l#ok }" ;; bad*) bad "D5 ${l#bad }" ;; *) [ -n "$l" ] && bad "D5 $l" ;; esac; done < "$WORK/d5.txt"; fi

echo "== G1-G4: the Stage 6 MANUAL line (never a verdict) =="
P="$WORK/p"; mkdir -p "$P/docs/progress"; printf '# PROJECT.md\n\nEntry mode: requirements-driven\n' > "$P/PROJECT.md"
gl() { MXTK_NO_FETCH=1 "$TK/bin/gate-check.sh" --no-html "$P" "$1" 2>&1 | grep -E '^Demo coverage' | head -1; }
s6() { MXTK_NO_FETCH=1 "$TK/bin/gate-check.sh" --no-html "$P" 6 2>&1 | grep -E '^Stage 6 \(' | head -1; }
S0="$(s6)"
case "$(gl 6)" in *"MANUAL): not run"*) ok "G1 no report: 'not run', said out loud" ;; *) bad "G1: $(gl 6)" ;; esac
cp "$FX/booking-c.txt" "$P/docs/progress/demo-coverage.txt"
case "$(gl 6)" in *"MANUAL): FAIL"*"13 empty of 33 lists"*"first: empty: approver1"*) ok "G2 captured report: FAIL named in the MANUAL line" ;; *) bad "G2: $(gl 6)" ;; esac
[ "$(s6)" = "$S0" ] && ok "G2 Stage 6 verdict line unchanged by an empty-list report" || bad "Stage 6 changed: $(s6)"
cp "$WORK/pass.txt" "$P/docs/progress/demo-coverage.txt"
case "$(gl 7)" in *"MANUAL): PASS"*) ok "G3 PASS report, also at stage 7" ;; *) bad "G3: $(gl 7)" ;; esac
[ -z "$(gl 3)" ] && ok "G4 not printed at stage 3" || bad "G4 printed at stage 3"

echo ""
echo "test-demo-coverage: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
