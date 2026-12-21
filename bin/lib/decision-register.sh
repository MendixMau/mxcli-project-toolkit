#!/usr/bin/env bash
# decision-register.sh — the ONE copy of how the PROJECT.md decision register is FOUND and READ.
#
# Two readers share it: bin/gate-check.sh (which grades the register) and bin/register.sh (which
# writes rows into it). Before this file both lived only inside gate-check.sh, so a writer had to
# copy them, and a copied parser is the one that drifts (bin/lib/discover-brds.sh's header: "the
# fix does not travel"). The template the register starts from is bin/lib/register-skeleton.sh.
#
# Sourced, never executed. Side-effect free: it only sets variables.

# DECISIONS_TABLE_AWK — the shared prefix every Decisions-table reader starts with (#676).
# Pass the register TWICE ("$f" "$f"): the first pass records which lines are separator rows
# (|---|---|), so the second can tell a header row from a data row by looking one line ahead.
#   - a blank line is skipped, never an end of table: a Decisions table split by a blank line
#     ("| 1 | scope | OPEN |", blank, "| 3 | architecture | CONFIRMED |") used to hide every row
#     after the blank, and Stage 3 FAILed over a CONFIRMED row in plain sight;
#   - any other non-pipe line (a heading, prose) still ends the table;
#   - so does a new header row (followed by a separator) whose first cell is not "Stage", so an
#     Open-questions table after a blank line ("| # | Question | Raised at | Status |") is
#     never read as Decisions. A new "| Stage |" header falls through and re-opens the table.
# The separator test allows a trailing \r: a CRLF register's separator must still mark the
# Open-questions header, or its rows read as Decisions after a blank line (a false PASS).
# Line numbers in the reader bodies must use FNR, not NR (NR counts both passes).
DECISIONS_TABLE_AWK='
    FNR == NR { if ($0 ~ /^\|[ \t:|-]*-[ \t\r:|-]*$/) sep[FNR] = 1; next }
    /^[ \t\r]*$/ { next }
    !/^\|/ { intab = 0; next }
    sep[FNR + 1] { h0 = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h0); if (h0 != "stage") { intab = 0; next } }
'

# MXTK_AUTO_STAMP_RE — a Decisions row still stamped by auto-mode (#624), matched against the row
# LOWERCASED with ` and * removed. Such a row on a ✋ stage is a "✋ decision assumed by auto-mode"
# whatever its status says; a person clears it by naming themselves in consentBy. Pass it to awk
# with -v (awk turns the \t into a tab, which is what the bracket wants).
MXTK_AUTO_STAMP_RE='consentby[ \t]*:[ \t]*auto-mode'

# mxtk_register_locate <project-dir> — find the decision register. Sets:
#   REGISTER    the register to read: the one candidate, or the first of byte-identical copies;
#               the LAST candidate when they differ (callers must check REG_DIFFER, never use it)
#   REG_MATCHES every candidate, one "  <path>" line each
#   REG_COUNT / REG_FIRST / REG_DIFFER (1 = two candidates differ: the caller must not guess)
#   REG_SEL     an explicit choice, raw: $GATE_REGISTER, else the "Decision register" row of
#               CLAUDE.local.md ## Wiring; empty when neither names one. Resolving it against the
#               project and refusing a missing file is the caller's job (each words it its own way).
# Candidates: PROJECT.md, PROJECT-*.md siblings (bug65: a second track's register), and
# analysis/*/PROJECT.md (the PROJECT-D case: a live register under analysis/ while an abandoned
# stub survives at the root — gate-check.sh's register-resolution comment has the full story).
mxtk_register_locate() {
  local dir="$1" candidate
  REGISTER=""; REG_MATCHES=""; REG_COUNT=0; REG_FIRST=""; REG_DIFFER=0
  for candidate in "$dir/PROJECT.md" "$dir"/PROJECT-*.md "$dir"/analysis/*/PROJECT.md; do
    [ -f "$candidate" ] || continue
    REG_MATCHES="${REG_MATCHES}  $candidate"$'\n'
    REG_COUNT=$((REG_COUNT + 1))
    if [ -z "$REG_FIRST" ]; then
      REG_FIRST="$candidate"
    elif ! cmp -s "$REG_FIRST" "$candidate"; then
      REG_DIFFER=1
    fi
    REGISTER="$candidate"
  done
  # With only identical copies, grade the first — deterministic, and every copy says the same.
  [ "$REG_DIFFER" = "0" ] && REGISTER="$REG_FIRST"

  REG_SEL="${GATE_REGISTER:-}"
  if [ -z "$REG_SEL" ] && [ -f "$dir/CLAUDE.local.md" ]; then
    REG_SEL="$(awk -F'|' '
      /^## Wiring/ { w = 1; next }
      /^## / { w = 0 }
      w && /^\|/ && tolower($2) ~ /decision register/ {
        p = $3
        gsub(/`/, "", p)
        gsub(/^[ \t]+|[ \t]+$/, "", p)
        if (p != "") { print p; exit }
      }' "$dir/CLAUDE.local.md")"
  fi
  return 0
}
