#!/usr/bin/env bash
# fill-agent-stubs.sh — fill the {{PLACEHOLDER}} slots of .claude/agents/*.md that the PROJECT
# itself answers, and list the ones that need a person (#996 D13).
#
#   ./bin/fill-agent-stubs.sh [--dry-run] [project-root]
#
# WHY. The six agent stubs carry ~36 slots; a stub refuses to run while any is open, and the
# build-ready check only greps for `{{`. Most of the slots are paths the project already has
# (BRD dir, KB path, test dir) — nothing filled them, so every project hand-typed the same
# answers, or left them and met the refusal at Stage 5.
#
# WHAT IT FILLS — only a value read off disk, and only when that thing EXISTS (a path that is
# not there yet stays a slot; the run says so):
#   KB_PATH           knowledge-base dir(s)        bin/lib/discover-brds.sh discover_kbs
#   BRD_PATH, BRD_DIR, BUSINESS_RULES_SOURCE   the brd/ dir(s) holding *.brd.json (discover_brds)
#   SOURCE_PATH       sources/
#   PROJECT_MD_PATH   PROJECT.md
#   STAGE_HTML_PATH   analysis/           (where every rendered stage surface lands)
#   ARCHITECTURE_DIR  architecture/
#   TEST_DIR          tests/e2e/          (the engine install-tests.sh installs; check, don't assume)
#   COMPILE_GATE_COMMAND  ./bin/verify-model.sh      LINT_COMMAND  ./bin/lint-gate.sh
#                     (only when that script is installed in this project's bin/)
# WHAT IT NEVER FILLS: APP_PURPOSE, CUSTOMER_INDUSTRY, GLOSSARY, SME_NAME_AND_SCOPE,
# PROJECT_SPECIFIC_GOTCHAS, DEMO_USER*, BASELINE_SCENARIOS, CANONICAL_SPEC, OTEL_SETUP,
# TEST_SETUP_SKILL_REFS, MODEL_CHECK_COMMAND, PROJECT_LOCAL_SOURCES_OF_TRUTH — judgement or
# toolchain choices. They are listed as REMAINING, per file, and left byte-for-byte alone.
#
# Paths are relative to the project root on both layouts (single-tree, and .mpr under app/ —
# the root comes from _common.sh; sources/, analysis/ and architecture/ live at the root).
# Idempotent: a filled slot is gone, so a re-run changes nothing. --dry-run writes nothing.
# Reads the toolkit's lib/ through find_toolkit_root ($MXTK_ROOT or CLAUDE.local.md's row).
#
# Producer: init-project.sh / wire-agents.sh scaffold the stubs this fills; the consumer is
# the build-ready gate and every agent's own "no open slot" refusal.
# Exit: 0 ran (remaining slots are listed, not an error) · 2 could not run.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY=0; ROOT_ARG=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,3p;5p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "fill-agent-stubs: unknown option $a" >&2; exit 2 ;;
    *) ROOT_ARG="$a" ;;
  esac
done
[ -n "$ROOT_ARG" ] && [ -d "$ROOT_ARG" ] && PROJECT_ROOT="$(cd "$ROOT_ARG" && pwd)"
. "$HERE/_common.sh"
ROOT="$PROJECT_ROOT"
TK="$(find_toolkit_root 2>/dev/null || true)"
[ -n "$TK" ] && [ -f "$TK/bin/lib/placeholders.sh" ] && [ -f "$TK/bin/lib/discover-brds.sh" ] \
  || { echo "fill-agent-stubs: toolkit not found (set MXTK_ROOT or keep CLAUDE.local.md's Toolkit root row)." >&2; exit 2; }
. "$TK/bin/lib/placeholders.sh"
. "$TK/bin/lib/discover-brds.sh"
. "$TK/bin/lib/portable.sh"; require_py

AG="$ROOT/.claude/agents"
ls "$AG"/*.md >/dev/null 2>&1 || { echo "fill-agent-stubs: no $AG/*.md — run bin/init-project.sh first." >&2; exit 2; }

rel() { local p="${1#$ROOT/}"; printf '%s' "${p%/}/"; }
join() { sed 's/$/, /' | tr -d '\n' | sed 's/, $//'; }

VALUES=""   # NAME<TAB>value lines
add() { VALUES="$VALUES$1	$2
"; }
KBS="$(discover_kbs "$ROOT")"
[ -n "$KBS" ] && add KB_PATH "$(printf '%s\n' "$KBS" | while IFS= read -r d; do rel "$d"; echo; done | join)"
BRDDIRS="$(discover_brds "$ROOT" | while IFS= read -r f; do dirname "$f"; done | sort -u)"
if [ -n "$BRDDIRS" ]; then
  v="$(printf '%s\n' "$BRDDIRS" | while IFS= read -r d; do rel "$d"; echo; done | join)"
  add BRD_PATH "$v"; add BRD_DIR "$v"; add BUSINESS_RULES_SOURCE "$v"
fi
[ -d "$ROOT/sources" ]        && add SOURCE_PATH "sources/"
[ -f "$ROOT/PROJECT.md" ]     && add PROJECT_MD_PATH "PROJECT.md"
[ -d "$ROOT/analysis" ]       && add STAGE_HTML_PATH "analysis/"
[ -d "$ROOT/architecture" ]   && add ARCHITECTURE_DIR "architecture/"
[ -d "$ROOT/tests/e2e" ]      && add TEST_DIR "tests/e2e/"
[ -f "$ROOT/bin/verify-model.sh" ] && add COMPILE_GATE_COMMAND '`./bin/verify-model.sh`'
[ -f "$ROOT/bin/lint-gate.sh" ]    && add LINT_COMMAND '`./bin/lint-gate.sh`'

TABLE="$(mktemp "${TMPDIR:-/tmp}/fas.XXXXXX")"; trap 'rm -f "$TABLE"' EXIT
printf '%s' "$VALUES" > "$TABLE"
FILL_PYSRC=""
IFS= read -r -d '' FILL_PYSRC <<'PY' || true
import re, sys
f, table, dry = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
vals = {}
for line in open(table, encoding='utf-8'):
    line = line.rstrip('\n')
    if '\t' in line:
        k, v = line.split('\t', 1); vals[k] = v
raw = open(f, 'rb').read().decode('utf-8')
n = 0
def sub(m):
    global n
    name = m.group(1)
    if name == 'DOUBLE_BRACE' or name not in vals: return m.group(0)
    n += 1; return vals[name]
# {{NAME}} or {{NAME — hint}} (the hint may wrap lines). Same slot shape as bin/lib/placeholders.sh.
out = re.sub(r'\{\{ *([A-Za-z0-9_]+)(?:[^{}]*)\}\}', sub, raw)
if n and not dry: open(f, 'wb').write(out.encode('utf-8'))
print(n)
PY
filled=0
VERB=Filled; [ "$DRY" = 1 ] && VERB="Would fill"
for f in "$AG"/*.md; do
  [ -f "$f" ] || continue
  n="$("$PY" -c "$FILL_PYSRC" "$f" "$TABLE" "$DRY")"
  [ "${n:-0}" -gt 0 ] && { filled=$((filled + n)); echo "$VERB: ${f#$ROOT/} ($n slot(s))"; }
done
echo "$VERB $filled slot(s) from what the project holds."
echo ""
echo "REMAINING (needs a person — never guessed):"
if [ "$DRY" = 1 ] && [ "$filled" -gt 0 ]; then
  echo "  (--dry-run: the list below is the CURRENT state, before any fill)"
fi
rem="$(mxtk_placeholders "$AG"/*.md)"
if [ -z "$rem" ]; then echo "  none — every slot is filled."; else
  printf '%s\n' "$rem" | while IFS="$(printf '\t')" read -r file cnt names; do
    echo "  ${file#$ROOT/}  ($cnt): $names"
  done
  echo "  (a path slot stays open until its folder exists — create it, then re-run this script)"
  echo "  Total open: $(mxtk_placeholder_total "$AG"/*.md)  (skills/agent-roles.md says what each slot wants)"
fi
exit 0
