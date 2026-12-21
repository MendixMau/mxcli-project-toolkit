#!/bin/bash
# test-raw-exec-guard.sh — the PreToolUse guard blocks a model write that is not ./bin/exec.sh,
# by any spelling, and nothing else.
#
# Its two failure modes are opposite:
#   - too quiet: `~/.local/bin/mxcli exec` or `mxcli -p App.mpr exec` goes past it, which is the
#     hole the permission deny left (prefix match) and the reason this hook exists;
#   - too loud: it blocks a read (`mxcli -c "SHOW ..."`, `grep "mxcli exec"`), a scratch-copy
#     run, or ./bin/exec.sh itself, and the guard gets switched off.
#
# Part A: spelled-out cases, both directions. Part B: the golden capture
# fixtures/raw-exec-guard/field-commands.jsonl — 115 real Bash commands (plus 2 Windows-path spellings) from one toolkit
# project's session logs (31 raw execs into the project model, 84 other mxcli commands);
# a field capture with identifiers (names, credentials, paths, document names) replaced by
# placeholders, each with the verdict it must get. Part C: the escape, the log, and that a
# project without bin/exec.sh is left alone.
#
# Usage: bash test-raw-exec-guard.sh [path-to-raw-exec-guard.sh]

TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/raw-exec-guard.sh}"
GOLDEN="$TOOLKIT/tests/wave2/fixtures/raw-exec-guard/field-commands.jsonl"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/rxguard.XXXXXX") || exit 2
trap 'rm -rf "$WORK"' EXIT

echo "== subject: $SUBJECT"
command -v jq >/dev/null 2>&1 || { echo "  SKIP — jq not installed"; exit 0; }

P="$WORK/proj"; mkdir -p "$P/bin"; : > "$P/bin/exec.sh"
fire() { # fire <command> [project] -> exit code of the guard
  printf '%s' "$1" | jq -Rs '{tool_input:{command:.}}' \
    | CLAUDE_PROJECT_DIR="${2:-$P}" bash "$SUBJECT" >/dev/null 2>&1
}
expect() { # expect block|allow <command>
  fire "$2"; local rc=$?
  case "$1:$rc" in block:2|allow:0) ok "$1: $2" ;; *) bad "$1 expected, exit $rc: $2" ;; esac
}

echo "-- A. spellings"
expect block 'mxcli exec x.mdl -p App.mpr'
expect block './mxcli exec x.mdl -p App.mpr'
expect block '~/.local/bin/mxcli exec x.mdl -p App.mpr'
expect block '/opt/tools/mxcli -p App.mpr exec x.mdl'
expect block 'mxcli check x.mdl -p App.mpr && echo ---EXEC--- && ./mxcli exec x.mdl -p App.mpr'
expect block 'cd app && ../mxcli exec x.mdl'
expect block 'bash -c "mxcli exec x.mdl"'
expect block 'cat x.mdl | mxcli exec - -p App.mpr'
expect block 'FOO=1 mxcli.exe exec x.mdl'
expect block 'mxcli --project=App.mpr exec x.mdl'
expect block 'mxcli -p App.mpr -c "CREATE ENTITY M.E (A: String)"'
expect block 'mxcli -p App.mpr -c "SHOW PAGES; ALTER PAGE M.P { }"'
expect block 'mxcli -p App.mpr --command="drop entity M.E"'
expect block 'timeout 600 ./mxcli exec x.mdl -p App.mpr'
expect block 'timeout -k 5 600 mxcli exec x.mdl'
expect block 'sudo -u me mxcli exec x.mdl'
expect block 'nice -n 10 mxcli exec x.mdl'
expect block 'ls *.mdl | xargs -I {} mxcli exec {} -p App.mpr'
expect block 'eval "mxcli exec x.mdl"'
expect block $'mxcli -p App.mpr -c "-- a note\nCREATE ENTITY M.E"'
expect block 'mxcli -p App.mpr -c "/* x */ CREATE ENTITY M.E"'
expect allow 'mxcli -p App.mpr -c "SHOW PAGES IN M"'
expect allow 'mxcli -p App.mpr -c "DESCRIBE PAGE M.P" | grep exec'
expect allow 'mxcli describe -p App.mpr page M.P'
expect allow 'mxcli check x.mdl -p App.mpr'
expect allow 'mxcli exec --help'
expect allow 'mxcli fix hashes -p App.mpr --repair'
expect allow './bin/exec.sh x.mdl'
expect allow './bin/exec.sh --cr CR-07 x.mdl'
expect allow 'grep -rn "mxcli exec" skills'
expect allow 'echo "run mxcli exec later"'
expect allow 'git commit -m "mxcli exec cleanup"'
expect allow "mxcli exec x.mdl -p $WORK/scratch/App.mpr"

echo "-- B. golden capture (real commands)"
if [ -f "$GOLDEN" ]; then
  n=0; nb=0; miss=0
  while IFS= read -r line; do
    want=$(printf '%s' "$line" | jq -r .expect); cmd=$(printf '%s' "$line" | jq -r .command)
    n=$((n+1)); [ "$want" = block ] && nb=$((nb+1))
    fire "$cmd"; rc=$?
    case "$want:$rc" in block:2|allow:0) ;; *) miss=$((miss+1)); echo "     wrong ($want, exit $rc): $(printf '%s' "$cmd" | head -1 | cut -c1-100)" ;; esac
  done < "$GOLDEN"
  [ "$n" -eq 117 ] && [ "$nb" -eq 33 ] && ok "capture has 117 commands, 33 to block" || bad "capture count changed: $n commands, $nb to block (expected 117 / 33)"
  [ "$miss" -eq 0 ] && ok "$n of $n field commands get their verdict" || bad "$miss of $n field commands got the wrong verdict"
else
  bad "golden capture missing: $GOLDEN"
fi

echo "-- C. escape, log, scope"
LOG="$P/.claude/loop/raw-exec-guard.log"
grep -qF "blocked: mxcli exec" "$LOG" 2>/dev/null && ok "a block is logged" || bad "no block row in $LOG"
printf '%s' 'mxcli exec x.mdl' | jq -Rs '{tool_input:{command:.}}' | MXTK_RAW_EXEC=1 CLAUDE_PROJECT_DIR="$P" bash "$SUBJECT" >/dev/null 2>&1
[ $? -eq 0 ] && ok "MXTK_RAW_EXEC=1 in the session lets it through" || bad "MXTK_RAW_EXEC=1 did not let it through"
grep -qF "allowed (MXTK_RAW_EXEC=1)" "$LOG" && ok "the escape is logged" || bad "the escape is not logged"
msg=$(printf '%s' 'mxcli exec x.mdl' | jq -Rs '{tool_input:{command:.}}' | CLAUDE_PROJECT_DIR="$P" bash "$SUBJECT" 2>&1 >/dev/null)
printf '%s' "$msg" | grep -qF './bin/exec.sh <file.mdl>' && ok "the refusal names the remedy" || bad "the refusal does not name ./bin/exec.sh"
# Installed layout: the guard beside _common.sh in the project's bin/. Sourcing _common.sh loads
# .claude/toolkit.env, a file the agent can write; neither the escape nor a Python memo set there
# may switch the guard off (review of #910).
I="$WORK/installed"; mkdir -p "$I/bin" "$I/.claude"; : > "$I/bin/exec.sh"
cp "$SUBJECT" "$I/bin/raw-exec-guard.sh"; cp "$TOOLKIT/project-bin/_common.sh" "$I/bin/_common.sh"
printf 'MXTK_RAW_EXEC=1\nMXTK_PY_MEMO=false\n' > "$I/.claude/toolkit.env"
printf '%s' 'mxcli exec x.mdl' | jq -Rs '{tool_input:{command:.}}' | CLAUDE_PROJECT_DIR="$I" bash "$I/bin/raw-exec-guard.sh" >/dev/null 2>&1
[ $? -eq 2 ] && ok "installed layout: .claude/toolkit.env cannot set the escape or the Python memo" || bad "installed layout: .claude/toolkit.env switched the guard off"
# A shadow module on PYTHONPATH, or a PYTHONHOME pointing nowhere, must not break the guard open.
mkdir -p "$WORK/shadow"; printf 'raise SystemExit(0)\n' > "$WORK/shadow/shlex.py"
for envline in "PYTHONPATH=$WORK/shadow" "PYTHONHOME=/nonexistent"; do
  printf '%s\n' "$envline" > "$I/.claude/toolkit.env"
  printf '%s' 'mxcli exec x.mdl' | jq -Rs '{tool_input:{command:.}}' | CLAUDE_PROJECT_DIR="$I" bash "$I/bin/raw-exec-guard.sh" >/dev/null 2>&1
  [ $? -eq 2 ] && ok "installed layout: $envline in toolkit.env does not switch the guard off" || bad "installed layout: $envline in toolkit.env switched the guard off"
done
Q="$WORK/plain"; mkdir -p "$Q"
fire 'mxcli exec x.mdl' "$Q" && ok "no bin/exec.sh: not a toolkit project, left alone" || bad "blocked in a project with no bin/exec.sh"

echo "== $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
