#!/bin/bash
# test-init-repoint.sh — init-project.sh --repoint (#996 D2).
#
# Re-running init from another toolkit clone used to leave CLAUDE.local.md and the .claude/settings*.json
# hooks on the OLD root, silently. Now: without the flag one "Note:" line says so; with --repoint exactly
# the recorded toolkit-root path is rewritten (at a path boundary) in those three files and reported.
# The project is scaffolded by the subject itself; the "old root" is planted by editing its own
# "| Toolkit root |" row, so the row shape is the one init really writes.
#
# usage: test-init-repoint.sh [path-to-init-project.sh]
export MXTK_LEAKGUARD_DENYFILE="${TMPDIR:-/tmp}/mxtk-fixture-denylist.$$"
export MXTK_NO_GUIDE=1
SUBJECT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)/init-project.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
. "$(cd "$(dirname "$SUBJECT")" && pwd)/lib/portable.sh"; require_py
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/repoint.XXXXXX") || exit 2
trap 'rm -rf "$WORK" "$MXTK_LEAKGUARD_DENYFILE"' EXIT
NEW="$(cd "$(dirname "$SUBJECT")/.." && pwd)"
OLD="/fixture/old-clone/toolkit"
DECOY="${OLD}-2"

plant() {   # $1 = project dir: make it look scaffolded from $OLD
  local p="$1"
  sed "s#^\(| Toolkit root | \`\)[^\`]*#\1$OLD#" "$p/CLAUDE.local.md" > "$p/CLAUDE.local.md.t" && mv "$p/CLAUDE.local.md.t" "$p/CLAUDE.local.md"
  mkdir -p "$p/.claude"
  printf '{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"bash %s/bin/gate-hook.sh"}]}]},"x":"%s/bin/other.sh","z":"/mnt%s/bin/suffix.sh","y":"./bin/exec.sh"}\n' "$OLD" "$DECOY" "$OLD" > "$p/.claude/settings.json"
  printf '{"permissions":{"allow":["Bash(%s/bin/exec.sh *)"]}}\n' "$OLD" > "$p/.claude/settings.local.json"
}

for layout in single two; do
  echo "== layout: $layout"
  P="$WORK/$layout"; mkdir -p "$P"; [ "$layout" = two ] && mkdir -p "$P/app"
  bash "$SUBJECT" "$P" </dev/null >/dev/null 2>&1
  grep -q "| Toolkit root | \`$NEW\`" "$P/CLAUDE.local.md" && ok "scaffold records the running root" || bad "scaffold row missing"
  plant "$P"
  OUT="$(bash "$SUBJECT" "$P" </dev/null 2>&1)"
  grep -q "^Note: this project points at another toolkit root ($OLD)" <<<"$OUT" && ok "no flag: one-line hint names the old root" || bad "no hint: $OUT"
  grep -c "^Note: this project points at another" <<<"$OUT" | grep -qx 1 && ok "hint printed once" || bad "hint count"
  # (the permission installers legitimately re-serialise settings*.json, so check the OLD root survives, not bytes)
  grep -qF "$OLD/bin/gate-hook.sh" "$P/.claude/settings.json" && grep -qF "$OLD" "$P/CLAUDE.local.md" && ok "no flag: old root left in place" || bad "no flag rewrote the old root"
  OUT="$(bash "$SUBJECT" "$P" --repoint </dev/null 2>&1)"
  grep -q "Repointed: CLAUDE.local.md" <<<"$OUT" && grep -q "Repointed: .claude/settings.json" <<<"$OUT" && grep -q "Repointed: .claude/settings.local.json" <<<"$OUT" && ok "--repoint reports each file" || bad "report: $OUT"
  grep -hv "/mnt$OLD/" "$P/CLAUDE.local.md" "$P/.claude/settings.json" "$P/.claude/settings.local.json" | grep -qF "$OLD/" && bad "old root still present" || ok "old root gone from all three files"
  grep -qF "bash $NEW/bin/gate-hook.sh" "$P/.claude/settings.json" && ok "hook command repointed" || bad "hook not repointed"
  grep -qF "$DECOY/bin/other.sh" "$P/.claude/settings.json" && ok "prefix-sharing path /old-2 untouched" || bad "decoy damaged"
  grep -qF "/mnt$OLD/bin/suffix.sh" "$P/.claude/settings.json" && ok "old root as suffix of a longer path untouched" || bad "suffix path rewritten"
  grep -Eq '"y": ?"\./bin/exec.sh"' "$P/.claude/settings.json" && ok "project-relative path untouched" || bad "relative path damaged"
  "$PY" -c "import json,sys;json.load(open(sys.argv[1]));json.load(open(sys.argv[2]))" "$P/.claude/settings.json" "$P/.claude/settings.local.json" && ok "settings stay valid JSON" || bad "JSON broken"
  OUT="$(bash "$SUBJECT" "$P" --repoint </dev/null 2>&1)"
  grep -q "Note: this project points\|Repointed:" <<<"$OUT" && bad "second run not idempotent" || ok "second --repoint is a no-op"
done
echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
