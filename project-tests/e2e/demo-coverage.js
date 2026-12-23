#!/usr/bin/env node
// demo-coverage.js — on a fresh demo start, does every role see items in every list its menu opens? (#954)
//
//   DEMO_PASSWORD=... node tests/e2e/demo-coverage.js [--users requester1,approver1,cfo1] [--out <txt>] [--skip <tsv>]
//   node tests/e2e/demo-coverage.js --from docs/progress/demo-coverage.json      re-render a saved run, opens no browser
//
// WHY. skills/fixture-seeding.md's "every role's landing page opened once and non-empty (R of R roles)" was a
// checkbox nothing measured, and journeys seed their own state, so the demo database a role is shown never was.
// Field (fork build, Dec 2026): a booking-request build's CFO inbox and dashboard were empty on demo data — no
// request above the CFO threshold was seeded — and an independent app judge rated it the build's only P1.
//
// Per role (--users <logins>, the build plan's demo users — brd-to-build-plan.md, with DEMO_PASSWORD in the
// git-ignored .env — or a tests/users.json {"role": "login"} the tester writes once): sign in through helpers.js loginOnce
// (password from $DEMO_PASSWORD only; $DEMO_PW is accepted as a fork's name), count the items of every
// visible list on the home page, then open each menu item the role sees (sidebar, top bar, navigation tree; groups
// expand) and count again. A list is a Data grid 2 (body rows with a cell), a list view, a gallery, a template grid
// or a classic data grid; a list inside another list's item is not counted. An empty list prints
// `empty: <role> <page> (<list names>)` and the run exits 1. Tiles that show a number are not lists: "0 Rejected"
// can be true. A list that is empty on purpose goes in tests/demo-coverage-skip.tsv: `role<TAB>page[/list]<TAB>reason`
// (role may be `*`); it then prints `allowed-empty: ... — <reason>`. A line without a reason is ignored and says so.
// A page that could not be opened, or a role that could not sign in, prints `NOT DONE: <role> <page> — <why>`. A sign-in
// the licence refused (http402) prints `NOT DONE: blocked: <role> licence session limit — <why>`: the password is fine,
// the seats are used up. The generic "Sign in failed." prints `sign-in failed (reason unknown)` (SESSION_CAP below).
//
// Writes docs/progress/demo-coverage.txt (first line: "<n> of <m> menu pages checked ..." and VALID AT <commit>)
// and the raw counts beside it as demo-coverage.json. bin/gate-check.sh stages 6-7 print it as a MANUAL line
// (owner decision 2026-12-16: MANUAL first, never a FAIL, until two upstream field projects have run it).
// Exit: 0 every list has items · 1 an empty list or a NOT DONE page · 2 could not run (no roles, no password,
// no Playwright).
// Producer of the fresh demo start: the project's own demo start (its DemoMode constant / seed) — the same app
// journeys run against (config.js baseUrl). Ported from a fork's reviewed demo-coverage.js:
// counting, menu walk and report are unchanged; sign-in is upstream's helpers.js (route-specific part).
'use strict';
const fs = require('fs'), path = require('path');

// Runs in the page. Returns one row per visible top-level list: {name, kind, items}.
function countLists() {
  const KINDS = [
    ['datagrid', '.widget-datagrid', c => {
      const body = c.querySelector('.widget-datagrid-grid-body') || c;
      return [...body.querySelectorAll('[role=row]')].filter(r => r.closest('.widget-datagrid') === c
        && !r.querySelector('[role=columnheader]') && r.querySelector('[role=gridcell]')).length;
    }],
    ['listview', '.mx-listview', c => [...c.querySelectorAll('.mx-listview-item')].filter(i => i.closest('.mx-listview') === c
      && !/empty/.test(i.className)).length],
    ['gallery', '.widget-gallery', c => [...c.querySelectorAll('.widget-gallery-item')].filter(i => i.closest('.widget-gallery') === c).length],
    ['templategrid', '.mx-templategrid', c => [...c.querySelectorAll('.mx-templategrid-item')].filter(i => i.closest('.mx-templategrid') === c).length],
    ['datagrid-classic', '.mx-datagrid', c => [...c.querySelectorAll('tbody tr')].filter(r => r.closest('.mx-datagrid') === c
      && !/empty/.test(r.className)).length],
  ];
  const ALL = KINDS.map(k => k[1]).join(', ');
  const vis = e => !!(e.offsetParent || (e.getClientRects && e.getClientRects().length));
  const out = [];
  for (const [kind, sel, count] of KINDS) {
    for (const c of document.querySelectorAll(sel)) {
      if (!vis(c) || (c.parentElement && c.parentElement.closest(ALL))) continue;
      const nm = (String(c.className).match(/\bmx-name-([A-Za-z0-9_]+)/) || [, kind])[1];
      out.push({ name: nm, kind, items: count(c) });
    }
  }
  return out;
}

// Visible menu captions, in screen order (the same item selectors tests/lib.js menu() clicks).
function menuCaptions() {
  const sel = '.region-sidebar a, .region-topbar a, .mx-navigationtree a, .mx-menubar a, .mx-navbar a, [role="menuitem"]';
  const seen = new Set(), out = [];
  for (const a of document.querySelectorAll(sel)) {
    if (!(a.offsetParent || a.getClientRects().length)) continue;
    const t = (a.innerText || a.textContent || '').replace(/\s+/g, ' ').trim();
    if (!t || t.length > 60 || /^(sign|log)\s*(out|off)$/i.test(t) || seen.has(t)) continue;
    seen.add(t); out.push(t);
  }
  return out;
}

// The menu click (a fork's tests/lib.js menu() rule, inlined here): the visible copy that is on top at its centre.
async function clickMenu(L, page, caption) {
  if (typeof L.menu === 'function') return L.menu(page, caption);
  const ok = await page.evaluate(cap => {
    const sel = '.region-sidebar a, .region-topbar a, .mx-navigationtree a, .mx-menubar a, .mx-navbar a, [role="menuitem"]';
    for (const a of document.querySelectorAll(sel)) {
      if ((a.innerText || '').replace(/\s+/g, ' ').trim() !== cap) continue;
      const r = a.getBoundingClientRect(); if (!r.width || !r.height) continue;
      const at = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
      if (at && (a.contains(at) || at.contains(a))) { a.click(); return true; }
    }
    return false;
  }, caption);
  if (!ok) throw new Error(`menu: no visible, uncovered menu item "${caption}"`);
  await L.settle(page, 1000);
}

// The login page's answers (Mendix runtime login_i18n.js): http402 "The current license does not allow more users to
// sign in." is the licence session cap. httpdefault "Sign in failed." is any other status: the trial cap in the field,
// but not only that, so it is reported as reason unknown. A wrong password reads http401, "The username or password
// you entered is incorrect.", and is neither.
const SESSION_CAP = /does not allow more users to sign in|maximum number of sessions/i, SIGNIN_FAILED = /sign in failed/i;

function readSkips(file) {
  const skips = [], bad = [];
  let txt = ''; try { txt = fs.readFileSync(file, 'utf8'); } catch (e) { return { skips, bad }; }
  for (const ln of txt.split(/\r?\n/)) {
    if (!ln.trim() || /^\s*#/.test(ln)) continue;
    const [role, page, reason] = ln.split('\t').map(s => (s || '').trim());
    if (!role || !page || !reason) { bad.push(ln.trim()); continue; }
    skips.push({ role, page, reason });
  }
  return { skips, bad };
}

// render(run, skips) -> {text, code}. run = {base, at, commit, roles: [{role, login, signedIn, why, pages: [{page, lists, why}]}]}
function render(run, sk) {
  const skips = (sk && sk.skips) || [], bad = (sk && sk.bad) || [];
  const allowed = (role, page, list) => skips.find(s => (s.role === '*' || s.role === role)
    && (s.page === page || s.page === page + '/' + list));
  const lines = [], detail = [];
  let total = 0, checked = 0, nLists = 0, nEmpty = 0, rolesOk = 0;
  for (const r of run.roles || []) {
    const who = r.login && r.login !== r.role ? `${r.role} (${r.login})` : r.role;
    if (!r.signedIn) {
      total++;
      const why = r.why || '';
      lines.push(SESSION_CAP.test(why) ? `NOT DONE: blocked: ${who} licence session limit — ${why}; sign out stale sessions or start on an empty database, then re-run`
        : SIGNIN_FAILED.test(why) ? `NOT DONE: ${who} (sign-in) — sign-in failed (reason unknown; the runtime log says why): ${why}`
        : `NOT DONE: ${who} (sign-in) — ${why || 'could not sign in'}`);
      continue;
    }
    rolesOk++;
    for (const p of r.pages || []) {
      total++;
      if (p.why) { lines.push(`NOT DONE: ${who} ${p.page} — ${p.why}`); continue; }
      checked++;
      const lists = p.lists || [];
      nLists += lists.length;
      const empty = lists.filter(l => !l.items);
      const real = empty.filter(l => !allowed(r.role, p.page, l.name) && !allowed(r.login, p.page, l.name));
      const ok = empty.filter(l => !real.includes(l));
      if (real.length) { nEmpty += real.length; lines.push(`empty: ${who} ${p.page} (${real.map(l => l.name).join(', ')})`); }
      for (const l of ok) {
        const s = allowed(r.role, p.page, l.name) || allowed(r.login, p.page, l.name);
        lines.push(`allowed-empty: ${who} ${p.page} (${l.name}) — ${s.reason}`);
      }
      detail.push(lists.length ? `items: ${who} ${p.page} ${lists.map(l => l.name + '=' + l.items).join(' ')}` : `no list: ${who} ${p.page}`);
    }
  }
  for (const b of bad) lines.push(`skip line ignored (needs role<TAB>page<TAB>reason): ${b}`);
  const nRoles = (run.roles || []).length;
  const pass = !nEmpty && checked === total && total > 0;
  const head = `demo-coverage: ${checked} of ${total} menu pages checked as ${rolesOk} of ${nRoles} roles on a fresh demo start; `
    + `${nEmpty} empty of ${nLists} lists. VALID AT ${run.commit || 'unknown'}`;
  const text = [head, `base: ${run.base || '?'} · run: ${run.at || '?'}`, ...lines, ...detail,
    `RESULT: ${pass ? 'PASS' : 'FAIL'}${nEmpty ? ` — ${nEmpty} empty list(s): seed them (skills/fixture-seeding.md) or add a reasoned line to tests/demo-coverage-skip.tsv` : ''}`].join('\n') + '\n';
  return { text, code: pass ? 0 : 1 };
}

async function collect(L, roles, U) {
  const run = { base: L.BASE, at: new Date().toISOString(), roles: [] };
  await L.start();
  try {
    for (const role of roles) {
      const r = { role, login: U[role] || role, signedIn: false, pages: [] };
      run.roles.push(r);
      let s;
      try { s = await L.login(role); r.signedIn = true; } catch (e) { r.why = String(e.message).split('\n')[0].slice(0, 160); continue; }
      const page = s.page;
      const count = async () => {
        await L.settle(page, 1200);
        let lists = await page.evaluate(countLists);
        if (lists.some(l => !l.items)) { await page.waitForTimeout(2500); lists = await page.evaluate(countLists); }  // late data
        return lists;
      };
      try {
        const home = { page: '(home)', url: page.url(), lists: await count() };
        r.pages.push(home);
        const queue = await page.evaluate(menuCaptions), done = new Set();
        while (queue.length) {
          const cap = queue.shift();
          if (done.has(cap)) continue;
          done.add(cap);
          try {
            await clickMenu(L, page, cap);
            const url = page.url(), lists = await count();
            // the menu item that opens the home page is the home page: counted once, under its caption (same URL and
            // the same lists with the same counts; a client without page URLs shows index.html for every page)
            const sig = ls => JSON.stringify(ls.map(l => [l.name, l.items]));
            if (home.page === '(home)' && url === home.url && sig(lists) === sig(home.lists)) home.page = cap + ' (home)';
            else r.pages.push({ page: cap, url, lists });
            for (const c of await page.evaluate(menuCaptions)) if (!done.has(c) && !queue.includes(c)) queue.push(c);  // expanded group
          } catch (e) { r.pages.push({ page: cap, why: String(e.message).split('\n')[0].slice(0, 160) }); }
        }
      } finally { await L.logout(s).catch(() => {}); }
    }
  } finally { await L.stop(); }
  return run;
}

// The upstream sign-in adapter (the fork signs in through its own tests/lib.js): the same L interface
// collect() uses — BASE, start, stop, login(role) -> {page}, logout, settle, menu (optional, absent here).
function upstreamLib(users, pass) {
  const H = require('./helpers'), { cfg } = require('./config'), { settle } = require('./settle');   // config.js exports { cfg, … }
  const L = { BASE: cfg.baseUrl, _b: null, _page: null };
  L.start = async () => { const { browser, page } = await H.launchBrowser(); L._b = browser; L._page = page; };
  L.stop = async () => { if (L._b) await L._b.close().catch(() => {}); };
  L.settle = (page, ms) => settle(page, { minMs: Math.min(ms || 300, 1500), fallbackMs: ms || 1000 });
  L.login = async role => {
    const page = L._page, login = users[role] || role;
    const sent = await H.loginOnce(page, login, pass);
    if (sent === H.ALREADY_IN) throw new Error('no login form: the app opened already signed in, so no role can be checked');
    if (!sent) throw new Error(`login form never appeared for ${login}`);
    await settle(page, { timeout: 8000 });
    if (await page.locator('#passwordInput, input[type=password]').first().isVisible().catch(() => false)) {
      // The login page's own message first: it is what tells a licence session cap from a wrong password (render()).
      const said = ((await page.textContent('#loginMessage', { timeout: 2000 }).catch(() => '')) || '').replace(/\s+/g, ' ').trim();
      throw new Error(`sign-in as ${login} was refused` + (said ? `: ${said}` : ' (wrong password, or no such demo user)'));
    }
    return { page };
  };
  L.logout = async s => { await H.logout(s.page); };
  return L;
}

async function main() {
  const argv = process.argv.slice(2), opt = {};
  for (let i = 0; i < argv.length; i++) { const m = argv[i].match(/^--(users|out|from|skip)$/); if (m) opt[m[1]] = argv[++i]; }
  // Installed at <project>/tests/e2e/ (bin/lib/install-manifest.sh); the project root is two levels up.
  const ROOT = path.resolve(__dirname, '..', '..');
  const out = path.resolve(opt.out || path.join(ROOT, 'docs/progress/demo-coverage.txt'));
  const skipFile = opt.skip || path.join(ROOT, 'tests/demo-coverage-skip.tsv');
  let run;
  if (opt.from) {
    try { run = JSON.parse(fs.readFileSync(opt.from, 'utf8')); } catch (e) { console.error('demo-coverage: cannot read ' + opt.from + ': ' + e.message); return 2; }
  } else {
    let U = {}; try { U = JSON.parse(fs.readFileSync(path.join(ROOT, 'tests/users.json'), 'utf8')); } catch (e) { /* none */ }
    const roles = opt.users ? opt.users.split(',').map(s => s.trim()).filter(Boolean) : Object.keys(U);
    if (!roles.length) { console.error('demo-coverage: no roles: fill tests/users.json ({"role": "login"}) or pass --users a,b,c'); return 2; }
    const pass = process.env.DEMO_PASSWORD || process.env.DEMO_PW;
    if (!pass) { console.error('demo-coverage: DEMO_PASSWORD is not set (the demo users\' password, from the environment only)'); return 2; }
    let L; try { L = upstreamLib(U, pass); } catch (e) { console.error('demo-coverage: ' + String(e.message).split('\n')[0]); return 2; }
    try { run = await collect(L, roles, U); } catch (e) { console.error('demo-coverage: could not run: ' + String(e.message).split('\n')[0]); return 2; }
    try { run.commit = require('child_process').execFileSync('git', ['-C', ROOT, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch (e) { run.commit = ''; }
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out.replace(/\.txt$/, '') + '.json', JSON.stringify(run, null, 2) + '\n');
  }
  const { text, code } = render(run, readSkips(skipFile));
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(out, text);
  process.stdout.write(text);
  return code;
}

if (require.main === module) main().then(c => process.exit(c), e => { console.error('demo-coverage: ' + e.message); process.exit(2); });
module.exports = { countLists, menuCaptions, render, readSkips };
