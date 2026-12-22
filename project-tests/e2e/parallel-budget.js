'use strict';
// ============================================================================
// parallel-budget.js — how many browser contexts may this run safely open?
// ----------------------------------------------------------------------------
//   node tests/e2e/parallel-budget.js [--items N] [--runtime-log F] [--sessions-in-use N]
//   prints one line:  parallel: N=3 (reason)        exit 0 always
//
// WHY. A page sweep drives ONE browser through every page in turn. Against ONE running
// app, N browser contexts that reuse ONE signed-in storageState finish the same work in a
// fraction of the time (a peer field experiment, 2026-12-21: one module 62 s at N=1 ->
// 17 s at N=4 -> 11 s at N=8; a whole app, 392 page visits, 310 s -> 52 s at N=8; no gain
// beyond 8 on a 4-CPU box, load 12-18). The same experiment found the two ways it goes
// wrong: a box that swaps or thrashes (slower than serial), and a trial runtime, which allows
// 6 concurrent sessions per runtime — one failed sign-out exhausted them once.
//
// THE RULE (all of it is here, nothing is decided in the caller):
//   N = min( MXTK_MAX_PARALLEL if set, 8, cores-1, items,
//            1 + floor(0.75 * free RAM / RAM per context),     (per-context RAM is MEASURED
//            session budget )                                    from the first context)
//   session budget (only when each context needs its OWN sign-in; contexts that share one
//   storageState cost zero extra sessions): trial runtime = cap(6) - in use - 1 headroom;
//   licensed runtime = no cap.
//   Before each extra context: free RAM and load are re-read (canStartMore); load average
//   above 1.5 x cores, or swap in use, starts no more.
//   ANY failed probe, unknown licence or thrown error -> N=1, which is today's behaviour.
//   Platforms: Linux /proc (+ cgroup v2 cpu.max / memory.max when present; cgroup v1 is a known gap), macOS sysctl + vm_stat; Windows / Git Bash has no probe here ->
//   N=1 with a note, never a guess.
//
// PRODUCER of what this reads: free RAM, load, swap come from the OS probes below; the licence
// comes from the runtime log (`LicenseService:` block, written by every `mxcli run`); sessions in
// use come from `mxcli oql` over System.Session (probeSessionsInUse) or MXTK_SESSIONS_IN_USE.
// The mandatory consumer is page-audit.js liveSweep (the page-sweep rung of a module close).
// ============================================================================

const fs = require('fs');
const os = require('os');
const { execFileSync } = require('child_process');

const HARD_CAP = 8;                  // peer experiment: no gain beyond 8
const DEFAULT_PER_CONTEXT_MB = 500;  // conservative until the first context is measured
const RAM_FRACTION = 0.75;
const LOAD_FACTOR = 1.5;
const TRIAL_HEADROOM = 1;
const SWAP_TOLERANCE_MB = 64;        // a few MB of idle swap is normal on macOS; real pressure is far above this

const num = (v) => { const n = Number(v); return Number.isFinite(n) ? n : NaN; };

// ── probes ───────────────────────────────────────────────────────────────────
function parseMeminfo(text) {
  const kb = (k) => { const m = new RegExp(`^${k}:\\s+(\\d+)\\s*kB`, 'm').exec(text); return m ? Number(m[1]) : NaN; };
  const avail = kb('MemAvailable'); const st = kb('SwapTotal'); const sf = kb('SwapFree');
  if (![avail, st, sf].every(Number.isFinite)) return null;
  return { availMB: Math.floor(avail / 1024), swapUsedMB: Math.floor((st - sf) / 1024) };
}

function parseVmStat(text) {
  const ps = /page size of (\d+) bytes/.exec(text);
  if (!ps) return null;
  const pg = (k) => { const m = new RegExp(`^${k}:\\s+(\\d+)\\.`, 'm').exec(text); return m ? Number(m[1]) : NaN; };
  const free = pg('Pages free'); const inactive = pg('Pages inactive'); const spec = pg('Pages speculative');
  if (![free, inactive].every(Number.isFinite)) return null;
  return { availMB: Math.floor(((free + inactive + (Number.isFinite(spec) ? spec : 0)) * Number(ps[1])) / 1048576) };
}

function parseSwapUsage(text) {   // sysctl vm.swapusage: "total = 2048.00M  used = 1024.50M  free = ..."
  const m = /used = ([\d.]+)M/.exec(text);
  return m ? Math.floor(Number(m[1])) : NaN;
}

// cgroup v2 limits (a container / CI runner sees the host's cores and RAM in os.cpus() and
// /proc/meminfo, not its own quota). cpu.max is "<quota|max> <period>", memory.max is "<bytes|max>".
// Absent or "max" = no limit. cgroup v1 is a known gap: it is not read, so a v1 container is sized
// by the host numbers.
function cgroupLimits(deps = {}) {
  const rd = (k, f) => { if (deps[k] !== undefined) return deps[k]; try { return fs.readFileSync(f, 'utf8'); } catch (e) { return null; } };
  const out = {};
  const cpu = rd('cpuMax', '/sys/fs/cgroup/cpu.max');
  const cm = cpu && /^(\d+)\s+(\d+)/.exec(cpu.trim());
  if (cm && Number(cm[2]) > 0) out.cpus = Math.max(1, Math.floor(Number(cm[1]) / Number(cm[2])));
  const mem = rd('memMax', '/sys/fs/cgroup/memory.max');
  if (mem && /^\d+$/.test(mem.trim())) {
    const cur = rd('memCurrent', '/sys/fs/cgroup/memory.current');
    const used = cur && /^\d+$/.test(cur.trim()) ? Number(cur.trim()) : 0;
    out.availMB = Math.max(0, Math.floor((Number(mem.trim()) - used) / 1048576));
  }
  return out;
}

// Reads the machine. Never throws: returns { ok:false, note } when it cannot measure.
function readProbes(deps = {}) {
  const platform = deps.platform || process.platform;
  const cores = (deps.cores != null ? deps.cores : (os.availableParallelism ? os.availableParallelism() : os.cpus().length)) || 0;
  const load1 = (deps.load1 != null ? deps.load1 : os.loadavg()[0]);
  try {
    if (platform === 'linux') {
      const t = deps.meminfo != null ? deps.meminfo : fs.readFileSync('/proc/meminfo', 'utf8');
      const m = parseMeminfo(t);
      if (!m) return { ok: false, note: '/proc/meminfo has no MemAvailable/SwapTotal/SwapFree' };
      const cg = cgroupLimits(deps);
      return { ok: true, platform, cores: cg.cpus ? Math.min(cores, cg.cpus) : cores, load1,
        ...m, availMB: cg.availMB !== undefined ? Math.min(m.availMB, cg.availMB) : m.availMB };
    }
    if (platform === 'darwin') {
      const run = deps.run || ((c, a) => execFileSync(c, a, { encoding: 'utf8', timeout: 5000 }));
      const v = parseVmStat(run('vm_stat', []));
      const sw = parseSwapUsage(run('sysctl', ['vm.swapusage']));
      if (!v || !Number.isFinite(sw)) return { ok: false, note: 'vm_stat / sysctl vm.swapusage output not understood' };
      return { ok: true, platform, cores, load1, availMB: v.availMB, swapUsedMB: sw };
    }
    return { ok: false, note: `no RAM/load probe for platform "${platform}" (Git Bash / Windows): staying serial` };
  } catch (e) {
    return { ok: false, note: `probe failed: ${String(e && e.message).slice(0, 120)}` };
  }
}

// Last LicenseService block of a runtime log -> { kind: 'trial'|'licensed'|'unknown', cap, note }.
// Real block (Mendix 11 runtime log): "... LicenseService: PredefinedLicenseService, clear license:
// This license:\n- is a developer license: true\n- has concurrent user restrictions: true\n ...
// - user limitations: 6 Specified Named\n<ts> WARNING - LicenseService: The runtime has been started
// using a trial license, ...". A restart appends a new block, so the LAST one is the live runtime.
function parseLicence(logText) {
  const text = String(logText || '');
  const at = text.lastIndexOf('LicenseService:');
  if (at < 0) return { kind: 'unknown', note: 'no LicenseService line in the runtime log' };
  // from the start of the last "clear license" block to the end of the log
  const startBlock = text.lastIndexOf('clear license', text.length);
  const from = startBlock >= 0 ? startBlock : at;
  const block = text.slice(from, from + 4000);
  const trial = /started using a trial license/i.test(text.slice(from));
  const lim = /user limitations:\s*(\d+)\s+Specified Named/i.exec(block);
  const restricted = /has concurrent user restrictions:\s*true/i.test(block);
  if (trial || restricted) {
    if (lim) return { kind: 'trial', cap: Number(lim[1]), note: `${trial ? 'trial' : 'restricted'} licence, ${lim[1]} named sessions` };
    return { kind: 'unknown', note: 'restricted licence but no "user limitations: N" line' };
  }
  if (/has concurrent user restrictions:\s*false/i.test(block)) return { kind: 'licensed', note: 'licensed runtime, no session cap' };
  return { kind: 'unknown', note: 'licence block not understood' };
}

// Sessions currently held on the runtime: OQL over System.Session through the project's own mxcli.
// -> number, or NaN when it could not be read (the caller then stays serial on a capped runtime).
function probeSessionsInUse(mxcli, mpr, cwd, env = process.env) {
  if (env.MXTK_SESSIONS_IN_USE != null && env.MXTK_SESSIONS_IN_USE !== '') return num(env.MXTK_SESSIONS_IN_USE);
  try {
    let bin = mxcli;
    if (process.platform === 'win32' && !/\.(exe|cmd)$/i.test(bin) && fs.existsSync(bin + '.exe')) bin += '.exe';
    const out = execFileSync(bin, ['oql', '-p', mpr, 'select count(*) as n from System.Session'],
      { cwd, encoding: 'utf8', timeout: 30000, stdio: ['ignore', 'pipe', 'ignore'] });
    const m = /^\|\s*(\d+)\s*\|\s*$/m.exec(out.replace(/\|\s*n\s*\|/, ''));
    return m ? Number(m[1]) : NaN;
  } catch (e) { return NaN; }
}

// ── the decision (pure) ──────────────────────────────────────────────────────
// in: { probes, perContextMB?, items?, licence, sessionsInUse?, roles?, sessionsPerContext?, env? }
// out: { n, reason }   — reason is one line, ready to print.
function decide(inp) {
  const env = inp.env || process.env;
  try {
    const items = inp.items != null ? inp.items : HARD_CAP;
    const serial = (why) => ({ n: 1, reason: `serial: ${why}` });
    if (items <= 1) return serial('one work item');
    const p = inp.probes;
    if (!p || !p.ok) return serial((p && p.note) || 'no probe result');
    if (![p.cores, p.availMB, p.load1, p.swapUsedMB].every(Number.isFinite) || p.cores < 1) return serial('a probe returned a non-number');

    let cap = HARD_CAP; let limiter = `hard cap ${HARD_CAP}`;
    const lim = (v, why) => { if (v < cap) { cap = v; limiter = why; } };

    if (env.MXTK_MAX_PARALLEL != null && env.MXTK_MAX_PARALLEL !== '') {
      const m = num(env.MXTK_MAX_PARALLEL);
      if (!Number.isInteger(m) || m < 1) return serial(`MXTK_MAX_PARALLEL="${env.MXTK_MAX_PARALLEL}" is not a positive integer`);
      lim(m, `MXTK_MAX_PARALLEL=${m}`);
    }
    if (p.load1 > LOAD_FACTOR * p.cores) return serial(`load ${p.load1.toFixed(1)} > ${LOAD_FACTOR} x ${p.cores} cores`);
    if (p.swapUsedMB > SWAP_TOLERANCE_MB) return serial(`swap in use (${p.swapUsedMB} MB)`);

    lim(p.cores - 1, `cores-1 = ${p.cores - 1}`);
    lim(items, `${items} work items`);
    const per = Number.isFinite(inp.perContextMB) && inp.perContextMB > 0 ? inp.perContextMB : DEFAULT_PER_CONTEXT_MB;
    const perNote = Number.isFinite(inp.perContextMB) && inp.perContextMB > 0 ? 'measured' : 'default';
    // The first context already runs and is not in availMB (measured after it started), so
    // `extra` more fit: total = 1 + extra.
    const extra = Math.floor((RAM_FRACTION * p.availMB) / per);
    lim(1 + extra, `RAM: 0.75 x ${p.availMB} MB free / ${per} MB per context (${perNote})`);

    const lic = inp.licence || { kind: 'unknown', note: 'no licence info' };
    const roles = inp.roles != null ? inp.roles : 1;
    const perCtx = inp.sessionsPerContext != null ? inp.sessionsPerContext : 0;   // 0 = shared storageState
    if (lic.kind === 'unknown') return serial(`licence unknown (${lic.note})`);
    if (lic.kind === 'trial') {
      const used = inp.sessionsInUse;
      if (!Number.isFinite(used)) return serial('trial runtime and sessions in use unreadable');
      const free = lic.cap - used - TRIAL_HEADROOM;
      if (free < roles) return serial(`trial runtime: ${lic.cap} sessions - ${used} in use - ${TRIAL_HEADROOM} headroom leaves ${free}, ${roles} role sign-in(s) needed`);
      if (perCtx > 0) lim(Math.floor(free / perCtx), `trial sessions: ${free} free`);
    }
    const n = Math.max(1, Math.min(cap, HARD_CAP));
    const sess = lic.kind === 'licensed' ? 'licensed, no session cap'
      : `trial ${lic.cap} sessions, ${inp.sessionsInUse} in use, ${roles} used here`;
    return { n, reason: `limited by ${limiter}; ${sess}; load ${p.load1.toFixed(1)}/${p.cores} cores, swap ${p.swapUsedMB} MB` };
  } catch (e) {
    return { n: 1, reason: `serial: budget error ${String(e && e.message).slice(0, 80)}` };
  }
}

// Re-check before starting each EXTRA context. -> { ok, why }.
function canStartMore(probes, perContextMB) {
  try {
    if (!probes || !probes.ok) return { ok: false, why: (probes && probes.note) || 'probe failed' };
    const per = Number.isFinite(perContextMB) && perContextMB > 0 ? perContextMB : DEFAULT_PER_CONTEXT_MB;
    if (probes.load1 > LOAD_FACTOR * probes.cores) return { ok: false, why: `load ${probes.load1.toFixed(1)} > ${LOAD_FACTOR} x ${probes.cores} cores` };
    if (probes.swapUsedMB > SWAP_TOLERANCE_MB) return { ok: false, why: `swap in use (${probes.swapUsedMB} MB)` };
    if (RAM_FRACTION * probes.availMB < per) return { ok: false, why: `free RAM ${probes.availMB} MB too tight for another ${per} MB context` };
    return { ok: true, why: '' };
  } catch (e) { return { ok: false, why: 'probe error' }; }
}

// ── CLI ──────────────────────────────────────────────────────────────────────
// Fixture hook: MXTK_PARALLEL_PROBE_JSON='{...}' replaces the OS probes (golden /proc/meminfo
// text goes in as {"meminfo": "..."}), so every guard can be driven without touching the machine.
function cli(argv) {
  const val = (f) => { const i = argv.indexOf(f); return i >= 0 ? argv[i + 1] : null; };
  const shim = process.env.MXTK_PARALLEL_PROBE_JSON ? JSON.parse(process.env.MXTK_PARALLEL_PROBE_JSON) : null;
  const probes = shim && shim.probes ? shim.probes : readProbes(shim || {});
  const logPath = val('--runtime-log');
  const licence = logPath ? parseLicence(fs.existsSync(logPath) ? fs.readFileSync(logPath, 'utf8') : '') : { kind: 'unknown', note: 'no --runtime-log' };
  const inUse = val('--sessions-in-use');
  const r = decide({
    probes, licence, env: process.env,
    items: val('--items') != null ? Number(val('--items')) : undefined,
    perContextMB: val('--per-context-mb') != null ? Number(val('--per-context-mb')) : undefined,
    sessionsInUse: inUse != null ? Number(inUse) : NaN,
    sessionsPerContext: val('--sessions-per-context') != null ? Number(val('--sessions-per-context')) : 0,
  });
  console.log(`parallel: N=${r.n} (${r.reason})`);
}

module.exports = {
  HARD_CAP, DEFAULT_PER_CONTEXT_MB, RAM_FRACTION, LOAD_FACTOR, TRIAL_HEADROOM, SWAP_TOLERANCE_MB,
  cgroupLimits, parseMeminfo, parseVmStat, parseSwapUsage, readProbes, parseLicence, probeSessionsInUse, decide, canStartMore,
};
if (require.main === module) cli(process.argv.slice(2));
