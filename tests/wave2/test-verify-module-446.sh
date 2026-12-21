#!/usr/bin/env bash
# Usage: bash test-verify-module-446.sh [path-to-verify-module.sh]
#
# Fixture for the verify-module.sh instrument faults in #446. Every instrument is a stub in the
# project's own bin/ (the copy _tool() prefers), so a full run takes seconds and needs no app,
# no mxcli and no browser. The page scope is a real page-scope.sh output, captured from a public
# mxcli test model with a page-less module added (fixtures/verify-446/page-scope.json; only the
# machine paths in provenance.commands were replaced).
#
#   V1  a module with 0 pages in the page scope and no journey JSON: journeys is N/A (SKIPPED),
#       not a FAULT
#   V2  a module with pages, no journey JSON, and tests/<module>*.test.sh: the FAULT names the
#       tests that exist in another shape
#   V3  playwright + axe-core not resolvable from tests/e2e: ONE fault row naming the one fix; journeys and
#       monkey are SKIPPED as its dependents; the design audit runs static-only
#   V4  the coverage rung's default budget is 1200 s, not 300 s (by inspection)
#   V5  no watchdog `sleep` outlives the run (they held fd 3, so `| tee` waited up to 30 min)
#   V6  the summary's last row is `verdict` (a run cut short has none)
#   V7  JOURNEY_RUNNER set: its own folder is probed; axe-core alone missing faults only the
#       rendered design audit (journeys and monkey run)
#   V8  the canvas-facts rung (1c, 14-canvas-facts.log) is an INFO row when mf-canvas-facts.py is
#       installed; when it is missing (as with no Python on Git Bash) or exits 2 (a flow it
#       could not decode) the row is still INFO, says NOT MEASURED, and the module verdict is
#       the same as the installed run's -- the rung is never a gate
#   V9  the page-scope rung's budget is VM_TMO_PAGESCOPE (default 900); on timeout the watchdog
#       kills the instrument's forked child too, so nothing writes a scope after the FAULT (#541)
#   V10 the folder form journeys/<Module>/*.journey.json is walked (both files, one run) when
#       journeys/<Module>.journey.json is absent; the single file still wins when both exist (#542)
#   V12 (#659) the real config.js beside the harness with the template placeholder password and
#       TEST_PASS unset: ONE "e2e credentials" FAULT carrying the reason, journeys and monkey
#       SKIPPED, neither started (no login attempted); TEST_PASS set, ALLOW_CONFIG_CREDENTIALS=1,
#       or (#944) both rungs skipped by flag with TEST_PASS set: no credentials row; skipped by flag
#       with the placeholder: the row names only the rendered design audit, which runs static-only.
#       Then the REAL journey-runner aborting in
#       its own preflight (a requiresEnv var unset): a FAULT row whose 5th column is the log path
#       (CAPTURE writes that summary + log as the report-normalize golden, fixtures/verify-659/)
#   V13 (#929, #944) a blank password (DEFAULT_PASS emptied, nothing exported): one credentials FAULT
#       naming TEST_PASS in .env, even with ALLOW_CONFIG_CREDENTIALS=1; journeys + monkey SKIPPED;
#       the design audit runs static-only (no login). ALLOW_NO_LOGIN=1: nothing refused.
set -uo pipefail
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUT="${1:-$TK/project-bin/verify-module.sh}"
[ -f "$SUT" ] || { echo "usage: $0 /path/to/verify-module.sh" >&2; exit 2; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
GOLD="$TK/tests/wave2/fixtures/verify-446/page-scope.json"
SD="$(cd "$(dirname "$SUT")" && pwd)"

PASS=0; FAIL=0
ok()  { echo "  ok   — $1"; PASS=$((PASS + 1)); }
bad() { echo "  FAIL — $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/         /'; FAIL=$((FAIL + 1)); }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vm446.XXXXXX")"; WORK="$(cd "$WORK" && pwd -P)"; trap 'rm -rf "$WORK"' EXIT
P="$WORK/proj"
mkdir -p "$P/bin" "$P/app" "$P/tests/e2e" "$P/journeys" "$WORK/stub"
: > "$P/app/App.mpr"; printf '# PROJECT\n' > "$P/PROJECT.md"
cp "$SD/_common.sh" "$SUT" "$P/bin/"
printf '#!/usr/bin/env bash\necho "App serving on http://localhost:8080"\nexit 0\n' > "$P/bin/test-stack-up.sh"
for s in conformance-check.sh graph-sweep.sh coverage-preflight.sh review-module.sh; do
  printf '#!/usr/bin/env bash\necho "stub %s: clean"\nexit 0\n' "$s" > "$P/bin/$s"
done
printf '#!/usr/bin/env bash\nmkdir -p "$PROJECT_ROOT/.claude/loop" && cp "%s" "$PROJECT_ROOT/.claude/loop/page-scope.json"\n' "$GOLD" > "$P/bin/page-scope.sh"
chmod +x "$P"/bin/*.sh
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/stub/cov.sh"; chmod +x "$WORK/stub/cov.sh"
for j in journey-runner monkey design-audit; do printf 'console.log("stub %s", process.argv.slice(2).join(" "));\n' "$j" > "$P/tests/e2e/$j.js"; done
printf 'const fs=require("fs");fs.mkdirSync("docs",{recursive:true});fs.writeFileSync("docs/report.json","{}");\n' > "$WORK/stub/norm.js"
printf 'const fs=require("fs");fs.mkdirSync("docs/verification",{recursive:true});fs.writeFileSync("docs/verification/report.html","<p>");\n' > "$WORK/stub/rend.js"
fake_mod() {  # $1 node_modules dir, $2 package name: a resolvable stand-in package
  mkdir -p "$1/$2"; printf '{"name":"%s","main":"index.js"}\n' "$2" > "$1/$2/package.json"
  printf 'module.exports = {};\n' > "$1/$2/index.js"
}
fake_mod "$P/node_modules" playwright; fake_mod "$P/node_modules" axe-core
# The canvas-facts rung runs the instrument with python3 -I: a stub that prints its summary line.
printf 'print("# facts: 0 flows, OVERLAP 0")\n' > "$P/bin/mf-canvas-facts.py"; chmod +x "$P/bin/mf-canvas-facts.py"

# Sleeping processes left behind with their cwd in the project (Linux /proc only; else "skip").
leftover() {
  [ -d /proc/self ] || { echo skip; return; }
  local n=0 p
  for p in /proc/[0-9]*; do
    [ "$(readlink "$p/cwd" 2>/dev/null)" = "$P" ] && [ "$(cat "$p/comm" 2>/dev/null)" = sleep ] && n=$((n+1))
  done
  echo "$n"
}
reap() {  # a run on the old subject leaves watchdog sleeps behind: end them, never anyone else's
  [ -d /proc/self ] || return 0
  local p; for p in /proc/[0-9]*; do
    [ "$(readlink "$p/cwd" 2>/dev/null)" = "$P" ] && [ "$(cat "$p/comm" 2>/dev/null)" = sleep ] && kill "${p#/proc/}" 2>/dev/null
  done; return 0
}
trap 'reap; rm -rf "$WORK"' EXIT

vm() {  # $1 module [flags] -> out, rc, sum. Output goes to a file: on the pre-#446 subject a $(...) here
        # waited for the orphaned watchdog sleeps, up to 30 minutes.
  ( cd "$P" && PROJECT_ROOT="$P" COVERAGE_CHECK="$WORK/stub/cov.sh" REPORT_NORMALIZE_JS="$WORK/stub/norm.js" \
    REPORT_RENDER_JS="$WORK/stub/rend.js" bash "$P/bin/verify-module.sh" "$@" ) > "$WORK/out" 2>&1; rc=$?
  out="$(cat "$WORK/out")"
  sum="$(cat "$P/.claude/loop/verify/$1/summary.tsv" 2>/dev/null)"
}
row() { printf '%s\n' "$sum" | awk -F'\t' -v n="$1" '$1 ~ n { print $2 "\t" $5 }'; }

vm Svc
left="$(leftover)"
case "$left" in
  skip) echo "  skip — V5: no /proc on this platform" ;;
  0)    ok "V5: no watchdog sleep outlives the run (a pipe on its output closes with the verdict)" ;;
  *)    bad "V5: $left watchdog sleep(s) still running after the run, holding its output open" ;;
esac
reap
last="$(printf '%s\n' "$sum" | tail -1 | cut -f1-2)"
[ "$last" = "verdict	CLEAN" ] && ok "V6: the summary's last row is the run's verdict (verdict CLEAN)" \
  || bad "V6: last summary row is not the verdict" "$last"
{ row '^journeys$' | grep -q '^SKIPPED	(N/A: Svc has 0 pages' && ! printf '%s' "$sum" | grep -q '^journeys	FAULT'; } \
  && ok "V1: page-less module, journeys N/A (SKIPPED), not FAULT (rc $rc)" || bad "V1: journeys row" "$(row '^journeys')"

printf '#!/usr/bin/env bash\n# playwright-cli checks\n' > "$P/tests/myfirstmodule.test.sh"
vm MyFirstModule
{ row '^journeys$' | grep -q '^FAULT' && printf '%s' "$out" | grep -q 'another shape.*tests/myfirstmodule.test.sh'; } \
  && ok "V2: no journey JSON, the FAULT names tests/myfirstmodule.test.sh (another shape)" \
  || bad "V2: other-shape tests not named" "$(printf '%s\n' "$out" | grep -A2 'journeys')"

printf '{"name":"golden"}\n' > "$P/journeys/MyFirstModule.journey.json"
rm -rf "$P/node_modules"
vm MyFirstModule
pw="$(printf '%s\n' "$sum" | grep -c '^e2e harness dependency')"
{ [ "$pw" = 1 ] && row '^e2e harness dependency' | grep -q '^FAULT	(not installed: playwright axe-core)' \
    && printf '%s' "$out" | grep -q 'npm install playwright' \
    && row '^journeys$' | grep -q '^SKIPPED	(not run: needs playwright' && row '^monkey$' | grep -q '^SKIPPED	(not run: needs playwright' \
    && printf '%s' "$sum" | grep -q '^design audit.*static-only'; } \
  && ok "V3: one dependency FAULT (playwright, axe-core) with the fix; journeys + monkey SKIPPED; design audit static-only" \
  || bad "V3: playwright rows=$pw" "$sum"

# V7: JOURNEY_RUNNER elsewhere, playwright beside it, axe-core nowhere: only the rendered audit is
# owed, journeys and monkey run.
mkdir -p "$WORK/alt"; cp "$P/tests/e2e/journey-runner.js" "$WORK/alt/"; fake_mod "$WORK/alt/node_modules" playwright
JOURNEY_RUNNER="$WORK/alt/journey-runner.js" vm MyFirstModule
{ row '^e2e harness dependency' | grep -q '^FAULT	(not installed: axe-core)' && row '^journeys [(]UI' | grep -q '^PASS' \
    && row '^monkey' | grep -q '^INFO' && printf '%s' "$sum" | grep -q '^design audit.*static-only'; } \
  && ok "V7: JOURNEY_RUNNER's own folder is probed; axe-core missing faults the rendered audit only" \
  || bad "V7: JOURNEY_RUNNER / axe-core probe" "$sum"

# V8: the canvas-facts rung, installed and then missing.
vm MyFirstModule
{ row '^canvas facts' | grep -q '^INFO	.claude/loop/verify/MyFirstModule/14-canvas-facts.log$' \
    && grep -q '^# facts: 0 flows' "$P/.claude/loop/verify/MyFirstModule/14-canvas-facts.log"; } \
  && ok "V8: mf-canvas-facts installed: an INFO row, log 14-canvas-facts.log" || bad "V8: canvas facts row" "$(row '^canvas facts')"
_v8_verdict="$(row '^verdict')"; _v8_rc=$rc
mv "$P/bin/mf-canvas-facts.py" "$WORK/stub/mf-canvas-facts.py"
vm MyFirstModule
{ row '^canvas facts' | grep -q '^INFO	(NOT MEASURED: ' && printf '%s' "$out" | grep -q 'bin/sync-project.sh to install the scripts' \
    && [ "$(row '^verdict')" = "$_v8_verdict" ] && [ "$rc" = "$_v8_rc" ]; } \
  && ok "V8: mf-canvas-facts not installed: INFO NOT MEASURED row, verdict and exit unchanged" \
  || bad "V8: missing instrument must not gate" "$(row '^canvas facts') / $(row '^verdict') rc=$rc (was $_v8_verdict rc=$_v8_rc)"
printf 'import sys\nprint("cannot decode flow")\nsys.exit(2)\n' > "$P/bin/mf-canvas-facts.py"; chmod +x "$P/bin/mf-canvas-facts.py"
vm MyFirstModule
{ row '^canvas facts' | grep -q '^INFO	' && grep -q 'NOT MEASURED (exit 2)' "$P/.claude/loop/verify/MyFirstModule/14-canvas-facts.log" \
    && [ "$(row '^verdict')" = "$_v8_verdict" ] && [ "$rc" = "$_v8_rc" ]; } \
  && ok "V8: mf-canvas-facts exit 2 (undecodable flow): INFO row, verdict and exit unchanged" \
  || bad "V8: undecodable flow must not gate" "$(row '^canvas facts') / $(row '^verdict') rc=$rc (was $_v8_verdict rc=$_v8_rc)"
mv "$WORK/stub/mf-canvas-facts.py" "$P/bin/mf-canvas-facts.py"

# V9: a page-scope.sh whose work runs in a forked child (as the real one's Python heredoc does)
# and outlives a 1 s budget. Before #541 the child survived the watchdog and wrote late.
cp "$P/bin/page-scope.sh" "$WORK/stub/page-scope.sh.keep"
printf '#!/usr/bin/env bash\n( sleep 4; mkdir -p "$PROJECT_ROOT/.claude/loop"; echo late > "$PROJECT_ROOT/.claude/loop/late-scope" ) &\nwait\n' > "$P/bin/page-scope.sh"
chmod +x "$P/bin/page-scope.sh"; rm -f "$P/.claude/loop/late-scope"
VM_TMO_PAGESCOPE=1 vm MyFirstModule
sleep 5
{ row '^page scope' | grep -q '^FAULT' && [ ! -e "$P/.claude/loop/late-scope" ]; } \
  && ok "V9: page-scope timeout (VM_TMO_PAGESCOPE=1) is a FAULT and its forked child is killed with it" \
  || bad "V9: orphaned page-scope child" "$(row '^page scope') / late-scope: $(cat "$P/.claude/loop/late-scope" 2>/dev/null || echo absent)"
reap
cp "$WORK/stub/page-scope.sh.keep" "$P/bin/page-scope.sh"; chmod +x "$P/bin/page-scope.sh"
grep -q 'VM_TMO_PAGESCOPE:-900' "$SUT" && ok "V9: page-scope default budget is 900 s" || bad "V9: page-scope budget not VM_TMO_PAGESCOPE:-900"

# V10: folder form, then both forms.
fake_mod "$P/node_modules" playwright; fake_mod "$P/node_modules" axe-core
rm -f "$P/journeys/MyFirstModule.journey.json"; mkdir -p "$P/journeys/MyFirstModule/controls"
printf '{"id":"J-01"}\n' > "$P/journeys/MyFirstModule/J-01.journey.json"
printf '{"id":"J-02"}\n' > "$P/journeys/MyFirstModule/J-02.journey.json"
printf '{}\n' > "$P/journeys/MyFirstModule/controls/J-01.control.json"
vm MyFirstModule
_jl="$P/.claude/loop/verify/MyFirstModule/20-journeys.log"
{ row '^journeys [(]UI' | grep -q '^PASS' && grep -q 'J-01.journey.json' "$_jl" && grep -q 'J-02.journey.json' "$_jl" \
    && ! grep -q 'control.json' "$_jl" && ! printf '%s' "$sum" | grep -q '^journeys	FAULT'; } \
  && ok "V10: journeys/<Module>/*.journey.json walked (2 files, one run), controls/ not passed as journeys" \
  || bad "V10: folder form" "$(row '^journeys') / $(cat "$_jl" 2>/dev/null)"
printf '{"name":"golden"}\n' > "$P/journeys/MyFirstModule.journey.json"
vm MyFirstModule
{ grep -q 'journeys/MyFirstModule.journey.json' "$_jl" && ! grep -q 'J-01.journey.json' "$_jl"; } \
  && ok "V10: the single file still wins when both forms exist" || bad "V10: precedence" "$(cat "$_jl" 2>/dev/null)"
rm -rf "$P/journeys/MyFirstModule"

# V11 (#567): the harness-scan rung. A hand-written script that signs in and never signs out is
# named in an INFO row's log; the module verdict and exit stay what they were. Skipped on a
# subject that predates the rung.
if grep -q 'harness-scan.sh' "$SUT" && [ -f "$SD/harness-scan.sh" ]; then
  # Earlier cases (V10) change the stubs, so take this case's own reference verdict first.
  vm MyFirstModule; _v8_verdict="$(row '^verdict')"; _v8_rc="$rc"
  mkdir -p "$P/tests/acceptance"
  printf "await page.goto(base + '/login.html');\nawait page.fill('#usernameInput', u);\n" > "$P/tests/acceptance/hand.js"
  cp "$SD/harness-scan.sh" "$P/bin/"; chmod +x "$P/bin/harness-scan.sh"
  vm MyFirstModule
  { row '^harness scan' | grep -q '^INFO	.claude/loop/verify/MyFirstModule/15-harness-scan.log$' \
      && grep -q '^no-sign-out	tests/acceptance/hand.js' "$P/.claude/loop/verify/MyFirstModule/15-harness-scan.log" \
      && [ "$(row '^verdict')" = "$_v8_verdict" ] && [ "$rc" = "$_v8_rc" ]; } \
    && ok "V11: harness scan names tests/acceptance/hand.js (no sign-out); INFO row, verdict and exit unchanged" \
    || bad "V11: harness scan row" "$(row '^harness scan') / $(row '^verdict') rc=$rc (was $_v8_verdict rc=$_v8_rc)"
  rm -f "$P/bin/harness-scan.sh" "$P/tests/acceptance/hand.js"
  MXTK_ROOT=/nonexistent vm MyFirstModule
  { row '^harness scan' | grep -q '^INFO	(NOT MEASURED: ' && [ "$(row '^verdict')" = "$_v8_verdict" ]; } \
    && ok "V11: harness-scan.sh not installed: INFO NOT MEASURED row, verdict unchanged" \
    || bad "V11: missing harness scan must not gate" "$(row '^harness scan') / $(row '^verdict')"
fi

# V12 (#659): credentials probed once, before the runtime block.
E2ESRC="$TK/project-tests/e2e"
if [ -f "$E2ESRC/config.js" ] && [ -f "$E2ESRC/project.config.template.js" ]; then
  fake_mod "$P/node_modules" playwright; fake_mod "$P/node_modules" axe-core
  cp "$E2ESRC/config.js" "$P/tests/e2e/"; cp "$E2ESRC/project.config.template.js" "$P/tests/e2e/project.config.js"
  # vm passes PROJECT_ROOT=$P and the model is under app/ (two-tree): config.js finds it by MPR_FILE.
  export MPR_FILE=app/App.mpr
  _vl="$P/.claude/loop/verify/MyFirstModule"
  rm -f "$_vl/20-journeys.log" "$_vl/30-monkey.log"
  TEST_PASS= APP_PASS= ALLOW_CONFIG_CREDENTIALS= vm MyFirstModule
  _cr="$(printf '%s\n' "$sum" | grep -c '^e2e credentials')"
  { [ "$_cr" = 1 ] && row '^e2e credentials' | grep -q '^FAULT	(credentials: TEST_PASS unset, template placeholder password)$' \
      && printf '%s' "$out" | grep -q 'SETUP  credentials: TEST_PASS is unset' \
      && row '^journeys$' | grep -q '^SKIPPED	(not run: credentials' && row '^monkey$' | grep -q '^SKIPPED	(not run: credentials' \
      && [ ! -e "$_vl/20-journeys.log" ] && [ ! -e "$_vl/30-monkey.log" ]; } \
    && ok "V12: placeholder password, TEST_PASS unset: one credentials FAULT with its reason; journeys + monkey SKIPPED, never started" \
    || bad "V12: credentials rows=$_cr" "$sum"
  [ -n "${CAPTURE:-}" ] && cp "$_vl/summary.tsv" "$CAPTURE/credentials.summary.tsv"
  # An older hand-edited config.js (pre-#329: no passSource) with a real password and TEST_PASS
  # unset must not be refused here; its instruments' own preflights decide.
  cp "$P/tests/e2e/config.js" "$WORK/stub/config.js.keep"
  node -e 'const f=process.argv[1],fs=require("fs");let s=fs.readFileSync(f,"utf8");
    s=s.replace(/^\s*passSource: passwordSource\(\),\n/m,"");fs.writeFileSync(f,s)' "$P/tests/e2e/config.js"
  sed -i.bak "s/^const DEFAULT_PASS = .*/const DEFAULT_PASS = 'RealDemoPw-1';/" "$P/tests/e2e/project.config.js"
  _np="$(cd "$P" && PROJECT_ROOT="$P" ALLOW_UNVERIFIED_APP=1 TEST_PASS= APP_PASS= node -e 'const c=require(process.argv[1]).cfg; console.log(String(c.passSource)+"|"+c.pass)' "$P/tests/e2e/config.js" 2>&1 | tail -1)"
  TEST_PASS= APP_PASS= ALLOW_CONFIG_CREDENTIALS= vm MyFirstModule
  { [ "$_np" = "undefined|RealDemoPw-1" ] && ! printf '%s' "$sum" | grep -q '^e2e credentials' \
      && row '^journeys [(]UI' | grep -q '^PASS' && row '^monkey' | grep -q '^INFO'; } \
    && ok "V12: old config.js without passSource + real password, TEST_PASS unset: no credentials FAULT" \
    || bad "V12: false credentials FAULT on an old config.js (probe: $_np)" "$sum"
  cp "$WORK/stub/config.js.keep" "$P/tests/e2e/config.js"; mv "$P/tests/e2e/project.config.js.bak" "$P/tests/e2e/project.config.js"
  TEST_PASS=x vm MyFirstModule
  { ! printf '%s' "$sum" | grep -q '^e2e credentials' && row '^journeys [(]UI' | grep -q '^PASS' && row '^monkey' | grep -q '^INFO'; } \
    && ok "V12: TEST_PASS set: no credentials row, journeys and monkey run" || bad "V12: TEST_PASS set" "$sum"
  TEST_PASS= APP_PASS= ALLOW_CONFIG_CREDENTIALS=1 vm MyFirstModule
  ! printf '%s' "$sum" | grep -q '^e2e credentials' && ok "V12: ALLOW_CONFIG_CREDENTIALS=1 overrides" || bad "V12: override ignored" "$sum"
  TEST_PASS= APP_PASS= ALLOW_CONFIG_CREDENTIALS= vm MyFirstModule --skip-journeys --skip-monkey
  # #944: the rendered design audit signs in too, so with journeys and monkey skipped the
  # placeholder is still refused — for the design audit alone, which then runs static-only.
  { row '^e2e credentials' | grep -q '^FAULT	(credentials: TEST_PASS unset, template placeholder password)$' \
      && printf '%s' "$out" | grep -q 'Not run because of it: the rendered design audit\.' \
      && printf '%s' "$sum" | grep -q '^design audit.*static-only'; } \
    && ok "V12: both login rungs skipped by flag: the credentials row names only the rendered design audit, which runs static-only (#944)" \
    || bad "V12: design audit signed in with the placeholder" "$sum"
  TEST_PASS=x vm MyFirstModule --skip-journeys --skip-monkey
  ! printf '%s' "$sum" | grep -q '^e2e credentials' && ok "V12: both login rungs skipped, TEST_PASS set: no credentials row" || bad "V12: credentials row with a usable password" "$sum"
  # V13 (#929, #944): a BLANK password — a project credentials() that fails closed to '' when its
  # persona variables are not exported (here: DEFAULT_PASS emptied, nothing exported). On master it
  # read passSource 'project.config.js', nothing refused it, and journeys, monkey and the rendered
  # design audit each submitted a blank login.
  cp "$P/tests/e2e/project.config.js" "$WORK/stub/project.config.js.keep"
  sed "s/^const DEFAULT_PASS = .*/const DEFAULT_PASS = '';/" "$WORK/stub/project.config.js.keep" > "$P/tests/e2e/project.config.js"
  rm -f "$_vl/20-journeys.log" "$_vl/30-monkey.log" "$_vl/40-design-audit.log"
  TEST_PASS= APP_PASS= DEMO_PASSWORD= ALLOW_CONFIG_CREDENTIALS=1 ALLOW_NO_LOGIN= vm MyFirstModule
  { [ "$(printf '%s\n' "$sum" | grep -c '^e2e credentials')" = 1 ] \
      && row '^e2e credentials' | grep -q '^FAULT	(not run: persona credentials not set (blank password for "demo_test_user"))$' \
      && printf '%s' "$out" | grep -q 'Fix: set TEST_USER / TEST_PASS in git-ignored .env' \
      && row '^journeys$' | grep -q '^SKIPPED	(not run: credentials' && row '^monkey$' | grep -q '^SKIPPED	(not run: credentials' \
      && [ ! -e "$_vl/20-journeys.log" ] && [ ! -e "$_vl/30-monkey.log" ] \
      && grep -q 'stub design-audit --static-only' "$_vl/40-design-audit.log"; } \
    && ok "V13: blank password (even with ALLOW_CONFIG_CREDENTIALS=1): one credentials FAULT naming TEST_PASS in .env; journeys + monkey SKIPPED; design audit static-only, no login" \
    || bad "V13: blank password not refused" "$sum / $(cat "$_vl/40-design-audit.log" 2>/dev/null)"
  TEST_PASS= APP_PASS= DEMO_PASSWORD= ALLOW_NO_LOGIN=1 vm MyFirstModule
  { ! printf '%s' "$sum" | grep -q '^e2e credentials' && row '^journeys [(]UI' | grep -q '^PASS' && row '^monkey' | grep -q '^INFO' \
      && ! printf '%s' "$sum" | grep -q '^design audit.*static-only'; } \
    && ok "V13: ALLOW_NO_LOGIN=1 (app opens already signed in, #886): blank credentials not refused, everything runs" \
    || bad "V13: ALLOW_NO_LOGIN app newly refused" "$sum"
  cp "$WORK/stub/project.config.js.keep" "$P/tests/e2e/project.config.js"
  # The real runner's own preflight abort: its FAULT row's 5th column is the log path, and the
  # reason is only in the log (report-normalize reads it from there).
  cp "$P/tests/e2e/journey-runner.js" "$WORK/stub/journey-runner.js.stub"
  cp "$E2ESRC/journey-runner.js" "$E2ESRC/helpers.js" "$E2ESRC/settle.js" "$E2ESRC/otel.js" "$P/tests/e2e/"
  printf '{"id":"J-01","persona":"demo_user","steps":[{"name":"s"}],"requiresEnv":["MXTK_FIXTURE_UNSET_VAR"]}\n' > "$P/journeys/MyFirstModule.journey.json"
  TEST_PASS=x APP_PORT=1 MXTK_FIXTURE_UNSET_VAR= vm MyFirstModule --quick
  { row '^journeys [(]UI' | grep -q '^FAULT	.claude/loop/verify/MyFirstModule/20-journeys.log$' \
      && grep -q '^  SETUP  env: missing MXTK_FIXTURE_UNSET_VAR' "$_vl/20-journeys.log"; } \
    && ok "V12: the real runner's preflight abort is a FAULT row whose reason is only in its log (golden for report-normalize)" \
    || bad "V12: real runner abort" "$(row '^journeys') / $(tail -5 "$_vl/20-journeys.log" 2>/dev/null)"
  if [ -n "${CAPTURE:-}" ]; then
    cp "$_vl/summary.tsv" "$CAPTURE/runner-setup.summary.tsv"; cp "$_vl/20-journeys.log" "$CAPTURE/20-journeys.log.txt"
  fi
  cp "$WORK/stub/journey-runner.js.stub" "$P/tests/e2e/journey-runner.js"
  rm -f "$P/tests/e2e/config.js" "$P/tests/e2e/project.config.js" "$P/tests/e2e/helpers.js" "$P/tests/e2e/settle.js" "$P/tests/e2e/otel.js"
  printf '{"name":"golden"}\n' > "$P/journeys/MyFirstModule.journey.json"
  unset MPR_FILE
fi

# Golden summaries for test-progress-harness-verify.sh, written by this subject (CAPTURE=<dir>).
if [ -n "${CAPTURE:-}" ]; then
  fake_mod "$P/node_modules" playwright; fake_mod "$P/node_modules" axe-core
  vm MyFirstModule; cp "$P/.claude/loop/verify/MyFirstModule/summary.tsv" "$CAPTURE/clean.summary.tsv"
  vm MyFirstModule --skip-journeys; cp "$P/.claude/loop/verify/MyFirstModule/summary.tsv" "$CAPTURE/skip-journeys.summary.tsv"
  printf '#!/usr/bin/env bash\necho "stub: 1 STALE row"\nexit 1\n' > "$P/bin/conformance-check.sh"
  vm MyFirstModule; cp "$P/.claude/loop/verify/MyFirstModule/summary.tsv" "$CAPTURE/finding.summary.tsv"
  # Golden for test-obligation-verdicts.sh (field regression run 2026-11-17): a run whose positive
  # control did not prove every rung. The real runner exits 1 then (control verdict: FAIL — see
  # test-journey-control-exit.sh); the stub does the same, so verify-module.sh's own _report_result
  # writes the row. Also --quick, which skips the control rung entirely (no control row at all).
  printf '#!/usr/bin/env bash\necho "stub conformance-check.sh: clean"\nexit 0\n' > "$P/bin/conformance-check.sh"
  cp "$P/tests/e2e/journey-runner.js" "$WORK/stub/journey-runner.js.keep"
  printf 'console.log("control verdict: FAIL");process.exit(process.argv.includes("--positive-control")?1:0);\n' > "$P/tests/e2e/journey-runner.js"
  vm MyFirstModule; cp "$P/.claude/loop/verify/MyFirstModule/summary.tsv" "$CAPTURE/control-fail.summary.tsv"
  vm MyFirstModule --quick; cp "$P/.claude/loop/verify/MyFirstModule/summary.tsv" "$CAPTURE/quick.summary.tsv"
  cp "$WORK/stub/journey-runner.js.keep" "$P/tests/e2e/journey-runner.js"
fi

grep -q 'VM_TMO_COVERAGE:-1200' "$SUT" && ! grep -q 'VM_TMO_COVERAGE:-300' "$SUT" \
  && ok "V4: coverage rung default budget is 1200 s" || bad "V4: coverage budget still 300 s"

echo ""
echo "SCORE: $PASS/$((PASS + FAIL))"
[ "$FAIL" -eq 0 ]
