#!/usr/bin/env bash
# short-brief.sh — the one-page brief a builder reads just before ONE module is built.
#
# WHAT. A projection, not a second authoring pass: the module's still-to-build rows from
# architecture/build-plan.md plus the decision-bearing sections of its full brief
# (architecture/modules/<M>/module-brief.md) — roles & journeys, screens, access table,
# validation, golden-path effects, domain summary, cross-module dependencies, arch constraints,
# build skills, and every UNCHECKED open question. Test plan, wiring-sweep text, folder/step
# tables and the ready-check are left out. The full brief stays the source; this is regenerated,
# never committed. A section the brief lacks (or has renamed) is reported on stderr as a WARN,
# never skipped silently.
#
# STATUS. Not yet shown better than the full brief: the A/B that decides whether this replaces
# the full brief as dispatch input is being redone (issue #971). Until then it is an option.
#
# No field run yet.
#
# PRODUCER FOR EVERY CONSUMER. Reads the plan (Stage 4, brd-to-build-plan.md) and the brief
# (module-brief.md). Read-only; never blocks anything — the full brief and plan stay the gate
# artifacts. Prints the brief to stdout and a word count to stderr.
#
# Usage: short-brief.sh <project-dir> <Module>      (SHORT_BRIEF_ALL=1 also lists built rows)
# Exit:  0 printed · 2 no plan / no brief / the module has no unbuilt row in the plan (SHORT_BRIEF_ALL=1 lists built ones too)
set -u
P="${1:-}"; M="${2:-}"
[ -n "$P" ] && [ -n "$M" ] || { echo "usage: short-brief.sh <project-dir> <Module>" >&2; exit 2; }
PLAN="$P/architecture/build-plan.md"
BRIEF="$P/architecture/modules/$M/module-brief.md"
[ -f "$PLAN" ]  || { echo "short-brief: no $PLAN" >&2; exit 2; }
[ -f "$BRIEF" ] || { echo "short-brief: no $BRIEF (write the full brief first)" >&2; exit 2; }

# Rows come from the REAL plan shape (brd-to-build-plan.md "Row schema"): `## Phase N — <title>`
# headings, then tables of `| # | Kind | Step | Produces / Proves | Depends on | Skills | State |`
# (>= 7 cells, first cell digits, second upper-case — the same row test as _rows.sh). A phase is the
# module's when its heading or any of its rows names the module (`modules/<M>/`, as the BRIEF row does);
# a plan that declares one `**Module:** `M`` owns every phase. BRIEF rows are listed apart, in any state (context, not work). Unless
# SHORT_BRIEF_ALL=1, only rows not yet built (State not starting built/done/complete/verified/
# proven/passed/applied) are listed.
ROWS="$(awk -F'|' -v m="$M" -v all="${SHORT_BRIEF_ALL:-0}" '
  function trim(s){ gsub(/[`*\r]/,"",s); gsub(/^[ \t]+|[ \t]+$/,"",s); return s }
  function hasword(s, w,   i, r, b, a) {  # whole-word: neighbours are not [A-Za-z0-9_]
    r = s
    while ((i = index(r, w)) > 0) {
      b = (i > 1) ? substr(r, i-1, 1) : " "; a = substr(r, i+length(w), 1)
      if (b !~ /[A-Za-z0-9_]/ && a !~ /[A-Za-z0-9_]/) return 1
      r = substr(r, i+1)
    }
    return 0
  }
  /^\*\*Module:\*\*/ { t=$0; gsub(/[`*]/,"",t); sub(/^Module:[ ]*/,"",t); split(t,w," "); if (w[1]==m) single=1 }
  /^#+[ \t]+(Phase|Slice)[ \t]/ { np++; head[np]=$0; if (hasword($0,m)) own[np]=1; next }
  /^\|/ && np>0 {
    if (NF<9) next
    n=trim($2); k=trim($3)
    if (n !~ /^[0-9]+[a-z]?$/ || k !~ /^[A-Z]+$/) next
    if (index($0,"modules/" m "/")) own[np]=1
    nr++; ph[nr]=np; kind[nr]=k; st[nr]=tolower(trim($(NF-1)))
    line[nr]=n " | " k " | " trim($4) " | " trim($5) " | skills: " trim($(NF-2)) " | " trim($(NF-1))
  }
  END { for (i=1;i<=nr;i++) {
      if (!(single || own[ph[i]])) continue
      if (kind[i]=="BRIEF") { print "@B   brief row " line[i]; continue }
      if (!all && st[i] ~ /^(built|done|complete|verified|proven|passed|applied)/) continue
      print "- " line[i] } }' "$PLAN")"
BRIEFROWS="$(grep '^@B ' <<<"$ROWS" | sed 's/^@B //')"
ROWS="$(grep -v '^@B ' <<<"$ROWS")"
[ -n "$ROWS" ] || { echo "short-brief: $M has no unbuilt row in the plan (SHORT_BRIEF_ALL=1 lists built ones too)" >&2; exit 2; }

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
echo; echo "## Rows to build (not yet built)"; echo "$ROWS"
if [ -n "$BRIEFROWS" ]; then echo; echo "## Brief rows (context, any state)"; echo "$BRIEFROWS"; fi
for s in "### Roles & journeys" "### Screens per role" "### Access table" "### Field-level validation" "### Golden-path data effects" "### Domain summary" "### Cross-module dependencies" "### Arch constraints" "### Build skills to read first"; do
  b="$(section "$s")"
  if [ -n "$b" ]; then echo; echo "## ${s#\#\#\# }"; echo "$b"
  else echo "short-brief: WARN section missing or empty in the brief: $s" >&2; fi
done
oq="$(section "### Open business questions" unchecked)"
echo; echo "## OPEN DECISIONS — stop signs"
if [ -n "$oq" ]; then echo "$oq"; echo "Do not build around these; surface each to the user."
elif grep -q "^### Open business questions" "$BRIEF"; then echo "none unchecked"
else echo "UNKNOWN — the brief has no Open business questions section"; echo "short-brief: WARN section missing in the brief: ### Open business questions" >&2; fi
)"
printf '%s\n' "$OUT"
echo "short-brief: $M — $(printf '%s' "$OUT" | wc -w | tr -d ' ') words" >&2
