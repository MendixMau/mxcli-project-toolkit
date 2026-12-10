#!/usr/bin/env bash
# Usage: bash test-login-no-form.sh [path-to-helpers.js]
#
# Fixture for #859: login() reported the CONFIGURED user when the app opened already signed in.
# loginOnce() found no password field and a visible `.mx-page` and returned true ("submitted"),
# so login() returned { ok: true, user: cfg.user } although no credential was ever sent. On an
# app whose root auto-signs-in (anonymous access, or a dev auto-login as the administrator) every
# consumer — LOOK, design-audit rung 7, journeys' persona check, assertIdentity — then certified
# the app's own session as the configured persona. design-audit also read `!!login()`, which is
# always true (login() always returns an object), so its "could not sign in" FAULT never fired.
#
# Real Chromium, the page served by page.route() (no app). Three cases:
#   A  app shell at / and at /login.html     -> ok:false, noLogin, a reason naming /login.html;
#                                               user is not cfg.user
#   B  same, ALLOW_NO_LOGIN opted in         -> ok:true,  noLogin; user is not cfg.user
#   C  a login form that routes into the app -> ok:true,  user cfg.user, no noLogin (the control:
#      a project that logs in properly sees no change)
#   D  app shell at / (anonymous access), the form at /login.html -> ok:true as cfg.user: the
#      harness signs in through /login.html instead of failing (review of #886)
#   E  ALLOW_NO_LOGIN set, app shell at /, form at /login.html -> the opt-in is honoured
#      (ok, noLogin, not cfg.user): the /login.html fallback is skipped (re-review of #886)
# Skipped, and said so, where Playwright has no browser. Static checks on the consumers run anyway.

set -uo pipefail

SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/helpers.js"
if [ ! -f "$SUT" ]; then
  echo "SKIP: subject not found at $SUT"
  echo "SCORE: 0/0 — nothing to test"
  exit 0
fi
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
E2E="$(cd "$(dirname "$SUT")" && pwd)"
CFG="$E2E/project.config.template.js"
[ -f "$CFG" ] || CFG="$HERE/../../project-tests/e2e/project.config.template.js"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }

# helpers.js resolves a project at require time: an .mpr two levels up.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/login-no-form.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/e2e"; : > "$WORK/Fixture.mpr"
cp "$SUT" "$E2E/config.js" "$WORK/tests/e2e/"
cp "$CFG" "$WORK/tests/e2e/project.config.js"

IFS= read -r -d '' JS <<'JSEOF' || true
const H = require('./helpers.js');
const { cfg } = require('./config');
const SHELL = '<html><body><div class="mx-page"><h1>Home</h1></div></body></html>';
const FORM = '<html><body><form onsubmit="event.preventDefault(); location.href=\'/home\'">' +
  '<input id="usernameInput" type="text"><input id="passwordInput" type="password">' +
  '<button id="loginButton" type="submit">Sign in</button></form></body></html>';
// pages: path -> html; any other path is the app shell.
async function run(b, pages) {
  const ctx = await b.newContext(); const p = await ctx.newPage();
  await p.route('**/*', (r) => r.fulfill({ status: 200, contentType: 'text/html',
    body: pages[new URL(r.request().url()).pathname] || SHELL }));
  const li = await H.login(p);
  await ctx.close();
  return { ok: li.ok, noLogin: !!li.noLogin, asCfg: li.user === cfg.user, reason: !!li.reason,
           namesLoginHtml: /\/login\.html/.test(li.reason || '') };
}
(async () => {
  let pw = null; try { pw = require('playwright'); } catch (e) {}
  if (!pw) { console.log('REAL SKIP playwright not installed'); return; }
  let b; try { b = await pw.chromium.launch(); } catch (e) { console.log('REAL SKIP ' + String(e.message).split('\n')[0]); return; }
  cfg.allowNoLogin = false;
  console.log('A ' + JSON.stringify(await run(b, {})));
  cfg.allowNoLogin = true;
  console.log('B ' + JSON.stringify(await run(b, {})));
  cfg.allowNoLogin = false;
  console.log('C ' + JSON.stringify(await run(b, { '/': FORM })));
  console.log('D ' + JSON.stringify(await run(b, { '/login.html': FORM })));
  cfg.allowNoLogin = true;
  console.log('E ' + JSON.stringify(await run(b, { '/login.html': FORM })));
  cfg.allowNoLogin = false;
  await b.close();
})().then(() => process.exit(0));
JSEOF
OUT="$(cd "$WORK/tests/e2e" && printf '%s' "$JS" | APP_PORT=1 FALLBACK_USER= timeout 200 node - 2>&1)"
get() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p"; }
case "$(get REAL)" in
  SKIP*) echo "  skip — real-browser cases: $(get REAL)" ;;
  *)
    [ "$(get A)" = '{"ok":false,"noLogin":true,"asCfg":false,"reason":true,"namesLoginHtml":true}' ] \
      && ok "#859 A: app opened signed in, no form at / or /login.html -> login() fails with a reason naming /login.html, never reports the configured user" \
      || bad "#859 A: no-form session still reported as the configured user" "$(get A) | $(printf '%s\n' "$OUT" | tail -3)"
    [ "$(get B)" = '{"ok":true,"noLogin":true,"asCfg":false,"reason":true,"namesLoginHtml":false}' ] \
      && ok "#859 B: ALLOW_NO_LOGIN -> ok, marked noLogin, still not the configured user" \
      || bad "#859 B: ALLOW_NO_LOGIN opt-in" "$(get B)"
    [ "$(get C)" = '{"ok":true,"noLogin":false,"asCfg":true,"reason":false,"namesLoginHtml":false}' ] \
      && ok "#859 C: a real login form still signs in as the configured user (no new false red)" \
      || bad "#859 C: a proper login no longer reads ok" "$(get C) | $(printf '%s\n' "$OUT" | tail -3)"
    [ "$(get D)" = '{"ok":true,"noLogin":false,"asCfg":true,"reason":false,"namesLoginHtml":false}' ] \
      && ok "#859 D: anonymous landing at /, form at /login.html -> signs in there as the configured user" \
      || bad "#859 D: /login.html fallback did not sign in" "$(get D) | $(printf '%s\n' "$OUT" | tail -3)"
    [ "$(get E)" = '{"ok":true,"noLogin":true,"asCfg":false,"reason":true,"namesLoginHtml":false}' ] \
      && ok "#859 E: ALLOW_NO_LOGIN with a form at /login.html -> opt-in honoured, fallback skipped" \
      || bad "#859 E: ALLOW_NO_LOGIN not honoured when /login.html has a form" "$(get E)"
    ;;
esac

# Consumers: design-audit no longer reads `!!login()`; journey-runner gives no-login its own INVALID.
DA="$E2E/design-audit.js"; JR="$E2E/journey-runner.js"; CF="$E2E/config.js"
if [ -f "$DA" ]; then
  ! grep -qF '!!(await helpers.login(page))' "$DA" && grep -qF 'loggedIn = !!(li && li.ok);' "$DA" \
    && ok "#859 design-audit rung 7 reads li.ok, not the truthiness of login()'s object" \
    || bad "#859 design-audit still treats any login() result as signed in"
fi
if [ -f "$JR" ]; then
  grep -qF 'if (!li.ok && li.noLogin) {' "$JR" \
    && ok "#859 journey-runner records a no-login run as INVALID with its own reason" \
    || bad "#859 journey-runner has no no-login branch"
fi
grep -qF "allowNoLogin: false," "$CFG" \
  && ok "#859 project.config.template.js carries allowNoLogin (findable opt-in)" \
  || bad "#859 project.config.template.js has no allowNoLogin field"
grep -qF "A('[UI] logged in', li.ok, li.ok ? li.user : (li.reason || li.user));" "$SUT" \
  && ok "#859 assertIdentity shows the login-failure reason, not the placeholder user" \
  || bad "#859 assertIdentity still hides the failure reason"
grep -qF "allowNoLogin: process.env.ALLOW_NO_LOGIN === '1' || PROJ.allowNoLogin === true," "$CF" \
  && ok "#859 config.js: ALLOW_NO_LOGIN / project.config allowNoLogin is the opt-in" \
  || bad "#859 config.js has no allowNoLogin opt-in"

echo ""
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
