#!/usr/bin/env bash
# Usage: bash tests/wave2/test-obligation-brief.sh /path/to/bin/gate-check.sh
#   (bin/lib/obligation-check.sh and obligations.tsv are derived from its directory)
#
# test-obligation-brief.sh — module briefs 2..N are owed (#896).
#
# THE BUG: Stage 4 owes only the plan's FIRST brief (stage4_briefs_missing), and the obligation
# scope (_ob_modules) is keyed to brief DIRECTORIES — a module with no brief has no directory, so
# it was owed nothing. A 3-module plan with one brief passed every gate; field: 1 of 6, 1 of 6 and
# 1 of 2 modules briefed in 3 of 4 unattended builds, the worst QA findings in the unbriefed ones.
#
# THE FIX: obligations.tsv row `brief` (module scope, match=brief), scope = modules an APPLIED
# script wrote to (docs/BUILD-LOG.md applied rows), so a planned module not reached yet owes nothing.
#
# Layout: the BUILD-LOG.md shape is the one project-bin/exec.sh log_build writes (table, script in
# backticks, result "✅ applied"); scripts are plain CREATE statements — the qualified-name grammar
# is the one exec.sh's brief advisory already reads.
#
# Mutation (M1): the same checker with the scope reverted to _ob_modules (the original bug) must FAIL
# T1 — proof the test fails for the reason it claims. M2: row deleted from the table must FAIL T1.
set -uo pipefail
GATE="${1:?usage: test-obligation-brief.sh /path/to/bin/gate-check.sh}"
GATE="$(cd "$(dirname "$GATE")" && pwd)/$(basename "$GATE")"
LIB="$(dirname "$GATE")/lib"
[ -r "$LIB/obligation-check.sh" ] || { echo "no obligation-check.sh at $LIB"; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ob-brief.XXXXXX")"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }

# mk <dir> [applied-scripts...]: 3-module plan (Alpha/Beta/Gamma), one script per module, the
# named scripts logged as applied. Alpha always has its brief directory.
mk() {
  local P="$1"; shift
  mkdir -p "$P/architecture/modules/Alpha" "$P/mdlsource" "$P/docs"
  printf 'Toolkit commit: none\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n' > "$P/PROJECT.md"
  printf '# Build plan\n| # | Kind | Step |\n|---|---|---|\n| 1 | BRIEF | Module brief — Alpha |\n| 2 | BUILD | 10-alpha.mdl |\n| 3 | BRIEF | Module brief — Beta |\n| 4 | BUILD | 20-beta.mdl |\n| 5 | BRIEF | Module brief — Gamma |\n| 6 | BUILD | 30-gamma.mdl |\n' > "$P/architecture/build-plan.md"
  echo "# Alpha brief" > "$P/architecture/modules/Alpha/module-brief.md"
  printf 'create persistent entity Alpha.Thing (Name: String);\n' > "$P/mdlsource/10-alpha.mdl"
  # Ghost/Ghost2 appear ONLY inside comments: they must never be owed (T1c).
  printf -- '-- create persistent entity Ghost.X (Name: String);\n/* create persistent entity Ghost2.X\n   (Name: String); */\ncreate persistent entity Beta.Thing (Name: String);\n' > "$P/mdlsource/20-beta.mdl"
  printf 'create persistent entity Gamma.Thing (Name: String);\n' > "$P/mdlsource/30-gamma.mdl"
  printf '| when | script | gate | result | detail |\n|---|---|---|---|---|\n' > "$P/docs/BUILD-LOG.md"
  local s; for s in "$@"; do
    case "$s" in
      !*) printf '| 2026-12-01T10:00:00+0000 | `%s` | fail | ❌ gate failed | 1 error |\n' "${s#!}" >> "$P/docs/BUILD-LOG.md" ;;
      *)  printf '| 2026-12-01T10:00:00+0000 | `%s` | pass | ✅ applied | ok |\n' "$s" >> "$P/docs/BUILD-LOG.md" ;;
    esac
  done
}
brief_line() { bash "$1/obligation-check.sh" "$2" 2>&1 | grep -E '^Obligation brief ' | head -1; }

# T1 — only module 1 briefed, all three applied: NOT a pass, and Beta/Gamma are named.
mk "$WORK/t1" 10-alpha.mdl 20-beta.mdl 30-gamma.mdl
L="$(brief_line "$LIB" "$WORK/t1")"
case "$L" in
  *PENDING*"1 of 3 discharged"*"Beta"*"Gamma"*) ok "T1 modules 2..N without a brief -> PENDING, 1 of 3, names Beta Gamma" ;;
  *) bad "T1 expected PENDING 1 of 3 naming Beta Gamma, got: ${L:-<no brief row>}" ;;
esac
case "$L" in *Alpha*NOT*|*"NOT DONE: Alpha"*) bad "T1b Alpha (briefed) listed as owed: $L" ;; *) ok "T1b the briefed module is not listed as owed" ;; esac
# the comment line `-- CREATE MODULE errors` must not invent a module named "errors"
case "$L" in *Ghost*) bad "T1c a commented-out statement owes a module: $L" ;; *) ok "T1c -- and /* */ comments are not read for module names" ;; esac

# T2 — every brief present, in the three accepted forms: PASS, 3 of 3.
mk "$WORK/t2" 10-alpha.mdl 20-beta.mdl 30-gamma.mdl
echo "# Beta" > "$WORK/t2/architecture/modules/Beta-brief.md"
printf '\n## Module brief — Gamma\nbody\n' >> "$WORK/t2/architecture/build-plan.md"
L="$(brief_line "$LIB" "$WORK/t2")"
case "$L" in *PASS*"3 of 3 discharged"*) ok "T2 dir + <M>-brief.md + plan section forms -> PASS 3 of 3" ;; *) bad "T2 expected PASS 3 of 3, got: ${L:-<none>}" ;; esac

# T3 — waive one, then all: WAIVED is counted out loud, never silently PASS; the remainder stays owed.
mk "$WORK/t3" 10-alpha.mdl 20-beta.mdl 30-gamma.mdl
if bash "$GATE" "$WORK/t3" --waive brief/Beta --reason "folded into the Alpha brief" >/dev/null 2>&1; then ok "T3a --waive brief/Beta accepted"; else bad "T3a --waive brief/Beta refused (no obligation id?)"; fi
L="$(brief_line "$LIB" "$WORK/t3")"
case "$L" in *PENDING*"1 of 2 discharged (1 waived)"*Gamma*) ok "T3b one waived -> 1 of 2 (1 waived), Gamma still owed" ;; *) bad "T3b got: ${L:-<none>}" ;; esac
bash "$GATE" "$WORK/t3" --waive brief/Gamma --reason "no UI, no access table" >/dev/null 2>&1
L="$(brief_line "$LIB" "$WORK/t3")"
case "$L" in *PASS*"(2 waived)"*) ok "T3c all remaining waived -> PASS with (2 waived) shown" ;; *) bad "T3c got: ${L:-<none>}" ;; esac

# T4 — a planned module the build has not reached owes nothing yet (no stockpiling); a failed or
# blocked exec is not "reached".
mk "$WORK/t4" 10-alpha.mdl '!20-beta.mdl'
L="$(brief_line "$LIB" "$WORK/t4")"
case "$L" in *PASS*"1 of 1 discharged"*) ok "T4 unreached Gamma and failed-exec Beta owe no brief yet -> 1 of 1" ;; *) bad "T4 expected PASS 1 of 1, got: ${L:-<none>}" ;; esac

# T5 — done- renamed script still resolves to its module (iterative-build-loop renames on close).
mk "$WORK/t5" 10-alpha.mdl 20-beta.mdl
mv "$WORK/t5/mdlsource/20-beta.mdl" "$WORK/t5/mdlsource/done-20-beta.mdl"
L="$(brief_line "$LIB" "$WORK/t5")"
case "$L" in *PENDING*"1 of 2"*Beta*) ok "T5 done- renamed script still reaches Beta" ;; *) bad "T5 got: ${L:-<none>}" ;; esac

# T6 — existing-app-change does not owe module briefs: said out loud, never PASS.
mk "$WORK/t6" 10-alpha.mdl 20-beta.mdl
printf 'Entry mode: existing-app-change\n' >> "$WORK/t6/PROJECT.md"
L="$(brief_line "$LIB" "$WORK/t6")"
case "$L" in *"N/A"*"not owed"*) ok "T6 existing-app-change -> N/A, said out loud" ;; *) bad "T6 got: ${L:-<none>}" ;; esac

# T7 — through gate-check.sh stage 5 (the real consumer), not only the lib.
mk "$WORK/t7" 10-alpha.mdl 20-beta.mdl 30-gamma.mdl
OUT="$(bash "$GATE" "$WORK/t7" 5 2>&1)"
if printf '%s\n' "$OUT" | grep -qE '^Obligation brief +PENDING — 1 of 3 discharged; NOT DONE: Beta Gamma'; then ok "T7 gate-check.sh <project> 5 prints the brief row"; else bad "T7 stage-5 gate lacks the brief PENDING line"; fi

# T8 — the stage-4 query does not evaluate it (from-stage 5): mid-build projects are not blocked early.
OUT="$(bash "$GATE" "$WORK/t7" 4 2>&1)"
if printf '%s\n' "$OUT" | grep -qE '^Obligation brief '; then bad "T8 stage 4 evaluated the stage-5 brief row"; else ok "T8 stage 4 does not evaluate the brief row"; fi

# T9 — toolkit / scaffold modules are never owed: the gallery scripts (brd-to-build-plan.md Phase 2),
# MyFirstModule cleanup, platform modules.
mk "$WORK/t9" 10-alpha.mdl 40-gallery.mdl
printf 'create or modify page StyleGallery.Home (Title: x);\ndrop entity MyFirstModule.Entity_1;\nalter entity System.User add attribute A: String;\n' > "$WORK/t9/mdlsource/40-gallery.mdl"
L="$(brief_line "$LIB" "$WORK/t9")"
case "$L" in *PASS*"1 of 1"*) ok "T9 StyleGallery / MyFirstModule / System owe no brief" ;; *) bad "T9 got: ${L:-<none>}" ;; esac

# T10 — two files share a name (the log records the basename only). Over-owing is safer than under-owing:
# the modules of EVERY file with an applied name are owed, whether or not the twin was itself applied.
mk "$WORK/t10" 10-alpha.mdl
mkdir -p "$WORK/t10/mdlsource/1-a" "$WORK/t10/mdlsource/2-b"
printf 'create persistent entity Alpha.Y (Name: String);\n' > "$WORK/t10/mdlsource/1-a/01-domain.mdl"
printf 'create persistent entity Beta.Y (Name: String);\n' > "$WORK/t10/mdlsource/2-b/01-domain.mdl"
printf '| 2026-12-01T10:00:00+0000 | `01-domain.mdl` | pass | ✅ applied | ok |\n' >> "$WORK/t10/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$WORK/t10")"
case "$L" in *PENDING*"1 of 2"*Beta*) ok "T10 same-named twins: both modules owed (union)" ;; *) bad "T10 got: ${L:-<none>}" ;; esac
# T10b — a done- renamed twin no longer hides the plain one, nor the reverse.
cp -R "$WORK/t10" "$WORK/t10r"
mv "$WORK/t10r/mdlsource/1-a/01-domain.mdl" "$WORK/t10r/mdlsource/1-a/done-01-domain.mdl"
L="$(brief_line "$LIB" "$WORK/t10r")"
case "$L" in *PENDING*"1 of 2"*Beta*) ok "T10b done- twin plus plain twin: Beta (the plain one) still owed" ;; *) bad "T10b got: ${L:-<none>}" ;; esac
# T10c — the per-module folder layout of the review probe: sales/ and hr/, both applied, no brief for either.
mk "$WORK/t10c"; rm -rf "$WORK/t10c/architecture/modules/Alpha" "$WORK/t10c/mdlsource"/*; mkdir -p "$WORK/t10c/architecture/modules/Other" "$WORK/t10c/mdlsource/sales" "$WORK/t10c/mdlsource/hr"
printf 'create persistent entity Sales.Y (Name: String);\n' > "$WORK/t10c/mdlsource/sales/01-domain.mdl"
printf 'create persistent entity HR.Y (Name: String);\n' > "$WORK/t10c/mdlsource/hr/01-domain.mdl"
printf '| 2026-12-01T10:00:00+0000 | `01-domain.mdl` | pass | ✅ applied | ok |\n| 2026-12-01T10:00:00+0000 | `01-domain.mdl` | pass | ✅ applied | ok |\n' >> "$WORK/t10c/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$WORK/t10c")"
case "$L" in *PENDING*"0 of 2"*HR*Sales*) ok "T10c sales/ and hr/ 01-domain.mdl both applied: both owed" ;; *) bad "T10c got: ${L:-<none>}" ;; esac

# T11 — a patch exec (log name "patch: <x>") does not reach a module.
mk "$WORK/t11" 10-alpha.mdl
printf '| 2026-12-01T10:00:00+0000 | `patch: 20-beta.mdl` | pass | ✅ applied | ok |\n' >> "$WORK/t11/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$WORK/t11")"
case "$L" in *PASS*"1 of 1"*) ok "T11 patch rows do not reach a module" ;; *) bad "T11 got: ${L:-<none>}" ;; esac

# T12 — a dispatch run reaches a module even with no applied row; two-tree layout reads app/docs/BUILD-LOG.md.
mk "$WORK/t12" 10-alpha.mdl
mkdir -p "$WORK/t12/.claude/loop/dispatch/Delta"
L="$(brief_line "$LIB" "$WORK/t12")"
case "$L" in *PENDING*Delta*) ok "T12 a dispatch dir reaches a module" ;; *) bad "T12 got: ${L:-<none>}" ;; esac
mk "$WORK/t12b"; mkdir -p "$WORK/t12b/app/docs"; mv "$WORK/t12b/docs/BUILD-LOG.md" "$WORK/t12b/app/docs/BUILD-LOG.md"
printf '| 2026-12-01T10:00:00+0000 | `20-beta.mdl` | pass | ✅ applied | ok |\n' >> "$WORK/t12b/app/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$WORK/t12b")"
case "$L" in *PENDING*Beta*) ok "T12b two-tree: app/docs/BUILD-LOG.md is read" ;; *) bad "T12b got: ${L:-<none>}" ;; esac

# T13 — the floor: pages built, no log, no brief directory -> the built modules owe a brief (the brief row
# must not read PASS by absence while the look row owes Sales), and the floor line says where scope came from.
P="$WORK/t13"; mkdir -p "$P/.claude/loop/look"; : > "$P/App.mpr"
printf 'Toolkit commit: none\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n' > "$P/PROJECT.md"
printf 'x\t1\tSales.Home\nx\t1\tHR.List\n' > "$P/.claude/loop/look/owed.tsv"
OUT="$(bash "$LIB/obligation-check.sh" "$P" 2>&1 | grep -E '^Obligation brief ')"
case "$OUT" in *PENDING*"0 of 2"*OWED*|*PENDING*"0 of 2"*) ok "T13 floor: built modules owe a brief" ;; *) bad "T13 got: ${OUT:-<none>}" ;; esac
case "$OUT" in *"OWED BY WHAT WAS BUILT"*) ok "T13b floor line names where the scope came from" ;; *) bad "T13b floor line missing: $OUT" ;; esac
OUT="$(bash "$LIB/obligation-check.sh" "$WORK/t1" 2>&1 | grep -E '^Obligation brief ')"
case "$OUT" in *"OWED BY WHAT WAS BUILT"*) bad "T13c floor line printed for a log-scoped brief row" ;; *) ok "T13c no floor line when the scope is the applied scripts" ;; esac

# T14 — a parse failure is NOT MEASURED (PENDING), never an empty scope read as PASS.
mkdir -p "$WORK/shim"; printf '#!/bin/sh\nexit 2\n' > "$WORK/shim/awk"; chmod +x "$WORK/shim/awk"
mk "$WORK/t14" 10-alpha.mdl 20-beta.mdl
L="$(PATH="$WORK/shim:$PATH" bash "$LIB/obligation-check.sh" "$WORK/t14" 2>&1 | grep -E '^Obligation brief ' | head -1)"
case "$L" in *PENDING*"NOT MEASURED"*) ok "T14 unreadable BUILD-LOG -> PENDING NOT MEASURED" ;; *) bad "T14 got: ${L:-<none>}" ;; esac

# T15 — a PARTIAL exec wrote part of the model: reached.
mk "$WORK/t15" 10-alpha.mdl
printf '| 2026-12-01T10:00:00+0000 | `20-beta.mdl` | fail | ⚠️ PARTIAL | 2 of 3 statements |\n' >> "$WORK/t15/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$WORK/t15")"
case "$L" in *PENDING*"1 of 2"*Beta*) ok "T15 a PARTIAL row reaches the module" ;; *) bad "T15 got: ${L:-<none>}" ;; esac

# T16 — 1,500 scripts (> 128 KB of paths): the index is passed as a file, so nothing fails open.
P="$WORK/t16"; mk "$P" 10-alpha.mdl
D="$P/mdlsource/$(printf 'very-long-phase-folder-name-%.0s' 1 2 3 4)"; mkdir -p "$D"
i=0; while [ $i -lt 1500 ]; do i=$((i+1)); printf 'create persistent entity Big.E%d (N: String);\n' $i > "$D/s$i-with-a-long-script-name-to-fill-the-path-budget.mdl"; done
( j=0; while [ $j -lt 1500 ]; do j=$((j+1)); printf '| 2026-12-01T10:00:00+0000 | `s%d-with-a-long-script-name-to-fill-the-path-budget.mdl` | pass | ✅ applied | ok |\n' $j; done ) >> "$P/docs/BUILD-LOG.md"
L="$(brief_line "$LIB" "$P")"
case "$L" in *PENDING*"1 of 2"*Big*) ok "T16 1,500 scripts: Big owed, no silent PASS" ;; *) bad "T16 got: ${L:-<none>}" ;; esac

# T19 — the module scan failing (awk exit 2 on the scan call only) is NOT MEASURED, never PASS.
REALAWK="$(command -v awk)"; mkdir -p "$WORK/shim2"
printf '#!/bin/sh\ncase "$*" in *namesf=*) exit 2 ;; esac\nexec %s "$@"\n' "$REALAWK" > "$WORK/shim2/awk"; chmod +x "$WORK/shim2/awk"
mk "$WORK/t19" 10-alpha.mdl 20-beta.mdl
L="$(PATH="$WORK/shim2:$PATH" bash "$LIB/obligation-check.sh" "$WORK/t19" 2>&1 | grep -E '^Obligation brief ' | head -1)"
case "$L" in *PENDING*"NOT MEASURED"*) ok "T19 a failed module scan -> PENDING NOT MEASURED" ;; *) bad "T19 got: ${L:-<none>}" ;; esac

# Mutations: each must make an assertion FAIL, or the test does not pin the fix.
# mutate <name> <file> <sed-expr> <project> <expected-glob-of-the-CORRECT-line>
mutate() {
  local M="$WORK/mut-$1" L; mkdir -p "$M"; cp "$LIB"/* "$M"/ 2>/dev/null
  sed -i.bak -e "$3" "$M/$2" && rm -f "$M/$2.bak"
  cmp -s "$LIB/$2" "$M/$2" && { bad "$1 mutation did not change $2 (stale sed)"; return; }
  L="$(bash "$M/obligation-check.sh" "$4" 2>&1 | grep -E '^Obligation brief ' | head -1)"
  case "$L" in $5) bad "$1 mutant still passes — the test does not pin it" ;; *) ok "$1 mutant killed (${L:-no brief row})" ;; esac
}
mutate M1-scope-reverted obligation-check.sh 's/units="$(_ob_brief_units "$root")"/units="$modules"/' "$WORK/t1" '*PENDING*"1 of 3"*Beta*Gamma*'
mutate M2-row-deleted obligations.tsv '/^brief[[:space:]]/d' "$WORK/t1" '*PENDING*"1 of 3"*Beta*Gamma*'
mutate M3-applied-ignored obligation-check.sh 's/(applied|partial)/NEVERMATCH/' "$WORK/t1" '*PENDING*"1 of 3"*Beta*Gamma*'
mutate M4-line-comments obligation-check.sh 's/if (!inblk \&\& t == "--") break/if (0) break/' "$WORK/t1" '*PENDING*"1 of 3"*Beta*Gamma*'
mutate M5-block-comments obligation-check.sh 's#if (!inblk \&\& t == "/\*")#if (0)#' "$WORK/t1" '*PENDING*"1 of 3"*Beta*Gamma*'
mutate M6-scaffold-filter obligation-check.sh 's/|StyleGallery|MyFirstModule//' "$WORK/t9" '*PASS*"1 of 1"*'
mutate M7-platform-filter obligation-check.sh 's/grep -vxE .System|/grep -vxE '"'"'NOPE|/' "$WORK/t9" '*PASS*"1 of 1"*'
mutate M8-floor-fallback obligation-check.sh 's/\[ -z "$units" \] \&\& \[ "$floor" = 1 \]/false/' "$WORK/t13" '*PENDING*"0 of 2"*'
mutate M9-union-first-only obligation-check.sh 's/K\[++keep\] = P\[b, k\]/if (k == 1) K[++keep] = P[b, k]/' "$WORK/t10c" '*PENDING*"0 of 2"*HR*Sales*'
mutate M10-patch-rows obligation-check.sh 's/ \&\& \$3 !~ \/patch:\/ //' "$WORK/t11" '*PASS*"1 of 1"*'
mutate M11-dispatch-dirs obligation-check.sh 's#loop/dispatch"#loop/none"#' "$WORK/t12" '*PENDING*Delta*'
mutate M12-app-log obligation-check.sh 's#"$root/app/docs/BUILD-LOG.md"##' "$WORK/t12b" '*PENDING*Beta*'
mutate M13-done-rename obligation-check.sh 's/if (b ~ \/\^done-\/) {/if (0) {/' "$WORK/t10r" '*PENDING*"1 of 2"*Beta*'
mutate M14-parse-failure obligation-check.sh 's/if \[ "$rc" -ne 0 \]/if false/' "$WORK/t14" '*PENDING*"NOT MEASURED"*'

mutate M15-partial obligation-check.sh 's/(applied|partial)/(applied)/' "$WORK/t15" '*PENDING*"1 of 2"*Beta*'
mutate M16-index-as-argument obligation-check.sh 's/-v idxf="$ti"/-v idxf="$ti" -v big="$idx"/' "$WORK/t16" '*PENDING*"1 of 2"*Big*'
mutate M17-scan-failure-ignored obligation-check.sh 's/if \[ "$rc" -ne 0 \]; then echo "?module scan/if false; then echo "?module scan/' "$WORK/t19" '*PENDING*"NOT MEASURED"*'

echo "obligation-brief: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
