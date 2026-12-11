'use strict';
// ============================================================================
// OpenTelemetry assertions for the e2e suite — microflow-level truth
// ----------------------------------------------------------------------------
// The suite could assert UI ("the page rendered") and DB ("the row count
// changed") but nothing in between. These helpers close that: which microflow
// fired, which activity failed, and whether trace internals agree with the DB.
//
// Requires Jaeger on :16686 and OTel enabled in App Settings. Setup and the
// full span vocabulary: docs/handoffs/2026-08-03-otel-microflow-testing.md
//
// ---------------------------------------------------------------------------
// READ THIS BEFORE WRITING AN ASSERTION — two ways these go vacuously green:
//
// 1. EMPTY CAPTURE. `[].every(...)` is `true`, so every assertion passes on
//    zero spans. Always `guard(spans)` first. (Also: navigating to the page you
//    are already on fires nothing — park elsewhere, then navigate back.)
//
// 2. MICROFLOW STATUS IS NOT ACTIVITY STATUS. Verified 2026-08-03 with the C01
//    mock stopped: `ACT_Route_Search` reported otel.status_code=OK while its own
//    CallRest and Import-with-mapping activities were ERROR — the microflow's
//    error handler (SUB_HandleProblemDetails) swallowed it. The UI rendered
//    normally with an empty grid. A microflow-level check is BLIND to this.
//    Use `assertNoErrors`, which walks activity spans too.
// ============================================================================

const JAEGER = process.env.JAEGER_URL || 'http://localhost:16686';
// The service name the Mendix runtime tags its spans with. Derived from the
// project identity in project.config.js (OTEL_SERVICE still overrides) rather
// than hardcoded here — this file is engine and must not name a project.
const SVC = require('./project.config').otelService;
const sleep = ms => new Promise(r => setTimeout(r, ms));

/**
 * Collect every span the service emitted at or after `t0` (ms epoch).
 * Polls, because the exporter batches — spans lag the click by a second or two.
 * Retains `logs`, which is where OTel exception events land in Jaeger.
 *
 * `until(spans)` — keep polling until it returns true (or retries run out), not merely
 * until `min` spans exist. `min: 1` alone stops at the FIRST flushed batch, which is
 * routinely the page's HTTP/xas spans without the microflow spans behind them: a
 * journey step then fails "ordered — actual (none)" over a sequence Jaeger holds a
 * second later (card-disbursement requirements-driven build, 2026-09-26: 2 of 6 trace
 * claims red on one run, green on the same app with the spans verified in Jaeger).
 * A predicate that never holds costs the full retry window and returns what it has,
 * so a genuinely missing microflow still fails — later, never falsely.
 */
// Jaeger answers the NEWEST `limit` traces in the window, and says nothing about the rest. On
// an app with timers and health checks running, 400 traces can be two minutes: measured on the
// card-disbursement requirements-driven build, 2026-09-27, the newest 400 spanned 08:31-08:33
// while t0 was 15 minutes back — 4,608 traces in the window, 24 ERROR spans at 08:21 that a
// one-page capture reported as "0 errors". So page backwards (end = the oldest trace's start
// - 1 µs) while a page comes back full and still starts after t0, dedupe by trace, and cap
// the pages. The result carries `.pages`, and `.truncated` when the cap was hit before t0 —
// a capture that stopped short says so instead of reading as complete. A step's own capture
// (t0 seconds back) is one page, exactly as before.
const PAGE_LIMIT = 400;
const MAX_PAGES = Number(process.env.OTEL_MAX_PAGES) || 25;

// Jaeger 2.x removed the v1 query API (`/api/traces` answers 404) and serves OTLP-shaped JSON at
// `/api/v3/traces` instead. Issue #802: on Jaeger 2.23 every journey with a spans claim read the
// 404 body as `data: []` and reported "zero spans captured, Jaeger down or OTel off" on a healthy
// stack. v1 stays the first call (Jaeger 1.x is untouched); only a 404 falls through to v3, and the
// v3 reply is mapped onto the v1 shape every caller below reads. Any other non-2xx status throws
// naming the status, so it is never mistaken for an empty window.
let apiMode = null;   // 'v3' once a v3 query has answered 2xx; v1 is retried on every call otherwise

const attrVal = v => {
  if (!v || typeof v !== 'object') return v;
  if ('stringValue' in v) return v.stringValue;
  if ('boolValue' in v) return v.boolValue;
  if ('intValue' in v) return Number(v.intValue);
  if ('doubleValue' in v) return Number(v.doubleValue);
  return JSON.stringify(v);
};
const attrTags = a => (a || []).map(x => ({ key: x.key, value: attrVal(x.value) }));
const nanoToUs = n => Number(BigInt(n || 0) / 1000n);
const STATUS = { 1: 'OK', 2: 'ERROR', STATUS_CODE_OK: 'OK', STATUS_CODE_ERROR: 'ERROR' };

/** OTLP/JSON resourceSpans (Jaeger 2.x /api/v3/traces) -> the v1 `[{traceID, spans:[...]}]` shape. */
function v3ToV1(resourceSpans) {
  const traces = new Map();
  for (const rs of resourceSpans || []) for (const ss of rs.scopeSpans || rs.instrumentationLibrarySpans || []) {
    for (const sp of ss.spans || []) {
      const tags = attrTags(sp.attributes);
      const have = k => tags.some(t => t.key === k);
      const st = sp.status && STATUS[sp.status.code];
      if (st && !have('otel.status_code')) tags.push({ key: 'otel.status_code', value: st });
      if (st === 'ERROR' && !have('error')) tags.push({ key: 'error', value: true });
      if (sp.status && sp.status.message && !have('otel.status_description'))
        tags.push({ key: 'otel.status_description', value: sp.status.message });
      const start = nanoToUs(sp.startTimeUnixNano);
      const t = traces.get(sp.traceId) || { traceID: sp.traceId, spans: [] };
      t.spans.push({
        traceID: sp.traceId, spanID: sp.spanId, operationName: sp.name,
        startTime: start, duration: nanoToUs(sp.endTimeUnixNano) - start,
        tags,
        logs: (sp.events || []).map(e => ({ timestamp: nanoToUs(e.timeUnixNano),
          fields: [{ key: 'event', value: e.name }, ...attrTags(e.attributes)] })),
      });
      traces.set(sp.traceId, t);
    }
  }
  return [...traces.values()];
}

// The v3 handler answers one `{"result":{"resourceSpans":[...]}}` document; tolerate a stream of
// them (one JSON object per line) in case a deployment chunks the reply.
function parseV3(text) {
  let docs;
  try { docs = [JSON.parse(text)]; }
  catch (e) { docs = text.split('\n').map(l => l.trim()).filter(Boolean).map(l => JSON.parse(l)); }
  return docs.flatMap(d => (d.result || d).resourceSpans || []);
}

async function queryTraces(startUs, endUs) {
  if (apiMode !== 'v3') {
    const url = `${JAEGER}/api/traces?service=${SVC}&limit=${PAGE_LIMIT}&start=${startUs}&end=${endUs}`;
    const r = await fetch(url);
    if (r.status !== 404) {
      if (r.ok === false) throw Object.assign(new Error(`Jaeger answered HTTP ${r.status} at ${JAEGER}/api/traces`), { code: `HTTP_${r.status}` });
      return (await r.json()).data || [];
    }
  }
  const iso = us => new Date(Math.floor(us / 1000)).toISOString();
  const q = `query.service_name=${encodeURIComponent(SVC)}&query.num_traces=${PAGE_LIMIT}` +
    `&query.start_time_min=${encodeURIComponent(iso(startUs))}&query.start_time_max=${encodeURIComponent(iso(endUs))}`;
  const r = await fetch(`${JAEGER}/api/v3/traces?${q}`);
  if (r.ok === false || r.status === 404)
    throw Object.assign(new Error(`Jaeger answered HTTP ${r.status} at both ${JAEGER}/api/traces (v1) and /api/v3/traces`), { code: `HTTP_${r.status}` });
  apiMode = 'v3';
  return v3ToV1(parseV3(await r.text()));
}

async function fetchSince(t0) {
  const t0Us = Math.floor(t0 * 1000);
  const nowUs = Date.now() * 1000;
  const startUs = Math.min(nowUs - 3600e6, t0Us);   // never narrower than the old lookback=1h
  let endUs = nowUs + 60e6;                          // headroom for clock skew
  const byId = new Map();
  let pages = 0, truncated = false;
  for (;;) {
    const data = await queryTraces(startUs, endUs);
    pages++;
    let oldest = Infinity;
    for (const t of data) {
      if (!byId.has(t.traceID)) byId.set(t.traceID, t);
      for (const s of t.spans) if (s.startTime < oldest) oldest = s.startTime;
    }
    if (data.length < PAGE_LIMIT || !(oldest > t0Us)) break;
    if (pages >= MAX_PAGES) { truncated = true; break; }
    endUs = oldest - 1;
  }
  return { data: [...byId.values()], pages, truncated };
}

async function capture(t0, { min = 1, retries = 8, waitMs = 1500, until = null } = {}) {
  let out = [], lastErr = null;
  for (let i = 0; i < retries; i++) {
    await sleep(waitMs);
    let data = [], pages = 0, truncated = false;
    try {
      ({ data, pages, truncated } = await fetchSince(t0));
    } catch (e) {
      // A flaky query shouldn't kill a run mid-suite; retry. The reason is kept (`.fetchError`)
      // so an empty capture can say HTTP 500 / refused instead of a bare "zero spans".
      lastErr = e.message || String(e.code);
      continue;
    }
    lastErr = null;
    out = [];
    out.pages = pages;
    if (truncated) out.truncated = true;
    for (const t of data) for (const s of t.spans) {
      if (s.startTime / 1000 < t0) continue;
      out.push({
        op: s.operationName,
        // Microseconds since epoch, as Jaeger reports it. Retained (it used to be
        // dropped) because ordering assertions need it: assertFired can only say a
        // microflow ran, which cannot tell a skipped step from a reordered one.
        start: s.startTime,
        dur: s.duration / 1000,
        traceID: s.traceID,
        tags: Object.fromEntries(s.tags.map(x => [x.key, x.value])),
        logs: (s.logs || []).map(l => Object.fromEntries(l.fields.map(f => [f.key, f.value]))),
      });
    }
    if (out.length >= min && (!until || until(out))) break;
  }
  if (lastErr) out.fetchError = lastErr;
  return out;
}

/**
 * Is tracing alive right now? The reference a NEGATIVE-ONLY span claim needs (#150).
 *
 * A step whose whole proof is "X did not run" (Cancel on a reset confirmation) can rightly
 * capture zero spans — and zero spans is also what Jaeger down or OTel off looks like. So
 * an empty step capture proves nothing until something shows the pipeline was delivering:
 *   - `name` given (the step's `spans.liveness`): that microflow or operation is in `spans`
 *     — a span the step is known to produce, e.g. the page's data-source retrieve;
 *   - otherwise: Jaeger answers, and the service emitted at least one span since `since`
 *     (the journey's start, so the navigation into the step counts).
 * Returns { ok, detail }. Never throws: an unreachable Jaeger is `ok: false`.
 */
async function liveness(since, { name = null, spans = [] } = {}) {
  if (name) {
    const hit = spans.some(s => s.tags['mx.microflow.name'] === name || s.op === name);
    return { ok: hit, detail: hit
      ? `liveness span ${name} captured in the step window`
      : `declared liveness span ${name} not captured in the step window (${spans.length} spans)` };
  }
  let data;
  try { ({ data } = await fetchSince(since)); }
  catch (e) { return { ok: false, detail: `Jaeger unreachable at ${JAEGER} (${e.code || e.message})` }; }
  let n = 0;
  const sinceUs = since * 1000;
  for (const t of data) for (const s of t.spans) if (s.startTime >= sinceUs) n++;
  return { ok: n > 0, detail: n > 0
    ? `tracing live: ${n} span(s) from ${SVC} since the journey started`
    : `Jaeger answered, but ${SVC} emitted no span since the journey started — OTel off or exporter down` };
}

// --- shape helpers ---------------------------------------------------------

const microflowSpans = spans => spans.filter(s => s.tags['mx.microflow.name']);
const activitySpans  = spans => spans.filter(s => s.tags['mx.activity.name']);
const microflowNames = spans => [...new Set(microflowSpans(spans).map(s => s.tags['mx.microflow.name']))];

/** Every span whose status is ERROR, at any level. This is the real check. */
const errorSpans = spans => spans.filter(s =>
  s.tags['otel.status_code'] === 'ERROR' || s.tags['error'] === true || s.tags['error'] === 'true');

/**
 * Activity spans carry no `mx.microflow.name`. The owning microflow appears
 * only inside the status description, as:
 *   Error calling REST service
 *     at Sales.ACT_Order_Search (CallRest : 'Call REST (GET)')
 * Returns a one-line human summary per error span.
 */
function describeError(s) {
  const desc = String(s.tags['otel.status_description'] ?? s.logs[0]?.['exception.message'] ?? '');
  const first = desc.split('\n')[0].trim();
  const at = desc.match(/at\s+([\w.]+)\s*\(([^)]*)\)/);
  const where = at ? `${at[1]} (${at[2]})` : s.op;
  return `${first} — ${where}`;
}

// --- assertions ------------------------------------------------------------

/**
 * MUST be asserted before any other OTel assertion in a spec. Without it, an
 * empty capture makes everything below it pass.
 */
function guard(spans, reporter, label = 'spans captured — no vacuous pass') {
  const ok = spans.length > 0;
  reporter(`[GUARD] ${label}`, ok, `${spans.length} spans`);
  return ok;
}

/** A named microflow fired at all. */
function assertFired(spans, name, reporter) {
  const names = microflowNames(spans);
  reporter(`[MF] ${name} fired`, names.includes(name),
    names.length ? names.join(', ') : '(no microflows in capture)');
}

/**
 * Nothing failed anywhere — microflow OR activity. Catches swallowed errors
 * that leave the microflow green. Reports the actual failure text, not a count.
 */
function assertNoErrors(spans, reporter, label = 'no ERROR span at any level') {
  const errs = errorSpans(spans);
  const acts = activitySpans(spans);
  const detail = errs.length
    ? errs.slice(0, 4).map(describeError).join(' | ')
    : `${microflowSpans(spans).length} microflow + ${acts.length} activity spans, all OK`;
  reporter(`[MF] ${label}`, spans.length > 0 && errs.length === 0, detail);
  return errs;
}

/** A microflow that must NOT have run — e.g. no Delete on a read-only nav. */
function assertNotFired(spans, pattern, reporter, label) {
  const hit = microflowNames(spans).filter(n => pattern.test(n));
  reporter(`[MF] NEGATIVE: ${label}`, hit.length === 0, hit.join(', ') || 'none ran');
}

/**
 * Cross-rung: a loop in the trace iterated exactly `expected` times. This is
 * the assertion no UI check can make — the difference between "the chart
 * rendered" and "the chart rendered over the right rows".
 */
function assertLoopCount(spans, expected, reporter, label = 'a loop processed the DB row count') {
  const counts = spans.filter(s => s.tags['mx.microflow.loop.item_count'])
                      .map(s => String(s.tags['mx.microflow.loop.item_count']));
  reporter(`[X] ${label}`, counts.includes(String(expected)),
    `expected=${expected}, loops=[${counts.join(',') || 'none'}]`);
}

/**
 * The named microflows fired IN THIS ORDER. Extra microflows in between are fine
 * — this is a subsequence check, because a real page fires plenty of incidental
 * flows we do not want to enumerate.
 *
 * Why this exists: `assertFired` is existence-only. A golden path where the commit
 * runs before the validation, or where step 3 never ran but step 4 did, satisfies
 * every existence check in the suite. Ordering is the difference between "these
 * microflows exist" and "this journey happened".
 *
 * Ordered by span start time. Where two spans share a start time (batched export
 * granularity), they are treated as concurrent and either order is accepted —
 * asserting on tie-break noise would produce flaky failures, which are worse than
 * a slightly weaker check.
 */
function assertSequence(spans, names, reporter, label = null) {
  const fired = microflowSpans(spans)
    .slice()
    .sort((a, b) => a.start - b.start)
    .map(s => ({ name: s.tags['mx.microflow.name'], start: s.start }));

  let i = 0;
  const matchedAt = [];
  for (const f of fired) {
    if (i < names.length && f.name === names[i]) { matchedAt.push(f.start); i++; }
  }
  let ok = i === names.length;

  // Tie-break tolerance: if the only thing that failed is two spans sharing a
  // start time, accept it. Checked by seeing whether the missing name fired at
  // all at a timestamp equal to one already matched.
  if (!ok && i > 0 && i < names.length) {
    const missing = names[i];
    const tie = fired.some(f => f.name === missing && matchedAt.includes(f.start));
    if (tie && i + 1 === names.length) ok = true;
  }

  const detail = ok
    ? names.join(' → ')
    : `expected ${names.join(' → ')} | actual ${fired.map(f => f.name).join(' → ') || '(none)'}` +
      (i < names.length ? ` | first missing/out-of-order: ${names[i]}` : '');
  reporter(`[MF] ${label || 'ordered: ' + names.join(' → ')}`, spans.length > 0 && ok, detail);
  return ok;
}

module.exports = {
  capture, guard, liveness, v3ToV1,
  microflowSpans, activitySpans, microflowNames, errorSpans, describeError,
  assertFired, assertNoErrors, assertNotFired, assertLoopCount, assertSequence,
  JAEGER, SVC,
};
