#!/usr/bin/env bash
# module-close.sh <Module> — the checks that run once per module, not once per script.
#
#   bin/module-close.sh Procurement
#
# Runs, in order, and writes one report: docs/progress/module-close/<Module>.md
#   1. mxcli lint, whole model; the ⚠ lines that name this module are the module's findings
#   2. model score (bin/metrics-ledger.sh record --module <M> → mxcli report), once, and one
#      .claude/loop/metrics-ledger.tsv row (result module-close) carrying it. Since 2026-11-05
#      this is where the score is taken; exec.sh scores per exec only under `Score: every exec`.
#   2b. bin/mxcli-reports.sh module <M>: architecture, security, tests, traceability JSON in docs/reports/<M>/<date>/
#      (quality is the score step 2 took); one summary line, report only (skills/mxcli-reports.md)
#   3. mxcli docker check (= mx check) and bin/theme-check.sh (the SCSS compile mx check lacks; a
#      theme that does not compile exits 1), plus a full mxbuild (bin/verify-model.sh) under `Gate mode: check`
#      when the model has not had one since its last change
#   4. bin/conformance-check.sh --module <M> --mark-built: the ledger rows this module built go
#      planned -> built, once per module instead of by hand per row (#671); then
#      bin/verify-module.sh <Module> --quick (conformance, graph sweep, coverage; diagnostic only)
#   5. bin/look-ledger.sh status: pages of this module still owed a LOOK
#   6. the lead's checklist: journeys + unit tests owed, the 390 + 1280 LOOK, and the bounded polish
#      loop (by `Pipeline mode:`, 85% / 3 rounds when balanced; `UI polish:` overrides; module-review.md)
# Then the lead does what no script can: open each owed page as each role that can reach it,
# run the module's unhappy paths, and fix every ⚠ that is real. Record those in the same report.
#
# WHY (run 2, 2026-10-26, arm C). Lint and score ran after every exec (18.3 min) and the ratchet read
# ROSE on 123 of 147 rows, because the baseline cannot be refreshed unattended. Nobody read it. Yet
# the model at row 124 held 6 SEC010 ⚠ (agent-evidence lists empty for the roles that open the page).
# Meanwhile verify-module, gate-check and the LOOK ledger ran 0 times: nothing called them.
# One command at the module boundary makes the per-module pass cheap enough to actually run.
#
# Exit: 0 report written, no ⚠ for this module · 1 report written, findings to act on · 2 usage.
# The report's first lines carry `<!-- mxtk-module-close: lint=N vm=RC -->`. bin/row-groups.sh (the
# exec.sh row-group gate) lets the next module's scripts run when lint=0, or when the lead has filled
# at least one row of section 6's Page | Role table. Findings and an empty table = not closed.
set -u
mod=${1:?usage: bin/module-close.sh <Module>}
# The .mpr and mxcli resolve through _common.sh like every project-bin script, so a two-tree
# checkout (.mpr under app/) and a multi-app folder work; `ls ./*.mpr` found neither (PR #581 review).
. "$(dirname "$0")/_common.sh"
cd "$PROJECT_ROOT" || exit 2
MPR=$(find_mpr) || exit 2
MX=$(find_project_mxcli 2>/dev/null || command -v mxcli) || { echo "module-close: no mxcli (project root or PATH)" >&2; exit 2; }
out=docs/progress/module-close; mkdir -p "$out"; rep="$out/$mod.md"
MXB=${MXTK_MXBUILD_PATH:-}
t0=$(date +%s); now() { date '+%F %H:%M'; }

lint=$("$MX" lint -p "$MPR" 2>&1 | grep -v WARNING)
mine=$(printf '%s\n' "$lint" | grep -A1 '⚠' | grep -B1 -E "\b$mod\." | grep '⚠' || true)
nmine=$(printf '%s' "$mine" | grep -c '⚠' || true)
score=$(bash bin/metrics-ledger.sh record --module "$mod" 2>&1 | tail -1)
# A metrics-ledger.sh older than `record` (locally patched, not synced): take the score unrecorded.
case "$score" in *"unknown mode"*) score=$(bash bin/metrics-ledger.sh score 2>&1 | tail -1) ;; esac
# mxcli's own report pages (architecture, security, tests, traceability) into docs/reports/<Module>/<date>/,
# one summary line here. Report only: never changes this script's exit. Reuses the score just taken (no second
# `mxcli report`); an mxcli without `report <kind>` is a NOTE (skills/mxcli-reports.md). Seconds: `rt`.
rep_line=""; rt=0
if [ -f bin/mxcli-reports.sh ]; then
  _q=""; case "$score" in score=*) _q="--quality-from .claude/loop/report-last.json" ;; esac
  _rt0=$(date +%s)
  rep_line=$(bash bin/mxcli-reports.sh module "$mod" $_q 2>&1 | head -8); rt=$(( $(date +%s) - _rt0 ))
fi
# mxcli v0.29.0 changed what this checks (ako/mxcli#568, #646): `docker check` now checks the
# project as stored, so a stale widget definition (CE0463) that passed here on v0.28 is reported
# now. That is a real finding about the model, not a toolkit regression: `mxcli fix widgets`.
# Output goes to a file, never $(...): mxbuild's deno helper can hold stdout open (#708).
# NOT reaped: mxcli starts mxbuild in a process group of its own, so mxtk_reaped (_common.sh) sees
# none of that deno; bin/doctor.sh --cleanup is the fallback. Kept on mxtk_reaped so the reap
# applies the day mxcli keeps its children in its group.
_chk_out=$(mktemp "${TMPDIR:-/tmp}/module-close-check.XXXXXX")
mxtk_reaped "$MX" docker check -p "$MPR" ${MXB:+--mxbuild-path "$MXB"} > "$_chk_out" 2>&1 < /dev/null || true
chk=$(grep -v WARNING "$_chk_out" | tail -3); rm -f "$_chk_out"
# `mx check` / `docker check` never compile the theme (SCSS): a module cannot close green on an app
# that will not start (CE6093, #837). bin/theme-check.sh: seconds; "not checked" is shown, never green.
theme_rc=0
if [ -f bin/theme-check.sh ]; then
  theme_out=$(bash bin/theme-check.sh 2>&1) || theme_rc=$?
  chk="$chk
$(printf '%s\n' "$theme_out" | tail -2)"
fi
# `Gate mode: check` (exec.sh): the module's execs were `mx check`ed, which compiles no Java. The
# module boundary is one of the natural places for the full build, so run it here when the stamp
# says the model has not had one (bin/verify-model.sh: mxbuild deploy build, stamps when clean).
# Only when the stamp itself says `kind: check`: a project that never opted in (or whose stamp is
# missing or stale) gets no unrequested build here (#587 review).
if [ -f .claude/loop/gate-kind.state ] && grep -q '^kind: check' .claude/.model-verified 2>/dev/null \
   && ! bash bin/model-stamp.sh check -q --full >/dev/null 2>&1; then
  wnote="${MXTK_WATCH_NOTE:-full build done: if the app runs with --watch, run \`mxcli run restart\` before the next LOOK}"
  chk="$chk
full build (bin/verify-model.sh): $(bash bin/verify-model.sh 2>&1 | grep -E '^(✓|✗)' | tail -2)"
  # verify-model.sh builds a copy (.mxtk/build/), so the app's deployment/ is untouched. Built in
  # place (its fallback) with a run --local app recorded: check its web client and restart it only
  # when the build removed it AND the toolkit started it (app-restart.sh --if-client-gone, #686);
  # no app recorded → the note.
  _mpd=$(dirname "$MPR")
  if [ "$(cat .claude/loop/last-full-build 2>/dev/null)" = copy ]; then
    wnote="full build ran in .mxtk/build/ — the running app's deployment/ was not touched"
  elif { [ -f "$_mpd/.mxcli/run-local.json" ] || [ -f "$(find_model_dir 2>/dev/null || echo "$_mpd")/.mxcli/run-local.json" ]; } \
     && [ -f bin/app-restart.sh ]; then
    wnote="$(bash bin/app-restart.sh --if-client-gone 2>&1 | tr '\n' ' ' | sed 's/  */ /g; s/ $//')"
  fi
  chk="$chk
$wnote"
  echo "module-close $mod: $wnote"
fi
# Before verify-module, so its conformance rung measures the ledger as it now stands. Its exit is
# not this script's verdict: verify-module's conformance rung reports the same rows right after.
marked=$(bash bin/conformance-check.sh --module "$mod" --mark-built --quiet 2>/dev/null | grep -- '--mark-built:' || true)
vm=$(bash bin/verify-module.sh "$mod" --quick 2>&1); vm_rc=$?; vm=$(printf '%s\n' "$vm" | tail -15)
look=$(bash bin/look-ledger.sh status 2>/dev/null | grep -E "\b$mod\." || true)
# Polish loop per page (module-review.md stage 4, #686): numbers from PROJECT.md `Pipeline mode:`
# (75%/3, 85%/3 default, 90%/5), `UI polish: <N>% / <R> rounds` overrides either (_common.sh).
read -r pt pr <<EOF2
$(mxtk_ui_polish "$PROJECT_ROOT")
EOF2
pt=${pt:-85}; pr=${pr:-3}; pmode=$(mxtk_pipeline_mode "$PROJECT_ROOT" 2>/dev/null || echo balanced)

{
  echo "# Module close: $mod ($(now), $(( $(date +%s) - t0 )) s of instruments)"
  echo
  # Read by bin/row-groups.sh: lint=0, or a filled row in section 6, lets the next module's scripts run.
  echo "<!-- mxtk-module-close: lint=$nmine vm=$vm_rc -->"
  echo
  echo "## 1. Lint ⚠ in $mod: $nmine"
  echo; [ -n "$mine" ] && printf '%s\n' "$mine" | sed 's/^ */- /' || echo "none"
  echo; echo "Whole model: $(printf '%s\n' "$lint" | grep -c '⚠') ⚠, $(printf '%s\n' "$lint" | grep -c 'ℹ') ℹ."
  echo; echo "## 2. Score"; echo; echo "$score"
  echo; echo "## 2b. mxcli reports (${rt} s, report only; skills/mxcli-reports.md)"; echo
  [ -n "$rep_line" ] && printf '%s\n' "$rep_line" || echo "not run (no bin/mxcli-reports.sh: run bin/sync-project.sh)"
  echo; echo "## 3. mx check"; echo; echo '```'; echo "$chk"; echo '```'
  echo; echo "## 4. verify-module --quick (exit $vm_rc)"; echo
  [ -n "$marked" ] && { echo "Ledger: ${marked#conformance }"; echo; }
  echo '```'; echo "$vm"; echo '```'
  echo; echo "## 5. LOOK owed in $mod"; echo; [ -n "$look" ] && printf '%s\n' "$look" | sed 's/^/- /' || echo "none recorded"
  # Countable round cap (PR #700 mode experiment): one row per page, `Polish: n of cap`, which the
  # lead updates per round. A template only; no gate reads it yet.
  echo; echo "## 5b. Polish rounds (one row per page; raise n each round, stop at $pr)"; echo
  echo "| Page | Polish | Fidelity | LOOK verdict | Gap logged |"
  echo "|---|---|---|---|---|"
  pages=$(printf '%s\n' "$look" | grep -oE "\b$mod\.[A-Za-z0-9_]+" | sort -u)
  if [ -n "$pages" ]; then printf '%s\n' "$pages" | while IFS= read -r pg; do echo "| $pg | Polish: 0 of $pr | | | |"; done
  else echo "| $mod.<Page> | Polish: 0 of $pr | | | |"; fi
  echo; echo "## 6. Lead: roles × pages, unhappy paths, fixes"; echo
  echo "Journeys and unit tests owed: \`./bin/affected-tests.sh --moment module --module $mod\`, then its run rows."
  echo "LOOK every page at 390 and 1280. Polish loop per page (Pipeline mode: $pmode), up to $pr rounds of fix → page-fidelity → LOOK;"
  echo "stop at fidelity ≥ $pt% AND a written LOOK with no blocking issue (a score alone never passes; UNMEASURED: the LOOK decides)."
  echo "Gap left after $pr rounds: log it in design/ui-reviews/ and report it at the gate; it does not block the module."
  echo "First LOOK: every page. Polish round 2+: re-shoot only \`./bin/look-ledger.sh reshoot $mod\` (K of N, N=$(printf '%s\n' "$pages" | sed '/^$/d' | wc -l | tr -d ' ') here); the report keeps 'N of N pages reviewed' and adds an addendum for the K."
  echo
  echo "| Page | Role | Seen (screenshot path) | Defect | Fixed in row/script |"
  echo "|---|---|---|---|---|"
} > "$rep"
# The module's full build is done when the stamp says full: record it for the pre-push hook
# (install-project-hooks.sh, .claude/loop/prepush-build.last), AFTER the report is written, so the
# next push does not build again for a report "newer than the last build" (PR #700 review).
if bash bin/model-stamp.sh check -q --full >/dev/null 2>&1; then
  { mkdir -p .claude/loop && touch .claude/loop/prepush-build.last && rm -f .claude/loop/prepush-deferred; } 2>/dev/null
fi
echo "module-close $mod: $nmine lint ⚠, verify-module exit $vm_rc, report $rep"
[ "$theme_rc" -ne 1 ] || { echo "module-close $mod: the theme does not compile (section 3) — fix it, then re-run"; exit 1; }
[ "$nmine" -eq 0 ] || exit 1
