#!/usr/bin/env bash
# usage: bash tests/wave2/test-journey-lanes.sh [project-tests/e2e/journey-runner.js]
#
# journey-runner.js --parallel: the lane planner (journey-lanes.js: which journeys may share a wave,
# which go to the serial tail), the go / no-go on the trial seat budget, and — with a real Chromium
# against a stand-in app server (no Mendix) — that --parallel gives the serial run's verdicts from
# tabs of one sign-in, leaves no session behind (also on SIGINT), and that a run WITHOUT the flag
# writes the findings it always wrote and never loads journey-lanes.js. Every journey is invented.
# Part D needs Playwright with a browser; without one it is printed as skipped.

set -uo pipefail

SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/journey-runner.js"
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; echo "SCORE: 0/0"; exit 0; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
E2E="$(cd "$(dirname "$SUT")" && pwd)"
CFG="$E2E/project.config.template.js"; [ -f "$CFG" ] || CFG="$HERE/../../project-tests/e2e/project.config.template.js"
[ -f "$E2E/journey-lanes.js" ] || { echo "FAIL — journey-lanes.js not beside $SUT"; echo "SCORE: 0/1"; exit 1; }

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/journey-lanes.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/e2e" "$WORK/journeys" "$WORK/.mxcli"; : > "$WORK/Fixture.mpr"
for f in journey-runner.js journey-lanes.js helpers.js settle.js otel.js config.js parallel-budget.js page-audit-rules.js; do
  cp "$E2E/$f" "$WORK/tests/e2e/"
done
cp "$SUT" "$WORK/tests/e2e/journey-runner.js"
cp "$CFG" "$WORK/tests/e2e/project.config.js"
cp "$HERE/fixtures/parallel-budget/runtime-licence-trial.txt" "$WORK/.mxcli/runtime.log"   # captured runtime log

# ── A-C: pure decisions ──────────────────────────────────────────────────────
IFS= read -r -d '' JS <<'JSEOF' || true
const L = require('./journey-lanes.js');
const PB = require('./parallel-budget.js');
const out = (k, v) => console.log(`${k} ${JSON.stringify(v)}`);
const nav = [{ do: 'nav', item: 'x' }], click = [{ do: 'click', widget: 'b' }];
const J = (id, extra = {}, actions = nav) => ({ id, steps: [{ name: 's', actions, ...(extra.step || {}) }], ...extra, step: undefined });
const w = (id, ent, extra = {}) => J(id, { writes: [ent], ...extra }, click);
const shape = (p) => ({ waves: p.waves.map((x) => x.map((j) => j.id)), tail: p.tail.map((t) => `${t.journey.id}:${t.reason}`) });
const plan = (js, o) => shape(L.planLanes(js, o));

out('readers', plan([J('a'), J('b'), J('c')]));
out('width', plan([J('a'), J('b'), J('c')], { width: 2 }));
out('chain', plan([J('mk', { leaves: ['open'] }), J('use', { requires: ['open'] }), J('end', { consumes: ['open'] }), J('other')]));
out('requirers', plan([J('r1', { requires: ['open'] }), J('r2', { requires: ['open'] })]).waves);
out('same-entity', plan([w('a', 'M.Order'), w('b', 'M.Order'), w('c', 'M.Invoice')]));
out('creates', plan([J('a', { step: { data: { creates: 'M.Order' } } }, click), J('b', { step: { data: { creates: 'M.order' } } }, click)]).waves);
out('assoc', plan([J('a', { step: { data: { assocMustBeSet: [{ entity: 'M.Line', assoc: 'M.Line_Order', target: 'M.Order' }] } } }, click), w('b', 'M.Line')]).waves);
out('write-read', plan([w('a', 'M.Order'), J('b', { seeds: [{ name: 'x', sql: 'SELECT o.Nr AS n FROM M.Order AS o LIMIT 1' }] })]).waves);
out('read-write', plan([J('b', { outcome: { sql: 'SELECT COUNT(*) AS n FROM M.Order' } }), w('a', 'M.Order')]).waves);
out('literal', plan([w('a', 'M.Order'), J('b', { outcome: { sql: "SELECT COUNT(*) AS n FROM M.Item AS i WHERE i.Note = 'M.Order'" } })]).waves);
out('reset', plan([J('a', { resetsData: true }), J('b'), J('c')]));
out('totals', plan([J('a', { countsTotals: true }), J('b'), J('c')]));
out('tail-dependency', plan([J('a', { resetsData: true, leaves: ['fresh'] }), J('b', { requires: ['fresh'] }), J('c', { consumes: ['fresh'] }), J('d'), J('e')]));
out('spans', plan([J('a', { step: { spans: { ordered: ['M.ACT'] } } }), J('b'), J('c')]).tail);
out('offline', plan([J('a', {}, [{ do: 'offline' }]), J('b', { geolocation: { latitude: 1, longitude: 1 } }), J('c', {}, [{ do: 'wait', label: 'context.setOffline(true)' }])]).tail);
const u = J('u', {}, click);
out('undeclared-vs-writer', plan([u, w('a', 'M.Order')]).waves);
out('undeclared-vs-undeclared', plan([u, J('v', {}, click)]).waves);
out('undeclared-vs-sql', plan([u, J('s', { outcome: { sql: 'SELECT COUNT(*) AS n FROM M.Order' } })]).waves);
out('undeclared-vs-reader', plan([u, J('r')]).waves);
out('declared-none', plan([J('a', { writes: [] }, click), J('b', { writes: [] }, click)]).waves);
out('state-unknown', plan([J('a', { leaves: ['x'] }), J('b', {}, click)]).waves);
out('order-kept', plan([w('a', 'M.A'), w('b', 'M.A'), w('c', 'M.A')]).waves);

out('arg', [L.parseParallelArg([]), L.parseParallelArg(['--parallel']).on, L.parseParallelArg(['--parallel=3']).max, !!L.parseParallelArg(['--parallel=0']).error, !!L.parseParallelArg(['--parallel=x']).error]);
const probes = { ok: true, cores: 8, load1: 0.1, availMB: 8000, swapUsedMB: 0 };
const three = [J('a'), J('b'), J('c')];
const trial = { kind: 'trial', cap: 6, note: 'trial' };
const D = (extra) => { const d = L.decideParallel(three, { PB, probes, licence: trial, sessionsInUse: 0, env: {}, ...extra }); return { n: d.n, reason: d.reason, waves: d.plan && d.plan.waves.length }; };
out('go', D({}));
out('go-max', D({ max: 2 }));
out('go-env', D({ max: 3, env: { MXTK_MAX_PARALLEL: '2' } }));
out('one-seat', D({ sessionsInUse: 4 }));          // 6 - 4 - 1 = 1 seat: tabs cost none extra
out('no-seat', D({ sessionsInUse: 5 }));
out('unread', D({ sessionsInUse: NaN }));
out('control', D({ positiveControl: true }));
out('headed', D({ headed: true }));
out('p1', D({ max: 1 }));
out('nopb', D({ PB: null }));
out('nothing', (() => { const d = L.decideParallel([J('a', { resetsData: true }), J('b')], { PB, probes, licence: trial, sessionsInUse: 0, env: {} }); return { n: d.n, reason: d.reason }; })());

const rows = () => [{ rung: 'ui', name: 'a', verdict: 'PASS', detail: '' }, { rung: 'ui', name: 'b', verdict: 'FAIL', detail: 'x' }];
let r = rows(); out('seat-page', [L.markSeatExhaustion(r, 'Maximum number of sessions exceeded!'), r.map((x) => x.verdict), /PARALLEL: Maximum number of sessions exceeded/.test(r[1].detail)]);
r = rows(); r[1].detail = 'maximum number of sessions exceeded'; out('seat-detail', [L.markSeatExhaustion(r, ''), r[1].verdict]);
r = rows(); out('seat-none', [L.markSeatExhaustion(r, 'Something else'), r[1].verdict]);
// The runner's own wiring of the real budget script: this machine's probes, the captured trial log.
process.env.MXTK_SESSIONS_IN_USE = '5';
const R = require('./journey-runner.js');
const wired = R.planParallel(L, three, null);
out('wired', [wired.n, wired.reason]);
JSEOF
OUT="$(cd "$WORK/tests/e2e" && printf '%s' "$JS" | APP_PORT=1 node - 2>&1)"
get() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p"; }
chk() { [ "$(get "$1")" = "$2" ] && ok "$3" || bad "$3" "$(get "$1")"; }
has() { case "$(get "$1")" in *"$2"*) ok "$3" ;; *) bad "$3" "$(get "$1")" ;; esac; }

echo "A. lane planner"
chk readers '{"waves":[["a","b","c"]],"tail":[]}' "journeys that cannot disturb each other share one wave"
chk width '{"waves":[["a","b"],["c"]],"tail":[]}' "a wave holds at most N"
chk chain '{"waves":[["mk","other"],["use"],["end"]],"tail":[]}' "leaves -> requires -> consumes keeps its order across waves"
chk requirers '[["r1","r2"]]' "two journeys that only require a state run together"
chk same-entity '{"waves":[["a","c"],["b"]],"tail":[]}' "two writers of one entity never share a wave"
chk creates '[["a"],["b"]]' "data.creates is a write target (case-insensitive)"
chk assoc '[["a"],["b"]]' "assocMustBeSet entities are write targets"
chk write-read '[["a"],["b"]]' "a journey reading what an earlier one writes runs after it"
chk read-write '[["b"],["a"]]' "a journey writing what an earlier one reads runs after it"
chk literal '[["a","b"]]' "an entity name inside a SQL string literal is not a read"
chk reset '{"waves":[["b","c"]],"tail":["a:resetsData"]}' "resetsData goes to the serial tail"
chk totals '{"waves":[["b","c"]],"tail":["a:countsTotals"]}' "countsTotals goes to the serial tail"
chk tail-dependency '{"waves":[["d","e"]],"tail":["a:resetsData","b:shares state with serial journey a","c:shares state with serial journey a"]}' "a journey depending on a tail journey follows it into the tail"
chk spans '["a:trace claim (spans)"]' "a trace claim goes to the serial tail (a trace window holds every tab)"
chk offline '["a:offline/online","b:geolocation","c:offline/online"]' "context-wide effects go to the serial tail"
chk undeclared-vs-writer '[["u"],["a"]]' "an undeclared writer never runs beside a writer"
chk undeclared-vs-undeclared '[["u"],["v"]]' "two undeclared writers never run together"
chk undeclared-vs-sql '[["u"],["s"]]' "an undeclared writer never runs beside a journey reading SQL"
chk undeclared-vs-reader '[["u","r"]]' "an undeclared writer may run beside a screen-only reader"
chk declared-none '[["a","b"]]' '"writes": [] declares a clicking journey read-only'
chk state-unknown '[["a"],["b"]]' "a journey that leaves a state and names no entity is an undeclared writer"
chk order-kept '[["a"],["b"],["c"]]' "conflicting journeys keep their declared order"

echo "B. go / no-go"
chk arg '[{"on":false,"max":null},true,3,true,true]' "--parallel[=N] parsing; N must be a positive integer"
has go '"n":3' "trial runtime with free seats: N from parallel-budget.js"
has go-max '"n":2,' "--parallel=2 is a ceiling"
has go-env '"n":2,' "MXTK_MAX_PARALLEL still lowers an explicit N"
has one-seat '"n":3' "one free seat is enough: tabs share the sign-in, the budget counts personas"
has no-seat '"n":1,"reason":"serial: trial runtime' "no free seat: serial, with the reason"
has no-seat '"waves":null' "a serial answer carries no plan"
has unread 'sessions in use unreadable' "unreadable session count: serial"
has control 'serial: --positive-control' "a control run stays serial"
has headed 'serial: HEADED' "a headed run stays serial"
has p1 'serial: --parallel=1' "--parallel=1 is the serial run"
has nopb 'serial: parallel-budget.js not installed' "no budget script: serial"
has nothing 'no two journeys may run together' "nothing to overlap: serial, and says why"

case "$(get wired)" in
  '[1,"serial: trial runtime: 6 sessions - 5 in use'*|'[1,"serial: load '*|'[1,"serial: swap '*|'[1,"serial: no RAM/load probe'*) ok "the runner reads the trial licence from the runtime log and the sessions in use" ;;
  *) bad "planParallel wiring" "$(get wired)" ;; esac
echo "C. seat exhaustion"
chk seat-page '[1,["PASS","INVALID"],true]' "a tab showing the session cap turns non-PASS rows INVALID and says so"
chk seat-detail '[1,"INVALID"]' "the message in a row detail counts too"
chk seat-none '[0,"FAIL"]' "any other page leaves the verdict alone"

# ── D: the real runner against a stand-in app ────────────────────────────────
echo "D. the runner, real browser, stand-in app"
# The budget's probes read this machine; a stand-in keeps the run deterministic on a loaded box.
cat > "$WORK/tests/e2e/parallel-budget.js" <<'EOF'
module.exports = { readProbes: () => ({ ok: true }), parseLicence: () => ({ kind: 'licensed' }),
  decide: (i) => ({ n: Math.min(i.items, 3, Number(i.env.MXTK_MAX_PARALLEL) || 3), reason: 'fixture' }) };
EOF
cat > "$WORK/app.js" <<'EOF'
// Stand-in: a login form, a signed-in page with one button, and the xas logout the runner calls.
// While a file `capped` lies beside it, every page after the first shows the session-cap message.
const http = require('http'); const fs = require('fs'); let served = 0;
const sessions = new Set(); const stats = { logins: 0, open: 0, maxOpen: 0 };
const sid = (q) => (/sid=(\w+)/.exec(q.headers.cookie || '') || [])[1];
http.createServer((q, s) => {
  if (q.url === '/stats') { s.end(JSON.stringify({ ...stats, live: sessions.size })); return; }
  if (q.url === '/login' && q.method === 'POST') {
    const id = 's' + (++stats.logins); sessions.add(id); served = 0;
    s.writeHead(302, { 'set-cookie': `sid=${id}; Path=/`, location: '/' }); s.end(); return;
  }
  if (q.url === '/xas/') { sessions.delete(sid(q)); s.end('{}'); return; }
  s.setHeader('content-type', 'text/html'); s.setHeader('cache-control', 'no-store');   // else Chromium queues same-URL GETs
  if (q.url.startsWith('/login') || !sessions.has(sid(q)))
    return s.end('<form method="post" action="/login"><input type="text" id="usernameInput"><input type="password" id="passwordInput"><button id="loginButton" type="submit">in</button></form>');
  if (q.url === '/' && fs.existsSync(__dirname + '/capped') && ++served > 1) return s.end('<div class="mx-page">Maximum number of sessions exceeded!</div>');
  stats.open++; stats.maxOpen = Math.max(stats.maxOpen, stats.open);
  s.flushHeaders();   // headers first: Chromium holds a second same-URL GET until the first has them
  setTimeout(() => {
    stats.open--;
    s.end(`<div class="mx-page"><div class="mx-name-home">home</div>
<button class="mx-name-go" onclick="setTimeout(()=>document.body.insertAdjacentHTML('beforeend','<div class=mx-name-done>done</div>'),300)">go</button></div>
<script>window.mx={session:{sessionData:{csrftoken:'t'}}};</script>`);
  }, 250);
}).listen(0, '127.0.0.1', function () { console.log(this.address().port); });
EOF
node "$WORK/app.js" > "$WORK/port" & APP=$!
trap 'kill "$APP" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$WORK/port" ] && break; sleep 0.3; done
PORT="$(cat "$WORK/port")"
mk() { printf '{"id":"%s","writes":[],"steps":[{"name":"%s","actions":[{"do":"click","widget":"go"}],"ui":{"ready":".mx-name-done","textPresent":["%s"]}}]}' "$2" "$2" "$3" > "$1/$2.journey.json"; }
mkdir -p "$WORK/journeys" "$WORK/slow" "$WORK/two"
for n in J1 J2 J3; do mk "$WORK/journeys" "$n" done; done; mk "$WORK/journeys" J4 "never there"
printf '{"id":"J5","resetsData":true,"steps":[{"name":"J5","actions":[],"ui":{"ready":".mx-name-home"}}]}' > "$WORK/journeys/J5.journey.json"
for n in S1 S2 S3; do printf '{"id":"%s","writes":[],"steps":[{"name":"w","actions":[{"do":"wait","ms":20000}]}]}' "$n" > "$WORK/slow/$n.journey.json"; done
mk "$WORK/two" J1 done; mk "$WORK/two" J2 done

stat_of() { node -e 'require("http").get(`http://127.0.0.1:${process.argv[1]}/stats`,r=>{let d="";r.on("data",c=>d+=c);r.on("end",()=>console.log(JSON.parse(d)[process.argv[2]]))})' "$PORT" "$1"; }
run() { local dir="$1"; shift; (cd "$WORK" && APP_PORT="$PORT" TEST_USER=demo TEST_PASS=demo APP_PROBE=0 timeout 120 node "$@" tests/e2e/journey-runner.js "$dir"/*.journey.json 2>&1); }
digest() { node -e '
const f = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const want = process.argv[2];
if (want === "verdicts") console.log(f.results.map((r) => `${r.name}=${r.verdict}`).sort().join(";"));
if (want === "keys") console.log(Object.keys(f).join(",") + " | " + [...new Set(f.results.concat(f.walks).flatMap(Object.keys))].sort().join(","));
if (want === "parallel") console.log(JSON.stringify({ n: f.parallel.n, waves: f.parallel.waves.map((w) => w.journeys), tail: f.parallel.tail.journeys.map((t) => t.id), timed: f.parallel.waves.every((w) => w.ms > 0) }));
if (want === "rows") console.log(f.results.map((r) => `${r.name.slice(0, 2)}:${r.wave}/${r.lane}`).filter((x, i, a) => a.indexOf(x) === i).join(" "));
if (want === "lanes") console.log(f.walks.map((w) => `${w.journey}:${w.wave}/${w.lane}`).join(" "));
' "$WORK/tests/e2e/artifacts/journey-findings.json" "$1"; }
# run() takes node options after the journey dir; --parallel is a runner argument, so:
prun() { local dir="$1"; shift; (cd "$WORK" && APP_PORT="$PORT" TEST_USER=demo TEST_PASS=demo APP_PROBE=0 timeout 120 node "$@" tests/e2e/journey-runner.js "$dir"/*.journey.json --parallel 2>&1); }

# The serial run first, with journey-lanes.js NOT on disk: without the flag it must never be needed.
mv "$WORK/tests/e2e/journey-lanes.js" "$WORK/lanes.keep"
SERIAL=""; SRC=0
# Skipped only when no browser can start at all; a runner that fails to walk is a failure.
if ! (cd "$WORK/tests/e2e" && APP_PORT=1 node -e 'const H = require("./helpers.js"); H.launchBrowser().then((x) => x.browser.close()).then(() => process.exit(0), () => process.exit(1))' >/dev/null 2>&1); then
  echo "  skip — no Playwright browser here"
  [ -n "${REQUIRE_BROWSER:-}" ] && bad "a browser was required" ""
else
  SERIAL="$(run journeys)"; SRC=$?
  [ "$SRC" = 1 ] && grep -q 'findings →' <<<"$SERIAL" && ok "serial run without journey-lanes.js on disk: walks, exit 1 for the planted FAIL" || bad "serial run without --parallel" "rc=$SRC"
  SV="$(digest verdicts)"; SK="$(digest keys)"
  case "$SK" in *parallel*|*wave*|*lane*) bad "serial findings carry parallel fields" "$SK" ;;
    'capturedAt,configuredUser,actualUser,usedFallback,baseUrl,device,positiveControl,mutants,results,walks,appDown,appDiedIn,namedControlGaps,partial | '*) ok "serial findings keep their keys (no parallel, wave or lane)" ;;
    *) bad "serial findings shape changed" "$SK" ;; esac
  [ "$(stat_of live)" = 0 ] && ok "serial: no session left" || bad "serial left a session" "$(stat_of live)"
  mv "$WORK/lanes.keep" "$WORK/tests/e2e/journey-lanes.js"

  before="$(stat_of logins)"
  PAR="$(prun journeys)"; PRC=$?
  [ "$PRC" = 1 ] && [ "$(digest verdicts)" = "$SV" ] && ok "--parallel: the serial run's rows and verdicts, same exit" || bad "verdict parity" "rc=$PRC $(digest verdicts) $(tail -5 <<<"$PAR")"
  [ "$(digest parallel)" = '{"n":3,"waves":[["J1","J2","J3"],["J4"]],"tail":["J5"],"timed":true}' ] && ok "findings record N, waves with wall-clock, and the tail" || bad "parallel block" "$(digest parallel)"
  [ "$(digest lanes)" = "J1:1/1 J2:1/2 J3:1/3 J4:2/1 J5:tail/0" ] && ok "each walk names its wave and lane, in declared order" || bad "lanes" "$(digest lanes)"
  [ "$(digest rows)" = "lo:undefined/undefined J1:1/1 J2:1/2 J3:1/3 J4:2/1 J5:tail/0" ] && ok "every journey row names its wave and lane, grouped in declared order" || bad "row tags" "$(digest rows)"
  [ "$(stat_of logins)" = "$((before + 1))" ] && ok "--parallel signs in once for all tabs" || bad "sign-ins" "$(stat_of logins)"
  [ "$(stat_of maxOpen)" -ge 2 ] && ok "tabs really ran at the same time" || bad "no overlap seen" "$(stat_of maxOpen)"
  [ "$(stat_of live)" = 0 ] && ok "--parallel: no session left" || bad "session left" "$(stat_of live)"

  before="$(stat_of logins)"
  (cd "$WORK" && APP_PORT="$PORT" TEST_USER=demo TEST_PASS=demo APP_PROBE=0 exec node tests/e2e/journey-runner.js slow/*.journey.json --parallel > "$WORK/int.log" 2>&1) & RUN=$!
  for _ in $(seq 1 60); do grep -q 'step 1/1' "$WORK/int.log" 2>/dev/null && break; sleep 0.5; done
  sleep 1; kill -INT "$RUN"; wait "$RUN"; IRC=$?
  [ "$IRC" = 2 ] && [ "$(stat_of logins)" = "$((before + 1))" ] && [ "$(stat_of live)" = 0 ] \
    && ok "SIGINT mid-wave: signed out before exit 2" || bad "SIGINT leaked the session" "rc=$IRC live=$(stat_of live) $(tail -3 "$WORK/int.log" | tr '\n' ' ')"

  before="$(stat_of logins)"
  printf 'setTimeout(() => { throw new Error("boom"); }, 5000);\n' > "$WORK/throw.js"
  TOUT="$(prun slow -r "$WORK/throw.js")"; TRC=$?
  [ "$TRC" = 1 ] && [ "$(stat_of logins)" = "$((before + 1))" ] && [ "$(stat_of live)" = 0 ] \
    && ok "an uncaught error mid-wave: signed out before exit 1" || bad "uncaught error leaked the session" "rc=$TRC live=$(stat_of live) $(tail -3 <<<"$TOUT" | tr '\n' ' ')"

  : > "$WORK/capped"
  PAR="$(prun two)"; PRC=$?
  case "$PRC $(digest verdicts)" in '1 '*'J1: precondition=INVALID'*'J2: precondition=INVALID'*) ok "a capped tab: INVALID, not walked" ;; *) bad "capped tab verdicts" "$PRC $(digest verdicts)" ;; esac
  grep -q 'PARALLEL: Maximum number of sessions exceeded' "$WORK/tests/e2e/artifacts/journey-findings.json" \
    && ok "the INVALID row says parallelism ran out of seats" || bad "seat message missing" "$(tail -3 <<<"$PAR")"
  [ "$(stat_of live)" = 0 ] && ok "capped run: no session left" || bad "session left" "$(stat_of live)"
fi

echo; echo "SCORE: $PASS/$((PASS+FAIL))"; [ "$FAIL" -eq 0 ]
