#!/usr/bin/env bash
# Fixture for #893: gate-check Stage 4 NOTES (never fails, never prints the value) a build plan or module
# brief that writes a literal password; init-project.sh and sync-project.sh git-ignore .env.
# usage: tests/wave2/test-literal-password-note.sh /path/to/gate-check.sh
set -uo pipefail
GATE="${1:?usage: test-literal-password-note.sh /path/to/gate-check.sh}"
ROOT="$(cd "$(dirname "$GATE")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/litpw.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
HDR='| # | Kind | Step | Produces | Depends on | Skills | State |\n|---|---|---|---|---|---|---|\n'
BODY="$HDR| 1 | BUILD | 10-orders.mdl | | | none | |\n| 2 | HARNESS | bin/verify-module.sh Orders, then LOOK + CONFIRM | | 1 | none | |\n| 3 | HARNESS | process-coherence-pass.md on Orders | | | none | |\n| 4 | RUN | \`gate-check.sh <project> 5\` | | | none | |\n"
# plan <name> <extra line> [brief line] -> Stage 4 verdict line
plan() {
  local d="$WORK/$1"; mkdir -p "$d/knowledge-base/brd" "$d/architecture/modules/Orders"
  printf 'Toolkit commit: none\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n| 4 | Build plan approved | CONFIRMED | |\n' > "$d/PROJECT.md"
  printf '{"id":"F001","modules":["Core"],"useCases":[]}\n' > "$d/knowledge-base/brd/F001.brd.json"
  printf "# Plan\n\n$BODY\n%s\n" "$2" > "$d/architecture/build-plan.md"
  printf '# Orders brief\n\n%s\n' "${3:-}" > "$d/architecture/modules/Orders/module-brief.md"
  "$GATE" --no-html "$d" 2>&1 | grep '^Stage 4 ' | head -1
}
NOTE='literal password in'
V="$(plan clean 'Demo users: hq.user, ops.user.')"
case "$V" in *PASS*) case "$V" in *"$NOTE"*) bad "clean plan got the note: $V" ;; *) ok "a plan with no password is clean (and the fixture plan passes)" ;; esac ;; *) bad "fixture plan does not pass Stage 4: $V" ;; esac
for ok_line in 'Password: HashString' 'ConfirmPassword: String' 'ResetPassword: microflow' '- **Password:** HashString (hidden)' 'Test: login with password "wrong" is refused' 'Demo password: $DEMO_PASSWORD (in .env)' 'Demo password: ${DEMO_PASSWORD}' 'Demo password: DEMO_PASSWORD' "create demo user 'x' password '<project demo password>' (User);" 'The demo user password policy needs 12 characters.' 'A demo password is mandatory in the grammar.'; do
  V="$(plan okline "$ok_line")"; case "$V" in *"$NOTE"*) bad "false note on: $ok_line" ;; *) ok "no note: $ok_line" ;; esac
done
SECRET='Hq7!Lm2x'   # a fake sample, kept under 12 characters so it is not credential-shaped for the leak guard
for bad_line in "Demo password: $SECRET" "- admin password = \`$SECRET\`" "create demo user 'x' password '$SECRET' (User);" "**Password:** $SECRET" "Demo password \`$SECRET\`" "NewPassword: $SECRET"; do
  V="$(plan badline "$bad_line")"
  case "$V" in *"$NOTE"*build-plan.md*) case "$V" in *"$SECRET"*) bad "the note printed the value: $V" ;; *) ok "noted, value not printed: $bad_line" ;; esac ;; *) bad "literal not noted: $bad_line => $V" ;; esac
done
V="$(plan briefbad 'ok' "Demo password: $SECRET")"
case "$V" in *"$NOTE"*module-brief.md*) ok "a literal in a module brief is noted too" ;; *) bad "brief literal not noted: $V" ;; esac
V="$(plan notblock "Demo password: $SECRET")"; case "$V" in *PASS*) ok "a note never turns Stage 4 into a FAIL" ;; *) bad "note changed the verdict: $V" ;; esac
echo "== init / sync git-ignore .env =="
mkdir "$WORK/p"; git -C "$WORK/p" init -q
MXTK_NO_GUIDE=1 MXTK_LEAKGUARD_DENYFILE="$WORK/deny" bash "$ROOT/bin/init-project.sh" "$WORK/p" </dev/null >/dev/null 2>&1
git -C "$WORK/p" check-ignore -q .env && ok "init: .env is ignored" || bad "init: .env is ignored"
sed -i.bak '/^\.env$/d;/Local secrets/d' "$WORK/p/.gitignore"; rm -f "$WORK/p/.gitignore.bak"
bash "$ROOT/bin/sync-project.sh" "$WORK/p" >/dev/null 2>&1
git -C "$WORK/p" check-ignore -q .env && ok "sync: adds .env to a project that lacks it" || bad "sync: adds .env"
bash "$ROOT/bin/sync-project.sh" "$WORK/p" >/dev/null 2>&1
[ "$(grep -cE '^\.env$' "$WORK/p/.gitignore")" = 1 ] && ok "sync: a second run does not add it twice" || bad "sync: twice"
echo "passed $PASS, failed $FAIL"; [ "$FAIL" = 0 ]
