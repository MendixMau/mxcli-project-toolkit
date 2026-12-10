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
  printf -- '-- CREATE MODULE errors if it exists\ncreate persistent entity Beta.Thing (Name: String);\n' > "$P/mdlsource/20-beta.mdl"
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
case "$L" in *errors*) bad "T1c comment line produced a module 'errors': $L" ;; *) ok "T1c comments are not read for module names" ;; esac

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

# Mutations: each must make T1's assertion FAIL, or the test is not testing the fix.
mutate() { # <name> <sed-expr> <file>
  local M="$WORK/mut-$1"; mkdir -p "$M"; cp "$LIB"/* "$M"/ 2>/dev/null
  sed -i.bak -e "$2" "$M/$3" && rm -f "$M/$3.bak"
  cmp -s "$LIB/$3" "$M/$3" && { bad "$1 mutation did not change $3 (stale sed)"; return; }
  local L; L="$(brief_line "$M" "$WORK/t1")"
  case "$L" in *PENDING*"1 of 3"*Beta*Gamma*) bad "$1 mutant still passes T1 — the test does not pin the fix" ;; *) ok "$1 mutant is caught by T1 (${L:-no brief row})" ;; esac
}
mutate M1-scope-reverted 's/units="$(_ob_brief_units "$root")"/units="$modules"/' obligation-check.sh
mutate M2-row-deleted '/^brief\t/d' obligations.tsv
mutate M3-built-ignored 's/tolower(\$5) ~ \/applied\//tolower($5) ~ \/NEVERMATCH\//' obligation-check.sh

echo "obligation-brief: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
