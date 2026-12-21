#!/usr/bin/env bash
# row-trailers.sh — print the git commit trailers that tie a model commit to its build-plan row.
#
#   ./bin/row-trailers.sh 16            ->  Row: 16
#                                           Claims: /pages/0/x, F001/domainEntities/Order/attributes/*
#   ./bin/row-trailers.sh 16,17|16-19   several rows: one `Row:` line, claims of all of them
#
# Use in the commit that follows an exec.sh write (skills/iterative-build-loop.md, "Committing
# after an exec"):   git commit -m "Row 16: orders page" -m "$(./bin/row-trailers.sh 16)" -- <paths>
# then read it back:  git log --format='%h %(trailers:key=Row,valueonly) %(trailers:key=Claims,valueonly)'
#
# WHY (2026-12, plan-enforcement design). exec.sh tags every write `row: 16` in docs/BUILD-LOG.md
# (#948), but the git history carried only free subject prose, so "which commit built row 16, and
# what did it claim" meant reading the BUILD-LOG next to `git log` by timestamp. This toolkit makes
# no model commit itself except `exec.sh --commit-first`, which commits the PREVIOUS write's pending
# state (the wrong row), so the model-writing agent commits and this script is the one place that
# composes the trailers.
#
# PRODUCERS (guard rule 5): the row ids come from architecture/build-plan.md, written at Stage 4
# (skills/brd-to-build-plan.md); the claims come from that plan's `claims:` blocks, Step 5b, read by
# project-bin/_claims.sh (the single reader). exec.sh prints the exact command after every applied
# write it tagged `row: N`, so the trailer is reached from the step that makes the row identity.
#
# Exit: 0 trailers printed (a row with no claims prints `Row:` alone); 1 a row is not a numbered row
# of the plan, or there is no plan: a warning on stderr, NO trailer on stdout, so a commit made with
# `-m "$(...)"` gets no empty trailer. Never blocks anything; it only prints.
# Claims are the plan's own pointers, capped at 12 (`(+N more)`) to keep the trailer one line.
# Claims sit under the plan row they follow; a plan that puts one block after a whole table
# attributes it to the last row of that table (the reader's contract, not this script's).
# Bash 3.2 safe; awk only.
set -u
_RT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$_RT_DIR/_common.sh"
. "$_RT_DIR/_rows.sh"
. "$_RT_DIR/_claims.sh"

[ $# -ge 1 ] && [ "$1" != -h ] && [ "$1" != --help ] || { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
PLAN="${2:-$PROJECT_ROOT/architecture/build-plan.md}"
[ -f "$PLAN" ] || { echo "row-trailers.sh: no build plan at $PLAN; no trailer printed" >&2; exit 1; }

_mxtk_rows_parse_set "$1" || { echo "row-trailers.sh: '$1' is not a row number, list (16,17) or range (16-19); no trailer printed" >&2; exit 1; }
_mxtk_rows_plan_rows "$PLAN"
ROWS=""; BAD=""
for n in $_ROWSET; do
  case "$_PLAN_ROWS" in *" $n "*) ROWS="$ROWS${ROWS:+,}$n" ;; *) BAD="$BAD${BAD:+,}$n" ;; esac
done
[ -n "$BAD" ] && echo "row-trailers.sh: row(s) $BAD are not numbered rows of ${PLAN#"$PROJECT_ROOT"/}" >&2
[ -n "$ROWS" ] || { echo "row-trailers.sh: no trailer printed" >&2; exit 1; }

CLAIMS="$(mxtk_extract_claims_tsv "$PLAN" 2>/dev/null | awk -F'\t' -v rows=",$ROWS," '
  { r = $4; gsub(/[`*_ ]/, "", r); sub(/^\|/, "", r); sub(/\|.*/, "", r)
    if (r !~ /^[0-9]+$/) next
    if (index(rows, "," (r + 0) ",") == 0) next
    p = $5; if ($6 != "-") p = p " (" $6 ")"
    if (!(p in seen)) { seen[p] = 1; n++; if (n <= 12) out = out (out == "" ? "" : ", ") p }
  }
  END { if (n > 12) out = out " (+" (n - 12) " more)"; print out }')"
echo "Row: $ROWS"
[ -n "$CLAIMS" ] && echo "Claims: $CLAIMS"
exit 0
