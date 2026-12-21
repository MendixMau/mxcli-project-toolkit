#!/usr/bin/env bash
# raw-exec-guard.sh — refuse a model write that does not go through ./bin/exec.sh.
#
#   Wired as a Claude Code PreToolUse hook (matcher Bash) by bin/install-claude-permissions.sh.
#   By hand:  echo '{"tool_input":{"command":"mxcli exec x.mdl"}}' | ./bin/raw-exec-guard.sh
#
# WHY (2026-12-10, field project). The permission profile already denies `./mxcli exec:*` and
# `mxcli exec:*` (install-claude-permissions.sh, "THE ONE DENY", 2026-09-17). An agent still
# applied two days of scripts with a copy of mxcli at ~/.local/bin, called by its own path: no
# snapshot, no mxbuild gate, no BUILD-LOG row, and an mxcli that was not the project's pin. A
# deny rule is a prefix match on the command as typed, so it misses every spelling but the two
# it names: `/abs/path/mxcli exec`, `~/.local/bin/mxcli exec`, `mxcli -p App.mpr exec`,
# `cd app && ../mxcli exec`, `bash -c "mxcli exec ..."`, and `mxcli -p App.mpr -c "CREATE ..."`,
# which writes without the word exec at all. This hook reads the command the way a shell does
# (quotes, &&, ;, |, sh -c) and matches the program by its basename, so the spelling no longer
# matters.
#
# WHAT IT REFUSES, in a project that has ./bin/exec.sh:
#   - mxcli exec <anything>                     (any path to mxcli or mxcli.exe, any flag order)
#   - mxcli -c / --command "<statement>"        when a statement starts with a write verb
# WHAT IT LEAVES ALONE: every read (show, describe, check, diff, lint, report, verify, -c "SHOW
# ..."), `mxcli exec --help`, `mxcli fix hashes` (documented as a direct call in the skills),
# --mcp sessions (work-boundary.sh records those), a write to a scratch copy (-p with an
# absolute path to an .mpr outside the project: the field run below found 4 of 38 like that),
# and ./bin/exec.sh itself, which runs mxcli
# from inside a script where this hook never looks (guard rule 7: the remedy is never blocked).
#
# THE WAY OUT is the remedy it prints: write the statements to a .mdl file and run
# ./bin/exec.sh <file>. A person who needs a raw write anyway starts the session with
# MXTK_RAW_EXEC=1 in the environment; every command let through that way is logged to
# .claude/loop/raw-exec-guard.log. The agent cannot set it: a prefix on the command does not
# reach this hook's environment. The hook deliberately does NOT source _common.sh: that loads
# .claude/toolkit.env, a file the agent can write, and the review of #910 switched the guard off
# through it three ways (MXTK_RAW_EXEC=1, a PYTHONPATH with a fake shlex.py, PYTHONHOME pointing
# nowhere). Python is probed and run here with -I, which ignores PYTHON* variables and the
# user site directory.
#
# Fails OPEN: no jq, no Python, or a command it cannot parse → exit 0 (logged once). A hook that
# blocks on its own fault blocks every Bash call in the session.
set -u

_esc="${MXTK_RAW_EXEC:-0}"
input=$(cat)
# Fast path: nearly every Bash call has nothing to do with mxcli.
case "$input" in *mxcli*) ;; *) exit 0 ;; esac

root="${CLAUDE_PROJECT_DIR:-}"
[ -n "$root" ] || root=$(git rev-parse --show-toplevel 2>/dev/null) || root=$(pwd)
# Not a toolkit project (or not installed yet): there is no exec.sh to send the agent to.
[ -f "$root/bin/exec.sh" ] || exit 0
log="$root/.claude/loop/raw-exec-guard.log"
_log() { mkdir -p "${log%/*}" 2>/dev/null && printf '%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" >> "$log" 2>/dev/null; }
# jq is not part of Git for Windows: say so once instead of being silently off.
command -v jq >/dev/null 2>&1 || { grep -qsF "no jq" "$log" || _log "skipped" "no jq: guard not active"; exit 0; }
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
case "$cmd" in *mxcli*) ;; *) exit 0 ;; esac

# Probe by running each candidate (a Windows Store stub fails the run), isolated with -I.
PY=""
for _c in "${PYTHON:-}" python3 python py; do  # portability-ok: the interpreter probe, inline on purpose (header: not _common.sh)
  [ -n "$_c" ] && "$_c" -I -c 'import sys; sys.exit(sys.version_info[0] != 3)' >/dev/null 2>&1 && { PY="$_c"; break; }
done
[ -n "$PY" ] || { grep -qsF "no python" "$log" || _log "skipped" "no python: guard not active"; exit 0; }

verdict=$(printf '%s' "$cmd" | GUARD_ROOT="$root" "$PY" -I -c '
import os, re, shlex, sys

WRITE = {"CREATE", "ALTER", "DROP", "MOVE", "RENAME", "GRANT", "REVOKE", "UPDATE",
         "INSERT", "DELETE", "SET", "IMPORT", "ADD", "REMOVE", "REPLACE"}
# Global flags that take a value (mxcli --help, v0.34.0). -c is handled on its own.
VALUED = {"-p", "--project", "--engine", "--mcp", "--mcp-dial", "--mdl"}
SEPS = {";", "&", "&&", "|", "||", "(", ")", "\n"}
PREFIX = {"env", "command", "time", "nohup", "builtin", "then", "do", "else", "{", "!",
          "sudo", "nice", "timeout", "xargs", "exec"}
# Options of those prefixes that take a value; timeout also takes its duration first.
PREFIX_VALUED = {"-n", "-s", "-k", "-u", "-g", "-I", "-L", "-P", "-d", "-E", "--signal", "--kill-after"}

def segments(cmd):
    # Windows spellings (C:\tools\mxcli.exe, .\mxcli.exe): a backslash between path characters is a
    # separator, not a shell escape; escapes before a space, quote or pipe are left alone.
    cmd = re.sub(r"(?<=[A-Za-z0-9_.:])\\(?=[A-Za-z0-9_.])", "/", cmd)
    lx = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()\n")
    lx.whitespace = " \t\r"
    lx.whitespace_split = True
    seg = []
    for tok in lx:
        if tok in SEPS or set(tok) <= set(";&|()\n"):
            if seg: yield seg
            seg = []
        else:
            seg.append(tok)
    if seg: yield seg

def writes(stmts):
    stmts = re.sub(r"/\*.*?\*/", " ", stmts, flags=re.S)
    stmts = re.sub(r"--[^\n]*", " ", stmts)
    for s in re.split(r";", stmts):
        w = s.strip().split(None, 1)
        if w and w[0].upper() in WRITE:
            return w[0].upper()
    return None

ROOT = os.path.realpath(os.environ.get("GUARD_ROOT", "."))

def scratch(args):
    """-p naming an absolute .mpr outside the project: a scratch copy, not this model."""
    for i, a in enumerate(args):
        p = a.split("=", 1)[1] if a.startswith("--project=") else (
            args[i + 1] if a in ("-p", "--project") and i + 1 < len(args) else None)
        if p:
            p = os.path.expanduser(p.replace("\\", "/"))
            if os.path.isabs(p):
                p = os.path.realpath(p)
                return not (p == ROOT or p.startswith(ROOT.rstrip("/") + "/"))
    return False

def check(cmd, depth=0):
    for seg in segments(cmd):
        while seg and (seg[0] in PREFIX or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", seg[0])):
            word, seg = seg[0], seg[1:]
            if word in ("sudo", "nice", "timeout", "xargs", "env"):
                while seg and seg[0].startswith("-"):
                    seg = seg[2:] if seg[0] in PREFIX_VALUED else seg[1:]
                if word == "timeout" and seg and re.match(r"^[0-9.]+[smhd]?$", seg[0]):
                    seg = seg[1:]
        if not seg:
            continue
        prog = os.path.basename(seg[0].replace("\\", "/")).lower()
        if prog in ("bash", "sh", "zsh") and "-c" in seg[1:] and depth < 2:
            i = seg.index("-c")
            if i + 1 < len(seg):
                r = check(seg[i + 1], depth + 1)
                if r: return r
            continue
        if prog == "eval" and depth < 2:
            r = check(" ".join(seg[1:]), depth + 1)
            if r: return r
            continue
        if prog not in ("mxcli", "mxcli.exe"):
            continue
        args, sub, i = seg[1:], None, 0
        if scratch(args):
            continue
        while i < len(args):
            a = args[i]
            if a in ("-c", "--command") and i + 1 < len(args):
                v = writes(args[i + 1])
                if v: return "mxcli -c with a write statement (%s)" % v
                i += 2; continue
            if a.startswith("--command="):
                v = writes(a.split("=", 1)[1])
                if v: return "mxcli -c with a write statement (%s)" % v
            elif a in VALUED:
                i += 2; continue
            elif not a.startswith("-") and sub is None:
                sub = a
                if sub == "exec" and not ({"-h", "--help"} & set(args)):
                    return "mxcli exec"
            i += 1
    return None

try:
    r = check(sys.stdin.read())
except ValueError:
    print("PARSE"); sys.exit(0)
print(r or "")
' 2>/dev/null) || exit 0

case "$verdict" in
  "") exit 0 ;;
  PARSE) grep -qsF "could not parse" "$log" || _log "skipped" "could not parse a command naming mxcli (unbalanced quotes?): let through"; exit 0 ;;
esac

if [ "$_esc" = "1" ]; then
  _log "allowed (MXTK_RAW_EXEC=1)" "$cmd"
  exit 0
fi

_log "blocked: $verdict" "$cmd"
cat >&2 <<EOF
✗ raw-exec-guard: $verdict is blocked in this project. Model writes go through ./bin/exec.sh,
  which runs the project's pinned ./mxcli with a snapshot, the mxbuild gate, rollback on a new
  error and a BUILD-LOG row. A bare write gets none of these, whatever path mxcli is called from.
  Do this instead: put the statement(s) in a .mdl file, then run  ./bin/exec.sh <file.mdl>
  (with --cr CR-NN when it applies a change request). Reads (show, describe, check, diff,
  -c "SHOW ...") are not affected. Trying a script on a scratch copy is too: give -p the
  copy's absolute path (outside this project), or use ./bin/test-scratch.sh.
  Do not look for another spelling. If a raw write is really needed, say so and stop: only a
  person can allow it, by starting the session with MXTK_RAW_EXEC=1.
EOF
exit 2
