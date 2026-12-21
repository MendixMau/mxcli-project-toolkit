#!/usr/bin/env bash
# exec.sh — the guard chain around a model write.
#
#   position banner + plan rule → STOP-row scan → concurrent-writer guard → module-brief advisory → mxcli check → snapshot → baseline → exec
#   → model-scope restore (units changed only in whitespace go back to HEAD; model-scope.py)
#   → mxbuild delta gate → auto-restore only on a NEW error → lint ratchet → SP reopen
#
# The mxbuild gate is a DELTA gate, not an absolute "0 errors" one: a write is kept
# when the post-exec error set is the pre-flight baseline exactly, or a strict
# SUBSET of it (every post-exec error already existed before this script ran —
# nothing new, even if some were cleared). Only a set containing something new
# triggers the snapshot restore. See "Delta gate" below. An error is identified by
# code + message + where (module / document / element), counted, not deduplicated.
#
# Usage: ./bin/exec.sh [--commit-first] <script.mdl>
#        ./bin/exec.sh [--commit-first] --patch <script> [args...]
#        ./bin/exec.sh --change-class <script.mdl>   (advisory ui-only/logic tag; writes nothing)
#        ./bin/exec.sh --watch-compat <script.mdl>   (advisory: can `run --local --watch` apply
#                                                     this, or does the app need a restart; writes nothing)
#        ./bin/exec.sh --subjects <script.mdl>       (advisory: the elements it writes, one per line;
#                                                     bin/affected-tests.sh reads it; writes nothing)
#        ./bin/exec.sh --cr CR-07 <script.mdl>        (any mode: tag the run with its change request)
#        ./bin/exec.sh --urgent "checkout total wrong, customers blocked" <script.mdl>   (a write with no plan row or CR; logged to docs/URGENT.tsv)
#        Leading flags (--cr, --urgent, --commit-first, then --patch) may come in any order.
#
# Exit codes (#443, #448). This block is the one definition; skills/iterative-build-loop.md
# repeats the table for agents. Branch on the code, then read the BUILD-LOG row for the detail.
#   0  applied, and the mxbuild gate passed (clean, or no new error over a measured baseline)
#   1  NOT applied, or rolled back: a refusal, a failed pre-exec check, a gate that failed or
#      could not run, a patch that failed or was not verified. Also a PARTIAL application.
#      Exception: a LINT ROSE under `Lint gate: hard` (write KEPT; read the last line).
#   2  usage error (no script, bad argument, missing or unrunnable file); nothing was touched.
#      Also `<script> --help|-h` (#820): usage is printed and the script is NOT run.
#      Only a bare or leading `--help|-h` (no script before it) exits 0, with usage only.
#   4  applied and the gate passed, but LINT ROSE or LINT BLIND. The write is KEPT: do not
#      re-apply it. The last line of output reads "gate passed, lint only". Opt-in: with
#      `Lint gate: hard` in PROJECT.md a LINT ROSE exits 1 instead (write still kept, #496).
#      Env MXTK_LINT_GATE=soft|hard wins over PROJECT.md (doctor.sh's --patch call passes soft).
#   5  applied, but UNVERIFIED: the gate ran and did not check the model (mxbuild exited
#      non-zero with no model problem), or ALLOW_UNVERIFIED=1 skipped it. The write is kept with
#      no verification stamp; run ./bin/verify-model.sh before the next exec or commit.
# MXTK-RESULT (one greppable line, so an orchestrator need not learn each script's exit codes):
#   MXTK-RESULT exec verdict=<word> applied=<yes|no|partial|unknown> verified=<yes|no|skipped> lint_new=<N|unknown|blind|skipped|na> exit=<code>
# Printed once on every path that reached a verdict, BEFORE that path's closing human lines, so it
# is never the last line of output (the last line stays the one documented above). Built by
# result_line() only. verdict words:
#   applied              exit 0   kept; gate passed (verified=yes)
#   applied-lint         exit 4 (1 under `Lint gate: hard`)   kept; gate passed; lint rose or blind
#   applied-unverified   exit 5   kept; the gate could not check the model (verified=no)
#   partial              exit 1   mxcli exec failed part-way and the statements before it are live (applied=partial)
#   restored             exit 1   NOT kept: a failed gate, a failed or refused --patch, rolled back (applied=no)
#   failed               exit 1   NOT kept as intended but the rollback did not run (applied=unknown): restore by hand
#   refused              exit 1   a guard stopped it before anything was written (applied=no, verified=skipped)
# verified: yes = the gate passed; no = it ran or could not run and did not pass; skipped = never reached.
# lint_new: <N> = findings new this script when lint measured them (0 = clean). Otherwise one word:
#   unknown  lint rose vs baseline but the rise could not be itemised (no Python / the diff failed)
#   blind    lint could not run or measure (a blind rule, reverted rules, lint-gate fault, no baseline)
#   skipped  lint was skipped (SKIP_LINT) or bin/lint-gate.sh is not installed
#   na       lint never ran on this path (a refusal, a restored write, a --patch)
# NO LINE: exit 2 (usage error, including `<script> --help`), `exec.sh --help` (exit 0, usage only), a missing .mpr, and any abort under `set -e` before a verdict
# (for example a failing snapshot step) print no MXTK-RESULT line. Read "no MXTK-RESULT line" as
# "no verdict reached", never as success. The line goes to STDOUT; some refusal text goes to
# STDERR, so capture both streams (2>&1) when reading a run.
# Restore failed (partial or gate path): verdict=failed applied=unknown on BOTH paths.
# Until 2026-10-20, 4 was 1 and 5 was 0: in one field build 57 of 58 clean builds exited 1 on a
# lint rise, agents learned to ignore 1, and 10 UNVERIFIED runs exiting 0 read as success.
# A PARTIAL run, or a --patch script that failed, used to pass the script's own exit code
# through, so mxcli's 2 read as "nothing touched" and a 4 or 5 as "applied". It is now always 1.
#
# --cr (2026-10-13): names the PROJECT.md "## Change log" row this run applies
# (skills/change-intake.md). It lands in the BUILD-LOG detail cell as "cr: CR-07", the same way
# the change-class tag does; the metrics-ledger columns are unchanged. Optional — a planned build
# step has no CR. Its value: a BUILD-LOG row with a cr tag is the Closed-by evidence the change
# log asks for, and an exec with neither a plan step nor a cr is the MDL-first change signature.
#
# --patch (2026-09-27): the same chain around a one-off script that edits the model directly
# (a Python BSON patch for something mxcli cannot express, e.g. an association owner change).
# Run bare, such a script got no snapshot, no gate, no restore and no BUILD-LOG row. In auto
# permission mode, Claude Code's classifier also refused it as "Irreversible Local Destruction".
# This mode runs it as `<interpreter> <script> <model.mpr> [args...]`. The interpreter comes from
# the extension: .py runs under Python 3, .sh under bash, anything else must be executable.
# MXTK_MPR and MXTK_MODEL_DIR are exported too. What differs from an MDL run: there is no
# `mxcli check` and no module-brief advisory, since neither can read the script. A patch is
# also opaque, so it is kept ONLY on a verified gate. A non-zero exit is restored at once,
# without spending an mxbuild on it. A gate that fails, cannot run, or reports `unverified` is
# restored too, and ALLOW_UNVERIFIED does not apply. A dirty model with the same errors as
# before is kept, same as for MDL (the delta gate).
# Since 2026-10-14 (#295) a --patch run also brackets the script with `mxcli fix hashes`
# (v0.25.0+, read-only): a ContentsHash the script left stale is a restore, before mxbuild,
# which cannot see it. See "ContentsHash verify" below; bin/mxpatch.py writes units with it.
# What it does NOT guard: anything the script touches besides the model. `./bin/exec.sh` is on
# the project's allow-list (install-claude-permissions.sh), so in auto mode Claude Code's
# classifier does not review the script. Read what a patch does outside the .mpr before running it.
#
# Refuses to run while the model has UNCOMMITTED changes (by design: the snapshot
# taken below would not cover them, so a later auto-restore could silently lose
# that work) — commit the model first, or FORCE_EXEC=1 to override at that risk.
# --commit-first (or MXTK_COMMIT_FIRST=1) does that commit for you, opt-in only: it prints
# the model paths it will commit, stages and commits ONLY the .mpr and mprcontents/
# (`git commit -- <paths>`, so anything else already staged stays staged and uncommitted),
# then goes on. It refuses while Studio Pro holds the model, even under FORCE_EXEC, because
# SP's in-memory model is not what is on disk. The project's pre-commit model-stamp hook
# still applies; if it refuses, nothing is executed and its remedy is printed.
# WHY: in a 20-task UX-fix field run (2026-10-12) 26 of 148 exec.sh runs applied nothing
# because of this refusal, and each one cost a turn to commit and re-run (#287 item 4).
#
# One exec.sh at a time PER PROJECT: .mpr-snapshots/.exec.lock holds "<pid> <epoch> <script>".
# A lock whose pid is dead (a crash, a SIGKILL, a closed terminal) is stale and is taken over
# with a printed note — never a manual rm. A running `mxcli exec` belonging to some other
# project on the same machine is NOT a conflict and no longer blocks (#287 item 3: a test run
# on a scratch copy of a different project blocked an unrelated exec).
# bin/test-scratch.sh takes the same lock while it copies the model for `mxcli test` (#278).
#
# Overrides: FORCE_EXEC=1 (skip refusals), SKIP_CHECK=1 (skip the pre-exec
#            mxcli check), SKIP_BASELINE=1 (skip pre-flight mxbuild),
#            MXBUILD_PATH=..., MENDIX_APP=..., MPR_FILE=...,
#            MXTK_GATE_TIMEOUT=<seconds> (default 0 = UNBOUNDED — each mxbuild
#            run via _common.sh's mxtk_mxbuild_error_count waits for a real
#            build to finish, however long that takes; set this to bound it.
#            bin/doctor.sh's own gate self-test is the one caller that DOES
#            default to a bound, 300s via DOCTOR_GATE_TIMEOUT, because that
#            run is a throwaway scratch copy, not a real build worth waiting on)
#            ALLOW_UNVERIFIED=1 (write even though the mxbuild gate cannot run —
#            the write is then refused by default, see "Gate must be able to run"),
#            MXTK_NO_INSTALL=1 (never download mxbuild; offline CI)
#            MXTK_SCAN_OVERRIDE="<reason>" (the user only: run despite a blocking STOP-row scan hit, #349)
set -e
_T0=${EPOCHSECONDS:-$(date +%s)}   # EPOCHSECONDS (bash 5): no process per timestamp
# Per-step seconds (2026-10-16): the BUILD-LOG row used to carry only the total, so nobody could
# say where an exec's time went (check, baseline, exec, gate, lint, score). step_done <name>
# adds "<name> <s>s" since the previous mark; the run summary and the BUILD-LOG detail print it.
# The gate mark sits right after the mxbuild run, before any pass/fail branch, so a rolled-back
# run (the costliest ones) logs its gate seconds too.
_TLAST=$_T0; STEP_TIMES=""; STEP_KV=""; MXTK_THEME_SECS=0
# STEP_KV is the same seconds as one machine-readable field for the metrics ledger ("lint=1;gate=14";
# #841). The theme (SCSS) compile runs inside the baseline and the gate; _common.sh
# mxtk_theme_check adds its seconds to MXTK_THEME_SECS, and the next mark splits them out as their
# own "theme" step, so a slow compile is not read as a slow mxbuild. Builtins only: no process per step.
step_done() {
  _tn=${EPOCHSECONDS:-$(date +%s)}; _sd=$((_tn - _TLAST)); _sth=${MXTK_THEME_SECS:-0}
  [ "$_sth" -le "$_sd" ] 2>/dev/null || _sth=$_sd
  _sd=$((_sd - _sth))
  STEP_TIMES="${STEP_TIMES:+$STEP_TIMES }$1 ${_sd}s"; STEP_KV="${STEP_KV:+$STEP_KV;}$1=$_sd"
  if [ "$_sth" -gt 0 ]; then STEP_TIMES="$STEP_TIMES theme ${_sth}s"; STEP_KV="$STEP_KV;theme=$_sth"; fi
  MXTK_THEME_SECS=0; _TLAST=$_tn
}
# One timing line pair for every exit that is not the success path (#841): a failed, blocked or
# rolled-back exec showed no time at all, so "the harness is slow" could not be told from "mxbuild
# failed slowly". Called from the EXIT trap; the success path prints its own and sets _TIME_SHOWN.
# Silent under 10 s (a refusal at the first check is not a timing question). MXTK_TIME_SHOW_MIN and
# MXTK_SLOW_S override the 10 s and 240 s thresholds (tests/wave2/test-exec-timing.sh sets them to 0 and -1).
_TIME_SHOWN=0; _SLOW_S=${MXTK_SLOW_S:-240}
exec_time_summary() {
  [ "$_TIME_SHOWN" = 1 ] && return 0
  _TIME_SHOWN=1
  _tn=${EPOCHSECONDS:-$(date +%s)}; _tel=$((_tn - _T0))
  [ "$_tel" -ge "${MXTK_TIME_SHOW_MIN:-10}" ] || return 0
  echo "  elapsed: ${_tel}s${STEP_TIMES:+ · steps: $STEP_TIMES}"
  [ "$_tel" -gt "$_SLOW_S" ] && echo "  ⚠  slower than a healthy run — run doctor.sh --quick $PROJECT_ROOT to see why (spawn speed, path, OneDrive)"
  return 0
}
# MXTK_PROFILE=1 (#584/#585): one trace line per command with a wall-clock stamp, written to
# .claude/loop/exec-profile-<pid>.log; at exit the slowest lines and the number of commands
# are printed. Needs bash 4.1+ (BASH_XTRACEFD); bash 5 has EPOCHREALTIME (microseconds), 4.x
# stamps whole seconds. macOS's bash 3.2 cannot send the trace to a file: it says so and runs.
# MXTK_PROFILE=2 (#584/#585 follow-up): the same trace for every bash script exec.sh starts
# (model-stamp, snapshot-mpr, lint-gate, ...), through BASH_ENV, so the count covers the whole
# run and not only this process. The count under =1 is exec.sh's own commands, which a script
# it starts never adds to: a start shows up as ONE line there, however many commands it runs.
_PROFILING=0; case "${MXTK_PROFILE:-0}" in 1|2) _PROFILING=1 ;; esac
if [ "$_PROFILING" = "1" ] && { [ "${BASH_VERSINFO[0]:-0}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -lt 1 ]; }; }; then
  echo "⚠ MXTK_PROFILE needs bash 4.1+ (this is $BASH_VERSION); running without a profile (brew install bash)." >&2
  _PROFILING=0; MXTK_PROFILE=0
fi
if [ "$_PROFILING" = "1" ]; then
  _PROF_DIR="$(pwd)/.claude/loop"; mkdir -p "$_PROF_DIR" 2>/dev/null || _PROF_DIR="${TMPDIR:-/tmp}"
  _PROF_LOG="$_PROF_DIR/exec-profile-$$.log"
  exec 7>"$_PROF_LOG"
  BASH_XTRACEFD=7
  if [ -n "${EPOCHREALTIME:-}" ]; then PS4='+ ${EPOCHREALTIME} ${BASH_SOURCE##*/}:${LINENO} '; else PS4='+ ${SECONDS}.000000 ${BASH_SOURCE##*/}:${LINENO} '; fi
  if [ "${MXTK_PROFILE:-0}" = "2" ]; then
    _PROF_ENV="$_PROF_DIR/exec-profile-$$.env"
    if [ -n "${EPOCHREALTIME:-}" ]; then printf '%s\n' "PS4='+ \${EPOCHREALTIME} \${BASH_SOURCE##*/}:\${LINENO} '" > "$_PROF_ENV"
    else printf '%s\n' "PS4='+ \${SECONDS}.000000 \${BASH_SOURCE##*/}:\${LINENO} '" > "$_PROF_ENV"; fi
    printf '%s\n' 'set -x' >> "$_PROF_ENV"
    export BASH_XTRACEFD=7 BASH_ENV="$_PROF_ENV"
  fi
  set -x
  _prof_report() {
    set +x
    exec 7>&-
    [ -z "${_PROF_ENV:-}" ] || rm -f "$_PROF_ENV"
    echo ""
    echo "── MXTK_PROFILE: $(grep -c '^+' "$_PROF_LOG" 2>/dev/null || echo 0) traced commands · steps: ${STEP_TIMES:-none} · trace: $_PROF_LOG"
    # Each line's duration is the gap to the next traced line, so a slow child process shows
    # on the line that started it.
    awk '/^\++ [0-9]+\.[0-9]+ [^ :]*:[0-9]+ /{ t=$2; if (p!="") printf "%9.3f s  %-22s %s\n", t-pt, pl, substr(p,1,110); pt=t; pl=$3; p=$0; sub(/^\++ [^ ]+ [^ ]+ /,"",p) }' \
      "$_PROF_LOG" 2>/dev/null | sort -rn | head -15
  }
  trap _prof_report EXIT
fi
# A failed script's own exit code becomes 1: passed through, its 2 would read as "nothing
# touched" and its 4 or 5 as "applied" (see Exit codes above).
fail_rc() { case "$1" in 0) echo 0 ;; *) echo 1 ;; esac; }
# MXTK-RESULT (see the header): the one place that builds the line. result_line <verdict> <applied>
# <verified> <exit>. Printed BEFORE a path's closing human lines, never as the last line of output.
LINT_NEW=na
# The time line (#841) follows it on every non-success verdict, so it never lands after a path's
# documented last line ("gate passed, lint only", the restore hint, ...); the EXIT trap prints it
# only for exits that reached no verdict. Exit 0 prints its own on the success path.
result_line() {
  echo "MXTK-RESULT exec verdict=$1 applied=$2 verified=$3 lint_new=${LINT_NEW:-na} exit=$4"
  [ -z "${URGENT_ID:-}" ] || echo "Urgent write $URGENT_ID logged; it owes a CR row by the module gate."
  [ "$4" = 0 ] || exec_time_summary
}
# The closing human line of the paths whose verdict needs RESTORED. Three cases, because two of
# these paths never attempt a restore (a partial run; mxbuild crashed with no baseline, where the
# write is kept on purpose): telling the reader to "restore" there would contradict the text above.
restore_close() {
  if [ "${RESTORED:-0}" -eq 1 ]; then echo "  Rolled back: the model is as it was before this run."
  elif [ "${RESTORE_TRIED:-0}" -eq 1 ]; then echo "  NOT rolled back: restore the model before the next exec (see above)."
  else echo "  No rollback was attempted: the model holds what this run wrote (see above)."; fi
}

# ── Change class (advisory, added 2026-10-13) ────────────────────────────────
# Tags each run `ui-only` or `logic`, so the run summary can say which TEST LANE applies
# (skills/testing-shape.md §3 "After the base set"). ui-only = every top-level statement is a
# page/snippet/layout write (CREATE|ALTER|DROP|MOVE PAGE|SNIPPET|LAYOUT, ALTER STYLING, UPDATE
# WIDGETS); read-only statements (SHOW, DESCRIBE, ...) are neutral. Anything else — a microflow,
# an entity, an enum, an association, a GRANT, navigation, settings, an unknown verb — is
# `logic`, and so is a script with no page statement at all: when unsure, the heavier lane.
# A GRANT on a page is security, so a page script that also grants is `logic`.
#
# WHY. A 20-task UX-fix retro (toolkit issue #274) re-proved UI-only changes 5-10x each — the
# implementer's journey plus 4-5 regression journeys of other modules, reviewer re-runs, a full
# `mxcli test` (~6 min) at every batch close — and 143 min of microflow tests found stale
# strings and credential problems, not logic bugs. The tag puts the lane in front of whoever
# reads the run, instead of leaving "how much to re-test" to habit.
#
# ADVISORY ONLY: it never blocks, never changes a gate, and is not a test. It is a grep over
# statement heads, not a parser: comments ("--", "//", "/* */") and quoted strings are blanked
# first, then only lines at bracket depth 0 are read, so widget lines inside { } and property
# lines inside ( ) never count as statements. Continuation lines whose first word is not a verb
# are ignored. Golden input: real MDL — skills/agents-examples/*.mdl,
# examples/stylegallery/mdlsource/gallery/*.mdl, tests/wave2/fixtures/page-fidelity-mocks/*.mdl
# (tests/wave2/test-exec-change-class.sh). Plain awk: bash 3.2 / BSD awk / Git Bash.
#
#   ./bin/exec.sh --change-class <script.mdl>   prints `ui-only` or `logic`, then a tab and the
#                                               deciding statement head (line N: ...); exit 0.
#                                               Touches nothing, needs no .mpr.
# The lexer both advisory classifiers share (change class above, watch-compat below): blanks
# comments ("--", "//", "/* */"), $$-bodies and '...' literals, strips identifier quotes, and
# tracks ( { ) } depth. lex_line(line) sets `clean` (the line with all that removed) and
# `start_depth` (the bracket depth the line STARTS at — 0 means it can be a statement head).
# Assigned single-quoted, invoked double-quoted: awk's $0 must survive the shell.
_MXTK_MDL_LEX='
    function lex_line(line,    n, i, c, c2, tmp, o, cl) {
      clean = ""; n = length(line); i = 1
      while (i <= n) {
        c = substr(line, i, 1); c2 = substr(line, i, 2)
        if (inblock)   { if (c2 == "*/") { inblock = 0; i += 2 } else i++; continue }
        if (indollar)  { if (c2 == "$$") { indollar = 0; i += 2 } else i++; continue }
        if (instr)     { if (c == "\047") { instr = 0; clean = clean "\047\047" } i++; continue }
        if (c2 == "/*") { inblock = 1; i += 2; continue }
        if (c2 == "$$") { indollar = 1; i += 2; continue }
        if (c2 == "--" || c2 == "//") break
        if (c == "\047" && strcarry) { instr = 1; i++; continue }   # watch-compat only (#738): the string
                                                   # may run over the line break; a doubled quote is close+open
        if (c == "\047") {                        # a string literal: blanked, so a caption that
          i++                                      # says "create microflow" is not a statement
          while (i <= n && substr(line, i, 1) != "\047") i++
          i++; clean = clean "\047\047"; continue
        }
        if (c == "\"") { i++; continue }           # a quoted identifier: keep the name, drop quotes
        clean = clean c; i++
      }
      start_depth = depth
      tmp = clean; o = gsub(/[({]/, "", tmp); tmp = clean; cl = gsub(/[)}]/, "", tmp)
      depth += o - cl; if (depth < 0) depth = 0
    }
    # For DISPLAY only: a blanked literal reads as "\047…\047", not as an empty string. The text
    # is never shown — a statement head can carry a password (`demo user ... Password: ...`).
    function shown(s) { gsub("\047\047", "\047…\047", s); return s }'
mxtk_change_class() {  # $1 = MDL script; prints "<class>\t<why>"
  awk "$_MXTK_MDL_LEX"'
    function head_class(w1, w2, w4,    obj) {
      if (w1 ~ /^(SHOW|DESCRIBE|CONNECT|DISCONNECT|REFRESH|SEARCH|HELP|SELECT|LIST|USE|EXIT|QUIT)$/) return "neutral"
      if (w1 == "UPDATE" && w2 == "WIDGETS") return "ui"
      if (w1 == "ALTER" && w2 == "STYLING") return "ui"
      if (w1 ~ /^(CREATE|ALTER|DROP|MOVE)$/) {
        obj = w2
        if (w1 == "CREATE" && w2 == "OR") obj = w4
        if (obj ~ /^(PAGE|SNIPPET|LAYOUT)$/) return "ui"
        return "logic"
      }
      if (w1 ~ /^(GRANT|REVOKE|UPDATE|INSERT|DELETE|SQL|IMPORT|EXPORT|EXECUTE|RENAME|SET|CALL|COMMIT|CHANGE|RETRIEVE|DECLARE)$/) return "logic"
      return "skip"   # a continuation line (to Role;  returns Boolean ...) — not a statement head
    }
    BEGIN { depth = 0; inblock = 0; indollar = 0; ui = 0; logic = ""; }
    {
      lex_line($0)
      t = clean; gsub(/^[ \t]+/, "", t)
      if (start_depth == 0 && t ~ /^[A-Za-z]/) {
        split(toupper(t), w, /[ \t(;{]+/)
        k = head_class(w[1], w[2], w[4])
        if (k == "ui") ui++
        else if (k == "logic" && logic == "") {
          h = t; if (length(h) > 60) h = substr(h, 1, 60) "..."
          logic = "line " NR ": " shown(h)
        }
      }
    }
    END {
      # A mixed script stays logic for its tests, and says how many page statements it has: the
      # per-row LOOK keys on those (PR #700 mode experiment: a page with its co-located GRANT is logic).
      if (logic != "")  { printf "logic\t%s%s\n", logic, (ui ? "; plus " ui " page/snippet/layout statement(s)" : ""); exit }
      if (ui == 0)      { printf "logic\tno page/snippet/layout statement found\n"; exit }
      printf "ui-only\t%d page/snippet/layout statement(s), nothing else\n", ui
    }' "$1"
}
# ── Subjects (advisory, added 2026-10-16) ────────────────────────────────────
# The elements a script writes: one "<kind>\t<Module.Name>\tline N" row per statement head,
# kind = the object word before the first qualified name (microflow, page, entity, ...;
# "access" for GRANT/REVOKE, "userrole" for CREATE/ALTER/DROP USER ROLE, whose name has no module). A head with no qualified name prints "unmapped\t-\tline N".
# bin/affected-tests.sh turns these into the tests to re-run (testing-shape.md §3 subject set).
# Same lexer and statement-head rule as the change class; read-only heads are skipped.
mxtk_subjects() {  # $1 = MDL script
  awk "$_MXTK_MDL_LEX"'
    BEGIN { depth = 0; inblock = 0; indollar = 0 }
    {
      lex_line($0)
      t = clean; gsub(/^[ \t]+/, "", t)
      if (start_depth != 0 || t !~ /^[A-Za-z]/) next
      n = split(t, o, /[ \t(;{,=]+/)
      v = toupper(o[1])
      if (v !~ /^(CREATE|ALTER|DROP|MOVE|GRANT|REVOKE|UPDATE)$/) next
      if (v == "UPDATE" && toupper(o[2]) != "WIDGETS") next
      kind = ""; name = ""
      for (i = 2; i <= n; i++) {
        if (o[i] ~ /^[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*$/) { name = o[i]; break }
        u = toupper(o[i])
        if (u ~ /^(MICROFLOW|NANOFLOW|PAGE|PAGES|SNIPPET|LAYOUT|ENTITY|ASSOCIATION|ENUMERATION|CONSTANT|WORKFLOW|RULE)$/) kind = tolower(u)
        else if (kind == "" && u !~ /^(OR|MODIFY|REPLACE|PERSISTENT|NON-PERSISTENT|IF|NOT|EXISTS)$/) last = tolower(u)
      }
      if (name == "" && toupper(o[2]) == "MODULE" && o[3] ~ /^[A-Za-z_][A-Za-z0-9_]*$/) { kind = "module"; name = o[3] }
      if (toupper(o[2]) == "USER" && toupper(o[3]) == "ROLE" && o[4] ~ /^[A-Za-z_][A-Za-z0-9_]*$/) { kind = "userrole"; name = o[4] }
      if (v == "GRANT" || v == "REVOKE") kind = "access"
      else if (v == "UPDATE") kind = "page"
      else if (kind == "pages") kind = "page"
      else if (kind == "") kind = last
      if (name == "") printf "unmapped\t-\tline %d\n", NR
      else printf "%s\t%s\tline %d\n", kind, name, NR
      last = ""
    }' "$1"
}
# Leading flags, parsed in ONE loop before anything needs a project, in any order:
# --cr CR-NN, --commit-first, then optionally --patch (whose next word is the script) or one of
# the advisory modes. A malformed --cr id, an unknown --flag, or a script name starting with
# `--` is refused here, before the lock, the commit or the snapshot. WHY (review of #306): --cr
# was only honoured as the FIRST argument, though the usage line documents
# `[--commit-first] [--cr CR-NN]`; in that order commit-first committed the model and the run
# went on with "--cr" as its script path.
CR_ID=""; URGENT_REASON=""; ROW_NOTE=""; ROW_URGENT=0; URGENT_ID=""; COMMIT_FIRST="${MXTK_COMMIT_FIRST:-0}"; PATCH_MODE=0; ADVISORY=""
exec_usage() {  # stdout; --help / -h (#820)
  echo "Usage: ./bin/exec.sh [--commit-first] [--cr CR-NN] [--urgent \"<reason>\"] <script.mdl>"
  echo "       ./bin/exec.sh [--commit-first] [--cr CR-NN] --patch <script> [args...]"
  echo "       ./bin/exec.sh --change-class | --watch-compat | --subjects <script.mdl>   (advisory; writes nothing)"
  echo "Flags go BEFORE the script. Only --patch takes arguments after it (passed to the patch script)."
  echo "Exit codes and the MXTK-RESULT line: the header of bin/exec.sh."
}
while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) exec_usage; exit 0 ;;
    --cr)
      CR_ID="${2:-}"
      case "$CR_ID" in
        CR-[0-9]*) case "${CR_ID#CR-}" in *[!0-9]*) CR_ID="!" ;; esac ;;
        *) CR_ID="!" ;;
      esac
      if [ "$CR_ID" = "!" ]; then
        echo "✗ --cr takes a change-log id like CR-07 (PROJECT.md '## Change log', skills/change-intake.md); got '${2:-}'" >&2
        exit 2
      fi
      shift 2 ;;
    --urgent)
      # Row identity for a write with no plan row and no CR (project-bin/_rows.sh): the reason is
      # logged to docs/URGENT.tsv and owes a CR row by the module gate. Warn-only.
      if [ $# -lt 2 ]; then echo "✗ --urgent takes a reason in quotes: --urgent \"checkout total wrong, customers blocked\"" >&2; exit 2; fi
      URGENT_REASON="$2"; shift 2 ;;
    --commit-first) COMMIT_FIRST=1; shift ;;
    --patch) PATCH_MODE=1; shift; break ;;
    --change-class|--watch-compat|--subjects) ADVISORY="$1"; shift; break ;;
    *) break ;;
  esac
done
case "${1:-}" in
  --help|-h) exec_usage; exit 0 ;;
  --*)
    echo "✗ Unknown option or misplaced flag '$1' — nothing was committed, snapshotted or executed." >&2
    echo "  Usage: ./bin/exec.sh [--commit-first] [--cr CR-NN] [--urgent \"<reason>\"] <script.mdl>" >&2
    echo "         ./bin/exec.sh [--commit-first] [--cr CR-NN] --patch <script> [args...]" >&2
    exit 2 ;;
esac
# Arguments AFTER the script (#820). They used to be ignored, so `exec.sh s.mdl --help` (an agent
# checking usage) or a flag typed after the script ran a real model write. Only --patch takes
# trailing args (they go to the patch script, so `--patch s.py --help` still passes --help on).
# Anywhere else: --help / -h prints usage and exits 2 (exit 0 means "applied, gate passed" when a
# script was named), anything else is refused — both before the lock, the commit, the snapshot,
# BUILD-LOG and mxcli. A bare/leading `exec.sh --help` (no script) exits 0.
if [ "$PATCH_MODE" != "1" ] && [ $# -gt 1 ]; then
  for _a in "${@:2}"; do case "$_a" in --help|-h) exec_usage; echo "(usage only: the script was NOT run — exit 2)" >&2; exit 2 ;; esac; done
  echo "✗ unexpected argument after the script: '$2' — nothing was executed." >&2
  echo "  Flags go before the script: ./bin/exec.sh [--commit-first] [--cr CR-NN] [--urgent \"<reason>\"] <script.mdl> (./bin/exec.sh --help)" >&2
  exit 2
fi
if [ "$ADVISORY" = "--change-class" ]; then
  [ -f "${1:-}" ] || { echo "Usage: ./bin/exec.sh --change-class <script.mdl>" >&2; exit 2; }
  mxtk_change_class "$1"
  exit 0
fi
if [ "$ADVISORY" = "--subjects" ]; then
  [ -f "${1:-}" ] || { echo "Usage: ./bin/exec.sh --subjects <script.mdl>" >&2; exit 2; }
  mxtk_subjects "$1"
  exit 0
fi

# ── Watch compatibility (advisory, added 2026-10-13) ─────────────────────────
# After a write, can a running `mxcli run --local --watch` apply it, or will the app keep
# serving the OLD model until someone restarts it? skills/ui-loop.md § "What watch picks up"
# holds the covers / does-not-cover table and the stale-runtime symptom list; this is the
# mechanical half of it, so it names the same change classes and nothing else.
#
# WHY. In a 20-task UX-fix run over three apps (2026-10-12; #284, #275, #289) watch silently
# missed recreated microflows, new grants, new attributes, new pages and page URLs, and theme
# SCSS/JS edits: ~26 restarts, and stale code that read as product defects (a security error
# on a page, NoClassDefFoundError on a widget class, deep links landing on Home) cost a
# diagnosis round each before anyone suspected the runtime.
#
# Restart class (statement heads read with the change-class lexer above, so comments, strings
# and widget/property lines never count):
#   CREATE [OR MODIFY|REPLACE] MICROFLOW, DROP MICROFLOW     → microflow created/recreated/dropped
#   CREATE ... ENTITY                                        → entity (new attributes)
#   ALTER ENTITY ... ADD ...                                 → attribute added
#   GRANT / REVOKE                                           → access rule changed
#   CREATE ... MODULE ROLE | USER ROLE, ALTER USER ROLE      → role added/changed
#   CREATE PAGE (no OR — a new page)                         → new page
#   a Url property on a page (create header, `set Url = ...`) → page URL (route table)
# Watch-safe (the ONLY statements reported `watch can apply this`, ui-loop.md's left column):
#   ALTER PAGE / ALTER SNIPPET, CREATE [OR ...] SNIPPET, CREATE OR REPLACE|MODIFY PAGE (no Url).
#   ...unless an ALTER PAGE/SNIPPET makes a widget call a microflow/nanoflow (restart) or sets a
#   microflow/nanoflow data source (unknown) — #738: the runtime registers actions at boot.
# Read-only heads (SHOW, DESCRIBE, ...) are neutral. Any other statement — CREATE ASSOCIATION,
# CREATE ENUMERATION, ALTER ENTITY ... MODIFY, a Java action, a constant, navigation, DROP PAGE,
# UPDATE WIDGETS — is on neither column and prints `unknown — restart if behaviour looks stale`
# (independent review of #304: these all used to say "watch can apply this", a claim nobody had
# checked).
# `CREATE OR REPLACE|MODIFY PAGE` without a Url is reported as reloadable, with a note that
# it needs a restart IF the page is new — a script cannot tell new from replaced. Theme
# SCSS/JS is not in the script; exec.sh checks those files against the running app's boot
# (see watch_theme_changes below).
#
# ADVISORY ONLY: never blocks, never changes a gate or a verdict. Golden input: real MDL
# (tests/wave2/test-exec-lock-watch.sh).
#
#   ./bin/exec.sh --watch-compat <script.mdl>   prints `restart needed: <reasons>`,
#                                               `unknown — restart if behaviour looks stale: <heads>`
#                                               or `watch can apply this`, exit 0. Touches nothing.
mxtk_watch_compat() {  # $1 = MDL script; prints "restart\t<reasons>" | "unknown\t<heads>" | "watch\t<note>"
  awk "$_MXTK_MDL_LEX"'
    function add(label, nr) {
      if (!(label in cnt)) { order[++nlab] = label; first[label] = nr }
      cnt[label]++
    }
    BEGIN { depth = 0; inblock = 0; indollar = 0; cur_page = 0; nlab = 0; maybe = ""; unk = ""; nunk = 0
      cur_ui = 0; ui_unk = 0; strcarry = 1; instr = 0
      # Only an ALTER that makes a widget CALL a microflow/nanoflow (Action/OnClick/OnChange/... = [call]
      # microflow|nanoflow; a quoted key such as set (\047action\047: ...) is blanked by the lexer, so
      # `\047\047` stands for it). close_page, show_page, save_changes... stay watch-safe, as do names.
      re_act = "((^|[^a-z0-9_])(action|onclick|on_click|onchange|onenter|onleave)|\047\047)[ \t]*[:=][ \t]*(call[ \t]+)?(microflow|nanoflow)([^a-z0-9_]|$)"
      re_ds  = "(^|[^a-z0-9_])datasource[ \t]*[:=][ \t]*(microflow|nanoflow)([^a-z0-9_]|$)" }
    {
      lex_line($0)
      t = clean; gsub(/^[ \t]+/, "", t)
      if (start_depth == 0 && t ~ /^[A-Za-z]/) {
        n = split(toupper(t), w, /[ \t(;{]+/)
        v = w[1]
        if (v ~ /^(CREATE|ALTER|DROP|MOVE|GRANT|REVOKE|UPDATE|INSERT|DELETE|SQL|IMPORT|EXPORT|EXECUTE|RENAME|SET|CALL|COMMIT|CHANGE|RETRIEVE|DECLARE)$/) {
          j = 2; if (v == "CREATE" && w[2] == "OR") j = 4
          o1 = w[j]; o2 = w[j+1]; o3 = w[j+2]
          cur_page = ((v == "CREATE" || v == "ALTER") && o1 == "PAGE")
          cur_ui = (v == "ALTER" && (o1 == "PAGE" || o1 == "SNIPPET")); ui_unk = 0
          attr = 0
          if (v == "ALTER" && o1 == "ENTITY") for (k = 3; k <= n; k++) if (w[k] == "ADD") { attr = 1; break }
          if ((v == "CREATE" || v == "DROP") && o1 == "MICROFLOW")
            add(v == "DROP" ? "microflow dropped" : "microflow created or recreated", NR)
          else if (v == "CREATE" && (o1 == "ENTITY" || o2 == "ENTITY"))
            add("entity created or changed (new attributes)", NR)
          else if (attr)
            add("attribute added", NR)
          else if (v == "GRANT" || v == "REVOKE")
            add("access rule changed (" v ")", NR)
          else if ((v == "CREATE" && ((o1 == "MODULE" && o2 == "ROLE") || (o1 == "USER" && o2 == "ROLE"))) \
                   || (v == "ALTER" && o1 == "USER" && o2 == "ROLE"))
            add("module/user role added or changed", NR)
          else if (v == "CREATE" && o1 == "PAGE" && j == 2)
            add("new page", NR)
          else if (v == "CREATE" && o1 == "PAGE") {
            if (maybe == "") maybe = "line " NR ": " shown(substr(t, 1, 60))
          }
          # The watch-safe list (skills/ui-loop.md "What watch picks up", left column): an
          # ALTER PAGE / ALTER SNIPPET edit, a new or changed snippet. Everything else that is
          # not on either column is UNKNOWN, never "watch can apply this".
          else if ((v == "ALTER" && (o1 == "PAGE" || o1 == "SNIPPET")) || (v == "CREATE" && o1 == "SNIPPET"))
            ;
          # Neutral: microflow-body activities (their CREATE MICROFLOW head already decides),
          # a folder, a move into a folder.
          else if (v ~ /^(DECLARE|CHANGE|RETRIEVE|COMMIT|CALL)$/ || (v == "CREATE" && o1 == "FOLDER") \
                   || (v == "MOVE" && toupper(t) ~ /[ \t]TO[ \t]+FOLDER([ \t]|$)/))
            ;
          else if (nunk < 3) {
            h = t; if (length(h) > 50) h = substr(h, 1, 50) "..."
            unk = unk (nunk++ ? "; " : "") "line " NR ": " shown(h)
          } else nunk++
        }
      }
      # A Url property on a page: the create header `(..., Url: ...)` or `set Url = ...` in an
      # ALTER PAGE body. The identifier must stand alone, so ImageUrl never matches.
      if (cur_page && clean ~ /(^|[^A-Za-z0-9_])Url[ \t]*[:=]/) add("page URL added or changed (route table)", NR)
      # ALTER PAGE/SNIPPET only (#738): a widget action set to a microflow/nanoflow is a new runtime
      # operation, registered at boot (restart); a microflow/nanoflow data source is not on the
      # ui-loop.md watch column (unknown). CREATE [OR REPLACE] keeps its note: most page scripts
      # carry action buttons. Strings are blanked by the lexer, so a caption saying "action" never counts.
      if (cur_ui) {
        lc = tolower(clean)
        if (lc ~ re_act) add("widget action changed (the runtime registers actions at boot)", NR)
        else if (!ui_unk && lc ~ re_ds) {
          ui_unk = 1
          if (nunk < 3) { h = t; if (length(h) > 50) h = substr(h, 1, 50) "..."; unk = unk (nunk++ ? "; " : "") "line " NR ": " shown(h) " (microflow/nanoflow data source)" }
          else nunk++
        }
      }
    }
    END {
      if (nlab > 0) {
        s = ""
        for (i = 1; i <= nlab; i++) {
          l = order[i]; s = s (i > 1 ? "; " : "") l (cnt[l] > 1 ? " x" cnt[l] : "") " (line " first[l] ")"
        }
        printf "restart\t%s\n", s; exit
      }
      if (instr) { unk = unk (nunk++ ? "; " : "") "an unterminated string swallowed the rest of the script" }
      if (nunk > 0) { printf "unknown\t%s%s\n", unk, (nunk > 3 ? " (+" (nunk - 3) " more)" : ""); exit }
      if (maybe != "") { printf "watch\tunless the page is new: create or replace/modify page, %s\n", maybe; exit }
      printf "watch\t\n"
    }' "$1"
}
if [ "$ADVISORY" = "--watch-compat" ]; then
  [ -f "${1:-}" ] || { echo "Usage: ./bin/exec.sh --watch-compat <script.mdl>" >&2; exit 2; }
  _wc="$(mxtk_watch_compat "$1")"
  case "${_wc%%	*}" in
    restart) echo "restart needed: ${_wc#*	}" ;;
    unknown) echo "unknown — restart if behaviour looks stale: ${_wc#*	}" ;;
    *) _n="${_wc#*	}"
       if [ -n "$_n" ]; then echo "watch can apply this — $_n"; else echo "watch can apply this"; fi ;;
  esac
  exit 0
fi

# Process-start budget (Windows: ~100 ms each): this script and the ones it starts avoid
# dirname/basename/date forks, resolve the model, the platform and Python once per run and
# hand the answers down through exported memos (MXTK_MPR_MEMO, MXTK_PLATFORM, MXTK_PY_MEMO).
_XD="${0%/*}"; [ "$_XD" != "$0" ] || _XD=.
. "$_XD/_common.sh"

# _first_match <file> <ERE starting with ^ and holding one capture group> — sets _FM to the
# capture of the FIRST line that matches, returns 1 when none does. The in-shell form of
# `sed -n 's/…/\1/p' file | head -1` (two process starts per read; PROJECT.md is read this way
# several times per exec). The file is slurped once and matched as one string: a per-line
# loop would be no process but hundreds of traced commands. A capture must exclude $_NL.
_NL=$'\n'
_first_match() {
  _FM=""; [ -r "$1" ] || return 1
  local _fmt; IFS= read -r -d '' _fmt < "$1" || true
  [[ "$_NL$_fmt" =~ $_NL${2#^} ]] || return 1
  _FM="${BASH_REMATCH[1]}"
}

MPR="$(find_mpr)" || exit 1
MXTK_MPR_MEMO="$MPR"; MXTK_MPR_MEMO_KEY="$PROJECT_ROOT|${MPR_FILE:-}"
MXTK_PLATFORM="$(mxtk_platform)"
export PROJECT_ROOT MXTK_MPR_MEMO MXTK_MPR_MEMO_KEY MXTK_PLATFORM
MPR_BASE="${MPR##*/}"
NAME="${MPR_BASE%.mpr}"
SCRIPT="${1:-}"
[ $# -gt 0 ] && shift
# Remaining args go to the patch script, after the model path. An MDL run takes none (refused above, #820).
LOG_NAME="${SCRIPT##*/}"
[ "$PATCH_MODE" = "1" ] && LOG_NAME="patch: $LOG_NAME"

if [ -z "$SCRIPT" ]; then
  echo "Usage: ./bin/exec.sh [--commit-first] [--cr CR-NN] [--urgent \"<reason>\"] <script.mdl>"
  echo "       ./bin/exec.sh [--commit-first] [--cr CR-NN] --patch <script> [args...]"
  exit 2
fi
if [ "$PATCH_MODE" = "1" ]; then
  # Resolve the path BEFORE the cd below, so a path relative to the caller's cwd keeps working.
  [ -f "$SCRIPT" ] || { echo "✗ --patch: no such file: $SCRIPT"; exit 2; }
  SCRIPT="$(cd "$(dirname "$SCRIPT")" && pwd)/$(basename "$SCRIPT")"
  case "$SCRIPT" in
    *.py|*.sh) ;;
    *) [ -x "$SCRIPT" ] || { echo "✗ --patch: $SCRIPT is not .py, not .sh and not executable — cannot tell how to run it."; exit 2; } ;;
  esac
fi

# Change class of THIS run (mxtk_change_class, top of file). Computed before the cd, while a
# script path relative to the caller still resolves. Advisory: an unreadable script just gets
# no tag, and the guard chain below reports the real problem.
CHANGE_CLASS=""; CHANGE_WHY=""
if [ "$PATCH_MODE" = "1" ]; then
  CHANGE_CLASS="logic"; CHANGE_WHY="--patch script (opaque to the classifier)"
elif [ -r "$SCRIPT" ]; then
  _cc="$(mxtk_change_class "$SCRIPT" 2>/dev/null || true)"
  CHANGE_CLASS="${_cc%%	*}"; CHANGE_WHY="${_cc#*	}"
fi
# Any page/snippet/layout statement owes the mode's per-row visual check, whatever the class: the
# toolkit co-locates a page's GRANT with the page, so most page scripts classify as logic (PR #700
# mode experiment: 8 of 10 page scripts got no per-row LOOK under balanced).
CHANGE_UI=0
case "$CHANGE_WHY" in *"page/snippet/layout statement(s)"*) CHANGE_UI=1 ;; esac
# Per row vs module close, by PROJECT.md `Pipeline mode:` (#686: rows averaged 19 min, mostly
# per-row journeys and dual-viewport LOOKs that caught nothing a module-close pass missed).
# _common.sh mxtk_pipeline_mode; no line = balanced. Table: iterative-build-loop.md § Pipeline mode.
#   high-speed   per row: the exec gate only            unit tests at module close
#   balanced     per row: + one LOOK at 1280            unit tests at module close
#   high-quality per row: journeys + LOOK 390 and 1280  unit tests per row (master before #686)
# Below high-quality, a CONFIRMED `## Test strategy` row "Every change" is honoured column by column:
# a unit scope other than none keeps unit tests per row, a journeys scope other than none keeps the
# reached pages' journeys per row (PR #700 review: registers hold `| Every change | affected |
# affected |`, and moving those to module close would override a recorded decision).
PIPELINE_MODE="$(mxtk_pipeline_mode "$PROJECT_ROOT")"
PER_ROW_UNIT=0; PER_ROW_J=0
[ "$PIPELINE_MODE" = high-quality ] && { PER_ROW_UNIT=1; PER_ROW_J=1; }
if _first_match "$PROJECT_ROOT/PROJECT.md" '^\|[ *`]*[Ee]very change[^|]*\|([^|]*\|[^|]*)\|'; then
  _pr="$(printf '%s' "$_FM" | tr 'A-Z' 'a-z' | sed 's/[(,][^|]*//g; s/[ *`]//g')"   # unit|journeys
  case "${_pr%%|*}" in none|"") ;; *) PER_ROW_UNIT=1 ;; esac
  case "${_pr#*|}" in none|"") ;; *) PER_ROW_J=1 ;; esac
fi
_CLOSE="run once at module close (bin/module-close.sh)"
case "$PIPELINE_MODE" in
  high-quality) _UIROW="no .test.mdl." ;;
  high-speed)   _UIROW="the exec gate only; no LOOK, no .test.mdl." ;;
  *)            _UIROW="one quick LOOK at 1280 of the page you just changed; no .test.mdl." ;;
esac
# balanced runs the journeys that reach a changed page once per page row (~1 min): in the PR #700
# run-2 experiment only journeys found the functional defects (a save error, a blocking modal).
if [ "$PIPELINE_MODE" = high-quality ]; then _UIJ="re-run once, + a LOOK at 390 and 1280. Reviewers read the artifacts, they do not re-run"
elif [ "$PER_ROW_J" = 1 ]; then _UIJ="re-run once per row (PROJECT.md ## Test strategy 'Every change' journeys column); the 390/1280 LOOK $_CLOSE"
elif [ "$PIPELINE_MODE" = balanced ]; then _UIJ="run once per row (~1 min); the 390/1280 LOOK and the full journey set $_CLOSE"
else _UIROW="${_UIROW%;*}; no journeys,${_UIROW#*;}"; _UIJ="+ the 390/1280 LOOK $_CLOSE"; fi
case "$PIPELINE_MODE" in
  high-quality) _VIS="Pages it writes: the journeys of every page the change reaches + a LOOK at 390 and 1280." ;;
  high-speed)   _VIS="Pages it writes: no per-row LOOK; the 390/1280 LOOK $_CLOSE." ;;
  *)            _VIS="Pages it writes: one quick LOOK at 1280 of each page/snippet it changed + one run of the journeys that reach it; the 390/1280 LOOK and the full journey set $_CLOSE." ;;
esac
change_lane() {
  case "$CHANGE_CLASS" in
    ui-only) echo "per row: $_UIROW The journeys of every page the change reaches (embedders of a changed snippet/layout) $_UIJ" ;;
    logic)   _base=""
             if [ "$PIPELINE_MODE" = high-quality ]; then _base="re-run only the tests whose subject this change touched (changed microflows + their SHOW CALLERS, changed pages' journeys). Unit tests only for affected modules with unit on; everything runs once at build complete and before each later deploy, per PROJECT.md ## Test strategy."
             elif [ "$PER_ROW_UNIT" = 1 ] || [ "$PER_ROW_J" = 1 ]; then
               _w=""; [ "$PER_ROW_UNIT" = 1 ] && _w="unit tests whose subject this change touched"
               [ "$PER_ROW_J" = 1 ] && _w="${_w:+$_w + }the changed pages' journeys"
               _base="per row: $_w (PROJECT.md ## Test strategy 'Every change' opts in). The rest $_CLOSE."
             else _base="per row: the exec gate only. Unit tests (modules with unit on, PROJECT.md Unit tests default) and journeys $_CLOSE."; fi
             if [ "$CHANGE_UI" = 1 ]; then echo "$_base $_VIS"; else echo "$_base"; fi ;;
  esac
}
POLISH_NOTE="Screens are polished and checked at module close; mid-module pages may look rough, that's expected."
[ -n "$CR_ID" ] && echo "→ Change request: $CR_ID (PROJECT.md '## Change log'; cite this run's commit in its Closed-by)"
if [ -n "$CHANGE_CLASS" ]; then
  echo "→ Change class: $CHANGE_CLASS ($CHANGE_WHY)"
  echo "  test lane (skills/testing-shape.md §3; Pipeline mode: $PIPELINE_MODE): $(change_lane)"
  [ "$PIPELINE_MODE" = high-quality ] || echo "  $POLISH_NOTE"
  if [ "$PATCH_MODE" != "1" ]; then
    if [ "$PER_ROW_UNIT" = 1 ] || [ "$PER_ROW_J" = 1 ]; then echo "  affected tests: ./bin/affected-tests.sh $SCRIPT"
    else
      [ "$CHANGE_UI" = 1 ] && [ "$PIPELINE_MODE" = balanced ] && echo "  journeys that reach it: ./bin/affected-tests.sh $SCRIPT (its journey rows; unit tests wait for module close)"
      echo "  tests owed at module close: ./bin/affected-tests.sh --moment module --module <Module>"
    fi
  fi
fi

# Paths taken relative to the CALLER's folder stop resolving at the cd below. `cd apps/Orders &&
# ../../bin/exec.sh ../../mdlsource/x.mdl` left _XD="../../bin", so the plan-rule guard
# `[ -f "$_XD/_position.sh" ]` failed in silence and an unattended write went through, while the
# same call by absolute path was refused (review of #789). The script path was used the same way
# by every [ -f "$SCRIPT" ] guard after the cd. Both are made absolute HERE, and only when the
# caller is not already at the project root, so a run from the root prints what it always did.
if [ "$PWD" != "$PROJECT_ROOT" ]; then
  case "$_XD" in /*) ;; *) _XD="$(cd "$_XD" && pwd)" ;; esac
  case "$SCRIPT" in /*) ;; *) [ -f "$SCRIPT" ] && SCRIPT="$(cd "$(dirname "$SCRIPT")" && pwd)/$(basename "$SCRIPT")" ;; esac
fi

cd "$PROJECT_ROOT"

# ── Build log (auto) ─────────────────────────────────────────────────────────
# One line per exec, written by the script rather than by hand, so it stays true
# when someone forgets. Added after cross-workstream collisions where a session
# left the model non-building and it was only found by running something else.
BUILD_LOG="$PROJECT_ROOT/docs/BUILD-LOG.md"

# Declared HERE, above log_build, not next to the gate: a row must be able to
# carry a gate verdict even when the gate block below is never reached.
GATE_STATE="not-run"   # not-run | skipped | unverified | pass | fail
GATE_ERRORS="?"        # mxbuild error count behind a pass (0 = clean); recorded in the stamp
MXB_WHY=""             # mxbuild's errors[] reason when it exited without checking the model
MXB_LOG_NOTE=""        # "mxbuild log: <path>" when the gate's full output was saved (BUILD-LOG detail)
GATE_NOTE=""           # "retry after infra exit" when a gate mxbuild was run twice
UI_NOTE=""; _UI_SHELL_RAN=0   # "shell: … · no-wireframe:<Page>" on a UI exec's applied row (ui_shell_check)

# ── Page shell, advisory (#858 option 2; the exec half of #860) ──────────────
# A UI exec (CHANGE_UI=1: any page/snippet/layout statement) runs bin/check-page-shell.sh over
# its script when its row is written as applied, and the row says what it found:
#   shell: ok | shell: N violation(s) | shell: NOT RUN (<why>)   + one " · no-wireframe:<Page>"
#   per page the script creates with no wireframe (check-page-shell.sh "has no wireframe").
# WHY (field, #858): 30 page scripts over two days, every BUILD-LOG row green, check-page-shell
# never run once; the client demo found grey buttons, a cramped column and pages that ignored
# their wireframes. A green row said nothing about visuals, and nothing said so.
# WARN ONLY: never blocks, never changes the exit code or the MXTK-RESULT line. Runs once per
# exec, from log_build, only on an applied row (a refused or rolled-back script built nothing).
# No process start unless the project has design/wireframes/ AND the script creates a page:
# without either, check-page-shell.sh would exit 2 having inspected nothing, so the row says
# NOT RUN from a [ -d ] and an in-shell match. Non-UI execs never reach it.
ui_shell_check() {
  _UI_SHELL_RAN=1
  local _wf="$PROJECT_ROOT/design/wireframes" _src="" _out="" _rc=0 _l _p _nw="" _nnw=0 _nv=0 _ci
  if [ ! -d "$_wf" ]; then
    UI_NOTE="shell: NOT RUN (no design/wireframes)"
    echo "  page shell (advisory): NOT RUN — no design/wireframes/, so no page here has a wireframe (ui-preflight-pages.md Step 1)"
    return 0
  fi
  [ -f "$_XD/check-page-shell.sh" ] || { UI_NOTE="shell: NOT RUN (check-page-shell.sh not installed)"; return 0; }
  IFS= read -r -d '' _src < "$SCRIPT" || true
  _ci=0; shopt -q nocasematch && _ci=1; shopt -s nocasematch
  if ! [[ "$_src" =~ create([[:space:]]+or[[:space:]]+(modify|replace))?[[:space:]]+page[[:space:]] ]]; then
    [ "$_ci" = 1 ] || shopt -u nocasematch
    UI_NOTE="shell: NOT RUN (no CREATE PAGE)"; return 0
  fi
  [ "$_ci" = 1 ] || shopt -u nocasematch
  _out="$(WF_DIR="$_wf" bash "$_XD/check-page-shell.sh" "$SCRIPT" 2>&1)" || _rc=$?
  step_done shell   # its own entry in `steps:`, not folded into whatever step comes next
  # Report lines are "<where>: <message>" at column 0, each followed by an indented hint line.
  while IFS= read -r _l; do
    case "$_l" in
      ''|' '*|check-page-shell:*) continue ;;
      *": page "*" has no wireframe"*)
        _p="${_l#*: page }"; _p="${_p%% has no wireframe*}"
        _nw="$_nw · no-wireframe:$_p"; _nnw=$((_nnw + 1)) ;;
      *) _nv=$((_nv + 1)) ;;
    esac
  done <<< "$_out"
  case "$_rc" in
    0) UI_NOTE="shell: ok" ;;
    1) if [ "$_nv" -gt 0 ]; then UI_NOTE="shell: $_nv violation(s)"; else UI_NOTE="shell: ok"; fi ;;
    2) if [ "$_nnw" -gt 0 ]; then UI_NOTE="shell: NOT RUN (no page with a wireframe)"; else UI_NOTE="shell: NOT RUN (nothing inspected)"; fi ;;
    *) UI_NOTE="shell: NOT RUN (check-page-shell exit $_rc)" ;;
  esac
  UI_NOTE="$UI_NOTE$_nw"
  if [ "$_rc" = 0 ]; then
    echo "  page shell (advisory): ok"
  else
    _l="${UI_NOTE#shell: }"; echo "  ⚠ page shell (advisory, never blocks): ${_l// · /; }"
    while IFS= read -r _l; do
      case "$_l" in ''|' '*|check-page-shell:*) ;; *) echo "    $_l" ;; esac
    done <<< "$_out"
    echo "    details: ./bin/check-page-shell.sh ${SCRIPT#"$PROJECT_ROOT"/}"
  fi
  return 0
}

# ── Exec approval (auto records itself) ──────────────────────────────────────
# bin/exec-approval.sh decides ask vs auto; the ASKING happens before exec.sh ever runs (in
# chat), so this script does not ask either way. What it must do is tell the truth about which
# mode ran, because under `auto` this BUILD-LOG row IS the safety net that used to be a
# question — see interview-protocol.md's "Exec approval is a separate knob". Resolved the same
# way exec.sh already resolves the toolkit for doctor.sh: $MXTK_ROOT, else the "Toolkit root"
# row this project's CLAUDE.local.md was wired with. bin/exec-approval.sh is not copied
# per-project (same as bin/interview-mode.sh), so it has to be found in the toolkit, not here.
# Never fatal: if it cannot be found, or errors, the row is written exactly as it always was.
_EXEC_APPROVAL_SUFFIX=""
# The "Toolkit root" row of CLAUDE.local.md, read once in-shell (this used to be a sed|head
# pair three times over: exec-approval, mdl-scan, doctor). First matching line wins, as before.
_first_match "$PROJECT_ROOT/CLAUDE.local.md" '^\| *Toolkit root *\| *`([^`'"$_NL"']+)`' || true
_TKR="$_FM"
for _ea in "${MXTK_ROOT:-}/bin/exec-approval.sh" "$_TKR/bin/exec-approval.sh"; do
  [ -x "$_ea" ] || continue
  _ea_out="$("$_ea" "$PROJECT_ROOT" --explain 2>/dev/null)" || continue
  _ea_mode=""; _ea_from=""
  while IFS= read -r _l; do
    case "$_l" in
      "mode: "*) _ea_mode="${_ea_mode:+$_ea_mode
}${_l#mode: }" ;;
      "from: "*) _ea_from="${_ea_from:+$_ea_from
}${_l#from: }" ;;
    esac
  done <<< "$_ea_out"
  [ "$_ea_mode" = "auto" ] && _EXEC_APPROVAL_SUFFIX=" · approval: auto ($_ea_from)"
  break
done

# $3 (refusal, rollback and blocked rows only) names the guard that stopped the write, as a
# stable token " · guard=<id>" right after the detail text: plan-rule · stop-row-scan ·
# row-group-gate · lock-studio-pro · commit-first · uncommitted-model · marketplace-gate ·
# mxcli-check · mxbuild-missing (toolchain absent: environment, not a catch) ·
# pre-existing-errors (model already broken, not by this script) · mxbuild-crash (gate could
# not run) · mxbuild-gate (errors this script introduced: the real catches) · hash-verify.
# patch-exit is NOT a guard: the --patch script itself exited non-zero, and metrics-trend.sh
# counts it apart, as "script failed". WHY (overengineering audit,
# 2026-11-20): 13 of 136 field execs were "blocked or refused" and no row said which guard,
# so nobody could weigh a guard's catches against its false refusals. Counted per guard by
# project-bin/metrics-trend.sh. Inside the detail cell, so the row keeps its 5 cells and every
# column reader is unchanged; a parameter expansion, so no process start.
log_build() {   # $1=status  $2=detail  [$3=guard id]
  [ -d "${BUILD_LOG%/*}" ] || mkdir -p "${BUILD_LOG%/*}"
  [ -f "$BUILD_LOG" ] || cat > "$BUILD_LOG" <<'HDR'
# Build log — auto-appended by bin/exec.sh

One line per exec against the model. Written by the script, not by hand, so it is
true even when someone forgets. Read this before assuming the model builds.

`gate` is the mxbuild verdict, and it is never blank:
`pass` verified clean · `fail` verified broken · `skipped` mxbuild/java missing ·
`unverified` errors file unparseable, or mxbuild exited non-zero without checking the
model (wrong version, JDK) · `not-run` the gate was never reached.
Only `pass` means anything looked at the model. A zero exit does not.

| when (ISO-8601 local) | script | gate | result | detail |
|---|---|---|---|---|
HDR
  # One-time migration: logs written before the gate column existed keep their
  # 4-column header, and 5-column rows would render ragged under it. Start a
  # fresh table rather than rewrite history.
  IFS= read -r -d '' _blog < "$BUILD_LOG" || true   # grep -q over the log, in-shell
  if [[ "$_blog" != *'| when (ISO-8601 local) |'* ]]; then
    cat >> "$BUILD_LOG" <<'HDR2'

<!-- gate column added; rows above this line predate it -->

| when (ISO-8601 local) | script | gate | result | detail |
|---|---|---|---|---|
HDR2
  fi
  # The gate cell is read from GATE_STATE rather than passed in, so no caller
  # can omit it — a blank cell in this table reads as "fine", which is the exact
  # false-green the gate exists to prevent.
  # The page-shell tag (ui_shell_check, above) sits before the approval suffix and `steps:`, which
  # stays last: doctor.sh reads `steps: ` to the end of the cell.
  case "$1" in *applied*) [ "$CHANGE_UI" = 1 ] && [ "$PATCH_MODE" = 0 ] && [ "$_UI_SHELL_RAN" = 0 ] && { ui_shell_check || true; } ;; esac
  _detail="$2${3:+ · guard=$3}${CHANGE_CLASS:+ · change: $CHANGE_CLASS}${CR_ID:+ · cr: $CR_ID}${ROW_NOTE:+ · $ROW_NOTE}${POS_NOTE:+ · $POS_NOTE}${SCAN_NOTE:+ · $SCAN_NOTE}${ROWS_NOTE:+ · $ROWS_NOTE}${MKT_NOTE:+ · $MKT_NOTE}${RESTATE_NOTE:+ · $RESTATE_NOTE}${GATE_NOTE:+ · $GATE_NOTE}${MXB_LOG_NOTE:+ · $MXB_LOG_NOTE}${HV_NOTE:+ · $HV_NOTE}${SCOPE_NOTE:+ · $SCOPE_NOTE}${UI_NOTE:+ · $UI_NOTE}$_EXEC_APPROVAL_SUFFIX${STEP_TIMES:+ · steps: $STEP_TIMES}"
  if [ -n "${EPOCHSECONDS:-}" ]; then printf -v _when '%(%Y-%m-%dT%H:%M:%S%z)T' -1; else _when="$(date '+%Y-%m-%dT%H:%M:%S%z')"; fi
  printf '| %s | `%s` | %s | %s | %s |\n' \
    "$_when" "$LOG_NAME" \
    "${GATE_STATE:-not-run}" "$1" "$_detail" >> "$BUILD_LOG"
  record_metrics "$1"
}

# ── Metrics ledger (added 2026-10-12) ────────────────────────────────────────
# Every BUILD-LOG row also lands as one TSV row in .claude/loop/metrics-ledger.tsv — outcome
# class, elapsed seconds, mxbuild error count, lint verdict and total, whether a snapshot was
# restored, and the `mxcli report` score when one was taken this run. The BUILD-LOG is for a
# human reading one project; the ledger is for project-bin/metrics-trend.sh ("is the score
# moving, are gate failures falling, are execs getting faster") and for bin/harvest-learnings.sh,
# which carries the numbers into the toolkit so the question can be asked across projects.
# Hooked HERE so no outcome can skip it: a ledger with only the good runs would show a rising
# score and hide the restores it cost. Failure to append never fails the exec.
SCORED=0
record_metrics() {  # $1=status text (as given to log_build)
  [ -x "$PROJECT_ROOT/bin/metrics-ledger.sh" ] || return 0
  # Steps travel in the environment, not as an argument: a metrics-ledger.sh that was not synced
  # yet would refuse an unknown flag and the row would be lost (the `|| true` below hides that).
  MXTK_STEP_KV="$STEP_KV" bash "$PROJECT_ROOT/bin/metrics-ledger.sh" exec \
    --script "$LOG_NAME" --gate "${GATE_STATE:-not-run}" --result "$1" \
    --elapsed "$(( ${EPOCHSECONDS:-$(date +%s)} - _T0 ))" --mxbuild-errors "${GATE_ERRORS:-}" \
    --lint-rc "${LINT_RC_FOR_LEDGER:-}" --restored "${RESTORED:-0}" --scored "$SCORED" 2>/dev/null || true
}
# `mxcli report` scores the model (0-100, ≈7 s on an 876-flow model, 2026-10-12; ≈5 s each,
# 211 s over ~40 execs on a Windows laptop). Default since 2026-11-05: NOT per exec — the score is
# taken once per module by bin/module-close.sh (its ledger row is result `module-close`), and on
# demand by `bash bin/metrics-ledger.sh record`. A per-exec score bought ~5 s a change for a number
# that moves between modules, not between scripts. Opt-in to the old cadence: `Score: every exec`
# in PROJECT.md, or MXTK_SCORE=exec (env wins; MXTK_SCORE=module forces the default). Taken only
# after a clean mxbuild — a failed write is restored or never happened, so there is nothing new to
# score. MXTK_NO_SCORE=1 skips it even with the opt-in (slow machine, CI); the row still lands,
# scores empty.
take_score() {
  [ -z "${MXTK_NO_SCORE:-}" ] || { echo "  · score skipped (MXTK_NO_SCORE)"; return 0; }
  local _scm="${MXTK_SCORE:-}"
  # The whole rest of the line, not its first word: `Score: every module` must not read as `every`.
  if [ -z "$_scm" ]; then _first_match "$PROJECT_ROOT/PROJECT.md" '^[*_ -]*Score:([^'$'\n'']*)' || true; _scm="$_FM"; fi
  _scm="${_scm//[\`*_]/}"; _scm="${_scm//$'\r'/}"
  _scm="$(printf '%s' "$_scm" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  case "$_scm" in "every exec"|every-exec|exec) ;; *) return 0 ;; esac
  [ -x "$PROJECT_ROOT/bin/metrics-ledger.sh" ] || return 0
  echo "→ Scoring the model (bin/metrics-ledger.sh score → mxcli report; per exec: ${MXTK_SCORE:+MXTK_SCORE=$MXTK_SCORE}${MXTK_SCORE:-PROJECT.md Score: every exec})..."
  if _sc=$(bash "$PROJECT_ROOT/bin/metrics-ledger.sh" score 2>&1); then
    SCORED=1; echo "  ✓ $_sc"
  else
    echo "  ⚠ ${_sc:-score not taken}"
  fi
}

# ── Declared position + plan rule (2026-11-17) ──────────────────────────────
# _position.sh reads PROJECT.md (and intake.md §1) once, in-shell: no process starts.
#
# BANNER. No `Entry mode:` and no `Adopted at stage:` → one line on every run and a BUILD-LOG tag,
# so an unattended run cannot miss it. Two field runs (2026-11, requirements-driven, full spec and
# prototypes supplied) built ~78 pages with no BRDs, blueprint, wireframes or plan, and the
# register said nothing about where the project was; every guard stayed silent because the
# project had declared nothing for it to check against.
#
# PLAN RULE — a policy change. The module-brief block below says "exec.sh is not the pipeline's
# gatekeeper", and for an undeclared or a-la-carte project it still is not. But a project that
# DECLARED `Entry mode: migration` or `requirements-driven` has said it runs stages 1-4, so its
# first model write with no plan is refused ONCE (conversion-runbook.md → Entry Modes, "Plan
# before build"). Cheap to clear, never a wall:
#   - outside evidence counts (guard rule 6): Adopted at stage 5+, a reasoned `Waived stage 4:`,
#     gate-check's readout at Stage 5+, or architecture/build-plan.md plus a module brief (root
#     or apps/<App>/) — see mxtk_plan_evidence;
#   - the clearing commands are gate-check.sh --adopt/--waive and writing the plan, none of which
#     goes through here (guard rule 7), and the refusal is ONCE EVER per clone (.mpr-snapshots/
#     .plan-rule-refused, git-ignored before it is written): every later write goes on, tagged
#     "no plan" in its BUILD-LOG row, and no second refusal ever comes on that clone;
#   - under `Interview mode: auto` there is no refuse-once: see the auto branch below;
#   - never refused: --patch (opaque repair; doctor.sh's recovery path), `Build type: poc`,
#     change-an-existing-app, a-la-carte, and no declared mode at all (greenfield, retired
#     2026-11-17, prints its own "run sync" line and is not refused either).
POS_NOTE=""
if [ -f "$_XD/_position.sh" ]; then
  . "$_XD/_position.sh"
  mxtk_pos_read "$PROJECT_ROOT"
  # A retired `Entry mode: greenfield` (never synced) says "run sync" — and under Interview mode:
  # auto it is held to the requirements-driven plan rule below, or an unattended agent could
  # write that one line, or skip sync, and build with no plan (review of #792). The remedy is
  # sync-project.sh or the --adopt it performs, neither of which runs through here (guard rule 7).
  # `Entry mode: poc` with a Build type line naming full (review of #828): a full build that kept its
  # POC entry line. Read as full, said once per run, and under auto held to the requirements-driven
  # plan rule like a retired greenfield register, so editing one line cannot drop every pre-build step.
  if [ "${POS_POC_CONFLICT:-0}" = 1 ]; then
    if [ "$POS_ENTRY" = poc ]; then
      echo "⚠ Entry mode: poc but the Build type line names full — read as a full build; make the two lines agree (gate-check.sh prints the same)."
    else
      echo "⚠ Build type starts with poc but names full — read as a full build; write Build type: poc or Build type: full (gate-check.sh prints the same)."
    fi
    POS_NOTE="poc vs build type full"
    [ "$POS_AUTO" = 1 ] && [ "$POS_ENTRY" = poc ] && POS_ENTRY=requirements-driven
  fi
  if [ "$POS_ENTRY" = greenfield-retired ]; then
    echo "⚠ ${MXTK_POS_RETIRED/<project>/$PROJECT_ROOT}"
    POS_NOTE="entry mode greenfield retired, not synced"
    [ "$POS_AUTO" = 1 ] && POS_ENTRY=requirements-driven
  fi
  # UNATTENDED (Interview mode: auto) — the primary case. No refuse-once here: an agent re-runs
  # what refused it, so every write is refused until the mode's pre-build steps are done, i.e.
  # `gate-check.sh <p> build-ready` has PASSed (it leaves .mpr-snapshots/.build-ready-pass), or
  # the register adopts at 5+ / waives Stage 4 — an adoption under auto is recorded as a ✋
  # human-pending decision that keeps Stage 6 FAILing, and ready.sh NOT READY, until a person
  # confirms it. A plan on disk alone does not clear it: nobody has checked it. Neither remedy runs
  # through exec.sh. _plan_auto_hold says whether this write is held; _plan_auto_refuse refuses it.
  _plan_auto_hold() {
    [ "$PATCH_MODE" != "1" ] && [ "$POS_BUILD" != poc ] && [ "$POS_AUTO" = 1 ] \
      && [ ! -f "$PROJECT_ROOT/.mpr-snapshots/.build-ready-pass" ] && [ "$POS_WAIVED4" != 1 ] \
      && case "$POS_ADOPTED" in 5|6|7) false ;; *) true ;; esac
  }
  _plan_auto_refuse() {  # $1 = what the register says, for the message
    _GC="${MXTK_ROOT:-${_TKR:-<toolkit>}}/bin/gate-check.sh"
    result_line refused no skipped 1
    echo "✗ Plan rule (Interview mode: auto): $1, and the pre-build steps are not done — $_GC $PROJECT_ROOT build-ready has not passed. NOTHING was written."
    echo "  Remedy: run stages 1-4, then $_GC $PROJECT_ROOT build-ready; or $_GC $PROJECT_ROOT --adopt 5 --reason \"...\" — under auto that is a ✋ human-pending decision, and Stage 6 FAILs until a person confirms it."
    echo "  Already building past Stage 5? One build-ready pass clears it: its record is kept per clone (.mpr-snapshots/), so each fresh clone runs it once."
    log_build "🚫 blocked" "plan rule (auto): $1, build-ready not passed and no adoption — nothing written" plan-rule
    exit 1
  }
  if [ "$POS_ENTRY" = greenfield-retired ]; then
    :
  elif mxtk_pos_undeclared; then
    echo "⚠ $MXTK_POS_BANNER"
    POS_NOTE="no entry mode declared"
    # Unattended with nothing declared is refused like a pipeline mode: the banner alone is what the
    # field runs scrolled past. Attended keeps the banner only. Declaring `Entry mode: a-la-carte`
    # (or greenfield's two doors: Build type: poc) is a register line, outside exec.sh.
    if _plan_auto_hold; then _plan_auto_refuse "no Entry mode declared (declare it at kickoff: intake Q1; a-la-carte for audit or tooling use)"; fi
  elif { [ "$POS_ENTRY" = migration ] || [ "$POS_ENTRY" = requirements-driven ]; } && _plan_auto_hold; then
    _plan_auto_refuse "Entry mode $POS_ENTRY"
  elif [ "$PATCH_MODE" != "1" ] && [ "$POS_BUILD" != poc ] && [ "$POS_AUTO" != 1 ] \
       && { [ "$POS_ENTRY" = migration ] || [ "$POS_ENTRY" = requirements-driven ]; } \
       && ! mxtk_plan_evidence "$PROJECT_ROOT"; then
    _PLAN_STAMP="$PROJECT_ROOT/.mpr-snapshots/.plan-rule-refused"
    _GC="${MXTK_ROOT:-${_TKR:-<toolkit>}}/bin/gate-check.sh"
    if [ -f "$_PLAN_STAMP" ]; then
      echo "⚠ Plan rule: Entry mode $POS_ENTRY and no plan (Stage 4 not passed or adopted) — refused once already, going on; this row is tagged \"no plan\"."
      POS_NOTE="no plan (Entry mode $POS_ENTRY, before Stage 4)"
    else
      [ -d "$PROJECT_ROOT/.mpr-snapshots" ] || mkdir -p "$PROJECT_ROOT/.mpr-snapshots"
      # Ignore the folder BEFORE the stamp lands in it: on a fresh repo snapshot-mpr.sh has not run
      # yet, and a committed stamp would make "once per clone" once per repository.
      mxtk_gitignore_ensure "$PROJECT_ROOT/.gitignore" ".mpr-snapshots" "/.mpr-snapshots/" || true
      if [ -n "${EPOCHSECONDS:-}" ]; then printf -v _pw '%(%Y-%m-%dT%H:%M:%S%z)T' -1; else _pw="now"; fi
      printf '%s %s\n' "$_pw" "$SCRIPT" > "$_PLAN_STAMP"
      result_line refused no skipped 1
      echo "✗ Plan rule: Entry mode $POS_ENTRY, and Stage 4 has not passed or been adopted — no build plan, no module briefs. NOTHING was written."
      echo "  Remedy: run stages 1-4 (conversion-runbook.md), or record why not: $_GC $PROJECT_ROOT --adopt 5 --reason \"...\" (it shows in the register)."
      echo "  This is the one refusal this clone will ever get: every later write goes on, its BUILD-LOG row tagged \"no plan\"."
      log_build "🚫 blocked" "plan rule: Entry mode $POS_ENTRY, no build plan/briefs and Stage 4 not adopted — refused once, nothing written" plan-rule
      exit 1
    fi
  fi
fi

# ── STOP-row scan (added 2026-10-14, #349) ───────────────────────────────────
# The toolkit's bin/mdl-scan.sh greps the script for the STOP rows of learned-mdl-preflight.md
# that a text pattern identifies — each one a script that passed `mxcli check`, cost a full
# apply and failed at mxbuild or on Studio Pro open. It runs first, before the lock, the
# commit, `mxcli check` and the snapshot: a hit costs milliseconds here and 22-65 s plus a
# restore after the apply. Each rule has a severity (bin/lib/mdl-scan-rules.tsv, whose header
# says when a rule may move from warn to block):
#   warn  (scan exit 3) — the hits are printed as warnings, the BUILD-LOG row notes them, and
#         the exec goes on. Every rule ships as warn until a field run proves it.
#   block (scan exit 1) — the exec is refused before anything is touched. FORCE_EXEC and
#         SKIP_CHECK do not skip it. The only override is MXTK_SCAN_OVERRIDE="<reason>", for
#         the user: printed and logged. Hardening it against an agent setting it is #348's job.
# Found like exec-approval.sh: $MXTK_ROOT, else the "Toolkit root" row of CLAUDE.local.md.
# Not found, or the scan itself errors (exit 2) → one warning, and the exec goes on: mxcli
# check and the mxbuild gate still stand behind it.
SCAN_NOTE=""; HV_NOTE=""   # HV_NOTE: the ContentsHash bracket's cell text, set below
RESTATE_NOTE=""            # the restatement warnings' cell text (#269, #261), set after the check
SCOPE_NOTE=""              # the model-scope restore's cell text, set after the write
if [ "$PATCH_MODE" != "1" ]; then
  _SCAN=""
  for _s in "${MXTK_ROOT:-}/bin/mdl-scan.sh" "$_TKR/bin/mdl-scan.sh"; do
    [ -f "$_s" ] && { _SCAN="$_s"; break; }
  done
  scan_ids() { printf '%s\n' "$_scan_out" | grep " \[$1\]\$" | sed -n 's/^\(STOP-[0-9a-z]*\) .*/\1/p' | sort -u | tr '\n' ' ' | sed 's/ $//'; }
  if [ -z "$_SCAN" ]; then
    echo "⚠ STOP-row scan skipped: bin/mdl-scan.sh not found (set MXTK_ROOT to the toolkit)." >&2
  else
    _scan_rc=0; _scan_out="$(bash "$_SCAN" "$SCRIPT" 2>&1)" || _scan_rc=$?   # set -e: keep the rc
    case "$_scan_rc" in
      0) ;;
      3)
        printf '%s\n' "$_scan_out" | sed 's/^/⚠ /' >&2
        echo "  STOP-row scan: warnings only (rules not yet proven in the field) — going on. Read each line;" >&2
        echo "  each names its learned-mdl-preflight.md row and the rewrite." >&2
        SCAN_NOTE="scan warn: $(scan_ids warn)" ;;
      1)
        echo "$_scan_out"
        case "${MXTK_SCAN_OVERRIDE:-}" in
          ""|1|true|yes)
            result_line refused no skipped 1
            echo ""
            echo "✗ STOP-row scan: refusing exec on a blocking rule. NOTHING was locked, snapshotted or written."
            echo "  Each line above names its learned-mdl-preflight.md row and the rewrite. Fix the script."
            echo "  Only the user may override, with a reason: MXTK_SCAN_OVERRIDE=\"<why>\" ./bin/exec.sh $SCRIPT"
            log_build "🚫 blocked" "STOP-row scan: $(printf '%s\n' "$_scan_out" | grep -c ' \[block\]$') blocking hit(s), $(scan_ids block) — nothing written" stop-row-scan
            exit 1 ;;
          *)
            echo "⚠ STOP-row scan OVERRIDDEN by MXTK_SCAN_OVERRIDE: ${MXTK_SCAN_OVERRIDE}" >&2
            echo "  Only the user sets this. An agent that set it has broken the preflight rule." >&2
            SCAN_NOTE="scan overridden ($(scan_ids block)): $(printf '%s' "$MXTK_SCAN_OVERRIDE" | tr '|' '/')" ;;
        esac ;;
      *) echo "⚠ STOP-row scan could not run (exit $_scan_rc): $_scan_out" >&2 ;;
    esac
  fi
fi

# ── Row-group gate (run 3, 2026-10-27) ──────────────────────────────────────
# bin/row-groups.sh check: low-risk build-plan rows of one group go in ONE script; a high-risk row
# (security, agents, workflow, REST, Java, changes to built documents) goes alone. Runs here, before
# the lock and the snapshot, for every caller of exec.sh, agent or person. Run 2 arm C paid ~2 min of
# instruments per exec on 147 rows. No build plan, or a script that names no row: skipped.
# Override, with a reason that lands in the BUILD-LOG row: MXTK_ROWS_OVERRIDE="<why>".
ROWS_NOTE=""
# Python is resolved once here and handed down (MXTK_PY_MEMO): row-groups, lint-gate and
# metrics-ledger each probed it with a Python start of their own. Unset when there is none.
if [ -z "${MXTK_PY_MEMO:-}" ]; then
  MXTK_PY_MEMO="$(resolve_py 2>/dev/null || true)"
  if [ -n "$MXTK_PY_MEMO" ]; then export MXTK_PY_MEMO; else unset MXTK_PY_MEMO; fi
fi
if [ "$PATCH_MODE" != "1" ] && [ -x "$PROJECT_ROOT/bin/row-groups.sh" ]; then
  _rg_rc=0; _rg_out="$("$PROJECT_ROOT/bin/row-groups.sh" check "$SCRIPT" 2>&1)" || _rg_rc=$?
  if [ "$_rg_rc" = 1 ]; then
    echo "$_rg_out"
    if [ -z "${MXTK_ROWS_OVERRIDE:-}" ]; then
      result_line refused no skipped 1
      echo "✗ Row-group gate: refusing exec. NOTHING was locked, snapshotted or written."
      echo "  See the groups: bin/row-groups.sh. Override with a reason: MXTK_ROWS_OVERRIDE=\"<why>\" ./bin/exec.sh $SCRIPT"
      echo "  No browser for the LOOK? bin/gate-check.sh . --waive look/<Module> --reason \"...\" waives the LOOK only (stays WAIVED on the dashboard); lint and the close report remain owed."
      log_build "🚫 blocked" "row-group gate: $(printf '%s' "$_rg_out" | head -1 | tr '|' '/' | cut -c1-200) — nothing written" row-group-gate
      exit 1
    fi
    echo "⚠ Row-group gate OVERRIDDEN: ${MXTK_ROWS_OVERRIDE}" >&2
    ROWS_NOTE="rows override: $(printf '%s' "$MXTK_ROWS_OVERRIDE" | tr '|' '/')"
  elif [ "$_rg_rc" = 4 ]; then
    # Opted in, but the script names no plan row: a reminder, never a refusal.
    echo "⚠ $_rg_out"
    ROWS_NOTE="rows: no -- rows: header (not grouped)"
  fi
fi

# ── Row identity (plan-enforcement slice 1, WARN-ONLY) ───────────────────────
# project-bin/_rows.sh: which plan row / CR / urgent reason this write belongs to. Never refuses:
# an unresolvable write prints one WARN and its BUILD-LOG cell says `no-row`. Exempt = the modes the
# plan rule spares (poc, a-la-carte); --patch is never checked. Skipped when _rows.sh is not
# installed (a project that has not run sync-project.sh since this shipped).
if [ -f "$_XD/_rows.sh" ]; then
  . "$_XD/_rows.sh"
  _rows_ex=0
  case "${POS_ENTRY:-}" in a-la-carte|poc) _rows_ex=1 ;; esac
  [ "${POS_BUILD:-full}" = poc ] && _rows_ex=1
  mxtk_rows_resolve "$PROJECT_ROOT" "$SCRIPT" "$CR_ID" "$URGENT_REASON" "$PATCH_MODE" "$_rows_ex" || true
fi

# ── Concurrent-writer guard ──────────────────────────────────────────────────
# The .mpr must have exactly ONE writer. Two mxcli/SP writers on the same file
# silently clobber each other and have caused near-total module loss.
# Override (at your own risk): FORCE_EXEC=1 ./bin/exec.sh <script>
# The model tree (.mpr + mprcontents/) is NOT always $PROJECT_ROOT — on a two-tree
# checkout the app lives under app/. Every mprcontents/ path below goes through
# MODEL_DIR; see the find_model_dir header in _common.sh for what silently broke
# when they did not.
if MODEL_DIR="$(find_model_dir 2>/dev/null)"; then
  export MXTK_MODEL_DIR_MEMO="$MODEL_DIR"   # the scripts exec.sh starts reuse it (find_model_dir)
else
  MODEL_DIR="$PROJECT_ROOT"
fi

LOCK="$PROJECT_ROOT/.mpr-snapshots/.exec.lock"
mkdir -p "${LOCK%/*}"
FORCE="${FORCE_EXEC:-0}"

# 1. Studio Pro must not hold the project open (SP's in-memory model vs a direct
#    file write = split-brain).
SP_OPEN=0
if [ -f "$MPR.lock" ]; then
  SP_PID=$(grep -oE '"ProcessId":[0-9]+' "$MPR.lock" 2>/dev/null | grep -oE '[0-9]+' || true)
  if [ -n "$SP_PID" ] && kill -0 "$SP_PID" 2>/dev/null; then
    SP_OPEN=1
    [ "$FORCE" = "1" ] || result_line refused no skipped 1
    echo "✗ Studio Pro has $NAME open (lock PID $SP_PID alive) — refusing exec (split-brain corruption risk)."
    echo "  → Close the project in Studio Pro (or quit SP), then re-run."
    echo "    Override (NOT recommended): FORCE_EXEC=1 ./bin/exec.sh $SCRIPT"
    [ "$FORCE" = "1" ] || exit 1
    echo "  (FORCE_EXEC set — proceeding despite open SP)"
  elif [ -n "$SP_PID" ]; then
    echo "  (stale $MPR_BASE.lock from dead PID $SP_PID — SP not actually open, proceeding)"
  fi
fi

# 2. One exec.sh at a time on THIS project (e.g. a second agent session on the same model).
#
#    The lock is per project — $PROJECT_ROOT/.mpr-snapshots/.exec.lock — and holds
#    "<pid> <epoch> <script>". It is taken atomically (noclobber: O_EXCL, bash 3.2 / Git Bash /
#    macOS alike; no flock, which macOS and Git Bash do not ship), so two sessions starting in
#    the same second cannot both win. A lock whose pid is dead is STALE — a SIGKILL, a crash or
#    a closed terminal never runs the EXIT trap — and is taken over with a printed note; a
#    guard that needs a manual `rm` to recover blocks its own remedy (CLAUDE.md, instrument
#    rule 7). Where `ps -o args=` can show the pid's command line and it is not an exec.sh, the
#    pid was reused by an unrelated process and the lock is stale too; where it cannot (Git
#    Bash), `kill -0` alone decides. A lock file in the pre-2026-10-13 format (a bare pid) reads
#    the same way.
exec_lock_live() {  # $1 = pid from the lock; 0 iff that process is alive and plausibly exec.sh
  [ -n "$1" ] || return 1
  case "$1" in *[!0-9]*) return 1 ;; esac
  kill -0 "$1" 2>/dev/null || return 1
  # Linux: an unreaped zombie still answers kill -0; /proc/<pid>/stat says Z after the "(comm) ".
  case "$(sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | cut -d' ' -f1)" in Z) return 1 ;; esac
  _args="$(ps -o args= -p "$1" 2>/dev/null || true)"
  case "$_args" in ""|*exec.sh*|*test-scratch.sh*) return 0 ;; esac   # test-scratch.sh holds it while copying
  return 1
}
exec_lock_try() { ( set -o noclobber; printf '%s %s %s\n' "$$" "${EPOCHSECONDS:-$(date +%s)}" "$LOG_NAME" > "$LOCK" ) 2>/dev/null; }
exec_lock_release() {  # the trap: remove the lock only while it is still ours
  _own="$(cat "$LOCK" 2>/dev/null || true)"
  # The full-build copy's lock (mxtk_build_lock_take, _common.sh), held from the first gate build
  # to here so the gate's builds take it once: removed in the same rm, only while it is ours.
  _bl=""; [ -n "${MXTK_BUILD_LOCK:-}" ] && { read -r _bl < "$MXTK_BUILD_LOCK" 2>/dev/null || true; }
  if [ "${_bl%% *}" = "$$" ]; then
    if [ "${_own%% *}" = "$$" ]; then rm -f "$LOCK" "$MXTK_BUILD_LOCK"; else rm -f "$MXTK_BUILD_LOCK"; fi
    return 0
  fi
  [ "${_own%% *}" = "$$" ] && rm -f "$LOCK"
  return 0
}
MXTK_BUILD_LOCK_KEEP=1   # the gate keeps the copy's lock; exec_lock_release drops it
# Taking over a stale lock is serialised through a second O_EXCL file, $LOCK.takeover. Under
# it the lock is re-read and removed ONLY if it still holds exactly the stale line judged above;
# nothing else ever removes a lock that is not its own, so the compare-then-rm cannot hit a
# fresh lock. WHY (independent review of #304): the old takeover moved the lock aside and put
# it back with `mv -f` when it found a fresh one there — check-then-act. With 3+ contenders, B
# moved A's fresh lock aside, C's noclobber write landed in the gap, B saw a lock and deleted
# A's: 12 contenders gave up to 3 holders at once (tests/wave2/test-exec-lock-watch.sh).
# A takeover file left by a holder killed inside those few microseconds is stale once its pid is
# dead or it is older than 10 s (an EMPTY one once it is over a minute old — `find -mmin +1`;
# `+0` matched a file created a second ago, so a live contender's fresh takeover file was judged
# stale and a third contender got in: review of #324). It is moved aside, and put back with `ln`
# (never clobbers; left on disk if that fails) if what was moved is not the one judged stale.
# The holder removes the takeover file only while it still holds the line it wrote.
# The protocol lives in _common.sh (mxtk_lock_takeover), shared with the full-build copy's lock.
exec_lock_takeover() { mxtk_lock_takeover "$LOCK" "$1"; }   # $1 = the stale lock line (_common.sh)
LOCK_TAKEN=0
for _try in 1 2 3 4 5 6; do
  if exec_lock_try; then LOCK_TAKEN=1; break; fi
  _held="$(head -1 "$LOCK" 2>/dev/null || true)"
  if [ -z "$_held" ] && [ "$_try" -lt 3 ]; then sleep 1; continue; fi   # being written right now
  _hpid="${_held%% *}"
  if exec_lock_live "$_hpid"; then
    _hrest="${_held#* }"; _hsince="${_hrest%% *}"; _hscript="${_hrest#* }"
    _age=""
    case "$_hsince" in ''|*[!0-9]*) ;; *) _age=" for $(( ${EPOCHSECONDS:-$(date +%s)} - _hsince ))s" ;; esac
    [ "$_hrest" = "$_held" ] && _hscript="?"
    result_line refused no skipped 1
    echo "✗ Another session holds this project's exec lock (PID $_hpid, running$_age, script: $_hscript)."
    echo "  → Wait for it to finish, then re-run. Nothing was written."
    echo "    (A dead holder is detected and taken over automatically — no manual rm is ever needed.)"
    exit 1
  fi
  if exec_lock_takeover "$_held"; then
    echo "  (stale exec lock from PID ${_hpid:-?}, which is not running — taking it over)"
  else
    sleep 1   # another contender is taking it over right now; look again
  fi
done
if [ "$LOCK_TAKEN" != 1 ]; then
  result_line refused no skipped 1
  echo "✗ Could not take the exec lock $LOCK after 6 attempts — another session keeps re-taking it."
  echo "  → Wait for the other exec to finish, then re-run. Nothing was written."
  exit 1
fi
EXEC_OUT=""   # never an inherited value: the EXIT trap removes it
trap 'exec_time_summary; mxtk_resume_watchers; exec_lock_release; [ -z "${EXEC_OUT:-}" ] || rm -f -- "$EXEC_OUT"; [ "$_PROFILING" != 1 ] || _prof_report' EXIT
mxtk_resume_leftover "$PROJECT_ROOT"   # a watcher an earlier, SIGKILLed exec.sh left stopped

# 3. A raw `mxcli exec` elsewhere on the machine is NOT this project's business. The old guard
#    here (`pgrep -fl "mxcli exec"`) matched every exec on the machine, so a test run on a
#    scratch copy of a different project blocked an unrelated write (#287 item 3, compare
#    #228). Concurrency on THIS model is the lock above; this is a note, never a refusal.
if command -v pgrep >/dev/null 2>&1; then
  _raw="$(pgrep -f "mxcli exec" 2>/dev/null | grep -vx "$$" | head -3 | tr '\n' ' ' || true)"
  [ -n "$_raw" ] && echo "  note: an 'mxcli exec' is running elsewhere on this machine (PID ${_raw% }) — not blocking; only another exec.sh on this project is."
fi

# 4. Uncommitted model changes. The snapshot taken below would not cover them,
#    so a failed gate would auto-restore to a state pre-dating those changes and
#    silently lose work. --commit-first (opt-in) commits exactly the model paths first.
MODEL_PATHS="$MPR"
[ -e "$MODEL_DIR/mprcontents" ] && MODEL_PATHS="$MODEL_PATHS
$MODEL_DIR/mprcontents"
commit_model_first() {
  if [ "$SP_OPEN" = 1 ]; then
    result_line refused no skipped 1
    echo "✗ --commit-first refused: Studio Pro holds $NAME (PID $SP_PID). Its in-memory model is not"
    echo "  what is on disk, so a commit now would record a state nobody is looking at."
    echo "  → Save and close the project in Studio Pro, then re-run. Nothing was committed or executed."
    log_build "🚫 blocked" "--commit-first refused: Studio Pro holds the model" lock-studio-pro
    return 1
  fi
  echo "→ --commit-first: committing ONLY these model paths (nothing else is staged or committed):"
  echo ""
  echo "$MPR_DIRTY" | sed 's/^/    /'
  echo ""
  set -f; _IFS="$IFS"; IFS='
'
  # shellcheck disable=SC2086
  _other=$(( $(git diff --cached --name-only 2>/dev/null | grep -c . || true) - $(git diff --cached --name-only -- $MODEL_PATHS 2>/dev/null | grep -c . || true) ))
  [ "$_other" -gt 0 ] && echo "  ($_other other staged path(s) stay staged and are NOT part of this commit.)"
  if ! git add -- $MODEL_PATHS; then
    IFS="$_IFS"; set +f
    result_line refused no skipped 1
    echo "✗ --commit-first: git add of the model paths failed — nothing was committed or executed."
    log_build "🚫 blocked" "--commit-first: git add failed" commit-first
    return 1
  fi
  if ! _cout="$(git commit -q -m "model: commit pending model changes before exec.sh $LOG_NAME" \
        -m "Committed by bin/exec.sh --commit-first so the pre-exec snapshot covers them. Model paths only." \
        -- $MODEL_PATHS 2>&1)"; then
    IFS="$_IFS"; set +f
    printf '%s\n' "$_cout" | sed 's/^/    /'
    result_line refused no skipped 1
    echo "✗ --commit-first: git commit was refused — nothing was executed. The model paths are left staged."
    echo "  If the model-stamp hook refused it (no verification stamp), the order is:"
    echo "    1. ./bin/verify-model.sh              (one mxbuild; stamps a clean model)"
    echo "    2. ./bin/exec.sh --commit-first $SCRIPT   (commits the model paths, then runs the script)"
    log_build "🚫 blocked" "--commit-first: git commit refused" commit-first
    return 1
  fi
  IFS="$_IFS"; set +f
  echo "  ✓ committed $(git rev-parse --short HEAD 2>/dev/null) — model paths only"
  return 0
}
MPR_DIRTY=$(git status --porcelain "$MPR" "$MODEL_DIR/mprcontents" 2>/dev/null | grep -v "^$" || true)
if [ -n "$MPR_DIRTY" ] && [ "$COMMIT_FIRST" = 1 ]; then
  commit_model_first || exit 1
  MPR_DIRTY=$(git status --porcelain "$MPR" "$MODEL_DIR/mprcontents" 2>/dev/null | grep -v "^$" || true)
fi
if [ -n "$MPR_DIRTY" ]; then
  [ "$FORCE" = "1" ] || result_line refused no skipped 1
  echo "✗ Uncommitted model changes — refusing exec to prevent snapshot regression."
  echo ""
  echo "$MPR_DIRTY" | sed 's/^/    /'
  echo ""
  echo "  → git add $MPR $MODEL_DIR/mprcontents && git commit -m 'Commit model changes before exec'"
  echo "  → or let exec.sh make exactly that commit, model files only: ./bin/exec.sh --commit-first $SCRIPT"
  echo "  First run on a model nobody has verified (the commit hook refuses it without a verification stamp), the order is:"
  echo "    1. ./bin/verify-model.sh              (one mxbuild; stamps a clean model)"
  echo "    2. ./bin/exec.sh --commit-first $SCRIPT   (commits the model paths, then runs the script)"
  echo "  Override (accepts silent-loss risk): FORCE_EXEC=1 ./bin/exec.sh $SCRIPT"
  if [ "$FORCE" != "1" ]; then
    # A refusal here is otherwise invisible in docs/BUILD-LOG.md — nothing runs
    # after this exit, so the row has to be written before it, same shape as
    # every other blocked-exec row this script writes.
    log_build "🚫 blocked" "uncommitted model changes — refusing exec to prevent snapshot regression" uncommitted-model
    exit 1
  fi
  echo "  (FORCE_EXEC set — proceeding despite uncommitted changes)"
fi

# 5. Module brief advisory (WARNS, never blocks).
#
# WHY THE BRIEF. It is the mdl-agent's single per-module input: the access-table slice,
# screens-per-role, field-level validation rules, edge cases, and the wireframe->page map.
# Nothing else in the project carries them. Without it the agent synthesises them from
# training data, and every access-rights / wrong-binding / invented-validation incident
# traces back to that. Real incident (a customer training round, 2026-08-25): 12 domain
# scripts and 13 feature scripts executed against a module whose architecture/modules/<M>/
# held only definition.md.
#
# WHY THIS ONLY WARNS. The brief is a build-plan artifact — "write the module brief" is a
# numbered row at the head of each phase (brd-to-build-plan.md Step 5). That is where the
# ordering guarantee belongs, because that is the document every build follows. exec.sh is
# not the pipeline's gatekeeper and must not become one: the toolkit is deliberately usable
# a la carte, and refusing a write is the wrong answer to "this project chose not to run the
# pipeline". A hard block here would also have needed FORCE_EXEC on every legitimate
# non-pipeline write, and a guard routinely overridden teaches people to override guards.
#
# So: no architecture/build-plan.md means the project never opted in, and this block says
# nothing at all. With a build plan, a missing brief means a row was skipped — worth saying
# once, out loud, and then getting out of the way.
#
# Satisfied by EITHER form, because single-module projects merge the brief into the plan
# rather than maintaining two documents that overlap ~70%:
#   a) architecture/modules/<Module>/module-brief.md
#   b) a "## Module brief - <Module>" heading in architecture/build-plan.md
#
# Platform and marketplace modules are skipped - this project does not author their briefs.
brief_missing=""; cr_unbriefed=""
if [ "$PATCH_MODE" != "1" ] && [ -f "$SCRIPT" ] && [ -f "$PROJECT_ROOT/architecture/build-plan.md" ]; then
  # Comments FIRST, before any pattern match. A `-- ... CREATE MODULE errors if ...` line in a
  # real workshop script otherwise yielded a module named "errors" and would have demanded a
  # brief for it forever. A guard that cries wolf gets switched off — same reasoning as
  # bin/check-portability.sh's "NOT on the denylist" note. POSIX awk, no python/perl: Git Bash
  # on Windows has to run this too.
  # Assigned single-quoted, invoked double-quoted: bash does not re-expand the *result* of a
  # variable expansion, so awk's $0 survives. The alternative (inlining the program in quotes)
  # was tried and mangled it — $0 expanded to the shell script's own name.
  awk_strip_comments='
    {
      s = $0; out = ""; i = 1
      while (i <= length(s)) {
        c = substr(s, i, 2)
        if (!inblk && c == "/*") { inblk = 1; i += 2; continue }
        if (inblk  && c == "*/") { inblk = 0; i += 2; continue }
        if (!inblk && c == "--") { break }
        if (!inblk) out = out substr(s, i, 1)
        i++
      }
      print out
    }'
  script_body=$(awk "$awk_strip_comments" "$SCRIPT" 2>/dev/null)

  # Modules written to by this script: the qualified name on a create/alter/drop target.
  script_modules=$(printf '%s\n' "$script_body" \
    | grep -oiE '(create|alter|drop)[[:space:]]+(or[[:space:]]+modify[[:space:]]+)?(persistent[[:space:]]+|non-persistent[[:space:]]+)?[a-z_ ]*[[:space:]]"?([A-Za-z_][A-Za-z0-9_]*)"?\.' \
    | grep -oE '"?[A-Za-z_][A-Za-z0-9_]*"?\.$' | tr -d '".' | sort -u)
  # DELIBERATELY NOT `CREATE MODULE <X>` on its own. Creating an empty module is scaffolding; the
  # brief describes what goes *inside* one, so demanding it before the module exists is backwards.
  # It also keeps tests/wave2/test-bug07-08.sh working — its fixture project execs
  # `CREATE MODULE "Nope";` with no architecture/ at all, and would otherwise fail every case.
  #
  # Everything else about a module DOES need the brief first, including `create or modify module
  # role <M>.<Role>` — module roles are the subject of the brief's access table, so authoring them
  # unspecified is the exact gap this guard exists to close. Replaying that round's real day
  # 1 (28 scripts, empty architecture/) the first refusal lands on script 1, at the module-role
  # line in 01-app-scaffold.mdl. That is the intended blast radius: the brief is row 0, so nothing
  # numbered after it may run first.

  for m in $(echo "$script_modules" | grep -v '^$' | sort -u); do
    case "$m" in
      System|Administration|Atlas_Core|Atlas_Web_Content|Atlas_UI_Resources|MxModelReflection      |CommunityCommons|Encryption|NanoflowCommons|WebActions|DeepLink|MxTest) continue ;;
    esac
    if [ -f "$PROJECT_ROOT/architecture/modules/$m/module-brief.md" ]; then
      # CR advisory: a CR that touches this module should have a CR-tagged Build steps row.
      if [ -n "$CR_ID" ] && ! grep -qE "$CR_ID([^0-9]|\$)" "$PROJECT_ROOT/architecture/modules/$m/module-brief.md" 2>/dev/null; then
        cr_unbriefed="$cr_unbriefed $m"
      fi
      continue
    fi
    if grep -qiE "^#+[[:space:]]*Module brief[[:space:]]*(—|-|:)[[:space:]]*$m[[:space:]]*$" \
      "$PROJECT_ROOT/architecture/build-plan.md" 2>/dev/null; then
      if [ -n "$CR_ID" ]; then
        # Merged form: look only inside that module's own section (to the next "## " heading).
        # LC_ALL=C: macOS awk exits 2 ("towc: multibyte conversion failure") on an em dash heading
        # under a UTF-8 locale. Exit 1 = id not found (warn); any other code is a real awk error and
        # its stderr stays visible. Every occurrence on a line is checked, not just the first.
        _awk_rc=0
        LC_ALL=C awk -v m="$m" -v cr="$CR_ID" '
          /^#+[ \t]*[Mm]odule [Bb]rief/ { inb = 0; t = $0; sub(/^#+[ \t]*[Mm]odule [Bb]rief/, "", t); while (t != "" && substr(t, 1, 1) !~ /[A-Za-z0-9_]/) t = substr(t, 2); sub(/[ \t]+$/, "", t); if (tolower(t) == tolower(m)) inb = 1; next }
          /^## / { inb = 0 }
          inb { r = $0; while ((i = index(r, cr)) > 0) { c = substr(r, i + length(cr), 1); if (c !~ /[0-9]/) { found = 1; break }; r = substr(r, i + length(cr)) } }
          END { exit found ? 0 : 1 }' "$PROJECT_ROOT/architecture/build-plan.md" || _awk_rc=$?
        [ "$_awk_rc" -eq 0 ] || cr_unbriefed="$cr_unbriefed $m"
      fi
      continue
    fi
    brief_missing="$brief_missing $m"
  done
fi
if [ -n "$cr_unbriefed" ]; then
  for m in $cr_unbriefed; do
    echo "⚠ WARN: the brief of $m does not mention $CR_ID. Add a $CR_ID tagged Build steps row to it"
    echo "    (skills/change-intake-detail.md Step 4), so the change is specified and stays visible. Proceeding."
  done
  echo ""
fi
if [ -n "$brief_missing" ]; then
  echo "⚠ No module brief for:$brief_missing — proceeding, but nothing has specified this module."
  echo ""
  for m in $brief_missing; do
    echo "    $m — expected architecture/modules/$m/module-brief.md"
    echo "         or a '## Module brief - $m' section in architecture/build-plan.md"
  done
  echo ""
  echo "  This project has a build plan, so a row was skipped: the brief is the first row of"
  echo "  this module's phase. It carries the access table, screens-per-role, validation rules,"
  echo "  edge cases, wireframe->page map and test plan — see module-brief.md."
  echo "  → Write it before the next script, or the MDL after this one is guesswork too."
  echo ""
fi

# ── Marketplace install gate (before the first domain-model script) ─────────
# A confirmed Stage 3 "Buy" (architecture/fit-gap.md) is installed at brd-to-build-plan.md Step 0,
# before any domain-model script, so MDL can reference the module and `mxcli check --references`
# can validate it. Confirmed Buys too often never got installed; the toolkit's
# bin/lib/marketplace-check.sh compares the fit-gap with SHOW MODULES / widgets/<Name>.mpk.
# Here only its FAIL refuses, and only for a script that defines domain model (entity,
# association, enumeration) in a project with a build plan — the same opt-in as the brief
# advisory. PENDING (no mxcli, an unresolved row) is one note, never a refusal.
# Never blocked (guard rule 7): `mxcli marketplace install` does not go through exec.sh, and
# neither does `gate-check.sh --waive marketplace/<Name>`; --patch is never checked.
# Cost: awk over fit-gap.md on every such script; SHOW MODULES only while a confirmed Buy is
# not yet known to be installed. A PASS for the same confirmed list and waiver lines (written by this check
# whichever caller ran it — gate-check's full run or build-ready, or this) is remembered in
# .claude/loop/marketplace-ok.txt, so a passing project pays one read, not one per exec.
# Override, with a reason that lands in the BUILD-LOG row: MXTK_MKT_OVERRIDE="<why>".
MKT_NOTE=""
_MKT_LIB=""
for _s in "${MXTK_ROOT:-}/bin/lib/marketplace-check.sh" "$_TKR/bin/lib/marketplace-check.sh"; do
  [ -f "$_s" ] && { _MKT_LIB="$_s"; break; }
done
if [ "$PATCH_MODE" != "1" ] && [ -f "$SCRIPT" ] && [ -n "$_MKT_LIB" ] \
   && [ -f "$PROJECT_ROOT/architecture/build-plan.md" ] && [ -s "$PROJECT_ROOT/architecture/fit-gap.md" ] \
   && printf '%s\n' "${script_body:-}" | grep -qiE '(create|alter)[[:space:]]+(or[[:space:]]+(modify|replace)[[:space:]]+)?((non-)?persistent[[:space:]]+)?(entity|association|enumeration)[[:space:]]'; then
  _mkt_out="$( . "$_MKT_LIB" >/dev/null 2>&1 || exit 0
               _c="$(mxtk_mkt_buys "$PROJECT_ROOT/architecture/fit-gap.md" | awk -F'\t' '$1=="confirmed"{print tolower($2)}' | sort -u | tr '\n' ' ')"
               [ -n "$_c" ] || exit 0
               _ok="$PROJECT_ROOT/.claude/loop/marketplace-ok.txt"
               [ -f "$_ok" ] && [ "$(cat "$_ok" 2>/dev/null)" = "$(mxtk_mkt_cache_key "$PROJECT_ROOT/PROJECT.md" "$_c")" ] && exit 0
               mxtk_mkt_report "$PROJECT_ROOT" "$PROJECT_ROOT/PROJECT.md" "$PROJECT_ROOT/architecture/fit-gap.md" >/dev/null
               printf '%s\t%s\n' "${MXTK_MKT_STATUS:-}" "${MXTK_MKT_NOTE:-}" )"
  _mkt_st="${_mkt_out%%$'\t'*}"; _mkt_nt="${_mkt_out#*$'\t'}"
  case "$_mkt_st" in
    FAIL)
      echo "Marketplace installs: FAIL — $_mkt_nt"
      if [ -z "${MXTK_MKT_OVERRIDE:-}" ]; then
        result_line refused no skipped 1
        echo ""
        echo "✗ Marketplace install gate: refusing this domain-model script. NOTHING was snapshotted or written."
        echo "  A confirmed fit-gap Buy is not in the model. Install it first (brd-to-build-plan.md Step 0),"
        echo "  or record it as deliberately not installed: bin/gate-check.sh --waive marketplace/<Name> --reason \"...\""
        echo "  The PAT the install needs: skills/learned-constants-and-secrets.md § \"Creating a PAT for Marketplace installs\"."
        echo "  Override with a reason: MXTK_MKT_OVERRIDE=\"<why>\" ./bin/exec.sh $SCRIPT"
        log_build "🚫 blocked" "marketplace install gate: $(printf '%s' "$_mkt_nt" | tr '|' '/' | cut -c1-200) — nothing written" marketplace-gate
        exit 1
      fi
      echo "⚠ Marketplace install gate OVERRIDDEN: ${MXTK_MKT_OVERRIDE}" >&2
      MKT_NOTE="marketplace override: $(printf '%s' "$MXTK_MKT_OVERRIDE" | tr '|' '/')" ;;
    PENDING)
      echo "⚠ Marketplace installs: PENDING — $_mkt_nt" >&2 ;;
  esac
fi

# (The exec lock is taken in guard 2 above, with its EXIT trap, so it covers the commit-first
# step and every refusal in between.)
# ─────────────────────────────────────────────────────────────────────────────

# ── Stale gate artefact ──────────────────────────────────────────────────────
# last-mxbuild-errors.json is written only on the failure paths below and was
# never removed, so after one bad run it outlived every clean run that followed
# while iterative-build-loop.md still points readers at it for "full error
# detail". Clear it HERE, at the start, rather than on success: a run killed
# mid-flight (Ctrl-C, crash, SP taking the lock) reaches no success path and
# would otherwise leave the old file looking like a report on the run that died.
# One generation is archived as .prev — the previous failure's detail is often
# still wanted after a re-run.
LAST_ERRS="$PROJECT_ROOT/.mpr-snapshots/last-mxbuild-errors.json"
if [ -f "$LAST_ERRS" ]; then
  mv -f "$LAST_ERRS" "$LAST_ERRS.prev" 2>/dev/null || rm -f "$LAST_ERRS"
fi


# ── Lint ratchet ─────────────────────────────────────────────────────────────
# Added 2026-09-24. mxbuild proves the model compiles; it says nothing about how it
# is built. On a field project a migration microflow shipped with three commits
# inside loops (mxcli lint CONV011) under a "✅ applied · mxbuild clean" row, because
# nothing on this path ever ran lint: the gate-agent listed lint as optional and had
# been spawned 0 times against 21 exec.sh runs, and lint-gate.sh had only ever been
# run by hand to seed its baseline. An instrument that lives in an agent definition
# is a suggestion; one that lives here runs. So lint runs HERE, after a clean
# mxbuild, and its verdict lands in the same BUILD-LOG row as the mxbuild verdict.
#
# Semantics: a rise vs the committed baseline exits 4 (1 under `Lint gate: hard`) but does NOT restore the
# snapshot — lint findings are about shape, not corruption, and the write is
# fixable by a follow-up script; a restore here would teach people to skip it.
# SKIP_LINT=<reason> is the only override and the reason is written into the row.
# A project without bin/lint-gate.sh gets a "lint not installed" cell, never a
# blank one — a blank cell reads as fine, which is the false-green this exists
# to stop. ~13 s measured on a 10k-finding project.
LINT_RC=0; LINT_DETAIL="lint not-run"
run_lint_gate() {
  _noadv=""
  # Nested on purpose: the lint fixtures extract run_lint_gate() alone, so it carries its helper.
  # _lint_scan <lint-gate output file> — ONE awk pass that replaces the ten-odd grep / sed /
  # awk / tr / sort / paste processes this block started per exec (a rose run: ~25 process starts).
  # It prints shell assignments, which are eval'd: _L_RULES ("RULE (+n) " per rose line),
  # _L_BLIND / _L_REVERTED / _L_PROJREV (the rule or file ids named in the !! sections,
  # comma-joined; _L_BLIND sorted and unique), _L_BLIND_STOCK, _L_BLIND_PROJ, _L_PASS, _L_NOBASE
  # (0|1 line flags) and _L_SEC014 (the note lines, each indented four spaces).
  _lint_scan() {
    _L_RULES=""; _L_BLIND=""; _L_REVERTED=""; _L_PROJREV=""; _L_SEC014=""
    _L_BLIND_STOCK=0; _L_BLIND_PROJ=0; _L_PASS=0; _L_NOBASE=0
    [ -f "$1" ] || return 0
    eval "$(awk '
      function q(s) { gsub(/\047/, "\047\\\047\047", s); return "\047" s "\047" }
      function startswith(s, p) { return substr(s, 1, length(p)) == p }
      { line = $0 }
      inA { if (line == "") inA = 0
            else if (match(line, /^ +[A-Z][A-Z0-9-]*[0-9]+:/)) { id = substr(line, RSTART, RLENGTH); gsub(/[ :]/, "", id); nb++; blind[nb] = id } }
      inR { if (line == "") inR = 0
            else if (match(line, /^ +[A-Za-z0-9_.-]+\.star:/)) { id = substr(line, RSTART, RLENGTH); gsub(/[ :]/, "", id); rev = rev (rev == "" ? "" : ",") id } }
      inP { if (line == "") inP = 0
            else if (match(line, /^ +[A-Za-z0-9_.-]+\.star:/)) { id = substr(line, RSTART, RLENGTH); gsub(/[ :]/, "", id); prj = prj (prj == "" ? "" : ",") id } }
      startswith(line, "!! A RULE COULD NOT READ") { inA = 1 }
      startswith(line, "!! LINT RULES REVERTED TO STOCK") { inR = 1 }
      startswith(line, "!! PROJECT-EDITED LINT RULE") { inP = 1 }
      startswith(line, "BLIND \342\200\224 lint rules reverted to stock") { bs = 1 }
      startswith(line, "BLIND \342\200\224 reverted: a project-edited") || startswith(line, "BLIND \342\200\224 a lint rule changed since the baseline") { bp = 1 }
      startswith(line, "PASS") { ps = 1 }
      startswith(line, "note: SEC014") { sec = sec "    " line "\n" }
      index(line, "no baseline yet") { nobase = 1 }
      line ~ /^ +[A-Z][A-Z0-9-]*[0-9]+ +[a-z]+ +[0-9]+ -> [0-9]+ +\(\+[0-9]+\)/ { rules = rules $1 " " $6 " " }
      END {
        # sort -u : insertion sort, then drop repeats
        for (i = 2; i <= nb; i++) { v = blind[i]; j = i - 1; while (j >= 1 && blind[j] > v) { blind[j + 1] = blind[j]; j-- } blind[j + 1] = v }
        for (i = 1; i <= nb; i++) if (i == 1 || blind[i] != blind[i - 1]) bl = bl (bl == "" ? "" : ",") blind[i]
        print "_L_RULES=" q(rules); print "_L_BLIND=" q(bl); print "_L_REVERTED=" q(rev); print "_L_PROJREV=" q(prj)
        print "_L_SEC014=" q(sec); print "_L_BLIND_STOCK=" (bs + 0); print "_L_BLIND_PROJ=" (bp + 0)
        print "_L_PASS=" (ps + 0); print "_L_NOBASE=" (nobase + 0)
      }' "$1")"
  }
  if [ -n "${SKIP_LINT:-}" ]; then
    LINT_DETAIL="lint SKIPPED (SKIP_LINT=$SKIP_LINT)"
    LINT_NEW=skipped
    echo "  ⚠ lint ratchet skipped: SKIP_LINT=$SKIP_LINT"; return
  fi
  if [ ! -x "$PROJECT_ROOT/bin/lint-gate.sh" ]; then
    LINT_RC=2; LINT_NEW=skipped; LINT_DETAIL="lint not installed (bin/lint-gate.sh missing — sync-project.sh installs it)"
    echo "  ⚠ $LINT_DETAIL"; return
  fi
  echo "→ Running lint ratchet (bin/lint-gate.sh, read-only)..."
  _lo=$(mktemp /tmp/lint-gate-out.XXXXXX)
  # exec.sh runs under set -e: a bare failing command here aborts the script with no BUILD-LOG
  # row at all (measured on the first wired run in a real project, 2026-09-24). Capture explicitly.
  LINT_RC=0
  bash "$PROJECT_ROOT/bin/lint-gate.sh" >"$_lo" 2>&1 || LINT_RC=$?
  # Self-heal a re-seed (#461). mxcli's SessionStart hook runs `mxcli init --sync-skills`, which
  # rewrites its bundled lint rules from the binary on every compaction and subagent start, with
  # no opt-out; the toolkit's fixed rules revert to stock and lint-gate reports BLIND. Failing
  # blind there only sent the user to sync-project.sh. The installer's own classification decides
  # what is safe (stock or receipt-matching copies are restored; a hand edit is never lost),
  # so run it, then lint once more. A rule it will not restore stays BLIND, as before.
  _restored=""
  _lint_scan "$_lo"
  if [ "$LINT_RC" -eq 1 ] && [ "${MXTK_NO_LINT_RESTORE:-}" != "1" ] \
     && [ "$_L_BLIND_STOCK" = 1 ]; then
    _tk=""
    type find_toolkit_root >/dev/null 2>&1 && _tk="$(find_toolkit_root 2>/dev/null || true)"
    if [ -n "$_tk" ] && [ -f "$_tk/bin/lib/install-lint-rules.sh" ]; then
      _restored="$_L_REVERTED"
      echo "  ↻ lint rules reverted to stock (mxcli's session-start refresh?): restoring the toolkit versions from $_tk"
      # Capture to a file first: piping the installer into head can stop it after 12 lines of output.
      _io="$(mktemp)"
      ( . "$_tk/bin/lib/install-lint-rules.sh"; mxtk_install_lint_rules "$_tk" "$PROJECT_ROOT" 0 "" ) >"$_io" 2>&1 || true
      head -12 "$_io" | sed 's/^/    /'
      rm -f "$_io"
      LINT_RC=0
      bash "$PROJECT_ROOT/bin/lint-gate.sh" >"$_lo" 2>&1 || LINT_RC=$?
      _lint_scan "$_lo"
    fi
  fi
  # lint-gate's non-blocking SEC014 note (#312: rule installed, decision not made) is otherwise
  # visible only on a failing run, because the capture above is shown only then. Always echo it.
  [ -z "$_L_SEC014" ] || printf '%s' "$_L_SEC014"
  case "$LINT_RC" in
    0) LINT_NEW=0 ;;   # a rise sets the real count in its own branch below
    2|3) LINT_NEW=blind ;;   # could not run / not measured; a blind rise (LINT_RC 1 -> 3) is set below
  esac
  case "$LINT_RC" in
    0) LINT_DETAIL="lint unchanged vs baseline"; echo "  ✓ lint: no rule rose vs baseline" ;;
    1) # Rule ids are matched as [A-Z][A-Z0-9-]*[0-9]+, not [A-Z]+[0-9]+: mxcli's built-in
       # rules include hyphenated ids (MDL-FLOW01), and the old pattern dropped them from every
       # row — three field apps logged 475 ROSE rows and not one named MDL-FLOW01 (2026-10-12).
       _rules="$_L_RULES"; _blind="$_L_BLIND"; _reverted="$_L_REVERTED"
       if [ "$_L_BLIND_STOCK" = 1 ]; then
         # `mxcli init` re-seeded the toolkit rules (#264): lint-gate did not lint. Logging this
         # as a rise blamed the next script for CONV010 26 -> 169 on flows it never touched.
         LINT_RC=3; LINT_NEW=blind
         LINT_DETAIL="lint BLIND: rules reverted to stock (${_reverted:-see output}) — run sync-project.sh; delta not attributable"
         echo "  ✗ lint: toolkit rules reverted to stock (${_reverted:-see output}) — not linted, not a rise"
         sed -n '/^!! LINT RULES REVERTED TO STOCK/,/^BLIND/p' "$_lo" | head -16 | sed 's/^/    /'
       elif [ "$_L_BLIND_PROJ" = 1 ]; then
         # A rule the project edited moved since the baseline (#524): mxcli's session-start
         # refresh re-seeded stock over it, or someone changed it. Not linted, not a rise.
         _projrev="$_L_PROJREV"
         LINT_RC=3; LINT_NEW=blind
         LINT_DETAIL="lint BLIND: project-edited rule(s) changed since the baseline (${_projrev:-see output}) — git checkout, or re-baseline; delta not attributable"
         echo "  ✗ lint: project-edited lint rule(s) changed since the baseline (${_projrev:-see output}) — not linted, not a rise"
         sed -n '/^!! PROJECT-EDITED LINT RULE/,/^BLIND/p' "$_lo" | head -16 | sed 's/^/    /'
       elif [ -z "$_rules" ] && [ "$_L_PASS" = 1 ]; then
         # lint-gate exits 1 for PASS-BLIND too. Logging that as "ROSE: see output" made a rule
         # that inspected nothing look like a rise with no rule named — 20 such rows in two
         # field apps whose toolkit CONV020 (now MXTK-UX003) shipped unconfigured (#229). It is an instrument fault.
         LINT_RC=3; LINT_NEW=blind
         LINT_DETAIL="lint BLIND: ${_blind:-a rule} inspected nothing (instrument fault, not a rise)"
         echo "  ✗ lint: nothing rose, but ${_blind:-a rule} could not read the model — a clean count means nothing"
         sed -n '/^!! A RULE COULD NOT READ/,/^$/p' "$_lo" | head -12 | sed 's/^/    /'
         echo "    Configure or fix the rule (see the message above); do not re-baseline over it."
       else
         # New THIS script (run 3, 2026-10-27). The baseline cannot be refreshed unattended, so
         # "rose vs baseline" stays true for every later exec once one script adds a finding:
         # run 2 arm C logged ROSE on 123 of 147 rows and printed ~60 lines each time, and the 6
         # real SEC010 findings in it went unread. Compare with the previous exec's findings
         # (.claude/loop/lint-prev-exec.json); only what this script added is printed and counts.
         IFS= read -r -d '' _thispy <<'PY' || true
import json, os, sys
d = sys.argv[1]
def load(n):
    try: return {(r, f) for r, fs in (json.load(open(os.path.join(d, n))).get("new_findings") or {}).items() for f in fs}
    except (OSError, ValueError): return set()
# Unreadable lint-last.json, or one without a new_findings object: nothing to itemise, so print
# nothing and let the shell keep the rise as lint-gate returned it (never downgrade to "0 new").
try:
    if not isinstance(json.load(open(os.path.join(d, "lint-last.json"))).get("new_findings"), dict): sys.exit(0)
except (OSError, ValueError, AttributeError): sys.exit(0)
cur = load("lint-last.json")
added = cur - load("lint-prev-exec.json")
# Carried: reported before, still in lint-last (so neither fixed nor accepted into the baseline).
# Without it a finding an agent ignored once read "0 new" on every later exec (PR #581 review).
carried = (load("lint-unacked.json") & cur) - added
new = sorted(added | carried)
# Rise reported but nothing itemised and no previous exec to explain it: not provably old debt.
if not new and not os.path.exists(os.path.join(d, "lint-prev-exec.json")): sys.exit(0)
try:
    by_r = {}
    for r, f in new: by_r.setdefault(r, []).append(f)
    json.dump({"new_findings": by_r}, open(os.path.join(d, "lint-unacked.json"), "w"))
except OSError:
    pass
by = {}
for r, _ in new: by[r] = by.get(r, 0) + 1
print(len(new), len(carried), " ".join(f"{r}:{n}" for r, n in sorted(by.items())))
for r, f in new[:10]: print(f"    {r}  {f[:180]}" + ("   (carried: still unfixed)" if (r, f) in carried else ""))
if len(new) > 10: print(f"    … {len(new) - 10} more in .claude/loop/lint-last.json")
PY
         _thispyexe="${PY:-${MXTK_PY_MEMO:-$(resolve_py 2>/dev/null || true)}}"
         _thisnew=$([ -n "$_thispyexe" ] && "$_thispyexe" -c "$_thispy" "$PROJECT_ROOT/.claude/loop")
         _first="${_thisnew%%$'\n'*}"; _thisn="${_first%% *}"; _rest="${_first#* }"; _thisc="${_rest%% *}"
         if [ -z "$_thisnew" ]; then
           LINT_NEW=unknown
           _noadv=1   # undiffed rise: keep prev-exec as is, or the next exec reads these as old debt
           # No Python, or the diff failed: never read that as "0 new". Report the rise vs baseline.
           LINT_DETAIL="lint rose: ${_rules:-see output} (per-script diff unavailable)"
           echo "  ✗ lint: rule(s) rose vs baseline — ${_rules:-see below} (per-script diff unavailable)"
           sed -n '/^FAIL/,$p' "$_lo" | head -60 | sed 's/^/    /'
         elif [ "${_thisn:-0}" = 0 ]; then
           LINT_RC=0
           LINT_NEW=0
           LINT_DETAIL="lint: 0 new this script (baseline debt: ${_rules:-see lint-last.json})"
           echo "  ✓ lint: this script added no finding (older debt vs baseline unchanged)"
         else
         # "lint rose" stays the wording, as before this change (metrics and readers key on it).
         LINT_NEW="$_thisn"
         LINT_DETAIL="lint rose: +${_thisn} new or unfixed (${_thisc:-0} carried from earlier execs): ${_rest#* }"
         echo "  ✗ lint: ${_thisn} finding(s) new this script or still unfixed from an earlier one — read each one:"
         case "$_thisnew" in *$'\n'*) printf '%s\n' "${_thisnew#*$'\n'}" ;; esac
         echo "    Fix the script and re-run. Accepting the debt is the user's call: THE USER runs"
         echo "    bin/lint-gate.sh --update-baseline --reason \"<why>\" in their own terminal and types"
         echo "    \`loosen\` (#348). The acceptance is logged to .claude/lint-acceptances.tsv."
         fi
       fi ;;
    2) if [ "$_L_NOBASE" = 1 ]; then
         LINT_DETAIL="lint not measured: no lint baseline yet (bin/lint-gate.sh --update-baseline)"
         echo "  ⚠ lint: no baseline yet, so nothing to compare against. Take it once, after the scaffold:"
         echo "    bin/lint-gate.sh --update-baseline"
       else
         LINT_DETAIL="lint could not run (lint-gate exit $LINT_RC)"; echo "  ⚠ $LINT_DETAIL"
         tail -5 "$_lo" | sed 's/^/    /'
       fi ;;
    *) LINT_DETAIL="lint could not run (lint-gate exit $LINT_RC)"; echo "  ⚠ $LINT_DETAIL"
       tail -5 "$_lo" | sed 's/^/    /' ;;
  esac
  # Said in the row either way: a restored run is lint on the toolkit's rules, and the reader
  # should know the files changed under them.
  [ -n "$_restored" ] && [ "$LINT_RC" -ne 3 ] && LINT_DETAIL="$LINT_DETAIL; toolkit lint rules auto-restored after a stock re-seed (${_restored})"
  rm -f "$_lo"
  # The next exec compares against what lint saw now.
  case "$LINT_RC" in 0|1) [ -n "${_noadv:-}" ] || cp "$PROJECT_ROOT/.claude/loop/lint-last.json" "$PROJECT_ROOT/.claude/loop/lint-prev-exec.json" 2>/dev/null || true ;; esac
}
# One place decides the applied-row wording, so both mxbuild-clean branches agree.
log_applied() {  # $1 = mxbuild detail
  run_lint_gate
  step_done lint
  LINT_RC_FOR_LEDGER="$LINT_RC"
  take_score
  if [ "$SCORED" = 1 ]; then step_done score; fi
  if [ "$LINT_RC" -eq 1 ]; then
    log_build "⚠️ applied, LINT ROSE" "$1; $LINT_DETAIL"
  elif [ "$LINT_RC" -eq 3 ]; then
    log_build "⚠️ applied, LINT BLIND" "$1; $LINT_DETAIL"
  else
    log_build "✅ applied" "$1; $LINT_DETAIL"
  fi
}

# ── Pre-exec syntax gate ─────────────────────────────────────────────────────
# `mxcli check --references` is the ONLY gate that can reject a bad script
# before it mutates the .mpr. Every gate after this one recovers by snapshot
# restore. It was mandated in prose (CLAUDE.md, learned-mdl-preflight.md) and
# enforced nowhere — the pipeline went snapshot → exec → mxbuild. Costs ~2s on
# a passing build. SKIP_CHECK=1 for the rare script mxcli's parser rejects but
# the model accepts (log why, in the script).
PMXCLI="$(find_project_mxcli 2>/dev/null || true)"
step_done guards
# The refusal reason for the 🚫 row, from the output the one check run already printed (#445: a
# field BUILD-LOG kept 3 refusals as bare "mxcli check failed pre-exec", the rule id lost).
# Shapes are real mxcli v0.26.0 captures (tests/wave2/fixtures/exec-check-refusal/): an error
# violation is "✗ <message> [RULE]" after any warnings, in ANSI colour even when piped; a parse
# failure is "- line N:M ..." under "Syntax errors found:". Rule id first, so truncation keeps it.
# v0.32 reference errors take two lines under "Reference errors:", a header ending in ":" and the
# cause as "  - ..." (fixtures/exec-check-refusal/reference-v0.32.0.out); both go in the row,
# because the header alone ("microflow 'X' has reference errors:") names no cause.
check_refusal_reason() {  # $1 = captured check output
  _esc="$(printf '\033')"
  tr -d '\r' < "$1" 2>/dev/null | sed "s/${_esc}\[[0-9;]*m//g" | awk '
    /^(Syntax|Reference) errors( found)?:$/ { hdr = 1; next }
    hd == 1 { hd = 2; if ($0 ~ /^ *- /) { d = $0; sub(/^ *- */, "", d); h = h " " d } }
    hdr && h == "" && NF { h = $0; if (h ~ /:$/) hd = 1 }
    e == "" && /^ *✗ / && !/ found$/ { e = $0 }
    f == "" && /[Ee]rror/ && !/^WARNING: / { f = $0 }
    END { r = (e != "") ? e : ((h != "") ? h : f); print r }' \
  | sed -e 's/^ *✗ *//' -e 's/^ *- //' -e 's/^ *//' -e 's/[[:space:]][[:space:]]*/ /g' -e 's/ *$//' \
        -e 's/^\(.*\) \[\([A-Z][A-Z0-9-]*[0-9]\)\]$/\2: \1/' -e 's/|/\\|/g' \
  | LC_ALL=C awk -v c80="$(printf '\200')" -v c0="$(printf '\300')" -v e0="$(printf '\340')" \
      -v f0="$(printf '\360')" -v f8="$(printf '\370')" '{ s = $0; if (length(s) > 160) {
      # Cut at byte 160 on a UTF-8 boundary: count the trailing continuation bytes, then keep the
      # character they belong to only if its lead byte says it is complete.
      s = substr(s, 1, 160); n = length(s); k = 0
      while (k < n && (c = substr(s, n - k, 1)) >= c80 && c < c0) k++
      l = (k < n) ? substr(s, n - k, 1) : ""
      need = (l >= f0 && l < f8) ? 3 : (l >= e0 && l < f0) ? 2 : (l >= c0 && l < e0) ? 1 : -1
      if (need == k) {} else if (need > 0) s = substr(s, 1, n - k - 1); else s = substr(s, 1, n - k)
      s = s "..." }; print s }'
}
if [ "$PATCH_MODE" = "1" ]; then
  echo "→ --patch: no pre-exec mxcli check (not MDL). The mxbuild gate below is this write's only check."
elif [ "${SKIP_CHECK:-0}" != "1" ] && [ -n "$PMXCLI" ]; then
  echo "→ Pre-exec check: mxcli check (grammar + references)..."
  _co="$(mktemp "${TMPDIR:-/tmp}/exec-check.XXXXXX")"
  "$PMXCLI" check "$SCRIPT" -p "$MPR" --references 2>&1 | tee "$_co"; _crc=${PIPESTATUS[0]}
  if [ "$_crc" -ne 0 ]; then
    _why="$(check_refusal_reason "$_co")"; rm -f "$_co"
    result_line refused no skipped 1
    echo ""
    echo "  ✗ mxcli check failed — refusing to exec. NOTHING was written to the model."
    echo "    Fix the script, or re-run with SKIP_CHECK=1 if you know why the parser is wrong."
    log_build "🚫 blocked" "mxcli check failed pre-exec — nothing written to the model${_why:+; check: $_why}" mxcli-check
    exit 1
  fi
  rm -f "$_co"
  echo "  ✓ check clean"
fi

# ── Restatement warnings (#269; WARN only, never a refusal) ──────────────────
# A whole restatement (`create or modify|replace microflow|nanoflow|page|snippet`) is valid MDL
# whatever it replaces, so check, mxbuild and lint stay green while it reverts newer work. Three
# field apps had 99/579, 130/357 and 38/159 documents created by more than one mdlsource/ script;
# re-running an older one reverts the newer. script-owners.sh check: REVERT/UNCHECKED rows print
# as WARN lines and land in the BUILD-LOG detail; NOTE rows (a new owner without a supersedes
# header, first run only) print as one NOTE line and stay out of the log. The exec goes on and the
# exit code is whatever the rest of the chain decides. MXTK_RESTATE_GUARD=off skips it. Cost
# without a co-owner: one grep over mdlsource/ for the restated names, no mxcli call.
if [ "$PATCH_MODE" != "1" ] && [ "${MXTK_RESTATE_GUARD:-}" != "off" ] && [ -f "$SCRIPT" ] \
   && [ -f "$_XD/script-owners.sh" ]; then
  _so_out="$(PROJECT_ROOT="$PROJECT_ROOT" bash "$_XD/script-owners.sh" check "$SCRIPT" "$PROJECT_ROOT" 2>/dev/null || true)"
  _so_warn=""; _so_note=""
  if [ -n "$_so_out" ]; then   # the common case is no output at all: no two grep pipelines to say so
    _so_warn="$(printf '%s\n' "$_so_out" | grep -E '^(REVERT|UNCHECKED)	' || true)"
    _so_note="$(printf '%s\n' "$_so_out" | grep '^NOTE	' || true)"
  fi
  if [ -n "$_so_note" ]; then
    echo "NOTE: new owner of $(printf '%s\n' "$_so_note" | cut -f2 | sed 's/^[A-Z]* //' | LC_ALL=C sort -u | tr '\n' ' ')— older owner(s): $(printf '%s\n' "$_so_note" | cut -f3 | LC_ALL=C sort -u | tr '\n' ' '); add '-- supersedes: <older script>' (STOP 21)"
  fi
  if [ -n "$_so_warn" ]; then
    _so_docs="$(printf '%s\n' "$_so_warn" | cut -f2 | sed 's/^[A-Z]* //' | LC_ALL=C sort -u)"
    _so_n="$(printf '%s\n' "$_so_docs" | grep -c . || true)"
    echo "WARN: restatement: $_so_n document(s) this script restates hold a newer owner's live work:"
    printf '%s\n' "$_so_warn" | awk -F'\t' '{ printf "    %s — %s\n", $2, $4 }'
    echo "  → edit the owning script or use alter (bin/script-owners.sh report; skills/learned-mdl-preflight.md STOP 21)"
    RESTATE_NOTE="WARN reverts: $(printf '%s\n' "$_so_docs" | head -3 | tr '\n' ' ' | sed 's/ $//')"
    if [ "$_so_n" -gt 3 ]; then RESTATE_NOTE="$RESTATE_NOTE +$((_so_n - 3))"; fi
  fi
fi

# ── Stale-draft warning (#261; WARN only, never a refusal) ───────────────────
# A script drafted from a DESCRIBE taken BEFORE an earlier script of the batch ran put four old
# messages back, every gate green. describe-baseline.sh verify compares the script's
# `-- baseline:` header with a fresh DESCRIBE. Opt-in: a script with no header costs one grep and
# no mxcli call. Rows print as WARN lines; DRIFT lands in the BUILD-LOG detail.
if [ "$PATCH_MODE" != "1" ] && [ "${MXTK_RESTATE_GUARD:-}" != "off" ] && [ -f "$SCRIPT" ] \
   && [ -f "$_XD/describe-baseline.sh" ] && grep -qE '^[[:space:]]*--[[:space:]]*baseline:' "$SCRIPT"; then
  _db_rc=0
  _db_out="$(PROJECT_ROOT="$PROJECT_ROOT" bash "$_XD/describe-baseline.sh" verify "$SCRIPT" 2>&1)" || _db_rc=$?
  case "$_db_rc" in
    1)
      echo "WARN: stale draft: '-- baseline:' header no longer matches the model:"
      printf '%s\n' "$_db_out" | grep -v '^SAME' | sed -E 's/^(DRIFT|STALEHEADER|RESTAMP|UNKNOWN)	([^	]*)	/    \2 — /'
      echo "  → DESCRIBE it again, merge the live body into the script, re-stamp: bin/describe-baseline.sh stamp $SCRIPT"
      _db_drift="$(printf '%s\n' "$_db_out" | awk -F'\t' '$1 == "DRIFT" { print $2 }' | head -3 | tr '\n' ' ' | sed 's/ $//')"
      [ -n "$_db_drift" ] && RESTATE_NOTE="${RESTATE_NOTE:+$RESTATE_NOTE; }WARN stale baseline: $_db_drift"
      ;;
    3) echo "WARN: '-- baseline:' header present but DESCRIBE could not run — drift not checked" ;;
  esac
fi

# ── Gate must be able to run ─────────────────────────────────────────────────
# Discovery happens BEFORE the snapshot and the write, because the answer decides whether
# there is a write at all. Until 2026-09-17 a missing mxbuild produced a warning and the
# script was applied anyway, "gate=skipped". Nobody acts on a skip: on one field project every exec.sh
# run in a cloud container skipped, a CE0117 that only mxbuild can see went in, and it
# reached the Team Server. So now: (1) a missing mxbuild is DOWNLOADED, right here, through
# the project's own ./mxcli (the same download doctor --install runs; mxtk_ensure_mxbuild);
# (2) if the gate still cannot run, the write is REFUSED, before anything is touched. Guard
# rules 6/7 hold — the remedy is performed, not blocked, and ALLOW_UNVERIFIED=1 says out
# loud "write anyway"; that write then carries no verification stamp, so the pre-commit
# hook refuses it until ./bin/verify-model.sh has seen it.
# The version is read BEFORE mxtk_ensure_mxbuild so that call (which asks for it three times)
# and every find_mxbuild after it hit the memo instead of starting sqlite3 each time.
_mv="$(mxtk_model_version "$MPR" 2>/dev/null || true)"; [ -n "$_mv" ] && export MXTK_MODEL_VERSION="$_mv"
MXBUILD="$(mxtk_ensure_mxbuild "$MPR" || true)"
# Memo for the rest of this run and every script it starts (#584): find_mxbuild honours
# MXTK_MXBUILD_MEMO, mxtk_model_version honours MXTK_MODEL_VERSION, so neither re-reads the .mpr
# or re-probes the Studio Pro install per call. A run only ever gates one model version.
[ -x "$MXBUILD" ] && export MXTK_MXBUILD_MEMO="$MXBUILD"
# Was: JAVA_HOME=$(/usr/libexec/java_home ...) — a macOS-only binary, so on Windows
# JAVA_HOME came back empty, JAVA_EXE was the literal "/bin/java", the gate guard
# below failed its -x test and the entire mxbuild block was skipped on every run.
# find_java/find_java_exe (project-bin/_common.sh) resolve per platform and prefer
# Studio Pro's own bundled JRE, which is the one paired with this mxbuild.
# The note comes first: once JAVA_HOME is assigned below, find_java_note sees it set and stays silent.
_jnote="$(find_java_note 2>/dev/null || true)"; [ -z "$_jnote" ] || echo "⚠ $_jnote" >&2
JAVA_HOME="$(find_java 2>/dev/null || true)"
JAVA_EXE="$(find_java_exe 2>/dev/null || true)"

# Say WHY the gate will be skipped, at the point we can still name the cause. The
# gate's own "skipped" verdict is honest but arrives without a reason, and a skip
# nobody can explain is a skip nobody acts on — which is how Windows machines ran
# unverified execs for an entire training round.
if [ ! -x "$MXBUILD" ] || [ ! -x "$JAVA_EXE" ]; then
  if [ "${ALLOW_UNVERIFIED:-0}" = "1" ] && [ "$PATCH_MODE" != "1" ]; then
    echo "⚠ ALLOW_UNVERIFIED=1: mxbuild gate will be SKIPPED — this exec will NOT be model-verified." >&2
    [ -x "$MXBUILD" ]  || echo "    mxbuild not found/executable: ${MXBUILD:-<none>}   (set MXBUILD_PATH=)" >&2
    [ -x "$JAVA_EXE" ] || echo "    java not found/executable:    ${JAVA_EXE:-<none>}  (set JAVA_HOME=)" >&2
  else
    result_line refused no skipped 1
    echo "" >&2
    echo "✗ REFUSING to exec: the mxbuild gate cannot run on this machine, so nothing could verify the write." >&2
    [ -x "$MXBUILD" ]  || echo "    mxbuild not found/executable: ${MXBUILD:-<none>}   (MXBUILD_PATH= overrides; bin/doctor.sh --install <project> downloads it)" >&2
    [ -x "$JAVA_EXE" ] || echo "    java not found/executable:    ${JAVA_EXE:-<none>}  (JAVA_HOME= overrides; install a JDK)" >&2
    echo "  NOTHING was written to the model. Fix the gate (bin/doctor.sh --install <project>), then re-run." >&2
    if [ "$PATCH_MODE" = "1" ]; then
      echo "  --patch keeps a write only on a verified gate, so ALLOW_UNVERIFIED does not apply to it." >&2
    else
      echo "  To write anyway, unverified: ALLOW_UNVERIFIED=1 ./bin/exec.sh $SCRIPT  — the commit hook will then" >&2
      echo "  refuse the result until ./bin/verify-model.sh has run the gate over it." >&2
    fi
    log_build "✗ refused" "mxbuild gate cannot run (mxbuild: $([ -x "$MXBUILD" ] && echo ok || echo missing), java: $([ -x "$JAVA_EXE" ] && echo ok || echo missing)); nothing written" mxbuild-missing
    exit 1
  fi
fi

# The snapshot holds the .mpr and mprcontents/ only. A module the script creates gets source folders
# beside the .mpr that the snapshot does not cover: the gate's own `mx check` generates
# themesource/<module>/ (settings.json, web/*, native/*, public/) for every module that lacks one
# (mxcli v0.32 + MxBuild 11.8.0, captured in fixtures/exec-rollback-module-dirs/). After a rollback
# those folders stayed, untracked, for a module the model no longer has. So after a successful restore,
# the folders of the modules THIS RUN created (`Created module: X`: themesource/<x>, javasource/<x>,
# javascriptsource/<X> or <x>, the names mxcli's removeModuleSourceDirs uses) are moved into the
# snapshot (stray-module-dirs/), when they were not there at snapshot time and hold no tracked file.
# "Creates" is read from mxcli's own exec output (script_created_modules), not from the script text.
# Nothing else is touched: another session's or the user's new folder in the same window stays put.
module_dirs() {
  local d
  for d in "$MODEL_DIR"/themesource/*/ "$MODEL_DIR"/javasource/*/ "$MODEL_DIR"/javascriptsource/*/; do
    [ -d "$d" ] && printf '%s\n' "${d%/}"
  done
  return 0
}
# Modules mxcli actually created in this run, from its exec stdout (captured verbatim, mxcli v0.32:
# "Created module: X"; an existing module prints "Module 'X' already exists", `if not exists` on an
# existing one "module X already exists, skipped (if not exists)", a module role "Created module role:
# M.R" — none of those match). Not the script text: `create or modify module Sales` on an existing
# module named a folder the gate regenerates, and the move then claimed the script created it.
# No captured exec output (a --patch run, or no write) = no names = nothing is moved.
script_created_modules() {
  [ -n "${EXEC_OUT:-}" ] && [ -f "$EXEC_OUT" ] || return 0
  tr -d '\r' < "$EXEC_OUT" | sed -n 's/^Created module: \([A-Za-z_][A-Za-z0-9_]*\)$/\1/p' || true
}
move_stray_module_dirs() {
  local m lm d rel dest
  [ -n "${NEWEST_SNAP:-}" ] || return 0
  for m in $(script_created_modules); do
    lm="$(printf '%s' "$m" | tr '[:upper:]' '[:lower:]')"
    for d in "$MODEL_DIR/themesource/$lm" "$MODEL_DIR/javasource/$lm" \
             "$MODEL_DIR/javascriptsource/$m" "$MODEL_DIR/javascriptsource/$lm"; do
      [ -d "$d" ] && [ ! -L "$d" ] || continue
      printf '%s\n' "$MODDIRS_BEFORE" | grep -qxF -- "$d" && continue
      rel="${d#"$PROJECT_ROOT"/}"
      [ -n "$(git -C "$PROJECT_ROOT" ls-files -- "$rel" 2>/dev/null | head -1)" ] && continue
      dest="${NEWEST_SNAP%/}/stray-module-dirs/$rel"
      mkdir -p "$(dirname "$dest")" && mv -- "$d" "$dest" \
        && echo "  → Moved $rel/ (source folder of module $m, which this run created: mxcli printed \"Created module: $m\") to $dest"
    done
  done
}
step_done check
echo "→ Snapshotting model..."
./bin/snapshot-mpr.sh
step_done snapshot
# Module source folders as they stand before the write (see module_dirs / move_stray_module_dirs above).
MODDIRS_BEFORE="$(module_dirs)"
# The snapshot just taken. A --patch run hands it to the script as MXPATCH_BACKUP_DIR, so the
# .bak that bin/mxpatch.py keeps of each unit it rewrites lands beside the snapshot, OUTSIDE
# the model tree, and is pruned with it. Until 2026-10-15 it was <unit>.mxunit.bak inside
# mprcontents/: untracked in the model folder, one `git add mprcontents` from being committed
# (field run, #390).
SNAP_NOW="$(ls -dt "$PROJECT_ROOT/.mpr-snapshots"/[0-9]*/ 2>/dev/null | head -1)"; SNAP_NOW="${SNAP_NOW%/}"
if [ "$PATCH_MODE" = "1" ] && [ -n "$SNAP_NOW" ]; then
  export MXPATCH_BACKUP_DIR="$SNAP_NOW/mxpatch-bak"
fi

# ── Restore (one implementation) ─────────────────────────────────────────────
# Rolls the model back to the snapshot just taken, through restore-mpr.sh. exec.sh used to
# carry an inline copy of it that had only the mprcontents/ (v2) arm, so on a v1 single-file
# model (field project, 152 MB, 2026-09-26) every failed gate printed "Snapshot has no
# mprcontents/ — refusing to restore" and left the broken model in place. Sets RESTORED=1 on
# success; prints the manual recovery line otherwise. Used by the failed gate and by --patch.
RESTORED=0
RESTORE_TRIED=0
restore_snapshot() {
  RESTORE_TRIED=1
  NEWEST_SNAP=$(ls -dt "$PROJECT_ROOT/.mpr-snapshots"/[0-9]*/ 2>/dev/null | head -1)
  RESTORER="$_XD/restore-mpr.sh"
  if [ -z "$NEWEST_SNAP" ] || [ ! -f "$NEWEST_SNAP/$MPR_BASE" ]; then
    echo "  ⚠  No usable snapshot to restore from — the model is left as the script wrote it."
  elif [ ! -f "$RESTORER" ]; then
    echo "  ⚠  bin/restore-mpr.sh is not installed — cannot auto-restore (run sync-project.sh)."
  # The snapshot was taken just before this exec, so script-owners.sh's ledger still matches it:
  # no RESTORE marker (restore-mpr.sh writes one for every other restore).
  elif R_OUT=$(MXTK_RESTORE_SAME_LEDGER=1 bash "$RESTORER" "$NEWEST_SNAP" 2>&1); then
    RESTORED=1
    printf '%s\n' "$R_OUT" | sed 's/^/  → /'
    [ -n "${MODDIRS_BEFORE+x}" ] && move_stray_module_dirs
    echo "  → Auto-restored from: $NEWEST_SNAP"
  else
    printf '%s\n' "$R_OUT" | sed 's/^/     /'
    echo "  ⚠  RESTORE FAILED from $NEWEST_SNAP."
  fi
  if [ "$RESTORED" -ne 1 ]; then
    if [ -d "$MODEL_DIR/mprcontents" ]; then
      echo "     Recover with: git checkout HEAD -- $MPR_BASE mprcontents/   (or ./bin/restore-mpr.sh)"
    else
      echo "     Recover with: git checkout HEAD -- $MPR_BASE   (or ./bin/restore-mpr.sh)"
    fi
  fi
}

# ── JSON reader ──────────────────────────────────────────────────────────────
# The mxbuild gate reads its verdict out of a JSON errors file, so it needs a
# JSON parser. `python3` is not guaranteed: a bare macOS has no /usr/bin/python3
# until the Command Line Tools are installed, and some minimal Linux images ship
# only `python`. Hardcoding `python3` meant that on such a machine all three
# helpers below silently fell back to their "unknown" sentinels, the gate
# reported `unverified` on every run, and the message the user saw blamed the
# errors file — pointing the diagnosis away from the actual cause.
#
# Resolve once, say so loudly if there is nothing to resolve to. Override with
# PYTHON=/path/to/python3.
#
# The probe itself is _common.sh's resolve_py — the non-fatal twin of require_py, which
# would exit 2 here and take the write with it. This script must still apply and snapshot
# your changes on a machine with no interpreter; only the GATE is unavailable, and saying
# that plainly is the whole point of the block below.
#
# resolve_py probes by RUNNING each candidate, never `command -v`: on a Mac without the
# Command Line Tools /usr/bin/python3 is a prompt-only stub, and on Windows `python3` is
# usually the Store alias stub. Both satisfy a presence test and neither runs anything, so
# a presence test would set PY and the warning below would never fire on exactly the
# machines it was written for.
#
# Guarded fallback, not a second implementation: sync-project.sh installs a missing
# _common.sh but REPORTS a locally-modified one rather than overwriting it, so a project
# that hardened its crash net before resolve_py existed would receive this script and die
# on "resolve_py: command not found". Same reason lint-gate.sh carries one.
if ! type resolve_py >/dev/null 2>&1; then
  resolve_py() {
    _c=""
    for _c in "${PYTHON:-}" python3 python py; do  # portability-ok: this IS the interpreter probe
      [ -n "$_c" ] || continue
      case "$(command -v "$_c" 2>/dev/null)" in *[Ww]indows[Aa]pps*) continue ;; esac
      if "$_c" -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
        echo "$_c"; return 0
      fi
    done
    return 1
  }
fi
PY="$(resolve_py || true)"
if [ -z "$PY" ]; then
  echo "  ⚠  No WORKING Python 3 found (tried python3, python, py by running each one)."  # portability-ok: names in a diagnostic
  echo "     The mxbuild gate cannot read its results. Your changes are still written and"
  echo "     snapshotted, but the gate will report 'unverified' on every run: NOTHING is"
  echo "     being verified."
  echo "     Fix: install Python 3 (macOS: xcode-select --install), or set PYTHON=/path/to/python3"  # portability-ok: names in a diagnostic
fi

# The path goes through native_path (_common.sh): on Git Bash the mktemp'd
# /tmp/... spelling is inside a Python -c string, where MSYS does not convert
# it, and a native Windows Python cannot open it. Before this, every helper
# below answered "?" on Windows and a real CE degraded to "unverified" with
# the broken model left in place (field run 2026-09-14, Studio Pro 11.12.4).
err_count() {  # $1=errors json
  [ -n "$PY" ] || { echo "?"; return; }
  "$PY" -c "import json;d=json.load(open('$(native_path "$1")'));print(len([x for x in d.get('problems',[]) if x.get('severity')=='Error']))" 2>/dev/null || echo "?"
}
err_codes() {
  [ -n "$PY" ] || { echo "?"; return; }
  "$PY" -c "import json;d=json.load(open('$(native_path "$1")'));print(','.join(sorted({x.get('errorCode','?') for x in d.get('problems',[]) if x.get('severity')=='Error'})))" 2>/dev/null || echo "?"
}
# err_set <errors.json> — one key per Error problem: a short hash of errorCode + message +
# every location's module / document / element, sorted, duplicates KEPT, joined with "|".
# The key used to be the message text alone. On a real 22-error model (Mendix 11.12.1),
# 20 of the 22 shared two messages ("Could not find widget 'Markdown viewer' …" x15,
# "… 'Events' …" x5), and mxbuild's CE0117 message is always "Error(s) in expression." —
# so while one CE0117 or one missing widget was in the baseline, a script could add any
# number more and the gate kept it.
# Names, not elementId GUIDs: a CREATE OR REPLACE re-mints the GUIDs of a microflow whose
# pre-existing error it leaves in place, and that must still read as pre-existing. A rename
# does read as new, and restores — the safe direction. Hex tokens: no "|" or glob characters,
# whatever the message says. ERRKEY_PY is the one definition of that key: err_set and
# err_report both prepend it, so "new" in the verdict and "NEW" in the report cannot drift.
ERRKEY_PY='import hashlib
def errkey(x):
    locs = sorted("\x1e".join(str(l.get(k) or "") for k in ("module", "document", "element"))
                  for l in (x.get("locations") or []))
    raw = "\x1f".join([x.get("errorCode") or "", x.get("message") or ""] + locs)
    return hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]'
err_set() {
  [ -n "$PY" ] || { echo ""; return; }
  { printf '%s\n' "$ERRKEY_PY"; cat <<'ERRSETPY'; } | "$PY" - "$(native_path "$1")" 2>/dev/null || echo ""
import json, sys
d = json.load(open(sys.argv[1]))
print('|'.join(sorted(errkey(x) for x in d.get('problems', []) if x.get('severity') == 'Error')))
ERRSETPY
}

# err_report count|print <errors.json> — splits the post-exec errors against BASELINE_SET,
# counted the same way is_subset_of counts. Only when the baseline was measured
# (BASE_KNOWN=1); otherwise every error is listed as before, with no new/old split.
#   count → "<new count> <new codes, comma-joined>", or "?" when the baseline is unknown.
#   print → the NEW errors in full (code, message, where, expression detail), then the
#           pre-existing ones as one line per code + message with a count.
# Why (field run, 2026-09-29): a restore on a 22-error model printed "22 error(s) found"
# and all 22 with locations; the one the script added was not marked, and the count was
# the same as before the script ran.
err_report() {
  [ -n "$PY" ] || { [ "$1" = count ] && echo "?"; return; }
  { printf '%s\n' "$ERRKEY_PY"; cat <<'ERRREPPY'; } | "$PY" - "$1" "$(native_path "$2")" "$BASELINE_SET" "${BASE_KNOWN:-0}" 2>/dev/null || { [ "$1" = count ] && echo "?"; }
import json, sys
from collections import Counter
mode, known = sys.argv[1], sys.argv[4] == '1'
d = json.load(open(sys.argv[2]))
left = Counter(k for k in sys.argv[3].split('|') if k)
new, old = [], []
for x in d.get('problems', []):
    if x.get('severity') != 'Error':
        continue
    k = errkey(x)
    if known and left[k] > 0:
        left[k] -= 1
        old.append(x)
    else:
        new.append(x)
if mode == 'count':
    print('%d %s' % (len(new), ','.join(sorted(set(x.get('errorCode') or '?' for x in new)))) if known else '?')
    sys.exit(0)
if known:
    print('   NEW, from this script (%d):' % len(new))
for e in new:
    print('  ', e.get('errorCode', '?'), e.get('message', ''))
    for loc in e.get('locations', []) or []:
        print('      at', loc.get('module', '-'), '/', loc.get('document', '-'), '/', loc.get('element', '-'))
    md = e.get('metadata') or {}
    if md.get('expressionErrors'):
        print('      expression:', md['expressionErrors'])
if old:
    print('   Already there before this script, not why it was undone (%d):' % len(old))
    for (code, msg), n in sorted(Counter((e.get('errorCode', '?'), e.get('message', '')) for e in old).items()):
        print('  ', code, msg, ('x%d' % n) if n > 1 else '')
ERRREPPY
}

# is_subset_of <candidate> <superset> — both are err_set's "|"-joined sorted key lists.
# True (exit 0) when <candidate> is a sub-MULTISET of <superset>: each key in <candidate>
# consumes one occurrence in <superset>, so a baseline holding an error once does not
# excuse the same error twice. An empty <candidate> (0 post-exec errors) is trivially a
# subset. Bash-native, no extra Python call. Word-splitting on IFS='|' and ${var/pat/rep},
# no arrays or `read -a` — bash 3.2 / Git Bash safe.
is_subset_of() {
  _cand="$1"
  [ -z "$_cand" ] && return 0
  _super="|$2|"
  _oldIFS="$IFS"
  IFS='|'
  for _e in $_cand; do
    IFS="$_oldIFS"
    [ -z "$_e" ] && continue
    case "$_super" in
      *"|$_e|"*) _super="${_super/|$_e|/|}" ;;
      *) return 1 ;;
    esac
    IFS='|'
  done
  IFS="$_oldIFS"
  return 0
}

# ── Doctor freshness (warn-only) ─────────────────────────────────────────────
# doctor.sh used to run once, at install, and never again. A machine that drifts mid-project
# (new mxcli, a wrong-arch mxbuild, an endpoint agent slowing every fork) then reads as "the
# toolkit is broken" — the pilot of 2026-09-04 found a build gate that had reported 0 errors
# for several commits with an mxbuild that could not execute. So: if the receipt is missing,
# older than a day, or its fingerprint (mxcli version | mxbuild | arch) no longer matches, run
# `doctor.sh --quick` here. It NEVER blocks (guard rules 6 and 7): it prints, and the exec goes on.
_DR="$PROJECT_ROOT/.claude/.doctor-receipt"
_DOCTOR=""
for _c in "${MXTK_ROOT:-}/bin/doctor.sh" "$_TKR/bin/doctor.sh"; do
  [ -x "$_c" ] && { _DOCTOR="$_c"; break; }
done
if [ -n "$_DOCTOR" ] && [ "${SKIP_DOCTOR:-0}" != "1" ]; then
  _why=""
  if [ ! -f "$_DR" ]; then _why="no doctor receipt in this project"
  elif [ -n "$(find "$_DR" -mmin +1440 2>/dev/null)" ]; then _why="doctor receipt is older than a day"
  else
    _fp_now="$( [ -x "$PROJECT_ROOT/mxcli" ] && "$PROJECT_ROOT/mxcli" --version 2>/dev/null | head -1 || echo none) | ${MXBUILD:-no-mxbuild} | $(uname -sm)"
    _fp_old="$(sed -n '2s/^fingerprint: //p' "$_DR")"
    [ "$_fp_now" = "$_fp_old" ] || _why="environment changed since doctor last ran ($_fp_old → $_fp_now)"
  fi
  if [ -n "$_why" ]; then
    echo "→ $_why — running doctor --quick (warn-only, SKIP_DOCTOR=1 to skip)"
    "$_DOCTOR" --quick "$PROJECT_ROOT" 2>&1 | grep -E '^\s+(WARN|FAIL)|^\s+Ready|^\s+NOT ready' | sed 's/^/    /' || true
  fi
fi

# ── Pre-flight baseline ──────────────────────────────────────────────────────
# Capture the CURRENT error set before touching anything, so the gate can tell
# "this script broke it" from "it was already broken". Costs one extra mxbuild;
# skip with SKIP_BASELINE=1 when you know the tree is clean.
#
# The extra mxbuild is also skipped when the verification stamp (bin/model-stamp.sh)
# says THIS exact model state already passed mxbuild with 0 errors: the baseline is
# then known to be empty without measuring it. Any change since (Studio Pro, a test
# run, a bare exec) changes the fingerprint and the baseline runs as before.
# WHY (field run 2026-10-07, requirements-driven build): exec.sh was 22% of all tool
# time, with two mxbuilds per exec; the baseline one re-measured a model the previous
# exec had just verified, in most of 100 execs.
# ── Gate kind: full deploy build or `mx check` (opt-in, #584/#585) ───────────
# Default (2026-10-29): `mx check` per exec. `Gate mode: full` in PROJECT.md (or
# MXTK_GATE_MODE=full) keeps the full mxbuild deploy build on every exec. Check mode runs `mx check` (_common.sh, "Check-only gate"), which
# sees every model consistency error but no Java compile. So the full build still runs when
# a Java compile error is possible or has gone unchecked too long:
#   - javasource/ javascriptsource/ theme/ userlib/ widgets/ changed since the last full build;
#   - the project has Java actions and this script drops or renames something (a generated
#     proxy a Java action uses can break);
#   - --patch (opaque), or no `mx` beside mxbuild;
#   - a backstop: MXTK_CHECK_MAX (default 10) check-only passes in a row.
# The other full builds sit at the work's natural boundaries, as in mxcli's own advice ("mx check
# after every exec", mxbuild when packaging) and Mendix CI practice (one build per push): the
# pre-push hook (install-project-hooks.sh) and module-close.sh run bin/verify-model.sh when the
# stamp says the model was only `mx check`ed, and bin/verify-model.sh closes a batch on demand.
# State: .claude/loop/gate-kind.state ("checks <n>" and "java <fingerprint>"), machine-local.
# A clone with NO state file is a fresh start, not a reason to build (field report, a colleague,
# 2026-11-30: the first apply of a one-page change cost ~400 s, mxbuild once as the baseline and
# once as the gate, because "no full build recorded yet" forced full; every new user's first try).
# It runs check-only like any other apply and records the CURRENT Java fingerprint as the starting
# point, so a later Java/theme/widget change still differs from it and forces the full build. The
# pre-flight baseline follows the same kind (MXTK_GATE_KIND, mxtk_gate_mxbuild), so it is `mx check`
# too. Nothing goes unbuilt: that state file is what arms the pre-push hook and module-close.sh,
# and the hook builds in full when no prepush-build.last exists ("no full build recorded on this
# machine"). A state file with only one of its two lines is damaged, not fresh: still full.
# Trade-off: a Java compile error already present in a fresh clone is not seen until the backstop,
# module close or the push build, because its fingerprint becomes the starting point.
_GK_STATE="$PROJECT_ROOT/.claude/loop/gate-kind.state"
gate_kind_decide() {
  GATE_KIND=full; GATE_KIND_WHY=""; _gk_fresh=0
  # javasource/*/proxies/ is excluded: mxbuild regenerates those from the model on every
  # full build, so counting them made each full build look like a Java change (field run).
  _gk_java_fp() { mxtk_model_java_fp "$PROJECT_ROOT"; }
  # Same job as _first_match (top of file); nested because the gate-kind fixture extracts this
  # function on its own, so it must not lean on a helper defined elsewhere in exec.sh.
  _gk_first() {  # <file> <ERE from ^, one capture without newlines> -> _FM
    _FM=""; [ -r "$1" ] || return 1
    local _gkt _gknl=$'\n'; IFS= read -r -d '' _gkt < "$1" || true
    [[ "$_gknl$_gkt" =~ $_gknl${2#^} ]] || return 1
    _FM="${BASH_REMATCH[1]}"
  }
  _gk_mode="${MXTK_GATE_MODE:-}"
  if [ -z "$_gk_mode" ]; then
    _gk_first "$PROJECT_ROOT/PROJECT.md" '^[*_ ]*Gate mode:[*_ ]*([A-Za-z]*)' || true
    case "$_FM" in [Cc][Hh][Ee][Cc][Kk]) _gk_mode=check ;; *) _gk_mode="$_FM" ;; esac
  fi
  # Default is check (2026-10-29, maintainer decision): nobody was going to add a line to
  # PROJECT.md, and the full build still runs at every boundary listed above. `Gate mode: full`
  # (or MXTK_GATE_MODE=full) keeps a full mxbuild on every exec.
  [ -n "$_gk_mode" ] || _gk_mode=check
  if [ "$_gk_mode" = "check" ]; then
    _gk_first "$_GK_STATE" '^checks ([^'$'\n'']*)' || true; _gk_checks="$_FM"
    _gk_first "$_GK_STATE" '^java ([^'$'\n'']*)' || true; _gk_java="$_FM"
    [ -z "$_gk_checks" ] && [ -z "$_gk_java" ] && { _gk_checks=0; _gk_java=pending; _gk_fresh=1; }   # fresh clone: fingerprint taken only when the state is written, below not compared
    if [ "$PATCH_MODE" = "1" ]; then GATE_KIND_WHY="--patch is opaque"
    elif ! mxtk_find_mx >/dev/null 2>&1; then GATE_KIND_WHY="no mx tool beside $MXBUILD"
    elif [ -z "$_gk_checks" ] || [ -z "$_gk_java" ]; then GATE_KIND_WHY="gate-kind state is incomplete (one line missing)"
    elif [ "${_gk_fresh:-0}" != 1 ] && [ "$_gk_java" != "$(_gk_java_fp)" ]; then GATE_KIND_WHY="Java/JavaScript/theme/widgets changed since the last full build"
    elif ls "$(find_model_dir 2>/dev/null || echo "$PROJECT_ROOT")"/javasource/*/actions/*.java >/dev/null 2>&1 \
         && grep -Ei '^[[:space:]]*(drop|rename)[[:space:]]|^[[:space:]]*alter[[:space:]].*[[:space:]](drop|rename)[[:space:]]' "$SCRIPT" 2>/dev/null \
            | grep -Eiqv '[[:space:]]if[[:space:]]+exists[[:space:]]'; then
      # `drop … if exists X` is the re-runnable re-create idiom (X is created again below it),
      # not a removal: counting it forced a full build on 3 of 23 ordinary scripts (E1, 2026-10-28).
      GATE_KIND_WHY="the project has Java actions and this script drops or renames something"
    elif [ "$_gk_checks" -ge "${MXTK_CHECK_MAX:-10}" ] 2>/dev/null; then GATE_KIND_WHY="backstop: ${MXTK_CHECK_MAX:-10} check-only passes in a row"
    else GATE_KIND=check; GATE_KIND_WHY="check-only pass $((_gk_checks + 1)); full build before push, at module close, or bin/verify-model.sh"
    fi
  fi
}
gate_kind_decide
export MXTK_THEME_CACHE=1   # theme compile: reuse a pass while no SCSS changed (_common.sh mxtk_theme_check, #837)
if [ "$GATE_KIND" = "check" ]; then
  export MXTK_GATE_KIND=check
  echo "→ Gate: mx check ($GATE_KIND_WHY; no Java compile)"
else
  export MXTK_GATE_KIND=full
  [ -n "$GATE_KIND_WHY" ] && echo "→ Gate: full build ($GATE_KIND_WHY)"
  # Cold-start notice (#585): the first mxbuild after a reboot or a long pause loads its JVM
  # and .NET runtime from disk — 150-165 s on the reporter's Windows machine, 18-20 s warm.
  # Without a word it looks like a hang. "Warm" = a full build in this clone in the last hour.
  _gk_warm="$PROJECT_ROOT/.claude/loop/mxbuild-warm"
  if [ ! -f "$_gk_warm" ] || [ -n "$(find "$_gk_warm" -mmin +60 2>/dev/null)" ]; then
    echo "  (first mxbuild in a while: a cold start can take 2-3 min, later ones are much faster)"
  fi
fi
BASELINE_SET=""
BASE_KNOWN=0
if [ "${SKIP_BASELINE:-0}" != "1" ] && [ -x ./bin/model-stamp.sh ] \
   && ./bin/model-stamp.sh check -q --clean >/dev/null 2>&1; then
  # The stamp fingerprints the model, never theme/ or themesource/: a theme broken since the stamp
  # would read as baseline 0 and the gate's CE6093 as this script's own, rolling good work back (#837).
  _th_rc=0; mxtk_theme_check "" || _th_rc=$?
  if [ "$_th_rc" -eq 1 ]; then
    echo "→ Pre-flight: the stamp says clean, but the theme does not compile ($(mxtk_theme_place)) — measuring the baseline"
  else
    echo "→ Pre-flight: model unchanged since its last clean mxbuild (verification stamp) — baseline 0, not re-measured"
    _BC=0; _BCODES=""; BASE_KNOWN=1
    SKIP_BASELINE=1
  fi
fi
if [ "${SKIP_BASELINE:-0}" != "1" ] && [ -x "$MXBUILD" ] && [ -x "$JAVA_EXE" ]; then
  echo "→ Pre-flight: checking whether the model already has errors..."
  _BF=$(mktemp /tmp/mxbuild-baseline.XXXXXX)
  # Run+capture is mxtk_mxbuild_error_count (_common.sh) — the same sequence
  # used below by the main gate and the restore-rebuild check, so this and
  # bin/doctor.sh's gate self-test trust identical code, not three copies that
  # can drift apart. Its own printed count is discarded here: this call site
  # already has err_set/err_count/err_codes on hand and needs BASELINE_SET
  # (the message set, not just a count) for the delta-gate comparison below.
  mxtk_gate_mxbuild "$MPR" "${MXTK_GATE_TIMEOUT:-0}" "$_BF" >/dev/null || true
  [ -n "$MXTK_GATE_RETRY_NOTE" ] && GATE_NOTE="$MXTK_GATE_RETRY_NOTE"
  # Studio Pro 11's mxbuild (its --help says so) writes --write-errors "only if the
  # project has errors": on a clean model the mktemp'd file stays EMPTY, json.load
  # fails, and this read "Model ALREADY has ? error(s) [?]" on every clean run
  # (2026-09-14, 11.12.4). The gate below already treats empty-file + exit 0 as
  # clean; the baseline does the same rather than reporting "?" as a warning.
  if [ ! -s "$_BF" ] && [ "$MXTK_MXBUILD_EXIT" -eq 0 ]; then
    BASELINE_SET=""; _BC=0; _BCODES=""
  else
    BASELINE_SET=$(err_set "$_BF")
    _BC=$(err_count "$_BF"); _BCODES=$(err_codes "$_BF")
    # Non-zero exit, 0 Error problems: mxbuild refused the model without checking it
    # (version mismatch, JDK) — the baseline was NOT measured. It used to print
    # "baseline clean" here (field project 2026-09-26, run A2: mxbuild 11.14.0, model 11.12.2).
    [ "$_BC" = "0" ] && [ "$MXTK_MXBUILD_EXIT" -ne 0 ] && _BC="?"
  fi
  rm -f "$_BF"
  case "$_BC" in ''|*[!0-9]*) ;; *) BASE_KNOWN=1 ;; esac
  if [ "$_BC" = "?" ]; then
    echo "  ⚠  Baseline NOT measured: mxbuild exited $MXTK_MXBUILD_EXIT without checking the model."
    [ -n "${MXTK_MXBUILD_WHY:-}" ] && echo "     mxbuild says: $MXTK_MXBUILD_WHY"
  elif [ "$_BC" != "0" ]; then
    echo "  ⚠  Model ALREADY has $_BC error(s) [$_BCODES] before this script runs."
    echo "     Not yours. The gate will keep your changes if you add nothing new."
  else
    echo "  ✓ baseline clean"
  fi
fi

# ── ContentsHash verify (--patch only; #295, 2026-10-14) ─────────────────────
# An MPR v2 .mpr indexes every mprcontents/**/*.mxunit by base64(SHA-256(file)). A patch that
# rewrites a unit and not its index row leaves Studio Pro deciding "what changed" from a stale
# index, and NOTHING else in this chain can see it — mxcli's own help: "'mx check' does not
# notice". Both patchers the toolkit shipped did exactly that until mxpatch.py (#294). So
# around a --patch run: `mxcli fix hashes` (read-only without --repair) once before the
# script as a baseline, once after it exits 0, before the mxbuild gate. Only an issue the
# BASELINE did not have fails the run (a stale index from an earlier `git checkout` is not
# this patch's doing — it is reported with its remedy and left alone).
#
# The contract is captured, not assumed (tests/wave2/fixtures/mxpatch/, v0.25.0 and v0.26.0
# verbatim): exit 0 + "The ContentsHash index matches every unit file." (or "is an MPR v1
# project") = clean; exit 1 + the "N mismatch(es), N missing file(s), N orphan file(s)."
# summary = issues, one "  MISMATCH|MISSING|ORPHAN" row each. From v0.29.0 (ako/mxcli#1159) an
# MPR v1 model is verified too: clean = "Every unit's ContentsHash matches its stored
# contents.", issues = a bare "N mismatch(es)." summary with "  MISMATCH  <id> [<type>]" rows
# (no file path: v1 keeps unit contents inside the .mpr); exit 1 WITHOUT the summary is an
# error ("project not found") — never read the exit code alone. Support is read from
# `mxcli fix --help` listing `hashes`, the way doctor.sh probes property-sets: on v0.24.0
# `mxcli fix hashes --help` exits 0 with the parent's help, so it cannot be the probe.
# No mxcli, or one older than v0.25.0: a loud NOT RUN, and the patch goes on to the gate —
# blocking every patch on an old binary would block the remedy (guard rule 7).
HV_ON=0; HV_BASE=""; HV_POST=""; HV_STATE=""; HV_RC=0
hv_supported() {   # 0 listed, 1 absent, 2 the help itself failed
  _hv_f=$(mktemp "${TMPDIR:-/tmp}/exec-hv.XXXXXX"); _hv_r=0
  "$PMXCLI" fix --help > "$_hv_f" 2>&1 < /dev/null || _hv_r=2
  if [ "$_hv_r" -eq 0 ]; then grep -qE '^[[:space:]]+hashes[[:space:]]' "$_hv_f" || _hv_r=1; fi
  rm -f "$_hv_f"; return "$_hv_r"
}
hv_run() {         # <outfile> — sets HV_STATE clean|issues|error and HV_RC
  HV_RC=0
  "$PMXCLI" fix hashes -p "$MPR" > "$1" 2>&1 < /dev/null || HV_RC=$?
  if [ "$HV_RC" -eq 0 ] && grep -qE "ContentsHash index matches every unit file|is an MPR v1 project|Every unit's ContentsHash matches its stored contents" "$1"; then
    HV_STATE=clean
  elif [ "$HV_RC" -eq 1 ] && grep -qE '^[0-9]+ mismatch\(es\)(, [0-9]+ missing file\(s\), [0-9]+ orphan file\(s\))?\.' "$1"; then
    HV_STATE=issues
  else
    HV_STATE=error
  fi
}
hv_keys() { grep -E '^  (MISMATCH|MISSING|ORPHAN) ' "$1" 2>/dev/null | awk '{print $1, $2}' | LC_ALL=C sort -u; }
# hv_tally <file> — "1 mismatch, 2 orphan" from its MISMATCH/MISSING/ORPHAN rows, for the
# BUILD-LOG cell.
hv_tally() {
  hv_keys "$1" | awk '{n[tolower($1)]++} END {s=""; split("mismatch missing orphan",k," ");
                      for (i=1;i<=3;i++) if (n[k[i]]) s=s (s?", ":"") n[k[i]] " " k[i]; print s}'
}
# hv_rewritten <id> — 0 when the patch rewrote that unit: its file differs from the copy in the
# snapshot taken before the script ran. The path is the row's third field, relative to the
# model directory, and snapshot-mpr.sh copies mprcontents/ to the snapshot's top level, so
# the same relative path holds on a two-tree (app/) checkout too.
hv_rewritten() {
  _hp="$(grep -E "^  MISMATCH +$1 " "$HV_BASE" | awk '{print $3}' | head -1)"
  [ -n "$_hp" ] && [ -n "$SNAP_NOW" ] && [ -f "$SNAP_NOW/$_hp" ] && [ -f "$MODEL_DIR/$_hp" ] \
    && ! cmp -s "$SNAP_NOW/$_hp" "$MODEL_DIR/$_hp"
}
hv_first() { grep -v -e '^[[:space:]]*$' -e '^WARNING: This is a' "$1" | head -1; }
if [ "$PATCH_MODE" = "1" ]; then
  echo "→ ContentsHash baseline: mxcli fix hashes (read-only)..."
  _hv_s=0
  if [ -z "$PMXCLI" ]; then
    echo "  ⚠ NOT RUN — no project mxcli. A stale ContentsHash this patch leaves will go unseen:"
    echo "    mx check and mxbuild do not read the index."
    HV_NOTE="hashes: NOT RUN (no project mxcli)"
  else
    hv_supported || _hv_s=$?
    if [ "$_hv_s" -eq 1 ]; then
      echo "  ⚠ NOT RUN — this mxcli has no 'fix hashes' (arrived in v0.25.0). Upgrade it: a stale"
      echo "    ContentsHash this patch leaves is invisible to mx check and to the mxbuild gate."
      HV_NOTE="hashes: NOT RUN (mxcli has no fix hashes; v0.25.0+)"
    elif [ "$_hv_s" -eq 2 ]; then
      echo "  ⚠ NOT RUN — 'mxcli fix --help' itself failed, so support is unknown."
      HV_NOTE="hashes: NOT RUN (fix --help failed)"
    else
      HV_BASE=$(mktemp "${TMPDIR:-/tmp}/exec-hv-base.XXXXXX")
      hv_run "$HV_BASE"
      case "$HV_STATE" in
        clean)  HV_ON=1; HV_NOTE="hashes: baseline clean"; echo "  ✓ index matches every unit file" ;;
        issues) HV_ON=1; HV_NOTE="hashes: baseline $(hv_tally "$HV_BASE") (pre-existing)"
                echo "  ⚠ the index is ALREADY out of step before this patch ($(grep -E '^[0-9]+ mismatch' "$HV_BASE"))."
                echo "    Not this patch's doing, and not held against it. If this patch rewrites one of these"
                echo "    units through bin/mxpatch.py, that write gives it a fresh hash and the verify below"
                echo "    says so. Repair the others on their own (rewrites the index from the files, never"
                echo "    the files): ./mxcli fix hashes -p $MPR_BASE --repair" ;;
        *)      echo "  ⚠ NOT RUN — the baseline could not be classified (exit $HV_RC: $(hv_first "$HV_BASE"))."
                HV_NOTE="hashes: NOT RUN (baseline unclassifiable, exit $HV_RC)"
                rm -f "$HV_BASE"; HV_BASE="" ;;
      esac
    fi
  fi
fi

# ── Urgent write log (plan-enforcement slice 1) ──────────────────────────────
# Only now, past every refusal (lock, snapshot, check): a refused write gets no U-NN and a retry
# gets one id, not two. project-bin/_rows.sh holds the writer.
if [ "${ROW_URGENT:-0}" = 1 ] && type mxtk_urgent_log >/dev/null 2>&1; then
  _rows_mode=attended; [ "${POS_AUTO:-0}" = 1 ] && _rows_mode=auto
  mxtk_urgent_log "$PROJECT_ROOT" "${SCRIPT##*/}" "$URGENT_REASON" "$_rows_mode" \
    || echo "⚠ could not write docs/URGENT.tsv; this urgent write is only in the BUILD-LOG" >&2
  [ -n "$URGENT_ID" ] && ROW_NOTE="$ROW_NOTE ($URGENT_ID)"
fi

# ── Execute ──────────────────────────────────────────────────────────────────
# The exit status is CAPTURED, not allowed to trip `set -e`.
#
# This is the fix for a defect that fired three times before anyone traced it:
# with a bare `./mxcli exec`, a mid-script failure aborted exec.sh instantly —
# skipping the mxbuild gate, the restore, and the build-log entry. And mxcli
# before v0.27 is NOT transactional across statements, so every statement before
# the failing one was already applied (v0.27+ rolls the whole run back). The result was live, ungated, unlogged model changes,
# arrived at by the guard chain exiting through the one path with no guards on
# it. A failed exec is precisely when the gate matters most.
step_done baseline
echo "→ Executing $SCRIPT..."
EXEC_STATUS=0
if [ "$PATCH_MODE" = "1" ]; then
  export MXTK_MPR="$MPR" MXTK_MODEL_DIR="$MODEL_DIR"
  case "$SCRIPT" in
    *.py) if [ -n "$PY" ]; then "$PY" "$SCRIPT" "$MPR" "$@" || EXEC_STATUS=$?
          else echo "  ✗ no working Python 3 to run a .py patch"; EXEC_STATUS=127; fi ;;
    *.sh) bash "$SCRIPT" "$MPR" "$@" || EXEC_STATUS=$? ;;
    *)    "$SCRIPT" "$MPR" "$@" || EXEC_STATUS=$? ;;
  esac
  if [ "$EXEC_STATUS" -ne 0 ]; then
    # An opaque script that failed half-way is not worth an mxbuild: roll it back now.
    echo ""
    echo "  ✗ patch script exited $EXEC_STATUS — restoring the snapshot (a half-run patch is never kept)."
    restore_snapshot
    if [ -x ./bin/model-stamp.sh ]; then ./bin/model-stamp.sh clear >/dev/null 2>&1 || true; fi
    if [ "$RESTORED" -eq 1 ]; then
      log_build "❌ patch failed" "script exit $EXEC_STATUS — rolled back, gate not run" patch-exit
    else
      log_build "❌ patch failed" "script exit $EXEC_STATUS — NOT rolled back (restore did not run)" patch-exit
    fi
    rm -f "$HV_BASE"
    if [ "$RESTORED" -eq 1 ]; then result_line restored no skipped 1; else result_line failed unknown skipped 1; fi
    restore_close
    exit "$(fail_rc "$EXEC_STATUS")"
  fi
  if [ "$HV_ON" = "1" ]; then
    echo "→ ContentsHash verify: mxcli fix hashes (read-only)..."
    HV_POST=$(mktemp "${TMPDIR:-/tmp}/exec-hv-post.XXXXXX")
    hv_run "$HV_POST"
    _hv_new=""
    [ "$HV_STATE" = issues ] && _hv_new="$(hv_keys "$HV_POST" | LC_ALL=C comm -13 <(hv_keys "$HV_BASE") - )"
    # A baseline MISMATCH that is STILL reported, on a unit the patch rewrote, is NEW too: the
    # patch wrote that unit and left its hash stale again. Matching on KIND+ID alone read it as
    # "pre-existing, none new" and kept the patch (#374 review; #390's field state exactly).
    if [ "$HV_STATE" = issues ]; then
      _hv_same="$(hv_keys "$HV_POST" | LC_ALL=C comm -12 <(hv_keys "$HV_BASE") - )"
      while read -r _k _id; do
        [ "$_k" = MISMATCH ] || continue
        if hv_rewritten "$_id"; then
          echo "  ✗ this patch rewrote unit $_id and its ContentsHash is still stale: counted as new."
          _hv_new="${_hv_new:+$_hv_new
}$_k $_id"
        fi
      done <<EOF_SAME
$_hv_same
EOF_SAME
    fi
    if [ "$HV_STATE" = clean ] || { [ "$HV_STATE" = issues ] && [ -z "$_hv_new" ]; }; then
      # Baseline issues the verify no longer reports. A MISMATCH on a unit the patch rewrote
      # (its file differs from the snapshot) was repaired by that write — field run #390: an
      # old-style --patch had left one, and the ported patcher's write fixed it. That was
      # visible only in stdout; the BUILD-LOG cell (HV_NOTE) now carries it.
      _hv_gone="$(hv_keys "$HV_BASE" | LC_ALL=C comm -23 - <(hv_keys "$HV_POST"))"
      _hv_rw=""; _hv_nrw=0; _hv_noth=0
      while read -r _k _id; do
        [ -n "$_k" ] || continue
        if [ "$_k" = MISMATCH ] && hv_rewritten "$_id"; then
          _hv_rw="$_hv_rw $_id"; _hv_nrw=$((_hv_nrw + 1))
        else
          _hv_noth=$((_hv_noth + 1))
        fi
      done <<EOF_HV
$_hv_gone
EOF_HV
      if [ "$HV_STATE" = clean ]; then
        echo "  ✓ index matches every unit file"; _hv_v="verify clean"
      else
        echo "  ✓ no new ContentsHash issue (the baseline's other ones are still there — see above)"
        _hv_v="verify $(hv_tally "$HV_POST") left (pre-existing), none new"
      fi
      for _id in $_hv_rw; do
        echo "  ✓ this patch rewrote unit $_id with a fresh hash: its pre-existing MISMATCH is repaired."
      done
      if [ "$_hv_noth" -gt 0 ]; then
        echo "  ✓ $_hv_noth other pre-existing issue(s) no longer reported (not on a unit this patch rewrote)."
      fi
      if [ "$HV_STATE" = issues ]; then
        echo "    Repair the rest on their own: ./mxcli fix hashes -p $MPR_BASE --repair"
      fi
      _hv_fx=""
      [ "$_hv_nrw" -gt 0 ] && _hv_fx="$_hv_nrw pre-existing repaired by this patch's rewrite"
      [ "$_hv_noth" -gt 0 ] && _hv_fx="${_hv_fx:+$_hv_fx, }$_hv_noth other pre-existing gone"
      HV_NOTE="$HV_NOTE, ${_hv_v}${_hv_fx:+ ($_hv_fx)}"
    else
      echo ""
      if [ "$HV_STATE" = issues ]; then
        _hv_n=$(printf '%s\n' "$_hv_new" | grep -c . || true)
        echo "  ✗ the patch left the .mpr's ContentsHash index out of step with the unit files: $_hv_n new issue(s)."
        printf '%s\n' "$_hv_new" | while read -r _k _id; do
          grep -A1 -E "^  $_k +$_id " "$HV_POST" | sed 's/^/  /'
        done
        echo "    Write units through bin/mxpatch.py (write_unit sets the hash with the file), or end the"
        echo "    script with: ./mxcli fix hashes -p \"\$1\" --repair"
        _hv_detail="ContentsHash: $_hv_n new issue(s) after the patch"
        HV_NOTE="$HV_NOTE, verify $_hv_n new"
      else
        echo "  ✗ could not verify the ContentsHash index after the patch (exit $HV_RC: $(hv_first "$HV_POST"))."
        echo "    The baseline ran, so this is new. A patch is kept only on a verified model."
        _hv_detail="ContentsHash verify could not run after the patch (exit $HV_RC)"
        HV_NOTE="$HV_NOTE, verify error"
      fi
      echo "  → restoring the snapshot (the mxbuild gate cannot see this, so it is not run)."
      restore_snapshot
      if [ -x ./bin/model-stamp.sh ]; then ./bin/model-stamp.sh clear >/dev/null 2>&1 || true; fi
      rm -f "$HV_BASE" "$HV_POST"
      if [ "$RESTORED" -eq 1 ]; then
        log_build "❌ patch refused" "$_hv_detail — rolled back, gate not run" hash-verify
      else
        log_build "❌ patch refused" "$_hv_detail — NOT rolled back (restore did not run)" hash-verify
      fi
      if [ "$RESTORED" -eq 1 ]; then result_line restored no skipped 1; else result_line failed unknown skipped 1; fi
      restore_close
      exit 1
    fi
    rm -f "$HV_BASE" "$HV_POST"
  fi
else
  # stdout is kept (EXEC_OUT) for move_stray_module_dirs, which reads its "Created module:" lines,
  # but only when the script can create a module: mktemp + tee are two process starts, a per-row cost
  # every other exec must not pay (test-exec-process-budget.sh). The test reads the script with the
  # `read` builtin and a bash pattern (case-insensitive by bracket classes; bash 3.2-safe, no fork).
  # It may over-match (a comment, `create module role`): that only captures, the moves still need
  # mxcli's own "Created module:" line. Otherwise exec runs exactly as before the capture existed.
  # Neither the capture nor tee may stop exec.sh under set -e once mxcli has written: a failed
  # mktemp leaves EXEC_OUT empty (tee then only passes stdout through, and nothing is moved later),
  # and a failed tee is swallowed. EXEC_STATUS is mxcli's own exit code either way.
  _SCRIPT_TXT=""; IFS= read -r -d '' _SCRIPT_TXT < "$SCRIPT" || true
  if [[ "$_SCRIPT_TXT" == *[Cc][Rr][Ee][Aa][Tt][Ee][[:space:]]*[Mm][Oo][Dd][Uu][Ll][Ee]* ]]; then
    EXEC_OUT="$(mktemp "${TMPDIR:-/tmp}/exec-out.XXXXXX" 2>/dev/null)" || EXEC_OUT=""
    { "${PMXCLI:-./mxcli}" exec "$SCRIPT" -p "$MPR" | tee ${EXEC_OUT:+"$EXEC_OUT"}; EXEC_STATUS=${PIPESTATUS[0]}; } || true
  else
    "${PMXCLI:-./mxcli}" exec "$SCRIPT" -p "$MPR" || EXEC_STATUS=$?
  fi
  unset _SCRIPT_TXT
fi

if [ "$EXEC_STATUS" -ne 0 ]; then
  echo ""
  echo "  ✗ mxcli exec exited $EXEC_STATUS."
  echo "    If mxcli printed \"Nothing was written\" above (v0.27+), no statement of this"
  echo "    script is in the model. Otherwise (older mxcli, or a rollback that itself"
  echo "    failed) everything before the failing statement may already be in it."
  echo "    Running the gate anyway."
fi

# ── Model scope: put back units that changed only in whitespace ──────────────
# mxcli v0.27.0's `alter entity ... rename attribute` rewrote 135 units in 20 modules that never
# referenced the attribute, removing the line breaks in their XPath constraints (mxcli#1596);
# `mxcli diff-local` showed nothing. model-scope.py restore puts such units back from HEAD and
# updates their ContentsHash rows. It runs after the write (MDL and --patch alike) and before
# the mxbuild gate, so the gate checks the final model. The model was committed when this exec
# started (the refusal above), so the diff against HEAD is this write's change; when FORCE_EXEC let
# the write run over uncommitted model changes it is not, and the step is skipped. Never blocks: a
# failure is a warning, and model-scope.py says what it left (a part-way restore keeps the index
# matching). MXTK_NO_SCOPE=1 skips it.
_ms="$PROJECT_ROOT/bin/model-scope.py"
if [ "${MXTK_NO_SCOPE:-0}" != "1" ] && [ -z "$MPR_DIRTY" ] && [ -f "$_ms" ] && [ -n "${PY:-}" ] \
   && [ -d "$MODEL_DIR/mprcontents" ]; then
  echo ""
  echo "→ Model scope: units this write changed only in whitespace go back to HEAD..."
  _ms_rc=0
  _ms_out="$("$PY" -I "$(native_path "$_ms")" restore --mpr "$(native_path "$MPR")" 2>&1)" || _ms_rc=$?
  printf '%s\n' "$_ms_out" | sed 's/^/  /'
  if [ "$_ms_rc" -ne 0 ]; then
    echo "  ⚠ model-scope exited $_ms_rc (its message is above); the write is kept, with any noise not"
    echo "    restored still in it. To see what is left, then retry:"
    echo "      python3 -I bin/model-scope.py report -v"  # portability-ok: command text shown to the user, not run here
    echo "      python3 -I bin/model-scope.py restore"  # portability-ok: command text shown to the user, not run here
    SCOPE_NOTE="scope: incomplete (exit $_ms_rc)"
  else
    # First line: "model scope vs HEAD: N unit file(s) changed, R real, K noise".
    SCOPE_NOTE="$(printf '%s\n' "$_ms_out" | sed -n '1s/^model scope vs [^:]*: /scope: /p')"
    case "$_ms_out" in *"restored "*) SCOPE_NOTE="$SCOPE_NOTE restored" ;; esac
  fi
fi

step_done exec
echo ""
echo "→ Running mxbuild model check (catches BSON corruption before SP opens)..."
echo "  (mxbuild: $MXBUILD)"

# Three states, not two. "did not fail" is not "passed": the gate can be
# skipped entirely (no mxbuild) or produce an unparseable result, and reporting
# either as clean is the same false-green this script exists to prevent.
# GATE_STATE is declared alongside log_build above so the gate column can never
# be blank, even on a path that never reaches this block.

if [ -x "$MXBUILD" ] && [ -x "$JAVA_EXE" ]; then
  ERRORS_FILE=$(mktemp /tmp/mxbuild-errors.XXXXXX)
  # Run+capture is mxtk_mxbuild_error_count (_common.sh): status captured
  # directly (never reset to 0 by a stray `|| true`), output through a file
  # never `$(...)` (Studio Pro 11's mxbuild.exe on Windows starts a helper
  # deno.exe that inherits stdout and never closes it — a command substitution
  # then waits forever for EOF that never comes), stdin closed. Unbounded by
  # default (MXTK_GATE_TIMEOUT=0, i.e. no timeout) so a real build is never
  # cut short — set MXTK_GATE_TIMEOUT to bound a truly stuck mxbuild instead.
  # Same function as the baseline above and the restore-rebuild check below —
  # one implementation, not three that can quietly drift apart — and the one
  # bin/doctor.sh's gate self-test also calls, so doctor proves the SAME code
  # the real gate trusts, not a second copy. Its own printed count is
  # discarded here: this call site keeps its own file-presence/exit-code
  # branching below unchanged, computing CE_COUNT via err_count once it knows
  # which branch applies.
  mxtk_gate_mxbuild "$MPR" "${MXTK_GATE_TIMEOUT:-0}" "$ERRORS_FILE" >/dev/null || true
  [ -n "$MXTK_GATE_RETRY_NOTE" ] && GATE_NOTE="$MXTK_GATE_RETRY_NOTE"
  [ "$GATE_KIND" = "check" ] && GATE_NOTE="${GATE_NOTE:+$GATE_NOTE; }gate: mx check (no Java compile)"
  MXBUILD_EXIT="$MXTK_MXBUILD_EXIT"
  MXBUILD_OUT="$MXTK_MXBUILD_OUT"
  MXB_WHY="${MXTK_MXBUILD_WHY:-}"
  step_done gate
  # The theme (SCSS) compile, which `mx check` never runs and a deploy build reports without a place
  # (#837): mxtk_gate_mxbuild has already folded a failure into the errors file as CE6093 with
  # file:line:col; this is the one visible line, and a check that could not run says so.
  [ -z "${MXTK_THEME_STATE:-}" ] || mxtk_theme_say

  # Keep the gate's full mxbuild output when the gate did not pass. The screen shows only the
  # top lines (the failure detail is often in the tail), and the temp file behind
  # mxtk_mxbuild_error_count is gone by now, so without this the evidence of a failed gate was
  # lost (a field migration project lost the detail of a CE1613 this way). mxbuild prints output
  # on a clean build too, so the log is written from the failure branches below (mxb_log_hint)
  # and never for a pass, a delta-gate pass over pre-existing errors included. The one exception
  # is a retry: the first attempt's output is the evidence of the infra exit, so a retry always
  # leaves a log, with both attempts in it. One file per run, under .mpr-snapshots/.mxbuild-logs/,
  # the newest 30 kept. The DOT in the name is load-bearing: restore-mpr.sh (no argument picks
  # the newest) and snapshot-mpr.sh (keeps 5) glob `.mpr-snapshots/*/`, which skips dot dirs.
  # Its project-relative path goes on screen and in the row.
  MXB_LOG_REL=""
  mxb_save_log() {
    [ -z "$MXB_LOG_REL" ] || return 0
    [ -n "$MXBUILD_OUT$MXTK_GATE_FIRST_OUT" ] || return 0
    _MXB_LOG_DIR="$PROJECT_ROOT/.mpr-snapshots/.mxbuild-logs"
    MXB_LOG_REL=".mpr-snapshots/.mxbuild-logs/$(date +%Y%m%d-%H%M%S)-$$.log"
    if mkdir -p "$_MXB_LOG_DIR" 2>/dev/null && {
      if [ -n "$MXTK_GATE_RETRY_NOTE" ]; then
        printf '=== attempt 1 (exit %s, infra failure, retried) ===\n%s\n=== attempt 2 (final, exit %s) ===\n%s\n' \
          "$MXTK_GATE_FIRST_EXIT" "$MXTK_GATE_FIRST_OUT" "$MXBUILD_EXIT" "$MXBUILD_OUT"
      else
        printf '%s\n' "$MXBUILD_OUT"
      fi > "$PROJECT_ROOT/$MXB_LOG_REL"; } 2>/dev/null; then
      MXB_LOG_NOTE="mxbuild log: $MXB_LOG_REL"
      # By NAME (the time stamp it starts with), not `ls -t`: logs written within one clock tick
      # tie on mtime and `ls -t` then breaks the tie by name ascending, keeping the oldest (#505).
      ls "$_MXB_LOG_DIR"/*.log 2>/dev/null | sort -r | sed -n '31,$p' | while IFS= read -r _old; do rm -f "$_old"; done
    else
      MXB_LOG_REL=""
    fi
  }
  mxb_log_hint() { mxb_save_log; [ -z "$MXB_LOG_REL" ] || echo "    full mxbuild output: $MXB_LOG_REL"; }
  if [ -n "$MXTK_GATE_RETRY_NOTE" ]; then mxb_save_log; fi

  if [ -f "$ERRORS_FILE" ] && [ -s "$ERRORS_FILE" ]; then
    CE_COUNT=$(err_count "$ERRORS_FILE")
    if [ "$CE_COUNT" = "?" ]; then
      GATE_STATE="unverified"
      echo "  ⚠  mxbuild errors file could not be parsed — check manually."
      echo "$MXBUILD_OUT" | grep -v "^$\|icon\|Microsoft\|Assembly\|__" | head -10 || true
      mxb_log_hint
    elif [ "$CE_COUNT" = "0" ] && [ "$MXBUILD_EXIT" -ne 0 ]; then
      # Non-empty errors file, 0 Error problems, NON-ZERO exit: mxbuild never checked the
      # model. The reason sits in errors[], which err_count does not read, e.g. (verbatim,
      # field project 2026-09-26, exit 3): "Project version '11.12.2' does not exactly
      # match MxBuild version '11.14.0'". The same shape comes from a JDK the deploy build's
      # gradle cannot run under. This branch used to fall through to the one below and log
      # "pass · mxbuild clean" — 29 of 29 execs on one machine, one of them shipping a
      # CE0066. An exit code and a problem count are two facts; 0 problems from a tool that
      # exited non-zero means NOT MEASURED.
      GATE_STATE="unverified"
      echo "  ✗ mxbuild exited $MXBUILD_EXIT and listed 0 model problems — it did NOT check the model."
      echo "    ${MXB_WHY:-no reason in errors[]; mxbuild output follows}"
      [ -z "$MXB_WHY" ] && { echo "$MXBUILD_OUT" | grep -v "^$\|icon\|Microsoft\|Assembly\|__" | tail -10 || true; }
      mxb_log_hint
      echo "    A version mismatch is fixed by the matching mxbuild: ./mxcli setup mxbuild -p $MPR_BASE"
      echo "    (find_mxbuild prefers it once cached), or MXBUILD_PATH=<that mxbuild>."
    elif [ "$CE_COUNT" = "0" ]; then
      # mxbuild ALWAYS writes an errors file, even on success ({"problems":[]}).
      # A guard that tested only "file is non-empty" therefore took the restore
      # branch on a clean build and rolled back good work, while printing
      # "0 error(s) found". Test the parsed count, never the file's existence.
      GATE_STATE="pass"; GATE_ERRORS=0
      echo "  ✓ mxbuild: 0 errors — model is clean."
      [ "$EXEC_STATUS" -eq 0 ] && log_applied "mxbuild clean"
    else
      # ── Delta gate ─────────────────────────────────────────────────────────
      # A shared model means another workstream can leave it non-building; an
      # absolute "zero errors" gate would then block every good script forever.
      # Keeps the write when the POST-exec error set is the baseline exactly
      # (nothing changed), OR a STRICT SUBSET of it (every post-exec error
      # already existed pre-exec — nothing new, even though some pre-existing
      # ones may have been cleared). An error is code + message + location,
      # counted (see err_set), so a second copy of a baseline error is new.
      # Only a set with something NEW in it restores the snapshot.
      # Real incident: a script that took 34
      # pre-existing errors down to 1 was rolled back and logged
      # "blocked: PRE-EXISTING CE1613" because the gate could only recognise
      # "unchanged," never "reduced."
      POST_SET=$(err_set "$ERRORS_FILE")
      DELTA_KIND=""
      if [ -n "$BASELINE_SET" ] && [ "$BASELINE_SET" = "$POST_SET" ]; then
        DELTA_KIND="identical"
      elif [ -n "$BASELINE_SET" ] && is_subset_of "$POST_SET" "$BASELINE_SET"; then
        DELTA_KIND="subset"
      fi
      if [ -n "$DELTA_KIND" ]; then
        GATE_STATE="pass"; GATE_ERRORS="$CE_COUNT"
        KEEP_CODES=$(err_codes "$ERRORS_FILE")
        # A theme that does not compile is the one pre-existing error that never closes a row green:
        # the app cannot start (CE6093), and nothing in this script could have fixed or caused it
        # (#837). Kept, but UNVERIFIED: exit 5, no stamp, bin/verify-model.sh fails until it compiles.
        case ",$KEEP_CODES," in
          *,CE6093,*)
            GATE_STATE="unverified"
            MXB_WHY="the theme does not compile (CE6093)${MXTK_THEME_FILE:+: $(mxtk_theme_place) $MXTK_THEME_MSG} — fix it, then bin/verify-model.sh" ;;
        esac
        if [ "$DELTA_KIND" = "subset" ]; then
          echo "  ⚠  mxbuild: $CE_COUNT error(s) — a STRICT SUBSET of the $_BC pre-flight baseline error(s), no new ones."
          echo "     Pre-existing [$KEEP_CODES] remain; this script reduced the error count. KEEPING the changes."
          echo "     The model still will not deploy until those are cleared in Studio Pro."
          [ "$EXEC_STATUS" -eq 0 ] && log_build "⚠️ applied (dirty model, reduced)" "errors ${_BC}→${CE_COUNT} (pre-existing, reduced); remaining [$KEEP_CODES] still blocks deploy"
        else
          echo "  ⚠  mxbuild: $CE_COUNT error(s) — IDENTICAL to the pre-flight baseline."
          echo "     Pre-existing [$KEEP_CODES], not introduced by this script. KEEPING the changes."
          echo "     The model still will not deploy until those are cleared in Studio Pro."
          [ "$EXEC_STATUS" -eq 0 ] && log_build "⚠️ applied (dirty model)" "no new errors; pre-existing $KEEP_CODES still blocks deploy"
        fi
        cp "$ERRORS_FILE" "$LAST_ERRS"
        rm -f "$ERRORS_FILE"
      else
        GATE_STATE="fail"
        mxb_save_log
        CE_CODES=$(err_codes "$ERRORS_FILE")
        read -r NEW_COUNT NEW_CODES <<EOF
$(err_report count "$ERRORS_FILE")
EOF
        case "$NEW_COUNT" in
          ''|*[!0-9]*)
            NEW_COUNT="?"
            echo "  ✗ mxbuild: $CE_COUNT error(s) found — restoring snapshot to avoid loading a corrupt MPR." ;;
          *)
            _OLD=$(( CE_COUNT - NEW_COUNT ))
            if [ "$_OLD" -gt 0 ]; then
              echo "  ✗ mxbuild: this script added $NEW_COUNT new error(s) [$NEW_CODES] ($CE_COUNT in total, $_OLD were already there) — undoing it."
            else
              echo "  ✗ mxbuild: this script added $NEW_COUNT new error(s) [$NEW_CODES] — undoing it."
            fi ;;
        esac
        # restore_snapshot (above) is the one restore implementation, through restore-mpr.sh.
        # Without it the attribution check below rebuilt the SAME broken model and blamed the
        # error on "PRE-EXISTING" (v1 model, 2026-09-26). RESTORED gates that check.
        restore_snapshot
        # Print WHERE, not just WHAT: mxbuild's problems[] carries module/document/element and,
        # for CE0117, the expression parser's own message under metadata.expressionErrors. The
        # old one-liner printed "CE0117 Error(s) in expression." and nothing else, so the reader
        # had to re-run mxbuild by hand on a scratch copy to learn which activity (greenfield
        # pilot, 2026-09-04: an unqualified enum value in a CHANGE, found only that way).
        # With a measured baseline, the NEW errors come first and the rest are summarised.
        err_report print "$ERRORS_FILE" || true
        cp "$ERRORS_FILE" "$LAST_ERRS"
        echo "  → Full error detail: .mpr-snapshots/last-mxbuild-errors.json"
        case ",$CE_CODES," in *,CE6093,*) echo "  → CE6093 is the theme (theme/ or themesource/ SCSS), not this script's MDL: fix the file:line above (bin/theme-check.sh re-checks in under a second), then re-run." ;; esac

        if [ "$RESTORED" -ne 1 ]; then
          # Nothing was rolled back, so rebuilding now would measure the script's own
          # output and call its error PRE-EXISTING. Say what happened instead.
          echo ""
          echo "  ✗ The model still holds this script's changes and fails with [$CE_CODES]."
          log_build "❌ gate failed" "$CE_COUNT error(s): $CE_CODES — NOT rolled back (restore did not run)" mxbuild-gate
        else
          # ── Whose error is it? ───────────────────────────────────────────────
          # The model is now back at its pre-exec state. If it STILL fails, the
          # error predates this script, which was merely the first thing to hit
          # it. Costs one extra mxbuild, only on the failure path.
          BASE_ERRS=$(mktemp /tmp/mxbuild-base.XXXXXX)
          # Same shared run+capture as the pre-flight baseline and the main gate
          # above (mxtk_mxbuild_error_count, _common.sh) — one implementation.
          mxtk_gate_mxbuild "$MPR" "${MXTK_GATE_TIMEOUT:-0}" "$BASE_ERRS" >/dev/null || true
          # Same empty-file rule as the pre-flight baseline: SP 11 mxbuild writes no
          # errors file on a clean build, and that plus exit 0 is a verified 0.
          if [ ! -s "$BASE_ERRS" ] && [ "$MXTK_MXBUILD_EXIT" -eq 0 ]; then
            BASE_COUNT=0; BASE_CODES=""
          else
            BASE_COUNT=$(err_count "$BASE_ERRS"); BASE_CODES=$(err_codes "$BASE_ERRS")
          fi
          rm -f "$BASE_ERRS"

          echo ""
          if [ "$NEW_COUNT" != "?" ] && [ "$BASE_COUNT" != "0" ] && [ "$BASE_COUNT" != "?" ]; then
            # The baseline was measured and this script added errors on top of it. The old
            # branch below said "NOT the cause. Nothing will exec until that is cleared" here,
            # which was false twice over: the script added the error, and the delta gate keeps
            # any later script that adds nothing new (field run, 2026-09-29).
            echo "  → Undone: this script added $NEW_COUNT new error(s) [$NEW_CODES]. Fix those and re-run."
            echo "     The model is back to its $BASE_COUNT earlier error(s) [$BASE_CODES]. Those did not cause this; a script"
            echo "     that adds nothing new is kept even while they remain."
            log_build "❌ gate failed" "$NEW_COUNT new error(s): $NEW_CODES — script rolled back; $BASE_COUNT pre-existing remain" mxbuild-gate
          elif [ "$BASE_COUNT" != "0" ] && [ "$BASE_COUNT" != "?" ]; then
            echo "  ⚠  PRE-EXISTING: the restored model already fails with $BASE_COUNT error(s) [$BASE_CODES]."
            echo "     This script is NOT the cause. Nothing will exec until that is cleared."
            case "$BASE_CODES" in
              *CE0066*|*CE0463*)
                echo "     Those codes are Studio-Pro-only fixes:"
                echo "       CE0066  security overview → update entity access"
                echo "       CE0463  right-click a widget → Update all widgets" ;;
            esac
            log_build "🚫 blocked" "PRE-EXISTING $BASE_CODES — not caused by this script; needs Studio Pro" pre-existing-errors
          elif [ "$BASE_COUNT" = "?" ]; then
            echo "  → The restored model could not be measured, so whose error it is stays open: [$CE_CODES]."
            log_build "❌ gate failed" "$CE_COUNT error(s): $CE_CODES — script rolled back; restored model not measured" mxbuild-gate
          else
            echo "  → The restored model builds clean, so this script introduced [$CE_CODES]."
            log_build "❌ gate failed" "$CE_COUNT error(s): $CE_CODES — script rolled back" mxbuild-gate
          fi
        fi
        rm -f "$ERRORS_FILE"
      fi
    fi
  elif [ "$MXBUILD_EXIT" -ne 0 ]; then
    GATE_STATE="fail"
    echo "  ✗ mxbuild failed to run (exit $MXBUILD_EXIT) — gate could not verify the model."
    [ -n "$MXB_WHY" ] && echo "    mxbuild says: $MXB_WHY"
    echo "$MXBUILD_OUT" | grep -v "^$\|icon\|Microsoft\|Assembly\|__" | head -20 || true
    mxb_log_hint
    # mxbuild CRASHED ON THE WRITTEN MODEL (field 2026-10-13, Mendix 11.14.0, mxcli v0.25.0): a
    # two-hop data source passed `check`, then mxbuild's loader died with no errors file. This
    # branch kept the write, the next exec printed "Baseline NOT measured" and wrote on top of a
    # model nothing could load. BASE_KNOWN=1 means mxbuild ran on this model a moment ago
    # (measured baseline, or a clean verification stamp), so the crash is a property of the
    # WRITE, not of the machine: roll it back like a failed gate. Without a measured baseline it
    # may be the machine (wrong version, JDK), and the old behaviour stays: kept, flagged.
    if [ "$PATCH_MODE" != "1" ] && [ "${BASE_KNOWN:-0}" = "1" ]; then
      echo "  ✗ mxbuild ran on this model before the write and crashed after it — rolling the write back."
      restore_snapshot
      if [ "$RESTORED" -eq 1 ]; then
        log_build "❌ gate could not run" "mxbuild exit $MXBUILD_EXIT on the written model (ran on the baseline) — script rolled back${MXB_WHY:+; mxbuild: $MXB_WHY}" mxbuild-crash
      else
        echo "  STOP: the model may not load. Restore it before the next exec: ./bin/restore-mpr.sh <newest .mpr-snapshots/ dir>"
        log_build "❌ gate could not run" "mxbuild exit $MXBUILD_EXIT on the written model — NOT rolled back (restore did not run)" mxbuild-crash
      fi
    else
      echo "  → Snapshot preserved. Open in SP to verify manually before proceeding."
      # --patch logs its own row below, after rolling back; one row per run.
      [ "$PATCH_MODE" = "1" ] || log_build "❌ gate could not run" "mxbuild exit $MXBUILD_EXIT" mxbuild-crash
    fi
  else
    GATE_STATE="pass"; GATE_ERRORS=0
    echo "  ✓ mxbuild: 0 errors — model is clean."
    # No errors file, or an empty one. The comment at the CE_COUNT=0 branch says
    # mxbuild ALWAYS writes one; on Mendix 11.13 it does not, so THIS is where
    # the ordinary clean build lands. It was the only outcome with no log_build
    # call: PROJECT-A hit 7 consecutive clean execs that produced 0 log rows
    # (2026-08-06) and patched it locally before the template caught up.
    [ "$EXEC_STATUS" -eq 0 ] && log_applied "mxbuild clean (no errors file written)"
  fi
  rm -f "$ERRORS_FILE"
else
  GATE_STATE="skipped"
  echo "  ✗ mxbuild or java not found — GATE SKIPPED. Paths checked:"
  echo "    MXBUILD=$MXBUILD (exists+exec: $([ -x "$MXBUILD" ] && echo YES || echo NO))"
  echo "    JAVA_EXE=$JAVA_EXE (exists+exec: $([ -x "$JAVA_EXE" ] && echo YES || echo NO))"
  echo "  → Override with MXBUILD_PATH=/path/to/mxbuild, or MENDIX_APP=/Applications/....app"
  echo "  → Verify manually in SP before proceeding."
fi

# ── --patch: keep only a verified write ──────────────────────────────────────
# A failed gate has already restored above (RESTORE_TRIED=1). What is left is a gate that could
# not run or could not verify — which an MDL run keeps, flagged, and a patch does not.
if [ "$PATCH_MODE" = "1" ] && [ "$GATE_STATE" != "pass" ] && [ "$RESTORE_TRIED" -eq 0 ]; then
  echo ""
  echo "  ✗ --patch: gate $GATE_STATE — nothing verified the patch, so it is rolled back."
  restore_snapshot
  if [ -x ./bin/model-stamp.sh ]; then ./bin/model-stamp.sh clear >/dev/null 2>&1 || true; fi
  # Not a catch (review of #813): this branch only sees a gate that never ran (skipped ->
  # mxbuild-missing) or ran and could not verify (fail = a crash, unverified -> mxbuild-crash).
  # Never mxbuild-gate. Literal ids, so the static guard-name check can read them.
  if [ "$RESTORED" -eq 1 ]; then
    if [ "$GATE_STATE" = "skipped" ]; then
      log_build "↩ patch rolled back" "gate $GATE_STATE — an unverified patch is not kept" mxbuild-missing
    else
      log_build "↩ patch rolled back" "gate $GATE_STATE${MXB_WHY:+ (mxbuild: $MXB_WHY)} — an unverified patch is not kept" mxbuild-crash
    fi
  elif [ "$GATE_STATE" = "skipped" ]; then
    log_build "❌ patch unverified" "gate $GATE_STATE — NOT rolled back (restore did not run)" mxbuild-missing
  else
    log_build "❌ patch unverified" "gate $GATE_STATE — NOT rolled back (restore did not run)" mxbuild-crash
  fi
  if [ "$RESTORED" -eq 1 ]; then result_line restored no no 1; else result_line failed unknown no 1; fi
  restore_close
  exit 1
fi

# ── v1 leak guard ────────────────────────────────────────────────────────────
# `mxcli exec` repacks v2 (small .mpr + mprcontents/ across thousands of
# .mxunit files) into v1 (one large SQLite blob). A FAILED gate restores v2; a
# SUCCESSFUL one never did, so every clean exec silently left the repo in v1:
#   * `git add mprcontents/` fails — the directory is gone
#   * `git add -A` commits a ~100 MB blob and deletes thousands of tracked files
#   * Studio Pro refuses to open, throwing InvalidOperationException at
#     LibGit2RepositoryProvider.WriteBaseFile, because git HEAD describes files
#     that no longer exist on disk
# mxbuild validates the model, not the on-disk format, so the gate passes and
# nothing looks wrong until git or SP is touched.
if [ ! -d "$MODEL_DIR/mprcontents" ]; then
  MPR_BYTES=$(wc -c < "$MPR" | tr -d ' ')
  echo ""
  echo "  ⚠️  PROJECT IS IN v1 SINGLE-FILE FORMAT — DO NOT COMMIT AS-IS."
  echo ""
  echo "     mprcontents/ is absent and $MPR_BASE is $(( MPR_BYTES / 1048576 )) MB."
  echo "     mxcli exec repacked v2 -> v1. Expected after a successful exec;"
  echo "     it is not corruption and no work has been lost."
  echo ""
  if git -C "$PROJECT_ROOT" ls-tree -r HEAD --name-only 2>/dev/null | grep -q '\.mxunit$'; then
    echo "     git HEAD still describes the v2 tree, so disk and git disagree."
    echo "     Studio Pro WILL crash on open in this state (WriteBaseFile null ref)."
    echo ""
    echo "     Pick one:"
    echo "       • Open in Studio Pro and save — SP writes v2 natively. Best option;"
    echo "         first make git agree with disk, or SP cannot open at all."
    echo "       • Discard this exec:  git checkout HEAD -- $MPR_BASE mprcontents/"
  else
    echo "     git HEAD is also v1, so git and disk agree — SP will open."
    echo "     Save in SP to get back to v2 before the next commit."
  fi
  echo ""
fi

# ── Verdict ──────────────────────────────────────────────────────────────────
# A non-zero exec is never reported as success, even when the gate is clean:
# the model then holds a PARTIAL script, which builds fine and is still wrong.
if [ "$EXEC_STATUS" -ne 0 ]; then
  echo ""
  echo "✗ mxcli exec FAILED (exit $EXEC_STATUS) — $NAME holds a PARTIAL application."
  case "$GATE_STATE" in
    pass)
      echo "  The gate passed, so what landed is structurally valid — but it is only"
      echo "  the statements up to the failure. Review the model before continuing."
      log_build "⚠️ PARTIAL" "mxcli exec exit $EXEC_STATUS; gate passed; statements before the failure are live"
      ;;
    fail)
      echo "  The gate also failed; see above for whether it was restored."
      ;;
    *)
      # Never say "clean" here. The gate did not run, so nothing has looked at
      # what landed — and a partial application is exactly when you need it to.
      echo "  AND THE GATE DID NOT RUN ($GATE_STATE) — nothing has verified what landed."
      echo "  Do not treat this as applied. Install mxbuild or set MXBUILD_PATH, then"
      echo "  re-check the model before continuing."
      log_build "⚠️ PARTIAL, UNVERIFIED" "mxcli exec exit $EXEC_STATUS; gate $GATE_STATE; model not verified"
      ;;
  esac
  # A partial application is never a verified model state, whatever the gate said.
  # Explicit `if`, not `[ -x … ] && …`: under `set -e` the AND-list's own failure — which is
  # what a model-stamp.sh that exists but exits non-zero produces — ended the script right
  # here with exit 1, throwing away $EXEC_STATUS. The exec's real exit code is the one thing
  # this branch exists to report.
  if [ -x ./bin/model-stamp.sh ]; then
    ./bin/model-stamp.sh clear >/dev/null 2>&1 || true
  fi
  _pv=no; [ "$GATE_STATE" != pass ] || _pv=yes
  if [ "$RESTORED" -eq 1 ]; then result_line restored no "$_pv" "$(fail_rc "$EXEC_STATUS")"
  elif [ "$RESTORE_TRIED" -eq 1 ]; then result_line failed unknown "$_pv" "$(fail_rc "$EXEC_STATUS")"   # same as the gate-fail path
  else result_line partial partial "$_pv" "$(fail_rc "$EXEC_STATUS")"; fi
  restore_close
  exit "$(fail_rc "$EXEC_STATUS")"
fi

# ── Verification stamp ───────────────────────────────────────────────────────
# bin/model-stamp.sh records "this exact model state passed the gate"; the pre-commit hook
# (bin/install-project-hooks.sh) refuses model commits without it. Written ONLY on a clean
# pass of a fully applied script; every other outcome clears it, because the model on disk
# is no longer the one anything verified.
if [ -x ./bin/model-stamp.sh ]; then
  if [ "$GATE_STATE" = "pass" ] && [ "$EXEC_STATUS" -eq 0 ]; then
    _stamp_src="exec.sh "; [ "$PATCH_MODE" != 1 ] || _stamp_src="${_stamp_src}--patch "
    _stamp_src="${_stamp_src}${SCRIPT##*/}"; [ "$GATE_KIND" != check ] || _stamp_src="$_stamp_src (mx check)"
    MXTK_STAMP_KIND="$GATE_KIND" MXTK_STAMP_ERRORS="$GATE_ERRORS" ./bin/model-stamp.sh write pass "$_stamp_src" || true
  else
    ./bin/model-stamp.sh clear >/dev/null 2>&1 || true
  fi
fi

# Gate-kind bookkeeping (see "Gate kind" above): a passing full build resets the count and
# records the Java fingerprint it compiled; a passing check-only gate adds one.
# Only under `Gate mode: check`: the state file is what the pre-push hook and module-close.sh
# look for, so a project that never opted in never gets their full-build step (#587 review).
if [ "$GATE_STATE" = "pass" ] && [ "${_gk_mode:-}" = "check" ]; then
  mkdir -p "${_GK_STATE%/*}" 2>/dev/null || true
  if [ "$GATE_KIND" = "full" ]; then
    printf 'checks 0\njava %s\n' "$(_gk_java_fp)" > "$_GK_STATE" 2>/dev/null || true
    touch "$PROJECT_ROOT/.claude/loop/mxbuild-warm" 2>/dev/null || true
  else   # check-only; on a fresh clone this creates the state file, which arms the pre-push hook
    [ "${_gk_fresh:-0}" = 1 ] && _gk_java="$(_gk_java_fp)"   # deferred from gate_kind_decide: no extra starts on paths that never get here
    printf 'checks %s\njava %s\n' "$(( ${_gk_checks:-0} + 1 ))" "$_gk_java" > "$_GK_STATE" 2>/dev/null || true
  fi
fi

if [ "$GATE_STATE" = "fail" ]; then
  if [ "$RESTORED" -eq 1 ]; then result_line restored no no 1; else result_line failed unknown no 1; fi
  restore_close
  exit 1
fi

# ── LOOK owed ────────────────────────────────────────────────────────────────
# Every page this script wrote is now owed a LOOK (look-ledger.sh header: two unattended builds
# built every page and opened no screenshot of any). Written here, after the restore branch,
# because a restored script built nothing. Never blocks this exec or the next one — only
# gate-check.sh's Stage 5 "done" claim reads it. Not for --patch: a patch is opaque.
# A UI exec also prints the running total, "LOOK owed: N of M built page(s)" (#858: 64 owed rows
# piled up over 30 green page scripts because nothing printed the number). MXTK_LOOK_COUNT=1 asks
# look-ledger.sh owe for it: one awk inside a call that already runs; a non-UI exec passes 0.
# First page row of a module (PR #700 run-2 experiment: a 390 LOOK at a module's first page row
# caught a phone-layout defect at row 8 instead of at module close). Every mode but high-speed. A
# module is "new" when owed.tsv held no page of it before this script's rows; builtins only (the
# process budget, #687).
FIRST_PAGE_MODS=""
_owed="$PROJECT_ROOT/.claude/loop/look/owed.tsv"; _owed_n0=0; _owed_mods=" "
if [ "$PATCH_MODE" = 0 ] && [ "$CHANGE_UI" = 1 ] && [ "$PIPELINE_MODE" != high-speed ] && [ -f "$_owed" ]; then
  while IFS=$'\t' read -r _e _i _pg _s; do _owed_n0=$((_owed_n0 + 1)); _owed_mods="$_owed_mods${_pg%%.*} "; done < "$_owed"
fi
if [ "$PATCH_MODE" = 0 ] && [ -f "$_XD/look-ledger.sh" ]; then
  MXTK_LOOK_COUNT="$CHANGE_UI" bash "$_XD/look-ledger.sh" owe "$SCRIPT" || true
fi
if [ "$PATCH_MODE" = 0 ] && [ "$CHANGE_UI" = 1 ] && [ "$PIPELINE_MODE" != high-speed ] && [ -f "$_owed" ]; then
  _k=0
  while IFS=$'\t' read -r _e _i _pg _s; do
    _k=$((_k + 1)); [ "$_k" -le "$_owed_n0" ] && continue
    _m="${_pg%%.*}"; [ -n "$_m" ] || continue
    case "$_owed_mods" in *" $_m "*) continue ;; esac
    case " $FIRST_PAGE_MODS " in *" $_m "*) ;; *) FIRST_PAGE_MODS="${FIRST_PAGE_MODS:+$FIRST_PAGE_MODS }$_m" ;; esac
  done < "$_owed"
fi
# Last writer of each document this script names (script-owners.sh ledger), so a later check can
# tell a replay that reverts nothing from one that does. Same place and reason as LOOK owed: a
# restored or partial run exited above. No mxcli call: one awk over this script.
if [ "$PATCH_MODE" = 0 ] && [ -f "$_XD/script-owners.sh" ]; then
  PROJECT_ROOT="$PROJECT_ROOT" bash "$_XD/script-owners.sh" record "$SCRIPT" 2>/dev/null || true
fi

# ── Build plan page ──────────────────────────────────────────────────────────
# Refresh architecture/progress-report.html so it tracks the build without anyone remembering to
# (its only trigger used to be iterative-build-loop.md step 16, so a page written at Stage 4
# stayed empty for the whole build). --refresh is quiet, writes only over a page that script
# generated, and leaves the file alone when nothing but the timestamp would change.
if [ -f "$_XD/build-plan-status.sh" ]; then
  # A crashed generator leaves one visible WARN line (the script prints it on stderr); never a failed step.
  # In the background (#584): the verdict is already known and nothing below reads the page,
  # so the exec does not wait for its python/node starts. MXTK_SYNC_REFRESH=1 waits (tests).
  if [ "${MXTK_SYNC_REFRESH:-0}" = "1" ]; then
    { bash "$_XD/build-plan-status.sh" "$PROJECT_ROOT" --refresh 2>&1 >/dev/null || true; } | grep -m1 '^WARN: ' || true
  else
    # stdout AND stderr go to a file: an inherited stderr kept a caller's `exec.sh 2>&1 | …` pipe
    # open until the refresh finished, which is how agent tools read output (#587 review).
    mkdir -p "$PROJECT_ROOT/.claude/loop" 2>/dev/null || true
    ( { bash "$_XD/build-plan-status.sh" "$PROJECT_ROOT" --refresh 2>&1 >/dev/null || true; } \
        | grep -m1 '^WARN: ' || true ) </dev/null >"$PROJECT_ROOT/.claude/loop/build-plan-refresh.warn" 2>&1 &
  fi
fi

# ── Watch compatibility (advisory) ───────────────────────────────────────────
# The script was applied and kept. Say whether a running `run --local --watch` can apply it or
# the app needs a restart — mxtk_watch_compat (top of file) for the statements, plus theme
# SCSS/JS edited since the running app booted (the handshake's mtime is its boot, the same
# reference test-stack-up.sh uses). Never blocks, never changes the exit code.
watch_theme_changes() {  # prints up to 3 theme files newer than the run --local handshake
  _hs=""
  for _d in "$(cd "${MPR%/*}" && pwd)" "$MODEL_DIR"; do
    [ -f "$_d/.mxcli/run-local.json" ] && { _hs="$_d/.mxcli/run-local.json"; break; }
  done
  [ -n "$_hs" ] || return 0
  for _t in "$MODEL_DIR/theme" "$MODEL_DIR/themesource"; do
    [ -d "$_t" ] || continue
    find "$_t" -type d -name node_modules -prune -o -type f \( -name '*.scss' -o -name '*.js' \) \
      -newer "$_hs" -print 2>/dev/null
  done | head -3 | sed "s|^$MODEL_DIR/||"
}
# An exec that changed nothing in the model needs no restart for itself (#686): the second run of
# "exec every change twice", or a re-applied idempotent GRANT, printed "restart needed" every time,
# and each one cost a 40 s+ restart. The evidence is model-scope.py's count above (units vs HEAD,
# the model having been committed when this exec started): 0 real changes. Without that count
# (v1 single-file model, MXTK_NO_SCOPE, an uncommitted start) nothing changes here.
# Never "same" for a --patch script (opaque), nor when this exec wrote Java/JavaScript actions,
# theme, userlib or widgets beside the model (#721 review: those need a restart with 0 units
# changed). Evidence for the second: a file there newer than this exec's pre-write snapshot
# (javasource/*/proxies/ excluded: a build regenerates them). One `find`, only on this path.
_model_same() {
  [ "$PATCH_MODE" = 1 ] && return 1
  case "${SCOPE_NOTE:-}" in "scope: "[0-9]*" unit file(s) changed, 0 real"*) ;; *) return 1 ;; esac
  [ -n "${SNAP_NOW:-}" ] && [ -d "$SNAP_NOW" ] || return 1
  # An array, quoted at the call: a MODEL_DIR holding a space must not split into two find roots
  # (find would fail silently and call the model "same" — #721 review). bash 3.2-safe.
  _side=()
  for _sd in javasource javascriptsource theme themesource userlib widgets; do
    [ -d "$MODEL_DIR/$_sd" ] && _side[${#_side[@]}]="$MODEL_DIR/$_sd"
  done
  [ "${#_side[@]}" = 0 ] && return 0
  [ -z "$(find "${_side[@]}" -path '*/javasource/*/proxies' -prune -o -type f -newer "$SNAP_NOW" -print 2>/dev/null | head -1)" ]
}
_hs_present() { [ -f "$(cd "${MPR%/*}" && pwd)/.mxcli/run-local.json" ] || [ -f "$MODEL_DIR/.mxcli/run-local.json" ]; }
# After a full build into deployment/, a running `run --local --watch` serves no web client
# (/dist/index.js 404, PR #700 run-2) until it is restarted. The gate builds a copy
# (mxtk_build_tree, _common.sh), so this is the rare case: MXTK_GATE_IN_PLACE=1, no Python, or
# a copy that failed. Then, when an app is recorded, check it:
# still served → nothing; gone → app-restart.sh restarts it if the toolkit started it, or prints
# the hint (exit 6). No record → the one-line note, as before. CLIENT_RESTARTED=1 when it restarted.
CLIENT_RESTARTED=0
after_full_build() {
  if [ "${MXTK_BUILD_PLACE:-}" = copy ]; then
    echo "  full build ran in .mxtk/build/ — the running app's deployment/ was not touched"; return 0
  fi
  [ -n "${MXTK_BUILD_NOTE:-}" ] && echo "  full build ran in place (${MXTK_BUILD_NOTE}): deployment/ was rewritten"
  if _hs_present && [ -f "$_XD/app-restart.sh" ]; then
    _ar_out="$(bash "$_XD/app-restart.sh" --if-client-gone 2>&1)"; _ar_rc=$?
    printf '%s\n' "$_ar_out" | sed 's/^/  /'
    [ "$_ar_rc" = 0 ] && case "$_ar_out" in *"restarts it now"*) CLIENT_RESTARTED=1 ;; esac
  else
    echo "  $MXTK_WATCH_NOTE"
  fi
}
# What the watcher DID, not what the table above guesses (2026-12-21). A `run --local --watch
# --detach` app (mxcli v0.33+) records .mxcli/run-state.json, and `mxcli run wait` blocks until the
# watcher has applied the current source, then prints one line: "applied: build #N via reload in
# 4.5s" | "... via restart in 31.2s ..." | "failed: build #N ..." | "timeout: ...". Field probe
# (v0.33.1, small app, 2026-12-21): a page edit hot-applied in 5-9 s, a microflow created, dropped
# or dropped-and-recreated in 3-5 s (the new body served: `mxcli test --attach` saw it), an entity
# restarted the runtime itself in 31-38 s — while the table above said "restart needed" for the
# microflows (a needless 40 s restart) and for the entity (a second restart on top of the watcher's).
# Sets WT_KIND=reload|restart|failed|none and WT_LINE. Advisory: never changes the exit code.
# The wait runs AFTER the gate (a reload adds 3-5 s, a restart 30-40 s); MXTK_WATCH_WAIT=<s> bounds it
# (default 45, 0 = never ask), enforced by timeout/gtimeout when one exists, else by mxcli's own --timeout.
watch_truth() {
  WT_KIND=none; WT_LINE=""
  [ "${MXTK_WATCH_WAIT:-45}" != 0 ] && [ -n "${PMXCLI:-}" ] || return 0
  _rs=""
  for _d in "$(cd "${MPR%/*}" && pwd)" "$MODEL_DIR"; do
    [ -f "$_d/.mxcli/run-state.json" ] && { _rs="$_d/.mxcli/run-state.json"; break; }
  done
  [ -n "$_rs" ] || return 0
  grep -Eq '"watch": *true' "$_rs" && grep -Eq '"phase": *"running"' "$_rs" || return 0
  _wpid="$(sed -n 's/^ *"pid": *\([0-9][0-9]*\).*/\1/p' "$_rs" | head -1)"
  [ -n "$_wpid" ] && kill -0 "$_wpid" 2>/dev/null || return 0
  _wrc=0
  _wn="${MXTK_WATCH_WAIT:-45}"; _wt=""
  for _tc in timeout gtimeout; do command -v "$_tc" >/dev/null 2>&1 && { _wt="$_tc"; break; }; done
  _wout="$( ${_wt:+"$_wt" "$((_wn + 5))"} "$PMXCLI" run wait -q -p "$MPR" --timeout "${_wn}s" 2>&1 < /dev/null)" || _wrc=$?
  WT_LINE="$(grep -E '^(applied|failed|timeout|up to date)' <<<"$_wout" | head -1)"
  case "$WT_LINE" in
    applied*"via reload"*)  WT_KIND=reload ;;
    applied*"via restart"*) WT_KIND=restart ;;
    failed*)                WT_KIND=failed
                            WT_LINE="$(grep -A3 -E '^failed' <<<"$_wout" | head -4)" ;;
    *)                      WT_LINE="" ;;
  esac
  return 0
}
print_watch_compat() {
  if [ "$PATCH_MODE" = 1 ]; then
    _wc="restart	--patch script (opaque to the classifier — assume it needs one)"
  else
    _wc="$(mxtk_watch_compat "$SCRIPT" 2>/dev/null || true)"
  fi
  _why="${_wc#*	}"
  _theme="$(watch_theme_changes 2>/dev/null | tr '\n' ' ' || true)"
  if _model_same && [ "${_wc%%	*}" != watch ]; then
    _wc="same	"
  fi
  if [ -n "$_theme" ]; then
    [ "${_wc%%	*}" = restart ] && _why="$_why; " || _why=""
    _wc="restart"; _why="${_why}theme SCSS/JS changed since the app booted: ${_theme% }"
  fi
  WT_KIND=none; WT_LINE=""
  if [ -z "$_theme" ] && [ "${_wc%%	*}" != same ] && [ "$GATE_STATE" = pass ]; then watch_truth || true; fi
  echo ""
  if [ "$WT_KIND" = failed ]; then
    echo "→ Watch: the watcher could NOT apply this — the gate passed, but the running app still serves the old model:"
    printf '%s\n' "$WT_LINE" | sed 's/^/  /'
    echo "  Read the errors above (mxcli run wait -p $(basename "$MPR") prints them again), fix, re-exec."
    return 0
  fi
  if [ "$WT_KIND" = restart ] && [ "${_wc%%	*}" != same ]; then
    echo "→ Watch: the watcher already restarted the runtime for this: ${WT_LINE#applied: }"
    echo "  Do not run app-restart.sh on top of it. Browser sessions were dropped: sign in again before the next LOOK."
    return 0
  fi
  if [ "$WT_KIND" = reload ] && [ "${_wc%%	*}" = restart ] && [ -n "$_why" ] \
     && [ -z "$(sed -E 's/microflow (created or recreated|dropped) \(line [0-9]+\)//g; s/[; ]//g' <<<"$_why")" ]; then
    echo "→ Watch: ${WT_LINE#applied: } — no restart needed for this microflow change"
    echo "  (measured by mxcli run wait; the static table says restart, but v0.33+ hot-applies microflows)."
    return 0
  fi
  [ "$WT_KIND" = reload ] && [ "${_wc%%	*}" = watch ] && _why="${WT_LINE#applied: }${_why:+ — $_why}"
  [ "$WT_KIND" = reload ] && [ "${_wc%%	*}" = restart ] && _why="$_why [watcher reports ${WT_LINE#applied: }; for this class a stale runtime still shows as a security error, a deep link on Home or old behaviour — restart then]"
  case "${_wc%%	*}" in
    same)
      echo "→ Watch: no restart for this exec — it changed nothing in the model (${SCOPE_NOTE#scope: })."
      echo "  A restart an earlier exec asked for still stands." ;;
    restart)
      if [ "$CLIENT_RESTARTED" = 1 ]; then
        echo "→ Watch: restart needed: $_why — done: the app was restarted after the full build (above)"
        return 0
      fi
      echo "→ Watch: restart needed: $_why"
      echo "  run --local --watch keeps serving the OLD model for these. Restart this app only:"
      echo "  ./bin/app-restart.sh   (stale-runtime symptoms + what watch covers: toolkit skills/ui-loop.md)" ;;
    unknown)
      echo "→ Watch: unknown — restart if behaviour looks stale: $_why"
      echo "  Not on the watch-safe list (toolkit skills/ui-loop.md \"What watch picks up\"); if the app"
      echo "  still behaves as before this change: ./bin/app-restart.sh" ;;
    watch)
      if [ -n "$_why" ]; then echo "→ Watch: watch can apply this — $_why"
      else echo "→ Watch: watch can apply this"; fi ;;
  esac
}
[ "${GATE_KIND:-}" = full ] && [ "$GATE_STATE" = pass ] && { echo ""; after_full_build || true; }
print_watch_compat || true

if [ "$GATE_STATE" != "pass" ]; then
  echo ""
  echo "⚠️  Script applied to $MPR_BASE, but THE GATE DID NOT RUN ($GATE_STATE)."
  echo "    Nothing has verified the model, and it carries no verification stamp: the commit"
  echo "    hook will refuse it until ./bin/verify-model.sh has run the gate over it."
  log_build "⚠️ applied, UNVERIFIED" "gate $GATE_STATE${MXB_WHY:+ (mxbuild exit ${MXBUILD_EXIT:-?}: $MXB_WHY)} — model not verified"
  result_line applied-unverified yes no 5
  echo "applied, UNVERIFIED (exit 5): run ./bin/verify-model.sh before the next exec; do not re-apply this script"
  exit 5
fi

# Lint only: the write is kept and the gate passed, so the code is 4, never 1 (see Exit codes).
if [ "$LINT_RC" -eq 3 ]; then
  result_line applied-lint yes yes 4
  echo ""
  echo "✗ Script applied and mxbuild is clean, but a LINT RULE IS BLIND — this is not a pass."
  echo "  $LINT_DETAIL"
  echo "  The write is kept. Fix the rule's configuration before trusting any lint result."
  echo "gate passed, lint only (exit 4: LINT BLIND; write kept, do not re-apply)"
  exit 4
fi
if [ "$LINT_RC" -eq 1 ]; then
  echo ""
  echo "✗ Script applied and mxbuild is clean, but LINT ROSE — this is not a pass."
  echo "  $LINT_DETAIL"
  echo "  The write is kept (lint is shape, not corruption). Fix it before calling the task done."
  # Opt-in hard gate (#496): PROJECT.md `Lint gate: hard` makes a rise stop the step with 1, the
  # pre-#443 code. The write is still kept. Read the same way as `Context packs:`; env
  # MXTK_LINT_GATE wins (doctor.sh passes soft: its repair must not read 1 as "not kept").
  _lgm="${MXTK_LINT_GATE:-}"
  if [ -z "$_lgm" ]; then _first_match "$PROJECT_ROOT/PROJECT.md" '^[*_ -]*Lint gate:[*_ ]*[`]?([A-Za-z-]+)' || true; _lgm="$_FM"; fi
  case "$_lgm" in
    hard|soft|default|"") ;;
    [Hh][Aa][Rr][Dd]) _lgm=hard ;;
    [Ss][Oo][Ff][Tt]) _lgm=soft ;;
    [Dd][Ee][Ff][Aa][Uu][Ll][Tt]) _lgm=default ;;
    *) _lgm="$(printf '%s' "$_lgm" | tr 'A-Z' 'a-z')" ;;
  esac
  case "$_lgm" in hard|soft|default|"") ;; *) echo "note: 'Lint gate: $_lgm' not recognised (hard | default)" ;; esac
  if [ "$_lgm" = hard ]; then
    result_line applied-lint yes yes 1
    echo "gate passed, LINT ROSE under 'Lint gate: hard' (exit 1: write kept, do not re-apply)"
    exit 1
  fi
  result_line applied-lint yes yes 4
  echo "gate passed, lint only (exit 4: LINT ROSE; write kept, do not re-apply)"
  exit 4
fi

echo ""
result_line applied yes yes 0
echo "✓ Script applied to $MPR_BASE."
# Row identity -> commit trailers (#969). A string only, no process start (exec budget): the agent runs it.
case "$ROW_NOTE" in "row: "*) _rt="${ROW_NOTE#row: }"; echo "  commit trailers: git commit -m \"Row ${_rt%%,*}: <what>\" -m \"\$(./bin/row-trailers.sh ${_rt%% *})\" -- <paths>" ;; esac
echo ""
_EL=$(( ${EPOCHSECONDS:-$(date +%s)} - _T0 ))
_TIME_SHOWN=1
echo "  elapsed: ${_EL}s (check + snapshot + exec + mxbuild gate)"
if [ -n "$STEP_TIMES" ]; then echo "  steps: $STEP_TIMES"; fi
[ -n "$CHANGE_CLASS" ] && echo "  change class: $CHANGE_CLASS — test lane: $(change_lane)"
[ -n "$FIRST_PAGE_MODS" ] && echo "  first page row of $FIRST_PAGE_MODS: also a LOOK at 390 (phone layout) of the page(s) it wrote, on top of this mode's per-row check"
# A budget, not a gate: a normal run is 30-90 s on a healthy machine. Past 4 minutes the
# usual cause is the machine (Defender scanning every fork, OneDrive, a slow disk), and
# doctor --quick names which — the reader should not have to guess "is it me or the toolkit".
[ "$_EL" -gt "$_SLOW_S" ] && echo "  ⚠  slower than a healthy run — run doctor.sh --quick $PROJECT_ROOT to see why (spawn speed, path, OneDrive)"
echo "  Gate passed (mxbuild-clean). If the happy path / coverage checklist is ALSO"
echo "  verified for this script, rename it now: git mv <path> <path>/done-<name>"
echo "  (skills/iterative-build-loop.md — a clean gate is necessary, not sufficient)"
# `create java action ... as $$` writes javasource/<module>/actions/*.java beside the model, and a
# commit of only the .mpr + mprcontents/ builds here but not in a clone (#540). A hint, never a
# failure; same model folder as the mprcontents/ dirty check above, so both layouts resolve.
_ACTSRC=$(git status --porcelain -- "$MODEL_DIR/javasource" "$MODEL_DIR/javascriptsource" 2>/dev/null | head -5 || true)
if [ -n "$_ACTSRC" ]; then
  echo "  Action sources changed outside the model (javasource/, javascriptsource/): stage them with the .mpr."
  echo "$_ACTSRC" | sed 's/^/    /'
fi
echo ""

# --- Close the loop in Studio Pro -------------------------------------------
# An mxcli write never reaches a RUNNING Studio Pro — SP holds the model in
# memory. Printing "please restart" left the loop open and made the last step
# the user's chore, which is also how a build gets declared "done" without
# anyone ever seeing it run.
#
#   SP_RESTART=1  reopen Studio Pro after applying (opt in per run)
#   unset / 0     never touch SP, just print the hint  ← DEFAULT
#
# This used to prompt "[Y/n]" when it had a TTY, defaulting to YES. Reopening
# Studio Pro force-quits it, which DISCARDS whatever the user had unsaved — so
# the most destructive option was the one you got by pressing Enter, on a
# prompt that appears after a script has already succeeded and attention has
# moved on. That also contradicted the SP Lifecycle Rule stated twice in
# iterative-build-loop.md. Closing the loop is not worth owning the user's
# unsaved work: make reopening explicit, and never infer consent from Enter.
#
# restart-sp.sh targets only the SP holding THIS project's .mpr (via lsof), so
# a second project open in another window is unaffected.
RESTART_SP="${SP_RESTART:-0}"

if [ "$RESTART_SP" = "1" ] && [ -x "$_XD/restart-sp.sh" ]; then
  echo "→ Reopening Studio Pro..."
  # AUTO_SP=1: reaching here now requires an explicit SP_RESTART=1, so consent
  # was given deliberately rather than inferred from a keypress, and a second
  # confirm would only be unanswerable from a non-interactive caller.
  if AUTO_SP=1 "$_XD/restart-sp.sh"; then
    echo ""
    echo "  ▶ Studio Pro is reopening with your changes. Click Run Locally when it finishes loading."
  else
    echo ""
    echo "  ⚠️  Reopen failed — restart Studio Pro by hand before continuing."
  fi
else
  echo "  ⚠️  Studio Pro needs a restart to pick up these changes."
  echo "      Close $NAME in Studio Pro, reopen it, then click Run Locally."
  echo "      Or: ./bin/restart-sp.sh   (or re-run with SP_RESTART=1)"
fi
echo ""
