#!/usr/bin/env bash
# uc-coverage.sh — the requirement → journey link, checked BACKWARD (#951). NOTE only.
#
#   bin/uc-coverage.sh <project-root>
#
# WHY. Journey requirement pointers are checked forward only: examples/validate-journeys.js
# reports a pointer that does not resolve, nothing reports a BRD use case that no pointer
# reaches. So "N of N use cases have a journey that ran and passed" could not be stated for any
# project. This prints it, plus the use cases that miss either half:
#
#   Use-case coverage (NOTE): U of N BRD use cases have >=1 journey pointer · P of N have a PASS run (<source>)
#     NO JOURNEY  F001/UC03 "Decide a loan request" — no journey requirement points at F001#/useCases/2
#     NO PASS     F001/UC02 "…" — journeys: J-APP-01 (fail)
#
# MEASUREMENT FIRST. It never fails a gate and always exits 0 (2 only when it cannot read its
# input). Whether it becomes a Stage 6 MANUAL line is decided by the #951 measurement on
# completed projects — see that issue's pass bar. It is not wired into gate-check.sh.
#
# WHAT COUNTS.
#   pointer  a journey-level or step-level `requirement` entry `<BRD id>#/useCases/<n>` or any
#            leaf below it (`…/useCases/<n>/mainFlow/3`). Pointers at other BRD keys (rules,
#            entities) cover no use case. <BRD id> is the BRD's `id`, else its file name
#            without .brd.json — the same key interaction-model-check.sh uses.
#   PASS run a journey whose journey-runner rows in docs/report.json (journey == its id,
#            instrument journey-runner — page-join / page-scope rows also carry a journey id but
#            judge pages, not the walk — notAResult not true)
#            number at least one and are all verdict "pass". An empty row set is not a pass.
#            report.json holds the latest normalized run only, so this is "passed when last run".
#
# PRODUCERS OF WHAT IT READS (CLAUDE.md "Shipping an instrument", rule 5): BRDs by any Stage-2
# route, found through bin/lib/discover-brds.sh; journeys by journey authoring at module build
# (skills/journey-proof.md, the `journeys` artifact row), found where verify-module.sh reads them
# (JOURNEY_DIR, resolved by artifact-check.sh's _art_journey_dir); docs/report.json by
# project-bin/verify-module.sh's report rung (tests/e2e/report-normalize.js). With no
# report.json the PASS half reads NOT MEASURED, never 0 and never green.
set -uo pipefail

_UCC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$_UCC_DIR/lib/discover-brds.sh"
. "$_UCC_DIR/lib/portable.sh"   # mxtk_jq: jq without a Windows jq.exe's CR (#946)
type _art_journey_dir >/dev/null 2>&1 || . "$_UCC_DIR/lib/artifact-check.sh"

ROOT="${1:-}"
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { echo "usage: uc-coverage.sh <project-root>" >&2; exit 2; }
ROOT="$(cd "$ROOT" && pwd)"
command -v jq >/dev/null 2>&1 || { echo "Use-case coverage (NOTE): NOT CHECKED — jq not installed" ; exit 2; }

BRDS="$(discover_brds "$ROOT")"
if [ -z "$BRDS" ]; then
  echo "Use-case coverage (NOTE): NOT CHECKED — no BRD found (bin/lib/discover-brds.sh)"; exit 0
fi
files=(); while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done <<<"$BRDS"

# brd<TAB>index<TAB>uc id<TAB>title, one per use case
if ! UCS="$(mxtk_jq -r '. as $b | ($b.id // (input_filename | split("/") | last | sub("\\.brd\\.json$"; ""))) as $id
      | (.useCases // []) | to_entries[]
      | [$id, (.key|tostring), (.value.id // "#\(.key)" | tostring | if . == "" then "#?" else . end), (.value.title // "" | tostring | gsub("[\t\n]"; " "))] | @tsv' \
      "${files[@]}" 2>/dev/null)"; then
  echo "Use-case coverage (NOTE): NOT CHECKED — a BRD did not parse as JSON"; exit 2
fi
N="$(printf '%s\n' "$UCS" | sed '/^$/d' | wc -l | tr -d ' ')"
if [ "$N" -eq 0 ]; then
  echo "Use-case coverage (NOTE): NOT CHECKED — the BRDs hold no useCases"; exit 0
fi

# brd<TAB>index<TAB>journey id, one per pointer that reaches a use case
JD="$(_art_journey_dir "$ROOT")"; case "$JD" in /*) ;; *) JD="$ROOT/$JD" ;; esac
jfiles=(); for f in "$JD"/*.journey.json; do [ -s "$f" ] && jfiles+=("$f"); done
PTRS=""; NJ="${#jfiles[@]}"; ODD=""
# A *.journey.json without a top-level steps[] is not the journey-runner contract (field: a fork
# fork project keeps a declared journey LIST there, {journeys:[{id,requirements:["/useCases/0"]}]}).
# Its pointers are not read; it is named, so "0 of N" is never mistaken for "no journeys".
if [ "$NJ" -gt 0 ]; then
  ODD="$(mxtk_jq -r 'select((.steps | type) != "array") | input_filename | split("/") | last' "${jfiles[@]}" 2>/dev/null | paste -sd, - | sed 's/,/, /g')"
fi
if [ "$NJ" -gt 0 ]; then
  PTRS="$(mxtk_jq -r 'select((.steps | type) == "array") | (.id // (input_filename | split("/") | last | sub("\\.journey\\.json$"; ""))) as $j
      | def reqs: (.requirement // []) | if type == "array" then .[] else . end;
        [reqs, ((.steps // [])[] | objects | reqs)]
      | .[] | tostring | capture("^(?<b>[A-Za-z][A-Za-z0-9_-]*)#/useCases/(?<n>[0-9]+)(/|$)")?
      | [.b, .n, $j] | @tsv' "${jfiles[@]}" 2>/dev/null | sort -u)" \
    || { echo "Use-case coverage (NOTE): NOT CHECKED — a journey under ${JD#"$ROOT"/} is not valid JSON"; exit 2; }
fi

# journey<TAB>verdict summary ("pass" or the distinct non-pass verdicts), from docs/report.json
REP="$ROOT/docs/report.json"; VERD=""; SRC=""
if [ -s "$REP" ]; then
  if VERD="$(mxtk_jq -r 'if (.aborted // null) != null then empty else
        [.checks[]? | select(.journey != null and .instrument == "journey-runner" and (.notAResult // false) != true)]
        | group_by(.journey)[]
        | [.[0].journey, ([.[].verdict] | unique | if . == ["pass"] then "pass" else (map(select(. != "pass")) | join("/")) end)]
        | @tsv end' "$REP" 2>/dev/null)"; then
    SRC="docs/report.json"
    [ "$(mxtk_jq -r '.aborted // empty' "$REP" 2>/dev/null)" ] && SRC="docs/report.json is an ABORTED run — no result"
  else
    SRC="docs/report.json did not parse — NOT MEASURED"; VERD=""
  fi
fi

U=0; P=0; lines=""
while IFS=$'\t' read -r b i ucid title; do
  [ -n "$b" ] || continue
  unit="$b/$ucid"
  js="$(printf '%s\n' "$PTRS" | awk -F'\t' -v b="$b" -v i="$i" '$1 == b && $2 == i { print $3 }' | sort -u)"
  if [ -z "$js" ]; then
    lines="$lines  NO JOURNEY  $unit \"$title\" — no journey requirement points at $b#/useCases/$i"$'\n'
    continue
  fi
  U=$((U+1))
  [ "$SRC" = "docs/report.json" ] || continue
  passed=""; seen=""
  while IFS= read -r j; do
    v="$(printf '%s\n' "$VERD" | awk -F'\t' -v j="$j" '$1 == j { print $2; exit }')"
    [ "$v" = pass ] && passed=1
    seen="$seen${seen:+, }$j (${v:-not in report})"
  done <<<"$js"
  if [ -n "$passed" ]; then P=$((P+1))
  else lines="$lines  NO PASS     $unit \"$title\" — journeys: $seen"$'\n'
  fi
done <<<"$UCS"

if [ "$SRC" = "docs/report.json" ]; then
  pass_txt="$P of $N have a PASS run (docs/report.json, latest normalized run)"
else
  pass_txt="PASS runs NOT MEASURED (${SRC:-no docs/report.json — produced by project-bin/verify-module.sh})"
fi
NODD=0; [ -n "$ODD" ] && NODD="$(printf '%s' "$ODD" | awk -F', ' '{print NF}')"
printf 'Use-case coverage (NOTE): %s of %s BRD use cases have >=1 journey pointer (%s runner journey file(s) under %s%s) · %s\n' \
  "$U" "$N" "$((NJ - NODD))" "${JD#"$ROOT"/}" "$( [ "$NODD" -gt 0 ] && printf ', %s not read' "$NODD")" "$pass_txt"
[ -n "$ODD" ] && printf '  NOT READ    %s — no top-level steps[]: not the journey-runner contract (skills/journey-proof.md), so its requirement pointers were not counted\n' "$ODD"
[ -n "$lines" ] && printf '%s' "$lines"
exit 0
