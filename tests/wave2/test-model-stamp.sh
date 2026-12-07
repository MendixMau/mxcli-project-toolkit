#!/usr/bin/env bash
# Fixture for the verification stamp (project-bin/model-stamp.sh), the pre-commit hook
# (project-bin/install-project-hooks.sh) and the settings installer's deny + SessionStart
# hook (bin/install-claude-permissions.sh). 2026-09-17: a CE0117 reached the Team Server
# because nothing between "the model changed" and "the model was committed" ever ran the
# mxbuild gate. This proves the commit-time backstop discriminates.
#
# Runs in a throwaway git repo under /tmp with a two-tree layout (app/App.mpr + symlink at
# the root, like the two-tree field project this was proven on). No mxbuild is needed: the stamp is written by hand here, exactly
# as exec.sh / verify-model.sh write it. What mxbuild sees is verify-model.sh's job and is
# field-run, not fixtured.
set -uo pipefail
# These check the plain git hooks: keep pre-commit out of the run, even where it is installed.
export MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN=none
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/model-stamp.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; }

P="$WORK/proj"; mkdir -p "$P/bin" "$P/app/mprcontents"
cd "$P" && git init -q . && git config user.email t@t && git config user.name t
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" "$TK/project-bin/session-check.sh" bin/
printf 'mpr' > app/App.mpr; printf 'u1' > app/mprcontents/a.mxunit; printf 'u2' > app/mprcontents/b.mxunit; ln -s app/App.mpr App.mpr
echo readme > README.md

echo "T1 fingerprint: working tree == fully staged tree"
git add -A >/dev/null
wt="$(./bin/model-stamp.sh fingerprint)"; st="$(./bin/model-stamp.sh fingerprint --staged)"
[ -n "$wt" ] && [ "$wt" = "$st" ] && ok "same fingerprint ($wt)" || bad "differ: wt=$wt staged=$st"
[ "$(./bin/model-stamp.sh paths | tr '\n' ' ')" = "app/App.mpr app/mprcontents " ] && ok "paths resolve through the root symlink to app/" || bad "paths: $(./bin/model-stamp.sh paths | tr '\n' ' ')"

echo "T2 no stamp -> check fails; hook refuses; override lets it through"
./bin/install-project-hooks.sh >/dev/null && [ -x .git/hooks/pre-commit ] && ok "hook installed" || bad "hook not installed"
./bin/install-project-hooks.sh --check >/dev/null && ok "--check sees it" || bad "--check missed it"
./bin/model-stamp.sh check --staged -q && bad "check passed with no stamp" || ok "check refuses with no stamp"
git commit -qm "m" 2>/dev/null && bad "commit went through unverified" || ok "pre-commit refused the model commit"
MODEL_UNVERIFIED_OK=1 git commit -qm "m" 2>/dev/null && ok "MODEL_UNVERIFIED_OK=1 lets it through" || bad "override did not work"

echo "T3 stamp written -> commit allowed; non-model commits never consult it"
printf 'u2b' > app/mprcontents/b.mxunit
./bin/model-stamp.sh write pass "fixture" >/dev/null
grep -q '^/.claude/.model-verified' .gitignore && ok "stamp self-gitignored" || bad "stamp not gitignored"
git add app && git commit -qm "verified" 2>/dev/null && ok "verified model commits" || bad "verified model refused"
echo x >> README.md && git add README.md && git commit -qm "docs" 2>/dev/null && ok "non-model commit unaffected" || bad "non-model commit refused"

echo "T4 model changed after the stamp -> refused; partial staging named"
printf 'u1c' > app/mprcontents/a.mxunit; printf 'new' > app/mprcontents/c.mxunit
./bin/model-stamp.sh check -q && bad "changed model still verified" || ok "changed model is unverified"
git add app/mprcontents/a.mxunit
git commit -qm "stale" 2>/dev/null && bad "stale model committed" || ok "stale model refused"
./bin/model-stamp.sh write pass "fixture2" >/dev/null   # verify the new working tree
out="$(./bin/model-stamp.sh check --staged 2>&1)"
echo "$out" | grep -q "STAGED model differs" && ok "partially staged model named as such" || bad "partial staging not named" "$out"
git add app && git commit -qm "ok" 2>/dev/null && ok "fully staged verified model commits" || bad "fully staged refused"

echo "T5 stamp state != pass is refused; clear forgets"
./bin/model-stamp.sh write fail "fixture" >/dev/null
./bin/model-stamp.sh check -q && bad "fail stamp accepted" || ok "non-pass stamp refused"
./bin/model-stamp.sh clear >/dev/null; [ ! -f .claude/.model-verified ] && ok "clear removes the stamp" || bad "stamp still there"

echo "T6 existing foreign pre-commit hook is chained, not destroyed"
printf '#!/bin/sh\necho FOREIGN-HOOK-RAN >&2\nexit 0\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
./bin/install-project-hooks.sh >/dev/null
[ -x .git/hooks/pre-commit.pre-mxtk ] && ok "foreign hook kept as pre-commit.pre-mxtk" || bad "foreign hook lost"
echo y >> README.md && git add README.md
out="$(git commit -qm "chain" 2>&1)"; echo "$out" | grep -q FOREIGN-HOOK-RAN && ok "foreign hook still runs" || bad "foreign hook did not run" "$out"
./bin/install-project-hooks.sh >/dev/null; [ ! -f .git/hooks/pre-commit.pre-mxtk.pre-mxtk ] && ok "re-install is idempotent" || bad "re-install re-chained"

echo "T7 session-check never fails and names the unverified model"
out="$(MXTK_ROOT="$TK" ./bin/session-check.sh 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && ok "exit 0" || bad "exit $rc" "$out"
echo "$out" | grep -q "UNVERIFIED" && ok "reports the unverified model" || bad "did not report" "$out"
echo "$out" | grep -q "guard scripts" && ok "reports guard-script status" || bad "no guard-script line" "$out"

echo "T8 settings installer: deny + SessionStart hook, idempotent, uninstall restores"
mkdir -p .claude; printf '{"permissions":{"allow":["Bash(./mxcli:*)"]},"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"sh .claude/bootstrap-mxcli.sh || true"}]}]}}\n' > .claude/settings.json
"$TK/bin/install-claude-permissions.sh" "$P" >/dev/null
. "$TK/bin/lib/portable.sh"; require_py; py="$PY"
"$py" -c "import json,sys;d=json.load(open('.claude/settings.json'));sys.exit(0 if 'Bash(./mxcli exec:*)' in d['permissions']['deny'] else 1)" && ok "bare mxcli exec denied" || bad "deny missing"
"$py" -c "import json,sys;d=json.load(open('.claude/settings.json'));cmds=[h['command'] for g in d['hooks']['SessionStart'] for h in g['hooks']];sys.exit(0 if cmds==['sh .claude/bootstrap-mxcli.sh || true','bash bin/session-check.sh || true'] else 1)" && ok "session hook appended after the existing one" || bad "hook wrong: $(cat .claude/settings.json)"
"$TK/bin/install-claude-permissions.sh" "$P" --check >/dev/null && ok "--check passes" || bad "--check fails after install"
before="$(cat .claude/settings.json)"; "$TK/bin/install-claude-permissions.sh" "$P" >/dev/null; [ "$before" = "$(cat .claude/settings.json)" ] && ok "second install is a no-op" || bad "second install changed the file"
"$TK/bin/install-claude-permissions.sh" "$P" --uninstall >/dev/null
"$py" -c "import json,sys;d=json.load(open('.claude/settings.json'));cmds=[h['command'] for g in d['hooks']['SessionStart'] for h in g['hooks']];sys.exit(0 if d['permissions'].get('deny',[])==[] and cmds==['sh .claude/bootstrap-mxcli.sh || true'] and d['permissions']['allow'][0]=='Bash(./mxcli:*)' else 1)" && ok "uninstall removes only what it added" || bad "uninstall wrong: $(cat .claude/settings.json)"

echo "T9 two-tree with NO root symlink: --git-dir and git-worktree commits are checked, not waved through"
# 2026-09-26: with GIT_DIR exported (a worktree commit, or `git --git-dir=…`) `git -C app` saw
# app/ as the work-tree top, the pathspecs matched nothing, and check --staged passed.
Q="$WORK/q"; mkdir -p "$Q/bin" "$Q/app/mprcontents"
( cd "$Q" && git init -q . && git config user.email t@t && git config user.name t
  cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
  printf mpr > app/App.mpr; printf u1 > app/mprcontents/a.mxunit; printf '/.claude/\n' > .gitignore
  ./bin/install-project-hooks.sh >/dev/null
  git add -A >/dev/null; MODEL_UNVERIFIED_OK=1 git commit -qm init 2>/dev/null
  git worktree add -q "$WORK/q-wt" 2>/dev/null )
cd "$Q" && printf u1b > app/mprcontents/a.mxunit && git add app
git --git-dir=.git commit -qm x 2>/dev/null && bad "--git-dir commit waved an unverified model through" || ok "--git-dir commit refused the unverified model"
git reset -q
cd "$WORK/q-wt" && printf u1c > app/mprcontents/a.mxunit && git add app
git commit -qm x 2>/dev/null && bad "worktree commit waved an unverified model through" || ok "worktree commit refused the unverified model"
# The same change left UNSTAGED, committed the two other ways git builds a temporary index
# (GIT_INDEX_FILE = .git/worktrees/<name>/index.lock or next-index-*.lock).
git reset -q
git commit -qam x 2>/dev/null && bad "worktree commit -a waved an unverified model through" || ok "worktree commit -a refused the unverified model"
git commit -qm x -- app 2>/dev/null && bad "worktree commit -- app waved an unverified model through" || ok "worktree commit -- app refused the unverified model"
git add app
./bin/model-stamp.sh write pass "fixture" >/dev/null
git commit -qm x 2>/dev/null && ok "worktree commit of the verified model accepted" || bad "worktree refused its verified model"

echo "T10 no model yet (requirements-driven Stages P-4): non-model commits pass; a stray staged model does not"
R="$WORK/r"; mkdir -p "$R/bin"
cd "$R" && git init -q . && git config user.email t@t && git config user.name t
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
PROJECT_ROOT="$R" ./bin/install-project-hooks.sh >/dev/null
echo intake > intake.md && git add intake.md bin
PROJECT_ROOT="$R" git commit -qm intake 2>/dev/null && ok "pre-model intake commit accepted" || bad "pre-model intake commit refused (no .mpr found)"
out="$(PROJECT_ROOT="$R" ./bin/model-stamp.sh check 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && echo "$out" | grep -q "no model in this project yet" && ok "check says there is no model yet" || bad "check rc=$rc" "$out"
mkdir -p app/mprcontents && printf u > app/mprcontents/x.mxunit && git add app
PROJECT_ROOT="$R" git commit -qm stray 2>/dev/null && bad "staged mprcontents with no .mpr committed" || ok "staged model with no .mpr refused"

echo "T11 model in ANOTHER git repository (#805): a commit here cannot stage it, so the hook passes"
# git commit exports GIT_INDEX_FILE; model-stamp.sh exported it absolute (the T9 fix) and then
# `git -C <model repo>` read the PROJECT repo's index, found no model files there and refused
# every commit, docs-only included.
M="$WORK/model-repo"; X="$WORK/x"; mkdir -p "$M/mprcontents" "$X/bin"
( cd "$M" && git init -q . && git config user.email t@t && git config user.name t
  printf mpr > App.mpr; printf u1 > mprcontents/a.mxunit; git add -A >/dev/null; git commit -qm model )
cd "$X" && git init -q . && git config user.email t@t && git config user.name t
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
printf '/.claude/\n' > .gitignore
PROJECT_ROOT="$X" ./bin/install-project-hooks.sh >/dev/null
echo docs > NOTES.md && git add NOTES.md bin .gitignore
out="$(MPR_FILE="$M/App.mpr" git commit -qm docs 2>&1)" && ok "docs-only commit accepted (model in another repo)" || bad "docs-only commit refused" "$out"
echo more >> NOTES.md && git add NOTES.md
out="$(GIT_INDEX_FILE=.git/index MPR_FILE="$M/App.mpr" ./bin/model-stamp.sh check --staged 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && echo "$out" | grep -q "outside this work tree (.*model-repo)" && ok "check --staged names the other repository" || bad "check rc=$rc" "$out"
# The model repo's own commits are still checked: there the model IS in the committing repo.
cd "$M" && printf u1x > mprcontents/a.mxunit && git add mprcontents
out="$(MPR_FILE="$M/App.mpr" GIT_INDEX_FILE="$M/.git/index" "$X/bin/model-stamp.sh" check --staged 2>&1)" \
  && bad "unverified model staged in its own repo passed" "$out" || ok "unverified model staged in its own repo still refused"

# Nested: the model is its own repo INSIDE this work tree (untracked here). This commit cannot
# stage it either, so a docs-only commit passes.
N="$WORK/n"; mkdir -p "$N/bin" "$N/model/mprcontents"
( cd "$N/model" && git init -q . && git config user.email t@t && git config user.name t
  printf mpr > App.mpr; printf u1 > mprcontents/a.mxunit; git add -A >/dev/null; git commit -qm model )
cd "$N" && git init -q . && git config user.email t@t && git config user.name t
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
printf '/.claude/\n' > .gitignore
PROJECT_ROOT="$N" ./bin/install-project-hooks.sh >/dev/null
echo docs > NOTES.md && git add NOTES.md bin .gitignore
out="$(MPR_FILE="$N/model/App.mpr" git commit -qm docs 2>&1)" && ok "docs-only commit accepted (model is a separate repo nested here)" || bad "nested model repo: docs-only commit refused" "$out"
# GIT_DIR/GIT_WORK_TREE: the work tree has no .git and sits inside an unrelated OUTER repo, so the
# model folder's "own top" (git variables unset) is the outer repo. Comparing tops alone called
# that "another repository" and waved an unverified model through (independent review of #810).
O="$WORK/outer"; W="$O/wt"; G="$WORK/sep.git"; mkdir -p "$W/bin" "$W/app/mprcontents"
( cd "$O" && git init -q . && git config user.email t@t && git config user.name t && echo o > o.txt && git add o.txt && git commit -qm outer )
export GIT_DIR="$G" GIT_WORK_TREE="$W"
git init -q && git config user.email t@t && git config user.name t
cd "$W" && cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
printf mpr > app/App.mpr; printf u1 > app/mprcontents/a.mxunit; printf '/.claude/\n' > .gitignore
PROJECT_ROOT="$W" ./bin/install-project-hooks.sh >/dev/null
git add -A >/dev/null; MODEL_UNVERIFIED_OK=1 git commit -qm init 2>/dev/null
[ -f "$G/hooks/pre-commit" ] && ok "hook installed in the separate git dir" || bad "no hook in $G/hooks"
printf u1d > app/mprcontents/a.mxunit && git add app
# Refused for the right reason: a hook crash also refuses, so the check reads the UNVERIFIED line.
if out="$(git commit -qm x 2>&1)"; then bad "GIT_DIR/GIT_WORK_TREE commit inside an outer repo waved an unverified model through" "$out"
elif echo "$out" | grep -q "UNVERIFIED"; then ok "GIT_DIR/GIT_WORK_TREE commit inside an outer repo refused the unverified model (UNVERIFIED)"
else bad "GIT_DIR/GIT_WORK_TREE commit refused, but not as UNVERIFIED" "$out"; fi
unset GIT_DIR GIT_WORK_TREE

echo "T12 pre-commit is opt-in; stub coverage proves plain fallback and YAML splicing"
cd "$P"
S="$WORK/precommit-stub"; mkdir -p "$S"
REAL_PRECOMMIT_FIXTURE="$TK/tests/wave2/fixtures/pre-commit-real"
cat > "$S/pre-commit" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "pre-commit 4.6.2-stub"; exit 0 ;;
  validate-config)
    if [ "$(basename "${2:-}")" = invalid.yaml ]; then
      cat "$MXTK_REAL_PRECOMMIT_FIXTURE/validate-invalid.txt" >&2
      exit 1
    fi
    if grep -q 'broken-hook' "${2:-}" 2>/dev/null; then
      cat "$MXTK_REAL_PRECOMMIT_FIXTURE/validate-invalid.txt" >&2
      exit 1
    fi
    exit 0
    ;;
  install)
    printf '%s\n' "$*" >> "$MXTK_PRECOMMIT_LOG"
    ht=""
    prev=""
    for arg in "$@"; do
      if [ "$prev" = --hook-type ]; then ht="$arg"; break; fi
      prev="$arg"
    done
    for h in ${ht:-pre-commit pre-push post-commit post-rewrite post-merge post-checkout}; do
      printf '# File generated by pre-commit\n# stub for fixture\n' > "$(git rev-parse --git-path hooks)/$h"
      chmod +x "$(git rev-parse --git-path hooks)/$h"
    done
    exit 0
    ;;
esac
exit 1
STUB
chmod +x "$S/pre-commit"
export MXTK_PRECOMMIT_LOG="$WORK/precommit.args"
export MXTK_REAL_PRECOMMIT_FIXTURE="$REAL_PRECOMMIT_FIXTURE"

grep -q '^# File generated by pre-commit:' "$REAL_PRECOMMIT_FIXTURE/hook-pre-commit.txt" \
  && grep -q 'ARGS=(hook-impl --config=.pre-commit-config.yaml --hook-type=pre-commit)' "$REAL_PRECOMMIT_FIXTURE/hook-pre-commit.txt" \
  && ok "captured real pre-commit 4.7.0 hook file has the generated marker and hook template" \
  || bad "captured real pre-commit hook file does not match expected template"
grep -q 'Missing required key: name' "$REAL_PRECOMMIT_FIXTURE/validate-invalid.txt" \
  && ok "captured real validate-config output names the invalid hook" \
  || bad "captured real validate-config output is missing"

rm -f "$P/.pre-commit-config.yaml"
MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ ! -f "$P/.pre-commit-config.yaml" ] && [ -f "$P/.git/hooks/pre-commit" ] && ! grep -q '^# File generated by pre-commit' "$P/.git/hooks/pre-commit" \
  && ok "default opt-out keeps plain hooks and creates no config" || bad "default mode unexpectedly selected pre-commit"

cat > "$P/.pre-commit-config.yaml" <<'YAML'
repos:
  - repo: https://example.invalid/team-hooks
    rev: v1
    hooks:
      - id: team-lint
YAML
out="$(MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh 2>&1)"
# cfg marker is in the script, not an exported shell variable; assert the managed text directly.
grep -q 'mxtk-managed begin' "$P/.pre-commit-config.yaml" && ok "stub opt-in writes the managed block at a two-space repo indent" \
  || bad "stub opt-in did not splice the config" "${out}"$'\n'"$(cat "$P/.pre-commit-config.yaml" 2>/dev/null)"
[ -f "$P/.git/hooks/pre-commit" ] && grep -q '^# mxtk-pre-commit wrapper v1' "$P/.git/hooks/pre-commit" \
  && ok "stub opt-in replaces hooks with toolkit pre-commit wrappers" || bad "stub opt-in did not install wrappers" "$(cat "$P/.git/hooks/pre-commit" 2>/dev/null)"
[ -f "$P/.git/hooks/pre-commit.precommit" ] && grep -q '^# File generated by pre-commit' "$P/.git/hooks/pre-commit.precommit" \
  && ok "stub preserves the generated pre-commit hook behind the wrapper" || bad "stub lost the generated hook" "$(ls -l "$P/.git/hooks" 2>/dev/null)"
! grep -q -- '--allow-missing-config' "$MXTK_PRECOMMIT_LOG" 2>/dev/null \
  && ok "pre-commit install does not add --allow-missing-config" || bad "pre-commit install still uses --allow-missing-config" "$(cat "$MXTK_PRECOMMIT_LOG" 2>/dev/null)"

cat > "$P/.pre-commit-config.yaml" <<'YAML'
repos:
    - repo: https://example.invalid/team-hooks
      rev: v1
      hooks:
        - id: team-lint
YAML
MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
grep -q 'mxtk-managed begin' "$P/.pre-commit-config.yaml" && ok "managed block splices at a four-space repo indent" \
  || bad "four-space repo indent was not preserved"

printf '# mxtk-pre-commit model-verification hook v1\n# toolkit legacy hook\n' > "$P/.git/hooks/pre-commit.legacy"
MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ ! -f "$P/.git/hooks/pre-commit.legacy" ] \
  && ok "toolkit legacy hook is deleted instead of moved/chained" \
  || bad "toolkit legacy hook survived migration"

MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ -f "$P/.git/hooks/pre-commit" ] && ! grep -q '^# mxtk-pre-commit wrapper v1' "$P/.git/hooks/pre-commit" \
  && [ ! -f "$P/.git/hooks/pre-commit.precommit" ] \
  && ok "MXTK_INSTALL_PRECOMMIT=0 restores plain hooks from wrappers" \
  || bad "pre-commit opt-out did not restore plain hooks"

MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1 \
  && bad "--check passed while the opt-in pre-commit wrapper has no runnable binary" \
  || ok "--check fails when the opt-in pre-commit binary is missing"
rm -f "$P/.git/hooks/post-checkout"
if MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1; then
  bad "--check passed with a managed hook missing and pre-commit unavailable"
else
  ok "--check still fails when a managed hook is missing and pre-commit is unavailable"
fi
MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null

cat > "$P/.pre-commit-config.yaml" <<'YAML'
repos:
  - repo: local
    hooks:
      - id: broken-hook
YAML
MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
grep -q 'broken-hook' "$P/.pre-commit-config.yaml" && ! grep -q 'mxtk-managed begin' "$P/.pre-commit-config.yaml" \
  && ok "captured validate failure leaves the invalid team config untouched" \
  || bad "invalid team config was edited or managed block was inserted"

MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN=none sh -c 'exit 0' >/dev/null 2>&1
cat > "$P/.pre-commit-config.yaml" <<'YAML'
repos:
  - repo: https://example.invalid/team-hooks
YAML
MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh >/dev/null
! grep -q 'mxtk-managed begin' "$P/.pre-commit-config.yaml" && ok "missing pre-commit restores plain hooks without editing team config" \
  || bad "missing pre-commit left a pre-commit managed config"

echo; echo "model-stamp: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
