#!/usr/bin/env bash
# usage: bash tests/wave2/test-short-brief.sh [/path/to/short-brief.sh]
#
# Pins project-bin/short-brief.sh.
#  1. REAL plan shape: tests/wave2/fixtures/build-plan-claims-real.md (a real-shape plan: `## Phase N`
#     headings, 7-cell rows, State `built` / `not built` / `blocked ...`). Module rows found are
#     counted independently with grep and must equal the script's; BRIEF rows never listed.
#  2. The fictional Lending fixture (two modules, two phases): only Lending's unbuilt rows, none of
#     Notifications', built rows dropped (listed with SHORT_BRIEF_ALL=1).
#  3. Sections: every expected section carried; test plan / ready-check / folder plan left out;
#     checked open question dropped; a renamed or missing section WARNs on stderr (no silent loss).
#  4. Exit 2: no plan, no brief, module without an unbuilt row.
set -uo pipefail
TOOLKIT="$(cd "$(dirname "$0")/../.." && pwd)"
SB="${1:-$TOOLKIT/project-bin/short-brief.sh}"
case "$SB" in /*) ;; *) SB="$PWD/$SB" ;; esac
FX="$TOOLKIT/tests/wave2/fixtures/short-brief"
REAL="$TOOLKIT/tests/wave2/fixtures/build-plan-claims-real.md"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sbrief.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
has() { grep -qF -e "$2" <<<"$1"; }
rows() { grep -cE '^- [0-9]+[a-z]? \| ' <<<"$1"; }
echo "== subject: $SB"

# ---- 1. real-shape plan -------------------------------------------------------------------
mkdir -p "$WORK/real/architecture/modules/DashboardPublishing"
cp "$REAL" "$WORK/real/architecture/build-plan.md"
cp "$FX/architecture/modules/Lending/module-brief.md" "$WORK/real/architecture/modules/DashboardPublishing/module-brief.md"
EXP_ALL=$(grep -cE '^\| [0-9]+[a-z]? \| (BUILD|PROVE|RUN|HARNESS) \|' "$REAL")
EXP_UNB=$(grep -E '^\| [0-9]+[a-z]? \| (BUILD|PROVE|RUN|HARNESS) \|' "$REAL" | awk -F'|' '{s=tolower($(NF-1)); gsub(/[ *`]/,"",s); if (s !~ /^(built|done|complete|verified|proven|passed|applied)/) n++} END{print n+0}')
O="$(SHORT_BRIEF_ALL=1 bash "$SB" "$WORK/real" DashboardPublishing 2>/dev/null)"
[ "$(rows "$O")" = "$EXP_ALL" ] && ok "real plan: all $EXP_ALL non-BRIEF rows found" || bad "real plan: found $(rows "$O"), expected $EXP_ALL"
O="$(bash "$SB" "$WORK/real" DashboardPublishing 2>/dev/null)"
[ "$(rows "$O")" = "$EXP_UNB" ] && [ "$EXP_UNB" -gt 0 ] && ok "real plan: $EXP_UNB unbuilt rows (not built / blocked)" || bad "real plan unbuilt: found $(rows "$O"), expected $EXP_UNB"
EXP_B=$(grep -cE '^\| [0-9]+[a-z]? \| BRIEF \|' "$REAL")
[ "$(grep -c '^  brief row ' <<<"$O")" = "$EXP_B" ] && [ "$EXP_B" -gt 0 ] && ok "real plan: all $EXP_B BRIEF rows listed apart, built or not" || bad "BRIEF rows: $(grep -c '^  brief row ' <<<"$O") of $EXP_B"
[ "$(rows "$O")" = "$EXP_UNB" ] && ok "BRIEF rows are not counted as work rows" || bad "BRIEF mixed into work rows"
has "$O" "10b" || ok "built row 10b not listed"
# a module the plan's `**Module:**` header does not name, no heading/BRIEF row naming it -> no rows
mkdir -p "$WORK/real/architecture/modules/Other"; cp "$WORK/real/architecture/modules/DashboardPublishing/module-brief.md" "$WORK/real/architecture/modules/Other/"
E="$(bash "$SB" "$WORK/real" Other 2>&1 >/dev/null)"; rc=$?
[ "$rc" = 2 ] && has "$E" "no unbuilt row" && ok "unrelated module (brief present): exit 2, no rows" || bad "unrelated module: rc=$rc $E"

# ---- 2. Lending fixture ---------------------------------------------------------------------
OUT="$(bash "$SB" "$FX" Lending 2>"$WORK/err")"; rc=$?
[ "$rc" = 0 ] && ok "exit 0" || bad "exit $rc"
[ "$(rows "$OUT")" = 6 ] && ok "6 unbuilt Lending rows (2-7)" || bad "rows: $(rows "$OUT")"
for x in "01-lending-domain" "04-lending-return.mdl | ACT_Loan_Return | skills: learned-microflow-patterns.md | partial" "05-lending-pages" "| blocked"; do has "$OUT" "$x" && ok "row text: $x" || bad "missing row text: $x"; done
has "$OUT" "@B" && bad "marker leaked into output"
[ "$(grep -c '^  brief row ' <<<"$OUT")" = 1 ] && has "$OUT" "## Brief rows (context" && has "$OUT" "brief row 1 | BRIEF |" && ok "Lending: its one BRIEF row listed (built), Notifications' BRIEF row not" || bad "Lending brief rows"
has "$OUT" "00-lending-seed" && bad "built row 8 listed" || ok "built row dropped"
has "$OUT" "06-notifications" && bad "other module's row leaked" || ok "other module's phase not listed"
O2="$(SHORT_BRIEF_ALL=1 bash "$SB" "$FX" Lending 2>/dev/null)"
has "$O2" "00-lending-seed" && ok "SHORT_BRIEF_ALL lists built row" || bad "ALL flag"
[ -s "$WORK/err" ] && grep -q WARN "$WORK/err" && bad "unexpected WARN on a complete brief: $(grep WARN "$WORK/err")" || ok "complete brief: no WARN"

# ---- 3. sections ------------------------------------------------------------------------------
for x in "## Roles & journeys" "## Screens per role" "## Access table" "## Field-level validation" "## Golden-path data effects" "## Domain summary" \
         "## Cross-module dependencies" "## Arch constraints" "## Build skills to read first" "OQ-1" "read own (Loan_Member" "Member.Status must be Active"; do
  has "$OUT" "$x" && ok "carries: $x" || bad "missing: $x"; done
for x in "Test plan" "Ready-check" "wiring sweep" "Document folder plan" "Write-mode plan"; do has "$OUT" "$x" && bad "leaked section: $x" || ok "left out: $x"; done
cp -R "$FX" "$WORK/p"; B="$WORK/p/architecture/modules/Lending/module-brief.md"
sed -i.bak 's/^- \[ \] OQ-1/- [x] OQ-1/' "$B"
O3="$(bash "$SB" "$WORK/p" Lending 2>/dev/null)"
has "$O3" "none unchecked" && ! has "$O3" "OQ-1" && ok "checked question dropped" || bad "checked question kept"
# renamed section -> WARN naming it, brief still printed
sed -i.bak 's/^### Access table.*/### Permissions/' "$B"
O4="$(bash "$SB" "$WORK/p" Lending 2>"$WORK/err4")"
grep -q "WARN section missing or empty in the brief: ### Access table" "$WORK/err4" && ok "renamed section WARNs" || bad "no WARN for renamed section"
has "$O4" "## Rows to build" && ok "still prints rest" || bad "output lost on WARN"
sed -i.bak 's/^### Open business questions.*/### Questions/' "$B"
bash "$SB" "$WORK/p" Lending 2>"$WORK/err5" | grep -q "UNKNOWN" && grep -q "Open business questions" "$WORK/err5" && ok "missing open-question section: UNKNOWN + WARN" || bad "open-question rename silent"

# prefix-sharing names: module Loan must not claim the "Loans archive" phase (whole-word match)
mkdir -p "$WORK/p/architecture/modules/Loan"; cp "$B" "$WORK/p/architecture/modules/Loan/"
bash "$SB" "$WORK/p" Loan >/dev/null 2>"$WORK/err6"; rc=$?
[ "$rc" = 2 ] && ok "module Loan does not claim the 'Loans archive' phase" || bad "substring ownership: rc=$rc"
mkdir -p "$WORK/p/architecture/modules/Loans"; cp "$B" "$WORK/p/architecture/modules/Loans/"
L="$(bash "$SB" "$WORK/p" Loans 2>/dev/null)"
[ "$(rows "$L")" = 1 ] && has "$L" "08-archive" && ok "module Loans owns its phase" || bad "Loans: $L"

# ---- 4. exit 2 ------------------------------------------------------------------------------------
E="$(bash "$SB" "$FX" Notifications 2>&1 >/dev/null)"; rc=$?
[ "$rc" = 2 ] && has "$E" "module-brief.md" && ok "rows but no brief: exit 2 naming the brief" || bad "no-brief: rc=$rc $E"
# phase owned via its BRIEF row only (heading says "Alerts and mail"), and via its heading only (Reporting)
for m in Notifications Reporting; do mkdir -p "$WORK/p/architecture/modules/$m"; cp "$WORK/p/architecture/modules/Lending/module-brief.md" "$WORK/p/architecture/modules/$m/"; done
N="$(bash "$SB" "$WORK/p" Notifications 2>/dev/null)"
[ "$(rows "$N")" = 1 ] && has "$N" "06-notifications" && ok "phase owned by its BRIEF row's modules/<M>/ path" || bad "BRIEF-row ownership: $N"
R="$(bash "$SB" "$WORK/p" Reporting 2>/dev/null)"
[ "$(rows "$R")" = 1 ] && has "$R" "07-monthly-stat" && ok "phase owned by its heading" || bad "heading ownership: $R"
bash "$SB" "$FX" NoSuch >/dev/null 2>&1; [ "$?" = 2 ] && ok "module with no row: exit 2" || bad "no-row exit"
rm -f "$WORK/p/architecture/build-plan.md"; bash "$SB" "$WORK/p" Lending >/dev/null 2>&1; [ "$?" = 2 ] && ok "no plan: exit 2" || bad "no plan exit"
echo "== $PASS passed, $FAIL failed"; [ "$FAIL" = 0 ]
