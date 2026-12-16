#!/usr/bin/env bash
# short-brief.sh — the one-page brief a builder reads just before ONE module is built.
#
# WHAT. A projection, not a second authoring pass: the module's still-to-build rows from
# architecture/build-plan.md plus the decision-bearing sections of its full brief
# (architecture/modules/<M>/module-brief.md) — domain summary, screens per role, access table,
# validation rules, golden-path data effects, and every UNCHECKED open question. Everything
# else in the full brief (test plan, wiring-sweep text, folder/step tables, ready-check, comment
# blocks) is left out. The full brief stays the source; this is regenerated, never committed.
#
# WHY. A/B 2026-12 (tests/wave2/fixtures/short-brief/AB.md): same task ("write the build
# checklist"), 3 fresh agents per arm, 23-point mechanical answer key written before the runs.
# Full brief + project plan (1219 words) scored 23/23 x3; a one-page twin (322 words) 23/23 x3.
# Equal quality at ~1/4 the words. The fixture is small: it shows "no loss", not "gain".
#
# PRODUCER FOR EVERY CONSUMER. Reads the plan (Stage 4, brd-to-build-plan.md) and the brief
# (module-brief.md). Read-only; never blocks anything — the full brief and plan stay the gate
# artifacts. Prints the brief to stdout and a word count to stderr.
#
# Usage: short-brief.sh <project-dir> <Module>
# Exit:  0 printed · 2 no plan / no brief / the module has no State=todo row in the plan
set -u
P="${1:-}"; M="${2:-}"
[ -n "$P" ] && [ -n "$M" ] || { echo "usage: short-brief.sh <project-dir> <Module>" >&2; exit 2; }
PLAN="$P/architecture/build-plan.md"
BRIEF="$P/architecture/modules/$M/module-brief.md"
[ -f "$PLAN" ]  || { echo "short-brief: no $PLAN" >&2; exit 2; }
[ -f "$BRIEF" ] || { echo "short-brief: no $BRIEF (write the full brief first)" >&2; exit 2; }

ROWS="$(awk -F'|' -v m="$M" '
  function trim(s){ gsub(/^[ \t]+|[ \t]+$/,"",s); return s }
  /^\|/ {
    if (!hdr) { for (i=2;i<NF;i++){ c[tolower(trim($i))]=i } if (c["module"] && c["state"]) hdr=1; next }
    if ($0 ~ /^\|[-| :]+$/) next
    if (trim($(c["module"]))!=m) next
    if (tolower(trim($(c["state"])))!="todo") next
    if (toupper(trim($(c["element"])))=="BRIEF") next
    out=""; for (i=2;i<NF;i++) out=out (i>2?" | ":"") trim($i)
    print "- " out
  }' "$PLAN")"
[ -n "$ROWS" ] || { echo "short-brief: $M has no State=todo row in the plan" >&2; exit 2; }

section() { # <heading prefix> [unchecked] -> body lines of that heading, HTML comments dropped
  awk -v h="$1" -v u="${2:-}" '
    /^#+ / { on = (index($0, h)==1); c=0; next }
    !on { next }
    c { if ($0 ~ /-->/) c=0; next }
    /^<!--/ { if ($0 !~ /-->/) c=1; next }
    NF { if (u=="" || $0 ~ /^- \[ \]/) print }' "$BRIEF"
}

OUT="$(
echo "# $M — build brief (generated from build-plan.md + module-brief.md; the full brief stays the source)"
echo; echo "## Rows to build (State=todo)"; echo "$ROWS"
for s in "### Domain summary" "### Screens per role" "### Access table" "### Field-level validation" "### Golden-path data effects"; do
  b="$(section "$s")"
  if [ -n "$b" ]; then echo; echo "## ${s#\#\#\# }"; echo "$b"; fi
done
oq="$(section "### Open business questions" unchecked)"
echo; echo "## OPEN DECISIONS — stop signs"
if [ -n "$oq" ]; then echo "$oq"; echo "Do not build around these; surface each to the user."; else echo "none unchecked"; fi
)"
printf '%s\n' "$OUT"
echo "short-brief: $M — $(printf '%s' "$OUT" | wc -w | tr -d ' ') words" >&2
