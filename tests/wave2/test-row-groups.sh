#!/usr/bin/env bash
# Fixture for project-bin/row-groups.sh check (the exec.sh row-group gate, PR #581).
#
# usage: test-row-groups.sh /path/to/row-groups.sh
#
# Golden input: tests/wave2/fixtures/build-plan-claims-real.md, a build plan captured from a real
# field build (SampleDashboards). Its scripts are numbered on their own sequence, as
# skills/brd-to-build-plan.md documents (`16-cutover.mdl` is row 26), so a file-name number is not a
# row number. The gate runs on a script only when the script says its rows (`-- rows: 14,15`) or the
# project opts in with `Row groups: on` in PROJECT.md (then its file names carry row numbers).
#   G1  real plan, no opt-in: no script name in it is refused (16-cutover.mdl was, as row 16)
#   G2  `-- rows:` header: the split-group refusal still works on the real plan
#   G3  `Row groups: on`: a file-name number is read as the row again
#   G4  `Row groups: on` but the script names no BUILD row: exit 4, the `-- rows:` hint exec.sh prints
#   G5  a plan whose number/Kind cells are in backticks reads the same rows
#   S1  built = an explicit built/done/applied State; planned, **blocked**, partial, empty are not
#   M1  module close: the report must record 0 lint findings for the module, or a filled LOOK row
set -uo pipefail
SUT="${1:?usage: test-row-groups.sh /path/to/row-groups.sh}"
TK="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GOLD="$TK/tests/wave2/fixtures/build-plan-claims-real.md"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/row-groups.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; }

mkproj() {  # $1 dir; build plan from stdin
  mkdir -p "$1/bin" "$1/architecture" "$1/docs" "$1/mdlsource"
  cp "$SUT" "$1/bin/row-groups.sh"; cp "$TK/project-bin/_common.sh" "$1/bin/"; chmod +x "$1/bin/row-groups.sh"
  : > "$1/App.mpr"; cat > "$1/architecture/build-plan.md"
}
chk() {  # $1 project, $2 script file name, rest: script body lines → "rc|output"
  local p="$1" s="$2"; shift 2
  printf '%s\n' "$@" > "$p/mdlsource/$s"
  out=$(cd "$p" && bash bin/row-groups.sh check "mdlsource/$s" 2>&1); rc=$?
}

echo "== G1 real plan, no opt-in: file-name numbers are script numbers"
P="$WORK/real"; mkproj "$P" < "$GOLD"
refused=""
for s in $(grep -o '`[0-9][0-9a-z]*-[a-z0-9-]*\.mdl`' "$GOLD" | tr -d '`' | sort -u); do
  chk "$P" "$s" "-- $s"
  [ "$rc" = 1 ] && refused="$refused $s"
done
[ -z "$refused" ] && ok "G1: no script of the real plan is refused by its file-name number" \
  || bad "G1: refused by file-name number:$refused" "$out"
chk "$P" "16-cutover.mdl" "-- cutover"
[ "$rc" = 3 ] && ok "G1: 16-cutover.mdl (row 26) is not checked without a rows header (exit 3)" || bad "G1: 16-cutover.mdl rc=$rc" "$out"

echo "== G2 rows header on the real plan"
chk "$P" "09-snippets.mdl" "-- rows: 14" "create snippet ..."
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '15, 16'; } && ok "G2: rows 14 alone leaves 15, 16 of its low group unbuilt → refused" || bad "G2: rc=$rc" "$out"
chk "$P" "09-11-snippets-pages.mdl" "-- rows: 14,15,16"
[ "$rc" = 0 ] && ok "G2: the whole group in one script passes" || bad "G2 whole group: rc=$rc" "$out"

echo "== G5 code-formatted Kind and number cells read the same"
P5b="$WORK/backticks"; sed -E 's/^\| ([0-9]+) \| ([A-Z]+) \|/| `\1` | `\2` |/' "$GOLD" | mkproj "$P5b"
P5c="$WORK/plain"; mkproj "$P5c" < "$GOLD"
plain=$(cd "$P5c" && bash bin/row-groups.sh 2>&1 | tail -1); ticked=$(cd "$P5b" && bash bin/row-groups.sh 2>&1 | tail -1)
{ [ "$plain" = "$ticked" ] && printf '%s' "$ticked" | grep -q '[1-9][0-9]* BUILD rows'; } \
  && ok "G5: a plan with \`BUILD\` / \`12\` in backticks plans the same groups ($ticked)" || bad "G5: plain '$plain' vs backticks '$ticked'"
chk "$P5b" "x.mdl" "-- rows: 14" "create snippet ..."
[ "$rc" = 1 ] && ok "G5: the split-group refusal works on the backtick plan too" || bad "G5 check: rc=$rc" "$out"

echo "== G3 opt-in: file names carry row numbers"
P3="$WORK/optin"; mkproj "$P3" < "$GOLD"
printf '# Project\n\n- Row groups: on — CONFIRMED\n' > "$P3/PROJECT.md"
chk "$P3" "14-snippets.mdl" "create snippet ..."
[ "$rc" = 1 ] && ok "G3: with Row groups: on, 14-snippets.mdl is row 14 and is refused (group 14-16)" || bad "G3: rc=$rc" "$out"
printf '# Project\n\n- Row groups: off\n' > "$P3/PROJECT.md"
chk "$P3" "14-snippets.mdl" "create snippet ..."
[ "$rc" = 3 ] && ok "G3: Row groups: off → not checked" || bad "G3 off: rc=$rc" "$out"
printf '# Project\n\n- Row groups: on — CONFIRMED\n' > "$P3/PROJECT.md"
chk "$P3" "999-cleanup.mdl" "create microflow ..."
{ [ "$rc" = 4 ] && printf '%s' "$out" | grep -q -- '-- rows: N'; } \
  && ok "G4: Row groups: on, a script numbered past the plan → exit 4 with the -- rows: hint" || bad "G4 numbered: rc=$rc" "$out"
chk "$P3" "cleanup.mdl" "create microflow ..."
[ "$rc" = 4 ] && ok "G4: Row groups: on, an unnumbered script → exit 4 hint" || bad "G4 unnumbered: rc=$rc" "$out"
printf '# Project\n\n- Row groups: off\n' > "$P3/PROJECT.md"
chk "$P3" "999-cleanup.mdl" "create microflow ..."
[ "$rc" = 3 ] && ok "G4: Row groups: off, same script → still exit 3, no hint" || bad "G4 off: rc=$rc" "$out"

echo "== S1 what counts as built"
plan_states() {  # $1 $2 $3 = states of rows 1..3 (one low group)
  printf '## Phase 1 — Core\n\n| # | Kind | Step | Produces | Depends on | Skills | State |\n|---|---|---|---|---|---|---|\n'
  printf '| 1 | BUILD | Order entity | e | — | `mdl-entities.md` | %s |\n' "not built"
  printf '| 2 | BUILD | Order overview page | p | 1 | `mdl-pages.md` | %s |\n' "$1"
  printf '| 3 | BUILD | Order edit page | p | 1 | `mdl-pages.md` | %s |\n' "$2"
}
for pair in "planned|**blocked**" "partial|" "in progress|open"; do
  P4="$WORK/s1-$RANDOM"; plan_states "${pair%%|*}" "${pair#*|}" | mkproj "$P4"
  chk "$P4" "a.mdl" "-- rows: 1"
  { [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '\[2, 3\]'; } && ok "S1: states '${pair%%|*}' / '${pair#*|}' are not built → split refused" \
    || bad "S1: states '${pair%%|*}' / '${pair#*|}' rc=$rc" "$out"
done
P4="$WORK/s1-done"; plan_states "done 2026-10-01" "**built**" | mkproj "$P4"
chk "$P4" "a.mdl" "-- rows: 1"
[ "$rc" = 0 ] && ok "S1: 'done 2026-10-01' and '**built**' are built → row 1 alone passes" || bad "S1 done: rc=$rc" "$out"
P4="$WORK/s1-log"; plan_states "planned" "planned" | mkproj "$P4"
printf '| t | `a.mdl` | pass | ✅ applied | rows 2,3 |\n' > "$P4/docs/BUILD-LOG.md"
printf -- '-- rows: 2,3\n' > "$P4/mdlsource/a.mdl"
chk "$P4" "b.mdl" "-- rows: 1"
[ "$rc" = 0 ] && ok "S1: rows a BUILD-LOG 'applied' script declared (-- rows: 2,3) count as built" || bad "S1 log: rc=$rc" "$out"

echo "== M1 module close is read, not just found"
mplan() {
  printf '### Phase 1 — Orders\n\n| # | Kind | Step | Produces | Depends on | Skills | State |\n|---|---|---|---|---|---|---|\n'
  printf '| 1 | BUILD | Order entity | e | — | `mdl-entities.md` | done |\n'
  printf '| 2 | BUILD | Order page | p | 1 | `mdl-pages.md` | done |\n\n'
  printf '### Phase 2 — Billing\n\n| # | Kind | Step | Produces | Depends on | Skills | State |\n|---|---|---|---|---|---|---|\n'
  printf '| 3 | BUILD | Invoice entity | e | 2 | `mdl-entities.md` | not built |\n'
  printf '| 4 | BUILD | Invoice page | p | 3 | `mdl-pages.md` | not built |\n'
}
P5="$WORK/mc"; mplan | mkproj "$P5"; mkdir -p "$P5/architecture/modules/Orders" "$P5/architecture/modules/Billing" "$P5/docs/progress/module-close"
R="$P5/docs/progress/module-close/Orders.md"
chk "$P5" "b.mdl" "-- rows: 3,4"
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'module close owed for Orders'; } && ok "M1: no report → refused" || bad "M1 none: rc=$rc" "$out"
table='| Page | Role | Seen (screenshot path) | Defect | Fixed in row/script |
|---|---|---|---|---|'
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=2 vm=0 -->\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
chk "$P5" "b.mdl" "-- rows: 3,4"
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'Orders'; } && ok "M1: report with 2 lint findings and an empty LOOK table → refused" || bad "M1 empty table: rc=$rc" "$out"
printf '# Module close: Orders\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
chk "$P5" "b.mdl" "-- rows: 3,4"
[ "$rc" = 1 ] && ok "M1: report with no summary line and an empty LOOK table → refused" || bad "M1 no marker: rc=$rc" "$out"
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=0 vm=0 -->\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
chk "$P5" "b.mdl" "-- rows: 3,4"
[ "$rc" = 0 ] && ok "M1: report recording 0 lint findings → passes" || bad "M1 lint=0: rc=$rc" "$out"
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=2 vm=1 -->\n\n## 6. Lead\n\n%s\n| Order_Overview | User | look/orders-user.png | none | — |\n' "$table" > "$R"
chk "$P5" "b.mdl" "-- rows: 3,4"
[ "$rc" = 0 ] && ok "M1: findings but a filled LOOK row → passes (the lead recorded the pass)" || bad "M1 filled: rc=$rc" "$out"
rm -f "$R"
# W (#995): a look waiver discharges the LOOK part of a close only; lint and the close report stay owed.
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=2 vm=0 -->\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
wchk() { printf '%s\n' "$1" > "$P5/PROJECT.md"; chk "$P5" "b.mdl" "-- rows: 3,4"; }
wchk 'Waived obligation look/Orders: no browser in this unattended run'
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'LOOK waived, still open: lint=2 finding(s)'; } && ok "W1: lint=2 + look waiver -> still refused, names lint=2" || bad "W1 lint+waiver: rc=$rc" "$out"
wchk '- **Waived obligation look**: client tests it'
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'LOOK waived, still open: lint=2'; } && ok "W2: bare 'look' waiver (bulleted, bold) follows the same rule" || bad "W2 bare: rc=$rc" "$out"
wchk 'Waived obligation look/Billing: wrong module'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W3: another module's waiver is not applied to Orders" || bad "W3 other module: rc=$rc" "$out"
wchk 'Waived obligation look/Orders:'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W4: a waiver with no reason is not a waiver" || bad "W4 no reason: rc=$rc" "$out"
wchk '<!--
Waived obligation look/Orders: commented out
-->'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W5: a waiver inside an HTML comment is not read" || bad "W5 commented: rc=$rc" "$out"
wchk 'LOOK-STAMP: Orders'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W6: a self-written look line is not a waiver" || bad "W6 self stamp: rc=$rc" "$out"
rm -f "$R"
wchk 'Waived obligation look/Orders: no browser'
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'LOOK waived, still open: bin/module-close.sh has not been run'; } && ok "W7: no close report + look waiver -> still refused, names the missing report" || bad "W7 missing report: rc=$rc" "$out"
printf '# Module close: Orders\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
wchk 'Waived obligation look/Orders: no browser'
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'still open: the report has no summary line'; } && ok "W8: report with no summary line + waiver -> still refused" || bad "W8 no summary: rc=$rc" "$out"
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=0 vm=0 -->\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
wchk 'no waiver here'
[ "$rc" = 0 ] && ok "W9: a lint=0 close passes WITHOUT any waiver (the rule already treats lint=0 as done; a waiver changes the message only)" || bad "W9 lint0 no waiver: rc=$rc" "$out"
wchk 'Waived obligation look/Orders: no browser'
[ "$rc" = 0 ] && ok "W9b: ... and with one, same verdict" || bad "W9b: rc=$rc" "$out"
printf '# Module close: Orders\n\n<!-- mxtk-module-close: lint=2 vm=0 -->\n\n## 6. Lead\n\n%s\n' "$table" > "$R"
wchk 'before
<!-- a note
Waived obligation look/Orders: inside a multi-line comment
still comment -->
after'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W12: a waiver inside a multi-line HTML comment is not read" || bad "W12 multi-line comment: rc=$rc" "$out"
wchk 'Waived obligation look/Orders: reason <!-- x --> trailing'
{ [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -q 'LOOK waived'; } && ok "W13: a line holding a comment is dropped whole (as the awk reader does)" || bad "W13 same-line: rc=$rc" "$out"
rm -f "$R"
wchk 'x'; rm -f "$R"; chk "$P5" "b.mdl" "-- rows: 3,4"
case "$out" in *"LOOK only"*"--waive look/Orders --reason"*) ok "W10: the refusal names the waiver command and that it waives the LOOK only" ;; *) bad "W10 refusal text" "$out" ;; esac
EXEC="$TK/project-bin/exec.sh"
{ grep -q -- '--waive look/<Module> --reason' "$EXEC" && grep -q 'MXTK_ROWS_OVERRIDE=' "$EXEC"; } && ok "W11: exec.sh's row-group refusal names the waiver command beside MXTK_ROWS_OVERRIDE" || bad "W11 exec.sh refusal text"
rm -f "$P5/PROJECT.md"
chk "$P5" "03-billing.mdl" "create entity ..."
[ "$rc" = 3 ] && ok "M1: no rows header, no opt-in → the module-close part does not run either" || bad "M1 no opt-in: rc=$rc" "$out"

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
