#!/usr/bin/env bash
# register.sh — write and confirm PROJECT.md decision-register rows in the form the gates parse.
#
# usage: bin/register.sh add <project> --stage <P|0-7> --decision "<text>"
#            (--confirmed --by <person> | --assumed --rejected "<alt>" [--cost "<if wrong>"] [--by <who>])
#            [--note "<text>"] [--hand] [--dry-run]
#        bin/register.sh confirm <project> (<line-id> | <pattern> | --all) --by <person>
#            [--stage <S>] [--hand] [--dry-run]
#        bin/register.sh list <project> [--assumed] [--hand] [--stage <S>]
#
# add      appends one row to the Decisions table (| Stage | Decision | Status | Notes |):
#            | 3 | ✋ Module boundaries: … | ASSUMED | consentBy: auto-mode, consentAt: <now>; rejected: <alt>. Cost if wrong: <cost> |
#            | 3 | Module boundaries: …   | CONFIRMED | consentBy: <person>, consentAt: <now> |
#          the shape skills/interview-protocol.md §"What `auto` obliges you to do" specifies and
#          bin/gate-check.sh reads (has_confirmed_decision, has_auto_assumed_decision,
#          auto_hand_pending). consentAt is now, UTC. --assumed without --by is consentBy: auto-mode.
#          --hand marks a ✋ gate decision (Stages 0, 3, 4, 7) with a leading ✋ in the text.
#          IDEMPOTENT: a row equal to an existing one except for its consentAt is not added again.
# confirm  turns ASSUMED rows into CONFIRMED by a person: Status CONFIRMED, consentBy <person>,
#          consentAt now, and the old stamp kept as "(was <prior status> by <who> at <when>)". A row still
#          stamped consentBy: auto-mode is what gate-check counts as "N ✋ decision(s) assumed by
#          auto-mode" — confirming it takes it off that count. Selects by line id ("PROJECT.md:42"
#          or "42", as gate-check prints it), by a case-insensitive piece of the decision text
#          (refused when it matches more than one row, unless --all), or --all rows still ASSUMED
#          (narrowed by --stage / --hand). Never edits the decision text (change-intake-detail.md:
#          an overturned decision is a NEW row, the old one SUPERSEDED).
# list     the Decisions rows, one per line: "<file>:<line>  <stage>  <status>  <decision>", ✋
#          marking a row gate-check counts as an auto-mode ✋ decision.
#
# AUDITABILITY. CONFIRMED means a named person agreed. --by is refused when it is obviously not a
# person: auto-mode / unattended, an agent role (ba, architect, mdl, gate, test, review, build,
# builder, lead, *-agent, subagent, assistant), a model or product (claude, gpt*, opus, sonnet,
# haiku, gemini, codex, copilot, claude ai, llm, bot — whole words, also with a version: "Opus 4.5";
# "Talbot" and "Claude Monet" pass), me / self / user /
# system, none / n/a / unknown / tbd, one letter, or spec, orchestrator, or a document reference
# ("brief §4", "the brief", "docs/brief", *.md / .txt / .json, any "/" or "§"). A dot alone is
# fine: "J. Smith" and "Dr. Jansen" are names; so is any non-Latin name (a CJK name), but not a symbol ("—", "🤖").
# (Field: five registers carry "| CONFIRMED | brief §4 |" — a CONFIRMED nobody can trace to a person.)
# It cannot prove a human; it is a guard against obvious non-persons, and it covers THIS WRITER
# ONLY. A direct edit of PROJECT.md can still write a CONFIRMED row, or a consentBy that is not
# auto-mode, and gate-check accepts it (has_confirmed_decision, auto_hand_pending). Making the
# gate apply the same check is a follow-up, not something this script solves.
#
# WHY (lean plan, 2026-12). PROJECT.md is the most rewritten file of a build — about 10 rewrites per
# build, 63 across five builds — each by an ad-hoc python patcher that had to rediscover the row
# shape; and "approve all 24 decisions" from a person had no tool at all.
#
# The register is found, and its Decisions table read, by bin/lib/decision-register.sh — the
# same code gate-check.sh uses ($GATE_REGISTER and the CLAUDE.local.md ## Wiring row included).
# Producer of what it reads: PROJECT.md comes from bin/init-project.sh (the mandatory first step).
#
# Exit: 0 written, or nothing to change (a confirm of an already-CONFIRMED row, by line id or
#       text) · 1 confirm: nothing matched · 2 usage, or no usable register (none, two differing
#       ones and none named, or no "| Stage |" Decisions table) · 3 refused: --by names no person,
#       or a pattern matched several rows without --all.
# Bash 3.2 safe; POSIX awk only.
set -uo pipefail

TOOLKIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/decision-register.sh
. "$TOOLKIT_DIR/bin/lib/decision-register.sh"

usage() { sed -n '3,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
die2() { echo "register: $1" >&2; exit 2; }

CMD="${1:-}"; [ $# -gt 0 ] && shift
case "$CMD" in add|confirm|list) ;; -h|--help) sed -n '2,56p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; *) usage ;; esac

PROJECT=""; SEL=""; STAGE=""; DECISION=""; STATUS=""; BY=""; REJECTED=""; COST=""; NOTE=""
HAND=0; DRY=0; ALL=0; ONLY_ASSUMED=0
need() { [ "$1" -ge 2 ] || die2 "$2 needs a value"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --stage)     need $# "$1"; STAGE="$2"; shift 2 ;;
    --decision)  need $# "$1"; DECISION="$2"; shift 2 ;;
    --confirmed) [ -z "$STATUS" ] || die2 "--confirmed and --assumed are exclusive"; STATUS=CONFIRMED; shift ;;
    --assumed)   [ -z "$STATUS" ] || die2 "--confirmed and --assumed are exclusive"; STATUS=ASSUMED; shift ;;
    --by)        need $# "$1"; BY="$2"; shift 2 ;;
    --rejected)  need $# "$1"; REJECTED="$2"; shift 2 ;;
    --cost)      need $# "$1"; COST="$2"; shift 2 ;;
    --note)      need $# "$1"; NOTE="$2"; shift 2 ;;
    --hand)      HAND=1; shift ;;
    --all)       ALL=1; shift ;;
    --dry-run)   DRY=1; shift ;;
    -h|--help)   sed -n '2,56p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)          die2 "unknown option '$1' (see bin/register.sh --help)" ;;
    *)           if [ -z "$PROJECT" ]; then PROJECT="$1"
                 elif [ "$CMD" = confirm ] && [ -z "$SEL" ]; then SEL="$1"
                 else die2 "unexpected argument '$1'"; fi; shift ;;
  esac
done
[ -n "$PROJECT" ] || usage
[ -d "$PROJECT" ] || die2 "not a directory: $PROJECT"
PROJECT="$(cd "$PROJECT" && pwd)"
# "--assumed" on list means "only ASSUMED rows"; it set STATUS above.
[ "$CMD" = list ] && [ "$STATUS" = ASSUMED ] && ONLY_ASSUMED=1

case "$STAGE" in
  "") ;; p|P) STAGE=P ;; [Ss]tage\ *) STAGE="${STAGE#[Ss]tage }" ;; esac
case "$STAGE" in ""|P|0|1|2|3|4|5|6|7) ;; *) die2 "--stage '$STAGE': one of P 0 1 2 3 4 5 6 7" ;; esac

for v in "$DECISION" "$BY" "$REJECTED" "$COST" "$NOTE"; do
  case "$v" in *"|"*) die2 "a value contains '|', which would split the table row: $v" ;; esac
  case "$v" in *$'\n'*|*$'\r'*) die2 "a value spans lines; a register row is one line" ;; esac
done

# person_ok <name> — does --by name a person? (the auditability rule, header)
person_ok() {
  local n; n="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  case "$n" in
    *.md|*.txt|*.json|*/*|*"§"*|*brief*) return 1 ;;   # "brief §4", "the brief", "docs/brief", "BUILD-BRIEF.md": a document, not a name ("J. Smith" is fine)
    ""|auto-mode|auto|automode|unattended|auto*mode*|agent|*-agent|*" agent"|subagent|sub-agent|assistant|*" assistant") return 1 ;;
    ba|architect|mdl|gate|test|review|build|builder|lead|"the lead"|reviewer|tester) return 1 ;;   # agent roles (agent-roles.md)
    claude|copilot|chatgpt|gpt|opus|sonnet|haiku|ai|llm|bot|dependabot|renovate|system|me|self|user|"the user"|spec|"the spec"|orchestrator|*" orchestrator") return 1 ;;
    none|"n/a"|na|nobody|unknown|tbd|-) return 1 ;;
  esac
  # Bot and model names as whole words, never as name fragments: "Talbot", "Abbot" and
  # "Claude Monet" are people; "renovate-bot", "github-actions[bot]", "Opus 4.5", "Sonnet-4",
  # "Claude Code", "claude.ai", "Claude (AI)", "gpt-4o" are not. w = the ASCII words, one space either side.
  local w; w=" $(printf '%s' "$n" | LC_ALL=C tr -c 'a-z0-9' ' ' | tr -s ' ' | sed 's/^ //; s/ $//') "
  case "$w" in *" bot "*|*" copilot "*|*" chatgpt "*|*" gpt "*|*" gpt"[0-9]*|*" llm "*|*" opus "*|*" sonnet "*|*" haiku "*|\
               *" gemini "*|*" codex "*|*" anthropic "*|*" claudecode "*) return 1 ;; esac
  # a version glued on ("claude3", "Sonnet4", "opus4", "chatgpt4"): still a model, not a name fragment
  case "$w" in *" claude"[0-9]*|*" sonnet"[0-9]*|*" opus"[0-9]*|*" haiku"[0-9]*|*" chatgpt"[0-9]*|*" gemini"[0-9]*|*" copilot"[0-9]*) return 1 ;; esac
  case "$w" in " claude "|" ai "|*" claude "[0-9]*|*" claude ai "*|*" claude code "*) return 1 ;; esac   # " claude " alone: "Claude 🤖"
  # one letter ("x", "A") is a placeholder, not a name
  case "$n" in [a-z]) return 1 ;; esac
  case "$n" in *[a-z]*) return 0 ;; esac
  # No ASCII letter: a name only if some other character is a letter (a CJK name, an accented Latin one), not
  # punctuation or a symbol ("—", "–", "🤖"). [[:alpha:]] under a UTF-8 locale; perl where none is installed.
  local loc
  for loc in C.UTF-8 en_US.UTF-8 UTF-8; do
    if printf 'é' | LC_ALL="$loc" grep -q '[[:alpha:]]' 2>/dev/null; then
      printf '%s' "$n" | LC_ALL="$loc" grep -q '[[:alpha:]]' 2>/dev/null && return 0
      return 1
    fi
  done
  command -v perl >/dev/null 2>&1 && printf '%s' "$n" | perl -CS -ne 'exit(/\p{L}/ ? 0 : 1)' 2>/dev/null && return 0
  return 1
}

# ── the register ───────────────────────────────────────────────────────────────────────────
mxtk_register_locate "$PROJECT"
if [ -n "$REG_SEL" ]; then
  case "$REG_SEL" in /*) REGISTER="$REG_SEL" ;; *) REGISTER="$PROJECT/$REG_SEL" ;; esac
  [ -f "$REGISTER" ] || die2 "the selected decision register does not exist: $REGISTER (\$GATE_REGISTER or the CLAUDE.local.md ## Wiring row)"
elif [ "$REG_DIFFER" = 1 ]; then
  printf 'register: %s differing decision registers — name one (GATE_REGISTER=<path> or the CLAUDE.local.md ## Wiring row "| Decision register | <path> |"):\n%s' "$REG_COUNT" "$REG_MATCHES" >&2
  exit 2
fi
[ -n "$REGISTER" ] && [ -f "$REGISTER" ] || die2 "no PROJECT.md in $PROJECT — run bin/init-project.sh $PROJECT first"
REGNAME="$(basename "$REGISTER")"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
awk -F'|' '{ h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h) } h == "stage" { f = 1; exit } END { exit !f }' "$REGISTER" \
  || die2 "no Decisions table in $REGISTER (a '| Stage | Decision | Status | Notes |' header). With a '## Decisions' section already there, make its table's first column Stage; without one, run bin/sync-project.sh $PROJECT (it appends the register sections)"

# rows → one line per Decisions-table data row, tab-separated:
#   line · stage · status-column index · status · auto-stamped (0/1) · decision · whole row
# Only rows of a "| Stage |" table count. gate-check.sh's readers fall back to every pipe row in a
# register with no such header; a writer must not (a new row would land after the Change-log
# table), so a header-less register is refused before rows() runs (has_decisions_table).
rows() {
  awk -F'|' -v autore="$MXTK_AUTO_STAMP_RE" "$DECISIONS_TABLE_AWK"'
    function trim(x) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", x); return x }
    {
      h = tolower(trim($2))
      if (h == "stage") {
        intab = 1; hdr = 1; sc = 0
        for (i = 3; i < NF; i++) if (tolower(trim($i)) == "status") sc = i
        next
      }
      if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
      s = trim($2); sub(/^[Ss]tage[ \t]*/, "", s)
      k = sc
      if (!k) { k = 4; for (i = 3; i < NF; i++) { v = toupper(trim($i)); if (v ~ /^(ASSUMED|CONFIRMED)([ \t]|$)/) { k = i; break } } }
      row = tolower($0); gsub(/[`*]/, "", row)
      # "-" for an empty cell: read splits on tabs, and IFS whitespace would fold an empty field away.
      st = trim($k); d = trim($3); if (s == "") s = "-"; if (st == "") st = "-"; if (d == "") d = "-"
      n++; out[n] = FNR "\t" s "\t" k "\t" st "\t" (row ~ autore ? 1 : 0) "\t" d "\t" $0; tab[n] = intab
    }
    END { for (i = 1; i <= n; i++) if (tab[i]) print out[i] }
  ' "$REGISTER" "$REGISTER"
}

# write_file <tmp> — replace the register atomically (same directory, so mv is a rename).
write_file() { mv "$1" "$REGISTER" || die2 "could not write $REGISTER"; }

is_hand_stage() { case "$1" in 0|3|4|7) return 0 ;; esac; return 1; }

# ── list ───────────────────────────────────────────────────────────────────────────────────
if [ "$CMD" = list ]; then
  n=0; na=0; nh=0
  while IFS=$'\t' read -r ln st _k status auto dec _row; do
    [ -n "$ln" ] || continue
    [ -n "$STAGE" ] && [ "$st" != "$STAGE" ] && continue
    up="$(printf '%s' "$status" | tr '[:lower:]' '[:upper:]')"
    case "$up" in ASSUMED*) isa=1 ;; *) isa=0 ;; esac
    ish=0; { [ "$auto" = 1 ] && is_hand_stage "$st"; } && ish=1
    [ "$ONLY_ASSUMED" = 1 ] && [ "$isa" = 0 ] && continue
    [ "$HAND" = 1 ] && [ "$ish" = 0 ] && continue
    n=$((n+1)); [ "$isa" = 1 ] && na=$((na+1)); [ "$ish" = 1 ] && nh=$((nh+1))
    [ ${#dec} -gt 110 ] && dec="${dec:0:107}..."
    printf '%s:%s\t%s\t%s%s\t%s\n' "$REGNAME" "$ln" "$st" "$( [ "$ish" = 1 ] && printf '✋ ' )" "${status%% *}" "$dec"
  done <<EOF
$(rows)
EOF
  echo "$n row(s); $na ASSUMED; $nh ✋ decision(s) assumed by auto-mode (gate-check counts these until a person confirms each)."
  exit 0
fi

# ── add ────────────────────────────────────────────────────────────────────────────────────
if [ "$CMD" = add ]; then
  [ -n "$STAGE" ] || die2 "--stage is required (P 0-7)"
  [ -n "$DECISION" ] || die2 "--decision is required"
  [ -n "$STATUS" ] || die2 "say --confirmed --by <person> (a person answered) or --assumed --rejected <alt> (a position taken)"
  if [ "$STATUS" = CONFIRMED ]; then
    [ -n "$BY" ] || { echo "register: --confirmed needs --by <the person who answered>" >&2; exit 3; }
    person_ok "$BY" || { echo "register: refused — CONFIRMED needs --by naming a person, not '$BY'. A position no person agreed to is ASSUMED (--assumed --rejected <alt>)." >&2; exit 3; }
  else
    [ -n "$REJECTED" ] || die2 "--assumed needs --rejected <the alternative you rejected> (interview-protocol.md: every assumption names it)"
    [ -n "$BY" ] || BY="auto-mode"
    [ "$BY" = auto-mode ] || person_ok "$BY" || { echo "register: --by '$BY' names no person; leave --by out for consentBy: auto-mode" >&2; exit 3; }
  fi
  if [ "$HAND" = 1 ]; then
    is_hand_stage "$STAGE" || die2 "--hand: the ✋ gates are Stages 0, 3, 4 and 7, not $STAGE"
    case "$DECISION" in "✋"*) ;; *) DECISION="✋ $DECISION" ;; esac
  fi
  notes="consentBy: $BY, consentAt: $NOW"
  [ -n "$REJECTED" ] && notes="$notes; rejected: $REJECTED"
  [ -n "$COST" ] && notes="$notes. Cost if wrong: $COST"
  [ -n "$NOTE" ] && notes="$notes; $NOTE"
  ROW="| $STAGE | $DECISION | $STATUS | $notes |"

  # Idempotent: the same row with any consentAt is already there.
  norm() { printf '%s' "$1" | sed 's/consentAt:[^,;|]*//; s/[[:space:]]*|[[:space:]]*/|/g; s/^[[:space:]]*//; s/[[:space:]\r]*$//'; }
  want="$(norm "$ROW")"; last=""; anchor=""
  while IFS=$'\t' read -r ln _st _k _s _a _d row; do
    [ -n "$ln" ] || continue
    if [ "$(norm "$row")" = "$want" ]; then echo "register: unchanged — $REGNAME:$ln already holds this row"; exit 0; fi
    last="$ln"
  done <<EOF
$(rows)
EOF
  # Anchor: after the last data row; in an empty table, after the header's separator.
  if [ -n "$last" ]; then anchor="$last"
  else
    anchor="$(awk -F'|' '{ h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h) }
      h == "stage" { hd = FNR; next } hd && FNR == hd + 1 && /^\|[ \t:|-]*-/ { print FNR; exit }' "$REGISTER")"
  fi
  [ -n "$anchor" ] || die2 "no '| Stage | Decision | Status | Notes |' table in $REGISTER — run bin/sync-project.sh $PROJECT (it appends the register sections)"
  if [ "$DRY" = 1 ]; then echo "register: would add after $REGNAME:$anchor —"; echo "$ROW"; exit 0; fi
  tmp="$REGISTER.register.$$"
  RG_ROW="$ROW" awk -v at="$anchor" '{ print } FNR == at { r = ENVIRON["RG_ROW"]; if ($0 ~ /\r$/) r = r "\r"; print r }' "$REGISTER" > "$tmp" || { rm -f "$tmp"; die2 "could not write $tmp"; }
  write_file "$tmp"
  echo "register: added $REGNAME:$((anchor+1)) — $ROW"
  exit 0
fi

# ── confirm ────────────────────────────────────────────────────────────────────────────────
[ -n "$BY" ] || { echo "register: confirm needs --by <the person who confirms>" >&2; exit 3; }
person_ok "$BY" || { echo "register: refused — confirming needs --by naming a person, not '$BY' (CONFIRMED is a person's consent)." >&2; exit 3; }
[ -n "$SEL" ] || [ "$ALL" = 1 ] || die2 "confirm: name a row (line id such as $REGNAME:42, or a piece of its decision text) or pass --all"
selnum=""
case "$SEL" in
  *:[0-9]*) selnum="${SEL##*:}" ;;
  *[!0-9]*|"") ;;
  *) selnum="$SEL" ;;
esac
case "$selnum" in *[!0-9]*) selnum="" ;; esac
# A line id names its file: "OTHER-TRACK.md:70" must not confirm line 70 of this register.
if [ -n "$selnum" ] && [ "$selnum" != "$SEL" ]; then
  case "${SEL%:*}" in "$REGNAME"|*/"$REGNAME") ;;
    *) die2 "confirm: '$SEL' names ${SEL%:*}, but the register is $REGISTER — give its own line ($REGNAME:<n>), or name the other register with GATE_REGISTER" ;;
  esac
fi
lsel="$(printf '%s' "$SEL" | tr '[:upper:]' '[:lower:]')"

targets=""; nt=0; matched=0; listing=""; done_n=0
while IFS=$'\t' read -r ln st k status auto dec _row; do
  [ -n "$ln" ] || continue
  [ -n "$STAGE" ] && [ "$st" != "$STAGE" ] && continue
  up="$(printf '%s' "$status" | tr '[:lower:]' '[:upper:]')"
  pending=0
  case "$up" in ASSUMED*) pending=1 ;; esac
  [ "$auto" = 1 ] && pending=1
  if [ -n "$selnum" ]; then
    [ "$ln" = "$selnum" ] || continue
    matched=1
    [ "$pending" = 1 ] || { echo "register: unchanged — $REGNAME:$ln is already $status (nothing to confirm)"; exit 0; }
  elif [ -n "$SEL" ]; then
    case "$(printf '%s' "$dec" | tr '[:upper:]' '[:lower:]')" in *"$lsel"*) ;; *) continue ;; esac
    [ "$pending" = 1 ] || { done_n=$((done_n+1)); continue; }
  else
    [ "$pending" = 1 ] || continue
  fi
  if [ "$HAND" = 1 ]; then { [ "$auto" = 1 ] && is_hand_stage "$st"; } || continue; fi
  nt=$((nt+1)); targets="$targets $ln:$k"
  listing="$listing  $REGNAME:$ln  stage $st  $dec"$'\n'
done <<EOF
$(rows)
EOF
if [ -n "$selnum" ] && [ "$matched" = 0 ]; then echo "register: $REGNAME:$selnum is not a Decisions row" >&2; exit 1; fi
# Idempotent like a line id: text that names only rows a person already confirmed changes nothing.
if [ "$nt" = 0 ] && [ "$done_n" -gt 0 ]; then echo "register: unchanged — '$SEL' matches $done_n row(s), already CONFIRMED (nothing to confirm)"; exit 0; fi
[ "$nt" -gt 0 ] || { echo "register: nothing to confirm — no ASSUMED row matches${SEL:+ '$SEL'}${STAGE:+ at stage $STAGE}" >&2; exit 1; }
if [ "$nt" -gt 1 ] && [ "$ALL" = 0 ]; then
  printf 'register: refused — %s rows match; name one by line id, or pass --all to confirm every one:\n%s' "$nt" "$listing" >&2
  exit 3
fi
if [ "$DRY" = 1 ]; then printf 'register: would confirm %s row(s) by %s:\n%s' "$nt" "$BY" "$listing"; exit 0; fi

tmp="$REGISTER.register.$$"
RG_BY="$BY" RG_NOW="$NOW" RG_T="$targets" awk -F'|' '
  BEGIN {
    OFS = "|"; by = ENVIRON["RG_BY"]; now = ENVIRON["RG_NOW"]
    nt = split(ENVIRON["RG_T"], t, " ")
    for (i = 1; i <= nt; i++) { split(t[i], p, ":"); col[p[1]] = p[2] }
  }
  # endof(s, from) — where a consentBy/consentAt value ends: the first , ; | or " ·" after it.
  function endof(s, from,   rest, e, j, c) {
    rest = substr(s, from); e = length(rest) + 1
    for (j = 1; j <= 3; j++) { c = index(rest, substr(",;|", j, 1)); if (c && c < e) e = c }
    c = index(rest, " ·"); if (c && c < e) e = c
    return from + e - 1
  }
  !(FNR in col) { print; next }
  {
    k = col[FNR]; cell = $k
    # the prior state, as written: "ASSUMED", or e.g. "CONFIRMED" on a row still stamped auto-mode
    prior = cell; gsub(/^[ \t]+|[ \t]+$/, "", prior); sub(/[ \t].*$/, "", prior); if (prior == "") prior = "unset"
    if (match(toupper(cell), /ASSUMED/)) $k = substr(cell, 1, RSTART - 1) "CONFIRMED" substr(cell, RSTART + 7)
    line = $0; low = tolower(line)
    oldby = ""; oldat = ""
    if (match(low, /[`*]*consentby[`*]*[ \t]*:[ \t]*[`*]*/)) {
      vs = RSTART + RLENGTH; ve = endof(line, vs)
      oldby = substr(line, vs, ve - vs); gsub(/^[ \t`*]+|[ \t`*]+$/, "", oldby)
      line = substr(line, 1, vs - 1) by substr(line, ve)
      be = vs + length(by)
      low = tolower(line)
      if (match(low, /[`*]*consentat[`*]*[ \t]*:[ \t]*[`*]*/)) {
        vs = RSTART + RLENGTH; ve = endof(line, vs)
        oldat = substr(line, vs, ve - vs); gsub(/^[ \t`*]+|[ \t`*]+$/, "", oldat)
        line = substr(line, 1, vs - 1) now " (was " prior " by " oldby (oldat != "" ? " at " oldat : "") ")" substr(line, ve)
      } else {
        line = substr(line, 1, be - 1) ", consentAt: " now " (was " prior " by " oldby ")" substr(line, be)
      }
      print line; next
    }
    # No consent stamp at all (e.g. "Assumed (auto-mode): x — rejected: y"): prepend one to Notes.
    n = k + 1
    if (n < NF) { v = $n; sub(/^[ \t]*/, "", v); $n = " consentBy: " by ", consentAt: " now " (was " prior "); " v }
    else $k = $k " consentBy: " by ", consentAt: " now " (was " prior ") "
    print
  }
' "$REGISTER" > "$tmp" || { rm -f "$tmp"; die2 "could not write $tmp"; }
write_file "$tmp"
printf 'register: confirmed %s row(s) by %s at %s:\n%s' "$nt" "$BY" "$NOW" "$listing"
echo "  Run bin/gate-check.sh $PROJECT to see the ✋ count and the gates re-read."
exit 0
