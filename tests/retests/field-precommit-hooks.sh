#!/usr/bin/env bash
# field-precommit-hooks.sh — field run for the opt-in pre-commit hooks (PR #857), with real pre-commit.
#
# The fixture (tests/wave2/test-model-stamp.sh T12) proves the wrapper's logic against a stub. This
# proves the assumptions against the real thing, once per platform (macOS, Linux, Windows Git Bash):
# that pre-commit's hook-impl takes the wrapper's arguments, that every pushed ref reaches the
# toolkit, that pre-commit stashes and restores unstaged model changes, that a stash pre-commit
# cannot put back (or a model changed meanwhile) is loud, and what one hook call costs.
#
#   tests/retests/field-precommit-hooks.sh                      # Part A: scratch repo, automatic
#   tests/retests/field-precommit-hooks.sh --studio-pro <app>   # Part B: a real app, Studio Pro open
#
# Part A needs git and pre-commit (on PATH, or MXTK_PRECOMMIT_BIN=<path>). It writes only under a
# new temp folder. Part B needs an app whose clone is already on pre-commit
# (MXTK_INSTALL_PRECOMMIT=1 ./bin/install-project-hooks.sh). It asks you to act in Studio Pro,
# commits one scratch file on a NEW branch (field-run/precommit-<time>), and never pushes.
#
# Every run writes a transcript, field-run-precommit-<os>-<time>.log, in the folder you ran it
# from. Send that file back: the PR cites it.
#
# Exit 0 every check passed · 1 a check failed · 2 could not run.
set -uo pipefail
TK="$(cd "$(dirname "$0")/../.." && pwd)"
OS="$(uname -s | tr '[:upper:]' '[:lower:]')"; case "$OS" in mingw*|msys*|cygwin*) OS=windows-gitbash ;; esac
LOG="$PWD/field-run-precommit-$OS-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee "$LOG") 2>&1
TEE_PID=$!
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  PASS $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; }
step() { echo; echo "== $*"; }
# Close our end of the pipe and wait for tee, or a shell that exits at once (a container) loses the last lines.
finish() { echo; echo "field-precommit-hooks: $PASS passed, $FAIL failed — transcript: $LOG"; local rc=0; [ "$FAIL" -eq 0 ] || rc=1
  exec >&- 2>&-; wait "$TEE_PID" 2>/dev/null; exit $rc; }

PCB="${MXTK_PRECOMMIT_BIN:-$(command -v pre-commit 2>/dev/null)}"
[ -n "$PCB" ] && "$PCB" --version >/dev/null 2>&1 || { echo "pre-commit not found: install it (pipx install pre-commit) or set MXTK_PRECOMMIT_BIN"; exit 2; }
step "environment"
echo "  os: $(uname -a)"; echo "  git: $(git --version)"; echo "  bash: $BASH_VERSION"; echo "  pre-commit: $("$PCB" --version) ($PCB)"
tk_sha="$(git -C "$TK" rev-parse --short HEAD 2>/dev/null)"
echo "  toolkit: ${tk_sha:-UNKNOWN — git cannot read $TK (a copied folder?); write the commit you ran by hand} ($(git -C "$TK" branch --show-current 2>/dev/null))"
[ -n "$(git -C "$TK" status --porcelain -- bin project-bin tests 2>/dev/null)" ] && echo "  toolkit: has local changes under bin/ project-bin/ tests/ — this run is not of a clean commit"

# ------------------------------------------------------------------------------------------------
if [ "${1:-}" = --studio-pro ]; then
  APP="${2:-}"; [ -d "$APP" ] || { echo "usage: $0 --studio-pro <app folder>"; exit 2; }
  cd "$APP" || exit 2
  ask() { printf '\n  >>> %s\n  Press Enter when done. ' "$1" >/dev/tty; read -r _ </dev/tty; echo "  (user: done) $1"; }
  yn()  { local a; printf '\n  >>> %s [y/n] ' "$1" >/dev/tty; read -r a </dev/tty; echo "  (user: $a) $1"; [ "$a" = y ] || [ "$a" = Y ]; }
  mdiff() { git diff --binary --no-ext-diff -- ':(glob)**/*.mpr' ':(glob)**/mprcontents/**' | git hash-object --stdin; }
  mfiles() { git diff --name-only -- ':(glob)**/*.mpr' ':(glob)**/mprcontents/**' | head -5; }

  step "B1 the clone is on pre-commit"
  out="$(./bin/install-project-hooks.sh --check 2>&1)"; echo "$out" | sed 's/^/    /'
  grep -q 'runs through pre-commit' <<<"$out" && ok "hooks run through the toolkit's pre-commit wrapper" \
    || { bad "this clone is not on pre-commit — run: MXTK_INSTALL_PRECOMMIT=1 ./bin/install-project-hooks.sh"; finish; }
  [ -z "$(git diff --cached --name-only)" ] || { bad "something is staged already — commit or unstage it first, so this run commits only its scratch file"; finish; }

  step "B2 an unsaved-to-git model change, with Studio Pro open"
  ask "In Studio Pro, open this app, make one small visible change (for example rename a page title), and SAVE. Leave Studio Pro open."
  [ -n "$(mfiles)" ] && ok "model files changed and unstaged: $(mfiles | tr '\n' ' ')" || { bad "no unstaged change under *.mpr / mprcontents/ — did Studio Pro save?"; finish; }
  before="$(mdiff)"

  step "B3 a command-line commit while Studio Pro has the model open (pre-commit stashes and restores the model)"
  br="field-run/precommit-$(date +%Y%m%d-%H%M%S)"
  git switch -q -c "$br" && echo "  on new branch $br (your unstaged change comes along)"
  echo "field run $(date)" > .mxtk-field-run.txt; git add .mxtk-field-run.txt
  out="$(git commit -m "field run: stash model with Studio Pro open" 2>&1)"; rc=$?
  echo "$out" | sed 's/^/    /'
  grep -q 'Stashing unstaged files' <<<"$out" && ok "pre-commit stashed the unstaged model" || bad "pre-commit did not stash the model"
  [ "$rc" = 0 ] && ok "the scratch-file commit passed" || bad "commit exit $rc"
  grep -qiE 'permission denied|unable to unlink|being used by another process|error: ' <<<"$out" && bad "git/pre-commit reported a file error (a Studio Pro file lock?)" || ok "no file-lock or git error in the output"
  [ "$(mdiff)" = "$before" ] && ok "pre-commit restored the unstaged model byte-for-byte" || bad "model differs after pre-commit restored it"

  step "B4 Studio Pro keeps working on the same file"
  ask "In Studio Pro, make a SECOND small change and save. Then close the app (File > Close) and open it again."
  yn "After reopening, are BOTH changes there?" && ok "both saves survived the stash/restore and reopen" || bad "a save was lost after stash/restore"
  [ "$(mdiff)" != "$before" ] && ok "git sees the second save on disk" || bad "the second save did not reach the file git sees"
  yn "Did Studio Pro show any error, conflict or 'file changed outside Studio Pro' dialog?" && bad "Studio Pro reported a problem (note what it said in the PR)" || ok "Studio Pro showed no error"

  step "B5 clean up"
  echo "  Your model changes are still unstaged on $br. To go back:  git switch -   (they come along)"
  echo "  Then delete the scratch branch:  git branch -D $br"
  finish
fi

# ------------------------------------------------------------------------------------------------
W="$(mktemp -d "${TMPDIR:-/tmp}/mxtk-field.XXXXXX")"; P="$W/proj"
echo "  scratch: $W (left in place for inspection; delete it when done)"
mkdir -p "$P/bin" "$P/app/mprcontents"; cd "$P" || exit 2
git init -q . && git config user.email field@run && git config user.name field-run && git config commit.gpgsign false
cp "$TK/project-bin/_common.sh" "$TK/project-bin/model-stamp.sh" "$TK/project-bin/install-project-hooks.sh" bin/
printf 'mpr' > app/App.mpr; printf 'u1' > app/mprcontents/a.mxunit; echo readme > README.md
git add -A && git commit -qm init --no-verify
export MXTK_PRECOMMIT_BIN="$PCB"

step "A1 opt in: config written, 6 wrappers, --check green"
out="$(MXTK_INSTALL_PRECOMMIT=1 ./bin/install-project-hooks.sh 2>&1)"; echo "$out" | sed 's/^/    /'
n=0; for h in pre-commit pre-push post-commit post-rewrite post-merge post-checkout; do grep -q '^# mxtk-precommit-wrapper v1' ".git/hooks/$h" && n=$((n+1)); done
[ "$n" = 6 ] && ok "6/6 hooks are the toolkit wrapper" || bad "$n/6 hooks are the wrapper"
"$PCB" validate-config .pre-commit-config.yaml && ok "real validate-config accepts the written config" || bad "real validate-config rejects it"
awk '
  /^[[:space:]]*- id: mxtk-pre-commit$/ { skip=1; next }
  skip && /^[[:space:]]*- id:/ { skip=0 }
  skip && /^[[:space:]]*# mxtk-managed end/ { skip=0 }
  !skip { print }
' .pre-commit-config.yaml > "$W/partial-managed.yaml"
"$PCB" validate-config "$W/partial-managed.yaml" \
  && ok "real validate-config accepts a partial managed block missing mxtk-pre-commit" \
  || bad "real validate-config rejects the partial managed block"
./bin/install-project-hooks.sh --check >/dev/null 2>&1 && ok "--check passes" || bad "--check fails"
# Team hooks: one shows pre-push input, one breaks pre-commit's restore, one mutates the model.
cat > "$W/team.yaml" <<'YAML'
  - repo: local
    hooks:
      - id: field-dump-push-input
        name: field run - pre-push input the toolkit sees
        entry: bash -c 'echo "toolkit input ($MXTK_HOOK_INPUT_TYPE):"; cat "$MXTK_HOOK_INPUT"'
        language: system
        stages: [pre-push]
        always_run: true
        pass_filenames: false
        verbose: true
      - id: field-break-restore
        name: field run - corrupt the stash patch when FIELD_BREAK=1
        entry: bash -c '[ -n "${FIELD_BREAK:-}" ] || exit 0; d="${PRE_COMMIT_HOME:-${XDG_CACHE_HOME:-$HOME/.cache}/pre-commit}"; p="$(ls -t "$d"/patch* | head -1)"; echo garbage > "$p"'
        language: system
        stages: [pre-commit]
        always_run: true
        pass_filenames: false
      - id: field-mutate-model
        name: field run - mutate the model during the hook when FIELD_MUTATE=1
        entry: bash -c '[ -z "${FIELD_MUTATE:-}" ] || printf field-mutated > app/App.mpr'
        language: system
        stages: [pre-commit]
        always_run: true
        pass_filenames: false
YAML
{ sed -n '1,/^repos:/p' .pre-commit-config.yaml; cat "$W/team.yaml"; sed '1,/^repos:/d' .pre-commit-config.yaml; } > "$W/cfg" && mv "$W/cfg" .pre-commit-config.yaml
"$PCB" validate-config .pre-commit-config.yaml && ok "config with team hooks beside the managed block validates" || bad "team hooks made the config invalid"
git add -A && MODEL_UNVERIFIED_OK=1 git commit -qm cfg >/dev/null 2>&1 || true

step "A2 an unverified model commit is refused through pre-commit"
printf 'mpr2' > app/App.mpr; git add app/App.mpr
out="$(git commit -qm model 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
[ "$rc" != 0 ] && grep -q 'mxtk model verification.*Failed' <<<"$out" && ok "refused by the mxtk-pre-commit entry" || bad "not refused (rc=$rc)"
out="$(MODEL_UNVERIFIED_OK=1 git commit -qm model 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "MODEL_UNVERIFIED_OK=1 lets it through" || bad "override failed (rc=$rc)" "$out"

step "A3 unstaged model change is stashed and restored"
printf 'unstaged-edit' > app/App.mpr; echo a3 >> README.md; git add README.md
out="$(git commit -qm a3 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
grep -q 'Stashing unstaged files' <<<"$out" && ok "pre-commit stashed the unstaged model" || bad "pre-commit did not stash the model"
[ "$rc" = 0 ] && [ "$(cat app/App.mpr)" = unstaged-edit ] \
  && ok "commit passed and pre-commit restored the model bytes" || bad "rc=$rc; model is '$(cat app/App.mpr)'"

step "A4 a stash pre-commit cannot put back is loud and stops the commit"
echo a4 >> README.md; git add README.md; head_before="$(git rev-parse HEAD)"
out="$(FIELD_BREAK=1 git commit -qm a4 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
[ "$rc" != 0 ] && [ "$(git rev-parse HEAD)" = "$head_before" ] && grep -q '✗ commit stopped: your unstaged model changes' <<<"$out" \
  && ok "✗ printed with the restore command, commit stopped" || bad "not caught (rc=$rc)"
p="$(grep -o 'git apply "[^"]*"' <<<"$out" | head -1 | sed 's/^git apply "//; s/"$//')"
echo "    (the patch was corrupted on purpose, so it cannot be applied here: $p)"
printf 'unstaged-edit' > app/App.mpr; git reset -q; git checkout -q -- README.md

step "A4b a model changed during hook-impl is still detected and stops the commit"
git checkout -q -- app/App.mpr
echo a4 >> README.md; git add README.md; head_before="$(git rev-parse HEAD)"
out="$(FIELD_MUTATE=1 git commit -qm a4 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
[ "$rc" != 0 ] && [ "$(git rev-parse HEAD)" = "$head_before" ] && grep -q '✗ commit stopped: your unstaged model changes' <<<"$out" \
  && ok "mutation reported, commit stopped" || bad "mutation not caught (rc=$rc)" "$out"
git reset -q; git checkout -q -- README.md app/App.mpr

step "A5 a push of 2 branches: every ref reaches the toolkit"
git init -q --bare "$W/remote.git"; git remote add origin "$W/remote.git"; git branch field-b2
out="$(git push origin HEAD:refs/heads/main field-b2 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
[ "$rc" = 0 ] && ok "push passed" || bad "push failed (rc=$rc)"
[ "$(grep -c ' 0000000000000000000000000000000000000000$' <<<"$out")" -ge 2 ] && ok "the toolkit's input lists both pushed refs" || bad "fewer than 2 refs reached the toolkit"
! grep -q 'did not reach this hook' <<<"$out" && ok "no fallback warning from --run pre-push" || bad "--run pre-push fell back"

step "A6 pre-commit goes missing: never locked out, --check red, install restores plain hooks"
printf 'mpr3' > app/App.mpr; git add app/App.mpr
out="$(MXTK_PRECOMMIT_BIN=none git commit -qm a6 2>&1)"; rc=$?; echo "$out" | sed 's/^/    /'
[ "$rc" != 0 ] && grep -q 'pre-commit not found' <<<"$out" && grep -q 'commit refused' <<<"$out" && ok "plain hook ran and refused the unverified model" || bad "fallback wrong (rc=$rc)"
git reset -q app/App.mpr; git checkout -q -- app/App.mpr 2>/dev/null; printf 'unstaged-edit' > app/App.mpr
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1 && bad "--check passed with pre-commit missing" || ok "--check fails with pre-commit missing (sync will repair)"
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh 2>&1 | grep -- '–' | sed 's/^/    /'
grep -q '^# mxtk-model-stamp hook v1' .git/hooks/pre-commit && ok "install restored plain hooks" || bad "plain hooks not restored"
MXTK_PRECOMMIT_BIN=none ./bin/install-project-hooks.sh --check >/dev/null 2>&1 && ok "--check green again" || bad "--check still red"

step "A7 cost of one hook call: 20 branch switches, plain hooks vs pre-commit"
git checkout -q -- . 2>/dev/null; git branch -f field-t >/dev/null
TIMEFORMAT=%R
t_plain="$( { time (for i in 1 2 3 4 5 6 7 8 9 10; do git checkout -q field-t; git checkout -q -; done) ; } 2>&1 )"
MXTK_INSTALL_PRECOMMIT=1 ./bin/install-project-hooks.sh >/dev/null 2>&1
t_pc="$( { time (for i in 1 2 3 4 5 6 7 8 9 10; do git checkout -q field-t; git checkout -q -; done) ; } 2>&1 | tail -1)"
echo "    plain: ${t_plain}s for 20 checkouts · pre-commit: ${t_pc}s for 20 checkouts"
ok "timing recorded"

finish
