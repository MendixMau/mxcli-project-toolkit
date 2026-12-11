#!/usr/bin/env bash
# Usage: bash test-otel-jaeger-v3.sh [path-to-otel.js]
#
# #802: Jaeger 2.x removed the v1 query API; GET /api/traces answers 404, which otel.js read as
# `data: []` and every journey spans claim FAULTed "zero spans captured, Jaeger down or OTel off"
# on a healthy stack. otel.js now falls back to /api/v3/traces on a 404 and maps the OTLP reply
# onto the v1 shape; a non-404 error status throws naming the status; Jaeger 1.x is unchanged.
#
# Fixture provenance (READ THIS): fixtures/otel-capture/jaeger2-v3-traces.json is NOT a live
# capture. No Jaeger 2.x was runnable where this was written (no network route to its release or
# docs). It is a minimal, fictional-name body derived from Jaeger's documented v3 API
# (OTLP/JSON `result.resourceSpans[].scopeSpans[].spans[]`, hex ids, nanosecond strings,
# `status.code` STATUS_CODE_*). Only the v3 -> v1 mapping rests on it; swap in a redacted capture
# from Jaeger 2.x when the reporter or a field run supplies one. The v1 side reuses the REAL
# Jaeger v1.76 capture jaeger-trace-refused-arm.json (see test-otel-capture-until.sh).
# The stub is a real local HTTP server, so fetch, status handling and query strings are real.
set -uo pipefail
SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/otel.js"
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; echo "SCORE: 0/0 — nothing to test"; exit 0; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
V3="$HERE/fixtures/otel-capture/jaeger2-v3-traces.json"
V1="$HERE/fixtures/otel-capture/jaeger-trace-refused-arm.json"
[ -f "$V3" ] && [ -f "$V1" ] || { echo "FAIL — fixture missing"; exit 1; }
E2E="$(cd "$(dirname "$SUT")" && pwd)"
CFG="$E2E/project.config.template.js"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/         got: /'; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/otel-v3.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/e2e"; : > "$WORK/Fixture.mpr"
for f in otel.js config.js; do cp "$E2E/$f" "$WORK/tests/e2e/" 2>/dev/null; done
cp "$CFG" "$WORK/tests/e2e/project.config.js"

IFS= read -r -d '' JS <<'JSEOF' || true
const fs = require('fs'), http = require('http');
const E = process.env;
const v3 = fs.readFileSync(E.V3, 'utf8'), v1 = fs.readFileSync(E.V1, 'utf8');
let mode = 'v2', seen = [];
const srv = http.createServer((q, s) => {
  seen.push(q.url);
  const v1path = q.url.startsWith('/api/traces'), v3path = q.url.startsWith('/api/v3/traces');
  if (mode === 'v1')  { s.setHeader('content-type', 'application/json'); return s.end(v1path ? v1 : '{}'); }
  if (mode === 'v2')  { if (v1path) { s.statusCode = 404; return s.end('404 page not found'); } if (v3path) return s.end(v3); }
  if (mode === '500') { s.statusCode = 500; return s.end('boom'); }
  if (mode === 'both404') { s.statusCode = 404; return s.end('nope'); }
  s.statusCode = 404; s.end();
});
srv.listen(0, '127.0.0.1', async () => {
  process.env.JAEGER_URL = `http://127.0.0.1:${srv.address().port}`;
  const out = (k, v) => console.log(`${k} ${typeof v === 'string' ? v : JSON.stringify(v)}`);
  const fresh = () => { delete require.cache[require.resolve('./otel.js')]; return require('./otel.js'); };
  try {
    let O = fresh();
    mode = 'v1'; seen = [];
    let sp = await O.capture(0, { retries: 1, waitMs: 1 });
    out('V1_COUNT', { n: sp.length, paths: seen.map(u => u.split('?')[0]) });
    mode = 'v2'; seen = []; O = fresh();
    sp = await O.capture(0, { retries: 1, waitMs: 1 });
    out('V3_COUNT', { n: sp.length, paths: seen.map(u => u.split('?')[0]) });
    out('V3_QUERY', decodeURIComponent(seen[1]));
    const mf = sp.find(s => s.tags['mx.microflow.name']);
    out('V3_MF', { op: mf.op, name: O.microflowNames(sp), start: mf.start, dur: mf.dur, loop: mf.tags['mx.microflow.loop.item_count'], status: mf.tags['otel.status_code'] });
    const errs = O.errorSpans(sp);
    out('V3_ERR', { n: errs.length, desc: errs.map(O.describeError), exc: errs[0].logs[0]['exception.message'] });
    const rows = []; O.assertFired(sp, 'Orders.ACT_Order_Save', (n, ok) => rows.push(ok)); out('V3_FIRED', rows);
    out('V3_LIVE', (await O.liveness(0)).ok);
    // second call goes straight to v3 once it has answered
    seen = []; await O.capture(0, { retries: 1, waitMs: 1 }); out('V3_CACHED', seen.map(u => u.split('?')[0]));
    mode = '500'; O = fresh();
    sp = await O.capture(0, { retries: 1, waitMs: 1 });
    out('E500', { n: sp.length, err: sp.fetchError });
    out('E500_LIVE', await O.liveness(0));
    mode = 'both404'; O = fresh();
    sp = await O.capture(0, { retries: 1, waitMs: 1 });
    out('E404', { n: sp.length, err: sp.fetchError });
  } catch (e) { console.log(`ERR ${e.stack}`); }
  srv.close(); srv.closeAllConnections && srv.closeAllConnections();
});
JSEOF
OUT="$(cd "$WORK/tests/e2e" && printf '%s' "$JS" | APP_PORT=1 V3="$V3" V1="$V1" node - 2>&1)"
line() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p"; }
[ -n "$(line E404)" ] || { echo "FAIL — harness did not finish"; printf '%s\n' "$OUT" | tail -12; exit 1; }

echo "== Jaeger 1.x unchanged =="
case "$(line V1_COUNT)" in '{"n":8,"paths":["/api/traces"]}') ok "v1 answers: 8 spans, one request, no v3 call" ;; *) bad "v1 path changed" "$(line V1_COUNT)" ;; esac
echo "== Jaeger 2.x (v1 404, v3 serves OTLP) =="
case "$(line V3_COUNT)" in '{"n":2,"paths":["/api/traces","/api/v3/traces"]}') ok "404 on v1 -> v3 queried, 2 spans read (was 0)" ;; *) bad "v3 fallback missing" "$(line V3_COUNT)" ;; esac
case "$(line V3_QUERY)" in */api/v3/traces\?query.service_name=*\&query.num_traces=400\&query.start_time_min=[0-9]*T*Z\&query.start_time_max=[0-9]*T*Z) ok "v3 query: service_name, num_traces, RFC3339 start_time_min/max" ;; *) bad "v3 query string" "$(line V3_QUERY)" ;; esac
case "$(line V3_MF)" in '{"op":"Microflow Orders.ACT_Order_Save","name":["Orders.ACT_Order_Save"],"start":1767225600000000,"dur":250,"loop":3,"status":"OK"}') ok "span mapped to the v1 shape: op, tags, start in us, duration" ;; *) bad "span mapping" "$(line V3_MF)" ;; esac
case "$(line V3_ERR)" in '{"n":1,"desc":["Error calling REST service — Orders.ACT_Order_Save (CallRest : '"'"'Call REST (GET)"],"exc":"connection refused"}') ok "ERROR status -> errorSpans/describeError work; exception event kept in logs" ;; *) bad "error mapping" "$(line V3_ERR)" ;; esac
[ "$(line V3_FIRED)" = '[true]' ] && ok "assertFired sees the microflow" || bad "assertFired" "$(line V3_FIRED)"
[ "$(line V3_LIVE)" = true ] && ok "liveness() reads the v3 spans" || bad "liveness over v3" "$(line V3_LIVE)"
[ "$(line V3_CACHED)" = '["/api/v3/traces"]' ] && ok "after v3 answers, later calls skip the v1 request" || bad "v3 not remembered" "$(line V3_CACHED)"
echo "== a non-404 failure is named, never 'zero spans' =="
case "$(line E500)" in '{"n":0,"err":"Jaeger answered HTTP 500 at http://127.0.0.1:'*'/api/traces"}') ok "HTTP 500 on v1 -> capture carries fetchError naming 500" ;; *) bad "500 swallowed" "$(line E500)" ;; esac
case "$(line E500_LIVE)" in '{"ok":false,"detail":"Jaeger unreachable'*HTTP_500*) ok "liveness reports the failed query, not silence" ;; *) bad "liveness on 500" "$(line E500_LIVE)" ;; esac
case "$(line E404)" in '{"n":0,"err":"Jaeger answered HTTP 404 at both '*) ok "404 on both APIs -> error names both" ;; *) bad "double 404" "$(line E404)" ;; esac
echo ""; echo "PASS=$PASS FAIL=$FAIL"
echo "SCORE: $PASS/$((PASS+FAIL))"
[ "$FAIL" -eq 0 ]
