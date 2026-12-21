#!/usr/bin/env bash
# test-loop-gitignore.sh: .claude/loop/ holds machine-local ledgers (lint, dispatch, look, verify) that
# close-task.sh, look-ledger.sh, ready.sh, ci-gates.sh and gate-check.sh all describe as git-ignored (#941).
# init-project.sh writes the .gitignore line for a new project, sync-project.sh adds it to a project that
# lacks it, and neither adds it twice. Fails on master before #941 (no script wrote the line).
# Usage: bash tests/wave2/test-loop-gitignore.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/loop-gitignore.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export MXTK_NO_GUIDE=1 MXTK_LEAKGUARD_DENYFILE="$WORK/deny"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL: $1"; }
GI="$WORK/p/.gitignore"
count() { grep -cE '^/?\.claude/loop/?$' "$GI"; }
strip() { sed -i.bak '/claude\/loop/d;/Machine-local loop ledgers/d' "$GI"; rm -f "$GI.bak"; }
mkdir "$WORK/p"; git -C "$WORK/p" init -q
bash "$ROOT/bin/init-project.sh" "$WORK/p" </dev/null >"$WORK/init.out" 2>&1
[ "$(count)" = 1 ] && ok "init: a new project ignores .claude/loop/" || bad "init: a new project ignores .claude/loop/ ($(count))"
mkdir -p "$WORK/p/.claude/loop/look"; echo row > "$WORK/p/.claude/loop/look/owed.tsv"
git -C "$WORK/p" check-ignore -q .claude/loop/look/owed.tsv && ok "init: git agrees a ledger file is ignored" || bad "init: git agrees"
git -C "$WORK/p" status --porcelain | grep -q 'claude/loop' && bad "init: .claude/loop/ still shows in git status" || ok "init: .claude/loop/ is not in git status"
strip
git -C "$WORK/p" check-ignore -q .claude/loop/look/owed.tsv && bad "setup: strip removed the line" || ok "setup: line stripped, ledger no longer ignored"
bash "$ROOT/bin/sync-project.sh" "$WORK/p" >"$WORK/sync.out" 2>&1
[ "$(count)" = 1 ] && ok "sync-project: adds the line to a project that lacks it" || bad "sync-project: adds the line ($(count))"
git -C "$WORK/p" check-ignore -q .claude/loop/look/owed.tsv && ok "sync-project: git agrees a ledger file is ignored" || bad "sync-project: git agrees"
bash "$ROOT/bin/sync-project.sh" "$WORK/p" >"$WORK/sync2.out" 2>&1
[ "$(count)" = 1 ] && ok "sync-project: a second run does not add it twice" || bad "sync-project: not twice ($(count))"
bash "$ROOT/bin/init-project.sh" "$WORK/p" </dev/null >"$WORK/init2.out" 2>&1
[ "$(count)" = 1 ] && ok "init: a re-run does not add it twice" || bad "init: not twice ($(count))"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
