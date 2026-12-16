#!/usr/bin/env bash
# register.sh — write and confirm decision-register rows in the form gate-check parses.
#
# FIELD STATUS: no field run yet — verified only on a fictional fixture (tests/wave2/test-register-command.sh).
#
# usage:
#   bin/register.sh add     <project> --stage <P|0-7> --decision "<text>" \
#                           (--confirmed --by <person> | --assumed --by <who, or auto-mode>)
#   bin/register.sh confirm <project> (--line <N> | --match "<text in the Decision cell>") --by <person>
#   bin/register.sh [--register <file>] ...        (default: <project>/PROJECT.md)
#
# WHY. PROJECT.md's Decisions table is edited by hand; a hand edit drifts from what
# gate-check.sh reads ("| 3 | ... | ASSUMED | consentBy: auto-mode · consentAt: ... |"), and the
# "N decision(s) assumed by auto-mode — confirm before release" count it prints then either
# never drops or drops for the wrong reason. `confirm` flips ONE row — Status CONFIRMED,
# consentBy the named person, consentAt today — and touches nothing else. `--line` is the
# number gate-check prints ("PROJECT.md:42 (Stage 3)").
#
# Producer/consumer: the consumer is gate-check.sh auto_hand_pending() (the count) and
# has_confirmed_decision() (the Stage 3/4/7 gates). The producer of the rows is this command,
# the checkpoints, and gate-check --adopt. It never edits anything but the Decisions table.
set -uo pipefail

die() { echo "register.sh: $*" >&2; exit 2; }

REG=""; ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --register) REG="${2:-}"; shift 2 || die "--register needs a file" ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"
CMD="${1:-}"; PROJ="${2:-}"
[ -n "$CMD" ] && [ -n "$PROJ" ] || { sed -n 3,12p "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
shift 2
[ -n "$REG" ] || REG="$PROJ/PROJECT.md"
[ -f "$REG" ] || die "no decision register at $REG (scaffold one: bin/init-project.sh $PROJ)"

STAGE=""; DECISION=""; MODE=""; BY=""; LINE=""; MATCH=""
while [ $# -gt 0 ]; do
  case "$1" in
    --stage)     STAGE="${2:-}"; shift 2 ;;
    --decision)  DECISION="${2:-}"; shift 2 ;;
    --confirmed) MODE=CONFIRMED; shift ;;
    --assumed)   MODE=ASSUMED; shift ;;
    --by)        BY="${2:-}"; shift 2 ;;
    --line)      LINE="${2:-}"; shift 2 ;;
    --match)     MATCH="${2:-}"; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done
TODAY="$(date -u +%Y-%m-%d)"
clean() { case "$1" in *'|'*|*$'\n'*) die "'|' and newlines break the table row — reword: $1" ;; esac; }

TMP="$(mktemp "${TMPDIR:-/tmp}/register.XXXXXX")" || die "mktemp failed"
trap 'rm -f "$TMP"' EXIT

case "$CMD" in
  add)
    case "$STAGE" in P|p|[0-7]) ;; *) die "--stage must be P or 0-7" ;; esac
    [ -n "$DECISION" ] || die "--decision is required"
    [ -n "$MODE" ] || die "say --confirmed or --assumed"
    [ -n "$BY" ] || die "--by is required (who decided; for an assumed row, who consented, or auto-mode)"
    [ "$MODE" = CONFIRMED ] && [ "$BY" = auto-mode ] && die "a CONFIRMED row needs a person in --by, not auto-mode"
    clean "$DECISION"; clean "$BY"
    row="| $(printf '%s' "$STAGE" | tr a-z A-Z) | $DECISION | $MODE | consentBy: $BY · consentAt: $TODAY |"
    awk -v row="$row" '
      /^##[ \t]+Decisions/ { insec = 1 }
      insec && /^\|/ { intab = 1; print; next }
      insec && intab && !/^\|/ { print row; done = 1; insec = 0; intab = 0 }
      insec && /^##[ \t]/ && !/Decisions/ { if (!done) { print row; print ""; done = 1 }; insec = 0 }
      { print }
      END { if (insec && !done) { print row; done = 1 }; exit !done }
    ' "$REG" > "$TMP" || {
      printf '\n## Decisions\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n%s\n' "$row" | cat "$REG" - > "$TMP"; }
    cat "$TMP" > "$REG"
    echo "Recorded in $REG: $row" ;;
  confirm)
    [ -n "$BY" ] || die "--by <person> is required"
    [ "$BY" = auto-mode ] && die "--by must be a person, not auto-mode"
    clean "$BY"
    [ -n "$LINE" ] || [ -n "$MATCH" ] || die "name the row: --line <N> or --match \"<text>\""
    awk -F'|' -v line="$LINE" -v match_="$MATCH" -v by="$BY" -v today="$TODAY" '
      FNR == NR { if ($0 ~ /^\|[ \t:|-]*-[ \t\r:|-]*$/) sep[FNR] = 1; next }
      function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
      { out[FNR] = $0 }
      /^[ \t\r]*$/ { next }
      !/^\|/ { intab = 0; next }
      sep[FNR + 1] { intab = (tolower(trim($2)) == "stage"); next }
      sep[FNR] { next }
      intab && NF >= 5 {
        hit = (line != "" && FNR == line + 0) || (match_ != "" && index($3, match_) > 0)
        if (!hit) next
        nhit++; target = FNR
        st = toupper(trim($4)); notes = trim($5)
        st_ok = (st ~ /^(ASSUMED|OPEN)/) || st == "CONFIRMED"
        if (!st_ok) bad = FNR
      }
      END {
        if (nhit != 1) { printf "%d\n", nhit > "/dev/stderr"; exit 3 }
        if (bad) exit 4
        n = split(out[target], f, "|")
        notes = trim(f[5])
        if (match(notes, /consentBy[ \t]*:[ \t]*/)) {
          # the value runs to the next " ·", "," or ";" (or the end): replace all of it, not one token
          head = substr(notes, 1, RSTART - 1); rest = substr(notes, RSTART + RLENGTH); e = length(rest) + 1
          p1 = index(rest, " ·"); p2 = index(rest, ","); p3 = index(rest, ";")
          if (p1 && p1 < e) e = p1; if (p2 && p2 < e) e = p2; if (p3 && p3 < e) e = p3
          notes = head "consentBy: " by substr(rest, e)
        } else notes = (notes == "" ? "" : notes " · ") "consentBy: " by
        if (notes ~ /consentAt[ \t]*:[ \t]*[0-9-]+/) sub(/consentAt[ \t]*:[ \t]*[0-9-]+/, "consentAt: " today, notes)
        else notes = notes " · consentAt: " today
        row = "|" f[2] "|" f[3] "| CONFIRMED | " notes " |"
        for (i = 1; i <= FNR; i++) print (i == target ? row : out[i])
      }
    ' "$REG" "$REG" > "$TMP"
    rc=$?
    case $rc in
      0) cat "$TMP" > "$REG"; echo "Confirmed in $REG: now CONFIRMED, consentBy: $BY, consentAt: $TODAY" ;;
      3) die "expected exactly one Decisions-table row from --line/--match; the count is above — give a more specific selector" ;;
      4) die "that row's Status is not ASSUMED/OPEN/CONFIRMED — refusing to rewrite it" ;;
      *) die "could not rewrite $REG (awk exit $rc)" ;;
    esac ;;
  *) die "unknown command: $CMD (add | confirm)" ;;
esac
