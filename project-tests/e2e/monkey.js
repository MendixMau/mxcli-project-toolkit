'use strict';
// ============================================================================
// monkey.js — the crash net. Deliberately weighted as a net, not a defect finder.
// ----------------------------------------------------------------------------
//   node tests/e2e/monkey.js                       # all targets, random seed
//   node tests/e2e/monkey.js --seed 12345          # reproduce a previous run
//   node tests/e2e/monkey.js --target order-create --rounds 40
//
// HONEST WEIGHTING, UP FRONT
// PROJECT-E's monkey pass scored 0 fail / 27 pass / 5 info while its scripted journeys
// found all 9 real defects. Fuzzing is not where the yield is in this stack. It is
// here to catch the crash class that journeys cannot reach — an unhandled exception
// on input nobody thought to type — and the report says so, so nobody reads a clean
// monkey run as evidence the module works.
//
// DIAGNOSTIC ONLY. It never fixes anything and never files anything. Both
// e2e-harness-base.md and module-review.md forbid unapproved fixes from a test run.
//
// REPRODUCIBILITY
// Every run prints and records MONKEY_SEED. A finding that cannot be reproduced
// cannot be triaged, and an unreproducible fuzz finding is worse than none: it burns
// a debugging session on noise.
//
// WHY PAYLOADS GO IN BASE64
// The nastier strings are XSS- and SQL-shaped by design. Shell-interpolating them
// into a command line is the exact injection the test is probing — triggered in the
// harness instead of the app, where it proves nothing and can do real damage. They
// are carried as base64 and decoded with atob() inside the page. Never build a
// payload by string-concatenating it into a Bash command.
// ============================================================================

const fs = require('fs');
const path = require('path');
const H = require(__dirname + '/helpers.js');
const O = require(__dirname + '/otel.js');
const { cfg, NAV, navIsTemplate, loginCredentialProblem } = require(__dirname + '/config.js');

// ── args ────────────────────────────────────────────────────────────────────
const argv = process.argv.slice(2);
const arg = (k, d) => { const i = argv.indexOf(k); return i === -1 ? d : argv[i + 1]; };
const SEED = Number(arg('--seed', process.env.MONKEY_SEED || Date.now() % 1e9));
const ROUNDS = Number(arg('--rounds', 25));
const ONLY = arg('--target', null);

// ── seeded RNG (mulberry32) ─────────────────────────────────────────────────
// Math.random() would make every finding a one-off anecdote.
function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6D2B79F5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const rnd = rng(SEED);
const pick = arr => arr[Math.floor(rnd() * arr.length)];

// ── payload generators ──────────────────────────────────────────────────────
// Each returns { label, text }. Text is never shell-touched; it goes into the page
// base64-encoded (see typeSafely).
const PAYLOADS = [
  () => ({ label: 'empty',            text: '' }),
  () => ({ label: 'single space',     text: ' ' }),
  () => ({ label: 'oversized 5000ch', text: 'A'.repeat(5000) }),
  () => ({ label: 'CJK',              text: '\u5009\u5eab\u7ba1\u7406\u30b7\u30b9\u30c6\u30e0\u8a66\u9a13\u7528\u6587\u5b57\u5217' }),
  () => ({ label: 'emoji + combining', text: '🧪́́́ test' }),
  () => ({ label: 'RTL override',     text: 'abc‮def' }),
  () => ({ label: 'null-ish',         text: 'null' }),
  () => ({ label: 'numeric overflow', text: '9'.repeat(40) }),
  () => ({ label: 'negative',         text: '-1' }),
  () => ({ label: 'XSS-shaped',       text: '<img src=x onerror=alert(1)>' }),
  () => ({ label: 'script tag',       text: '<script>window.__monkey=1</script>' }),
  () => ({ label: 'SQL-shaped',       text: "'; DROP TABLE x; --" }),
  () => ({ label: 'OQL-shaped',       text: "' OR 1=1 --" }),
  () => ({ label: 'path traversal',   text: '../../../../etc/passwd' }),
  () => ({ label: 'format string',    text: '%s%n%s%n' }),
  () => ({ label: 'newlines',         text: 'a\nb\r\nc' }),
  () => ({ label: 'leading zeros',    text: '000123' }),
  () => ({ label: 'whitespace-wrapped', text: '   padded   ' }),
];

// Interaction abuses that need no text at all — historically the higher-yield half.
const ABUSES = ['doubleClick', 'backAfterSubmit', 'rapidTab', 'reloadMidFlow'];

// ── findings ────────────────────────────────────────────────────────────────
const findings = [];
function finding(severity, target, what, detail) {
  findings.push({ severity, target, what, detail: String(detail).slice(0, 400), seed: SEED });
  const c = { crash: '\x1b[31mCRASH\x1b[0m', slow: '\x1b[35mslow \x1b[0m', info: '\x1b[33minfo \x1b[0m', ok: '\x1b[32mok   \x1b[0m' }[severity];
  console.log(`  ${c} ${target} · ${what}${detail ? '  — ' + detail : ''}`);
}

// ── the crash oracle ────────────────────────────────────────────────────────
// Concretely defined, because "did it crash?" is otherwise a judgement call that
// drifts between runs. Five signals, and the fifth is the one only OTel can see.
//
// HTTP 551 WITH A `datavalidation` BODY IS NOT A CRASH (#803). It is how the Mendix runtime
// returns validation feedback: a required field emptied, a save refused with "Enter the customer
// name" shown at the field. That is the app working. Scored as "HTTP 5xx: 551" it was crash-class,
// and a monkey round that empties a field and clicks Save is the commonest round there is. Only a
// 551 whose body parses to an object with a `datavalidation` array is exempt; any other 5xx,
// and a 551 with any other body, is still a crash.
function isValidationFeedback(status, body) {
  if (status !== 551) return false;
  try { const o = JSON.parse(body); return !!o && typeof o === 'object' && Array.isArray(o.datavalidation); }
  catch (e) { return false; }
}
function installClientWatch(page, bucket) {
  page.on('pageerror', e => bucket.jsErrors.push(String(e.message).slice(0, 200)));
  page.on('response', r => {
    const status = r.status();
    if (status < 500) return;
    const line = `${status} ${r.url().slice(0, 120)}`;
    if (status !== 551) { bucket.http5xx.push(line); return; }
    // The body is read only for a 551. The round's own arrays are captured now, so a body that
    // resolves after the next round began is filed under the round that caused it.
    const crash = bucket.http5xx, valid = (bucket.validation = bucket.validation || []);
    (bucket.pending = bucket.pending || []).push(r.text().catch(() => '')
      .then(body => (isValidationFeedback(status, body) ? valid : crash).push(line)));
  });
}

// A spinner still up after 8 s is NOT one of the four crash signals monkey-test.md defines
// (#562): a ~10 s batch job that then succeeded was filed crash-class and failed the run.
// It goes in `slow` — reported, never an exit code on its own.
async function oracle(page, t0, bucket) {
  const hits = [];
  const slow = [];
  if (bucket.pending && bucket.pending.length) await Promise.all(bucket.pending.splice(0));
  const validation = (bucket.validation || []).slice();
  if (bucket.jsErrors.length) hits.push(`unhandled JS: ${bucket.jsErrors[0]}`);
  if (bucket.http5xx.length) hits.push(`HTTP 5xx: ${bucket.http5xx[0]}`);

  // Blank page: the client rendered nothing at all.
  // Waits up to 3 s (#536): isVisible ignores a timeout and answered at once, so a page still rendering
  // after the action read as a blank-page crash.
  const alive = await H.visibleWithin(page.locator('.mx-page, .mx-navigationtree').first(), 3000);
  if (!alive) hits.push('blank page — no .mx-page or nav tree');

  // Stuck spinner: Mendix never resolved the request.
  const spinning = await page.locator('.mx-progress, .mx-dialog-progress').first()
                             .isVisible({ timeout: 1000 }).catch(() => false);
  if (spinning) {
    await page.waitForTimeout(8000);
    const still = await page.locator('.mx-progress, .mx-dialog-progress').first()
                            .isVisible({ timeout: 1000 }).catch(() => false);
    if (still) slow.push('spinner still up after 8s');
  }

  // The signal no UI check can produce: an ERROR activity span whose microflow span
  // is OK. Verified 2026-08-03 — a microflow's error handler swallows the failure,
  // the microflow reports OK, and the page renders normally over a dead integration.
  // Absent Jaeger this check does not run, and that is reported, not assumed clean.
  const spans = await O.capture(t0, { min: 1, retries: 2, waitMs: 1200 });
  if (!spans.length) {
    hits.push(null); // sentinel: see below
  } else {
    const errs = O.errorSpans(spans);
    if (errs.length) hits.push(`ERROR span: ${O.describeError(errs[0])}`);
  }
  const traceRan = spans.length > 0;
  return { hits: hits.filter(Boolean), slow, validation, traceRan };
}

// ── typing without shelling ─────────────────────────────────────────────────
// The value is cut to the box's maxLength, as a user's typing or paste is (#544). A script write
// bypasses maxlength, so a 5000-character payload reached a String(200) attribute and every capped
// box gave a crash-class HTTP 560 no user can cause. Both count UTF-16 code units, like the
// server's check. Returns the cap applied (0 = none), so the finding can say so.
async function typeSafely(page, handle, text) {
  const b64 = Buffer.from(text, 'utf8').toString('base64');
  return handle.evaluate((el, encoded) => {
    // decodeURIComponent(escape(atob(...))) round-trips UTF-8 through atob's latin1.
    let v = decodeURIComponent(escape(atob(encoded)));
    const cap = el.maxLength > 0 && v.length > el.maxLength ? el.maxLength : 0;
    if (cap) v = v.slice(0, cap);
    const setter = Object.getOwnPropertyDescriptor(el.constructor.prototype, 'value').set;
    setter.call(el, v);
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return cap;
  }, b64);
}

// ── leaving the app is the harness's move, not the app's crash ─────────────
// MEASURED 2026-09-26 (card-disbursement requirements-driven build, seed 410855898): on the
// landing page a backAfterSubmit clicked a control that pushes no history entry (a theme
// toggle), so Back left the app — to login.html, then to about:blank. The oracle scored the
// non-app page "blank page", every later round on that target scored it again, and the next
// target was never reached: 10 crash-class findings, one target unfuzzed, no app defect.
//
// SIGN_OUT IS MULTILINGUAL, AND A PROJECT CAN ADD TO IT (#469). The English-only pattern missed
// a Dutch app's "Afmelden": the monkey signed itself out in round 1, scored login.html as a
// CRASH, and fuzzed nothing more (seed 204262061: 3 observations, 1 crash-class; 24 and 0 once
// the label was excluded). The default covers the common captions of the languages Mendix apps
// ship in most; anything else goes in project.config.js `signOutPattern` (a RegExp or a regex
// string) or the SIGN_OUT_PATTERN env var, and is ADDED to the default, never a replacement.
//
// The non-English words match the WHOLE caption only. They are also ordinary verbs, so a word
// match left "Ziek afmelden" (report sick), "Afmelden nieuwsbrief", "Vom Kurs abmelden" and
// "Disconnetti dispositivo" unfuzzed. The English phrase keeps its word match, as before.
const SIGN_OUT_DEFAULT = new RegExp(
  '\\b(?:sign|log)\\s*(?:out|off)\\b' +           // en: Sign out, Log off, Logout
  '|^\\s*(?:' + [
    'afmelden', 'uitloggen',                      // nl
    'abmelden', 'ausloggen',                      // de
    'se\\s+d[ée]connecter', 'd[ée]connexion',     // fr
    'cerrar\\s+sesi[óo]n',                        // es
    '(?:terminar|encerrar)\\s+sess[ãa]o',         // pt
    'disconnetti',                                // it
  ].join('|') + ')\\s*$', 'i');
// A project RegExp keeps its own flags (m, s, u, …), merged with the default's `i`; `g` and `y`
// are dropped because they make .test() stateful across calls.
function signOutPattern(extra) {
  if (!extra) return SIGN_OUT_DEFAULT;
  const src = extra instanceof RegExp ? extra.source : String(extra);
  const flags = [...new Set(('i' + (extra instanceof RegExp ? extra.flags : '')).replace(/[gy]/g, ''))].join('');
  try { return new RegExp(`(?:${SIGN_OUT_DEFAULT.source})|(?:${src})`, flags); }
  catch (e) {
    console.log(`  ⚠ signOutPattern ${JSON.stringify(src)} is not a valid regex (${e.message}) — using the built-in sign-out captions only`);
    return SIGN_OUT_DEFAULT;
  }
}
const SIGN_OUT = signOutPattern(cfg.signOutPattern);
// The keyboard can reach controls the button locator never offers: the layout's top bar, a
// navigation item, an icon-only button whose caption is its aria-label or title.
async function focusIsSignOut(page) {
  const labels = await page.evaluate(() => {
    const e = document.activeElement;
    if (!e || e === document.body) return [];
    return [e.innerText || e.textContent || '', e.getAttribute('aria-label') || '', e.getAttribute('title') || ''];
  }).catch(() => []);
  return isSignOutLabel(labels);
}
// Each label on its own: the non-English captions are anchored to the whole caption.
function isSignOutLabel(labels) { return labels.some(t => t && SIGN_OUT.test(t)); }
function leftApp(url, baseUrl) {
  const base = String(baseUrl).replace(/\/+$/, '');
  if (!url || (url !== base && !url.startsWith(base + '/'))) return true;
  return /\/login\.html(?:[?#]|$)/.test(url);
}

// Open a NAV target, from outside the app if a round left it. Returns '' when the page landed,
// else the reason. A navTo throw (menu item absent for this user) is a miss (#563): swallowing it
// left the previous target's page open, which "some .mx-page is visible" then counted as reached,
// so a target not in the app was fuzzed on another page and the findings filed under its name.
async function land(page, group, item) {
  if (leftApp(page.url(), cfg.baseUrl)) await page.goto(cfg.baseUrl + '/', { timeout: 20000 }).catch(() => {});
  let navErr = '';
  await H.navTo(page, group, item).catch(e => { navErr = String((e && e.message) || e).split('\n')[0]; });
  if (navErr) return navErr;
  await page.waitForTimeout(2000);
  return (await H.visibleWithin(page.locator('.mx-page').first(), 8000)) ? '' : 'no .mx-page visible after navigation';
}

// ── one round ───────────────────────────────────────────────────────────────
async function round(page, target, bucket) {
  bucket.jsErrors = []; bucket.http5xx = []; bucket.validation = []; bucket.pending = [];
  const t0 = Date.now();

  const inputs = page.locator('.mx-page input:visible, .mx-page textarea:visible');
  // Sign-out controls are excluded: a monkey that signs itself out measures the login page
  // for the rest of the target (same run as leftApp: an app shell with a Sign out button
  // inside the page, clicked by a reloadMidFlow round).
  const buttons = page.locator('.mx-page button:visible, .mx-page .mx-button:visible')
                      .filter({ hasNotText: SIGN_OUT });
  const nIn = await inputs.count().catch(() => 0);
  const nBtn = await buttons.count().catch(() => 0);

  let what = '';
  if (nIn > 0 && rnd() < 0.75) {
    const p = pick(PAYLOADS)();
    const el = inputs.nth(Math.floor(rnd() * nIn));
    what = `field ← ${p.label}`;
    const cap = await typeSafely(page, el, p.text).catch(() => 0);
    if (cap) what += ` (truncated to maxlength ${cap})`;
    if (nBtn > 0) await buttons.nth(Math.floor(rnd() * nBtn)).click({ force: true, timeout: 4000 }).catch(() => {});
  } else {
    const abuse = pick(ABUSES);
    what = `abuse: ${abuse}`;
    const btn = nBtn > 0 ? buttons.nth(Math.floor(rnd() * nBtn)) : null;
    if (abuse === 'doubleClick' && btn) {
      // Double-submit is the classic duplicate-record bug and one real users hit.
      await btn.click({ force: true, timeout: 4000 }).catch(() => {});
      await btn.click({ force: true, timeout: 2000 }).catch(() => {});
    } else if (abuse === 'backAfterSubmit') {
      if (btn) await btn.click({ force: true, timeout: 4000 }).catch(() => {});
      await page.waitForTimeout(1500);
      await page.goBack({ timeout: 6000 }).catch(() => {});
      if (leftApp(page.url(), cfg.baseUrl)) {
        // The oracle below then scores the page Forward returns to — the abuse still ran.
        await page.goForward({ timeout: 10000 }).catch(() => {});
        what += ' (Back left the app: the click pushed no history entry; returned with Forward)';
      }
    } else if (abuse === 'rapidTab') {
      for (let i = 0; i < 15; i++) await page.keyboard.press('Tab').catch(() => {});
      // Never press Enter on a sign-out control (#469): step past it, a few Tabs at most.
      for (let k = 0; k < 5 && await focusIsSignOut(page); k++) await page.keyboard.press('Tab').catch(() => {});
      if (await focusIsSignOut(page)) what += ' (focus stayed on a sign-out control: Enter skipped)';
      else await page.keyboard.press('Enter').catch(() => {});
    } else if (abuse === 'reloadMidFlow') {
      if (btn) btn.click({ force: true, timeout: 4000 }).catch(() => {});
      await page.waitForTimeout(300);
      await page.reload({ timeout: 15000 }).catch(() => {});
    }
  }

  await page.waitForTimeout(1800);
  const { hits, slow, validation, traceRan } = await oracle(page, t0, bucket);
  if (hits.length) finding('crash', target, what, hits.join(' | '));
  else if (slow.length) finding('slow', target, what, slow.join(' | ') + ' — not a crash signal; check whether the action finished before calling it a hang');
  else if (validation.length) finding('info', target, what, `validation feedback: HTTP ${validation[0]} with a datavalidation body — the app refused the input as designed, not a crash`);
  else finding('ok', target, what, traceRan ? '' : 'no spans — OTel arm of the oracle did NOT run');
  return traceRan;
}

// Exit codes (#679): 1 = a crash-class finding; 2 = instrument fault, NOT measured (NAV is empty
// or the old template sample, or 0 of N targets were reached — N = 0 included: a fresh scaffold's
// NAV is empty, and "reached 0 of 0" fuzzed nothing); 3 = unknown --target; 0 otherwise.
// "0 of 8 reached" and "8 of 8 reached, no crash" used to both exit 0.
function exitCode({ crashes, targets, unreached }) {
  if (crashes > 0) return 1;
  if (targets === 0 || unreached >= targets) return 2;
  return 0;
}

// leftApp is exported for tests/wave2/test-monkey-left-app.sh; requiring this file runs nothing.
module.exports = { leftApp, SIGN_OUT, SIGN_OUT_DEFAULT, signOutPattern, isSignOutLabel, typeSafely, oracle, land, exitCode,
                   installClientWatch, isValidationFeedback };

// ── main ────────────────────────────────────────────────────────────────────
if (require.main === module) (async () => {
  console.log(`MONKEY_SEED=${SEED}   rounds=${ROUNDS}   (re-run exactly: --seed ${SEED})`);

  // Before the browser (#679): an empty NAV (a fresh scaffold's) or one still equal to the old
  // template sample lands on nothing this app has — a run that measures nothing, and costs a login.
  if (!NAV || !Object.keys(NAV).length) {
    console.log('  SETUP  NOT CONFIGURED: NAV in tests/e2e/project.config.js is empty — monkey has no menu item ' +
      'to fuzz. Fill it from `mxcli -p <mpr> -c "describe navigation"` (key: [\'Group\', \'Item\'] or [\'Item\']); ' +
      'an app with no menu to fuzz runs verify-module.sh with --skip-monkey instead. Monkey NOT run: not measured.');
    process.exit(2);
  }
  if (navIsTemplate()) {
    console.log('  SETUP  NAV is the unedited sample from project.config.template.js — none of its menu ' +
      'captions are this app\'s. Fill NAV in tests/e2e/project.config.js from ' +
      '`mxcli -p <mpr> -c "describe navigation"` (ALLOW_TEMPLATE_NAV=1 if this app\'s menu really is the sample). ' +
      'Monkey NOT run: not measured.');
    process.exit(2);
  }

  // Before the browser (#929): a blank or placeholder credential would be submitted up to three
  // times, each rejected attempt counting toward the lockout, and the failed login then read as a
  // 'crash' finding (exit 1). It is not measured (exit 2). Older config.js: no function, no check.
  const credProblem = typeof loginCredentialProblem === 'function' ? loginCredentialProblem() : null;
  if (credProblem) {
    console.log(`  SETUP  credentials: ${credProblem}. Monkey NOT run: not measured. No login was attempted.`);
    process.exit(2);
  }

  const { browser, page } = await H.launchBrowser();
  const bucket = { jsErrors: [], http5xx: [], validation: [], pending: [] };
  installClientWatch(page, bucket);

  const li = await H.login(page);
  if (!li.ok) { finding('crash', '(login)', 'sign in', li.reason || 'failed'); await browser.close(); process.exit(1); }
  if (li.usedFallback) {
    // Not fatal for a crash net — admin can still crash the app — but it must be on
    // the record, because admin reaches pages a real user cannot and the coverage
    // therefore does not match the persona the journeys use.
    finding('info', '(login)', 'identity',
      `fell back to "${li.user}" instead of "${cfg.user}" — monkey coverage is admin's, not the persona's`);
  }

  const targets = Object.keys(NAV).filter(k => !ONLY || k === ONLY);
  if (ONLY && !targets.length) { console.error(`no NAV target "${ONLY}" — have: ${Object.keys(NAV).join(', ')}`); process.exit(3); }

  let anyTrace = false;
  const unreached = [];
  for (const key of targets) {
    // NAV entries are ['Item'] for top-level or ['Group', 'Item'] for nested —
    // navTo takes (page, parentTitle|null, childTitle).
    const nav = NAV[key];
    const [group, item] = nav.length === 1 ? [null, nav[0]] : nav;
    console.log(`\n=== ${key}`);
    const miss = await land(page, group, item);
    if (miss) { finding('info', key, 'not reached', `${miss} — target skipped, NOT fuzzed`); unreached.push(key); continue; }
    const n = Math.ceil(ROUNDS / targets.length);
    for (let i = 0; i < n; i++) {
      anyTrace = (await round(page, key, bucket)) || anyTrace;
      // A round that leaves no page behind would have every later round re-score the same
      // screen. Re-land; if that fails, say how much of the target went unfuzzed.
      if (!(await H.visibleWithin(page.locator('.mx-page').first(), 3000))
          && (await land(page, group, item))) {
        finding('info', key, 'lost', `no page after round ${i + 1} (at ${page.url()}) and re-landing failed — the remaining ${n - i - 1} round(s) NOT fuzzed`);
        break;
      }
    }
  }

  // Release the Mendix session before closing the browser: a closed browser does NOT free a seat,
  // and a trial licence caps live sessions (speed experiment E2: six login-and-close runs made
  // every later journey "Sign in failed"). Bounded, so a dead page cannot hang the exit.
  await Promise.race([H.logout(page).catch(() => false), new Promise(r => setTimeout(() => r(false), 5000))]);
  await browser.close();

  const crashes = findings.filter(f => f.severity === 'crash');
  const slowN = findings.filter(f => f.severity === 'slow').length;
  console.log('\n=== MONKEY SUMMARY ===');
  console.log(`  seed ${SEED} · ${findings.length} observations · ${crashes.length} crash-class · ${slowN} slow`);
  console.log(`  reached ${targets.length - unreached.length} of ${targets.length} target(s)${unreached.length ? ' — NOT reached: ' + unreached.join(', ') : ''}`);
  if (!anyTrace) {
    console.log('  ⚠ No spans were captured in ANY round. The OTel arm of the crash oracle');
    console.log('    never ran, so swallowed-error crashes could not have been detected.');
    console.log('    This run is a partial net, not a clean bill of health.');
  }
  console.log('  Read a clean run as "no unhandled crash on these inputs" and nothing more:');
  console.log('  scripted journeys, not fuzzing, are what find defects in this stack.');

  fs.mkdirSync(cfg.artifactsDir, { recursive: true });
  const out = path.join(cfg.artifactsDir, 'monkey-findings.json');
  fs.writeFileSync(out, JSON.stringify({
    capturedAt: new Date().toISOString(), seed: SEED, rounds: ROUNDS,
    configuredUser: cfg.user, actualUser: li.user, usedFallback: !!li.usedFallback,
    otelOracleRan: anyTrace, findings,
  }, null, 2));
  console.log(`  findings → ${path.relative(cfg.root, out)}`);

  const code = exitCode({ crashes: crashes.length, targets: targets.length, unreached: unreached.length });
  if (code === 2) console.log(`  SETUP  NAV: 0 of ${targets.length} target(s) reached — the menu captions in project.config.js ` +
    'do not match this app. Nothing was fuzzed: not measured (exit 2).');
  process.exit(code);
})().catch(e => { console.error('ERR', e.stack?.split('\n').slice(0, 8).join('\n')); process.exit(1); });
