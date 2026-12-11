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

echo "T12 pre-commit is opt-in: stub pre-commit covers the wrapper, --run, both YAML indents and every fallback"
# The plain-hook tests above export MXTK_PRECOMMIT_BIN=none; the wrapper honours it at commit time,
# so T12 passes it only where it means "pre-commit is missing", and restores it at the end.
unset MXTK_PRECOMMIT_BIN MXTK_INSTALL_PRECOMMIT
S="$WORK/precommit-stub"; mkdir -p "$S"
REAL_PRECOMMIT_FIXTURE="$TK/tests/wave2/fixtures/pre-commit-real"
# hook-impl behaves like pre-commit's: reads git's stdin itself (passing none on), runs the mxtk entry
# (--run <type>, no arguments) with the environment it was given. STUB_MUTATE=1 changes the unstaged
# model while "the hooks run", the way a stash that is not put back exactly would.
cat > "$S/pre-commit" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "pre-commit 4.6.2-stub"; exit 0 ;;
  validate-config)
    if grep -q 'broken-hook' "${2:-}" 2>/dev/null; then cat "$MXTK_REAL_PRECOMMIT_FIXTURE/validate-invalid.txt" >&2; exit 1; fi
    exit 0 ;;
  install) echo "install $*" >> "$MXTK_PRECOMMIT_LOG"; exit 0 ;;
  hook-impl)
    t=""; for a in "$@"; do case "$a" in --hook-type=*) t="${a#--hook-type=}" ;; esac; done
    echo "hook-impl $t" >> "$MXTK_PRECOMMIT_LOG"
    cat > "$MXTK_PRECOMMIT_LOG.stdin.$t"
    legacy=".git/hooks/$t.legacy"
    if [ -f "$legacy" ] && [ -z "${PRE_COMMIT_RUNNING_LEGACY:-}" ]; then
      PRE_COMMIT_RUNNING_LEGACY=1 bash "$legacy" "$@" < /dev/null
      exit $?
    fi
    if [ -n "${PRE_COMMIT_RUNNING_LEGACY:-}" ]; then
      echo "pre-commit: $t hook is installed in migration mode" >&2
      exit 1
    fi
    [ -n "${STUB_MUTATE:-}" ] && printf 'lost' > app/App.mpr
    bash bin/install-project-hooks.sh --run "$t" < /dev/null 2> "$MXTK_PRECOMMIT_LOG.stderr.$t"; exit $? ;;
esac
exit 1
STUB
chmod +x "$S/pre-commit"
export MXTK_PRECOMMIT_LOG="$WORK/precommit.log" MXTK_REAL_PRECOMMIT_FIXTURE="$REAL_PRECOMMIT_FIXTURE"
on()  { MXTK_INSTALL_PRECOMMIT=1 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh "$@"; }
WRAP='^# mxtk-precommit-wrapper v1'; MARK_RE='# mxtk-model-stamp hook v1'

grep -q '^# File generated by pre-commit:' "$REAL_PRECOMMIT_FIXTURE/hook-pre-commit.txt" \
  && grep -q 'ARGS=(hook-impl --config=.pre-commit-config.yaml --hook-type=pre-commit)' "$REAL_PRECOMMIT_FIXTURE/hook-pre-commit.txt" \
  && grep -q 'ARGS+=(--hook-dir "$HERE" -- "$@")' "$REAL_PRECOMMIT_FIXTURE/hook-pre-commit.txt" \
  && ok "captured real pre-commit hook file calls hook-impl with the arguments the wrapper uses" \
  || bad "captured real pre-commit hook file does not match the wrapper's hook-impl call"
grep -q 'Missing required key: name' "$REAL_PRECOMMIT_FIXTURE/validate-invalid.txt" \
  && ok "captured real validate-config output names the invalid hook" || bad "captured real validate-config output is missing"

Q="$WORK/fw"; mkdir -p "$Q/bin" "$Q/app/mprcontents"
cd "$Q" && git init -q . && git config user.email t@t && git config user.name t
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
printf 'mpr' > app/App.mpr; printf 'u1' > app/mprcontents/a.mxunit; echo readme > README.md
git add -A && git commit -qm init --no-verify

MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ ! -f .pre-commit-config.yaml ] && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && ok "default keeps plain hooks and writes no config" || bad "default mode selected pre-commit"
printf '#!/bin/sh\necho TEAM-PRE-COMMIT-RAN >&2\n' > .git/hooks/pre-commit.pre-mxtk; chmod +x .git/hooks/pre-commit.pre-mxtk

cat > .pre-commit-config.yaml <<'YAML'
repos:
  - repo: https://example.invalid/team-hooks
    rev: v1
    hooks:
      - id: team-lint
YAML
out="$(on 2>&1)"
grep -q '^  # mxtk-managed begin v1' .pre-commit-config.yaml && grep -q '^  - repo: local' .pre-commit-config.yaml \
  && grep -q '^      - id: mxtk-pre-commit' .pre-commit-config.yaml && grep -q 'team-lint' .pre-commit-config.yaml \
  && ok "managed block splices at the file's two-space indent, team hook kept" || bad "two-space splice wrong" "$out"$'\n'"$(cat .pre-commit-config.yaml)"
n=0; for h in pre-commit pre-push post-commit post-rewrite post-merge post-checkout; do grep -q "$WRAP" ".git/hooks/$h" && n=$((n+1)); done
[ "$n" = 6 ] && ok "all 6 hook types are the toolkit wrapper (6/6)" || bad "only $n/6 hooks are the wrapper"
! grep -q '^install' "$MXTK_PRECOMMIT_LOG" 2>/dev/null && ok "pre-commit install is never called (the wrapper owns .git/hooks)" || bad "pre-commit install was called" "$(cat "$MXTK_PRECOMMIT_LOG")"
grep -q "^# mxtk-pc: bin $S/pre-commit\$" .git/hooks/pre-commit && ok "wrapper records the pre-commit it was installed with" || bad "wrapper has no mxtk-pc line"
MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh --check >/dev/null 2>&1 && ok "--check passes in pre-commit mode" || bad "--check fails in a correct pre-commit install"
git add .pre-commit-config.yaml && git commit -qm cfg 2>/dev/null

echo docs >> README.md; git add README.md; out="$(git commit -qm docs 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" && grep -q 'TEAM-PRE-COMMIT-RAN' <<<"$out" \
  && ok "commit runs the team hook (.pre-mxtk) first, then pre-commit hook-impl" || bad "commit through the wrapper failed (rc=$rc)" "$out"
printf 'mpr2' > app/App.mpr; git add app/App.mpr
git commit -qm m >/dev/null 2>&1 && bad "wrapper let an unverified model commit through" \
  || { grep -q 'commit refused' "$MXTK_PRECOMMIT_LOG.stderr.pre-commit" && ok "--run pre-commit, via hook-impl, refuses the unverified model" || bad "refused, but not by the toolkit's hook" "$(cat "$MXTK_PRECOMMIT_LOG.stderr.pre-commit")"; }
git reset -q app/App.mpr
git show HEAD:app/App.mpr > app/App.mpr

echo "T12b the wrapper hands git's pre-push refs to pre-commit and to --run (a push of 2 branches)"
git init -q --bare "$WORK/remote.git"; git remote add origin "$WORK/remote.git"; git branch b2
git push -q origin HEAD:refs/heads/main b2 2>/dev/null
[ "$(grep -c ' 0000000000000000000000000000000000000000$' "$MXTK_PRECOMMIT_LOG.stdin.pre-push" 2>/dev/null)" = 2 ] \
  && ok "pre-commit received git's stdin: both pushed refs (2/2)" || bad "pre-push stdin not passed on" "$(cat "$MXTK_PRECOMMIT_LOG.stdin.pre-push" 2>/dev/null)"
! grep -q 'did not reach this hook' "$MXTK_PRECOMMIT_LOG.stderr.pre-push" && ok "--run pre-push read the refs from MXTK_HOOK_INPUT (no fallback warning)" \
  || bad "--run pre-push did not get the refs" "$(cat "$MXTK_PRECOMMIT_LOG.stderr.pre-push")"
out="$(bash bin/install-project-hooks.sh --run pre-push origin x 2>&1 </dev/null)"
grep -q 'did not reach this hook' <<<"$out" && ok "--run pre-push with no saved input warns and checks every local branch" || bad "no fallback warning" "$out"
z=0000000000000000000000000000000000000000
printf 'a1 %s a2 %s\n' "$(git rev-parse HEAD)" "$(git rev-parse HEAD)" > "$WORK/rw"
out="$(MXTK_HOOK_INPUT="$WORK/rw" MXTK_HOOK_INPUT_TYPE=pre-push bash bin/install-project-hooks.sh --run post-rewrite rebase 2>&1 </dev/null)"
grep -q 'did not reach this hook' <<<"$out" && ok "saved input is only used by the hook type it was saved for" || bad "post-rewrite used pre-push's input" "$out"

echo "T12c never locked out: no pre-commit, no config, no managed block -> the plain hook runs"
printf 'mpr3' > app/App.mpr; git add app/App.mpr
out="$(MXTK_PRECOMMIT_BIN=none git commit -qm m 2>&1)" && bad "no-pre-commit fallback let an unverified model through" "$out" \
  || { grep -q 'pre-commit not found' <<<"$out" && grep -q 'commit refused' <<<"$out" && ok "pre-commit missing at commit time: one warning, plain hook refuses the model" || bad "no-pre-commit fallback wrong" "$out"; }
mv .pre-commit-config.yaml "$WORK/cfg.keep"
out="$(git commit -qm m 2>&1)" && bad "no-config fallback let an unverified model through" "$out" \
  || { grep -q 'no .pre-commit-config.yaml on this branch' <<<"$out" && grep -q 'commit refused' <<<"$out" && ok "branch with no config: plain hook still refuses the model" || bad "no-config fallback wrong" "$out"; }
printf 'repos:\n  - repo: https://example.invalid/team-hooks\n    rev: v1\n    hooks:\n      - id: team-lint\n' > .pre-commit-config.yaml
out="$(git commit -qm m 2>&1)" && bad "config without the managed block let an unverified model through" "$out" \
  || { grep -q 'incomplete mxtk-managed hook block' <<<"$out" && grep -q 'commit refused' <<<"$out" && ok "config without the managed block: the toolkit hook runs outside pre-commit and refuses" || bad "no-block fallback wrong" "$out"; }
mv "$WORK/cfg.keep" .pre-commit-config.yaml; git reset -q app/App.mpr

echo "T12d unstaged model changes survive hooks; a later hook mutation is still detected"
printf 'unstaged-edit' > app/App.mpr; echo more >> README.md; git add README.md
head_before="$(git rev-parse HEAD)"
out="$(git commit -qm unstaged-model 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(git rev-parse HEAD)" != "$head_before" ] && [ "$(cat app/App.mpr)" = unstaged-edit ] \
  && ok "unstaged model remains unchanged while the docs commit passes through pre-commit" \
  || bad "pre-commit did not preserve the unstaged model (rc=$rc)" "$out"
git checkout -q -- app/App.mpr
echo mutation >> README.md; git add README.md
head_before="$(git rev-parse HEAD)"
out="$(STUB_MUTATE=1 git commit -qm hook-mutates-model 2>&1)"; rc=$?
[ "$rc" != 0 ] && [ "$(git rev-parse HEAD)" = "$head_before" ] && grep -q 'commit stopped: your unstaged model changes' <<<"$out" \
  && ok "model mutation during hook-impl is still detected and stops the commit" || bad "post-hook model mutation not caught (rc=$rc)" "$out"
git checkout -q -- app/App.mpr
echo docs-only >> README.md; git add README.md
out="$(git commit -qm clean-model 2>&1)"; rc=$?
[ "$rc" = 0 ] && ! grep -q 'unstaged model changes' <<<"$out" \
  && ok "clean model commits still go through pre-commit" || bad "clean-model commit failed (rc=$rc)" "$out"

echo "T12e four-space indent, missing pre-commit, opting out, an earlier pre-commit install"
cat > .pre-commit-config.yaml <<'YAML'
repos:
    - repo: https://example.invalid/team-hooks
      rev: v1
      hooks:
        - id: team-lint
YAML
on >/dev/null
grep -q '^    # mxtk-managed begin v1' .pre-commit-config.yaml && grep -q '^    - repo: local' .pre-commit-config.yaml \
  && grep -q '^        - id: mxtk-pre-commit' .pre-commit-config.yaml \
  && ok "managed block splices at the file's four-space indent" || bad "four-space indent not kept" "$(cat .pre-commit-config.yaml)"
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1 \
  && bad "--check passed in pre-commit mode with pre-commit missing" || ok "--check fails when the hooks use pre-commit and it is missing"
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh >/dev/null
grep -q "^$MARK_RE" .git/hooks/pre-commit && ! grep -q "$WRAP" .git/hooks/pre-push && grep -q 'mxtk-managed begin' .pre-commit-config.yaml \
  && [ -x .git/hooks/pre-commit.pre-mxtk ] && ok "install with pre-commit missing restores plain hooks, keeps config and team hook" || bad "plain hooks not restored" "$(head -2 .git/hooks/pre-commit)"
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1 && ok "--check passes again after that restore (sync converges)" || bad "--check still fails after restore"
on >/dev/null; MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
grep -q "^$MARK_RE" .git/hooks/pre-commit && [ -f .pre-commit-config.yaml ] \
  && ok "MXTK_INSTALL_PRECOMMIT=0 on an opted-in clone goes back to plain hooks, config kept" || bad "=0 did not opt out"
for h in pre-commit post-merge; do printf '# File generated by pre-commit\n' > ".git/hooks/$h"; done
rm -f .git/hooks/pre-commit.pre-mxtk
cat > .git/hooks/pre-commit.legacy <<'HOOK'
#!/usr/bin/env bash
# mxtk-model-stamp hook v1
exit 99
HOOK
chmod +x .git/hooks/pre-commit.legacy
printf '#!/bin/sh\nexit 0\n' > .git/hooks/post-merge.legacy; chmod +x .git/hooks/post-merge.legacy
on >/dev/null
grep -q "$WRAP" .git/hooks/post-merge && [ -x .git/hooks/post-merge.pre-mxtk ] && [ ! -e .git/hooks/post-merge.legacy ] \
  && [ ! -e .git/hooks/pre-commit.legacy ] && [ ! -e .git/hooks/pre-commit.pre-mxtk ] \
  && ok "pre-commit migration deletes a toolkit-owned .legacy and preserves a team .legacy" || bad "earlier pre-commit install not migrated" "$(ls .git/hooks)"
pc_before="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
printf 'post-migration commit\n' >> README.md; git add README.md
out="$(git commit -qm migrated 2>&1)"; rc=$?
pc_after="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
[ "$rc" = 0 ] && [ "$pc_after" -gt "$pc_before" ] \
  && ok "a commit completes after removing the toolkit-owned .legacy" || bad "commit did not complete after migration (rc=$rc)" "$out"

echo "T12f opting out deletes a toolkit-owned .legacy"
cat > .git/hooks/post-checkout.legacy <<'HOOK'
#!/usr/bin/env bash
# mxtk-restatement hook v1
exit 99
HOOK
chmod +x .git/hooks/post-checkout.legacy
MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ ! -e .git/hooks/post-checkout.legacy ] && ! grep -q "$WRAP" .git/hooks/post-checkout \
  && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && ok "opt-out removes the toolkit-owned .legacy and restores plain hooks" || bad "toolkit .legacy was not removed on opt-out" "$(ls .git/hooks)"

cat > .pre-commit-config.yaml <<'YAML'
repos:
  - repo: local
    hooks:
      - id: broken-hook
YAML
on >/dev/null
grep -q 'broken-hook' .pre-commit-config.yaml && ! grep -q 'mxtk-managed begin' .pre-commit-config.yaml && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && ok "config that fails validate-config is left untouched; plain hooks written instead" || bad "invalid team config was edited" "$(cat .pre-commit-config.yaml)"

echo "T12g a pre-commit-generated hook does not opt a clone in by itself"
cat > .pre-commit-config.yaml <<'YAML'
repos:
  - repo: local
    hooks:
      - id: team-hook
        name: team hook
        entry: true
        language: system
YAML
cfg_before="$(git hash-object .pre-commit-config.yaml)"
rm -f .git/hooks/pre-commit.pre-mxtk
export MXTK_PRECOMMIT_BIN="$S/pre-commit"
cat > .git/hooks/pre-commit <<'HOOK'
#!/usr/bin/env bash
# File generated by pre-commit
echo generated-hook-ran >> "$MXTK_PRECOMMIT_LOG"
"$MXTK_PRECOMMIT_BIN" hook-impl --hook-type=pre-commit
HOOK
chmod +x .git/hooks/pre-commit
cat > .git/hooks/pre-commit.legacy <<'HOOK'
#!/usr/bin/env bash
# mxtk-model-stamp hook v1
exit 99
HOOK
chmod +x .git/hooks/pre-commit.legacy
unset MXTK_INSTALL_PRECOMMIT
MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
cfg_after="$(git hash-object .pre-commit-config.yaml)"
[ "$cfg_before" = "$cfg_after" ] && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && ! grep -q "$WRAP" .git/hooks/pre-commit \
  && grep -q '^# File generated by pre-commit' .git/hooks/pre-commit.pre-mxtk \
  && [ ! -e .git/hooks/pre-commit.legacy ] \
  && ok "without opt-in the config stays unchanged and the generated hook is chained by plain mode" \
  || bad "pre-commit's generated hook switched the toolkit into opt-in mode" "$(ls .git/hooks)"
printf 'no-opt-in commit\n' >> README.md; git add README.md
out="$(git commit -qm no-opt-in 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q '^generated-hook-ran$' "$MXTK_PRECOMMIT_LOG" \
  && ok "the preserved pre-commit hook still runs from the plain hook" || bad "plain hook did not preserve the generated hook (rc=$rc)" "$out"

echo "T12h plain mode handles pre-commit-generated hooks with and without a legacy hook"
rm -f .git/hooks/pre-commit.pre-mxtk .git/hooks/pre-commit.legacy
cat > .git/hooks/pre-commit <<'HOOK'
#!/usr/bin/env bash
# File generated by pre-commit
echo generated-hook-ran-no-legacy >> "$MXTK_PRECOMMIT_LOG"
"$MXTK_PRECOMMIT_BIN" hook-impl --hook-type=pre-commit
HOOK
chmod +x .git/hooks/pre-commit
unset MXTK_INSTALL_PRECOMMIT
MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null 2>&1
rc=$?
[ "$rc" = 0 ] && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && grep -q '^# File generated by pre-commit' .git/hooks/pre-commit.pre-mxtk \
  && [ ! -e .git/hooks/pre-commit.legacy ] \
  && ok "plain install exits 0 with a generated hook and no legacy" \
  || bad "plain install failed with a generated hook and no legacy (rc=$rc)" "$(ls .git/hooks)"
printf 'generated-no-legacy commit\n' >> README.md; git add README.md
out="$(git commit -qm generated-no-legacy 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q '^generated-hook-ran-no-legacy$' "$MXTK_PRECOMMIT_LOG" \
  && ok "commit goes through the generated hook with no legacy" || bad "no-legacy commit failed (rc=$rc)" "$out"

rm -f .git/hooks/pre-commit.pre-mxtk
cat > .git/hooks/pre-commit <<'HOOK'
#!/usr/bin/env bash
# File generated by pre-commit
echo generated-hook-ran-team-legacy >> "$MXTK_PRECOMMIT_LOG"
"$MXTK_PRECOMMIT_BIN" hook-impl --hook-type=pre-commit
HOOK
chmod +x .git/hooks/pre-commit
cat > .git/hooks/pre-commit.legacy <<'HOOK'
#!/usr/bin/env bash
echo team-legacy-ran >> "$MXTK_PRECOMMIT_LOG"
exit 0
HOOK
chmod +x .git/hooks/pre-commit.legacy
unset MXTK_INSTALL_PRECOMMIT
MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null 2>&1
rc=$?
[ "$rc" = 0 ] && grep -q "^$MARK_RE" .git/hooks/pre-commit \
  && grep -q '^# File generated by pre-commit' .git/hooks/pre-commit.pre-mxtk \
  && [ -x .git/hooks/pre-commit.legacy ] && ! grep -q '^# mxtk-' .git/hooks/pre-commit.legacy \
  && ok "plain install exits 0 and preserves a team legacy" \
  || bad "plain install did not preserve a team legacy (rc=$rc)" "$(ls .git/hooks)"
printf 'generated-team-legacy commit\n' >> README.md; git add README.md
out="$(git commit -qm generated-team-legacy 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q '^team-legacy-ran$' "$MXTK_PRECOMMIT_LOG" \
  && ok "commit goes through the team legacy" || bad "team-legacy commit failed (rc=$rc)" "$out"

echo "T12i a marker-only managed block falls back to the plain model guard"
on >/dev/null
cp .pre-commit-config.yaml "$WORK/config-complete.yaml"
awk '
  /^[[:space:]]*- id: mxtk-pre-commit$/ { skip=1; next }
  skip && /^[[:space:]]*- id:/ { skip=0 }
  skip && /^[[:space:]]*# mxtk-managed end/ { skip=0 }
  !skip { print }
' "$WORK/config-complete.yaml" > .pre-commit-config.yaml
grep -q 'mxtk-managed begin v1' .pre-commit-config.yaml && ! grep -q 'id: mxtk-pre-commit' .pre-commit-config.yaml \
  && "$S/pre-commit" validate-config .pre-commit-config.yaml \
  && ok "partial managed block retains its marker but lacks the model hook" \
  || bad "could not prepare valid partial managed block"
./bin/install-project-hooks.sh --check >/dev/null 2>&1 \
  && bad "--check accepted a managed block missing mxtk-pre-commit" || ok "--check rejects a missing managed hook id"
printf 'mpr-missing-hook' > app/App.mpr; git add app/App.mpr
hook_before="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
out="$(git commit -qm partial-managed-block 2>&1)"; rc=$?
hook_after="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
[ "$rc" != 0 ] && [ "$hook_before" = "$hook_after" ] \
  && grep -q 'incomplete mxtk-managed hook block' <<<"$out" \
  && grep -q 'commit refused' <<<"$out" \
  && ok "partial managed block invokes the plain model guard, not a silent success" \
  || bad "partial managed block did not fall back safely (rc=$rc)" "$out"
git reset -q app/App.mpr
git show HEAD:app/App.mpr > app/App.mpr
printf 'docs with partial managed block\n' >> README.md; git add README.md
hook_before="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
out="$(git commit -qm partial-managed-docs 2>&1)"; rc=$?
hook_after="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
[ "$rc" = 0 ] && [ "$hook_before" = "$hook_after" ] \
  && grep -q 'incomplete mxtk-managed hook block' <<<"$out" \
  && ok "valid docs commit uses only the plain hook when the managed block is incomplete" \
  || bad "partial managed block did not stop after the plain hook (rc=$rc)" "$out"
mv "$WORK/config-complete.yaml" .pre-commit-config.yaml
on >/dev/null

echo "T12j generated hooks do not run twice across plain/pre-commit mode changes"
MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
rm -f .git/hooks/pre-commit.pre-mxtk .git/hooks/pre-commit.legacy
cat > .git/hooks/pre-commit <<'HOOK'
#!/usr/bin/env bash
# File generated by pre-commit
echo generated-hook-ran-mode-switch >> "$MXTK_PRECOMMIT_LOG"
"$MXTK_PRECOMMIT_BIN" hook-impl --hook-type=pre-commit
HOOK
chmod +x .git/hooks/pre-commit
MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
[ -f .git/hooks/pre-commit.pre-mxtk ] && grep -q '^# File generated by pre-commit' .git/hooks/pre-commit.pre-mxtk \
  && ok "plain mode preserves a generated hook in its chain" || bad "plain mode did not chain the generated hook"
hook_before="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
on >/dev/null
[ ! -e .git/hooks/pre-commit.pre-mxtk ] && ok "opt-in removes the generated hook from the wrapper chain" \
  || bad "generated hook remains beside the wrapper"
echo opt-in-mode >> README.md; git add README.md
out="$(git commit -qm opt-in-mode 2>&1)"; rc=$?
hook_after="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
[ "$rc" = 0 ] && [ "$hook_after" -eq "$((hook_before + 1))" ] \
  && ! grep -q '^generated-hook-ran-mode-switch$' "$MXTK_PRECOMMIT_LOG" \
  && ok "pre-commit hooks run exactly once after opting in" || bad "hooks ran twice after opt-in (rc=$rc)" "$out"
MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN="$S/pre-commit" ./bin/install-project-hooks.sh >/dev/null
hook_before="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
echo plain-mode >> README.md; git add README.md
out="$(git commit -qm plain-mode 2>&1)"; rc=$?
hook_after="$(grep -c '^hook-impl pre-commit$' "$MXTK_PRECOMMIT_LOG" || true)"
[ "$rc" = 0 ] && [ "$hook_before" = "$hook_after" ] && [ ! -e .git/hooks/pre-commit.pre-mxtk ] \
  && ok "opting out restores plain hooks without invoking the generated pre-commit hook" \
  || bad "opt-out still invoked a generated hook (rc=$rc)" "$out"

cd "$P"
export MXTK_INSTALL_PRECOMMIT=0 MXTK_PRECOMMIT_BIN=none

echo; echo "model-stamp: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
