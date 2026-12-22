'use strict';
// ============================================================================
// journey-lanes.js — which journeys may run at the same time? (journey-runner --parallel)
// ----------------------------------------------------------------------------
// Pure: parsed journeys in, ordered waves plus a serial tail out. No browser, no app, no I/O.
// Journeys of a wave run as tabs of one signed-in context against ONE app, so anything one
// journey can see of another's work has to keep them apart. On any doubt: apart.
//
// Read from what journeys already declare:
//   requires / leaves / consumes   a shared token (other than requires+requires) conflicts
//   resetsData                     serial tail
//   data.creates, data.assocMustBeSet[].entity   the entities a journey writes
//   seeds / data / outcome SQL     the entities a journey reads
// Two optional fields, never required:
//   "writes": ["Module.Entity"]    more entities it writes; [] = it writes nothing
//   "countsTotals": true           it asserts totals (screen or OQL): serial tail
// A journey that clicks or types (or declares leaves/consumes) and names no write target is an
// UNDECLARED writer: it never shares a wave with another writer or with any journey that reads SQL.
//
// Also serial, because a tab cannot isolate them: a `spans` claim (a trace window holds every
// tab's microflows, so another journey could satisfy or break the claim), offline/online and
// geolocation (both belong to the whole browser context).
//
// DATA RESET (not built): a database reset before each run belongs in journey-runner.js, before
// the first wave — nothing here assumes fresh data beyond what `requires` says.
// ============================================================================

const READ_ONLY_VERBS = new Set(['nav', 'wait', 'back', 'dismissModal']);
const SEAT_MESSAGE = /maximum number of sessions exceeded/i;

const list = (v) => (Array.isArray(v) ? v : []);
const actionsOf = (j) => [].concat(...list(j.steps).map((s) => list(s && s.actions)));
const lower = (s) => String(s).toLowerCase();

// Module.Name tokens outside string literals. It also picks up alias.attribute pairs and
// association names; those match no write set, which only holds entity names.
function sqlNames(sql) {
  const bare = String(sql || '').replace(/'(?:[^']|'')*'/g, "''").replace(/"/g, '');
  return (bare.match(/\b[A-Za-z_]\w*\.[A-Za-z_]\w*\b/g) || []).map(lower);
}

function profile(j) {
  const writes = new Set(), reads = new Set();
  let declared = Array.isArray(j.writes), sql = false;
  for (const e of list(j.writes)) writes.add(lower(e));
  const readSql = (q) => { if (q) { sql = true; for (const n of sqlNames(q)) reads.add(n); } };
  for (const s of list(j.seeds)) readSql(s && s.sql);
  for (const st of list(j.steps)) {
    const d = st && st.data;
    if (!d) continue;
    sql = true;
    if (d.creates) { declared = true; writes.add(lower(d.creates)); reads.add(lower(d.creates)); }
    for (const a of list(d.assocMustBeSet)) {
      const e = (a && a.entity) || d.creates;
      if (e) { writes.add(lower(e)); reads.add(lower(e)); declared = true; }
      if (a && a.target) reads.add(lower(a.target));
    }
    for (const q of list(d.oql)) readSql(q && q.sql);
  }
  readSql(j.outcome && j.outcome.sql);
  const mayWrite = list(j.leaves).length > 0 || list(j.consumes).length > 0 ||
    actionsOf(j).some((a) => a && !READ_ONLY_VERBS.has(a.do));
  return { writes, reads, sql, unknownWriter: !declared && mayWrite, writer: writes.size > 0 || (!declared && mayWrite) };
}

const tokens = (j) => ({ requires: new Set(list(j.requires)), leaves: new Set(list(j.leaves)), consumes: new Set(list(j.consumes)) });
function sharesState(a, b) {
  const x = tokens(a), y = tokens(b);
  const all = (t) => [...t.requires, ...t.leaves, ...t.consumes];
  return all(x).some((t) => all(y).includes(t) &&
    (x.leaves.has(t) || x.consumes.has(t) || y.leaves.has(t) || y.consumes.has(t)));
}

// Why two journeys may not share a wave, or null.
function conflict(a, b, pa = profile(a), pb = profile(b)) {
  if (sharesState(a, b)) return 'shared requires/leaves/consumes state';
  if ((pa.unknownWriter && (pb.writer || pb.sql)) || (pb.unknownWriter && (pa.writer || pa.sql)))
    return 'undeclared write target';
  for (const e of pa.writes) if (pb.writes.has(e) || pb.reads.has(e)) return `both touch ${e}`;
  for (const e of pb.writes) if (pa.reads.has(e)) return `both touch ${e}`;
  return null;
}

// Why a journey can never run beside another, or null.
function serialReason(j) {
  if (j.resetsData === true) return 'resetsData';
  if (j.countsTotals === true) return 'countsTotals';
  if (list(j.steps).some((s) => s && s.spans)) return 'trace claim (spans)';
  if (j.geolocation !== undefined || j._geolocation !== undefined ||
      list(j.steps).some((s) => s && (s.geolocation !== undefined || s._geolocation !== undefined))) return 'geolocation';
  if (actionsOf(j).some((a) => a && (a.do === 'offline' || a.do === 'online' ||
      /context\.setOffline\(/.test(String(a.label || ''))))) return 'offline/online';
  return null;
}

// `journeys` in the runner's order (orderJourneys already applied); a conflicting pair keeps it.
// -> { waves: [[journey, …], …], tail: [{ journey, reason }] }
function planLanes(journeys, { width = 8 } = {}) {
  const max = Math.max(1, Math.floor(width) || 1);
  const tail = [], placed = [], waves = [];
  for (const j of journeys) {
    let why = serialReason(j);
    if (!why) {
      const dep = tail.find((t) => sharesState(t.journey, j));
      if (dep) why = `shares state with serial journey ${dep.journey.id}`;
    }
    if (why) { tail.push({ journey: j, reason: why }); continue; }
    const p = profile(j);
    let w = 0;
    for (const q of placed) if (q.wave >= w && conflict(q.journey, j, q.profile, p)) w = q.wave + 1;
    while (waves[w] && waves[w].length >= max) w++;
    (waves[w] = waves[w] || []).push(j);
    placed.push({ journey: j, profile: p, wave: w });
  }
  return { waves, tail };
}

// --parallel / --parallel=N -> { on, max, error }. Absent = off.
function parseParallelArg(argv) {
  const a = argv.find((x) => x === '--parallel' || x.startsWith('--parallel='));
  if (!a) return { on: false, max: null };
  if (a === '--parallel') return { on: true, max: null };
  const v = a.slice('--parallel='.length);
  if (!/^[1-9]\d*$/.test(v)) return { on: true, max: null, error: `--parallel=${v}: N must be a positive integer` };
  return { on: true, max: Number(v) };
}

// The whole go / no-go, with parallel-budget.js injected. Every persona shares one sign-in, so the
// session budget counts personas (`roles`), never tabs. -> { n, reason, plan }; n = 1 means serial.
function decideParallel(journeys, { PB, max = null, probes, licence, sessionsInUse, roles = 1,
                                    positiveControl = false, headed = false, env = process.env }) {
  const no = (why) => ({ n: 1, reason: `serial: ${why}`, plan: null });
  if (positiveControl) return no('--positive-control runs one mutant at a time');
  if (headed) return no('HEADED=1: background tabs are throttled in a headed window');
  if (max === 1) return no('--parallel=1');
  if (!PB) return no('parallel-budget.js not installed');
  const widest = planLanes(journeys, { width: Infinity }).waves.reduce((m, w) => Math.max(m, w.length), 0);
  if (widest < 2) return no('no two journeys may run together (lane rules)');
  const own = max === null ? env : { ...env, MXTK_MAX_PARALLEL: String(Math.min(max, Number(env.MXTK_MAX_PARALLEL) || max)) };
  const d = PB.decide({ probes, licence, sessionsInUse, roles, items: widest, sessionsPerContext: 0, env: own });
  if (d.n < 2) return { n: 1, reason: d.reason, plan: null };
  return { n: d.n, reason: d.reason, plan: planLanes(journeys, { width: d.n }) };
}

// A tab journey that hit the session cap is an instrument fault of the parallel run, not a
// finding: every non-PASS row of it becomes INVALID and says so. Returns how many changed.
function markSeatExhaustion(rows, pageText) {
  const bad = rows.filter((r) => r.verdict !== 'PASS');
  if (!bad.length || !(SEAT_MESSAGE.test(String(pageText || '')) || bad.some((r) => SEAT_MESSAGE.test(String(r.detail))))) return 0;
  for (const r of bad) {
    r.verdict = 'INVALID';
    r.seatExhausted = true;
    r.detail = `${r.detail ? r.detail + '  ' : ''}[PARALLEL: Maximum number of sessions exceeded — seats ran out under --parallel; not a finding, rerun serially]`;
  }
  return bad.length;
}

module.exports = { planLanes, conflict, serialReason, profile, sqlNames, parseParallelArg, decideParallel, markSeatExhaustion, SEAT_MESSAGE };
