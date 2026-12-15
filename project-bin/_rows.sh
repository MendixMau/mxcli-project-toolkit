#!/usr/bin/env bash
# _rows.sh — which build-plan row (or change request, or urgent reason) a model write belongs to.
# Sourced by project-bin/exec.sh (installed as bin/_rows.sh). Slice 1 of the plan-enforcement
# design: WARN-ONLY. Nothing here refuses a write; an unresolvable identity prints one WARN line on
# stderr and the BUILD-LOG detail cell says `no-row`.
#
# PRODUCERS (guard rule: every consumer names the mandatory step that makes what it reads):
#   architecture/build-plan.md  — Stage 4, skills/brd-to-build-plan.md (the numbered `| N | KIND | ...` rows)
#   PROJECT.md `## Change log`  — skills/change-intake.md (lead writes the CR rows)
#   `-- rows: N[,M]` header     — the mdl-agent, per skills/iterative-build-loop.md; same line bin/row-groups.sh reads
#   docs/URGENT.tsv             — written by exec.sh itself (--urgent); its reader (the reconcile obligation) is slice 2
#
# PURE BASH, no process starts (exec.sh's per-exec process budget is counted; the plan is read once
# here, no second Python start). The row-number grammar below is the same as bin/row-groups.sh's:
# a plan row is a table line with >= 7 cells whose first cell is digits and second is upper-case
# (code/bold marks stripped), and a `-- rows:` header takes `16`, `16,17` and `16-19`. A script file
# name (`16-orders.mdl`, `16-19-x.mdl`) counts as a row id only when that number is a row of the
# plan: row-groups.sh needs `Row groups: on` for names because scripts are often numbered on their
# own sequence, so a name that is not a plan row is simply not an identity (never a WARN of its own).
#
# Layouts: everything resolves from <project-root> (PROJECT_ROOT from _common.sh: single-tree, or
# the .mpr under app/); the plan, the register and docs/ sit at the project root in both.
# Bash 3.2 safe (macOS / Git Bash): no ${v,,}, no associative arrays, no mapfile.
#
# Sets (never prints, except WARN lines on stderr):
#   ROW_NOTE      BUILD-LOG detail text: `row: 16,17`, `urgent: <reason>`, `no-row`, `exempt` or ""
#                 (a valid --cr leaves it "": exec.sh's own `cr: CR-NN` tag already says it)
#   ROW_URGENT    1 when the write is an accepted urgent write (exec.sh then logs it to URGENT.tsv)

_mxtk_rows_plan_rows() {  # $1=plan file -> _PLAN_ROWS=" 1 2 16 " (numbered rows)
  local line c0 rest c1 bars
  _PLAN_ROWS=" "
  [ -f "$1" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    [[ "$line" == "|"* ]] || continue
    bars="${line//[^|]/}"; [ "${#bars}" -ge 6 ] || continue
    c0="${line#|}"; c0="${c0%%|*}"; rest="${line#|*|}"; c1="${rest%%|*}"
    c0="${c0//[\` *_$'\r']/}"; c1="${c1//[\` *_$'\r']/}"
    [[ "$c0" =~ ^[0-9]+$ && "$c1" =~ ^[A-Z]+$ ]] && _PLAN_ROWS="$_PLAN_ROWS$((10#$c0)) "
  done < "$1"
  return 0
}

_mxtk_rows_parse_set() {  # $1 = text after "rows:" -> _ROWSET=" 16 17 " (ranges expanded, capped at 50)
  local v="${1//–/-}" p a b n
  _ROWSET=" "
  [[ "$v" =~ ^[0-9,[:space:]-]+ ]] || return 1
  v="${BASH_REMATCH[0]//,/ }"
  for p in $v; do
    a="${p%%-*}"; b="${p#*-}"; [ "$b" = "$p" ] && b="$a"
    [[ "$a" =~ ^[0-9]+$ && "$b" =~ ^[0-9]+$ ]] || continue
    a=$((10#$a)); b=$((10#$b)); [ "$b" -ge "$a" ] && [ $((b - a)) -lt 50 ] || b="$a"
    n="$a"; while [ "$n" -le "$b" ]; do _ROWSET="$_ROWSET$n "; n=$((n + 1)); done
  done
  [ "$_ROWSET" != " " ]
}

_mxtk_rows_header() {  # $1=script -> _ROWSET from the first `-- rows:` line (first 200 lines)
  local line i=0
  [ -f "$1" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    i=$((i + 1)); [ "$i" -le 200 ] || break
    if [[ "$line" =~ ^[[:blank:]]*--[[:blank:]]*[Rr][Oo][Ww][Ss]?[[:blank:]]*:(.*)$ ]]; then
      _mxtk_rows_parse_set "${BASH_REMATCH[1]}"; return $?
    fi
  done < "$1"
  return 1
}

_mxtk_rows_name() {  # $1=script basename -> _ROWSET from `16-…` / `16-19-…`
  local b="${1##*/}" a n
  _ROWSET=" "
  [[ "$b" =~ ^([0-9]+)(-([0-9]+)-)?- ]] || return 1
  a=$((10#${BASH_REMATCH[1]})); n="${BASH_REMATCH[3]:-}"
  if [ -n "$n" ] && [ $((10#$n)) -ge "$a" ] && [ $((10#$n - a)) -lt 20 ]; then
    _mxtk_rows_parse_set "$a-$((10#$n))"
  else
    _ROWSET=" $a "
  fi
}

# _mxtk_rows_cr_status <register> <CR-NN> -> sets _CR_STATUS (leading word, lower case) or "" when
# the id is not in `## Change log`. `\|` inside a cell is protected before the split.
_mxtk_rows_cr_status() {
  local reg="$1" id="$2" line in_sec=0 c0 st
  local -a cells
  _CR_STATUS=""
  [ -f "$reg" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line//$'\r'/}"
    if [[ "$line" == "## "* ]]; then [[ "$line" == "## Change log"* ]] && in_sec=1 || in_sec=0; continue; fi
    [ "$in_sec" = 1 ] || continue
    [[ "$line" == "|"* ]] || continue
    line="${line//\\|/$'\001'}"
    IFS='|' read -ra cells <<< "$line"
    c0="${cells[1]:-}"; c0="${c0//[\` *_ ]/}"
    [ "$c0" = "$id" ] || continue
    st="${cells[8]:-}"; st="${st//[\`*_]/}"
    [[ "$st" =~ ^[[:blank:]]*([A-Za-z]+) ]] && st="${BASH_REMATCH[1]}" || st=""
    case "$st" in
      [Aa][Gg][Rr][Ee][Ee][Dd]) st=agreed ;; [Aa][Pp][Pp][Ll][Ii][Ee][Dd]) st=applied ;;
      [Aa][Ss][Ss][Uu][Mm][Ee][Dd]) st=assumed ;; *) ;;   # any other word: shown as written, never buildable
    esac
    _CR_STATUS="$st"; return 0
  done < "$reg"
  return 1
}

# mxtk_rows_resolve <project-root> <script> <cr-id> <urgent-reason> <patch 0|1> <exempt 0|1>
mxtk_rows_resolve() {
  local root="$1" script="$2" cr="$3" urgent="$4" patch="$5" exempt="$6"
  local plan="$root/architecture/build-plan.md" n ok="" bad="" w
  local -a _words
  ROW_NOTE=""; ROW_URGENT=0
  if [ "$patch" = 1 ]; then ROW_NOTE="no-row"; return 0; fi   # --patch: never checked, never warned
  if [ "$exempt" = 1 ]; then ROW_NOTE="exempt"; return 0; fi
  # 1. --urgent: a reason of 5+ words, else WARN and read as if it had not been given.
  if [ -n "$urgent" ]; then
    read -ra _words <<< "$urgent"
    if [ "${#_words[@]}" -ge 5 ]; then
      ROW_URGENT=1; urgent="${urgent//[|$'\n'$'\r'$'\t']/ }"
      urgent="${urgent// · / - }"; urgent="${urgent//steps: /steps - }"   # doctor reads ' · ' and 'steps: ' in the cell
      ROW_NOTE="urgent: $urgent"; return 0
    fi
    echo "⚠ --urgent needs a reason of 5+ words (got ${#_words[@]}); read as no row. Say what is broken and who is blocked." >&2
  fi
  # 2. --cr: must be in the register's Change log with a buildable status.
  if [ -n "$cr" ]; then
    if ! _mxtk_rows_cr_status "$root/PROJECT.md" "$cr"; then
      echo "⚠ --cr $cr is not in PROJECT.md '## Change log' — log the ask first (skills/change-intake.md). Not a row." >&2
    else
      case "$_CR_STATUS" in
        agreed|applied|assumed|proven|accepted) return 0 ;;
        *) echo "⚠ --cr $cr has status '${_CR_STATUS:-?}', not agreed / applied / assumed / proven / accepted — nobody has OKed building it. Not a row." >&2 ;;
      esac
    fi
  fi
  # 3. the script's `-- rows:` header, then 4. a numbered file name; both checked against the plan.
  if ! _mxtk_rows_plan_rows "$plan"; then ROW_NOTE="no-row (no build plan)"; return 0; fi
  if _mxtk_rows_header "$script"; then
    for n in $_ROWSET; do case "$_PLAN_ROWS" in *" $n "*) ok="$ok${ok:+,}$n" ;; *) bad="$bad${bad:+,}$n" ;; esac; done
    [ -n "$bad" ] && echo "⚠ -- rows: header names row(s) $bad, not numbered rows of architecture/build-plan.md." >&2
    [ -n "$ok" ] && { ROW_NOTE="row: $ok"; return 0; }
  elif _mxtk_rows_name "$script"; then
    for n in $_ROWSET; do case "$_PLAN_ROWS" in *" $n "*) ok="$ok${ok:+,}$n" ;; esac; done
    [ -n "$ok" ] && { ROW_NOTE="row: $ok"; return 0; }
  fi
  ROW_NOTE="no-row"
  echo "⚠ This write names no build-plan row: add '-- rows: N' to the script, pass --cr CR-NN, or --urgent \"<reason>\". Warn only for now (tagged no-row)." >&2
  return 0
}

# mxtk_urgent_log <project-root> <script-name> <reason> <mode> -> appends docs/URGENT.tsv, sets URGENT_ID
mxtk_urgent_log() {
  local root="$1" name="$2" reason="$3" mode="$4" f="$1/docs/URGENT.tsv" line max=0 n who when
  URGENT_ID=""
  mkdir -p "$root/docs" 2>/dev/null || return 1
  if [ -f "$f" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      [[ "$line" =~ ^U-([0-9]+)$'\t' ]] || continue
      n=$((10#${BASH_REMATCH[1]})); [ "$n" -gt "$max" ] && max="$n"
    done < "$f"
  else
    printf 'id\twhen\twho\tmode\tscript\treason\treconciled-as\n' > "$f" || return 1
  fi
  URGENT_ID="$(printf 'U-%02d' $((max + 1)))"
  who="$(git -C "$root" config user.name 2>/dev/null || true)"; [ -n "$who" ] || who="agent"
  if [ -n "${EPOCHSECONDS:-}" ]; then printf -v when '%(%Y-%m-%dT%H:%M:%S%z)T' -1; else when="$(date '+%Y-%m-%dT%H:%M:%S%z')"; fi
  reason="${reason//[$'\t\n\r']/ }"; who="${who//[$'\t\n\r']/ }"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t\n' "$URGENT_ID" "$when" "$who" "$mode" "$name" "$reason" >> "$f" || { URGENT_ID=""; return 1; }
}
