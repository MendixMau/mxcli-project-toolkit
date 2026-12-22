#!/usr/bin/env bash
# Mechanical stage-gate checker — replaces "remember to self-check" with file-existence/grep checks.
#
# Always evaluates all stages (0-7). On a full informational run it also regenerates index.html in
# the project directory from the real results, so the dashboard can never silently drift from
# actual project state. A stage-specific run answers one question and writes nothing: that is the
# invocation used in agent loops and hooks, and a read-only query must leave no trace. The one
# exception is `--closeout <dir> <stage>` on a stage that PASSes: a passed gate moves the board.
#
# Usage: bin/gate-check.sh [--html|--no-html] [--ack-protocol [--approved-in-chat]|--force-stale] [--verbose]
#                          [--adopt <stage> --reason "..."]
#                          [--waive <stage|obligation[/module]|source/<file>|marketplace/<Name>> --reason "..."]
#                          <project-dir> [stage]
#   - With a stage-number, additionally exits non-zero if that specific stage's check fails.
#   - Without one, evaluates and reports all stages, exits 0 regardless (informational run).
#   - --html forces the dashboard write; --no-html suppresses it. Neither changes any verdict.
#   - --ack-protocol shows what protocol changed, offers the diff, and records the new toolkit
#     commit in the decision register + docs/BUILD-LOG.md. Interactive only (see below).
#   - --strict-protocol (or MXTK_STRICT_PROTOCOL=1) restores BLOCKING on protocol staleness.
#     OFF by default: staleness notifies, it does not stop the run. Opt in for CI.
#   - --force-stale (or MXTK_ACK_STALE=1) proceeds past a --strict-protocol block and writes a
#     PROTOCOL-BYPASS line to docs/BUILD-LOG.md. Meaningless without --strict-protocol, which
#     is the point: with nothing blocking there is nothing to force.
#   - --adopt <stage> --reason "..." records that this project JOINED the toolkit at <stage>.
#     Every earlier stage then reports WAIVED instead of red, and never affects an exit code.
#   - --waive <stage> --reason "..." does the same for one stage — for work a project already
#     did its own way. Both write a line into the decision register and docs/BUILD-LOG.md;
#     --reason is required, because an unexplained skip is the thing gates exist to prevent.
#   - --closeout <project-dir> <stage> runs the full evaluation and prints ONLY the stage
#     close-out / next-stage-open block (bin/lib/closeout.sh): artifacts produced, decisions
#     made in that stage, what is carried forward, this stage's verdict line verbatim, and
#     what the next stage does, how, under which skills, with which optional artifacts on
#     offer. Chat-ready markdown, meant to be pasted as-is at the gate (conversion-runbook.md
#     §1b rule 7). Always exits 0 and writes nothing: it is a recap, not a verdict — the
#     verdict is the line it quotes.
#   - --waive <obligation>[/<module>] --reason "..." waives a PASS rather than a stage — the
#     rows in bin/lib/obligations.tsv (look, sweep, journeys, coherence). `look/Orders` waives
#     one module; bare `look` waives every module. Same flag and same mandatory reason on
#     purpose: a second waiver vocabulary is a second place to look and a second thing to keep
#     in step. A waived pass reports WAIVED with its reason — never PASS.
#   - --waive source/<rel-or-basename> --reason "..." waives one SOURCE FILE of the Stage 0
#     inventory (bin/source-ledger.sh): deliberately not extracted, says who and why. The
#     ledger otherwise BLOCKS Stages 1 and 2 while any file has no disposition that holds up.
#   - --waive marketplace/<Name> --reason "..." waives one confirmed fit-gap Buy that is
#     deliberately not installed (bin/lib/marketplace-check.sh); bare `marketplace` waives all.
#
# VERDICT VOCABULARY (four, and the difference between the first two is the whole point):
#   PASS    — checked, and it holds.
#   PENDING — the artifact is not there at all. Nothing is wrong; nothing has been done yet.
#   FAIL    — something IS there and it is wrong, or a ✋ gate has artifacts but no sign-off.
#   WAIVED  — declared out of scope for this project, in writing, with a reason.
#   MANUAL  — not machine-checkable; a human must paste the evidence.
# Exit codes on a stage query: PASS/WAIVED 0, FAIL 1, MANUAL 2, PENDING 3. An informational
# run (no stage argument) still exits 0 regardless — it is a status report, not a verdict.

set -uo pipefail

# Options are collected before positionals so a project path containing spaces survives.
# The obvious `set -- $POSITIONAL` form word-splits the path and was rejected for that reason.
HTML_MODE="auto"
ACK_PROTOCOL=0
APPROVED_IN_CHAT=0
PROTOCOL_VERBOSE=0
FORCE_STALE="${MXTK_ACK_STALE:-0}"
STRICT_PROTOCOL="${MXTK_STRICT_PROTOCOL:-0}"
ADOPT_STAGE=""
WAIVE_STAGE=""
CLOSEOUT=0
WAIVER_REASON=""
declare -a GC_ARGS
GC_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --html)    HTML_MODE="always" ;;
    --no-html) HTML_MODE="never" ;;
    --ack-protocol)    ACK_PROTOCOL=1 ;;
    --approved-in-chat) APPROVED_IN_CHAT=1 ;;
    --verbose)         PROTOCOL_VERBOSE=1 ;;
    --adopt)           shift; ADOPT_STAGE="${1:-}" ;;
    --closeout)        CLOSEOUT=1; HTML_MODE="never" ;;
    --waive)           shift; WAIVE_STAGE="${1:-}" ;;
    --reason)          shift; WAIVER_REASON="${1:-}" ;;
    --force-stale)     FORCE_STALE=1 ;;
    --strict-protocol) STRICT_PROTOCOL=1 ;;
    --)        shift; while [ $# -gt 0 ]; do GC_ARGS[${#GC_ARGS[@]}]="$1"; shift; done; break ;;
    --*)       echo "Error: unknown option '$1'." >&2; exit 2 ;;
    *)         GC_ARGS[${#GC_ARGS[@]}]="$1" ;;
  esac
  shift
done
set -- ${GC_ARGS[@]+"${GC_ARGS[@]}"}

if [ $# -lt 1 ]; then
  echo "Usage: $0 [--html|--no-html] <project-dir> [stage-number]" >&2
  exit 1
fi

# --- Escape hatches, for when the gate itself is the thing blocking the room -------------
#
# MXTK_SKIP_GATES=1 — return "no verdict" immediately and do no work at all. Added during a
# training round (2026-08-25) where gate-check took 5-15 minutes per invocation on participant
# machines that could not be reproduced here: on this Mac a full run is 1.9s empty / 7.8s on a
# real project, and the artifact tree walk — the previously known slow path, see the prune
# comment further down — costs 0.30s worst case over a 107k-file project.
#
# Exits 0 DELIBERATELY, including for a stage-specific run that would normally exit non-zero
# on failure. A skipped gate must not read as a failed one, and it must not wedge a caller
# that branches on the exit code. It is loud on stderr for the same reason the WAIVED verdict
# exists: a check nobody performed has to say so, every time, or it becomes green-by-absence.
#
# MXTK_NO_FETCH=1 — keep every gate, drop only the network. The protocol-freshness check runs
# `git fetch` against the toolkit remote on EVERY invocation (see TOOLKIT_REF below) over an
# HTTPS remote with no timeout, so a proxy that swallows packets or a credential prompt nobody
# is there to answer stalls the whole run. The fallback that this forces is already designed
# and already non-blocking: local HEAD, labelled UNVERIFIED. Prefer this over SKIP_GATES —
# it keeps the verdicts and only gives up the "is your toolkit current?" answer.
if [ "${MXTK_SKIP_GATES:-0}" = "1" ]; then
  echo "gate-check: SKIPPED — MXTK_SKIP_GATES=1 is set in this environment." >&2
  echo "  No stage was evaluated and no verdict was produced. This is NOT a pass." >&2
  echo "  Re-enable with: unset MXTK_SKIP_GATES" >&2
  exit 0
fi

PROJECT_DIR="$1"
REQUESTED_STAGE="${2:-}"

# Validate the stage argument BEFORE it is ever used as an array subscript.
# bash evaluates subscripts arithmetically, so RESULTS[Stage3] dereferences a
# variable named Stage3; under `set -u` that aborts the script mid-run, and the
# abort was observed exiting 0 — a typo'd stage silently forged a passing gate.
# A gate you can pass by misspelling is not a gate.
case "$REQUESTED_STAGE" in
  ""|P|p|0|1|2|3|4|5|6|7|build-ready) ;;
  *)
    echo "Error: unknown stage '$REQUESTED_STAGE'." >&2
    echo "Valid: P, 0-7, build-ready, or omit for an informational run." >&2
    exit 2
    ;;
esac

# --closeout: the run below is evidence for ONE quoted line; everything else it prints would
# bury the block the user is meant to read. Capture stdout and stderr, restore them at the
# emit point, and never write the dashboard (HTML_MODE was forced to never above).
CLOSEOUT_LOG=""
if [ "$CLOSEOUT" = "1" ]; then
  case "$REQUESTED_STAGE" in
    P|p|[0-7]) ;;
    *) echo "Error: --closeout needs a stage (P or 0-7): bin/gate-check.sh --closeout <project-dir> <stage>" >&2; exit 2 ;;
  esac
  CLOSEOUT_LOG="$(mktemp "${TMPDIR:-/tmp}/gate-closeout.XXXXXX")"
  exec 3>&1 4>&2
  exec >"$CLOSEOUT_LOG" 2>&1
  # An early exit between here and the emit point (nonexistent project dir, ambiguous or
  # missing register, --adopt/--waive misuse, --ack-protocol paths) must not vanish into the
  # log: restore the fds, show what was captured, remove the file, keep the exit code. The
  # emit point clears this trap before its own cleanup (merge review, 2026-09-08).
  trap 'rc=$?; if [ -n "$CLOSEOUT_LOG" ] && [ -f "$CLOSEOUT_LOG" ]; then exec 1>&3 2>&4; cat "$CLOSEOUT_LOG" >&2; rm -f "$CLOSEOUT_LOG"; fi; exit $rc' EXIT
fi

# Bugs logged but not filed (docs/bugs.jsonl, bin/file-bugs.sh): one line on a full run and at
# --closeout, never on a stage query, never a verdict, never an exit code (CLAUDE.md guard rule 7:
# a reminder must not block). A finding about the toolkit or mxcli that stays in the project's
# log reaches nobody — 8 real toolkit findings sat in one project's FINDINGS.md that way. A row
# counts as open when its status is "open" or it has none (file-bugs.py's own default); a "bundled"
# row (file-bugs.sh --bundle: mailed to the maintainer) is counted on its own line, not yet filed either.
bugs_unfiled_line() {
  local f="$PROJECT_DIR/docs/bugs.jsonl" n b
  [ -f "$f" ] || return 0
  n="$(grep -E '^[[:space:]]*\{' "$f" 2>/dev/null \
       | awk '/"status"[[:space:]]*:[[:space:]]*"open"/ || !/"status"[[:space:]]*:/ { c++ } END { print c + 0 }')"
  b="$(grep -E '^[[:space:]]*\{' "$f" 2>/dev/null | grep -cE '"status"[[:space:]]*:[[:space:]]*"bundled"')"
  if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
    echo "note: $n toolkit/mxcli bug(s) logged but not filed — run bin/file-bugs.sh --auto (or --links)"
  fi
  if [ "${b:-0}" -gt 0 ] 2>/dev/null; then
    echo "note: $b toolkit/mxcli bug(s) bundled, not yet filed — mail the toolkit-bugs-*.md file, or file one with bin/file-bugs.sh --file PBUG-NN (or --links)"
  fi
  return 0
}

# Access check (project bin/security-check.sh): one advisory line on a full run and at --closeout,
# same footing as bugs_unfiled_line: never a stage verdict, never an exit code (guard rule 7).
# Reads only the tiny state file the script writes (.claude/loop/security-check.last) - gate-check
# never runs mxcli. A result recorded for an older model is reported as stale, not as clean.
# Without the script in the project: silent.
security_check_line() {
  local d="$PROJECT_DIR" last v n a m cur
  last="$d/.claude/loop/security-check.last"
  [ -f "$d/bin/security-check.sh" ] || return 0
  if [ ! -f "$d/docs/security/access-approved.txt" ]; then
    echo "note: no approved access snapshot yet - run bin/security-check.sh (who can see and do what, plus security findings); a person approves it with --approve --reason"
    return 0
  fi
  if [ ! -f "$last" ]; then
    echo "note: no recorded access check - run bin/security-check.sh"; return 0
  fi
  v="$(sed -n 's/^verdict=//p' "$last" | head -1)"; n="$(sed -n 's/^new=//p' "$last" | head -1)"
  a="$(sed -n 's/^access_changes=//p' "$last" | head -1)"; m="$(sed -n 's/^model=//p' "$last" | head -1)"
  if [ "$v" != clean ]; then
    echo "note: last access check (bin/security-check.sh) was $v (new findings ${n:-?}, access changes ${a:-?}) - run it again and show the person the result"
    return 0
  fi
  cur=""
  if [ -n "$m" ] && [ -f "$d/bin/model-stamp.sh" ]; then
    cur="$(PROJECT_ROOT="$d" bash "$d/bin/model-stamp.sh" fingerprint 2>/dev/null | head -1 | tr -d '\r')"
  fi
  if [ -z "$cur" ]; then
    echo "note: last clean access check $(sed -n 's/^date=//p' "$last" | head -1 | cut -c1-10); freshness unknown - re-run bin/security-check.sh"
  elif [ "$cur" != "$m" ]; then
    echo "note: the last clean access check is for an older model - re-run bin/security-check.sh"
  fi
  return 0
}

# Machine preflight receipt — informational only, on full runs only (stage queries run inside
# agent loops and hooks and must stay quiet). bin/doctor.sh writes the receipt; a missing one
# means nobody ever checked whether the mxbuild gate can even run on this machine, which is
# how a Windows training round shipped unverified model writes for a whole exercise. This
# line never affects a verdict or an exit code: a machine check is not a stage gate.
if [ -z "$REQUESTED_STAGE" ]; then
  bugs_unfiled_line
  security_check_line
  _DOCTOR_RECEIPT="$PROJECT_DIR/.claude/.doctor-receipt"
  if [ -f "$_DOCTOR_RECEIPT" ]; then
    case "$(cat "$_DOCTOR_RECEIPT" 2>/dev/null)" in
      *" fail="[1-9]*) echo "note: last bin/doctor.sh run on this machine reported FAILures ($(cat "$_DOCTOR_RECEIPT")) — re-run it and fix them; the mxbuild gate may be silently skipping." ;;
    esac
  else
    echo "note: bin/doctor.sh has never been run against this project on this machine. Run it once —"
    echo "      it says up front whether mxbuild/java work here (i.e. whether execs get verified at all)."
  fi
  # Verification stamp (bin/model-stamp.sh): is the model on disk the one the mxbuild gate last
  # passed? Same footing as the receipt — a note, never a verdict. The pre-commit hook is the
  # thing that enforces it; this line is so a reader of the dashboard sees it too.
  if [ -x "$PROJECT_DIR/bin/model-stamp.sh" ] && ! "$PROJECT_DIR/bin/model-stamp.sh" check -q 2>/dev/null; then
    echo "note: the model on disk is UNVERIFIED — it changed since the mxbuild gate last passed it here"
    echo "      (or never passed it). ./bin/verify-model.sh runs the gate and stamps it; the pre-commit"
    echo "      hook refuses to commit model files until then."
  fi
fi

# --waive also accepts an OBLIGATION target (bin/lib/obligations.tsv): `look/Orders` for one
# module, `sweep` for every module. Same flag, same mandatory --reason, same register — a second
# waiver vocabulary would be a second place to look and a second thing to keep in step.
# --adopt stays stage-only: adoption is a statement about where the project joined the pipeline.
_gc_is_obligation() {
  local tsv; tsv="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/obligations.tsv"
  [ -f "$tsv" ] || return 1
  awk -F'\t' -v w="$(printf '%s' "${1%%/*}" | tr '[:upper:]' '[:lower:]')" \
      '!/^#/ && $1==w && $1!="obligation" {found=1} END{exit !found}' "$tsv"
}
for opt_pair in "--adopt:$ADOPT_STAGE" "--waive:$WAIVE_STAGE"; do
  opt_name="${opt_pair%%:*}"; opt_val="${opt_pair#*:}"
  [ -n "$opt_val" ] || continue
  case "$opt_val" in
    P|p|[0-7]) continue ;;
  esac
  if [ "$opt_name" = "--waive" ] && _gc_is_obligation "$opt_val"; then continue; fi
  # A confirmed Marketplace Buy that is deliberately not installed (bin/lib/marketplace-check.sh).
  case "$opt_val" in marketplace|marketplace/?*) [ "$opt_name" = "--waive" ] && continue ;; esac
  # A SOURCE FILE is the third waivable thing: `--waive source/<rel-path-or-basename>` records
  # that a file in the Stage 0 inventory is deliberately not extracted (bin/source-ledger.sh
  # reads the line). Same flag, same mandatory reason, same register — the user's "if I agree
  # to skip it, skip it" is exactly a waiver with a name on it, never a silent gap.
  case "$opt_val" in source/?*) [ "$opt_name" = "--waive" ] && continue ;; esac
  # An ARTIFACT (bin/lib/artifact-manifest.tsv id, or a content check's id — see artifact_waived)
  # is the fourth: `--waive artifact/<id>` writes `Waived artifact <id>: <reason>`.
  case "$opt_val" in artifact/?*) [ "$opt_name" = "--waive" ] && continue ;; esac
  if [ "$opt_name" = "--waive" ]; then
    echo "Error: --waive takes a stage (P or 0-7), an obligation target, source/<file> or artifact/<id>, got '$opt_val'." >&2
    echo "Obligations (bin/lib/obligations.tsv): $(awk -F'\t' '!/^#/ && NF>=9 && $1!="obligation"{printf "%s ", $1}' \
      "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/obligations.tsv" 2>/dev/null)" >&2
    echo "  per module:  --waive look/Orders  --reason \"...\"" >&2
    echo "  every module: --waive look        --reason \"...\"" >&2
    echo "  source file:  --waive source/legacy/deck.pptx --reason \"...\"   (a row of the Stage 0 inventory)" >&2
    exit 2
  fi
  echo "Error: $opt_name takes a stage (P or 0-7), got '$opt_val'." >&2; exit 2
done
if [ -n "$ADOPT_STAGE" ] && [ -n "$WAIVE_STAGE" ]; then
  echo "Error: --adopt and --waive do different things; run them one at a time." >&2
  exit 2
fi
# A skip with no reason is the failure mode gates exist to prevent, so the reason is not
# optional and there is no default. "Recorded via --adopt" would be a sentence that says nothing
# and would be written by whichever agent found the flag first.
if { [ -n "$ADOPT_STAGE" ] || [ -n "$WAIVE_STAGE" ]; } && [ -z "$WAIVER_REASON" ]; then
  echo "Error: --adopt/--waive require --reason \"why this project does not need it\"." >&2
  echo "It is written into the register and read back by everyone who sees the WAIVED row." >&2
  exit 2
fi

if [ ! -d "$PROJECT_DIR" ]; then
  echo "Error: project directory does not exist: $PROJECT_DIR" >&2
  exit 1
fi

# Resolve the knowledge-base dir the same way this project's artifacts actually live.
# Convention: analysis/<name>/knowledge-base/ under the project dir; fall back to
# knowledge-base/ directly under the project dir if that's how the project is laid out.
#
# All matches are collected, not just the first. The old loop `break`-ed on the
# first analysis/*/knowledge-base hit, so in a repo with two workstreams the one
# that sorts first won — and every stage verdict silently described that
# workstream. Observed in PROJECT-C: a dead 3-BRD workstream sorted ahead of
# the live 18-BRD one, so Stage 1 reported PASS and Stage 2 FAIL, both about the
# wrong project, for days. Worse, the PASS was pointing at a client extraction
# the run-sheet marks "do not open".
#
# With more than one workstream a single verdict is not just wrong, it is
# meaningless — so refuse rather than guess. $GATE_WORKSTREAM selects one.
KB_DIR=""
KB_MATCHES=""
KB_COUNT=0
for candidate in "$PROJECT_DIR"/analysis/*/knowledge-base; do
  [ -d "$candidate" ] || continue
  KB_MATCHES="${KB_MATCHES}  $candidate"$'\n'
  KB_COUNT=$((KB_COUNT + 1))
  KB_DIR="$candidate"
done

if [ "$KB_COUNT" -gt 1 ]; then
  if [ -n "${GATE_WORKSTREAM:-}" ]; then
    KB_DIR="$PROJECT_DIR/analysis/$GATE_WORKSTREAM/knowledge-base"
    if [ ! -d "$KB_DIR" ]; then
      echo "Error: GATE_WORKSTREAM='$GATE_WORKSTREAM' does not resolve to a knowledge-base dir." >&2
      echo "Available:" >&2
      printf '%s' "$KB_MATCHES" >&2
      exit 2
    fi
  else
    echo "Error: $KB_COUNT workstreams found under $PROJECT_DIR/analysis/:" >&2
    printf '%s' "$KB_MATCHES" >&2
    echo "A single gate verdict cannot describe more than one. Re-run with:" >&2
    echo "  GATE_WORKSTREAM=<name> $0 $*" >&2
    exit 2
  fi
fi

if [ -z "$KB_DIR" ]; then
  for candidate in "$PROJECT_DIR/analysis/knowledge-base" "$PROJECT_DIR/knowledge-base"; do
    if [ -d "$candidate" ]; then
      KB_DIR="$candidate"
      break
    fi
  done
fi

# Resolve the analysis base (the dir that holds architecture/, design/, build-plan, etc.).
# Projects using the documented analysis/<name>/ layout keep these UNDER that dir, not at root.
# Per-stage checks must look in both places or they false-FAIL on the toolkit's own default layout.
# ANALYSIS_BASE is the parent of the knowledge-base dir when that's nested (analysis/<name>/),
# else the project root.
ANALYSIS_BASE="$PROJECT_DIR"
if [ -n "$KB_DIR" ]; then
  kb_parent="$(dirname "$KB_DIR")"
  # Only treat it as a nested base if it's actually below the project root (analysis/<name>/).
  case "$kb_parent" in
    "$PROJECT_DIR") ANALYSIS_BASE="$PROJECT_DIR" ;;
    "$PROJECT_DIR"/*) ANALYSIS_BASE="$kb_parent" ;;
  esac
fi

# Return the first existing path among "<root>/<rel>" and "<analysis-base>/<rel>".
# Usage: resolve_artifact "architecture/build-plan.md" -> echoes the path, or empty if neither.
resolve_artifact() {
  local rel="$1" p
  for p in "$PROJECT_DIR/$rel" "$ANALYSIS_BASE/$rel"; do
    if [ -e "$p" ]; then echo "$p"; return 0; fi
  done
  echo ""
  return 1
}

# resolve_artifact_nonempty() — resolve_artifact plus a size test.
#
# resolve_artifact() tests [ -e ] only, so a zero-byte file discharges a gate. That is a
# false green at a SIGN-OFF gate: the artifact a human is being asked to approve is empty.
# artifact-check.sh's _art_find() already tests [ -s ] and records ART_EMPTY; check_stage_3()
# simply never consulted it, so the two layers disagreed. Deliberately a separate function:
# changing resolve_artifact() itself affects every stage and wants its own review.
resolve_artifact_nonempty() {
  local rel="$1" p
  for p in "$PROJECT_DIR/$rel" "$ANALYSIS_BASE/$rel"; do
    if [ -s "$p" ]; then echo "$p"; return 0; fi
  done
  echo ""
  return 1
}

# Resolve a per-stage SOURCE file (intake.md, triage.md) rather than a build artifact.
#
# resolve_artifact() deliberately prefers the ROOT copy — correct for artifacts, where a root
# build-plan.md really is the project's build plan. It is wrong for a stage source file, which
# is a hand-maintained document that gets forked and abandoned: on PROJECT-D the root holds
# a July-era scaffold with one unanswered question while analysis/PROJECT-D/intake.md holds eight
# real answers, and root-first grades the file nobody has touched. So a plain
# `resolve_artifact "intake.md"` is NOT the fix — it lands on exactly the same stale file.
#
# Echoes the resolved path, or the literal AMBIGUOUS when two DIFFERENT copies exist. Two
# differing copies is not a layout a single verdict can describe; one is stale and only a human
# knows which. Byte-identical copies are not ambiguous — either one grades the same. On a flat
# project both candidates are the same path and this is a no-op.
#
# MERGE NOTE: bug02 proposed this as a shared helper; gate-check-intake-patch.md proposed the
# same logic inlined in check_stage_P, arguing it keeps resolve_artifact's semantics from
# spreading. The helper won: check_stage_0 needs byte-identical behaviour, and an inline copy is
# how the two call sites would drift apart again. Wired into check_stage_0 by bug02's patch.
resolve_stage_file() {
  local rel="$1" root_f="$PROJECT_DIR/$1" base_f="$ANALYSIS_BASE/$1"
  if [ "$root_f" != "$base_f" ] && [ -f "$root_f" ] && [ -f "$base_f" ] \
     && ! cmp -s "$root_f" "$base_f"; then
    echo "AMBIGUOUS"
    return 1
  fi
  resolve_artifact "$rel"
}

# --- Decision register (PROJECT.md) --------------------------------------------
# Two BLOCKING checks (protocol freshness, BRD drift-sync), both ✋ decision gates and Stage 7
# read the decision register. They used to hardcode "$PROJECT_DIR/PROJECT.md".
#
# Calling resolve_artifact is NOT the fix: it tries the project root first, so on a project
# whose live register lives at analysis/<name>/PROJECT.md while an abandoned stub survives at
# the root, it lands on exactly the same blank file. Observed on PROJECT-D: root register =
# 7 CONFIRMED rows, ack 11eafdf (16 Jul); live register at analysis/PROJECT-D/PROJECT.md = 42
# CONFIRMED rows, ack 13b5445 (20 Jul). A drift gate that grades the abandoned register is
# worse than no drift gate — the live register's UNSYNCED markers are invisible to it and
# every gate goes green. Measured: the unpatched script exits 0 on `<that project> 4`.
#
# So: when two DIFFERENT candidate registers exist, REFUSE. Same stance, same shape, as the
# multi-workstream refusal above — a single verdict cannot describe two registers.
# Disambiguate persistently with a "Decision register" row in CLAUDE.local.md's ## Wiring
# table, or per-run with $GATE_REGISTER.
#
# MERGE NOTE (bug02 × resolve_stage_file): two reconciliations were needed here.
#   1. STANCE. resolve_stage_file() returns AMBIGUOUS and the owning stage prints one FAIL
#      row; the register refuses hard with exit 2. They differ deliberately: an ambiguous
#      intake.md poisons one stage line, an ambiguous register poisons the two BLOCKING
#      checks that gate EVERY stage plus three verdicts, and those print before any stage
#      row exists to carry the message. There is no row to put a FAIL in, so the run stops.
#   2. IDENTICAL COPIES. bug02's draft refused on count alone. Aligned with
#      resolve_stage_file() instead: byte-identical copies are not ambiguous, either one
#      grades the same, and refusing over them is pure cry-wolf. Only differing copies refuse.
# The candidate search and the explicit-selection lookup are in bin/lib/decision-register.sh, shared
# with bin/register.sh (the writer); this block keeps what to do with them. The bug65 note (PROJECT-*.md
# siblings are candidates) and the identical-copies rule now live in that file's header.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd)/decision-register.sh"
mxtk_register_locate "$PROJECT_DIR"

# Explicit selection wins over any inference.
if [ -n "$REG_SEL" ]; then
  case "$REG_SEL" in
    /*) REGISTER="$REG_SEL" ;;
    *)  REGISTER="$PROJECT_DIR/$REG_SEL" ;;
  esac
  if [ ! -f "$REGISTER" ]; then
    echo "Error: selected decision register does not exist: $REGISTER" >&2
    echo "Fix the 'Decision register' row in CLAUDE.local.md ## Wiring, or \$GATE_REGISTER." >&2
    exit 2
  fi
elif [ "$REG_DIFFER" = "1" ]; then
  # Two differing registers. This used to exit 2 and stop the run. It no longer does: nothing in
  # this script blocks a project over a condition the project's own author can resolve in one
  # line — see the staleness rationale further down. But it cannot GUESS either, because grading
  # the wrong register silently is exactly the defect this resolution was added to close.
  #
  # So it does the third thing: says it cannot evaluate, names both candidates and both remedies,
  # and lets every gate that does NOT depend on the register report normally. REGISTER stays
  # empty, so register-dependent verdicts degrade to a stated "cannot evaluate" rather than a
  # coin flip, and the exit code reflects the requested stage's own merits.
  REGISTER=""
  REG_AMBIGUOUS=1
  echo "⚠ $REG_COUNT differing decision registers (PROJECT.md) found under $PROJECT_DIR:"
  printf '%s' "$REG_MATCHES"
  echo "  Nothing is blocked, but the ✋ decision gates and BRD drift-sync cannot be evaluated"
  echo "  until one is named — whichever were graded would be a coin flip."
  echo "  A) Name it for this run:"
  echo "       GATE_REGISTER=<path-relative-to-project-dir> $0 $*"
  echo "  B) Name it permanently, in CLAUDE.local.md ## Wiring:"
  echo "       | Decision register | analysis/<name>/PROJECT.md | the live one; the other is superseded |"
  echo ""
fi
REG_AMBIGUOUS="${REG_AMBIGUOUS:-0}"

# ── WHERE DID THIS PROJECT JOIN, AND WHAT DOES ITS ENTRY MODE NOT RUN? ──────────────────────
#
# WHY THIS EXISTS (2026-08-20, customer round). gate-check evaluated P–7 against every project
# on earth, so two completely different situations arrived as the same wall of red:
#   1. a project that has not started a stage yet, and
#   2. a project that will never start it — it wired the toolkit in at build phase, or its entry
#      mode does not run that stage at all — so no amount of work will ever clear the row.
# (2) is the corrosive one: a permanent red for an artifact nobody intends to produce teaches
# the reader that the board is noise, and by then (1) and a REAL failure look identical too.
#
# The fix is not inference. "This project looks like it is past Stage 3, stay quiet" was tried
# on 2026-08-20 in its display-layer form and reverted the same day — see the long note above
# the stage loop. Position in the list cannot tell an empty stage from a broken one.
#
# So the toolkit's own rule applies, the one Stage 0 already states for triage rows: N/A IS AN
# ANSWER AND IT IS WRITTEN DOWN. A stage is skipped because the register says so, in a line a
# human put there with a reason attached — never because a script guessed. Two forms, both read
# from the decision register (the one place gate decisions live, per CLAUDE.md):
#
#     Adopted at stage: 5 — build was underway before the toolkit was wired in
#     Waived stage 2: analysis was done in Confluence; BRDs will not be regenerated
#
# plus the entry mode, which the runbook already treats as a recorded Stage-P decision:
#
#     Entry mode: greenfield
#
# Write them with `--adopt` / `--waive`, or by hand; both spellings are read the same way.
#
# WHAT A WAIVER MAY NOT DO — see waiver_applies() below. It may excuse a stage with nothing in
# it, and it may excuse an unsigned ✋ decision (that is the toolkit's own ritual, and a project
# that did the work elsewhere never had a reason to run it). It may NOT hide a stage whose
# artifacts exist and are inconsistent: "NOT clean, 14 findings outstanding" is a fact about the
# project, and no line in a register makes it stop being one.

# Rank orders the pipeline for "earlier than". P sorts before 0 — the numbers alone cannot.
stage_rank() { case "$1" in P|p) echo 0 ;; [0-7]) echo $(( $1 + 1 )) ;; *) echo 99 ;; esac; }

# reg_field <lowercased label> — value of the first "Label: value" line in the register.
# Tolerant of markdown decoration (>, *, -, bold) because these lines get written by hand.
reg_field() {
  [ -n "$REGISTER" ] && [ -f "$REGISTER" ] || return 1
  awk -v want="$1" '
    # Skip HTML comment blocks. A register can carry a commented-out example of exactly these
    # labels — the scaffold nearly shipped one — and a waiver read out of a comment would be
    # invisible to the person who wrote it and permanent for everyone after them.
    /<!--/ { incomment = 1 }
    incomment { if ($0 ~ /-->/) incomment = 0; next }
    { line = $0
      gsub(/^[ \t>*_-]+/, "", line)
      i = index(line, ":"); if (i == 0) next
      key = tolower(substr(line, 1, i - 1)); gsub(/^[ \t]+|[ \t]+$/, "", key)
      # Bold markers only, never every asterisk: a label can end in a glob
      # ("Waived source dir/*"), and the old blanket gsub turned that key into
      # "waived source dir/" so the line never matched itself. Same rule as the
      # source-ledger.sh parser — bold hugs a path character, a glob does not.
      if (key ~ /^\*\*[^*\/ \t]/) key = substr(key, 3)
      if (key ~ /[^*\/ \t]\*\*$/) key = substr(key, 1, length(key) - 2)
      if (key != want) next
      v = substr(line, i + 1); gsub(/\*/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v)
      if (v != "") { print v; exit }
    }' "$REGISTER"
}

ADOPTED_AT=""; ADOPTED_REASON=""; WAIVED_LIST=""; WAIVED_REASON=""; ENTRY_MODE=""

# Dashes are split with parameter expansion, not a bracket expression: an em-dash inside a
# sed/awk character class is a multibyte trap on BSD userland, and these lines are hand-written
# by people who will use whichever dash their editor produces.
strip_lead_dash() { # strip_lead_dash <text> — drop a leading dash/colon and the space after it
  local t="$1"
  case "$t" in
    —*) t="${t#—}" ;; –*) t="${t#–}" ;; -*) t="${t#-}" ;; :*) t="${t#:}" ;;
  esac
  printf '%s' "$t" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}
split_reason() { # split_reason <text> — everything after the first dash separator, or nothing
  local t="$1"
  case "$t" in
    *—*) printf '%s' "${t#*—}" | sed 's/^[[:space:]]*//' ;;
    *–*) printf '%s' "${t#*–}" | sed 's/^[[:space:]]*//' ;;
    *" - "*) printf '%s' "${t#* - }" ;;
    *) printf '' ;;
  esac
}
split_head() { # split_head <text> — everything BEFORE the first dash separator
  local t="$1"
  case "$t" in
    *—*) printf '%s' "${t%%—*}" ;;
    *–*) printf '%s' "${t%%–*}" ;;
    *" - "*) printf '%s' "${t%% - *}" ;;
    *) printf '%s' "$t" ;;
  esac
}

POS_RAW="$(reg_field "adopted at stage" 2>/dev/null || true)"
if [ -n "$POS_RAW" ]; then
  ADOPTED_AT="$(printf '%s' "$POS_RAW" | awk '{print $1}' | tr -d '.,;')"
  ADOPTED_REASON="$(strip_lead_dash "$(printf '%s' "$POS_RAW" | sed 's/^[^ ]*[ ]*//')")"
  case "$ADOPTED_AT" in
    P|p|[0-7]) ;;
    *) echo "⚠ '$POS_RAW' in $REGISTER is not a stage this pipeline has — ignoring the adoption line." >&2
       ADOPTED_AT=""; ADOPTED_REASON="" ;;
  esac
fi

# Waivers, in two spellings. ONE LINE PER STAGE is what --waive writes and what the docs show,
# because a waiver is one stage's reason and a shared reason is a lie the moment a second stage
# is added for a different one (measured: two --waive runs nested "(was: …)" inside each other
# and relabelled the first stage with the second stage's reason):
#
#     Waived stage 6: QA runs in the client's own suite
#
# The aggregate spelling is still read — it is shorter to write by hand for a contiguous block,
# and projects that adopted it before the per-stage form existed must keep working:
#
#     Waived stages: 1, 2 — requirements came from the workshop deck
#
# Per-stage lines win where both name the same stage: they are the more specific statement.
WAIVED_REASONS=""   # newline-separated "STAGE<TAB>reason"
while IFS= read -r wline; do
  [ -n "$wline" ] || continue
  WAIVED_LIST="$WAIVED_LIST${wline%%	*} "
  WAIVED_REASONS="$WAIVED_REASONS$wline
"
done <<WAIVED_EOF
$(awk '
  /<!--/ { incomment = 1 }
  incomment { if ($0 ~ /-->/) incomment = 0; next }
  { line = $0
    gsub(/^[ \t>*_-]+/, "", line); gsub(/\*/, "", line)
    i = index(line, ":"); if (i == 0) next
    key = tolower(substr(line, 1, i - 1)); gsub(/^[ \t]+|[ \t]+$/, "", key)
    if (key !~ /^waived stage[ \t]+[p0-7]$/) next
    st = toupper(substr(key, length(key)))
    v = substr(line, i + 1); gsub(/^[ \t]+|[ \t]+$/, "", v)
    printf "%s\t%s\n", st, v
  }' "${REGISTER:-/dev/null}" 2>/dev/null)
WAIVED_EOF

POS_RAW="$(reg_field "waived stages" 2>/dev/null || true)"
if [ -n "$POS_RAW" ]; then
  WAIVED_REASON="$(split_reason "$POS_RAW")"
  WAIVED_LIST="$WAIVED_LIST$(split_head "$POS_RAW" | tr ',;' '  ' \
                 | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^[Pp0-7]$/) printf "%s ", toupper($i) }')"
fi

waived_reason_for() { # waived_reason_for <STAGE> — the per-stage reason, else the aggregate one
  local st="$1" r
  r="$(printf '%s' "$WAIVED_REASONS" | awk -F'\t' -v s="$st" '$1 == s { print $2; exit }')"
  [ -n "$r" ] && { printf '%s' "$r"; return 0; }
  printf '%s' "$WAIVED_REASON"
}

# Entry mode: the register first (the runbook says it is recorded CONFIRMED there), then the
# intake answer, which is where it is actually decided and the only copy a young project has.
ENTRY_RAW="$(reg_field "entry mode" 2>/dev/null || true)"
if [ -z "$ENTRY_RAW" ]; then
  ENTRY_SRC="$(resolve_stage_file "intake.md")"
  if [ -n "$ENTRY_SRC" ] && [ "$ENTRY_SRC" != "AMBIGUOUS" ] && [ -f "$ENTRY_SRC" ]; then
    ENTRY_RAW="$(awk '
      /^##[ \t]*1\./ && tolower($0) ~ /entry mode/ { insec = 1; next }
      insec && /^##[ \t]/ { exit }
      insec { line = tolower($0); gsub(/^[ \t>*_-]+/, "", line)
              if (line ~ /^(answered|answer|a|decision|assumed)[ \t]*(\([^)]*\))?[ \t]*:/) { print line; exit } }
    ' "$ENTRY_SRC")"
  fi
fi
# ONE tokeniser, shared with bin/lib/artifact-check.sh. The unanchored globs this
# replaces read "migration (not greenfield)" as greenfield, and stage_waiver() below
# then excused stages on that label. See bin/lib/entry-mode.sh for why.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd)/entry-mode.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd)/render-fresh.sh"
# The accepted shape of each parsed format, printed with its FAIL (#821 point 1; bin/lib/format-hints.sh).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd)/format-hints.sh"
# Which file IS the design system stylesheet — the CSS design-system.html links, else ds.css (#856).
# One rule for Stage 3, Stage 5, check-design-reaches-app.sh and design-audit.js.
if [ -f "$(dirname "${BASH_SOURCE[0]}")/../project-bin/_design-css.sh" ]; then
  . "$(dirname "${BASH_SOURCE[0]}")/../project-bin/_design-css.sh"
else  # a gate-check.sh copied without its toolkit: the documented names only
  mxtk_design_css() { local d; for d in "$@"; do [ -f "$d/ds.css" ] && { printf '%s\n' "$d/ds.css"; return 0; }; done; return 1; }
fi
ENTRY_MODE="$(entry_mode_token "$ENTRY_RAW")"
BUILD_TYPE_RAW="$(reg_field "build type" 2>/dev/null || true)"
# poc only when the value starts with the word poc AND never names full: "poc → full (CR-01)" is a
# switch to full, and reading it as poc excused every stage of a build that left POC (review of #828).
# "Names full" is the WORD full (mxtk_bt_names_full, project-bin/_position.sh): "fullscreen" is not.
_bt_l="$(printf '%s' "$BUILD_TYPE_RAW" | tr '[:upper:]' '[:lower:]')"
POC_CONFLICT=""
case "$_bt_l" in
  poc|poc[!a-z]*)
    if mxtk_bt_names_full "$_bt_l"; then
      BUILD_TYPE=full
      POC_CONFLICT="Build type: $BUILD_TYPE_RAW starts with poc but names full — read as a FULL build (stages owed); write Build type: poc or Build type: full"
    else BUILD_TYPE=poc; fi ;;
  *) BUILD_TYPE=full ;;
esac
# `Entry mode: poc` (#819 option 3) is the same contract as `Build type: poc` (project-bin/_position.sh)
# — unless a Build type line says full: then full wins, loudly (POC_CONFLICT, printed in the summary).
# The louder reading: a POC switched to full by editing only its Build type line keeps its gates.
if [ "$ENTRY_MODE" = poc ]; then
  case "$BUILD_TYPE:$_bt_l" in
    full:*) mxtk_bt_names_full "$_bt_l" || { BUILD_TYPE=poc; _bt_l=poc; } ;;
  esac
  case "$BUILD_TYPE" in
    full) POC_CONFLICT="Entry mode: poc but Build type: $BUILD_TYPE_RAW — read as a FULL build (stages owed); make the two lines agree (a POC: Build type: poc; a full build: the real Entry mode)" ;;
    *) BUILD_TYPE=poc ;;
  esac
fi

# stage_waiver <stage> — "<scope>|<reason>", or nothing. Most specific source of truth first.
#
# SCOPE MATTERS, and it is not decoration:
#   declared — a human wrote this stage off for this project, by name, with a reason. That is a
#              statement about the artifact, so it can also excuse an unsigned ✋ decision.
#   mode     — the entry mode says the stage does not run. That is a statement about the SHAPE of
#              the project, not about anything in it, so it excuses an EMPTY stage only. A
#              greenfield project that went and wrote a build-plan.md still needs to sign it off:
#              the plan is real, people will build from it, and "greenfield" never said otherwise.
stage_waiver() {
  local st="$1" w
  # STAGE_WAIVER_NO_DECLARED=1: only adoption and entry mode (apply_waiver asks it when a declared
  # line turned out to carry no reason).
  [ "${STAGE_WAIVER_NO_DECLARED:-0}" = "1" ] || for w in $WAIVED_LIST; do
    if [ "$w" = "$(printf '%s' "$st" | tr '[:lower:]' '[:upper:]')" ]; then
      local r; r="$(waived_reason_for "$w")"
      # A waiver with no reason is not a waiver (CLAUDE.md: WAIVED is "declared out of scope in the
      # register, with a reason"; --waive refuses to write one without --reason). A hand-written
      # `Waived stage 4:` with nothing after it read WAIVED-clean, or PASS, with no trace of the
      # line (regression experiment, 2026-11-05). Scope `noreason`: apply_waiver() FAILs the stage
      # when this line is what would have excused it, and only WARNs when it excuses nothing.
      if [ -z "$(printf '%s' "$r" | tr -d '[:space:]')" ]; then
        printf 'noreason|%s in %s has no reason — a waiver must say why; add one (bin/gate-check.sh <project> --waive %s --reason "...") or delete the line\n' \
          "$( [ -n "$(printf '%s' "$WAIVED_REASONS" | awk -F'\t' -v s="$w" '$1 == s { print 1; exit }')" ] && printf "'Waived stage %s:'" "$w" || printf "'Waived stages:'" )" \
          "$(basename "${REGISTER:-PROJECT.md}")" "$w"
        return 0
      fi
      printf 'declared|waived in %s%s\n' "$(basename "${REGISTER:-PROJECT.md}")" "${r:+ — $r}"
      return 0
    fi
  done
  # Adoption never waives Stage P. Intake is how the toolkit learns what the project IS, it costs
  # one conversation, and the adoption decision is itself a Stage-P answer. `--waive P` still can.
  if [ -n "$ADOPTED_AT" ] && [ "$st" != "P" ] && [ "$st" != "p" ] \
     && [ "$(stage_rank "$st")" -lt "$(stage_rank "$ADOPTED_AT")" ]; then
    printf 'declared|this project joined the toolkit at stage %s%s — the stage happened (or did not) before that, and is not required here\n' \
      "$ADOPTED_AT" "${ADOPTED_REASON:+: $ADOPTED_REASON}"
    return 0
  fi
  # The mode contract (conversion-runbook.md → Entry Modes; artifact-manifest.tsv column 6).
  # `Build type: poc` is its own contract whatever the entry mode: skills/poc-build.md owes its
  # steps and must-haves, not stage gates, so 0-4, 6 and 7 read "not owed (mode)" instead of a
  # PENDING row nobody may clear. Stage 5 stays checked (MANUAL), and P (the build-type answer).
  if [ "$BUILD_TYPE" = poc ]; then
    case "$st" in
      [0-4]|6|7) printf 'mode|not owed (mode: Build type: poc) — skills/poc-build.md owes steps 1–9 and its must-haves instead\n'; return 0 ;;
    esac
  fi
  # Entry mode. The runbook's Entry Modes table already says these stages do not run; until now
  # the gate did not know that, so it demanded artifacts the runbook had excused.
  case "$ENTRY_MODE" in
    requirements-driven)
      case "$st" in
        7) printf 'mode|not owed (mode: requirements-driven) — no legacy system to cut over from; if legacy data turns up, record a Stage-7 decision and this goes back to being checked (conversion-runbook.md → Entry Modes)\n'; return 0 ;;
      esac ;;
    existing-app-change)
      case "$st" in
        7) printf 'mode|not owed (mode: existing-app) — the app is live and stays live; there is no cutover (existing-app-change.md → Deliverables)\n'; return 0 ;;
      esac ;;
    a-la-carte)
      case "$st" in
        [0-7]) printf 'mode|not owed (mode: a-la-carte) — no pipeline: audit or tooling use only (existing-app-assurance.md); declare another mode to run the stages\n'; return 0 ;;
      esac ;;
  esac
  return 1
}

# waiver_applies <scope> <status> <note> — may a waiver speak for THIS verdict?
#
#   PENDING                    yes, either scope. Nothing is there and nothing needs to be.
#   FAIL with a ✋, declared    yes. That marker is only ever emitted by the decision-row gates —
#                              artifacts present, no CONFIRMED row. It is the toolkit's own
#                              sign-off ritual, and a project that did the work elsewhere never
#                              ran it. KEEP THE ✋ IN THOSE MESSAGES: it is this branch's contract.
#   FAIL with a ✋, mode        no. See the scope note above stage_waiver().
#   FAIL otherwise             no. Something was examined and it was wrong, and no line in a
#                              register makes that stop being true.
#   PASS / MANUAL              no. A pass is better news than a waiver, and MANUAL wants evidence.
waiver_applies() {
  case "$2" in
    PENDING) return 0 ;;
    FAIL)    [ "$1" = "declared" ] || return 1
             case "$3" in *✋*) return 0 ;; esac; return 1 ;;
  esac
  return 1
}

# apply_waiver <stage> <status> <note> — sets AW_STATUS / AW_NOTE: the verdict after the register's
# waivers have had their say. A declared line with no reason is not a waiver. It FAILs the stage
# only when it is the thing that would have excused it (an empty stage, an unsigned ✋) and nothing
# else does (adoption, entry mode); on a stage that passes, or one the entry mode already skips,
# it is a WARN on the line — the line is wrong, the stage is not (review of #618).
apply_waiver() {
  local st="$1" w w2
  AW_STATUS="$2"; AW_NOTE="$3"
  w="$(stage_waiver "$st")" || return 0
  if [ "${w%%|*}" = "noreason" ]; then
    if waiver_applies declared "$2" "$3"; then
      if w2="$(STAGE_WAIVER_NO_DECLARED=1 stage_waiver "$st")" && waiver_applies "${w2%%|*}" "$2" "$3"; then
        AW_NOTE="${w2#*|} · underlying check: $2 · ⚠ WARN: ${w#*|}"; AW_STATUS="WAIVED"
      else
        AW_NOTE="${w#*|} · underlying check: $2 — $3"; AW_STATUS="FAIL"
      fi
    else
      AW_NOTE="$3 · ⚠ WARN: ${w#*|}"
    fi
  elif waiver_applies "${w%%|*}" "$2" "$3"; then
    AW_NOTE="${w#*|} · underlying check: $2"; AW_STATUS="WAIVED"
  fi
}

# The pre-12828e4 Q9 body. gate-check NEVER rewrites it — the repair lives in
# sync-project.sh --repair-intake, which rewrites only when the section is byte-identical to
# this text. The hint below is therefore printed only on a byte-identical match, so the command
# it offers is one that will actually succeed and cannot lose an edited answer.
q9_stale_scaffold_text() {
  cat <<'EOF'
## 9. Interview mode: attended (default) or unattended?

Attended unless the user explicitly says otherwise. Attended = every gate question is asked
in chat and the agent waits for the answer. Unattended (opt-in only) = recommended options
are applied as ASSUMED and questions are logged in PROJECT.md for later reconciliation.
EOF
}

# Print the "## 9." section, trailing blank lines stripped.
q9_section() {
  awk '/^## 9\./{insec=1} insec && /^## /&&!/^## 9\./{insec=0} insec{print}' "$1" \
    | awk '{a[NR]=$0} END{last=NR; while(last>0 && a[last]~/^[ \t]*$/) last--; for(i=1;i<=last;i++) print a[i]}'
}

check_stage_P() {
  local f
  f="$(resolve_stage_file "intake.md")"
  if [ "$f" = "AMBIGUOUS" ]; then
    echo "FAIL|two different intake.md files — $PROJECT_DIR/intake.md and $ANALYSIS_BASE/intake.md — a single Stage P verdict cannot describe both; delete or merge the stale one (the analysis/<name>/ copy is normally the live one) and re-run"
    return
  fi
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    echo "PENDING|intake.md not found (looked in $PROJECT_DIR/ and $ANALYSIS_BASE/) — the kickoff interview has not started; bin/init-project.sh scaffolds it"
    return
  fi

  # Every "## " question section must carry an answer MARKER at the start of a line.
  #
  # The old test was an unanchored, case-sensitive substring search for "Answered" or
  # "Unverified" anywhere in the section, and it was wrong in BOTH directions:
  #   - "- Status: Not Answered" PASSED, because it contains "Answered";
  #   - a bare "Unverified." PASSED without the how-to-verify clause the FAIL message promises;
  #   - a lowercase "answered: ..." FAILED;
  #   - a real prose answer with no marker FAILED (see the known limitation below).
  #
  # MERGE NOTE — two anchored matchers were proposed and they disagree:
  #   * gate-check-intake-patch.md: case-SENSITIVE, exactly two words (Answered|Unverified), no
  #     colon required. Its argument, recorded because it is a good one: the accepted vocabulary
  #     is a runbook decision, not a script decision, and should change in the template preamble
  #     and the runbook together. It lost anyway, on two measured facts — case-sensitivity
  #     reproduces the false-FAIL on a lowercase "answered:" (bug01 §"Adjacent finding"), and
  #     accepting a bare "Unverified" keeps the FAIL message a lie.
  #   * bug03: case-insensitive, five markers, an optional parenthetical qualifier, a required
  #     colon, and "Unverified" only counts when the line also says how to verify. Chosen.
  # The qualifier branch is NOT cosmetic: PROJECT-A and PROJECT-E both write
  # "Answered (CONFIRMED):", and bug03's first draft turned both projects red by rejecting it.
  # That form is a real workspace convention and any future tightening must keep accepting it.
  #
  # GATE_INTAKE_LOOSE=1 (an escape hatch in gate-check-intake-patch.md) is deliberately NOT
  # carried over: it restores the substring match, under which "- Status: Not Answered" passes
  # again — the single worst false-green this change exists to close. The merged matcher is far
  # wider than the one that hatch was written to soften, so the migration case it covered is
  # mostly gone; a project that still needs it should widen the marker list here, in the open.
  local bad total
  bad=$(awk '
    function flush(){ if (insec && !ok) { bad = bad sep title; sep = "; " } }
    /^##[ \t]/ { flush(); insec=1; ok=0; title=$0; sub(/^##[ \t]*/,"",title); next }
    insec {
      line=$0
      gsub(/^[ \t>*_-]+/,"",line); gsub(/\*/,"",line)
      l=tolower(line)
      if (l ~ /^(answered|answer|a|decision|assumed)[ \t]*(\([^)]*\))?[ \t]*:/) ok=1
      else if (l ~ /^unverified/ && l ~ /how to verify/) ok=1
    }
    END { flush(); print bad }' "$f")
  total=$(grep -c '^##[[:blank:]]' "$f")

  # Always name the file that was graded. A Stage P line that does not is what let the
  # wrong-file bug survive for weeks: the output was locally coherent and globally wrong.
  local where=" [$f]"

  # If the offending section is the untouched pre-12828e4 Q9 boilerplate, name the repair.
  # Detection is by the gate's OWN criterion (it landed in $bad), so it cannot drift away from
  # what is graded; the byte comparison only decides whether the offered command is safe.
  local hint="" q9_a q9_b
  case "$bad" in
    *9.*)
      q9_a=$(mktemp "${TMPDIR:-/tmp}/q9a.XXXXXX") || q9_a=""
      q9_b=$(mktemp "${TMPDIR:-/tmp}/q9b.XXXXXX") || q9_b=""
      if [ -n "$q9_a" ] && [ -n "$q9_b" ]; then
        q9_section "$f" > "$q9_a"
        q9_stale_scaffold_text > "$q9_b"
        if cmp -s "$q9_a" "$q9_b"; then
          hint=" — Q9 is the untouched pre-12828e4 scaffold text, which can never pass this gate; it is byte-identical to the old template so replacing it loses nothing: bin/sync-project.sh $PROJECT_DIR --repair-intake"
        fi
        rm -f "$q9_a" "$q9_b"
      fi
      ;;
  esac

  if [ "$total" -eq 0 ]; then
    echo "FAIL|intake.md has no '## ' question sections$where"
  elif [ -z "$bad" ]; then
    echo "PASS|all $total intake questions carry an answer marker$where"
  else
    echo "FAIL|unanswered section(s) in $f: $bad — each '## ' section needs a line STARTING with 'Answered:' (Answer:/A:/Decision:/Assumed: also accepted, and a qualifier such as 'Answered (CONFIRMED):' is fine), or 'Unverified — how to verify: …'$hint"
  fi
}

# True when a 'Confirmed by:' value is an obvious "not yet" (#620): `_pending_`, TBD, n/a, a
# lone dash or question mark — markdown emphasis and surrounding punctuation stripped, case
# ignored. A whole-value match only, so "pending legal review, confirmed in chat" still passes.
_signoff_is_not_yet() {
  local v
  v=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -e 's/[_*`]//g' -e 's/^[[:space:].:]*//' -e 's/[[:space:].:]*$//')
  case "$v" in
    ''|pending|tbd|todo|tba|n/a|na|none|'-'|'--'|'?'|'??'|'…'|'...'|'—'|'–') return 0 ;;
  esac
  return 1
}

check_stage_0() {
  # MERGE NOTE: bug02 supplies the resolver (root-first resolve_artifact grades the abandoned
  # copy on a nested-layout project), bug03 supplies the anchored sign-off test. They touch
  # different halves of this function and both are applied.
  local f
  f="$(resolve_stage_file "triage.md")"
  if [ "$f" = "AMBIGUOUS" ]; then
    echo "FAIL|two different triage.md files — $PROJECT_DIR/triage.md and $ANALYSIS_BASE/triage.md — a single Stage 0 verdict cannot describe both; delete or merge the stale one (the analysis/<name>/ copy is normally the live one) and re-run"
    return
  fi
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    echo "PENDING|triage.md not found (looked in $PROJECT_DIR/ and $ANALYSIS_BASE/) — Stage 0 has not started"
    return
  fi
  # Two INDEPENDENT greps used to satisfy this: `grep -q "^## Sign-off" && grep -q "Confirmed
  # by:"`. The "Confirmed by:" line did not have to be inside ## Sign-off — or anywhere near
  # it; a quoted email or a code fence sufficed — and its VALUE was never inspected, so the
  # unedited template line "Confirmed by: [user] on [date]" passed a human-sign-off gate.
  # Now the line must live INSIDE the section AND carry a filled-in value.
  local signer
  signer=$(awk '
    /^##[ \t]+Sign-off/ { insec=1; next }
    insec && /^##[ \t]/ { exit }
    insec && tolower($0) ~ /confirmed by:/ {
      v=$0; sub(/^.*[Cc]onfirmed by:[ \t]*/,"",v)
      gsub(/^[ \t]+|[ \t]+$/,"",v); gsub(/\*/,"",v)
      print v; exit
    }' "$f")
  if [ -z "$signer" ]; then
    echo "FAIL|no non-empty 'Confirmed by:' line inside the '## Sign-off' section of $f — anything the user actually said is enough (\"confirmed in chat\", \"agreed, move on\"); it only has to not be the shipped placeholder"
  elif grep -q '\[' <<<"$signer" && [ "$ENTRY_MODE" = "existing-app-change" ] \
       && [ -s "$PROJECT_DIR/analysis/app-report.json" ]; then
    # Mapped and waiting for a change is a normal state in this mode (existing-app-change.md
    # §"Map the app first"): there is nothing to sign off yet, so this is not-started, not wrong.
    # Without it a parked project read "needs attention" forever (existing-app field run, 2026-09-22).
    echo "PENDING|app mapped (analysis/app-report.html), waiting on the change — triage.md is signed off at Stage 0b, once the user says what to work on and what it touches is written ($f, ## Sign-off)"
  elif _signoff_is_not_yet "$signer"; then
    echo "FAIL|'Confirmed by:' says the sign-off has not happened yet: \"$signer\" — ask the user, then replace it with whatever they actually said (\"confirmed in chat 2026-08-20\" is fine) ($f, ## Sign-off)"
  elif grep -q '\[' <<<"$signer" && mxtk_triage_is_pristine "$f"; then
    # Not started is not failed (#635). init-project.sh writes this file on day one, so the
    # placeholder sign-off on a scaffold nobody has touched yet is the PENDING the verdict table
    # defines ("nothing is there yet"), not a FAIL ("there and wrong"). A fresh scaffold read
    # "Needs attention" on day one. The test is sync-project.sh's own: stub marker AND an
    # unfilled {{placeholder}}. Once the sheet is filled in, the placeholder sign-off FAILs (#620).
    echo "PENDING|triage.md is the untouched scaffold init-project.sh wrote — Stage 0 has not started: fill it in per skills/source-triage.md, then ask the user to sign off ($f)"
  elif grep -q '\[' <<<"$signer"; then
    echo "FAIL|'Confirmed by:' still holds the shipped placeholder: \"$signer\" — replace it with whatever the user actually said (\"confirmed in chat 2026-08-20\" is fine; a full name is not required) ($f, ## Sign-off)"
  elif grep -qE -- 'auto-mode|interview mode:[[:space:]*`]*(auto|unattended)([^a-z]|$)' \
       <<<"$(printf '%s' "$signer" | tr '[:upper:]' '[:lower:]')"; then
    # One rule for every ✋ gate (#636, consistent with #624): an auto-mode sign-off is an
    # auto-mode ASSUMED decision. It passes only under Interview mode: auto, is listed in the
    # "confirm before release" line (auto_hand_pending), and Stage 6 FAILs until a person confirms.
    if interview_mode_is_auto; then
      echo "PASS|triage.md signed off by auto-mode (Interview mode: auto): \"$signer\" — ASSUMED; a human confirms it before release [$f]"
    else
      echo "FAIL|triage.md is signed off by auto-mode (\"$signer\"), which passes only under Interview mode: auto — ask the user, then replace it with what they said ($f, ## Sign-off)"
    fi
  else
    echo "PASS|triage.md signed off by \"$signer\" [$f]"
  fi
}

check_stage_1() {
  if [ -z "$KB_DIR" ]; then
    # An entry-mode-blind message here sent a real requirements-driven session looking for an
    # extractor it was never going to run (2026-08-20). "No knowledge-base directory" is true in
    # every mode; what to DO about it is not, and the KB for a document corpus is built by a
    # skill, not a pipeline. Name both routes rather than assuming the migration one.
    if [ "$ENTRY_MODE" = "existing-app-change" ]; then
      # Neither route above exists in this mode: there is no source to extract, only the live
      # model, and Stage 1 cannot be scoped until the user has named the change (existing-app
      # field run, 2026-09-22 — the generic hint pointed at an extractor the mode never runs).
      echo "PENDING|no knowledge-base directory yet — existing app: this stage reads the live model (Path D, skills/existing-app-change.md), scoped to the change and its blast radius. Waiting on the change is a normal state: map the app first (analysis/app-report.html, skills/app-analysis.md), then scope when the user names the change"
      return
    fi
    echo "PENDING|no knowledge-base directory yet — migration: run the extraction pipeline; requirements-driven: build the KB from the document corpus per skills/kb-generation.md (Path B). Either way it lands at analysis/<source>/knowledge-base/"
    return
  fi
  local report="$KB_DIR/extraction-report.html"
  if [ ! -f "$report" ]; then
    echo "PENDING|$report not written yet — run bin/extraction-report.sh <project-root>. It renders whatever the knowledge base holds, code-extracted or document, so this is the same command in every entry mode"
    return
  fi
  if [ ! -s "$report" ]; then
    echo "FAIL|$report exists but is empty — an extraction ran and produced nothing readable"
    return
  fi
  local kb_md="$KB_DIR/share/KB.md"
  if [ -f "$kb_md" ] && [ ! -s "$kb_md" ]; then
    echo "FAIL|share/KB.md exists but is empty"
    return
  fi

  # --- Scope-out (CAC-1b) is a SKILL, not a check here. Deliberate; read before re-adding. -----
  #
  # A blocking scope gate lived here for part of 2026-08-20 and was removed the same day. What it
  # tested was whether a `CONFIRMED` row existed in the register — i.e. whether a string was
  # present in a markdown file. An agent can write that string without asking anyone, so the gate
  # could not distinguish "the scope conversation happened" from "the row got typed", which is the
  # only thing it was there to distinguish. skills/skills-over-scripts.md, row 4 of its test table:
  # "check that X is filled in" → write the sentence, stop.
  #
  # The real defect the gate was reaching for is real: extraction on a customer round reached far
  # past the subsystems under discussion, and no later gate notices, because every later gate
  # measures whether the extraction is GOOD, never whether it is the RIGHT one. Validation-clean
  # BRDs for capabilities nobody asked for pass Stage 2, pass coverage-check, and surface during
  # the build.
  #
  # That is fixed upstream of here, by wiring: CAC-1 and CAC-1b are now named in
  # conversion-runbook.md's stage matrix, so a session running any entry mode loads them. Before
  # 2026-08-20 CAC-1 was reachable only from migration-pipeline.md, so requirements-driven and
  # greenfield sessions fired no checkpoint at all and went into extraction with no agreed scope.
  # The wiring is what fixes it; the exit code added nothing on top.
  #
  # Recovery when the conversation was skipped anyway is also a skill, not a gate:
  # skills/checkpoints/checkpoint-extraction.md holds it late, with the extraction report as its
  # input instead of the triage map — better input, since you can see what actually came out.
  # --- Extraction quality (#638): the validator's own score file, when one exists. ----------
  # migration-pipeline.md: "Phase 3 does not start until the extraction quality score >= 95%".
  # extractor-quality-loop.md makes extraction-quality*.json the proof. Stage 1 PASSed on the
  # report page's presence while that file said 62.5 / passed=false. This is a file test, not a
  # conversation test (skills-over-scripts.md): the file is the validator's, its numbers are
  # read, never typed by the gate. No file = unchanged PASS, but the line says quality was not
  # scored (no shipped pipeline writes one yet). A below-threshold extraction the user accepts
  # anyway is recorded, never silent: `Waived artifact extraction-quality: <reason>`.
  local q qv w
  q="$(stage1_quality)"
  qv="${q%%|*}"
  if [ "$qv" = "FAIL" ] || [ "$qv" = "PENDING" ]; then
    if w="$(artifact_waived extraction-quality)"; then
      q="NOTE|extraction quality below its gate but waived — $w (${q#*|})"
    elif [ "$qv" = "PENDING" ]; then
      echo "$q — or record it: gate-check.sh <project> --waive artifact/extraction-quality --reason \"...\""
      return
    else
      echo "$q — re-run the extractor's quality loop to >= threshold (skills/extractor-quality-loop.md), or record it: gate-check.sh <project> --waive artifact/extraction-quality --reason \"...\""
      return
    fi
  fi
  # CAC-1b stays a skill, not a refusal (see above) — but the PASS line no longer implies it ran.
  local scope=""
  grep -qi 'extraction scope:' "${REGISTER:-/dev/null}" 2>/dev/null \
    || scope="; no 'Extraction scope:' decision in the register yet — CAC-1b is advisory (skills/checkpoints/checkpoint-extraction.md), not checked here"
  echo "PASS|extraction-report.html present and non-empty$( [ -f "$kb_md" ] && echo ", KB.md present and non-empty"); ${q#*|}$scope"
}

# stage1_quality → "FAIL|…", "PENDING|…" or "NOTE|…" for the Stage 1 line (#638). Reads every
# extraction-quality*.json at the four places extraction-report.sh reads them: analysis/<src>/,
# its extracted/, and the same two inside the knowledge base. The rules are the skill's
# (extractor-quality-loop.md), the faults extraction-report.sh flags plus the threshold itself.
# FAIL: a file that will not parse or is not an object; no `dimensions` object; a 0 found /
# 0 expected dimension not in `confirmedZeros` (Suspicious-Zero Gate); passed=false or
# overallScore under threshold (default 95). PENDING: selfGraded with passed=true — the skill
# says the verdict "stays open" until a second mechanism scores it, so it is not-yet, not wrong.
stage1_quality() {
  local py src
  . "$TOOLKIT_DIR/bin/lib/portable.sh"
  py="$(resolve_py)" || { echo "NOTE|extraction quality not read (no Python 3 — cannot evaluate, which is not a pass)"; return; }
  src="$(dirname "$KB_DIR")"
  KB="$(native_path "$KB_DIR")" SRC="$(native_path "$src")" PROJ="$(native_path "$PROJECT_DIR")" "$py" -c '
import json, os, re, sys
kb, src, proj = os.environ["KB"], os.environ["SRC"], os.environ["PROJ"]
seen, files = set(), []
for d in (src, os.path.join(src, "extracted"), kb, os.path.join(kb, "extracted")):
    r = os.path.realpath(d)
    if r in seen or not os.path.isdir(d): continue
    seen.add(r)
    files += [os.path.join(d, f) for f in sorted(os.listdir(d)) if re.match(r"extraction-quality.*\.json$", f)]
if not files:
    print("NOTE|extraction quality NOT scored — no extraction-quality*.json (skills/extractor-quality-loop.md; no shipped pipeline writes one yet)"); sys.exit()
num = lambda v: v if isinstance(v, (int, float)) and not isinstance(v, bool) else None
bad, ok, open_ = [], [], []
for f in files:
    rel = os.path.relpath(f, proj)
    try: d = json.load(open(f))
    except Exception as e:
        bad.append("%s will not parse (%s)" % (rel, type(e).__name__)); continue
    if not isinstance(d, dict):
        bad.append("%s is not the report object" % rel); continue
    thr = num(d.get("threshold")); thr = 95 if thr is None else thr
    sc, passed = num(d.get("overallScore")), d.get("passed")
    shown = "%s / threshold %g" % ("?" if sc is None else "%g" % sc, thr)
    dims = d.get("dimensions")
    cz = d.get("confirmedZeros") if isinstance(d.get("confirmedZeros"), list) else []
    czn = {z.get("dimension") for z in cz if isinstance(z, dict)}
    zeros = [k for k, v in (dims.items() if isinstance(dims, dict) else [])
             if isinstance(v, dict) and num(v.get("found")) == 0 and num(v.get("expected")) == 0 and k not in czn]
    if not isinstance(dims, dict) or not dims:
        bad.append("%s has no `dimensions` object (%s) — nothing the overall score is an average of" % (rel, shown))
    elif zeros:
        bad.append("%s scores 0 found / 0 expected on %s, not in confirmedZeros (%s) — the Suspicious-Zero Gate needs two methods agreeing" % (rel, ", ".join(zeros), shown))
    elif passed is False or (sc is not None and sc < thr):
        bad.append("%s scores %s, passed=%s" % (rel, shown, passed))
    elif d.get("selfGraded") and passed is True:
        open_.append("%s is a self-graded pass (%s) — awaiting a second mechanism" % (rel, shown))
    elif passed is True and sc is not None:
        ok.append("%s %s" % (rel, shown))
    else:
        bad.append("%s states no passed/overallScore verdict" % rel)
if bad:
    print("FAIL|extraction quality below its gate: " + "; ".join(bad + open_))
elif open_:
    print("PENDING|extraction quality not verified yet: " + "; ".join(open_) + " (extractor-quality-loop.md: the gate verdict stays open until a second mechanism scores it)")
else:
    print("NOTE|extraction quality " + "; ".join(ok))
' 2>/dev/null || echo "NOTE|extraction quality not read (python error — cannot evaluate, which is not a pass)"
}

check_stage_2() {
  if [ -z "$KB_DIR" ]; then
    echo "PENDING|no knowledge-base directory yet — Stage 1 has not produced one"
    return
  fi
  local brd_dir="$KB_DIR/brd"
  if [ ! -d "$brd_dir" ] || [ -z "$(find "$brd_dir" -maxdepth 1 -name '*.brd.json' -print -quit 2>/dev/null)" ]; then
    echo "PENDING|no brd/*.brd.json scaffolds yet"
    return
  fi
  local validation="$KB_DIR/reports/validation-report.md"
  if [ ! -f "$validation" ]; then
    echo "PENDING|reports/validation-report.md not written yet — the BRDs have not been validated"
    return
  fi
  # Anchored and section-aware. `grep -A2 … | grep -qi clean` matched "clean" ANYWHERE in the
  # three-line window after the header, case-blind and in any polarity, so a report reading
  # "NOT clean, 14 findings outstanding" PASSED Stage 2 — and the verdict text then asserted
  # "Stop condition is Clean", i.e. the dashboard denied the gap rather than merely missing it.
  # Now: take the FIRST non-empty line of the "## Stop condition" section, strip markdown
  # decoration, and require it to START with "clean". Echo the line back so a failure is
  # diagnosable without opening the file.
  local first
  first=$(awk '
    /^##[ \t]+Stop condition/ { insec=1; next }
    insec && /^##[ \t]/       { exit }
    insec {
      line=$0
      gsub(/^[ \t>*_-]+/,"",line); gsub(/[ \t]+$/,"",line); gsub(/\*/,"",line)
      if (line == "") next
      print line; exit
    }' "$validation")
  if [ -z "$first" ]; then
    echo "FAIL|'## Stop condition' section not found or empty in $validation"
    return
  fi
  case "$(printf '%s' "$first" | tr '[:upper:]' '[:lower:]')" in
    clean|clean[^a-z0-9]*)
      # Facts lock (brd-generation.md "Running BRDs in parallel"). With 2+ BRDs a frozen identifier
      # that a BRD spells differently is a FAIL; no lock yet is a note, never a FAIL. WHY
      # (2026-10-28): facts-lock.sh reached 1 of 6 projects as advice; 20 parallel BRDs on
      # PROJECT-C carried 10 casing conflicts into Stage 3 as "open questions".
      local nbrd fl_out fl_dev fl_note="" req
      req="$(stage2_brd_required "$brd_dir"; printf '\x1f%s' "${STAGE2_BRD_JSON:-}")"
      STAGE2_BRD_JSON="${req#*$'\x1f'}"; req="${req%%$'\x1f'*}"
      case "$req" in FAIL\|*) echo "$req"; return ;; esac
      local bf; bf="$(stage2_brd_faults "$brd_dir")"
      [ -n "$bf" ] && req="${req:+$req; }$bf"
      nbrd=$(find "$brd_dir" -maxdepth 1 -name '*.brd.json' 2>/dev/null | wc -l | tr -d ' ')
      if [ "${nbrd:-0}" -ge 2 ] && [ -f "$TOOLKIT_DIR/bin/facts-lock.sh" ]; then
        if [ -f "$PROJECT_DIR/analysis/facts.lock.json" ]; then
          fl_out=$(bash "$TOOLKIT_DIR/bin/facts-lock.sh" "$PROJECT_DIR" check 2>&1)
          fl_dev=$(printf '%s\n' "$fl_out" | grep -c '^  DEVIATION' || true)
          if [ "${fl_dev:-0}" -gt 0 ]; then
            echo "FAIL|$fl_dev BRD identifier(s) contradict analysis/facts.lock.json, e.g.$(printf '%s\n' "$fl_out" | grep -m1 '^  DEVIATION' | sed 's/^  DEVIATION//') — fix the BRD to the lock's spelling (bin/facts-lock.sh <project> check lists all); a module/type/owner change or a fact \"no longer declared\" that was deliberate: bin/facts-lock.sh <project> forget <ns>/<key>, then build"
            return
          fi
          grep -q -- '^  UNFROZEN' <<<"$fl_out" && fl_note="; facts lock: contested identifiers left (bin/facts-lock.sh <project> resolve)"
          # A lock that freezes (almost) nothing is not agreement (#621): say so on the PASS line.
          local fl_thin; fl_thin="$(printf '%s\n' "$fl_out" | grep -m1 -E '^(NEAR-EMPTY|PENDING) facts-lock' | sed -E 's/^(NEAR-EMPTY|PENDING) facts-lock: //')"
          [ -n "$fl_thin" ] && fl_note="$fl_note; ⚠ facts lock: $fl_thin"
        else
          fl_note="; no facts lock for $nbrd BRDs (bin/facts-lock.sh <project> build, then resolve)"
        fi
      fi
      # Pass 1 of the process map is due at Stage 2 close (process-map.md When), after the BRDs
      # validate — i.e. exactly here. A note was what the field build ignored; this is a FAIL.
      local pm_owed; pm_owed="$(process_map_owed 2)"
      [ -n "$pm_owed" ] && { echo "$pm_owed"; return; }
      echo "PASS|brd/*.brd.json present, Stop condition reads \"$first\"${req:+; $req}$fl_note" ;;
    *)
      echo "FAIL|'## Stop condition' in $validation reads \"$first\" — it must START with \"Clean\"; a report that merely contains the word (\"NOT clean, 14 findings\") is not a clean stop" ;;
  esac
}

# artifact_waived <id> — the reason from a `Waived artifact <id>: <reason>` register line (the
# form bin/lib/artifact-check.sh already reads), or nothing. A line with no reason is not a
# waiver: reg_field returns only non-empty values. The content checks added 2026-11-05
# (required BRD sections, wireframe references, module briefs, plan dependencies, the coverage
# ledger) are skippable through this and nothing else — never through `Waived stage N`, which
# excuses an EMPTY stage, not one whose artifacts exist and disagree (waiver_applies()).
artifact_waived() {
  local r
  r="$(reg_field "waived artifact $1" 2>/dev/null)" || return 1
  [ -n "$r" ] || return 1
  printf '%s' "$r"
}

# process_map_owed <stage> → "" (nothing owed, or the map exists) or "FAIL|…".
#
# WHY (a requirements-driven field build, 2026-12-22). skills/process-map.md "When" makes the map due when the BRDs
# carry more than ~10 open questions or the register more than ~10 ASSUMED decisions, and asks a
# skip to be recorded. The gate only looked at the map once design/process-model.json existed,
# so a project that never authored it passed Stage 2 and 3 silently: one BRD with 12 open
# questions, 66 ASSUMED Decisions rows, no model, no skip line — and brd-report.html's "No process map
# yet" banner was a note nobody acted on.
#
# Counts (both stated on the FAIL line, with what they count):
#   questions — entries in the openQuestions arrays of $KB_DIR/brd/*.brd.json, WHATEVER their
#               status: an ANSWERED or ASSUMED question is still a pin on the map (Purpose);
#   assumed   — Decisions-table rows (DECISIONS_TABLE_AWK scope) with a field starting ASSUMED.
# Owed when either is > 10. The role-sharing trigger is judgement and stays with the skill.
# The way out besides drawing it — a skip line, either form:
#   `Waived artifact process-map: <reason>`  (gate-check.sh <project> --waive artifact/process-map --reason "...")
#   a Decisions row whose text names "process map" (or process-map) and the word skip/skipped,
#   any status, e.g. `| 2 | Process map skipped — one-screen app | CONFIRMED | ... |`.
# A stage that is waived or adopted past (stage_waiver, any scope with a reason) owes nothing here.
process_map_owed() {
  local st="$1" w nq=0 na=0 py f
  if w="$(stage_waiver "$st")" && [ "${w%%|*}" != "noreason" ]; then return 0; fi
  [ -n "$(resolve_artifact_nonempty "design/process-model.json")" ] && return 0
  for f in "$PROJECT_DIR"/analysis/*/design/process-model.json; do [ -s "$f" ] && return 0; done
  artifact_waived process-map >/dev/null && return 0
  if [ -n "$REGISTER" ] && [ -f "$REGISTER" ] && awk -F'|' "$DECISIONS_TABLE_AWK"'
      { h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
        if (h == "stage") { intab = 1; hdr = 1; next }
        if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
        row = tolower($0)
        if (row ~ /process[ -]map/ && row ~ /skip/) { anyf = 1; if (intab) tabf = 1 } }
      END { exit !(hdr ? tabf : anyf) }' "$REGISTER" "$REGISTER"; then
    return 0
  fi
  if [ -n "$KB_DIR" ] && [ -d "$KB_DIR/brd" ]; then
    . "$TOOLKIT_DIR/bin/lib/portable.sh"
    if py="$(resolve_py)"; then
      nq="$(BRD_DIR="$(native_path "$KB_DIR/brd")" "$py" -c '
import glob, json, os
n = 0
for p in glob.glob(os.path.join(os.environ["BRD_DIR"], "*.brd.json")):
    try: d = json.load(open(p, encoding="utf-8"))
    except Exception: continue
    q = d.get("openQuestions") if isinstance(d, dict) else None
    if isinstance(q, list): n += len(q)
print(n)' 2>/dev/null)" || nq=0
    fi
  fi
  if [ -n "$REGISTER" ] && [ -f "$REGISTER" ] && ! reg_unavailable; then
    na="$(awk -F'|' "$DECISIONS_TABLE_AWK"'
      { h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
        if (h == "stage") { intab = 1; hdr = 1; next }
        if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
        a = 0
        for (i = 3; i <= NF; i++) { v = toupper($i); gsub(/^[ \t]+|[ \t]+$/, "", v); if (v ~ /^ASSUMED([ \t]|$)/) a = 1 }
        if (a) { anyn++; if (intab) tabn++ } }
      END { print (hdr ? tabn + 0 : anyn + 0) }' "$REGISTER" "$REGISTER")"
  fi
  [ "${nq:-0}" -gt 10 ] 2>/dev/null || [ "${na:-0}" -gt 10 ] 2>/dev/null || return 0
  echo "FAIL|process map owed but absent: $nq BRD open question(s) and $na ASSUMED decision(s) in $(basename "${REGISTER:-PROJECT.md}") (either > 10 makes it due, skills/process-map.md When) and no design/process-model.json — draw it (process-map.md Steps 1-4), or record the skip: gate-check.sh <project> --waive artifact/process-map --reason \"...\", or a Decisions row naming \"process map\" and \"skipped\""
}

# stage2_brd_required <brd-dir> → "" (nothing to say), "FAIL|…", or a short note for the PASS line.
#
# WHY (regression experiment, 2026-11-05). Stage 2 read validation-report.md only. A BRD with
# its `useCases` section deleted still passed, because the report had been written before the
# deletion — while bin/brd-report.sh, run on the same files, listed the section as absent and
# exited 0 (it is a renderer, not a gate). This asks brd-report.sh, the one reader of BRD shape
# (discover-brds.sh underneath), which sections each BRD owes and lacks: its `fault` verdicts
# (owed by the BRD's provenance, or by every provenance) and a BRD that names no module. The
# rule is brd-report.sh's EXPECT table; nothing about BRD shape is restated here.
# Only BRDs under <brd-dir> are judged — the workstream this verdict describes.
# Waiver: `Waived artifact brds: <reason>`.
stage2_brd_required() {
  local brd_dir="$1" rep="$TOOLKIT_DIR/bin/brd-report.sh" out rc tmp w
  [ -f "$rep" ] || return 0
  tmp="$(mktemp "${TMPDIR:-/tmp}/gc-brd.XXXXXX")" || return 0
  # --html into a temp file: the gate must not rewrite the project's page (and a write inside the
  # project would also defeat bin/lib/gate-cache.sh, which treats any project write as a change).
  out="$(bash "$rep" "$PROJECT_DIR" --json --quiet --html "$tmp" 2>&1)"; rc=$?
  rm -f "$tmp"
  STAGE2_BRD_JSON=""; [ "$rc" = 0 ] && STAGE2_BRD_JSON="$out"   # stage2_brd_faults reads it (#640)
  case "$rc" in
    0) ;;
    4) if w="$(artifact_waived brds)"; then echo "BRD shape not checked: waived — $w"; return 0; fi
       echo "FAIL|a BRD is not valid JSON — $(printf '%s\n' "$out" | grep -m1 'not valid JSON' | sed 's/^brd-report: //') — fix it (bin/brd-report.sh <project> names it)"
       return ;;
    3) return 0 ;;   # no BRDs: the presence check above already said PENDING
    *) echo "BRD shape not checked (bin/brd-report.sh exit $rc — cannot evaluate, which is not a pass)"; return 0 ;;
  esac
  local missing py
  . "$TOOLKIT_DIR/bin/lib/portable.sh"
  py="$(resolve_py)" || { echo "BRD shape not checked (no Python 3 — cannot evaluate, which is not a pass)"; return 0; }
  missing="$(printf '%s' "$out" | BRD_DIR="$(native_path "$brd_dir")" "$py" -c '
import json, os, sys
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
norm = lambda p: os.path.normcase(os.path.realpath(p))
base = norm(os.environ["BRD_DIR"])
for b in d.get("brds", []):
    if norm(os.path.dirname(b.get("path", ""))) != base: continue
    m = b.get("missingRequired") or []
    if m: print("%s: %s" % (os.path.basename(b["path"]), ", ".join(m)))
' 2>/dev/null)"
  local note=""
  if [ -n "$missing" ]; then
    if w="$(artifact_waived brds)"; then
      note="required BRD sections absent but waived — $w ($(printf '%s' "$missing" | tr '\n' ';' | sed 's/;$//'))"
    else
      echo "FAIL|BRD(s) missing a required section — $(printf '%s' "$missing" | tr '\n' ';' | sed 's/;$//; s/;/; /g') (bin/brd-report.sh <project> explains each: owed by the BRD's provenance, or by every provenance) — restore the section, or record it: gate-check.sh <project> --waive artifact/brds --reason \"...\""
      return
    fi
  fi
  # The mechanical validator (#622). validation-report.md's "Clean" is the agent's own word; on a
  # requirements-driven project nothing else had checked it — Stage 2 PASSed on that first line
  # alone. brd-report.sh's `validation` block is brd-validation.md's mechanically decidable subset
  # (complete use cases, references that resolve, one owner per entity and rule id, tracked open
  # questions), each with its denominator. Its errors on BRDs under <brd-dir> contradict "Clean".
  # Waiver: `Waived artifact brd-validation: <reason>`.
  local vout vverdict vsum verr
  vout="$(printf '%s' "$out" | BRD_DIR="$(native_path "$brd_dir")" "$py" -c '
import json, os, sys
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
v = d.get("validation") or {}
norm = lambda p: os.path.normcase(os.path.realpath(p))
base = norm(os.environ["BRD_DIR"])
errs = [f for f in v.get("findings", []) if f.get("severity") == "error"
        and norm(os.path.dirname(f.get("brd", ""))) == base]
print("%s\t%s\t%d" % (v.get("verdict", ""), v.get("summary", ""), len(errs)))
for f in errs[:3]: print("%s [%s] %s" % (f.get("id"), f.get("check"), f.get("message")))
' 2>/dev/null)"
  vverdict="$(printf '%s\n' "$vout" | head -1 | cut -f1)"
  vsum="$(printf '%s\n' "$vout" | head -1 | cut -f2)"
  verr="$(printf '%s\n' "$vout" | head -1 | cut -f3)"
  if [ "${verr:-0}" -gt 0 ] 2>/dev/null; then
    local eg; eg="$(printf '%s\n' "$vout" | sed -n '2,4p' | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
    if w="$(artifact_waived brd-validation)"; then
      note="${note:+$note; }validator: $verr error(s) but waived — $w"
    else
      echo "FAIL|validation-report.md says Clean, but the mechanical validator finds $verr error(s) — $eg ($vsum) — fix the BRDs (bin/brd-report.sh <project> lists every finding), or record it: gate-check.sh <project> --waive artifact/brd-validation --reason \"...\""
      return
    fi
  elif [ "$vverdict" = "PASS" ]; then
    note="${note:+$note; }validator: $vsum"
  fi
  printf '%s' "$note"
}

# stage2_brd_faults <brd-dir> → "" or a note for the PASS line (#640).
#
# WHY. Stage 2 PASSed while brd-report.sh, on the same BRDs, printed FAULT lines, and the PASS
# line said nothing: the gate reads only `missingRequired` (a section key not there at all).
# The other two FAULT kinds are now named on the PASS line, never hidden by it:
#   - an UNREADABLE item key (`domainEntities[].attributes` under none of its names): the section
#     renders and those cells are unknown;
#   - a present-but-EMPTY section a code-extracted BRD owes (a capability with no microflows).
# Neither FAILs. A requirements-driven BRD legitimately names entities before it has attributes
# (Stage 3 designs them), and an enumeration-only capability has no microflows; a refusal here
# would turn correct BRDs red. The false FAULTs (#640: enumerations, a backend-only source with
# no screens) are fixed in brd-report.sh itself. Reads the JSON stage2_brd_required fetched;
# only BRDs under <brd-dir> are judged.
stage2_brd_faults() {
  local brd_dir="$1" py res
  [ -n "${STAGE2_BRD_JSON:-}" ] || return 0
  . "$TOOLKIT_DIR/bin/lib/portable.sh"
  py="$(resolve_py)" || return 0
  res="$(printf '%s' "$STAGE2_BRD_JSON" | BRD_DIR="$(native_path "$brd_dir")" "$py" -c '
import json, os, sys
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
norm = lambda p: os.path.normcase(os.path.realpath(p))
base = norm(os.environ["BRD_DIR"])
unread, empty = [], []
for b in d.get("brds", []):
    if norm(os.path.dirname(b.get("path", ""))) != base: continue
    n = os.path.basename(b["path"])
    for u in b.get("unreadable") or []: unread.append("%s: %s" % (n, u.split(" — ")[0]))
    miss = set(b.get("missingRequired") or [])
    for k, v in (b.get("verdicts") or {}).items():
        if v == "fault" and k not in miss: empty.append("%s: %s" % (n, k))
print("\x1f".join([str(len(unread)), str(len(empty)), "; ".join(unread[:3]), "; ".join(empty[:3])]))
' 2>/dev/null)" || return 0
  [ -n "$res" ] || return 0
  local nu ne eu ee msg=""
  IFS=$'\x1f' read -r nu ne eu ee <<<"$res"
  [ "${nu:-0}" -gt 0 ] 2>/dev/null && msg="$nu unreadable item key(s), e.g. $eu"
  [ "${ne:-0}" -gt 0 ] 2>/dev/null && msg="${msg:+$msg; }$ne owed section(s) left empty, e.g. $ee"
  [ -n "$msg" ] && echo "⚠ brd-report FAULT: $msg — read each (bin/brd-report.sh <project>); not a gate failure"
  return 0
}

# ✋ stages need a CONFIRMED decision row in PROJECT.md's Decisions table
# (| Stage | Decision | Status | Notes |) — artifacts alone don't pass a hard gate.
# Matches a whole table FIELD equal to CONFIRMED, never a substring of the row.
# The old pattern was `.*CONFIRMED`, which UNCONFIRMED and "NOT CONFIRMED" both
# satisfy — a row explicitly marked as not decided passed the ✋ hard gate. The
# gate whose entire purpose is "ASSUMED does not pass" was passable by a row
# that said so in the status column.
# Any field may hold the status (column order varies by project); the field must
# equal CONFIRMED exactly after trimming, so UNCONFIRMED no longer qualifies.
# When two differing registers exist, REGISTER is deliberately empty and this cannot answer.
# Callers must ask reg_unavailable() FIRST and report MANUAL — "no CONFIRMED decision found" would
# be a false negative dressed as a verdict, which is the failure this whole wave is about.
# --- Artifact search, without crawling the whole Mendix project ----------------------------
#
# WHY THIS EXISTS (2026-08-20). Four checks searched for toolkit artifacts with a bare
# `find "$PROJECT_DIR" …  -print -quit`. `-print -quit` bails on the FIRST MATCH — so the cost
# was invisible while developing against a project that had the artifact, and unbounded on one
# that did not. Find only knows there is no match once it has walked every last inode.
#
# The projects that do not have the artifact are, precisely, the ones early in the pipeline. So
# a Stage 0/1 project paid a full recursive crawl of a Mendix app root — deployment/,
# mprcontents/, theme-cache/, javasource/, userlib/, .git/, and sources/, which holds the
# client's entire legacy codebase because that is what sources/ is for. Reported as
# "gate-check was hanging" from a Windows customer round; under Git Bash, where each stat
# crosses a translation layer, "slow" and "hung" are the same observation.
#
# Toolkit artifacts live in a handful of shallow, known places. None of them is ever inside a
# Mendix build directory or the source drop, so pruning costs no coverage. Deliberately NOT
# pruned: `modules` and `resources`, because `*/architecture/modules/*-brief.md` is a real
# search path and a name-prune cannot tell that dir from the Mendix one.
MXTK_PRUNE_DIRS='.git .svn .hg node_modules deployment mprcontents theme-cache themesource
                 javasource javascriptsource mlsource userlib widgets theme .mendix-cache
                 .mendix .vscode sources'

# find_artifact <find-expression...> — same semantics as `find "$PROJECT_DIR" <expr> -print -quit`,
# minus the dead weight. Prints the first match, or nothing.
find_artifact() {
  local prune=() d first=1
  for d in $MXTK_PRUNE_DIRS; do
    if [ "$first" = 1 ]; then prune+=( -name "$d" ); first=0
    else prune+=( -o -name "$d" ); fi
  done
  find -H "$PROJECT_DIR" \( "${prune[@]}" \) -prune -o \( "$@" \) -print -quit 2>/dev/null
}

# advise <key> <message> — print an advisory the FIRST time this project sees it, then never again.
#
# For things worth saying once and not worth repeating: Stage 0/1 incompleteness, which is
# ordinary on a young project and stops being news immediately. A warning printed on every run
# is indistinguishable from noise by the third run, and the whole point of demoting these from
# blocking gates was to stop the tool nagging people who have decided to move on.
#
# State lives in .claude/, alongside the existing .guide-shown sentinel and gitignored for the
# same reason. Writing it is the one exception to "a stage query must not dirty the working
# tree": the alternative is not remembering, and not remembering is the nagging.
#
# Keys are per-advisory, so signing triage.md later does not resurrect an unrelated advisory,
# and clearing the file (or deleting .claude/.gate-advisories) makes them all show once more.
advise() {
  local key="$1" msg="$2" state="$PROJECT_DIR/.claude/.gate-advisories"
  if [ -f "$state" ] && grep -qxF "$key" "$state" 2>/dev/null; then
    return 0
  fi
  echo "" >&2
  echo "⚠ $msg" >&2
  echo "  Advisory only — Stages 0 and 1 do not block. Shown once; re-run with an empty" >&2
  echo "  $state to see it again." >&2
  mkdir -p "$PROJECT_DIR/.claude" 2>/dev/null || return 0
  printf '%s\n' "$key" >> "$state" 2>/dev/null || true
}

reg_unavailable() {
  [ "$REG_AMBIGUOUS" = "1" ] && return 0
  return 1
}
reg_unavailable_note() {
  echo "MANUAL|cannot evaluate: $REG_COUNT differing decision registers exist and none is named — see the ⚠ notice above; set GATE_REGISTER or add the CLAUDE.local.md ## Wiring row"
}

# DECISIONS_TABLE_AWK — the shared prefix every Decisions-table reader below starts with (#676):
# defined in bin/lib/decision-register.sh (sourced above, where the register is located).

has_confirmed_decision() {
  local stage="$1"
  local f="$REGISTER"
  [ -n "$f" ] && [ -f "$f" ] || return 1
  # Table-scoped: only rows of the Decisions table (a header row whose first cell is
  # "Stage") count. Scanning every pipe row let the Open-questions table
  # ("| 7 | ... | Raised at | CONFIRMED |") stand in for a stage decision. A register with
  # no such header anywhere falls back to scanning every table, as before.
  awk -F'|' -v want="$stage" "$DECISIONS_TABLE_AWK"'
    {
      h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
      if (h == "stage") { intab = 1; hdr = 1; next }
      if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
      s = $2
      gsub(/^[ \t]+|[ \t]+$/, "", s)
      sub(/^[Ss]tage[ \t]*/, "", s)
      if (s != want) next
      for (i = 3; i <= NF; i++) {
        f = toupper($i)
        gsub(/^[ \t]+|[ \t]+$/, "", f)
        # Word-anchored, not string-exact. Projects routinely write the status as
        # "CONFIRMED 2026-07-21" — status plus an inline date in one cell — and the
        # string-exact test reported "no Stage-3/Stage-4 CONFIRMED decision" over a
        # register holding eight of them (a field project, logged there as TD-07).
        # That project logged the response as treating a real gate FAIL as known-false and
        # stop reading it, which is precisely the habit gates exist to prevent.
        #
        # Still anchored at the START of the FIELD, so what d8117be bought is kept:
        # a Notes cell that merely mentions the word ("groundwork, not confirmed
        # yet") does not qualify, and neither does "NOT CONFIRMED". What this newly
        # admits is a field that BEGINS with CONFIRMED and then continues — which is
        # the convention it exists to accept.
        if (f ~ /^CONFIRMED([ \t]|$)/) { anyf = 1; if (intab) tabf = 1 }
      }
    }
    END { exit !(hdr ? tabf : anyf) }
  ' "$f" "$f"
}

# AUTO MODE AND THE ✋ GATES (#624, maintainer decision 2026-11-05). Under `Interview mode: auto`
# (resolved by bin/interview-mode.sh, aliases and all — interview-protocol.md §"What `auto`
# obliges you to do") every position is recorded `ASSUMED` with `consentBy: auto-mode`, so a
# CONFIRMED-only Stage 3/4 could never pass an unattended run: it produced every artifact and
# then FAILed twice by design, with nothing saying so. Now, in auto mode only, a Decisions row
# for the stage that is ASSUMED with `consentBy: auto-mode` and a `consentAt` satisfies the gate.
# The human is moved, not removed: auto_hand_pending() lists every such ✋ row on every run,
# whatever the mode, and Stage 6 (release readiness) FAILs while one remains. A person confirms
# or overturns one by putting their name in consentBy (any status); a row still stamped auto-mode
# counts whatever its status says. Stage 7 (cutover) stays CONFIRMED-only — it is the release itself.
interview_mode_is_auto() { [ "${INTERVIEW_MODE:-}" = "auto" ]; }

has_auto_assumed_decision() {
  local stage="$1" f="$REGISTER"
  [ -n "$f" ] && [ -f "$f" ] || return 1
  awk -F'|' -v want="$stage" -v autore="$MXTK_AUTO_STAMP_RE" "$DECISIONS_TABLE_AWK"'
    {
      h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
      if (h == "stage") { intab = 1; hdr = 1; next }
      if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
      s = $2; gsub(/^[ \t]+|[ \t]+$/, "", s); sub(/^[Ss]tage[ \t]*/, "", s)
      if (s != want) next
      row = tolower($0); gsub(/[`*]/, "", row)
      if (row !~ autore || row !~ /consentat[ \t]*:[ \t]*[0-9]/) next
      a = 0
      for (i = 3; i <= NF; i++) { v = toupper($i); gsub(/^[ \t]+|[ \t]+$/, "", v); if (v ~ /^ASSUMED([ \t]|$)/) a = 1 }
      if (a) { anyf = 1; if (intab) tabf = 1 }
    }
    END { exit !(hdr ? tabf : anyf) }
  ' "$f" "$f"
}

# auto_assumed_hint <N> — on the FAIL line of a non-auto run: say why the auto-mode row no longer counts.
auto_assumed_hint() {
  interview_mode_is_auto && return 0
  has_auto_assumed_decision "$1" || return 0
  printf ' (its Stage-%s row is ASSUMED by auto-mode, which passes only under Interview mode: auto — confirm it: Status CONFIRMED, consentBy a person)' "$1"
}

# auto_hand_pending → one id per line ("PROJECT.md:42 (Stage 3)") for every ✋-stage (0, 3, 4, 7)
# Decisions row still stamped consentBy: auto-mode, plus a triage.md whose "Confirmed by:" names
# auto-mode or the auto interview mode (field shape: "ASSUMED under Interview mode: auto on <date>").
auto_hand_pending() {
  local f="$REGISTER" t
  if [ -n "$f" ] && [ -f "$f" ]; then
    awk -F'|' -v autore="$MXTK_AUTO_STAMP_RE" -v name="$(basename "$f")" "$DECISIONS_TABLE_AWK"'
      {
        h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
        if (h == "stage") { intab = 1; hdr = 1; next }
        if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
        s = $2; gsub(/^[ \t]+|[ \t]+$/, "", s); sub(/^[Ss]tage[ \t]*/, "", s)
        if (s !~ /^[0347]$/) next
        row = tolower($0); gsub(/[`*]/, "", row)
        if (row !~ autore) next
        n++; id[n] = name ":" FNR " (Stage " s ")"; tab[n] = intab
      }
      END { for (i = 1; i <= n; i++) if (!hdr || tab[i]) print id[i] }
    ' "$f" "$f"
  fi
  t="$(resolve_stage_file "triage.md")"
  if [ -n "$t" ] && [ "$t" != "AMBIGUOUS" ] && [ -f "$t" ] && awk '
      /^##[ \t]+Sign-off/ { insec=1; next }
      insec && /^##[ \t]/ { exit }
      insec && tolower($0) ~ /confirmed by:/ {
        v = tolower($0); sub(/^.*confirmed by:/, "", v)
        # "auto-mode", or the field shape "ASSUMED under Interview mode: auto on <date>"
        if (v ~ /auto-mode|interview mode:[ \t*`]*(auto|unattended)([^a-z]|$)/) found = 1
        exit
      }
      END { exit !found }' "$t"; then
    echo "triage.md (Stage 0 sign-off)"
  fi
}

# stage_exit_recorded <N> — does the register say Stage N was APPROVED AS DONE, not merely that
# some decision was taken during it? Used only by the "approved over a failing gate" flag (#207);
# the Stage 3/4 checks keep has_confirmed_decision, where any CONFIRMED row is the evidence that
# the stage's interview was held.
#
# Why not has_confirmed_decision (#477). Any CONFIRMED row whose Stage cell is N counted as the
# approval, so a stage still being worked on raised the flag the moment the user answered any
# question in it: a Stage-5 build with "| 5 | Sub-agents run on Sonnet | CONFIRMED |" read
# "APPROVED OVER A FAILING GATE", and status.sh told the lead to re-open an approval nobody gave,
# burying the real gap (PENDING obligations) under a wrong diagnosis.
#
# The register has no dedicated exit row (init-project.sh writes `| Stage | Decision | Status |
# Notes |`; conversion-runbook.md §2 closes a gate on "its ✋ decisions CONFIRMED and gate-check
# run"), so a stage counts as approved on either of two pieces of evidence, both in CONFIRMED
# rows of the Decisions table (same table scoping and status anchoring as above):
#   1. an explicit exit row for Stage N, in one of four wordings:
#        "Stage N approved|exit…|gate: signed off|closed|complete|done|passed" (separators may be
#        spaces, ":", "-", or an em/en dash: "Stage 4 — approved with conditions");
#        "Approved: Stage N …";
#        "Gate approved|signed off|passed|closed" ("gate" as the first word);
#        "<artifact> approved|signed off", the artifact from a fixed list (build plan, plan,
#        blueprint, architecture, design (system), wireframes, scope, triage, BRDs,
#        requirements), so domain decisions ("Requests over 5k must be approved") never match.
#      No checkpoint writes such a row today, so in practice rule 2 does the work; having the
#      CAC checkpoint write one is the follow-up.
#   2. the project moved past it: Stage N has CONFIRMED rows of its own AND a CONFIRMED row for
#      a later stage up to 6 exists (the #207 field case: a Stage-4 approval, then 47 scripts
#      built on it). Stage 7 is excluded and so is any row reading N/A / skip / no cutover:
#      checkpoint-cutover.md and existing-app-change.md tell projects to record "No legacy
#      system, no cutover" early, and that is not evidence that Stage 5 was signed off. A stage
#      with no rows of its own is never "approved" by a forward-filed decision either.
# A mid-stage decision is neither, so it no longer raises the flag.
stage_exit_recorded() {
  local stage="$1"
  local f="$REGISTER"
  [ -n "$f" ] && [ -f "$f" ] || return 1
  awk -F'|' -v want="$stage" "$DECISIONS_TABLE_AWK"'
    function rank(s) { s = toupper(s); if (s == "P") return 0; if (s ~ /^[0-7]$/) return s + 1; return -1 }
    BEGIN {
      wr = rank(want); w = tolower(want); r6 = rank("6")
      # Separators: space, tab, colon, hyphen, or an em/en dash. The dashes are multi-byte, so
      # they are an alternation, never inside a bracket class (POSIX awk reads bytes there).
      SEP = "([ \t:-]|—|–)*"
      ARTS = "^(the )?(build plan|plan|blueprint|architecture|design( system)?|wireframes?|scope|triage|brds?|requirements)"
    }
    {
      h = tolower($2); gsub(/^[ \t]+|[ \t]+$/, "", h)
      if (h == "stage") { intab = 1; hdr = 1; next }
      if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
      s = $2
      gsub(/^[ \t]+|[ \t]+$/, "", s)
      sub(/^[Ss]tage[ \t]*/, "", s)
      confirmed = 0
      for (i = 3; i <= NF; i++) {
        f = toupper($i); gsub(/^[ \t]+|[ \t]+$/, "", f)
        if (f ~ /^CONFIRMED([ \t]|$)/) confirmed = 1
      }
      if (!confirmed) next
      d = tolower($3); gsub(/^[ \t]+|[ \t.]+$/, "", d)
      r = rank(s)
      if (wr >= 0 && r > wr && r <= r6 && d !~ /(^|[^a-z])(n\/a|not applicable|skip(ped|s)?|no cutover)([^a-z]|$)/) {
        if (intab) tlater = 1; alater = 1
      }
      if (tolower(s) != w) next
      if (intab) town = 1; aown = 1
      if (d ~ ("(^|[^a-z0-9])stage[ \t]*" w SEP "((gate|exit)" SEP ")?(approv|sign|closed|complete|done|passed)") ||
          d ~ ("^approved" SEP "stage[ \t]*" w "([^0-9]|$)") ||
          d ~ ("^gate" SEP "(approved|signed[ -]off|sign-off|passed|closed)") ||
          d ~ (ARTS SEP "(approved|signed[ -]off)$")) {
        if (intab) texit = 1; aexit = 1
      }
    }
    END { exit !(hdr ? (texit || (town && tlater)) : (aexit || (aown && alater))) }
  ' "$f" "$f"
}

# Counts the Screen Inventory table in design/target-ui.md (design-artifacts.md Step 2): a
# markdown table under a "## Screen Inventory" heading, one row per screen. Prints two numbers
# separated by a space: total inventoried rows, and how many of those rows record that the
# screen reuses another screen's wireframe (design-artifacts.md Step 2/3 — a row whose text
# mentions "reuse", "same as" or "shares" does not need its own design/wireframes/*.html file).
# Prints "0 0" when the file has no such heading/table (caller keeps today's behaviour then).
count_screen_inventory() {
  awk '
    { line = $0; low = tolower(line) }
    low ~ /^##+[ \t]*screen inventory/ { insec = 1; seenheader = 0; next }
    insec && low ~ /^##+/ { insec = 0 }
    insec && line ~ /^\|/ {
      if (seenheader == 0) { seenheader = 1; next }             # header row
      if (line ~ /^\|[ \t]*:?-+:?[ \t]*\|/) next                # separator row
      n++
      if (low ~ /reuse|same as|shares/) r++
      next
    }
    END { printf "%d %d\n", n+0, r+0 }
  ' "$1"
}

# wireframe_refs_missing <wireframes-dir> <docs, one per line> → "doc: ref, ref; doc: ref" for every
# wireframe a document names that is not on disk (non-empty), or nothing.
#
# WHY (regression experiment, 2026-11-05). The one wireframe check was the Screen Inventory count,
# and it is skipped whenever design/target-ui.md is absent — so a wireframe that the module
# definitions and the build plan point at could be deleted and Stage 3 and 4 stayed PASS. The
# denominator here is what the documents themselves cite, which exists in every project that has
# any: a path `wireframes/<name>.html` (with or without `design/`), or a bare `<name>.html` in a
# table column headed Wireframe / Source screen (module definitions write it that way). A
# placeholder (`<kebab-case page>.html`, a glob) is not a reference. A bare name may sit anywhere
# under design/wireframes/ (per-flow subfolders are legal, check_stage_3 recurses too).
wireframe_refs_missing() {
  local wdir="$1" docs="$2" doc kind ref out="" refs miss
  [ -n "$wdir" ] && [ -d "$wdir" ] || return 0
  while IFS= read -r doc; do
    [ -n "$doc" ] && [ -f "$doc" ] || continue
    refs="$(tr -d '\r' < "$doc" | awk '
      function trim(s) { gsub(/[`*]/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
      { line = $0
        while (match(line, /wireframes\/[A-Za-z0-9_.\/-]+\.html/)) {
          print "P\t" substr(line, RSTART + 11, RLENGTH - 11); line = substr(line, RSTART + RLENGTH) }
      }
      # Header = the row above a |---| separator; its columns hold until the next header.
      /^[ \t]*\|[ \t:|-]+$/ { n = split(prev, c, "|"); split("", wcol)
        for (i = 2; i < n; i++) { h = tolower(trim(c[i]))
          wcol[i] = (h ~ /wireframe/) ? "B" : (h ~ /source screen/) ? "S" NR "_" i : "" }
        next }
      /^[ \t]*\|/ {
        prev = $0
        n = split($0, c, "|")
        for (i = 2; i < n; i++) if (wcol[i] != "") { v = trim(c[i]); if (v ~ /^[A-Za-z0-9_.-]+\.html$/) print wcol[i] "\t" v }
        next
      }
      /^#/ { split("", wcol) }' | sort -u)"
    # A "Source screen" column (architecture-blueprint.md's page table) holds a wireframe name on
    # a requirements-driven project and a LEGACY screen on a migration one (order-list.component
    # .html). It is read as wireframes only when at least one of its names is a wireframe on disk;
    # a column none of whose names resolve is the legacy kind and is not this check's (review of #618).
    local wf_groups="" found
    while IFS="$(printf '\t')" read -r kind ref; do
      case "$kind" in S*) ;; *) continue ;; esac
      found="$(find "$wdir" -name "$ref" -type f -size +0c -print -quit 2>/dev/null)"
      [ -n "$found" ] && wf_groups="$wf_groups $kind "
    done <<EOF_REFS
$refs
EOF_REFS
    miss=""
    while IFS="$(printf '\t')" read -r kind ref; do
      [ -n "$ref" ] || continue
      case "$kind" in
        P) [ -s "$wdir/$ref" ] && continue ;;
        S*) case "$wf_groups" in *" $kind "*) ;; *) continue ;; esac
            [ -n "$(find "$wdir" -name "$ref" -type f -size +0c -print -quit 2>/dev/null)" ] && continue ;;
        B) [ -n "$(find "$wdir" -name "$ref" -type f -size +0c -print -quit 2>/dev/null)" ] && continue ;;
      esac
      miss="${miss:+$miss, }$ref"
    done <<EOF_REFS
$refs
EOF_REFS
    [ -n "$miss" ] && out="${out:+$out; }${doc#"$PROJECT_DIR"/}: $miss"
  done <<EOF_DOCS
$docs
EOF_DOCS
  printf '%s' "$out"
}

# stage3_ref_docs <architecture-dir> <design-dir> — the Stage-3 documents that cite wireframes:
# architecture/*.md and architecture/modules/**.md, minus the Stage-4 artifacts (build plan,
# module briefs, coverage ledgers — check_stage_4 reads those), plus design/*.md.
stage3_ref_docs() {
  local a="$1" d="$2" f
  for f in "$a"/*.md "$a"/modules/*.md "$a"/modules/*/*.md "$d"/*.md; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in
      build-plan.md|module-brief.md|*-brief.md|coverage-ledger.md|*-coverage-ledger.md) continue ;;
    esac
    printf '%s\n' "$f"
  done
}

check_stage_3() {
  # Collect ALL FOUR results before reporting. This used to be a chain of first-failure
  # returns, so the message was always about the first gap in source order and never about
  # the state of the stage: a project with a design system, wireframes and a blueprint but
  # no fit-gap.md was told "not started". One line, everything missing AND everything
  # present, so the reader can see how far along they actually are.
  #
  # Every test is [ -s ], not [ -e ]: see resolve_artifact_nonempty().
  local fit_gap design_system wireframes_dir blueprint_html wf_hit wf_note=""
  fit_gap="$(resolve_artifact_nonempty "architecture/fit-gap.md")"
  design_system="$(resolve_artifact_nonempty "design/design-system.html")"
  blueprint_html="$(resolve_artifact_nonempty "architecture/blueprint.html")"

  # Wireframes: recurse, and require a NON-EMPTY file. -maxdepth 1 meant a real wireframe at
  # design/wireframes/<flow>/list.html was invisible while a zero-byte file at the top level
  # counted — the same line rejected the real one and accepted the empty one.
  wireframes_dir="$(resolve_artifact "design/wireframes")"
  wf_hit=""
  if [ -n "$wireframes_dir" ]; then
    wf_hit="$(find "$wireframes_dir" -name '*.html' -type f -size +0c -print -quit 2>/dev/null)"
  fi

  local missing="" present=""
  [ -z "$fit_gap" ]        && missing="$missing architecture/fit-gap.md"      || present="$present architecture/fit-gap.md"
  [ -z "$design_system" ]  && missing="$missing design/design-system.html"    || present="$present design/design-system.html"
  [ -z "$wf_hit" ]         && missing="$missing design/wireframes/*.html"     || present="$present design/wireframes/*.html"
  [ -z "$blueprint_html" ] && missing="$missing architecture/blueprint.html"  || present="$present architecture/blueprint.html"

  if [ -n "$missing" ]; then
    local note=""
    # Distinguish absent from present-but-empty: they need different actions, and the old
    # "missing" wording sent people looking for a file that was sitting right there.
    local rel
    for rel in architecture/fit-gap.md design/design-system.html architecture/blueprint.html; do
      if [ -z "$(resolve_artifact_nonempty "$rel")" ] && [ -n "$(resolve_artifact "$rel")" ]; then
        note="$note; $rel exists but is EMPTY (0 bytes)"
      fi
    done
    if [ -z "$wf_hit" ] && [ -n "$wireframes_dir" ] && [ -n "$(find "$wireframes_dir" -name '*.html' -type f -print -quit 2>/dev/null)" ]; then
      note="$note; design/wireframes holds only zero-byte .html"
    fi
    echo "PENDING|missing:${missing:- none} | present:${present:- none}${note} (design-artifacts.md Step 3 wants one wireframe per screen; architecture-blueprint.md Step 7 the blueprint render)"
    return
  fi
  # The stylesheet the showcase links is the one Stage 5's design-reaches-app obligation and
  # design-audit read (_design-css.sh, #856). Said here, at the gate that signs the showcase off,
  # so a name no later check can find is a visible note now and not an owed obligation forever.
  # A note, never a verdict: nothing new blocks.
  local ds_css ds_dir
  ds_dir="$(dirname "$design_system")"
  if ds_css="$(mxtk_design_css "$ds_dir")"; then
    case "$ds_css" in "$ds_dir/ds.css") ;; *) wf_note="$wf_note; design system stylesheet: design/${ds_css#"$ds_dir"/} (what design-system.html links)" ;; esac
  else
    wf_note="$wf_note; WARNING design-system.html links no stylesheet that exists and there is no design/ds.css — the design-reaches-app obligation and design-audit will find no design system (design-artifacts.md Step 1)"
  fi
  # Every wireframe the Stage-3 documents NAME must exist (2026-11-05): see wireframe_refs_missing().
  local wf_missing w
  wf_missing="$(wireframe_refs_missing "$wireframes_dir" "$(stage3_ref_docs "$(dirname "$blueprint_html")" "$(dirname "$wireframes_dir")")")"
  if [ -n "$wf_missing" ]; then
    if w="$(artifact_waived wireframes)"; then
      wf_note="$wf_note; referenced wireframe(s) absent but waived — $w"
    else
      echo "FAIL|wireframe(s) referenced but not in $wireframes_dir — $wf_missing — draw them (design-artifacts.md Step 3) or correct the reference; to excuse it: gate-check.sh <project> --waive artifact/wireframes --reason \"...\""
      return
    fi
  fi
  # The assembled prototype, where there is one: check-prototype-links.js is design-artifacts.md
  # Step 3b's mechanical half and brd-validation.md check 8 (dead links, orphan screens, unbound
  # controls, screens no use case walks). It exited 1 on a broken copy whose Stage 3 still read
  # PASS, because nothing ran it (regression experiment, 2026-11-05). Only exit 1 is a finding;
  # exit 2 (no screens, or a BRD set that predates the route convention) is not this gate's.
  # Run from the project root with project-relative paths: a native Windows node cannot open the
  # /c/... form Git Bash would hand it.
  local proto_out proto_rc proto_rel brd_rel=""
  proto_rel="$(dirname "$wireframes_dir")/prototype.html"; proto_rel="${proto_rel#"$PROJECT_DIR"/}"
  if [ -s "$PROJECT_DIR/$proto_rel" ] && [ -f "$TOOLKIT_DIR/project-bin/check-prototype-links.js" ] \
     && command -v node >/dev/null 2>&1; then
    [ -n "$KB_DIR" ] && [ -d "$KB_DIR/brd" ] && brd_rel="${KB_DIR#"$PROJECT_DIR"/}/brd"
    proto_out="$(cd "$PROJECT_DIR" && node "$TOOLKIT_DIR/project-bin/check-prototype-links.js" "$proto_rel" \
                 ${brd_rel:+--brd "$brd_rel"} 2>&1)"; proto_rc=$?
    # --brd exits 2 when the BRDs name no #/route (they predate the convention) — before it checks
    # the prototype itself. Its own half (dead links, orphans, unbound controls) still applies.
    if [ "$proto_rc" = "2" ] && [ -n "$brd_rel" ]; then
      proto_out="$(cd "$PROJECT_DIR" && node "$TOOLKIT_DIR/project-bin/check-prototype-links.js" "$proto_rel" 2>&1)"; proto_rc=$?
    fi
    if [ "$proto_rc" = "1" ]; then
      if w="$(artifact_waived prototype)"; then
        wf_note="$wf_note; prototype link findings waived — $w"
      else
        echo "FAIL|$proto_rel: $(printf '%s\n' "$proto_out" | tail -1 | sed 's/^check-prototype-links: //; s/\.$//'), e.g. $(printf '%s\n' "$proto_out" | grep -m1 "$(printf '\t')" | tr '\t' ' ') — fix per design-artifacts.md Step 3b (project-bin/check-prototype-links.js lists all), or excuse it: gate-check.sh <project> --waive artifact/prototype --reason \"...\""
        return
      fi
    fi
  fi
  # design-artifacts.md Step 2 promises one wireframe per inventoried screen. Where the
  # inventory exists (design/target-ui.md's Screen Inventory table), count it against
  # design/wireframes/*.html rather than only checking non-empty — a 20-screen app with one
  # wireframe used to read as done here (issue #107). Absent inventory/table: unchanged
  # behaviour — presence-only, same as before this check existed. Runs only once all four
  # artifacts are present, so the collect-all-four PENDING above still lists what's missing.
  local target_ui counts screen_count reuse_count wf_count required
  target_ui="$(resolve_artifact "design/target-ui.md")"
  if [ -n "$target_ui" ]; then
    counts="$(count_screen_inventory "$target_ui")"
    screen_count="${counts%% *}"
    reuse_count="${counts##* }"
    if [ "${screen_count:-0}" -gt 0 ] 2>/dev/null; then
      wf_count=0
      if [ -n "$wireframes_dir" ]; then
        wf_count=$(find "$wireframes_dir" -name '*.html' -type f -size +0c 2>/dev/null | wc -l | tr -d ' ')
      fi
      required=$((screen_count - reuse_count))
      [ "$required" -lt 0 ] && required=0
      if [ "$wf_count" -lt "$required" ]; then
        echo "MANUAL|$wf_count wireframes for $screen_count inventoried screens ($target_ui Screen Inventory vs design/wireframes/*.html) — design-artifacts.md Step 2/3 wants one per screen unless the row records a reuse"
        return
      fi
    fi
  fi
  local arch_base
  arch_base="$(dirname "$blueprint_html")"
  local src
  for src in "$arch_base/blueprint.md" "$arch_base/fit-gap.md" "$arch_base/open-issues.md"; do
    if [ -f "$src" ] && mxtk_render_is_stale "$blueprint_html" "$src"; then
      echo "FAIL|architecture/blueprint.html is older than $(basename "$src") — stale render at a sign-off gate; regenerate (architecture-blueprint.md Step 7)"
      return
    fi
  done
  # The process map (skills/process-map.md) is owed when the questions or ASSUMED decisions run
  # past ~10 (process_map_owed, unless a skip is recorded); once its model exists the
  # render must be current: a reviewer signs off on what the map shows, so a map older than
  # its model, its anchors or a wireframe (the thumbnails) shows the wrong process. Same rule as blueprint.html above.
  local pb_model pb_html pb_src pm_owed
  pm_owed="$(process_map_owed 3)"
  [ -n "$pm_owed" ] && { echo "$pm_owed"; return; }
  pb_model="$(resolve_artifact_nonempty "design/process-model.json")"
  if [ -n "$pb_model" ]; then
    pb_html="$(dirname "$pb_model")/process-map.html"
    if [ ! -s "$pb_html" ]; then
      echo "FAIL|design/process-model.json exists but design/process-map.html does not; render it (process-map.md Step 4: process-map.js build)"
      return
    fi
    for pb_src in "$pb_model" "$(dirname "$pb_model")/question-anchors.json" "$(dirname "$pb_model")"/wireframes/*.html; do
      if [ -f "$pb_src" ] && mxtk_render_is_stale "$pb_html" "$pb_src"; then
        echo "FAIL|design/process-map.html is older than $(basename "$pb_src"): stale render at a sign-off gate; regenerate (process-map.md Step 4)"
        return
      fi
    done
  fi
  # The interaction-model facts (#291), computed once before the stage loop and printed under
  # "Interaction model (stage 3 facts)". PENDING (no artifact yet — the Artifacts block reports
  # that) and ADOPTED/WAIVED leave this verdict alone; a finding is something examined and wrong.
  # A FAIL returns here; a MANUAL only replaces a PASS, so it never hides the register FAIL below.
  if [ "${MXTK_IM_STATUS:-}" = "FAIL" ]; then
    local im_also=""
    if ! reg_unavailable && ! has_confirmed_decision 3 && ! { interview_mode_is_auto && has_auto_assumed_decision 3; }; then im_also="; also: no Stage-3 CONFIRMED decision"; fi
    echo "FAIL|interaction model: ${MXTK_IM_NOTE} — each finding is listed under 'Interaction model (stage 3 facts)' (skills/interaction-model.md)${im_also}"; return
  fi
  if reg_unavailable; then reg_unavailable_note; return; fi
  if has_confirmed_decision 3; then
    if [ "${MXTK_IM_STATUS:-}" = "MANUAL" ]; then echo "MANUAL|interaction model: ${MXTK_IM_NOTE}$wf_note"; return; fi
    echo "PASS|fit-gap, blueprint render, design system, wireframes present and a Stage-3 CONFIRMED decision is in $REGISTER$wf_note"
  elif interview_mode_is_auto && has_auto_assumed_decision 3; then
    if [ "${MXTK_IM_STATUS:-}" = "MANUAL" ]; then echo "MANUAL|interaction model: ${MXTK_IM_NOTE}$wf_note"; return; fi
    echo "PASS|fit-gap, blueprint render, design system, wireframes present and a Stage-3 decision is ASSUMED by auto-mode in $REGISTER (Interview mode: auto) — a human confirms it before release$wf_note"
  else
    echo "FAIL|artifacts exist but ${REGISTER:-PROJECT.md} has no Stage-3 CONFIRMED decision — ✋ gate: artifacts without an interview don't pass$(auto_assumed_hint 3)"
  fi
}

check_stage_4() {
  local build_plan
  build_plan="$(resolve_artifact "architecture/build-plan.md")"
  if [ -z "$build_plan" ]; then
    echo "PENDING|architecture/build-plan.md not written yet"
    return
  fi
  # Content first, sign-off second (as Stage 3 does): a content FAIL carries no ✋, so a
  # `Waived stage 4:` line cannot turn it WAIVED — only `Waived artifact <id>` excuses one. Read
  # after the decision, an unsigned plan with a deleted brief returned the ✋ FAIL and the stage
  # waiver hid the brief (review of #618).
  local closing content
  content="$(stage4_content "$build_plan")"
  case "$content" in FAIL\|*)
    closing="$(stage4_closing_rows "$build_plan")"   # one line, every gap: the closing rows too
    case "$closing" in FAIL\|*) echo "$content; also ${closing#FAIL|}" ;; *) echo "$content" ;; esac
    return ;;
  esac
  if reg_unavailable; then reg_unavailable_note; return; fi
  local signed="a Stage-4 CONFIRMED decision is in $REGISTER"
  if ! has_confirmed_decision 4; then
    if interview_mode_is_auto && has_auto_assumed_decision 4; then
      signed="a Stage-4 decision is ASSUMED by auto-mode in $REGISTER (Interview mode: auto) — a human confirms it before release"
    else
      echo "FAIL|build-plan.md exists but ${REGISTER:-PROJECT.md} has no Stage-4 CONFIRMED decision — ✋ gate: a plan nobody approved doesn't pass$(auto_assumed_hint 4)"
      return
    fi
  fi
  closing="$(stage4_closing_rows "$build_plan")"
  case "$closing" in
    FAIL\|*) echo "$closing" ;;
    *) echo "PASS|build-plan.md present, ${closing#OK|}${content:+, $content}, and $signed" ;;
  esac
}

# stage4_content <build-plan.md> → "FAIL|<every finding, ;-joined>" or a short note (may be empty).
#
# WHY (regression experiment, 2026-11-05). Stage 4 found the plan, the decision and the closing
# rows, and read nothing else, so four broken copies of a real project still passed it: a row
# depending on row 99 that does not exist, a coverage ledger missing 24 of a BRD's leaves, the
# first module's brief deleted, and a wireframe the plan points at deleted. Each finding below
# names the file and what is missing, and each is excused by one `Waived artifact <id>: <reason>`
# register line (artifact_waived) — the id is the artifact-manifest.tsv row it is about.
stage4_content() {
  local plan="$1" arch why="" notes="" r w
  arch="$(dirname "$plan")"
  _s4_add() { # _s4_add <artifact-id> <finding>
    if w="$(artifact_waived "$1")"; then notes="${notes:+$notes; }$1 finding waived — $w"
    else why="${why:+$why; }$2"; fi
  }
  r="$(stage4_dangling_deps "$plan")"
  [ -n "$r" ] && _s4_add build-plan "$(basename "$plan") row(s) depend on rows the plan does not have: $r"
  r="$(stage4_briefs_missing "$plan")"
  [ -n "$r" ] && _s4_add module-brief "$r"
  r="$(wireframe_refs_missing "$(resolve_artifact "design/wireframes")" "$(stage4_ref_docs "$arch")")"
  [ -n "$r" ] && _s4_add wireframes "wireframe(s) referenced but not on disk — $r"
  r="$(stage4_coverage "$arch")"
  case "$r" in
    FAIL\|*) _s4_add coverage-ledger "${r#FAIL|}" ;;
    ?*) notes="${notes:+$notes; }$r" ;;
  esac
  unset -f _s4_add
  r="$(stage4_literal_passwords "$plan" "$arch")"
  [ -n "$r" ] && notes="${notes:+$notes; }$r"
  r="$(stage4_shell_rows "$plan")"
  if [ -n "$r" ]; then
    if w="$(artifact_waived build-plan-shell)"; then notes="${notes:+$notes; }build-plan-shell finding waived — $w"
    else notes="${notes:+$notes; }$r"; fi
  fi
  if [ -n "$why" ]; then
    echo "FAIL|$why — fix the plan/ledger/brief, or excuse one: gate-check.sh <project> --waive artifact/<id> --reason \"...\" (ids: build-plan, module-brief, wireframes, coverage-ledger)${notes:+ ($notes)}"
  else
    printf '%s' "$notes"
  fi
}

# stage4_literal_passwords <build-plan.md> <architecture-dir> → a NOTE (never a FAIL), or nothing.
# A plan or brief that writes `password: <literal>` / `password = '<literal>'` / `password '<literal>'` puts the demo or admin
# password in git (#893: three of four unattended builds). A NOTE, not a block: the plan is prose and
# the scan is a pattern, so a false positive must not stop Stage 4, and it never prints the value.
# `<placeholder>`, `$VAR`, `${VAR}` and an UPPER_SNAKE variable name are fine. Fix: brd-to-build-plan.md Step 7.
stage4_literal_passwords() {
  local f hits="" n
  for f in "$1" "$2"/modules/*/module-brief.md "$2"/modules/*-brief.md; do
    [ -f "$f" ] || continue
    n="$(awk -v q="'" '{ l = tolower($0); p = index(l, "password"); if (!p) next
      if (l ~ /(wrong|invalid|incorrect|negative|unhappy|lockout|too short)/) next   # a test input, not a real credential
      r = substr($0, p + 8); sub(/^[`*_ ]*/, "", r)
      if (r ~ /^(:|=)/) sub(/^(:|=)[ ]*/, "", r)
      else if (substr(r, 1, 1) != q && substr(r, 1, 1) != "\"" && substr($0, p + 8, 2) !~ /^ ?`/) next
      while (substr(r, 1, 1) ~ /[`"*_ ]/ || substr(r, 1, 1) == q) r = substr(r, 2)
      t = r; sub(/[ `",;)|*].*$/, "", t); i = index(t, q); if (i) t = substr(t, 1, i - 1)
      if (length(t) < 4 || t ~ /^[$<{%(]/ || t ~ /^[A-Z][A-Z0-9_]*$/) next
      if (tolower(t) ~ /^(hashstring|string|integer|long|decimal|boolean|datetime|binary|enum|microflow|nanoflow|page|attribute|field|input|text|required|optional|hidden|masked|mandatory)$/) next   # attribute/type rows
      c++ } END { print c + 0 }' "$f" 2>/dev/null)"
    [ "${n:-0}" -gt 0 ] && hits="${hits:+$hits, }$(basename "$f") ($n)"
  done
  [ -n "$hits" ] && printf 'literal password in %s — the plan names the variable (DEMO_PASSWORD), the value lives in git-ignored .env (brd-to-build-plan.md Step 7)' "$hits"
  return 0
}

# stage4_ref_docs <architecture-dir> — the Stage-4 documents that cite wireframes: the build plan
# and the module briefs (the Stage-3 documents are check_stage_3's).
stage4_ref_docs() {
  local a="$1" f
  for f in "$a/build-plan.md" "$a"/modules/*/module-brief.md "$a"/modules/*-brief.md; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}

# stage4_dangling_deps <build-plan.md> → "row 5 → 99, row 7 → 12a" or nothing.
# Every table with a `Depends on` column (brd-to-build-plan.md: "prior row number(s)"): each
# number or N-M range in that cell must be a row the plan has — the build loop walks rows by
# their dependencies, and a dependency on a row that does not exist is either a typo or a row
# that was deleted with its dependants left behind. Text that is not a row number (—, "none",
# "Phase 2", "F001") is not read; a range checks its two ends.
stage4_dangling_deps() {
  tr -d '\r' < "$1" | awk '
    function trim(s) { gsub(/[`*]/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    # Row ids: brd-to-build-plan.md numbers rows ("step number, never reused", sometimes written
    # 01), and real plans also use 3a and 1.1. Normalised so 01 == 1 and 1.01 == 1.1.
    function isid(x) { return x ~ /^[0-9]+(\.[0-9]+)*[a-z]?$/ }
    function norm(x,    n, p, i, o) { sub(/\.$/, "", x); n = split(x, p, "."); o = ""
      for (i = 1; i <= n; i++) { sub(/^0+/, "", p[i]); if (p[i] == "" || p[i] ~ /^[a-z]/) p[i] = "0" p[i]; o = o (i > 1 ? "." : "") p[i] }
      return o }
    # A header is the row right above a |---| separator; its columns hold until the next header,
    # because real plans put a blank line and a claims block between rows of one table.
    /^[ \t]*\|[ \t:|-]+$/ { n = split(prev, c, "|"); dcol = 0
      for (i = 2; i < n; i++) if (tolower(trim(c[i])) ~ /^depends/) dcol = i
      next }
    /^[ \t]*\|/ {
      prev = $0
      n = split($0, c, "|")
      id = tolower(trim(c[2])); sub(/\.$/, "", id)
      if (!isid(id)) next
      have[norm(id)] = 1
      if (dcol) { k++; rid[k] = id; dep[k] = tolower(trim(c[dcol])) }
      next
    }
    END {
      for (j = 1; j <= k; j++) {
        s = dep[j]
        gsub(/–|—/, "-", s)                                       # en/em dash in a range
        gsub(/[ \t]*-[ \t]*/, "-", s)
        gsub(/(phase|stage|step|slice|wave|sprint)[ \t]*[0-9][0-9a-z.]*/, " ", s)
        # Words, not substrings: US-12, F001, R3 are requirement ids and never row refs; only a
        # word that IS a row id (or a range of two) is read.
        nw = split(s, w, /[ \t,;\/()+&]+/)
        for (q = 1; q <= nw; q++) {
          x = w[q]; sub(/\.$/, "", x)
          if (isid(x)) { if (!(norm(x) in have)) bad = bad (bad == "" ? "" : ", ") "row " rid[j] " → " x; continue }
          if (split(x, e, "-") == 2 && isid(e[1]) && isid(e[2])) {
            if (!(norm(e[1]) in have)) bad = bad (bad == "" ? "" : ", ") "row " rid[j] " → " e[1]
            if (!(norm(e[2]) in have)) bad = bad (bad == "" ? "" : ", ") "row " rid[j] " → " e[2]
          }
        }
      }
      print bad
    }'
}

# stage4_briefs_missing <build-plan.md> → a finding, or nothing.
#
# conversion-runbook.md Stage 4 "Agent produces": the plan PLUS the first module's brief; later
# briefs are just-in-time, so a missing brief for a module the build has not reached is normal and
# is not reported. "First" is read from the plan, never guessed: the modules its FIRST `BRIEF` row
# names (brd-to-build-plan.md: every phase opens with a BRIEF row, check-then-create). A plan with
# no BRIEF row owes at least one brief. A brief is any recognised form: architecture/modules/<M>/
# module-brief.md, architecture/modules/<M>-brief.md, or a `## Module brief — <M>` section in the
# plan (the forms stage4_closing_rows and build-ready already read). Modules are the declared ones
# (architecture/modules/<M>/ and the plan's brief sections); with none declared nothing is owed.
stage4_briefs_missing() {
  local plan="$1" arch m declared first owed="" missing="" sections
  arch="$(dirname "$plan")"
  sections="$(tr -d '\r' < "$plan" | sed -nE 's/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p')"
  declared="$( { for m in "$arch/modules"/*/; do [ -d "$m" ] && basename "$m"; done
                 printf '%s\n' "$sections"; } 2>/dev/null | sed '/^$/d' | sort -u)"
  [ -n "$declared" ] || return 0
  _brief_of() {
    [ -s "$arch/modules/$1/module-brief.md" ] || [ -s "$arch/modules/$1-brief.md" ] \
      || grep -qx -- "$1" <<<"$sections"
  }
  first="$(tr -d '\r' < "$plan" | grep -E '^\|[[:space:]]*[0-9]+[A-Za-z.]*[[:space:]]*\|' \
           | grep -m1 -E -- '\|[[:space:]]*`?BRIEF`?[[:space:]]*\|')"
  if [ -n "$first" ]; then
    for m in $declared; do grep -qw -- "$m" <<<"$first" && owed="$owed $m"; done
  fi
  if [ -n "$owed" ]; then
    for m in $owed; do _brief_of "$m" || missing="$missing $m"; done
    unset -f _brief_of
    [ -n "$missing" ] && echo "no module brief for:$missing — the plan's first BRIEF row names it, so Stage 4 owes it (conversion-runbook.md Stage 4: the plan plus the first module's brief); looked for $(basename "$arch")/modules/<M>/module-brief.md, $(basename "$arch")/modules/<M>-brief.md and a '## Module brief — <M>' section in $(basename "$plan")"
    return 0
  fi
  for m in $declared; do _brief_of "$m" && { unset -f _brief_of; return 0; }; done
  unset -f _brief_of
  echo "no module brief for any of the $(printf '%s\n' "$declared" | wc -l | tr -d ' ') declared module(s) — Stage 4 owes the first module's brief (conversion-runbook.md Stage 4); looked for $(basename "$arch")/modules/<M>/module-brief.md, $(basename "$arch")/modules/<M>-brief.md and a '## Module brief — <M>' section in $(basename "$plan")"
}

# stage4_coverage <architecture-dir> → "FAIL|<finding>", a short note, or nothing.
#
# The coverage ledger is the Stage-4 artifact that proves every BRD leaf has a row
# (coverage-ledger.md). Measured by project-bin/coverage-preflight.sh — the toolkit's one front
# end to bin/coverage-check.sh, which knows all four ledger shapes and the per-module scoping —
# and ONLY where a ledger exists: no ledger is coverage NOT MEASURED, an accepted state for a plan
# written before the convention (conversion-runbook.md Stage 4), and preflight's derive-a-ledger
# level would write into docs/coverage/, which a gate must not do. Read only for architecture/ at
# the project root, the layout preflight resolves; the nested analysis/<name>/architecture layout
# is not measured here (said in the note, never a FAIL).
#
# Cached by its inputs (#686 speed audit): the measurement is ~25 s of every Stage 5+ round on a
# field project and its inputs rarely change between rounds. The key is a content checksum of
# architecture/, every BRD and the toolkit code that measures (bin/lib/gate-cache.sh,
# "Stage-4 coverage cache", says exactly what and why a stale verdict cannot replay).
stage4_coverage() {
  local arch="$1" r
  if gc_s4cov_enabled && gc_s4cov_key "$arch"; then
    if gc_s4cov_get; then
      [ -n "${MXTK_GATE_CACHE_TRACE:-}" ] && echo "s4cov-cache: hit" >&2
      return 0
    fi
    r="$(stage4_coverage_measure "$arch")"
    gc_s4cov_put "$arch" "$r"
    [ -n "${MXTK_GATE_CACHE_TRACE:-}" ] && echo "s4cov-cache: miss" >&2
    [ -n "$r" ] && printf '%s\n' "$r"
    return 0
  fi
  stage4_coverage_measure "$arch"
}
stage4_coverage_measure() {
  local arch="$1" pf="$TOOLKIT_DIR/project-bin/coverage-preflight.sh" m mods="" out rc r bad="" nm="" n=0
  [ -f "$pf" ] || return 0
  [ -n "$(discover_brds "$PROJECT_DIR")" ] || return 0
  if [ "$arch" != "$PROJECT_DIR/architecture" ]; then
    { [ -f "$arch/coverage-ledger.md" ] || ls "$arch"/modules/*coverage-ledger* >/dev/null 2>&1 \
      || ls "$arch"/modules/*/coverage-ledger* >/dev/null 2>&1; } \
      && echo "coverage ledger not measured here ($arch is not <project>/architecture; run project-bin/coverage-preflight.sh)"
    return 0
  fi
  for m in "$arch"/modules/*/; do
    [ -d "$m" ] || continue
    m="$(basename "$m")"
    if ls "$arch/modules/$m/coverage-ledger"/*.md >/dev/null 2>&1 || [ -f "$arch/modules/$m/coverage-ledger.md" ] \
       || [ -f "$arch/modules/$m-coverage-ledger.md" ]; then mods="$mods $m"; fi
  done
  for m in "$arch"/modules/*-coverage-ledger.md; do
    [ -f "$m" ] || continue
    m="$(basename "$m" -coverage-ledger.md)"
    case " $mods " in *" $m "*) ;; *) mods="$mods $m" ;; esac
  done
  _s4_cov() { # _s4_cov <label> [--module M]
    local label="$1"; shift
    # PROJECT_ROOT absolute: preflight cds into it, and a relative one (`gate-check.sh proj`)
    # resolved to nothing there, so coverage was silently "not measured" (review of #618).
    out="$(cd "$PROJECT_DIR" && PROJECT_ROOT="$(pwd -P)" MXTK_ROOT="$TOOLKIT_DIR" bash "$pf" --summary "$@" 2>&1)"; rc=$?
    n=$((n + 1))
    case "$rc" in
      0) ;;
      1) bad="${bad:+$bad; }$label: $(printf '%s\n' "$out" | awk '
             /^coverage-check:/ { b = $NF; sub(/.*\//, "", b); sub(/\.brd\.json$/, "", b); next }
             /^  (UNCLAIMED|PHANTOM|DOUBLE-CLAIMED|COUNT-MISMATCH|SECTION-WIDE):/ { k = $1; sub(/:.*/, "", k); v = $0; sub(/^[^:]*:[ \t]*/, "", v)
               if (v + 0 > 0) { out = out (out == "" ? "" : ", ") b " " k " " v + 0 } next }
             /PHANTOM CLAIM:/ { p++ }
             END { if (p) out = out (out == "" ? "" : ", ") p " phantom build-plan claim(s)"; print out }')" ;;
      # FAULT is "cannot evaluate" (e.g. the BRDs sit where preflight does not look — it reads
      # analysis/*/; a root knowledge-base/ is discover-brds.sh's legacy layout): said, not FAILed.
      2) r="$(printf '%s\n' "$out" | grep -m1 -E 'FAULT' | sed 's/^ *//; s/^FAULT: //')"
         [ -n "$r" ] || r="coverage-preflight.sh exit 2: $(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1)"
         nm="${nm:+$nm; }$label: $r" ;;
      *) ;;   # 3/4: not measured / not applicable — not this gate's finding
    esac
  }
  for m in $mods; do _s4_cov "architecture/modules/$m ledger" --module "$m"; done
  [ -f "$arch/coverage-ledger.md" ] && _s4_cov "architecture/coverage-ledger.md"
  unset -f _s4_cov
  if [ -n "$bad" ]; then
    echo "FAIL|coverage ledger has findings ($bad) — project-bin/coverage-preflight.sh --summary lists every leaf; claim it in the plan and the ledger, or ledger it NON-BUILDABLE with a reason (coverage-ledger.md)${nm:+ (not measured: $nm)}"
  elif [ -n "$nm" ]; then
    echo "coverage ledger not measured — $nm (cannot evaluate, which is not a pass)"
  elif [ "$n" -gt 0 ]; then
    echo "coverage ledger clean ($n measured)"
  fi
}

# stage4_shell_rows <build-plan.md> → a NOTE, or nothing: the plan has BUILD rows but none for the
# app scaffold, project security (roles/grants) or navigation. NOTE, never FAIL, on purpose: this
# check is new, and a FAIL would flip every already-approved plan from PASS on the next
# sync-project.sh, while a plan built without those rows is a defect nobody loses work to at Stage 4
# (the cost is paid at build, where each missing row needs MXTK_ROWS_OVERRIDE). Same standing as
# stage4_literal_passwords. Field case #995: scripts 07, 08, 09 (scaffold/security/navigation) all
# had to be forced past the row-group gate because the plan never listed them. A plan with no Kind
# column or no BUILD row is not judged. Excused by `Waived artifact build-plan-shell: <reason>`.
stage4_shell_rows() {
  local plan="$1" rows miss=""
  rows="$(tr -d '\r' < "$plan" | grep -E '^\|[[:space:]]*`?[0-9]+[A-Za-z.]*`?[[:space:]]*\|' \
          | grep -E '\|[[:space:]]*`?BUILD`?[[:space:]]*\|')"
  [ -n "$rows" ] || return 0
  grep -qiE 'scaffold|app[- ]shell' <<<"$rows" || miss="${miss:+$miss, }scaffold"
  grep -qiE 'security|\broles?\b|\bgrant|demo user' <<<"$rows" || miss="${miss:+$miss, }security"
  grep -qiE 'navigation|\bmenu\b|nav profile' <<<"$rows" || miss="${miss:+$miss, }navigation"
  [ -n "$miss" ] && printf 'no BUILD row for: %s (brd-to-build-plan.md: scaffold, security and navigation are rows of the plan; unlisted, each script needs MXTK_ROWS_OVERRIDE at build — add the row or excuse with Waived artifact build-plan-shell: <reason>)' "$miss"
  return 0
}

# stage4_closing_rows <build-plan.md> → "OK|<what was counted>" or "FAIL|<what is missing>".
#
# THE PLAN IS READ, NOT ONLY FOUND. brd-to-build-plan.md (#163) makes three closing rows
# mandatory: per module a HARNESS row `bin/verify-module.sh <Module>` (then LOOK + CONFIRM per
# module-review.md), a process-coherence-pass row per 2-3 modules, and a last row
# `gate-check.sh <project> 5`. This check used to test only that the file existed and was
# approved, so a plan approved before that rule was never reopened. Field case, 2026-10-02: a
# 137-row plan for 7 modules had 0 / 0 / 0 of them, Stage 4 printed PASS, and the build reached
# DONE with look, sweep and journeys at 0 of 7 — nothing that walks a plan does a step the plan
# does not list.
#
# Denominator: the modules declared under architecture/modules/<Module>/ and as
# `## Module brief — <Module>` sections in the plan. When neither exists yet (briefs are written
# just in time), the modules named by close rows are the denominator, and at least one is owed.
# Coherence rows are owed only from two modules up (there is no cluster of one). A plan with no
# numbered rows at all is not counted — there is nothing to walk — and the verdict says so.
stage4_closing_rows() {
  local plan="$1" rows declared closed m missing="" n ncoh need last
  rows="$(tr -d '\r' < "$plan" | grep -E '^\|[[:space:]]*[0-9]+[A-Za-z.]*[[:space:]]*\|')"
  # Rows with a Kind cell are the plan's steps; a numbered question or decision table elsewhere
  # in the file is not. Plans written before the Kind column keep every numbered row.
  grep -qE -- '\|[[:space:]]*`?(BRIEF|BUILD|PROVE|RUN|HARNESS)`?[[:space:]]*\|' <<<"$rows" \
    && rows="$(printf '%s\n' "$rows" | grep -E '\|[[:space:]]*`?(BRIEF|BUILD|PROVE|RUN|HARNESS)`?[[:space:]]*\|')"
  if [ -z "$rows" ]; then
    echo "OK|no numbered rows (closing rows not counted)"
    return
  fi
  declared="$( { for m in "$(dirname "$plan")/modules"/*/; do [ -d "$m" ] && basename "$m"; done
                 tr -d '\r' < "$plan" | sed -nE 's/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p'
               } 2>/dev/null | sed '/^$/d' | sort -u)"
  closed="$(printf '%s\n' "$rows" | grep 'verify-module\.sh' \
            | sed -nE 's/.*verify-module\.sh[`"[:space:]]+([A-Za-z0-9_]+).*/\1/p' | sort -u)"
  if [ -n "$declared" ]; then
    for m in $declared; do
      grep -qw -- "$m" <<<"$(grep 'verify-module\.sh' <<<"$rows")" || missing="$missing $m"
    done
    n="$(printf '%s\n' "$declared" | wc -l | tr -d ' ')"
  else
    n="$(printf '%s\n' "$closed" | sed '/^$/d' | wc -l | tr -d ' ')"
    [ "$n" -gt 0 ] || missing=" (no module has one)"
  fi
  # A coherence row is a HARNESS/RUN step naming the pass (brd-to-build-plan.md: Kind HARNESS +
  # process-coherence-pass.md). A BRIEF row that merely says "the coherence pass comes later" is
  # prose, not a step (#683). Plans with no Kind cells keep the old any-row match.
  if grep -qE -- '\|[[:space:]]*`?(BRIEF|BUILD|PROVE|RUN|HARNESS)`?[[:space:]]*\|' <<<"$rows"; then
    ncoh="$(printf '%s\n' "$rows" | grep -E '\|[[:space:]]*`?(HARNESS|RUN)`?[[:space:]]*\|' | grep -ciE 'process-coherence-pass|coherence pass')"
  else
    ncoh="$(printf '%s\n' "$rows" | grep -ciE 'process-coherence-pass|coherence pass')"
  fi
  need=0; [ "$n" -ge 2 ] && need=$(( (n + 2) / 3 ))
  last="$(printf '%s\n' "$rows" | tail -1)"

  local why=""
  [ -n "$missing" ] && why="no \`verify-module.sh <Module>\` close row for:$missing"
  [ "$ncoh" -lt "$need" ] && why="${why:+$why; }$ncoh of $need coherence-pass row(s) for $n modules"
  grep -qE -- 'gate-check\.sh[^|]*[[:space:]]5([^0-9]|$)' <<<"$last" \
    || why="${why:+$why; }the last numbered row is not \`gate-check.sh <project> 5\`"
  if [ -n "$why" ]; then
    echo "FAIL|build-plan.md is missing its closing rows (brd-to-build-plan.md, \"three closing rows\"): $why — add them; nothing that walks the plan does a step it does not list"
  else
    echo "OK|closing rows for $n of $n modules, $ncoh coherence row(s), final gate row"
  fi
}

# Stage 5 is still MANUAL, with one mechanical piece (2026-10-02): every page bin/exec.sh built
# is owed a LOOK, and a module is not done while one is owed. Two unattended builds built every
# page and opened no screenshot of any — the LOOK was routed and had an obligation row, but both
# are about a report, and a build that writes none owes nothing anyone checks. So this joins two
# recorded facts, not a judgement (project-bin/look-ledger.sh): pages built (exec.sh) against
# images actually opened (the PostToolUse(Read) hook). It FAILs only the claim that Stage 5 is
# done; exec.sh never reads it, so it never blocks a script or the next page.
#
# Evidence it did not create (CLAUDE.md "Shipping an instrument" rule 6): a PROOF-OF-LOOK
# citation in design/ui-reviews/ui-review-*.html whose screenshot is newer than the build and
# at least 10KB, and a `Waived obligation look/<Module>` (or look/<Module.Page>) register line.
# No owed.tsv — a project built before this, or one whose exec.sh predates it — stays MANUAL.
# The Marketplace install check (bin/lib/marketplace-check.sh) is NOT folded in: it prints its
# own "Marketplace installs:" line and never changes this verdict, so a project whose Stage 5
# exit is already recorded cannot flip to "approved over a failing gate". It blocks earlier, in
# build-ready and in exec.sh before a domain-model script, where the install belongs.
#
# A checkout without the ledger (#T3, two field runs 2026-11): .claude/loop/ is git-ignored, so a
# copy of the repo has no owed.tsv and used to stay MANUAL over a build with 0 of ~78 pages looked
# at. docs/progress/look-summary.tsv is the TRACKED summary look-ledger.sh writes (bin/ready.sh,
# close-task.sh); its `unseen` rows are judged exactly like OWED ledger rows below, so PROOF-OF-LOOK
# citations and waivers still clear them. MXTK_LOOK_MODULE=<Module> scopes the check to one module
# (bin/ready.sh --module); unset, nothing changes.
check_stage_5() {
  local owed="$PROJECT_DIR/.claude/loop/look/owed.tsv" rows="" proofs="" n=0 n_seen=0 n_proof=0 n_waived=0
  local unseen="" n_unseen=0 st page epoch mod rep line shot f sz mt src=""
  local summ="$PROJECT_DIR/docs/progress/look-summary.tsv" scope="${MXTK_LOOK_MODULE:-}"
  if [ -s "$owed" ] && [ -f "$TOOLKIT_DIR/project-bin/look-ledger.sh" ]; then
    # The toolkit's copy, not the project's: the same join for every project, whichever version
    # of the script it installed.
    rows="$(PROJECT_ROOT="$PROJECT_DIR" bash "$TOOLKIT_DIR/project-bin/look-ledger.sh" status 2>/dev/null)"
  elif [ -s "$summ" ]; then
    # SEEN rows are not listed by page in the summary: one placeholder per seen page of the scope.
    rows="$(awk -F'\t' -v m="$scope" '
      $1=="module" && (m=="" || $2==m) { for (i=0; i<$4+0; i++) print "SEEN\t" $2 ".(seen)\t0" }
      $1=="unseen" { print "OWED\t" $2 "\t" $3 }' "$summ")"
    src=" (from the committed docs/progress/look-summary.tsv, $(awk -F'\t' '$1=="as-of"{print "as of " $2; exit}' "$summ"); the ledger is not in this checkout)"
  fi
  [ -n "$scope" ] && rows="$(printf '%s\n' "$rows" | awk -F'\t' -v m="$scope" 'index($2, m ".") == 1')"
  [ -n "$rows" ] || { check_stage_manual; return; }

  # PROOF-OF-LOOK citations, once: "Module.Page<TAB>shot-mtime" per citation with a real shot.
  for rep in "$PROJECT_DIR"/design/ui-reviews/ui-review-*.html; do
    [ -f "$rep" ] || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      page="$(printf '%s' "$line" | sed 's/^PROOF-OF-LOOK:[[:space:]]*//;s/[[:space:]]*=.*$//')"
      shot="$(printf '%s' "$line" | sed 's/^.*=[[:space:]]*//')"
      case "$shot" in /*) f="$shot" ;; *) f="$(dirname "$rep")/$shot" ;; esac
      [ -f "$f" ] || continue
      sz="$(wc -c < "$f" 2>/dev/null | tr -d ' ')"; [ "${sz:-0}" -ge 10240 ] || continue
      mt="$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)"
      proofs="$proofs$page	$mt
"
    done <<EOF
$(tr -d '\r' < "$rep" | grep -oE 'PROOF-OF-LOOK:[[:space:]]*[^=<]+=[[:space:]]*[^<>[:space:]]+')
EOF
  done

  while IFS='	' read -r st page epoch; do
    [ -n "$page" ] || continue
    n=$((n+1))
    if [ "$st" = "SEEN" ]; then n_seen=$((n_seen+1)); continue; fi
    if [ -n "$proofs" ] && printf '%s' "$proofs" \
         | awk -F'\t' -v p="$page" -v e="$epoch" '$1==p && $2+0>=e+0 {f=1} END {exit !f}'; then
      n_proof=$((n_proof+1)); continue
    fi
    mod="${page%%.*}"
    if [ -n "$REGISTER" ] && type _ob_waiver >/dev/null 2>&1 \
       && { _ob_waiver "$REGISTER" look "$page" >/dev/null || _ob_waiver "$REGISTER" look "$mod" >/dev/null; }; then
      n_waived=$((n_waived+1)); continue
    fi
    n_unseen=$((n_unseen+1))
    [ "$n_unseen" -le 8 ] && unseen="$unseen${unseen:+, }$page"
  done <<EOF
$rows
EOF
  [ "$n_unseen" -gt 8 ] && unseen="$unseen, +$((n_unseen-8)) more"

  local how="$n_seen opened"
  [ "$n_proof" -gt 0 ] && how="$how, $n_proof by PROOF-OF-LOOK"
  [ "$n_waived" -gt 0 ] && how="$how, $n_waived waived"
  if [ "$n_unseen" -gt 0 ] && [ "$BUILD_TYPE" = poc ]; then
    # Build type: poc (#819): skills/poc-build.md owes its LOOK in steps 7-8 and promises Stage 5
    # MANUAL, not a gate. The count stays in the line, so an unseen page is still visible.
    # The "look: N of M ... never looked at ... — screenshot" wording is what bin/ready.sh parses.
    echo "MANUAL|look: $n_unseen of $n built page(s)${scope:+ in $scope} never looked at since their last build$src: $unseen — screenshot each and compare it to its wireframe; MANUAL, not FAIL, under Build type: poc (skills/poc-build.md steps 7-8 own the LOOK)"
  elif [ "$n_unseen" -gt 0 ]; then
    echo "FAIL|look: $n_unseen of $n built page(s)${scope:+ in $scope} never looked at since their last build$src: $unseen — screenshot each, open the PNG (a file name containing the page name, or the journey screenshot bin/look-ledger.sh shots lists), compare it to its wireframe (skills/ui-loop.md); or --waive look/<Module> --reason \"...\""
  else
    echo "MANUAL|look: $n of $n built page(s)${scope:+ in $scope} accounted for ($how)$src; the rest of Stage 5 is manual"
  fi
}

# The one test for "is there a test surface?" — check_stage_6 and the dashboard's Surface
# column both call it, so the gate and the column cannot disagree about one file (#233).
# Accepts test-report.html (root or reports/, project or analysis base) OR the harness pair
# verify-module.sh's render rung produces: docs/verification/report.html rendered FROM
# docs/report.json. Both halves must be present — accepting one without the other would accept
# a surface whose machine half is gone. (Before this, test-report.html was the only accepted
# name and nothing in the toolkit generated it, so Stage 6 was structurally unpassable —
# improvement-plan Finding 14 / P9.)
test_surface_hit() {
  local f
  for f in "$PROJECT_DIR/test-report.html" "$PROJECT_DIR"/reports/test-report.html \
           "$ANALYSIS_BASE/test-report.html" "$ANALYSIS_BASE"/reports/test-report.html; do
    [ -s "$f" ] && return 0
  done
  [ -s "$PROJECT_DIR/docs/verification/report.html" ] && [ -s "$PROJECT_DIR/docs/report.json" ]
}

check_stage_6() {
  local test_ok="" review_ok="" rcf=""
  # A READY line bin/ready.sh did not write is not READY (bin/lib/ready-claims.sh): Stage 6 FAILs on
  # it before anything else, so a hand-written READY cannot carry a project into its test stage.
  if [ -r "$TOOLKIT_DIR/bin/lib/ready-claims.sh" ]; then
    . "$TOOLKIT_DIR/bin/lib/ready-claims.sh"
    if ! rcf="$(mxtk_ready_claim_faults "$PROJECT_DIR")"; then
      echo "FAIL|READY claimed without bin/ready.sh ($(printf '%s\n' "$rcf" | grep -c .) line(s)): $(printf '%s\n' "$rcf" | head -3 | tr '\n' ';' | sed 's/;$//') — READY is written only by bin/ready.sh <project-root> [--module M]; remove the hand-written line or run it"
      return
    fi
  fi
  test_surface_hit && test_ok=1
  # module-review.md report — any non-empty dated report under a ui-reviews/ dir
  if [ -n "$(find_artifact -path '*/ui-reviews/ui-review-*.html' -size +0c)" ]; then
    review_ok=1
  fi
  if [ -z "$test_ok" ]; then
    echo "PENDING|no test surface yet — need test-report.html (project root or reports/), or docs/verification/report.html + docs/report.json (verify-module.sh's render rung)"
    return
  fi
  # Read the result, not the file's existence (#719, option 1). docs/report.json is the only
  # machine-readable verdict source: any `fail`/`fault` check, or an aborted run, is FAIL.
  # Freshness is a warning (run.startedAt older than the .mpr's mtime), not a block.
  local rj="$PROJECT_DIR/docs/report.json" note="" stale=""
  local py=""
  . "$TOOLKIT_DIR/bin/lib/portable.sh"
  py="$(resolve_py)" || py=""
  if [ -s "$rj" ] && [ -z "$py" ]; then
    echo "PENDING|docs/report.json exists but no Python interpreter found to read its verdicts — install one and re-run; an unread report is not a pass"
    return
  fi
  if [ -s "$rj" ]; then
    local res ds_css=""
    # Inputs the report was built from: the model and the design system stylesheet (#856 A3 —
    # a report written before design/ds.css existed kept saying "ds.css missing" after the fix,
    # and the next review quoted it as a live finding).
    ds_css="$(mxtk_design_css "$PROJECT_DIR/design" "$ANALYSIS_BASE/design" "$PROJECT_DIR/app/design")" || ds_css=""
    res="$("$py" - "$(native_path "$rj")" "$(native_path "$(find_mpr_for_stage6)")" "${ds_css:+$(native_path "$ds_css")}" <<'PY' 2>&1
import json,sys,os,datetime,collections
mpr=sys.argv[2]
dsc=sys.argv[3] if len(sys.argv)>3 else ""
try:
    j=json.load(open(sys.argv[1]))
except Exception as e:
    print("ERR|not valid JSON (%s: %s)"%(type(e).__name__,str(e).replace("|","/").replace("\n"," ")[:120])); sys.exit(0)
if not isinstance(j,dict): print("ERR|top level is not an object"); sys.exit(0)
if not isinstance(j.get('checks'),list): print("ERR|no `checks` array"); sys.exit(0)
ch=j['checks']
if not ch: print("EMPTY|0 checks"); sys.exit(0)
if not all(isinstance(x,dict) and x.get('verdict') for x in ch): print("ERR|check rows without a `verdict`"); sys.exit(0)
c=collections.Counter(x['verdict'] for x in ch)
ab=j.get('aborted')
stale=""
try:
    t=j['run']['startedAt'].replace('Z','+00:00')
    st=datetime.datetime.fromisoformat(t).timestamp()
    why=[]
    if mpr and os.path.exists(mpr) and os.path.getmtime(mpr)>st: why.append("the last .mpr save")
    if dsc and os.path.exists(dsc) and os.path.getmtime(dsc)>st: why.append("the last change to the design system stylesheet "+os.path.basename(dsc))
    stale=" and ".join(why)
except Exception: pass
print("OK|%d|%d|%d|%d|%s|%s"%(c.get('pass',0),c.get('fail',0),c.get('fault',0),len(ch),ab or "",stale))
PY
)"
    local kind np nf nt na ab
    IFS='|' read -r kind np nf nt na ab stale <<<"$res"
    case "$kind" in
      OK) ;;
      EMPTY)
        echo "PENDING|docs/report.json has 0 checks — an empty report is not a pass; run the e2e/verify-module run so it records its checks"
        return ;;
      *)
        echo "FAIL|docs/report.json is unreadable: ${np:-${res:-no output from python}} — regenerate it with the e2e/verify-module run"
        return ;;
    esac
    # fields: pass|fail|fault|total|aborted|stale. fault = did not run (report-schema.md): not a pass, not a fail.
    if [ -n "$ab" ] || [ "$nf" -gt 0 ]; then
      echo "FAIL|docs/report.json is not green: $np pass, $nf fail, $nt fault (did not run) of $na checks${ab:+; run aborted ($ab)} — fix the failing checks and re-run"
      return
    fi
    if [ "$nt" -gt 0 ]; then
      echo "PENDING|docs/report.json: $nt of $na checks did not run (fault), $np pass — fix the harness (not the app) and re-run; a check that did not run is not a pass"
      return
    fi
    note="; report.json: $np pass, $((na-np)) skipped/manual of $na checks"
    [ -n "$stale" ] && note="$note; STALE report.json predates $stale (run.startedAt older) — its findings are not current; re-run before quoting one or releasing (a stale report still reads PASS)"
  fi
  if [ -z "$review_ok" ]; then
    echo "PENDING|test surface present but no module-review report (ui-review-*.html under a ui-reviews/ dir) — Stage 6 requires the full-app module-review.md pass, zero open P1"
    return
  fi
  # mxcli's pre-release reports (skills/mxcli-reports.md). Only a folder that EXISTS is judged: readiness "not
  # ready", a release that destroys data nobody signed off, a high/critical vulnerability on a library whose own
  # `checked` is true. A project that never ran them keeps its verdict and gets a note (an mxcli without `report`
  # cannot run them: that is a note, never a FAIL). Report-only elsewhere; never read before Stage 6.
  local rrs="$TOOLKIT_DIR/project-bin/mxcli-reports.sh" rr="" rrc=0
  if [ -f "$rrs" ] && [ -n "$(ls -d "$PROJECT_DIR"/docs/reports/prerelease/*/ 2>/dev/null)" ]; then
    rr="$(bash "$rrs" check --project "$PROJECT_DIR" 2>&1)"; rrc=$?
    if [ "$rrc" = 1 ]; then
      echo "FAIL|pre-release mxcli reports block the release ($(printf '%s\n' "$rr" | grep -c '^BLOCK|') item(s)): $(printf '%s\n' "$rr" | grep '^BLOCK|' | head -2 | sed 's/^BLOCK|//' | tr '\n' ';' | sed 's/;$//') — the full list: bin/mxcli-reports.sh check"
      return
    fi
    note="$note; pre-release reports: $(printf '%s\n' "$rr" | grep -E '^(OK|NOTE|PENDING)\|' | head -3 | cut -d'|' -f2- | tr '\n' ';' | sed 's/;$//')"
  else
    note="$note; NOTE pre-release mxcli reports not run (bin/mxcli-reports.sh prerelease --against <deployed>; skills/mxcli-reports.md)"
  fi
  echo "PASS|test surface (test-report.html, or docs/verification/report.html + docs/report.json) + module-review report both present$note"
}

find_mpr_for_stage6() {
  local f
  for f in "$PROJECT_DIR"/*.mpr "$PROJECT_DIR"/app/*.mpr; do [ -f "$f" ] && { echo "$f"; return; }; done
}

check_stage_7() {
  # MERGE NOTE: bug02 changes WHICH register is read, bug03 changes WHICH ROWS in it count.
  # Orthogonal; both applied.
  if reg_unavailable; then reg_unavailable_note; return; fi
  local f="$REGISTER"
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    echo "PENDING|no decision register (PROJECT.md) under $PROJECT_DIR — nothing to read a cutover decision from"
    return
  fi
  # Anchored on the STATUS (as has_confirmed_decision is, since d8117be) and now
  # also column-aware on ROW SELECTION. `tolower($0) ~ /cutover/` scanned the whole row
  # including the free-text Notes cell, so an unrelated CONFIRMED row whose notes said
  # "groundwork for the eventual cutover" passed Stage 7 — the ✋ gate whose stated purpose is
  # "ASSUMED does not pass". A row qualifies only if it IS the cutover decision: stage field
  # (col 2) equal to 7, or the decision field (col 3) naming the cutover. Distinguish "no such
  # row" from "row present but not CONFIRMED" — they need different fixes.
  local verdict rows
  #
  # Table-scoped the same way as has_confirmed_decision: only the Decisions table (header
  # row starting "| Stage |") is read, so an Open-questions row "| 7 | ... |" or any other
  # table mentioning the cutover is not a candidate. Status matching is word-anchored like
  # has_confirmed_decision (TD-07), so "CONFIRMED 2026-08-10" passes here as it does for
  # every other stage; "NOT CONFIRMED" and a Notes cell mentioning the word still do not.
  verdict=$(awk -F'|' "$DECISIONS_TABLE_AWK"'
    {
      h=tolower($2); gsub(/^[ \t]+|[ \t]+$/,"",h)
      if (h=="stage") { intab=1; hdr=1; next }
      if ($2 ~ /^[ \t:]*-+[ \t:-]*$/) next
      s=$2; gsub(/^[ \t]+|[ \t]+$/,"",s); sub(/^[Ss]tage[ \t]*/,"",s)
      d=(NF>=3)?tolower($3):""
      if (s != "7" && d !~ /cutover/) next
      c=0
      for (i=2;i<=NF;i++){ v=toupper($i); gsub(/^[ \t]+|[ \t]+$/,"",v); if (v ~ /^CONFIRMED([ \t]|$)/) c=1 }
      anyr++; if (c) anyf=1
      if (intab) { tabr++; if (c) tabf=1 }
    }
    END { if (hdr) print (tabf?"PASS":"FAIL") " " tabr+0; else print (anyf?"PASS":"FAIL") " " anyr+0 }' "$f" "$f")
  rows="${verdict#* }"
  if [ "${verdict%% *}" = "PASS" ]; then
    echo "PASS|a Stage-7/cutover decision row in $f has Status CONFIRMED ($rows candidate row(s))"
  elif [ "$rows" = "0" ]; then
    echo "PENDING|no cutover decision row in $f — add a Decisions row whose Stage field is 7 (or whose Decision names the cutover) with Status CONFIRMED"
  else
    echo "FAIL|$rows cutover decision row(s) in $f, none with a field starting CONFIRMED (✋ gate — UNCONFIRMED/ASSUMED does not pass)"
  fi
}

check_stage_manual() {
  echo "MANUAL|not file-existence-checkable — fill in status manually"
}

# Pre-build readiness: everything that must be wired before Stage 5 build starts.
# Prints a checklist and returns non-zero if ANY item fails (reports all, not first-fail).
check_build_ready() {
  local fails=0 f found
  echo "Build-ready check for: $PROJECT_DIR"
  # Build type: poc (#819 option 1): skills/poc-build.md owes no build-ready, and exec.sh's plan rule
  # already exempts it. The list below still prints, informational, so a POC that continues as a
  # full build sees what it would owe; the verdict line says N/A and the exit is 0.
  [ "$BUILD_TYPE" = poc ] && echo "  (Build type: poc — informational only: skills/poc-build.md owes its own steps, not build-ready)"
  echo ""

  # 1. Project wired: CLAUDE.local.md with a Wiring block
  if [ -f "$PROJECT_DIR/CLAUDE.local.md" ] && grep -q "## Wiring" "$PROJECT_DIR/CLAUDE.local.md"; then
    echo "  ✓ CLAUDE.local.md present with a ## Wiring block"
  else
    echo "  ✗ no CLAUDE.local.md with a ## Wiring block — run bin/init-project.sh or bin/sync-project.sh"
    fails=$((fails+1))
  fi

  # 2. Baseline routing includes the UI-quality skills (not the pre-audit table)
  # Test ui-preflight-pages, NOT module-review — same fix as bin/sync-project.sh §2c.
  # The Wiring block that init/sync GENERATE contains the literal "module-review.md" in
  # its "UI review reports" row, so grepping for that string made this check satisfied by
  # the installer's own output: a project with zero real baseline routing passed.
  # ui-preflight-pages.md appears only in a genuine Baseline routing table.
  # Since lazy-load PR 2 (2026-10-23) the rendered table no longer lists ui-preflight-pages.md:
  # the mdl helper reaches it through the mdl-rules row (bin/mdl-rules.sh page prints it whole),
  # which is baseline. Either name satisfies this item, so a project synced after that change
  # does not flip to FAIL, and one synced before it still passes on its old table.
  if grep -qE "ui-preflight-pages|bin/mdl-rules\.sh" "$PROJECT_DIR/CLAUDE.local.md" 2>/dev/null; then
    echo "  ✓ baseline routing references the UI-quality skills"
  else
    echo "  ✗ baseline routing missing UI-quality rows (ui-preflight-pages.md or bin/mdl-rules.sh, module-review.md) — run bin/sync-project.sh"
    fails=$((fails+1))
  fi

  # 3. All 7 agents present (check-agent, the mechanical haiku tier, added 2026-12-01) with no unfilled placeholders
  #
  # review-agent was missing from this list until 2026-08-20, and so was every count that
  # said "five". It owns module-review.md stage 4 — the LOOK, the one pass that assesses
  # rendered pages — so a project could pass build-ready with the reviewer an inert stub,
  # then run a module review with no configured owner for the stage that finds the escaped
  # defects. Measured: an end-to-end run that executed journeys, DB/OQL assertions and a
  # monkey pass, reported all three, and never looked at a page. The count is seven (check-agent, the mechanical haiku tier, joined 2026-12-01).
  local agents_dir="$PROJECT_DIR/.claude/agents" missing_agents="" a
  for a in ba-agent architect-agent mdl-agent gate-agent test-agent review-agent check-agent; do
    [ -f "$agents_dir/$a.md" ] || missing_agents="$missing_agents $a"
  done
  # {{DOUBLE_BRACE}} is EXCLUDED, and the exclusion is load-bearing. Every agent
  # template carries, on line 11, "If any {{DOUBLE_BRACE}} placeholder remains in
  # this file, refuse to proceed" — the token is prose standing in for "double
  # brace", not an unfilled slot. A bare `grep "{{"` therefore fails build-ready
  # on a CORRECTLY completed project, and the only way to pass is to delete the
  # sentence. That is exactly what happened: all five agents in a real project
  # ended up with zero occurrences of "refuse to proceed", because a false
  # positive made deleting the safety net the cheapest way to get a green gate.
  # A check that punishes the correct state trains people to break it.
  local remaining
  # tr joins each file's lines first so a placeholder wrapped over several lines counts (#509);
  # per file, and the body excludes `{`, so the `'{{'` quoted in prose on line 11 of every stub
  # cannot run on to a later slot's `}}` (see bin/lib/placeholders.sh).
  # A slot longer than 80 characters (a wrapped one carries its whole hint text) is printed as
  # {{NAME…}} so the failure line stays readable; shorter slots print unchanged.
  remaining=$(for _af in "$agents_dir"/*.md; do
                [ -f "$_af" ] && sed 's/{{DOUBLE_BRACE}}//g' "$_af" 2>/dev/null | tr '\n' ' '; echo
              done | grep -o '{{[^{}]*}}' | sort -u \
                   | awk '{ if (length($0) > 80) { n=$0; sub(/^\{\{/, "", n); sub(/[^A-Za-z0-9_].*$/, "", n); print "{{" n "…}}" } else print }' \
                   | tr '\n' ' ')
  if [ -n "$missing_agents" ]; then
    echo "  ✗ missing agent(s):$missing_agents — run bin/sync-project.sh <project-root> (adds it; keeps every completed stub)"
    fails=$((fails+1))
  elif [ -n "$remaining" ]; then
    # Name them. "still have placeholders" sends you grepping five files by hand.
    # ${remaining} braced, not bare: $remaining— splices the em-dash's UTF-8
    # bytes into the variable NAME on byte-oriented bash 3.2, and set -u then
    # aborts the whole run. Only the failure branch ever built that string, so
    # a pass-path-only test would have shipped it.
    echo "  ✗ agent(s) still have unfilled placeholders: ${remaining}— complete them (agent-roles.md)"
    fails=$((fails+1))
  else
    # Decision (maintainer, 2026-11-13, supersedes the #509 warning): an unfilled multi-line
    # placeholder FAILs build-ready, like any other unfilled slot. The joined-lines count above
    # already catches it; this perl scan is kept only for the one shape that count cannot match,
    # a slot whose own text contains a single `{` (the count's body is `[^{}]*`).
    local multi=""
    multi=$(sed 's/{{DOUBLE_BRACE}}//g' "$agents_dir"/*.md 2>/dev/null \
            | perl -0777 -ne 'while (/\{\{([A-Z][A-Z0-9_]+)[^}\n]*\n.*?\}\}/sg) { print "{{$1…}}\n" }' 2>/dev/null \
            | sort -u | tr '\n' ' ')
    if [ -n "$multi" ]; then
      echo "  ✗ agent(s) still have unfilled multi-line placeholders: ${multi}— complete them (agent-roles.md)"
      fails=$((fails+1))
    else
      echo "  ✓ all 7 agents present, no unfilled placeholders"
    fi
  fi

  # 3b. Crash net present. Stage 5 writes to a binary .mpr that Studio Pro holds
  # open; without snapshot/restore a bad exec is recovered from git or not at all.
  # These are installed by init-project.sh — a project missing them predates that,
  # or someone deleted them.
  local missing_net="" s
  for s in _common.sh snapshot-mpr.sh restore-mpr.sh exec.sh; do
    [ -f "$PROJECT_DIR/bin/$s" ] || missing_net="$missing_net $s"
  done
  if [ -n "$missing_net" ]; then
    echo "  ✗ crash net incomplete, missing:$missing_net — run bin/init-project.sh (or bin/sync-project.sh)"
    fails=$((fails+1))
  else
    echo "  ✓ crash net present (snapshot / restore / guarded exec)"
  fi

  # 4. At least one module brief exists (JIT — the first module's brief must be ready)
  #
  # Two shapes are accepted, because brd-to-build-plan.md prescribes both: the per-module file,
  # and the MERGED form for single-module projects ("Single-module projects: merge it… two
  # documents at ~70% overlap is how one of them ends up unwritten"). Accepting only the first
  # held build-ready shut on a project that had followed the skill's own instruction, and the
  # only way out was to write the duplicate document the skill warns against. Found on a real
  # single-module project, 2026-09-08; exec.sh's advisory already recognised the merged form.
  if find_artifact -path '*/architecture/modules/*-brief.md' | grep -q .; then
    echo "  ✓ at least one module brief exists (architecture/modules/)"
  elif for _bp in "$PROJECT_DIR/architecture/build-plan.md" "${ANALYSIS_BASE:-$PROJECT_DIR}/architecture/build-plan.md"; do
         # the shared heading expression (stage4_briefs_missing, obligation-check.sh, artifact-check.sh; #950)
         [ -s "$_bp" ] && [ -n "$(tr -d '\r' < "$_bp" | sed -nE 's/^#+[[:space:]]+Module brief[[:space:]]+(—|–|-|:)[[:space:]]*([A-Za-z0-9_]+).*/\2/p')" ] && break
         _bp=""
       done; [ -n "$_bp" ]; then
    echo "  ✓ module brief merged into architecture/build-plan.md (single-module form, brd-to-build-plan.md)"
  else
    echo "  ✗ no module brief — either architecture/modules/<Module>/module-brief.md, or a '## Module brief — <Module>' section in architecture/build-plan.md (module-brief.md)"
    fails=$((fails+1))
  fi

  # 5. Design assets: wireframes + a design system file
  if find_artifact -path '*/wireframes/*.html' | grep -q .; then
    echo "  ✓ wireframes present"
  else
    echo "  ✗ no wireframes (design/wireframes/*.html) — design-artifacts.md"
    fails=$((fails+1))
  fi
  if find_artifact \( -name 'ds.css' -o -name 'design-system.html' \) | grep -q .; then
    # Name the stylesheet the later checks will read (_design-css.sh, #856) — or say none resolves.
    local ds_css
    if ds_css="$(mxtk_design_css "$PROJECT_DIR/design" "$ANALYSIS_BASE/design" "$PROJECT_DIR/app/design")"; then
      echo "  ✓ design system present (${ds_css#"$PROJECT_DIR"/})"
    else
      echo "  ✓ design system present (ds.css / design-system.html)"
      echo "  ⚠ Design system: no stylesheet resolves — design/design-system.html links none that exists and there is no design/ds.css, so check-design-reaches-app.sh and design-audit will find no design system (not counted as a FAIL)"
    fi
  else
    echo "  ✗ no design system (ds.css or design-system.html) — design-artifacts.md"
    fails=$((fails+1))
  fi

  # 6. Confirmed Marketplace Buys installed (bin/lib/marketplace-check.sh, evaluated above the
  #    stage loop). Only a FAIL counts: a Buy confirmed, the model there, SHOW MODULES read, the
  #    package absent. PENDING (no model yet, no mxcli, an unresolved row) is a note — build-ready
  #    usually runs before the model exists, and an instrument that could not measure never fails.
  #    The remedy (install, or --waive marketplace/<Name>) is never blocked by this (guard rule 7).
  case "${MXTK_MKT_STATUS:-}" in
    FAIL)
      echo "  ✗ Marketplace: $MXTK_MKT_NOTE"
      fails=$((fails+1)) ;;
    PENDING)
      echo "  ⚠ Marketplace: PENDING — $MXTK_MKT_NOTE (not counted as a FAIL)" ;;
    "") ;;
    *)
      echo "  ✓ Marketplace: $MXTK_MKT_STATUS — $MXTK_MKT_NOTE" ;;
  esac

  # 7. A fit-gap with a Marketplace review exists (bin/lib/marketplace-check.sh mxtk_fitgap_review;
  #    the judgement is skills/marketplace-catalogue.md). An unattended build skipped Stage 3 and
  #    hand-built, in Java, an LLM call the Marketplace GenAI modules provide; item 6 above reads
  #    only Buys, so a project with NO fit-gap passed it as PENDING. Not owed: joined above Stage
  #    3, or Stage 3 waived / excused by entry mode, or `Build type: poc` (skills/poc-build.md: no
  #    stage gates), while no fit-gap exists. A fit-gap that exists is always read.
  #    `--waive artifact/fit-gap --reason "..."` excuses it, never by deleting rows.
  #    ADVISORY: reported with a warning marker and NEVER counted in `fails`, until one real
  #    project has passed it with a real fit-gap; then make it blocking in its own PR.
  #    Field run 2026-11-14 on 2 toolkit-built apps (scratch copies; both are POC builds with no
  #    fit-gap): item 7 read 'not owed - Build type: poc' on both. With the build type edited to
  #    `full` in the copies it printed the ADVISORY 'no architecture/fit-gap.md' line on both and the
  #    fail count stayed 2 (other items); waived it read 'Fit-gap: WAIVED'. Exit 1 each time, from
  #    the other items. The has-a-fit-gap case was fixture-only: no real app had one.
  local fg_path fg_w=""
  fg_path="$(resolve_artifact_nonempty "architecture/fit-gap.md")"
  if [ -n "$ADOPTED_AT" ] && [ "$(stage_rank "$ADOPTED_AT")" -gt "$(stage_rank 3)" ]; then
    echo "  ✓ Fit-gap: not owed — project joined the toolkit at stage $ADOPTED_AT"
  elif fg_w="$(artifact_waived fit-gap)"; then
    echo "  ✓ Fit-gap: WAIVED — $fg_w"
  elif [ -z "$fg_path" ] && [ "$BUILD_TYPE" = poc ]; then
    # Before stage_waiver: that now also excuses Stage 3 for poc, in its own words.
    echo "  ✓ Fit-gap: not owed — Build type: poc (skills/poc-build.md) and no fit-gap exists"
  elif [ -z "$fg_path" ] && fg_w="$(stage_waiver 3)" && [ "${fg_w%%|*}" != "noreason" ]; then
    # A mode reason reads "not owed (mode: <m>) — <why>"; this line already says "not owed".
    fg_r="${fg_w#*|}"
    case "$fg_r" in "not owed (mode: "*)
      fg_m="${fg_r#not owed (mode: }"; fg_r="${fg_m%%)*} entry mode ${fg_m#*) }" ;;
    esac
    echo "  ✓ Fit-gap: not owed — $fg_r"
  else
    if ! type mxtk_fitgap_review >/dev/null 2>&1; then
      # shellcheck source=lib/marketplace-check.sh
      [ -r "$TOOLKIT_DIR/bin/lib/marketplace-check.sh" ] && . "$TOOLKIT_DIR/bin/lib/marketplace-check.sh"
    fi
    if type mxtk_fitgap_review >/dev/null 2>&1; then
      mxtk_fitgap_review "$fg_path" "$TOOLKIT_DIR/bin/lib/marketplace-catalogue.tsv"
      if [ "$MXTK_FG_STATUS" = PASS ]; then
        echo "  ✓ Fit-gap: $MXTK_FG_NOTE"
      else
        echo "  ⚠ Fit-gap: ADVISORY — $MXTK_FG_NOTE (not counted as a FAIL for now). Not owed here? gate-check.sh <project> --waive artifact/fit-gap --reason \"...\""
      fi
    else
      echo "  ⚠ Fit-gap: NOT CHECKED — bin/lib/marketplace-check.sh missing from $TOOLKIT_DIR (not counted as a FAIL)"
    fi
  fi

  echo ""
  if [ "$BUILD_TYPE" = poc ]; then
    echo "BUILD-READY: N/A (Build type: poc) — not owed (skills/poc-build.md); $fails item(s) above would block a full build"
    return 0
  fi
  if [ "$fails" -eq 0 ]; then
    echo "BUILD-READY: PASS — all wiring checks passed"
    return 0
  fi
  echo "BUILD-READY: FAIL — $fails item(s) above must be resolved before Stage 5 build"
  return 1
}

STAGE_NAMES=(0 1 2 3 4 5 6 7)

# Stage id -> value tables. Deliberately NOT bash indexed arrays.
#
# bash evaluates an array subscript as an ARITHMETIC EXPRESSION, not as a key. So
# RESULTS[$REQUESTED_STAGE] with a non-integer id such as 0.5 is a syntax error — and that
# error aborts the ENCLOSING COMPOUND COMMAND, i.e. the whole `if [ -n "$REQUESTED_STAGE" ]`
# block at the foot of this script INCLUDING its `exit 1`, so control resumes at the final
# `exit 0`. Measured 3/3 against an empty project: a forged PASS. Neither `:-` nor `set -u`
# prevents it (the expansion never completes, and the block's own exits are discarded).
# The same arithmetic also makes `05` mean stage 5, `0x0`/`1-1`/bare identifiers mean stage 0,
# and `a[n=2]` assign to n. And a non-integer in STAGE_NAMES kills the evaluation `for` loop
# mid-way, so index.html renders with the remaining stages silently missing.
#
# The line-46 whitelist currently rejects 0.5 first, so none of this is reachable today — this
# replacement is behaviour-identical on every accepted stage. It exists so that adding a
# fractional stage id later cannot arm the forged pass. bash 3.2 has no associative arrays, so
# these are newline/tab-delimited tables read by an exact-string accessor: no arithmetic, no
# eval, no subshell, arbitrary string keys.
tbl_add() { # tbl_add <table-var-name> <key> <value> — append a record in place.
  # printf -v, NOT "$(tbl_add ...)": command substitution strips trailing newlines and
  # collapses the whole table onto one line, after which `case "$line" in "$key"$'\t'*)`
  # matches the FIRST record as a prefix and returns every later record as its value. That
  # bug produced a fresh forged pass (exit 0 on a FAILing stage) in an earlier draft of this
  # very fix, which is why the fixture asserts on the FAIL and MANUAL paths too.
  printf -v "$1" '%s%s\t%s\n' "${!1}" "$2" "$3"
}
tbl_get() { # tbl_get <key> <table>; sets TBL_VALUE; rc 1 when the key is absent
  local key="$1" table="$2" line
  TBL_VALUE=""
  local IFS=$'\n'
  for line in $table; do
    case "$line" in
      "$key"$'\t'*) TBL_VALUE="${line#*$'\t'}"; return 0 ;;
    esac
  done
  return 1
}

STAGE_TITLES_TBL=""
tbl_add STAGE_TITLES_TBL 0 "Triage"
tbl_add STAGE_TITLES_TBL 1 "Analysis"
tbl_add STAGE_TITLES_TBL 2 "Requirements"
tbl_add STAGE_TITLES_TBL 3 "Architecture & Design"
tbl_add STAGE_TITLES_TBL 4 "Build Plan"
tbl_add STAGE_TITLES_TBL 5 "Build"
tbl_add STAGE_TITLES_TBL 6 "Test"
tbl_add STAGE_TITLES_TBL 7 "Cutover"

RESULTS_TBL=""
NOTES_TBL=""

# Protocol-freshness check: the session must have acknowledged the toolkit version it is
# working from. PROJECT.md records "Toolkit commit: <sha>" (set by the session-start ritual
# in CLAUDE.local.md); if the protocol has moved since that ack, the session is working from a
# stale read — the root cause of every skipped-gate incident so far.
#
# Compared against the REMOTE tip, not local HEAD. Local HEAD only advances when someone runs
# `git pull`, so a session that skips the pull records its stale SHA and the check compares the
# stale clone to itself — always passing, in precisely the case it exists to catch.
#
# Only PROTOCOL_PATHS invalidate an ack. The toolkit's rules live in skills/ and agents/;
# bin/, README and docs can move without a session needing to re-read anything. The strict
# form was tried: landing §1.6 turned PROJECT-C red claiming "the protocol changed" when only
# bin/ had moved. A gate that cries wolf teaches people to rubber-stamp the SHA without opening
# the runbook, which costs more than the bug it closes. See TOOLKIT-UPGRADE-PLAN.md §1.9.
#
# §1.9 softened this once already, from "any change" to "only skills/ and agents/". It was not
# enough, and the reason is structural: that filter asks WHICH FILES CHANGED, never WHETHER THIS
# SESSION DEPENDS ON THEM. Reproduced: a project with a signed-off Stage 0 is blocked because
# someone else pushed a two-word typo fix to a Stage 3 skill, while the board prints
# "Stage 0: PASS" directly above the block. The wrong party is punished — nothing in the blocked
# project changed — and the message can only imply whose fault it is. So the scope is now
# RELEVANCE, not file location: block when the requested gate depends on what moved, warn
# otherwise. Measured over the last 30 toolkit commits: 18/30 blocked before, 5-8/30 after, and
# Stage 5 correctly stays at 18/30 because almost all toolkit churn IS build-stage protocol.
TOOLKIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROTOCOL_PATHS="skills agents"

# ── Stage → protocol-file map ─────────────────────────────────────────────────
# WHICH protocol files a given gate actually depends on.
#
# THIS MAP IS NEW SURFACE AND IT CAN ROT. It has no upstream source: the runbook's Stage Matrix
# (§2) names each stage's owning skill in PROSE ("Owner: ba-agent", "per design-artifacts.md's
# full output list") and agent-roles.md maps agents to stage ranges. Both are readable by a
# human, neither by a script. What follows is a hand-derived encoding of those rows, so adding,
# renaming or re-homing a skill WILL silently desynchronise it.
#
# How you would notice, in the order the signals arrive:
#   1. The WARN banner names the changed files. A file you know is load-bearing for the stage
#      you are running, listed as "nothing this gate depends on", is a miss — fix the row.
#   2. A new or renamed skill matches nothing here, so protocol_is_mapped() returns false and
#      protocol_is_relevant() FAILS SAFE — it blocks every stage and the note says "(unmapped)".
#      A stale map therefore makes the gate NOISIER, never quieter: it degrades toward the old
#      always-block behaviour rather than toward silence. That is the deliberate failure
#      direction, and it is also the nag that gets the row added.
#   3. `ls skills/` against the union of these rows is a 10-second audit; anything in the former
#      and not the latter is either intentionally unmapped-and-always-relevant or a gap.
#
# What this gives up, stated plainly: a genuinely dangerous change to a skill filed here under
# the WRONG stage passes as a warning. That is a real regression against blocking on everything,
# bounded by the fail-safe above and by PROTOCOL_ALWAYS below.
#
# PROTOCOL_ALWAYS governs every stage: the runbook is the executable spec for all of them, and
# query-the-model.md gates any question asked before writing anything.
#
# agents/ is ALWAYS relevant too, and deliberately NOT stage-scoped. An agent definition governs
# HOW work is done rather than WHAT a given stage produces, so there is no stage at which a
# stale read of it is safe — you cannot know in advance which stage it will bite at. The cost is
# small and checkable rather than asserted: agents/ churns far less than skills/, and the
# block-rate measurement reports the agents/-only figure separately for exactly that reason.
# ── The runbook's Surface column ─────────────────────────────────────────────────────────
# WHY THIS EXISTS. This script walks the runbook's **Gate** column and, until now, nothing else.
# A gate asks "is the required evidence present and internally consistent" — it cannot ask "is
# the work any good", because that is a human's judgement and it is made by READING the stage's
# Surface artifact. So a stage could pass its gate while the one artifact a human would review
# had never been generated, and the board would show green. That is not hypothetical: on
# PROJECT-B the Stage 2 surface was simply never produced, the gate-required
# validation-report.md was, and "gate PASS" was read as "stage done" by the agent that wrote it.
#
# Reported, never enforced. A missing Surface does NOT fail a gate and does NOT touch the exit
# code — it is a stage nobody can review, which is a different complaint and belongs in a
# different sentence.
#
# PARSED, NOT COPIED. The list lives in exactly one place, skills/conversion-runbook.md §2, and
# is read out of it at runtime. A second copy here is the disease this repo keeps catching
# itself with (see bin/lib/discover-brds.sh's header). The cost of that choice is honest: the
# parser below is hand-tuned against PROSE cells and it WILL rot the day someone rewords one.
# When it does it must say "cannot parse", never fall silent — a surface that cannot be checked
# and a surface that is present must never print the same way.
RUNBOOK_FILE="$TOOLKIT_DIR/skills/conversion-runbook.md"

# "<stage>\t<raw cell>" for every stage that declares a Surface row.
stage_surface_cells() {
  [ -r "$RUNBOOK_FILE" ] || return 1
  awk '
    /^### Stage / { cur=""; if (match($0, /^### Stage (P|[0-7])/)) cur=substr($0, 11, RLENGTH-10); next }
    /^\| \*\*Surface\*\* \|/ && cur!="" {
      cell=$0; sub(/^\| \*\*Surface\*\* \| ?/,"",cell); sub(/ ?\|[[:space:]]*$/,"",cell)
      print cur "\t" cell; cur=""
    }
  ' "$RUNBOOK_FILE"
}

# The artifact patterns for one stage, space-separated. Empty output means either "no Surface
# row" or "a Surface row we could not read"; the caller distinguishes them via stage_surface_cells.
stage_surface_patterns() {
  local want="$1" st cell
  while IFS="$(printf '\t')" read -r st cell; do
    [ "$st" = "$want" ] || continue
    # Order matters. Strip parentheticals FIRST: Stage 3's cell carries an em-dash INSIDE a
    # parenthetical, so cutting at the gloss first would swallow design-system.html and the
    # wireframes with it. Cutting at " — " second is what keeps Stage 2's historical mention of
    # the renamed enrichment-summary.html — the exact file this whole check is about — from
    # being reported as a surface the project still owes.
    cell="$(printf '%s' "$cell" | sed -E 's/\([^)]*\)//g')"
    cell="${cell%% — *}"
    # Backticked tokens that look like artifacts. The no-space filter drops toolkit COMMANDS
    # (`bin/brd-report.sh <project-root>`); ^bin/ is belt-and-braces for the same reason.
    printf '%s' "$cell" \
      | grep -oE '`[^`]+`' | tr -d '`' \
      | grep -E '^[^ ]+\.(html|json|md)$' | grep -v '^bin/' \
      | sed -E 's/<[^>]*>/*/g' \
      | tr '\n' ' '
    return 0
  done <<EOF
$(stage_surface_cells)
EOF
  return 1
}

# "present" | "MISSING: a, b" | "not declared in runbook §2" | "cannot parse"
stage_surface_status() {
  local st="$1" pats missing="" pat base f hit
  if ! stage_surface_cells >/dev/null 2>&1; then
    echo "cannot parse — $RUNBOOK_FILE is unreadable"; return
  fi
  if ! pats="$(stage_surface_patterns "$st")"; then
    # No Surface row at all. §2's intro promises every stage a review surface, so this is a
    # runbook gap rather than a project one, and saying so is how it gets closed.
    echo "not declared in runbook §2"; return
  fi
  if [ -z "$(printf '%s' "$pats" | tr -d ' ')" ]; then
    echo "cannot parse — the Surface row for stage $st yielded no artifact"; return
  fi
  for pat in $pats; do
    hit=0
    # test-report.html is answered by the same function check_stage_6 uses (#233), so the
    # harness report pair also discharges it.
    if [ "$pat" = "test-report.html" ] && test_surface_hit; then continue; fi
    # progress-report.html replaced build-plan.html; a project that still has the old page keeps
    # its Surface green (the file is never deleted, so it must not read as missing).
    if [ "$pat" = "progress-report.html" ] && [ -e "$PROJECT_DIR/architecture/build-plan.html" ]; then continue; fi
    # SURFACE_BASES, not just the project root. §2's Surface cells are inconsistent about
    # paths: some carry one ("architecture/blueprint.html", "docs/report.json") and some name
    # the file bare ("design-system.html", "build-plan.html", "test-report.html"). A bare cell
    # was only ever globbed against the project root, so a surface sitting exactly where its
    # own skill puts it — design/design-system.html, architecture/build-plan.html — reported
    # MISSING while the file was right there.
    #
    # That is the worst possible direction for this check to fail in. The Surface column exists
    # because "gate PASS" was being read as "stage done" when the artifact a human reviews had
    # never been generated; a checker that cries missing on present files trains the reader to
    # ignore the line, which costs us the signal the column was added for. Found 2026-09-03 on
    # a project whose Stage 3 and Stage 4 surfaces were both present and both reported missing.
    #
    # Fixed here rather than in the runbook cells: the cells are prose a human reads, several
    # are legitimately bare (index.html at the root), and rewriting them all to carry paths
    # would re-home the convention in the spec to work around a limitation of the reader.
    #
    # "$PROJECT_DIR"/analysis added 2026-09-08: source-sufficiency.sh and triage-report.sh write
    # there by default, and before Stage 1 ANALYSIS_BASE is still the project root — so both
    # Stage 0 surfaces reported MISSING on every fresh project (a MOC/PSSR rebuild POC).
    for base in "$PROJECT_DIR" "$ANALYSIS_BASE" "$PROJECT_DIR/analysis" \
                "$PROJECT_DIR/design" "$PROJECT_DIR/architecture" "$PROJECT_DIR/docs"; do
      # Unmatched globs stay literal with nullglob off, so -e is the whole test.
      # "$base"/$pat, not $base/$pat: the base must be quoted (a project path with a space in
      # it word-splits otherwise and every surface reports MISSING), the pattern must not be
      # (it has to glob). Same idiom as the analysis/*/knowledge-base scan above.
      for f in "$base"/$pat; do [ -e "$f" ] && { hit=1; break 2; }; done
    done
    [ "$hit" = "1" ] || missing="$missing${missing:+, }$pat"
  done
  [ -z "$missing" ] && echo "present" || echo "MISSING: $missing"
}

# The one-line suffix appended to a stage's verdict.
stage_surface_suffix() {
  local s; s="$(stage_surface_status "$1")"
  case "$s" in
    present) printf ' · Surface present' ;;
    *)       printf ' · Surface %s' "$s" ;;
  esac
}

PROTOCOL_ALWAYS="skills/conversion-runbook.md skills/query-the-model.md agents/"
stage_protocol_paths() {
  # The arms below are GENERATED from bin/lib/skill-routing.tsv by bin/render-routing.sh.
  # Do not hand-edit them: add or change the skill's ROW (its `stages` column) and re-render.
  # This map used to be one of six hand-kept copies of the same routing knowledge; a skill
  # added to skills/ and forgotten here trips protocol_is_mapped()'s fail-safe and blocks
  # every stage as "(unmapped)" — noisy by design, but only after someone hits it.
  case "$1" in
# <!-- ROUTING:BEGIN stage-map -->
    P)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/grill-mode.md skills/agent-roles.md skills/dispatching.md skills/bootstrap-project.md skills/cloud-dev-environment.md skills/existing-app-change.md skills/app-analysis.md skills/mendix-epics-api.md skills/corpus-extraction-integrity.md skills/platform-link.md" ;;
    0)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-scope.md skills/source-triage.md skills/image-transcription.md skills/small-project-tier.md skills/existing-app-change.md skills/decompose-app.md skills/app-analysis.md skills/layering-review.md skills/module-dependency-review.md skills/microflow-loop-antipatterns.md skills/assess-migration.md skills/migration-pipeline.md skills/rehost-app.md skills/migrate-general.md skills/migrate-outsystems.md skills/source-os11.md skills/os-xml-schema.md skills/source-node-express-react.md skills/document-discovery.md skills/extractor-quality-loop.md skills/qa-loop-goal-pattern.md skills/mendix-epics-api.md skills/corpus-extraction-integrity.md skills/gate-check-file-locations.md" ;;
    1)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-extraction.md skills/dispatching.md skills/image-transcription.md skills/small-project-tier.md skills/migration-pipeline.md skills/rehost-app.md skills/source-os11.md skills/os-xml-schema.md skills/source-node-express-react.md skills/document-discovery.md skills/extractor-quality-loop.md skills/kb-generation.md skills/corpus-extraction-integrity.md" ;;
    2)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-brd.md skills/checkpoints/checkpoint-architecture.md skills/dispatching.md skills/image-transcription.md skills/small-project-tier.md skills/kb-generation.md skills/brd-generation.md skills/brd-validation.md" ;;
    3)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-design.md skills/dispatching.md skills/small-project-tier.md skills/mendix-best-practices-index.md skills/decompose-app.md skills/mendix-service-seam.md skills/layering-review.md skills/architecture-blueprint.md skills/marketplace-catalogue.md skills/modularize-domain.md skills/design-artifacts.md skills/process-map.md skills/interaction-model.md skills/brd-to-build-plan.md skills/learned-multilingual-app.md skills/workflow-structure-rules.md skills/rest-between-mendix-apps.md skills/learned-mdl-cannot-express.md" ;;
    4)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-build.md skills/agent-roles.md skills/dispatching.md skills/small-project-tier.md skills/module-brief.md skills/module-folder-convention.md skills/brd-to-build-plan.md skills/coverage-ledger.md skills/workflow-structure-rules.md skills/rest-integration-first-time-right.md skills/rest-between-mendix-apps.md skills/learned-constants-and-secrets.md skills/mxcli-reports.md" ;;
    5|build-ready) echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/agent-roles.md skills/dispatching.md skills/look-review-file.md skills/module-brief.md skills/mdl-deltas-card.md skills/learned-mdl-preflight.md skills/module-folder-convention.md skills/learned-microflow-patterns.md skills/learned-rules-archive.md skills/microflow-preflight.md skills/mendix-best-practices-index.md skills/ui-preflight-pages.md skills/design-spacing.md skills/learned-stylegallery.md skills/ui-loop.md skills/watch-restart.md skills/module-review.md skills/module-review-look.md skills/change-review.md skills/review-checklists.md skills/testing-shape.md skills/decompose-app.md skills/mendix-service-seam.md skills/microflow-loop-antipatterns.md skills/rehost-app.md skills/marketplace-catalogue.md skills/iterative-build-loop.md skills/mdl-cookbook-microflows.md skills/build/mdl/oneshot-mdl-method.md skills/learned-page-patterns.md skills/learned-multilingual-app.md skills/oneshot-page-structure-patterns.md skills/mendix-agents.md skills/mendix-agent-ui.md skills/mendix-agent-setup.md skills/fixture-seeding.md skills/journey-proof.md skills/unhappy-path-testing.md skills/monkey-test.md skills/load-test.md skills/unit-test.md skills/e2e-locators-that-lie.md skills/report-schema.md skills/harness-architecture.md skills/process-coherence-pass.md skills/lint-that-actually-runs.md skills/improvement-register.md skills/journey-examples.md skills/wiring-sweep.md skills/must-haves.md skills/learned-workflow-patterns.md skills/workflow-structure-rules.md skills/rest-integration-first-time-right.md skills/rest-between-mendix-apps.md skills/bug-submission-checklist.md skills/empty-widget-triage.md skills/learned-sidebar-collapse-icons.md skills/learned-popup-navigation.md skills/learned-datagrid-customcontent-binding.md skills/learned-popup-feedback-pattern.md skills/learned-mdl-cannot-express.md skills/learned-css-that-never-applied.md skills/css-focus-ring-and-atlas-carriers.md skills/learned-detection-gaps.md skills/learned-dg2-patterns.md skills/learned-file-upload-widget.md skills/security-is-not-a-later-script.md skills/learned-local-db-confusion.md skills/full-harness-audit.md skills/test-result-audit.md skills/finding-disposition.md skills/preview-over-hub-tunnel.md skills/walking-skeleton.md skills/platform-link.md skills/teamserver-alignment.md skills/learned-constants-and-secrets.md skills/mxcli-reports.md" ;;
    6)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-cutover.md skills/dispatching.md skills/look-review-file.md skills/learned-rules-archive.md skills/mendix-best-practices-index.md skills/watch-restart.md skills/module-review.md skills/module-review-look.md skills/change-review.md skills/review-checklists.md skills/testing-shape.md skills/existing-app-assurance.md skills/decompose-app.md skills/app-analysis.md skills/module-dependency-review.md skills/microflow-loop-antipatterns.md skills/rehost-app.md skills/qa-loop-goal-pattern.md skills/learned-multilingual-app.md skills/mendix-agent-setup.md skills/e2e-harness-base.md skills/learned-db-assertions.md skills/fixture-seeding.md skills/journey-proof.md skills/unhappy-path-testing.md skills/monkey-test.md skills/load-test.md skills/unit-test.md skills/e2e-locators-that-lie.md skills/learned-skill-ux-audit.md skills/learned-skill-scope-delta.md skills/report-schema.md skills/harness-architecture.md skills/process-coherence-pass.md skills/e2e-evidence-report.md skills/record-demo-video.md skills/demo-recording-polish.md skills/live-demo-autopilot.md skills/share-demo-package.md skills/lint-that-actually-runs.md skills/improvement-register.md skills/journey-examples.md skills/wiring-sweep.md skills/must-haves.md skills/workflow-structure-rules.md skills/rest-between-mendix-apps.md skills/bug-submission-checklist.md skills/empty-widget-triage.md skills/anonymize-client-app-for-demo.md skills/learned-css-that-never-applied.md skills/css-focus-ring-and-atlas-carriers.md skills/learned-detection-gaps.md skills/learned-local-db-confusion.md skills/full-harness-audit.md skills/test-result-audit.md skills/finding-disposition.md skills/handoff-to-studio-pro.md skills/preview-over-hub-tunnel.md skills/platform-link.md skills/teamserver-alignment.md skills/learned-constants-and-secrets.md skills/mxcli-reports.md" ;;
    7)  echo "skills/interview-protocol.md skills/asking-mechanics.md skills/change-intake.md skills/change-intake-detail.md skills/grill-mode.md skills/checkpoints/checkpoint-template.md skills/checkpoints/checkpoint-cutover.md skills/close-the-loop.md skills/share-demo-package.md skills/handoff-to-studio-pro.md skills/platform-link.md skills/teamserver-alignment.md skills/deploy-to-sandbox.md skills/mxcli-reports.md" ;;
    *)  echo "" ;;
# <!-- ROUTING:END -->
  esac
}
# stages_for_protocol_files <file...> — which stages route to these files. Used to turn "eight
# skill files changed" into "this touches stages 3 and 5", which is the form a reader can act on.
stages_for_protocol_files() {
  local st k f out=""
  for st in P 0 1 2 3 4 5 6 7; do
    for f in "$@"; do
      for k in $(stage_protocol_paths "$st"); do
        case "$f" in "$k"*) out="$out$st "; break 2 ;; esac
      done
    done
  done
  printf '%s' "$out" | sed 's/ *$//'
}

# Does this file appear under ANY stage? A "no" is what triggers the fail-safe.
protocol_is_mapped() {
  local f="$1" st k
  for st in P 0 1 2 3 4 5 6 7; do
    for k in $(stage_protocol_paths "$st") $PROTOCOL_ALWAYS; do
      case "$f" in "$k"*) return 0 ;; esac
    done
  done
  return 1
}
# Relevant to the REQUESTED gate? Unmapped files are relevant (fail-safe).
protocol_is_relevant() {
  local f="$1" k
  for k in $PROTOCOL_ALWAYS $(stage_protocol_paths "${REQUESTED_STAGE:-}"); do
    case "$f" in "$k"*) return 0 ;; esac
  done
  protocol_is_mapped "$f" || return 0
  return 1
}

# Evaluation cache (#583): `--closeout` right after a stage query replays that query's variables
# instead of re-evaluating. Everything from here to the "Regenerate index.html" block is the
# evaluation; see bin/lib/gate-cache.sh for exactly when a hit is allowed.
. "$TOOLKIT_DIR/bin/lib/gate-cache.sh"
# The one BRD locator (its header says why there is only one); stage4_coverage asks it.
. "$TOOLKIT_DIR/bin/lib/discover-brds.sh"
# The "untouched scaffold" predicate sync-project.sh uses; check_stage_0 asks it (#635).
. "$TOOLKIT_DIR/bin/lib/triage-template.sh"
# mxtk_jq: jq with \r stripped, so a Windows jq.exe's CRLF cannot turn a blocking count into a
# failed `-gt` that reads as false (#946). Every captured `jq -r` below goes through it.
. "$TOOLKIT_DIR/bin/lib/portable.sh"
GC_CACHE_HIT=0
[ "$CLOSEOUT" = "1" ] && gc_cache_try
[ -n "${MXTK_GATE_CACHE_TRACE:-}" ] && [ "$CLOSEOUT" = "1" ] && echo "gate-cache: $([ "$GC_CACHE_HIT" = 1 ] && echo hit || echo miss)" >&4
if [ "$GC_CACHE_HIT" = "1" ]; then
  eval "$GC_CACHE_SNAPSHOT"
else
gc_cache_begin

# The fetch below runs at most once per MXTK_FETCH_TTL_MIN minutes (default 15; 0 = every run) per
# toolkit clone (#583: a git fetch is a network round trip plus four processes on every query, and a
# Stage close runs three queries in a row). The stamp lives inside the clone's git dir, written only
# after a fetch SUCCEEDED, so a failed or skipped fetch is never remembered as a good one. A fresh
# stamp reuses the remote-tracking ref the last fetch left, which is exactly what a successful
# fetch would have compared against, minutes later. A worktree or submodule checkout has a .git
# FILE ("gitdir: <path>"), read here without a process; a .git that is neither means there is
# nowhere safe to put the stamp, and every run fetches as before.
GC_FETCH_STAMP=""
if [ -d "$TOOLKIT_DIR/.git" ]; then
  GC_FETCH_STAMP="$TOOLKIT_DIR/.git/mxtk-last-fetch"
elif [ -f "$TOOLKIT_DIR/.git" ]; then
  _gc_gd=""; read -r _ _gc_gd < "$TOOLKIT_DIR/.git" 2>/dev/null || true
  case "$_gc_gd" in /*|[A-Za-z]:*) ;; ?*) _gc_gd="$TOOLKIT_DIR/$_gc_gd" ;; esac
  [ -n "$_gc_gd" ] && [ -d "$_gc_gd" ] && GC_FETCH_STAMP="$_gc_gd/mxtk-last-fetch"
fi
gc_fetch_is_fresh() {
  local ttl="${MXTK_FETCH_TTL_MIN:-15}"
  case "$ttl" in ''|*[!0-9]*) return 1 ;; esac
  [ -n "$GC_FETCH_STAMP" ] && [ "$ttl" -gt 0 ] && [ -f "$GC_FETCH_STAMP" ] || return 1
  [ -n "$(find "$GC_FETCH_STAMP" -mmin "-$ttl" 2>/dev/null)" ]
}
gc_fetch_stamp() { [ -n "$GC_FETCH_STAMP" ] && : > "$GC_FETCH_STAMP" 2>/dev/null; return 0; }

TOOLKIT_HEAD="$(git -C "$TOOLKIT_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown")"

# Resolve the reference tip. Fetch failure must not silently degrade to the old self-comparison:
# fall back to local HEAD so offline work isn't stranded, but label the verdict UNVERIFIED so a
# pass that proved nothing cannot read as a pass that did.
SYNC_REF_LABEL="origin"
# The fetch is the only network call in this script and it had no timeout and no opt-out, so a
# slow or captive network turned a local file check into an unbounded wait. Two guards, both of
# which fall through to the existing UNVERIFIED path rather than failing:
#   - MXTK_NO_FETCH=1 skips it outright.
#   - Otherwise it is capped by git's own low-speed abort (~8s). A `timeout`/`gtimeout` wrapper
#     was rejected: macOS ships NEITHER, so it would have silently broken every trainer's Mac.
#     GIT_TERMINAL_PROMPT=0 stops it blocking forever on credentials nobody is there to type.
if [ "${MXTK_NO_FETCH:-0}" = "1" ]; then
  TOOLKIT_REF="$TOOLKIT_HEAD"
  SYNC_REF_LABEL="local HEAD — UNVERIFIED, fetch skipped (MXTK_NO_FETCH=1)"
elif git -C "$TOOLKIT_DIR" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 \
   && { gc_fetch_is_fresh \
        || { GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=5}" \
             git -C "$TOOLKIT_DIR" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=8 fetch --quiet 2>/dev/null \
             && gc_fetch_stamp; }; }; then
  TOOLKIT_REF="$(git -C "$TOOLKIT_DIR" rev-parse --short '@{u}' 2>/dev/null || echo "unknown")"
else
  TOOLKIT_REF="$TOOLKIT_HEAD"
  SYNC_REF_LABEL="local HEAD — UNVERIFIED, could not reach origin"
fi

# Verdict vocabulary. Protocol staleness NEVER blocks by default — it NOTIFIES.
#   PASS   — the ack is current (or ahead of origin: unpushed toolkit work).
#   WARN   — the toolkit moved, but nothing the requested gate depends on changed. One quiet
#            line, no banner. Relevance is used here for VOLUME, not for gating.
#   NOTICE — something the reader should act on: protocol the requested gate depends on moved,
#            or freshness cannot be established at all. Gets the full lettered notice.
# Only --strict-protocol turns NOTICE into a block. See the rationale below the verdict.
SYNC_STATUS="NOTICE"
SYNC_NOTE="$REGISTER has no 'Toolkit commit:' line — protocol freshness cannot be established"
SYNC_HEADLINE="$REGISTER records no toolkit commit, so this project's protocol freshness is unknown."
SYNC_DETAIL=""
SYNC_OPT_A="Record the current protocol commit:  $0 $PROJECT_DIR --ack-protocol"
if [ "$REG_AMBIGUOUS" = "1" ]; then
  # Do not say "none found" when the problem is that there are two. Naming the wrong cause sends
  # the reader looking for a missing file that is not missing.
  SYNC_NOTE="cannot evaluate: $REG_COUNT differing decision registers exist and none is named — see the ⚠ notice above"
  SYNC_HEADLINE="$REG_COUNT differing decision registers under $PROJECT_DIR, so protocol freshness cannot be read from either."
elif [ -z "$REGISTER" ] || [ ! -f "$REGISTER" ]; then
  SYNC_NOTE="no decision register (PROJECT.md) found under $PROJECT_DIR — protocol freshness cannot be established"
  SYNC_HEADLINE="No decision register (PROJECT.md) under $PROJECT_DIR, so protocol freshness is unknown."
  SYNC_OPT_A="Scaffold one:  bin/init-project.sh $PROJECT_DIR   (it stamps the current commit)"
fi
# Reads $REGISTER, not "$PROJECT_DIR/PROJECT.md" (bug02): on PROJECT-D the root stub acked
# 11eafdf while the live nested register acked 13b5445, so the freshness verdict described a
# register nobody had touched since 16 July.
if [ -n "$REGISTER" ] && [ -f "$REGISTER" ]; then
  RECORDED="$(grep -o 'Toolkit commit: [a-f0-9]*' "$REGISTER" | head -1 | awk '{print $3}')"
  if [ -n "${RECORDED:-}" ]; then
    if [ "$RECORDED" = "$TOOLKIT_REF" ]; then
      SYNC_STATUS="PASS"
      SYNC_NOTE="session acknowledged toolkit commit $TOOLKIT_REF ($SYNC_REF_LABEL)"
    elif ! git -C "$TOOLKIT_DIR" cat-file -e "${RECORDED}^{commit}" 2>/dev/null; then
      SYNC_NOTE="$REGISTER acknowledges toolkit commit $RECORDED, which does not exist in the toolkit clone"
      SYNC_HEADLINE="$REGISTER acknowledges toolkit commit $RECORDED, which this clone has never seen."
      SYNC_DETAIL="Nothing can be diffed against it, so freshness is unknown rather than stale."
      SYNC_OPT_A="Fetch the toolkit, then re-baseline:  $0 $PROJECT_DIR --ack-protocol"
    elif git -C "$TOOLKIT_DIR" merge-base --is-ancestor "$TOOLKIT_REF" "$RECORDED" 2>/dev/null; then
      SYNC_STATUS="PASS"
      SYNC_NOTE="ack $RECORDED is ahead of $TOOLKIT_REF ($SYNC_REF_LABEL) — unpushed toolkit work, acknowledgement is current"
    else
      # --diff-filter=MDR, i.e. ADDED files are dropped: a protocol file that did not exist when
      # the ack was made cannot invalidate a read that already happened. Empirically safe on this
      # repo — every mass-restructure that added a skill also MODIFIED the file that routes to
      # it, so the restructure is still caught through the M paths. Renames and deletions are
      # kept: a skill you may have read disappearing is real risk.
      # shellcheck disable=SC2086 — PROTOCOL_PATHS is a deliberate multi-pathspec list.
      SYNC_CHANGED="$(git -C "$TOOLKIT_DIR" diff --name-only --diff-filter=MDR "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS 2>/dev/null || true)"
      SYNC_ADDED="$(git -C "$TOOLKIT_DIR" diff --name-only --diff-filter=A "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS 2>/dev/null || true)"
      SYNC_RELEVANT=""
      SYNC_IRRELEVANT=""
      SYNC_UNMAPPED=""
      for f in $SYNC_CHANGED; do
        if protocol_is_relevant "$f"; then
          SYNC_RELEVANT="$SYNC_RELEVANT $f"
          protocol_is_mapped "$f" || SYNC_UNMAPPED="$SYNC_UNMAPPED $f"
        else
          SYNC_IRRELEVANT="$SYNC_IRRELEVANT $f"
        fi
      done
      SYNC_MOVED="$(printf '%s\n%s\n' "$SYNC_CHANGED" "$SYNC_ADDED" | grep -v '^$' | tr '\n' ' ' | sed 's/ *$//')"
      if [ -n "$SYNC_RELEVANT" ]; then
        # Line counts are REPORTED, never used to filter. Measured on this repo, diff size is
        # anti-correlated with importance: the one-line diffs in the window are STOP-rule
        # corrections in learned-mdl-preflight.md, while the largest are anonymization sweeps
        # that changed no rule at all. The count exists to make the notice and the ack record
        # legible — "1 insertion" reads very differently from "636 insertions".
        # shellcheck disable=SC2086 — SYNC_RELEVANT is a deliberate multi-pathspec list.
        SYNC_LINES="$(git -C "$TOOLKIT_DIR" diff --shortstat "$RECORDED" "$TOOLKIT_REF" -- $SYNC_RELEVANT 2>/dev/null | sed 's/^ *//')"
        SYNC_NOTE="protocol that gate '${REQUESTED_STAGE:-all}' depends on changed since the ack ($RECORDED → $TOOLKIT_REF, $SYNC_REF_LABEL) —$SYNC_RELEVANT ($SYNC_LINES)"
        SYNC_HEADLINE="The toolkit moved since this project acknowledged it ($RECORDED → $TOOLKIT_REF, $SYNC_REF_LABEL)."
        SYNC_DETAIL="Changed, and gate '${REQUESTED_STAGE:-all}' depends on it:$SYNC_RELEVANT ($SYNC_LINES)"
        SYNC_OPT_A="Read it and accept:  $0 $PROJECT_DIR --ack-protocol   (shows the diff, then records it)"
        if [ -n "$SYNC_UNMAPPED" ]; then
          SYNC_NOTE="$SYNC_NOTE [unmapped, treated as relevant:$SYNC_UNMAPPED — add it to stage_protocol_paths()]"
          SYNC_DETAIL="$SYNC_DETAIL
    Unmapped, so treated as relevant:$SYNC_UNMAPPED — add it to stage_protocol_paths()."
        fi
      elif [ -n "$SYNC_MOVED" ]; then
        # Relevance decides VOLUME, not gating: this one is a single quiet line, deliberately
        # without the banner. A notice that appears in full on every run for three weeks becomes
        # wallpaper, and wallpaper is how the original gate trained people to rubber-stamp.
        SYNC_STATUS="WARN"
        SYNC_NOTE="toolkit moved ($RECORDED → $TOOLKIT_REF, $SYNC_REF_LABEL); nothing gate '${REQUESTED_STAGE:-all}' depends on changed — $SYNC_MOVED. Ack when convenient: $0 $PROJECT_DIR --ack-protocol"
      else
        SYNC_STATUS="PASS"
        SYNC_NOTE="ack $RECORDED is behind $TOOLKIT_REF ($SYNC_REF_LABEL) but no protocol path (${PROTOCOL_PATHS// /, }) changed — acknowledgement still valid"
      fi
    fi
  fi
fi

# Does this verdict stop the run? Only under --strict-protocol, and only at NOTICE level.
# DEFAULT IS NEVER. The whole history of this check is a gate that blocked the wrong party: the
# project that gets blocked is the one that changed nothing, because someone ELSE pushed to a
# shared repo. §1.9's own conclusion — "a gate that cries wolf trains people to rubber-stamp the
# SHA without opening the runbook, which costs more than the bug it closes" — applies with more
# force to a block than to a warning. So the reader is TOLD, with the options spelled out, and
# the stage verdict below is evaluated and reported on its own merits regardless. Anyone who
# wants the old behaviour in CI opts in with --strict-protocol.
SYNC_BLOCKING=0
[ "$STRICT_PROTOCOL" = "1" ] && [ "$SYNC_STATUS" = "NOTICE" ] && SYNC_BLOCKING=1

# The one-line verdict is jargon by construction — it names commits and paths so a maintainer
# can act on it without a second command. Non-verbose readers get the same verdict in words.
if [ "$PROTOCOL_VERBOSE" = "1" ]; then
  printf "Sync (Protocol freshness): %s — %s\n" "$SYNC_STATUS" "$SYNC_NOTE"
else
  case "$SYNC_STATUS" in
    PASS)   printf "Toolkit updates: up to date.\n" ;;
    WARN)   printf "Toolkit updates: the shared toolkit moved, but nothing this stage uses changed. No action needed.\n" ;;
    NOTICE) printf "Toolkit updates: available, not yet reviewed. Nothing is blocked.\n" ;;
    *)      printf "Toolkit updates: %s\n" "$SYNC_STATUS" ;;
  esac
fi
if [ "$SYNC_STATUS" = "NOTICE" ]; then
  # Lead with the CHOICE, not with the diagnosis. The old message named files, showed no diff,
  # offered no command, and did not say where the value it wanted was written — so the only
  # available response was to go and find the four-step ritual in another file.
  echo ""
  # LAYERED, and plain-language by default (2026-08-26). The old notice was written for someone
  # who already knew what a "protocol commit" was: it led with two abbreviated SHAs, said "ack",
  # and named skill file paths. A TAM running this in an enablement session reads that and can
  # only conclude something is broken. Nothing about the SHAs helps them decide; the decision is
  # "has the shared toolkit changed in a way that affects what I am about to build?" — so ask
  # exactly that, in those words, and put the identifiers behind --verbose for the people who
  # actually diff things.
  if [ "$PROTOCOL_VERBOSE" = "1" ]; then
    echo "  ⚠ $SYNC_HEADLINE"
    [ -n "$SYNC_DETAIL" ] && printf '    %s\n' "$SYNC_DETAIL"
  else
    echo "  ⚠ The shared toolkit has been updated since this project last checked."
    if [ -n "${SYNC_RELEVANT:-}" ]; then
      SYNC_N="$(printf '%s' "$SYNC_RELEVANT" | wc -w | tr -d ' ')"
      echo "    $SYNC_N guidance file(s) that this stage relies on changed. Nothing is broken and"
      echo "    nothing is blocked — this is asking whether you want to take the update."
    fi
  fi
  if [ -n "${SYNC_RELEVANT:-}" ]; then
    # shellcheck disable=SC2086 — SYNC_RELEVANT is a deliberate list.
    SYNC_STAGES="$(stages_for_protocol_files $SYNC_RELEVANT)"
    [ -n "$SYNC_STAGES" ] && echo "    Stages this touches: $SYNC_STAGES"
    if [ "$PROTOCOL_VERBOSE" != "1" ]; then
      echo "    For the file list and commit ids, re-run with --verbose."
    fi
  fi
  echo ""
  if [ "$PROTOCOL_VERBOSE" = "1" ]; then
    echo "    A) $SYNC_OPT_A"
  else
    echo "    If you are an agent: run \"$0 $PROJECT_DIR --ack-protocol --verbose\" to see what"
    echo "    changed, summarise it for the user in plain language, ask whether to take the"
    echo "    update, and only if they say yes re-run with --ack-protocol --approved-in-chat."
    echo "    Do not decide this on the user's behalf and do not ask them to type anything."
    echo ""
    echo "    A) Take the update  — the agent records it for you once you say yes."
  fi
  if [ "$SYNC_BLOCKING" = "1" ]; then
    echo "    B) Proceed anyway:  $0 --force-stale $PROJECT_DIR ${REQUESTED_STAGE:-<stage>}"
    echo "       (--strict-protocol is on, so this run WILL stop; the bypass is logged.)"
  else
    echo "    B) Decide later — nothing is blocked. This notice repeats until you answer."
    echo "    C) Not needed here — if the update asks for work this project already did its own"
    echo "       way, or is past: $0 --waive <stage> --reason \"...\" $PROJECT_DIR"
    echo "       Taking the update (A) never obliges you to produce anything; it records that"
    echo "       you were told."
  fi
  echo ""
fi

# ── The build log: where an ack or a bypass leaves its trace ─────────────────
# Hard-coded to docs/BUILD-LOG.md. Resolving it from CLAUDE.local.md's ## Wiring block would be
# more correct for projects that keep their build log elsewhere, and is the obvious follow-up;
# it is not done here because a missing/renamed log must never be the reason an ack fails.
BUILD_LOG="$PROJECT_DIR/docs/BUILD-LOG.md"
# Read-time checks over that log (#767): the stale-readout note and the unlogged-ask nudge.
if [ -r "$TOOLKIT_DIR/bin/lib/build-log-read.sh" ]; then
  # shellcheck source=lib/build-log-read.sh
  . "$TOOLKIT_DIR/bin/lib/build-log-read.sh"
fi
build_log_append() {
  mkdir -p "$(dirname "$BUILD_LOG")" 2>/dev/null || true
  printf '%s  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$BUILD_LOG"
}

# ── --adopt / --waive: the way a project says "not here, and here is why" ────
#
# Writes ONE line into the resolved register and one into the build log, then exits. It writes
# nothing else and grades nothing — the next ordinary run reads the line back through reg_field()
# and the stage turns WAIVED. That indirection is deliberate: the line in the register is the
# authority, so a human can write, edit or delete it by hand without this script's help, and
# deleting it puts the stage straight back under the gate.
register_set_line() { # register_set_line <Label> <value> — replace the line, or append a section
  local label="$1" value="$2" tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/reg.XXXXXX")" || return 1
  if awk -v lab="$label" -v val="$value" '
       BEGIN { key = tolower(lab) }
       # Same comment guard as reg_field(): never rewrite a label the reader would not have read.
       /<!--/ { incomment = 1 }
       incomment { print; if ($0 ~ /-->/) incomment = 0; next }
       !done {
         line = $0; gsub(/^[ \t>*_-]+/, "", line)
         i = index(line, ":")
         if (i > 0) {
           k = tolower(substr(line, 1, i - 1)); gsub(/^[ \t]+|[ \t]+$/, "", k)
           # Bold markers only — see reg_field(). The blanket asterisk strip here made
           # --waive source/dir/* append a second line (and a second "## Toolkit
           # position" heading) every time it ran, instead of replacing the first.
           if (k ~ /^\*\*[^*\/ \t]/) k = substr(k, 3)
           if (k ~ /[^*\/ \t]\*\*$/) k = substr(k, 1, length(k) - 2)
           if (k == key) { print lab ": " val; done = 1; next }
         }
       }
       { print }
       END { exit !done }
     ' "$REGISTER" > "$tmp"; then
    cat "$tmp" > "$REGISTER"; rm -f "$tmp"; return 0
  fi
  rm -f "$tmp"
  printf '\n## Toolkit position\n\n%s: %s\n' "$label" "$value" >> "$REGISTER"
}

# register_add_decision <stage> <decision> <status> <notes> — append one row to the register's
# "## Decisions" table (after its last row), or a new section when there is none.
register_add_decision() {
  local tmp row; tmp="$(mktemp "${TMPDIR:-/tmp}/gc-dec.XXXXXX")" || return 1
  row="| $1 | $2 | $3 | $4 |"
  if awk -v row="$row" '
       /^##[ \t]+Decisions/ { insec = 1 }
       insec && /^\|/ { intab = 1; print; next }
       insec && intab && !/^\|/ { print row; done = 1; insec = 0; intab = 0 }
       insec && /^##[ \t]/ && !/Decisions/ { if (!done) { print row; print ""; done = 1 }; insec = 0 }
       { print }
       END { if (insec && !done) { print row; done = 1 }; exit !done }
     ' "$REGISTER" > "$tmp"; then
    cat "$tmp" > "$REGISTER"; rm -f "$tmp"; return 0
  fi
  rm -f "$tmp"
  printf '\n## Decisions\n\n| Stage | Decision | Status | Notes |\n|---|---|---|---|\n%s\n' "$row" >> "$REGISTER"
}

if [ -n "$ADOPT_STAGE" ] || [ -n "$WAIVE_STAGE" ]; then
  if [ -z "$REGISTER" ] || [ ! -f "$REGISTER" ]; then
    echo "No decision register (PROJECT.md) found under $PROJECT_DIR — nothing to record in." >&2
    echo "Scaffold one first:  bin/init-project.sh $PROJECT_DIR" >&2
    exit 1
  fi
  if [ -n "$ADOPT_STAGE" ]; then
    ADOPT_STAGE="$(printf '%s' "$ADOPT_STAGE" | tr '[:lower:]' '[:upper:]')"
    register_set_line "Adopted at stage" "$ADOPT_STAGE — $WAIVER_REASON" \
      || { echo "Could not write to $REGISTER" >&2; exit 1; }
    build_log_append "TOOLKIT-ADOPTED-AT $ADOPT_STAGE reason: $WAIVER_REASON"
    echo "Recorded in $REGISTER:  Adopted at stage: $ADOPT_STAGE — $WAIVER_REASON"
    echo "Every stage before $ADOPT_STAGE now reports WAIVED and exits 0. Stage P is deliberately"
    echo "not covered — the kickoff interview is how the toolkit learns what this project is."
    # UNATTENDED IS THE PRIMARY CASE (2026-11-17). Under `Interview mode: auto` an agent can adopt
    # past the design and plan stages with any reason it likes, so on a pipeline-mode project an
    # adoption that skips Stage 3 or 4 is also a ✋ decision a person still owes: an ASSUMED row
    # stamped consentBy: auto-mode, which auto_hand_pending() lists on every run and which keeps
    # Stage 6 FAILing until a person puts their name in consentBy. Interactive runs are unchanged.
    case "$ADOPT_STAGE" in 4|5|6|7)
      case "$ENTRY_MODE" in migration|requirements-driven)
        # Strictest reading (mxtk_auto_word, project-bin/_position.sh): the resolver, or the register
        # line's first word — interview-mode.sh reads "auto (questions go to ...)" as steering.
        if [ "$(bash "$TOOLKIT_DIR/bin/interview-mode.sh" "$PROJECT_DIR" 2>/dev/null)" = auto ] \
           || { declare -F mxtk_auto_word >/dev/null && mxtk_auto_word "$(reg_field "interview mode" 2>/dev/null || true)"; }; then
          _ad_st=4; [ "$ADOPT_STAGE" = 4 ] && _ad_st=3
          register_add_decision "$_ad_st" "Adopted at stage $ADOPT_STAGE (skips design/plan): $WAIVER_REASON" "ASSUMED" \
            "consentBy: auto-mode · consentAt: $(date -u +%Y-%m-%d) — ✋ human-pending: a person confirms or overturns it (their name in consentBy); Stage 6 FAILs until then" \
            || { echo "Could not write the ✋ decision row to $REGISTER" >&2; exit 1; }
          build_log_append "TOOLKIT-ADOPTED-AT $ADOPT_STAGE human-pending (Interview mode: auto)"
          echo "✋ Interview mode: auto — this adoption skips Stage $_ad_st on a $ENTRY_MODE project, so it is"
          echo "  recorded as a human-pending Stage-$_ad_st decision (ASSUMED, consentBy: auto-mode). It clears the"
          echo "  plan rule for building, and Stage 6 FAILs until a person confirms it."
        fi ;;
      esac ;;
    esac
  else
    # An obligation waiver (bin/lib/obligations.tsv) uses the SAME flag and the same reason
    # requirement, because a second waiver vocabulary is a second place to look and a second
    # thing to keep in step. Spelled as a target rather than a stage:
    #     --waive look/Orders --reason "integration module, no pages"   (one module)
    #     --waive sweep       --reason "QA runs in the client's own suite"  (every module)
    # The obligation form is recognised by the target naming a row in obligations.tsv.
    case "$WAIVE_STAGE" in
      marketplace|marketplace/?*)
        MKT_NAME="${WAIVE_STAGE#marketplace}"; MKT_NAME="${MKT_NAME#/}"
        register_set_line "Waived marketplace${MKT_NAME:+ $MKT_NAME}" "$WAIVER_REASON" \
          || { echo "Could not write to $REGISTER" >&2; exit 1; }
        build_log_append "MARKETPLACE-WAIVED ${MKT_NAME:-all} reason: $WAIVER_REASON"
        echo "Recorded in $REGISTER:  Waived marketplace${MKT_NAME:+ $MKT_NAME}: $WAIVER_REASON"
        echo "That confirmed Buy now reports WAIVED in the Marketplace install check instead of"
        echo "FAIL/PENDING. It does NOT report installed — the register says who decided that."
        exit 0 ;;
      artifact/?*)
        # `Waived artifact <id>: <reason>` — read by bin/lib/artifact-check.sh and by the Stage 2-4
        # content checks (artifact_waived). Written here so the FAIL lines can name a command.
        ART_ID="${WAIVE_STAGE#artifact/}"
        register_set_line "Waived artifact $ART_ID" "$WAIVER_REASON" \
          || { echo "Could not write to $REGISTER" >&2; exit 1; }
        build_log_append "ARTIFACT-WAIVED $ART_ID reason: $WAIVER_REASON"
        echo "Recorded in $REGISTER:  Waived artifact $ART_ID: $WAIVER_REASON"
        exit 0 ;;
      source/?*)
        SRC_REL="${WAIVE_STAGE#source/}"
        register_set_line "Waived source $SRC_REL" "$WAIVER_REASON" \
          || { echo "Could not write to $REGISTER" >&2; exit 1; }
        build_log_append "SOURCE-WAIVED $SRC_REL reason: $WAIVER_REASON"
        echo "Recorded in $REGISTER:  Waived source $SRC_REL: $WAIVER_REASON"
        echo "That file now reports WAIVED in the source ledger (bin/source-ledger.sh) instead of"
        echo "PENDING. It does NOT report EXTRACTED — a waived file is one nobody read, and the"
        echo "register says who decided that. Match is by relative path or basename, case-insensitive,"
        echo "and a glob is accepted — '*' matches across '/', so dir/* and dir/** cover the same files."
        exit 0 ;;
    esac
    OB_TSV="$TOOLKIT_DIR/bin/lib/obligations.tsv"
    WAIVE_OB="${WAIVE_STAGE%%/*}"
    if [ -f "$OB_TSV" ] && awk -F'\t' -v w="$(printf '%s' "$WAIVE_OB" | tr '[:upper:]' '[:lower:]')" \
         '!/^#/ && $1==w && $1!="obligation" {found=1} END{exit !found}' "$OB_TSV"; then
      register_set_line "Waived obligation $WAIVE_STAGE" "$WAIVER_REASON" \
        || { echo "Could not write to $REGISTER" >&2; exit 1; }
      build_log_append "OBLIGATION-WAIVED $WAIVE_STAGE reason: $WAIVER_REASON"
      echo "Recorded in $REGISTER:  Waived obligation $WAIVE_STAGE: $WAIVER_REASON"
      echo "That pass now reports WAIVED with its reason instead of PENDING. It does NOT report"
      echo "PASS — a waived pass is one nobody performed, and the register says who decided that."
      exit 0
    fi
    WAIVE_STAGE="$(printf '%s' "$WAIVE_STAGE" | tr '[:lower:]' '[:upper:]')"
    # One line per stage, so a second --waive cannot relabel the first stage's reason. Repeating
    # --waive for the same stage overwrites that stage's line and nothing else.
    register_set_line "Waived stage $WAIVE_STAGE" "$WAIVER_REASON" \
      || { echo "Could not write to $REGISTER" >&2; exit 1; }
    build_log_append "STAGE-WAIVED $WAIVE_STAGE reason: $WAIVER_REASON"
    echo "Recorded in $REGISTER:  Waived stage $WAIVE_STAGE: $WAIVER_REASON"
  fi
  echo "A waiver excuses an empty stage and an unsigned ✋ decision. It does NOT hide artifacts"
  echo "that exist and are inconsistent — those keep failing, which is the point."
  exit 0
fi

# Rewrite the "Toolkit commit:" line in the RESOLVED register — not "$PROJECT_DIR/PROJECT.md".
# On a project whose live register is nested, the root stub is exactly the file nobody reads.
# Line-oriented rather than a s/[a-f0-9]+/ substitution, because a freshly scaffolded register
# holds prose there ("(set at session start — see CLAUDE.local.md)"), which no sha pattern matches.
register_stamp_commit() {
  local ref="$1" tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/reg.XXXXXX")" || return 1
  awk -v ref="$ref" '
    !done && /Toolkit commit:/ {
      if (match($0, /Toolkit commit:[ \t]*[0-9a-f]+/)) sub(/Toolkit commit:[ \t]*[0-9a-f]+/, "Toolkit commit: " ref)
      else sub(/Toolkit commit:.*$/, "Toolkit commit: " ref)
      done = 1
    }
    { print }
    END { exit !done }
  ' "$REGISTER" > "$tmp" || { rm -f "$tmp"; return 1; }
  cat "$tmp" > "$REGISTER" && rm -f "$tmp"
}

# ── --ack-protocol: the one-command upgrade path ─────────────────────────────
# Replaces the four-step session-start ritual (pull, read sha, edit PROJECT.md, say so in chat)
# with a single command that shows what moved, offers the diff, and records the answer.
#
# This deliberately makes rubber-stamping EASIER, which is the maintainer's stated fear. The
# trade is legibility rather than impossibility: the log line carries the file list AND the
# changed-line count, so a later reader can tell "1 file changed, 1 insertion" from "22 files
# changed, 636 insertions" acked eleven seconds after the previous line. Today the only artifact
# is a bare sha, and that distinction cannot be made at all.
if [ "$ACK_PROTOCOL" = "1" ]; then
  if [ -z "$REGISTER" ] || [ ! -f "$REGISTER" ]; then
    echo "No decision register (PROJECT.md) found under $PROJECT_DIR — nothing to acknowledge in." >&2
    exit 1
  fi
  if [ "$SYNC_STATUS" = "PASS" ]; then
    echo "Nothing to acknowledge — $REGISTER is already current at $TOOLKIT_REF."
    exit 0
  fi
  if [ "$TOOLKIT_REF" = "unknown" ]; then
    echo "Cannot acknowledge: the toolkit clone at $TOOLKIT_DIR has no resolvable commit." >&2
    exit 1
  fi
  # Non-interactive: the ack still needs a HUMAN, but it no longer needs a TERMINAL.
  #
  # The original rule refused any ack without a TTY, because an ack asserts that a human read
  # the diff and an unattended auto-yes would write a record of a read that never happened —
  # poisoning the one signal that tells reads from rubber-stamps. That reasoning is intact and
  # this code still enforces it. What it got wrong was equating "a human" with "a human at a
  # terminal". The people this now runs in front of — TAMs in an enablement session, consultants
  # in a workshop — are humans who will never open a shell, and refusing them left the notice
  # repeating forever with no reachable answer, which is its own kind of rubber-stamp.
  #
  # So there are two honest ways to ack, and the log records WHICH:
  #   at a terminal   — the human ran this, saw the diffstat, optionally paged the full diff
  #   approved in chat — the agent ran --ack-protocol --verbose, summarised what changed in
  #                      plain language, ASKED, and the human said yes
  # Both are real reads. Neither is an agent deciding alone: --approved-in-chat is a claim the
  # agent makes on the record, in a countable log line, and an agent that sets it without having
  # asked has falsified an audit trail rather than skipped a step. That is the same trust model
  # every other write in this toolkit already runs on.
  #
  # There is still no env-var auto-yes, and --approved-in-chat is deliberately not implied by
  # anything: it must be typed, once, per ack, after the question was actually put.
  if [ ! -t 0 ] && [ "$APPROVED_IN_CHAT" != "1" ]; then
    if [ "$PROTOCOL_VERBOSE" = "1" ] && [ -n "${RECORDED:-}" ] \
       && git -C "$TOOLKIT_DIR" cat-file -e "${RECORDED}^{commit}" 2>/dev/null; then
      # The agent asked to SEE it. Show it, record nothing, and say what to do next.
      echo "What changed in the shared toolkit since this project last checked:"
      echo ""
      # shellcheck disable=SC2086 — PROTOCOL_PATHS is a deliberate multi-pathspec list.
      git -C "$TOOLKIT_DIR" --no-pager diff --stat "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS
      echo ""
      # shellcheck disable=SC2086
      git -C "$TOOLKIT_DIR" --no-pager log --oneline "$RECORDED..$TOOLKIT_REF" -- $PROTOCOL_PATHS
      echo ""
      echo "NOTHING HAS BEEN RECORDED. This was a read-only preview."
      echo "Agent: summarise the above for the user in plain language — what changed and what it"
      echo "means for what they are building — then ask whether to take the update. Only if they"
      echo "say yes, re-run:  $0 $PROJECT_DIR --ack-protocol --approved-in-chat"
      exit 0
    fi
    echo "Refusing to record this without a human having been asked." >&2
    echo "An ack asserts a person was told what changed; nothing here can make that true." >&2
    echo "  A) Agent: preview it, ask the user, then record their answer:" >&2
    echo "       $0 $PROJECT_DIR --ack-protocol --verbose            (shows it, records nothing)" >&2
    echo "       $0 $PROJECT_DIR --ack-protocol --approved-in-chat   (after they say yes)" >&2
    echo "  B) Human at a terminal: $0 $PROJECT_DIR --ack-protocol" >&2
    echo "  C) Proceed anyway:  $0 --force-stale $PROJECT_DIR ${REQUESTED_STAGE:-<stage>}" >&2
    echo "     — that works, and records a PROTOCOL-BYPASS line in docs/BUILD-LOG.md." >&2
    if [ "$STRICT_PROTOCOL" != "1" ]; then
      echo "     Note: without --strict-protocol nothing is blocked anyway — this run can" >&2
      echo "     simply proceed, and the notice repeats until someone answers it." >&2
    fi
    exit 1
  fi
  echo ""
  if [ -n "${RECORDED:-}" ] && git -C "$TOOLKIT_DIR" cat-file -e "${RECORDED}^{commit}" 2>/dev/null; then
    echo "Changed protocol files since $RECORDED:"
    # --no-pager on the SUMMARY specifically. This branch only runs with a TTY, so git would
    # otherwise open a pager over the diffstat and hide the prompt printed immediately below it
    # — the command appears to hang. The full diff below keeps its pager on purpose: that one is
    # meant to be read, and paging a 600-line skill diff is the point.
    # shellcheck disable=SC2086 — PROTOCOL_PATHS is a deliberate multi-pathspec list.
    git -C "$TOOLKIT_DIR" --no-pager diff --stat "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS
    echo ""
    if [ "$APPROVED_IN_CHAT" = "1" ]; then reply=y; else
    printf "Print the full diff before acknowledging? [d=diff / y=ack / n=abort] "
    read -r reply
    fi
    case "$reply" in
      d|D) # shellcheck disable=SC2086
           git -C "$TOOLKIT_DIR" diff "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS
           printf "Acknowledge? [y/N] "; read -r reply ;;
    esac
    case "$reply" in y|Y) ;; *) echo "Aborted — Toolkit commit line unchanged."; exit 1 ;; esac
    # shellcheck disable=SC2086
    ACK_STAT="$(git -C "$TOOLKIT_DIR" diff --shortstat "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS | sed 's/^ *//')"
    # shellcheck disable=SC2086
    ACK_FILES="$(git -C "$TOOLKIT_DIR" diff --name-only "$RECORDED" "$TOOLKIT_REF" -- $PROTOCOL_PATHS | tr '\n' ' ')"
    ACK_FROM="$RECORDED"
  else
    # No usable prior ack (a fresh scaffold, or a sha this clone has never seen). There is no
    # diff to show, so there is nothing to pretend was read — stamp it and say so in the log.
    echo "$REGISTER records no toolkit commit this clone can diff from."
    if [ "$APPROVED_IN_CHAT" = "1" ]; then reply=y; else
    printf "Record the current protocol commit %s as this project's baseline? [y/N] " "$TOOLKIT_REF"
    read -r reply
    fi
    case "$reply" in y|Y) ;; *) echo "Aborted — Toolkit commit line unchanged."; exit 1 ;; esac
    ACK_STAT="no prior ack to diff from — recorded as a baseline"
    ACK_FILES="(baseline)"
    ACK_FROM="${RECORDED:-none}"
  fi
  if register_stamp_commit "$TOOLKIT_REF"; then
    ACK_HOW="read at a terminal"
  [ "$APPROVED_IN_CHAT" = "1" ] && ACK_HOW="approved in chat after the agent summarised it"
  build_log_append "PROTOCOL-ACK $ACK_FROM -> $TOOLKIT_REF [$ACK_HOW] ($ACK_STAT) files: $ACK_FILES"
    echo "Update taken — $REGISTER now records $TOOLKIT_REF, logged in $BUILD_LOG ($ACK_HOW)."
    exit 0
  fi
  echo "Could not find a 'Toolkit commit:' line in $REGISTER — add one reading:" >&2
  echo "  Toolkit commit: $TOOLKIT_REF" >&2
  exit 1
fi

# ── --force-stale / MXTK_ACK_STALE=1: an escape hatch with a cost ────────────
# RE-SCOPED once staleness stopped blocking: this now applies only under --strict-protocol,
# because that is the only mode left in which anything needs forcing. It is kept rather than
# dropped precisely because strict mode reintroduces the hazard that justified it — a bypass
# that is impossible gets worked around invisibly. The precedent is in this very repo: a
# false-positive {{DOUBLE_BRACE}} check had no hatch, so the "refuse to proceed" sentence was
# DELETED from all five agent templates to make the gate pass. A false positive destroyed a real
# safety net. A logged bypass keeps the workaround honest and countable instead: if
# PROTOCOL-BYPASS starts appearing weekly, that is data saying strict mode is miscalibrated.
if [ "$SYNC_BLOCKING" = "1" ] && [ "$FORCE_STALE" = "1" ]; then
  build_log_append "PROTOCOL-BYPASS gate=${REQUESTED_STAGE:-all} ack=${RECORDED:-none} ref=$TOOLKIT_REF note: $SYNC_NOTE"
  echo "Sync: BYPASSED via --force-stale/MXTK_ACK_STALE — recorded in $BUILD_LOG"
  SYNC_STATUS="BYPASSED"
  SYNC_BLOCKING=0
fi

# BRD drift-sync check: when a Stage-3+ decision changes something a BRD/wireframe already
# asserts, the confirming agent appends a marker to that decision's Notes cell in PROJECT.md —
# "[sync: <files> UNSYNCED]" — which ba-agent flips to "[sync: <files> synced <date>]" once the
# BRD/wireframe is actually re-synced. No gate passes while any marker is still UNSYNCED: a
# downstream agent (mdl-agent, gate-agent, a module brief) reading that BRD would otherwise
# inherit a stale assertion. See conversion-runbook.md "Requirements drift-sync" + the detection
# mechanics in iterative-build-loop.md. Projects that never adopt the convention have no markers
# → PASS, so this is inert for them.
#
# Two ways this gate used to be inert, both closed here (bug02):
#   1. It read "$PROJECT_DIR/PROJECT.md". On a project whose live register is nested, the
#      UNSYNCED markers live in a file the gate never opened. Measured: the unpatched script
#      exits 0 on `<such a project> 4` over a live "[sync: … UNSYNCED]" row.
#   2. DRIFT_STATUS initialised to PASS and the whole block was guarded by `[ -f … ]`, so a
#      MISSING register produced a green "no unsynced markers" verdict — inert by absence,
#      and stated as a positive finding. Absence of the register is now a FAIL: the gate could
#      not be evaluated, and "could not evaluate" is not "passed". (No real project on this
#      machine lacks a register, and SYNC already FAILs in that case, so this blocks nothing
#      that was not already blocked.)
UNSYNCED_ROWS=""
if [ "$REG_AMBIGUOUS" = "1" ]; then
  # Two registers exist and neither was named. "Cannot evaluate" is not "FAIL": a FAIL here would
  # block every gate over a condition that is one wiring row away, which is the behaviour this
  # wave removed everywhere else. MANUAL keeps it visibly not-a-pass without stopping anyone.
  DRIFT_STATUS="MANUAL"
  DRIFT_NOTE="cannot evaluate: $REG_COUNT differing decision registers exist and none is named — see the ⚠ notice above"
elif [ -z "$REGISTER" ] || [ ! -f "$REGISTER" ]; then
  # WAS FAIL until 2026-08-20, and FAIL here BLOCKS every `--stage N` query (see the "Gate
  # BLOCKED by unsynced BRD drift" bail-out below). So a project with no PROJECT.md could not ask
  # about any stage at all — including Stage P, whose entire job is to produce the PROJECT.md
  # being demanded. The gate held the door shut against the key.
  #
  # The branch immediately above states the rule this violated: "'cannot evaluate' is not 'FAIL':
  # a FAIL here would block every gate over a condition that is one wiring row away." A missing
  # register is exactly that, and the justification for treating it differently — "no real project
  # on this machine lacks a register" — described the author's machine, not a customer's first
  # hour. Reported from a customer round where several people never got a project scaffolded.
  DRIFT_STATUS="MANUAL"
  DRIFT_NOTE="no decision register (PROJECT.md) found under $PROJECT_DIR — nothing to read, which is not the same as nothing to report. Scaffold one with bin/init-project.sh $PROJECT_DIR"
else
  DRIFT_STATUS="PASS"
  DRIFT_NOTE="no unsynced BRD-drift markers in $REGISTER"
  UNSYNCED_ROWS="$(grep -nE '\[sync:[^]]*UNSYNCED' "$REGISTER" 2>/dev/null || true)"
  if [ -n "$UNSYNCED_ROWS" ]; then
    DRIFT_STATUS="FAIL"
    DRIFT_COUNT="$(printf '%s\n' "$UNSYNCED_ROWS" | grep -c . | tr -d ' ')"
    DRIFT_NOTE="$DRIFT_COUNT decision(s) touch a BRD/wireframe not yet re-synced (see '[sync: … UNSYNCED]' in $REGISTER) — ba-agent must update the BRD/wireframe, then flip the marker to 'synced <date>', before this gate passes"
  fi
fi

# Change log — feedback the user gave mid-project, captured in PROJECT.md "## Change log" BEFORE
# any edit (skills/change-intake.md; template + parser: bin/lib/change-log.sh). This counts the
# rows that still owe something: open / refined / agreed (not yet applied), and applied or
# proven with an empty Closed-by. It reads the same $REGISTER the drift check above reads, so a
# nested register is graded where it lives (bug02).
#
# WARN-ONLY, never blocking, never a FAIL. Why (2026-10-13): across 12 real mid-build changes,
# 12 went straight into MDL and 0 reached a BRD, plan or wireframe — the drift marker was
# never written once, and a gate cannot see a marker nobody wrote. A change log makes the ask
# countable; whether its counts are right on real projects is not yet known, and a blocking
# guard built on an unproven count is how this repo has shipped false FAILs before.
# change-intake.md names the condition under which this becomes blocking.
CR_STATUS="PASS"; CR_NOTE=""; CR_ROWS=""
if [ "$REG_AMBIGUOUS" = "1" ] || [ -z "$REGISTER" ] || [ ! -f "$REGISTER" ]; then
  CR_STATUS="MANUAL"
  CR_NOTE="no single decision register to read (see the Drift line)"
elif [ ! -r "$TOOLKIT_DIR/bin/lib/change-log.sh" ]; then
  CR_STATUS="MANUAL"
  CR_NOTE="bin/lib/change-log.sh missing from $TOOLKIT_DIR — cannot evaluate, which is not a pass"
else
  # shellcheck source=lib/change-log.sh
  . "$TOOLKIT_DIR/bin/lib/change-log.sh"
  if ! mxtk_change_log_has_section "$REGISTER"; then
    CR_STATUS="WARN"
    CR_NOTE="no '## Change log' section in $(basename "$REGISTER") — run bin/sync-project.sh to add it; until then mid-build feedback has nowhere to be logged (skills/change-intake.md)"
  else
    _cr_scan="$(mxtk_change_log_scan "$REGISTER")"
    IFS=$'\t' read -r _ _cr_total _cr_open _cr_ref _cr_agr _cr_noev _cr_unk <<< "$(printf '%s\n' "$_cr_scan" | head -n 1)"
    CR_ROWS="$(printf '%s\n' "$_cr_scan" | sed -n '2,$p')"
    _cr_total=${_cr_total:-0}; _cr_open=${_cr_open:-0}; _cr_ref=${_cr_ref:-0}
    _cr_agr=${_cr_agr:-0}; _cr_noev=${_cr_noev:-0}; _cr_unk=${_cr_unk:-0}
    _cr_pending=$((_cr_open + _cr_ref + _cr_agr))
    if [ "$_cr_total" -eq 0 ]; then
      CR_NOTE="0 change requests logged (a change made with no row is invisible here — log every ask first, skills/change-intake.md)"
    elif [ "$_cr_pending" -eq 0 ] && [ "$_cr_noev" -eq 0 ] && [ "$_cr_unk" -eq 0 ]; then
      CR_NOTE="$_cr_total change request(s); every one applied with evidence, proven, or rejected"
    else
      CR_STATUS="WARN"
      CR_NOTE="$_cr_pending of $_cr_total change request(s) not yet applied (open $_cr_open, refined $_cr_ref, agreed $_cr_agr)"
      [ "$_cr_noev" -gt 0 ] && CR_NOTE="$CR_NOTE; $_cr_noev applied/proven with no Closed-by"
      [ "$_cr_unk" -gt 0 ] && CR_NOTE="$CR_NOTE; $_cr_unk with an unrecognised status"
      CR_NOTE="$CR_NOTE — warn-only (skills/change-intake.md)"
    fi
  fi
fi
# Unlogged asks (#767): exec scripts run since Stage 5 started that carry no `cr:` tag and that the
# build plan does not name — the asks that went straight into MDL, which the counts above cannot
# see (0 rows reads PASS). A separate warn line under "Change log:", never a verdict change.
CR_UNLOGGED=""
if command -v mxtk_unlogged_execs >/dev/null 2>&1; then
  _cr_plan="$(resolve_artifact "architecture/build-plan.md" || true)"
  [ -n "$_cr_plan" ] && CR_UNLOGGED="$(mxtk_unlogged_execs "$BUILD_LOG" "$_cr_plan")"
fi
# ---------------------------------------------------------------------------
# Read for this gate — the runbook lines this stage actually needs.
#
# WHY (2026-09-09, a Markdown+HTML requirements project). skills/conversion-runbook.md is
# ~11,700 words and every project's CLAUDE.local.md says "read it FIRST — every session", so
# every session read all of it — measured cause three of that project's slow Stages 1–4. What a
# stage session needs is §1b (the Live Checklist Protocol, which applies to every stage) plus
# its own stage's section under §2; the rest is other stages' business until a question sends
# the reader there. So a stage-specific run names those two spans by line number, derived by
# grepping the runbook's actual headings ("### Stage N — …", "## 1b. …") on every run — never
# a hard-coded number, which would be wrong after the next edit. The runbook's own "how to
# read this" paragraph states the same rule; this line is what makes it actionable.
# The span logic lives in lib/runbook-span.sh, shared with bin/runbook-slice.sh (which prints
# these same lines for a helper that never runs a gate) and with the per-role word count in
# lib/skill-routing.sh.
. "$TOOLKIT_DIR/bin/lib/runbook-span.sh"
if [ -n "$REQUESTED_STAGE" ]; then
  RB_FILE="$TOOLKIT_DIR/skills/conversion-runbook.md"
  case "$REQUESTED_STAGE" in
    build-ready) RB_STAGE="5" ;;   # build-ready is Stage 5's readiness check; it reads Stage 5's section
    *)           RB_STAGE="$(printf '%s' "$REQUESTED_STAGE" | tr '[:lower:]' '[:upper:]')" ;;
  esac
  if [ -f "$RB_FILE" ]; then
    # Keyed on the " — " every stage heading carries: "### Stage 0 runs in every entry mode"
    # (under Entry Modes) also starts with "### Stage 0", and matched first without it.
    RB_HEAD="$(grep -m1 "^### Stage $RB_STAGE — " "$RB_FILE" | sed 's/^### //; s/[[:space:]]*$//')"
    RB_SPAN="$(runbook_stage_span "$RB_FILE" "$RB_STAGE")"
    RB_1B="$(runbook_1b_span "$RB_FILE")"
    if [ -n "$RB_HEAD" ] && [ -n "$RB_SPAN" ] && [ -n "$RB_1B" ]; then
      printf 'Read for this gate: skills/conversion-runbook.md §"%s" (lines %s) + §1b Live Checklist (lines %s) — not the whole file\n' \
        "$RB_HEAD" "$RB_SPAN" "$RB_1B"
    else
      echo "Read for this gate: skills/conversion-runbook.md — could not locate '### Stage $RB_STAGE — ' or '## 1b.' by heading; read §1b and your stage's §2 section"
    fi
  fi
fi

# ---------------------------------------------------------------------------
# Baseline pack advisory — how much reading this stage's baseline tier actually costs, so a
# session (or a human reviewing one) can see the number instead of discovering it by how slow
# the stage felt. ADVISORY ONLY: this never touches a verdict or the exit code — see
# routing_baseline_pack's header in bin/lib/skill-routing.sh, which bin/render-routing.sh
# --check also calls so the two report the same number from one place.
if [ -n "$REQUESTED_STAGE" ]; then
  if [ -r "$TOOLKIT_DIR/bin/lib/skill-routing.sh" ]; then
    # shellcheck source=lib/skill-routing.sh
    . "$TOOLKIT_DIR/bin/lib/skill-routing.sh"
    _ADV_PACK="$(routing_baseline_pack "$RB_STAGE" "$TOOLKIT_DIR" 2>/dev/null || true)"
    if [ -n "$_ADV_PACK" ]; then
      IFS=$'\t' read -r _ADV_WORDS _ADV_FILES _ADV_PATHS _ADV_MODE <<< "$_ADV_PACK"
      if [ "$_ADV_MODE" = "full" ]; then
        # $RB_STAGE didn't match a known runbook stage token (P, 0-7) — routing_baseline_pack
        # fell back to the full baseline pack rather than silently reporting just the
        # every-stage rows as if they were the whole pack for a stage nobody recognised.
        printf 'ADVISORY baseline pack: stage unknown — full pack: %s words across %s files (budget %s)\n' \
          "$_ADV_WORDS" "$_ADV_FILES" "${BASELINE_BUDGET:-80000}"
      else
        printf 'ADVISORY baseline pack for stage %s: %s words across %s files (budget %s)\n' \
          "$RB_STAGE" "$_ADV_WORDS" "$_ADV_FILES" "${BASELINE_BUDGET:-80000}"
      fi
    else
      echo "ADVISORY baseline pack: stage unknown, skipped"
    fi
  fi
else
  echo "ADVISORY baseline pack: stage unknown, skipped"
fi

printf "Drift (BRD sync): %s — %s\n" "$DRIFT_STATUS" "$DRIFT_NOTE"
printf "Change log: %s — %s\n" "$CR_STATUS" "$CR_NOTE"
if [ -n "$CR_ROWS" ]; then
  printf '%s\n' "$CR_ROWS" | head -n 10 | while IFS=$'\t' read -r _ _id _st _why _ask; do
    printf '  %s  %-8s %s%s\n' "$_id" "$_st" "$_why" "${_ask:+ — $_ask}"
  done
  _cr_more=$(( $(printf '%s\n' "$CR_ROWS" | grep -c .) - 10 ))
  [ "$_cr_more" -gt 0 ] && echo "  … and $_cr_more more in the register"
fi
if [ -n "$CR_UNLOGGED" ]; then
  _cr_un_n="$(printf '%s\n' "$CR_UNLOGGED" | grep -c .)"
  echo "  WARN — $_cr_un_n exec script(s) since Stage 5 started with no cr: tag and no build-plan row (an unlogged ask? log it in ## Change log, then exec --cr CR-NN — skills/change-intake.md) — warn-only:"
  printf '%s\n' "$CR_UNLOGGED" | head -n 10 | sed 's/^/    /'
  [ "$_cr_un_n" -gt 10 ] && echo "    … and $((_cr_un_n - 10)) more in docs/BUILD-LOG.md"
fi

# ---------------------------------------------------------------------------
# Open questions — has the project actually ASKED what it wrote down?
#
# The pipeline has always generated questions (BRD `openQuestions`, analysis/sme-questions.md)
# and never checked that any reached the user. Measured on one real project: 46 rows in
# sme-questions.md against 7 mentions of an answer, and BRD statuses like "ASSUMED drafting
# position (a), hardcode … NOT a settled product decision" — real product decisions taken
# unilaterally. Stage 2 already required BRDs to HAVE open questions; nothing required anyone
# to answer them.
#
# The user's ruling: batch per gate, raising is mandatory, assuming is permitted only AFTER
# raising. So the blocking condition is NOT "unanswered" — it is "never raised". A question
# the user saw and delegated back ("you decide") is ASSUMED-with-consent and passes.
#
# This one BLOCKS. Protocol staleness notifies because it is toolkit hygiene; unraised
# questions are the project's own state, and shipping an architecture built on decisions the
# customer never saw is the failure the whole interview protocol exists to prevent.
OQ_STATUS="PASS"
OQ_NOTE="no unraised questions"
OQ_BLOCKING=0
OQ_JSON=""
OQ_SCRIPT="$TOOLKIT_DIR/bin/open-questions.sh"
if [ ! -x "$OQ_SCRIPT" ]; then
  OQ_STATUS="MANUAL"
  OQ_NOTE="bin/open-questions.sh not found or not executable at $OQ_SCRIPT — cannot evaluate, which is not a pass"
elif ! command -v jq >/dev/null 2>&1; then
  OQ_STATUS="MANUAL"
  OQ_NOTE="jq not installed — the open-questions collector cannot run; cannot evaluate, which is not a pass"
else
  OQ_JSON="$("$OQ_SCRIPT" "$PROJECT_DIR" --json 2>/dev/null || true)"
  if [ -z "$OQ_JSON" ]; then
    OQ_STATUS="MANUAL"
    OQ_NOTE="open-questions collector produced no output — cannot evaluate, which is not a pass"
  elif [ "$(printf '%s' "$OQ_JSON" | mxtk_jq -r '.examined.nothingExamined')" = "true" ]; then
    # Zero questions because zero sources. Never render as clean.
    OQ_STATUS="MANUAL"
    OQ_NOTE="NOTHING EXAMINED — no *.brd.json and no analysis/sme-questions.md exist; zero questions found because zero sources were read"
  else
    OQ_BLOCKING="$(printf '%s' "$OQ_JSON" | mxtk_jq -r '.blocking')"
    oq_examined="$(printf '%s' "$OQ_JSON" | mxtk_jq -r '"\(.examined.brdFiles) BRD file(s), \(.examined.smeQuestionFiles) sme-questions file(s), \(.examined.duplicatesCollapsed) duplicate(s) collapsed"')"
    oq_counts="$(printf '%s' "$OQ_JSON" | mxtk_jq -r '.counts | "UNRAISED=\(.UNRAISED) RAISED=\(.RAISED) ANSWERED=\(.ANSWERED) ASSUMED=\(.ASSUMED) MOOT=\(.MOOT) UNRECOGNISED=\(.UNRECOGNISED)"')"
    if [ "${OQ_BLOCKING:-0}" -gt 0 ]; then
      OQ_STATUS="FAIL"
      OQ_NOTE="$OQ_BLOCKING question(s) never put to the user [$oq_counts; examined $oq_examined]"
    else
      OQ_NOTE="every question has been raised [$oq_counts; examined $oq_examined]"
    fi
  fi
fi
printf "Open questions (raised?): %s — %s\n" "$OQ_STATUS" "$OQ_NOTE"

# ---------------------------------------------------------------------------
# Obligations — did the passes that owe a mark actually leave one?
#
# This started as one hand-rolled block for module LOOK coverage. It generalised the moment a
# second pass needed the same treatment: the LOOK was skipped on a real end-to-end run
# (2026-08-20) and so was wiring-sweep.md, for the identical reason — no row anywhere, and an
# absent row renders green. The declarative form lives in bin/lib/obligations.tsv; read its
# header for why, and bin/lib/install-manifest.sh's for the pattern it copies.
#
# INFORMATIONAL here, not blocking: the verify loop is optional on small projects, a module can
# legitimately have no pages (an integration module), and a project that joined at Stage 5 owes
# nothing below its adoption point. What must not happen is silence. Stage 6 still blocks.
# Rows for stages after the requested one are not evaluated (#583); see the two libs.
case "$REQUESTED_STAGE" in P|p|[0-7]) export MXTK_ROWS_UPTO="$REQUESTED_STAGE" ;; *) unset MXTK_ROWS_UPTO ;; esac
if [ -r "$TOOLKIT_DIR/bin/lib/obligation-check.sh" ]; then
  # shellcheck source=lib/obligation-check.sh
  . "$TOOLKIT_DIR/bin/lib/obligation-check.sh"
  mxtk_obligations_report "$PROJECT_DIR" "$REGISTER"
  # The reverse check is a toolkit-authoring message ("add a row to obligations.tsv") that a
  # consumer project cannot act on (#623). It runs in render-routing.sh --check (CI), and here
  # only when gate-check targets the toolkit itself (the skill-routing row's rule) or
  # MXTK_AUTHORING=1.
  if [ "${MXTK_AUTHORING:-}" = 1 ] || \
     [ "$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P)" = "$(cd "$TOOLKIT_DIR" 2>/dev/null && pwd -P)" ]; then
    mxtk_obligations_reverse_check
  fi
else
  # Same discipline the table itself enforces: the checker failing is not the project passing.
  printf 'Obligations: FAULT — bin/lib/obligation-check.sh missing from %s; no pass was checked\n' "$TOOLKIT_DIR"
fi

# ---------------------------------------------------------------------------
# Marketplace installs — is every confirmed fit-gap "Buy" in the model?
#
# architecture-blueprint.md Step 4 decides Buy; brd-to-build-plan.md Step 0 installs it. Both
# were prose, and confirmed Buys too often never got installed. bin/lib/marketplace-check.sh
# compares the two. Informational on its own line here, never a stage verdict (Stage 5 is not
# changed by it). Its FAIL (Buy confirmed, model present, SHOW MODULES read, package absent)
# blocks `gate-check <p> build-ready` (check_build_ready) and project-bin/exec.sh's domain-model
# scripts — before the build, where brd-to-build-plan.md Step 0 installs it.
# Owed from Stage 5, so a stage query below 5 does not evaluate it (#583: it may run mxcli).
MXTK_MKT_STATUS=""; MXTK_MKT_NOTE=""
case "${MXTK_ROWS_UPTO:-}" in P|p|0|1|2|3|4) ;; *)
  if [ -r "$TOOLKIT_DIR/bin/lib/marketplace-check.sh" ]; then
    # shellcheck source=lib/marketplace-check.sh
    . "$TOOLKIT_DIR/bin/lib/marketplace-check.sh"
    mxtk_mkt_report "$PROJECT_DIR" "${REGISTER:-$PROJECT_DIR/PROJECT.md}" "$(resolve_artifact_nonempty "architecture/fit-gap.md")"
  else
    printf 'Marketplace installs: NOT CHECKED — bin/lib/marketplace-check.sh missing from %s\n' "$TOOLKIT_DIR"
  fi ;;
esac

# ---------------------------------------------------------------------------
# Artifacts — did the stages that promise a file actually leave one?
#
# The obligation check above is the mirror rule for PASSES; this is the same mirror for
# per-stage ARTIFACTS, and it exists because the pattern recurred one layer up: consumers were
# shipped with no producer anywhere (the coverage ledger had eleven executable readers and no
# spine producer; page-scope.json had two readers and a documented phantom; check_stage_6
# demanded a report nothing generated). Each was found by a human reading a failed project.
# The declarative form lives in bin/lib/artifact-manifest.tsv; read its header for why, and
# every row's consumers column for who is left waiting when it reports PENDING.
#
# INFORMATIONAL here, not blocking, same stance as the obligations block: Decision 1 of
# process/improvement-plan-e2e-reporting.md stands (nothing blocks), adoption/waivers/entry
# mode excuse what the register says they excuse, and stages the register shows not begun
# report quietly. What must not happen is silence.
if [ -r "$TOOLKIT_DIR/bin/lib/artifact-check.sh" ]; then
  # shellcheck source=lib/artifact-check.sh
  . "$TOOLKIT_DIR/bin/lib/artifact-check.sh"
  mxtk_artifacts_report "$PROJECT_DIR" "$REGISTER"
else
  # Same discipline again: the checker failing is not the project passing.
  printf 'Artifacts: FAULT — bin/lib/artifact-check.sh missing from %s; no artifact was checked\n' "$TOOLKIT_DIR"
fi

# ---------------------------------------------------------------------------
# Interaction model — the Stage-3 facts over design/interaction-model.md (#291).
#
# The artifact check above only notices the file is absent. Once it exists, three facts are
# read from it: every BRD role has a home row, every BRD approval/user-task use case has an
# inbox row (or a stated reason), every wireframe carries its `Page parameter:` line. Each
# finding prints here; check_stage_3() turns any un-waived one into a Stage-3 FAIL. Judgement
# (is that the right home?) stays in skills/interaction-model.md. Waivers and adoption: see the
# header of bin/lib/interaction-model-check.sh.
MXTK_IM_STATUS=""; MXTK_IM_NOTE=""
if [ -r "$TOOLKIT_DIR/bin/lib/interaction-model-check.sh" ] && [ -r "$TOOLKIT_DIR/bin/lib/artifact-check.sh" ]; then
  # shellcheck source=lib/interaction-model-check.sh
  . "$TOOLKIT_DIR/bin/lib/interaction-model-check.sh"
  mxtk_interaction_model_check "$PROJECT_DIR" "$REGISTER" "$ANALYSIS_BASE"
else
  MXTK_IM_STATUS="MANUAL"
  MXTK_IM_NOTE="bin/lib/interaction-model-check.sh missing from $TOOLKIT_DIR — cannot evaluate, which is not a pass"
  printf 'Interaction model (stage 3 facts): MANUAL — %s\n' "$MXTK_IM_NOTE"
fi

# ---------------------------------------------------------------------------
# Demo coverage — does every role see items on its pages on a fresh demo start? (#954)
#
# Report only, never a verdict: printed for stages 6 and 7, read from the report
# tests/e2e/demo-coverage.js writes (docs/progress/demo-coverage.txt). Owner decision 2026-12-16:
# MANUAL first — no synced project gets a new FAIL — until two upstream field projects have run it.
# Producer: tests/e2e/demo-coverage.js, run by the tester on a fresh demo start (skills/fixture-seeding.md
# "Done when"); absent, the line says so out loud instead of passing by silence.
case "$REQUESTED_STAGE" in
  6|7)
    _dc="$PROJECT_DIR/docs/progress/demo-coverage.txt"
    if [ ! -s "$_dc" ]; then
      printf 'Demo coverage (stage 6, MANUAL): not run — no docs/progress/demo-coverage.txt; run tests/e2e/demo-coverage.js on a fresh demo start (skills/fixture-seeding.md)\n'
    else
      _dc_head="$(head -1 "$_dc" | tr -d '\r' | sed 's/^demo-coverage: //')"
      _dc_res="$(grep -m1 '^RESULT: ' "$_dc" | tr -d '\r' | sed 's/^RESULT: //')"
      _dc_first="$(grep -m1 -E '^(empty|NOT DONE): ' "$_dc" | tr -d '\r')"
      case "$_dc_res" in
        PASS*) printf 'Demo coverage (stage 6, MANUAL): PASS — %s\n' "$_dc_head" ;;
        FAIL*) printf 'Demo coverage (stage 6, MANUAL): FAIL — %s; first: %s (docs/progress/demo-coverage.txt)\n' "$_dc_head" "${_dc_first:-see the report}" ;;
        *)     printf 'Demo coverage (stage 6, MANUAL): unreadable — docs/progress/demo-coverage.txt has no RESULT line; re-run tests/e2e/demo-coverage.js\n' ;;
      esac
    fi
    ;;
esac

# ---------------------------------------------------------------------------
# Source sufficiency — was the source actually characterised, or did Stage 0
# pass on nobody having looked?
#
# bin/source-sufficiency.sh exists to force exactly this: open every source file, rate each
# dimension, band the verdict. Before this check, nothing ever confirmed it ran — Stage 0 passed
# on a triage.md sign-off alone, the same "instrument built, never wired to a gate" gap Open
# Questions used to have.
#
# A thin source is not a failure — the instrument's own design note says so: exit 0 for a thin
# source, the verdict is information, not a refusal. Only "nobody ran it" (no rubric, or pass
# 1/pass 2 left incomplete) fails here.
#
# BLOCKS Stage 0 only (enforced below, where the requested stage is known) — this is the
# project's own state, not toolkit hygiene, same reasoning as Open Questions.
SUFF_STATUS="PASS"
SUFF_NOTE="source sufficiency assessed"
SUFF_SCRIPT="$TOOLKIT_DIR/bin/source-sufficiency.sh"
if [ ! -x "$SUFF_SCRIPT" ]; then
  SUFF_STATUS="MANUAL"
  SUFF_NOTE="bin/source-sufficiency.sh not found or not executable at $SUFF_SCRIPT — cannot evaluate, which is not a pass"
elif ! command -v jq >/dev/null 2>&1; then
  SUFF_STATUS="MANUAL"
  SUFF_NOTE="jq not installed — cannot read the source-sufficiency report; cannot evaluate, which is not a pass"
else
  SUFF_OUT="$("$SUFF_SCRIPT" report "$PROJECT_DIR" --json --quiet 2>&1)"; SUFF_RC=$?
  case "$SUFF_RC" in
    0)
      suff_band="$(printf '%s' "$SUFF_OUT" | mxtk_jq -r '.band // "unknown"' 2>/dev/null || echo unknown)"
      suff_pct="$(printf '%s' "$SUFF_OUT" | mxtk_jq -r '.pct // "?"' 2>/dev/null || echo '?')"
      SUFF_NOTE="assessed: band=$suff_band pct=$suff_pct — a thin verdict is information, not a refusal"
      ;;
    3)
      SUFF_STATUS="FAIL"
      # No rubric at all is not started, not wrong (#635): PENDING. A rubric with pass 1/pass 2
      # left incomplete stays FAIL. Stage 0 advises on either; nothing here blocks.
      [ -f "$PROJECT_DIR/analysis/source-sufficiency.json" ] || SUFF_STATUS="PENDING"
      SUFF_NOTE="source was never characterised, or the assessment is incomplete — run: $SUFF_SCRIPT init $PROJECT_DIR (then fill in pass 1/pass 2), then $SUFF_SCRIPT report $PROJECT_DIR. $(printf '%s' "$SUFF_OUT" | grep -v '^source-sufficiency: this rubric predates' | tail -3 | tr '\n' ' ')"
      ;;
    4)
      SUFF_STATUS="FAIL"
      SUFF_NOTE="source-sufficiency rubric is invalid: $(printf '%s' "$SUFF_OUT" | tail -3 | tr '\n' ' ')"
      ;;
    2)
      SUFF_STATUS="MANUAL"
      SUFF_NOTE="source-sufficiency.sh usage error — cannot evaluate, which is not a pass: $(printf '%s' "$SUFF_OUT" | tail -3 | tr '\n' ' ')"
      ;;
    *)
      SUFF_STATUS="MANUAL"
      SUFF_NOTE="source-sufficiency.sh report exited $SUFF_RC (unexpected) — cannot evaluate, which is not a pass"
      ;;
  esac
fi
printf "Source sufficiency (assessed?): %s — %s\n" "$SUFF_STATUS" "$SUFF_NOTE"

# ---------------------------------------------------------------------------
# Source ledger — was every inventoried file actually consumed, and by what?
#
# bin/source-ledger.sh reads the Stage 0 inventory (every file under the source root) and
# wants a disposition per row: an artifact that exists, is non-empty and NAMES the file; or a
# register waiver; or sensitive/superseded. It also reports drift — files on disk with no
# inventory row, the state of a project someone just dropped new sources into.
#
# WHY IT BLOCKS where source-sufficiency only advises (2026-09-02). On a VBA migration the
# intake closed "documents not yet accounted for?" with "the .pptx was already used by the
# triage pass" — a claim about another document, made without reading it, and false. Nothing
# checked it, so the only functional description of the workflow engine (25 slides, 22
# diagrams) went unread for two months of BRDs, blueprint and build plan. The check here is
# a file test, not a conversation test: does the named artifact mention the named file. That
# passes skills-over-scripts.md's bar for a blocking check (an agent cannot satisfy it by
# typing a row), which the removed Stage-1 scope gate did not.
#
# Blocks Stage 1 and Stage 2 (enforced below, where the requested stage is known); Stage 0
# only advises, because the inventory is Stage 0's output and a guard must never block the
# action that resolves it. A user who agrees to skip a file records that with
# `--waive source/<rel> --reason "..."` and the row reports WAIVED — the skip is never silent.
LEDGER_STATUS="PASS"
LEDGER_NOTE="every inventoried source file has a disposition"
LEDGER_SCRIPT="$TOOLKIT_DIR/bin/source-ledger.sh"
LEDGER_OWED=""
if [ ! -x "$LEDGER_SCRIPT" ]; then
  LEDGER_STATUS="MANUAL"
  LEDGER_NOTE="bin/source-ledger.sh not found or not executable at $LEDGER_SCRIPT — cannot evaluate, which is not a pass"
elif ! command -v jq >/dev/null 2>&1; then
  LEDGER_STATUS="MANUAL"
  LEDGER_NOTE="jq not installed — cannot read the source ledger; cannot evaluate, which is not a pass"
else
  LEDGER_OUT="$("$LEDGER_SCRIPT" check "$PROJECT_DIR" ${REGISTER:+--register "$REGISTER"} --json --quiet 2>&1)"; LEDGER_RC=$?
  case "$LEDGER_RC" in
    0)
      LEDGER_NOTE="$(printf '%s' "$LEDGER_OUT" | mxtk_jq -r '.note // "accounted for"' 2>/dev/null || echo 'accounted for')"
      LEDGER_OWED=0
      ;;
    1)
      LEDGER_STATUS="FAIL"
      # Files on disk and no inventory yet = Stage 0 not started (#635): PENDING, not FAIL. It
      # still BLOCKS Stages 1 and 2 below — PENDING there is just as unfinished.
      [ -f "$PROJECT_DIR/analysis/source-sufficiency.json" ] || LEDGER_STATUS="PENDING"
      LEDGER_NOTE="$(printf '%s' "$LEDGER_OUT" | mxtk_jq -r '.note // "source files owed"' 2>/dev/null || echo 'source files owed')"
      LEDGER_OWED="$(printf '%s' "$LEDGER_OUT" | mxtk_jq -r '(.counts.pending // 0) + (.counts.fault // 0) + (.counts.missing // 0) + (.counts.drift // 0)' 2>/dev/null || echo '?')"
      ;;
    3)
      LEDGER_STATUS="MANUAL"
      LEDGER_NOTE="$(printf '%s' "$LEDGER_OUT" | mxtk_jq -r '.note // "nothing to check"' 2>/dev/null || echo 'nothing to check')"
      ;;
    *)
      LEDGER_STATUS="MANUAL"
      LEDGER_NOTE="source-ledger.sh check exited $LEDGER_RC — cannot evaluate, which is not a pass: $(printf '%s' "$LEDGER_OUT" | tail -2 | tr '\n' ' ')"
      ;;
  esac
fi
printf "Source ledger (every file consumed?): %s — %s\n" "$LEDGER_STATUS" "$LEDGER_NOTE"

# ---------------------------------------------------------------------------
# Skill routing — do the rendered surfaces still match the table?
#
# Every routing surface (README's two tables, the runbook's baseline block, each agent
# template, the stage map above, and the block sync-project.sh writes into a project's
# CLAUDE.local.md) is rendered from bin/lib/skill-routing.tsv. Hand-editing inside the markers
# reintroduces exactly the drift the table replaced — and drift here is invisible: nothing
# fails, a skill simply stops reaching anyone.
#
# NOTIFIES, never blocks. Same class as protocol staleness: this is TOOLKIT hygiene, not the
# project's own state, and a project is not broken because a routing surface in a shared repo
# needs a re-render. (Open questions block; that is the project's own state.) Run
# `bin/render-routing.sh` to fix, then re-run this gate.
ROUTING_STATUS="PASS"
ROUTING_NOTE="rendered surfaces match bin/lib/skill-routing.tsv"
RR_SCRIPT="$TOOLKIT_DIR/bin/render-routing.sh"
# Only meaningful when gate-check is run against the TOOLKIT ITSELF. It re-renders every routing
# surface in this repo and diffs them against bin/lib/skill-routing.tsv — an authoring check, and
# a 15-second one (measured 2026-08-20, ~70% of a whole gate-check run).
#
# On a customer's project it was 15 seconds spent auditing a repo they did not write, to report
# drift they cannot fix and should never have been shown. Skip it there and say why, so the row
# still appears and nobody concludes the check was quietly dropped.
if [ "$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P)" != "$(cd "$TOOLKIT_DIR" 2>/dev/null && pwd -P)" ]; then
  # "SKIPPED", not "N/A": these statuses are interpolated straight into a CSS class name in the
  # dashboard, and `.N/A` is not one.
  ROUTING_STATUS="SKIPPED"
  ROUTING_NOTE="toolkit-authoring check — only runs when gate-check targets the toolkit repo itself"
elif [ ! -x "$RR_SCRIPT" ]; then
  ROUTING_STATUS="MANUAL"
  ROUTING_NOTE="bin/render-routing.sh not found or not executable at $RR_SCRIPT — cannot evaluate, which is not a pass"
else
  RR_OUT="$("$RR_SCRIPT" --check 2>&1)"; RR_RC=$?
  if [ "$RR_RC" -eq 2 ]; then
    ROUTING_STATUS="DRIFT"
    ROUTING_NOTE="$(printf '%s' "$RR_OUT" | grep -E '^(drifted|unwired):' | tr '\n' ' ')fix with: $RR_SCRIPT"
  elif [ "$RR_RC" -ne 0 ]; then
    ROUTING_STATUS="MANUAL"
    ROUTING_NOTE="render-routing.sh --check exited $RR_RC (structural error) — cannot evaluate, which is not a pass: $(printf '%s' "$RR_OUT" | tail -3 | tr '\n' ' ')"
  fi
fi
printf "Skill routing (surfaces vs table): %s — %s\n" "$ROUTING_STATUS" "$ROUTING_NOTE"

# ---------------------------------------------------------------------------
# Report disposition — did the newest test/review report's own findings get filed?
#
# skills/finding-disposition.md requires every report-producing run (module-review.md,
# existing-app-assurance.md, e2e-evidence-report.md) to route its findings through
# close-the-loop.md into docs/improvement-register.md before the run is called done — the same
# "a rule that is only read when someone remembers to read it changes nothing" gap
# bin/lib/obligations.tsv exists to close for the LOOK and the sweep. This is that same closing
# for report disposition specifically: project-bin/report-disposition-check.sh reads the newest
# report, greps it for the verdict vocabulary those skills already use, and checks whether the
# register picked up a matching entry the same day. It is an INSTRUMENT (skills-over-scripts.md):
# it never judges whether a finding matters, only whether the paper trail exists.
#
# BLOCKS Stages 5 and 6 only (enforced below, where the requested stage is known) — the same two
# stages finding-disposition.md and existing-app-assurance.md apply to. Exit 2 (FAULT — no report
# and no register exist at all) is NOT a block: early in a project there is genuinely nothing yet
# to have filed, same reasoning as source-sufficiency's Stage-0-only scope above.
DISP_STATUS="PASS"
DISP_NOTE="no un-filed report findings"
DISP_SCRIPT="$TOOLKIT_DIR/project-bin/report-disposition-check.sh"
if [ ! -x "$DISP_SCRIPT" ]; then
  DISP_STATUS="MANUAL"
  DISP_NOTE="project-bin/report-disposition-check.sh not found or not executable at $DISP_SCRIPT — cannot evaluate, which is not a pass"
else
  DISP_OUT="$("$DISP_SCRIPT" "$PROJECT_DIR" 2>&1)"; DISP_RC=$?
  case "$DISP_RC" in
    0) DISP_NOTE="$(printf '%s' "$DISP_OUT" | grep -E '^  (WARN|CLEAN|newest report)' | tr '\n' ' ' | sed 's/  */ /g')" ;;
    1) DISP_STATUS="FAIL"
       DISP_NOTE="a report shows findings/gaps with no matching $PROJECT_DIR/docs/improvement-register.md row — $(printf '%s' "$DISP_OUT" | grep -E '^  FINDING' | tr '\n' ' ' | sed 's/  */ /g')" ;;
    2) DISP_STATUS="MANUAL"
       DISP_NOTE="cannot evaluate, which is not a pass — $(printf '%s' "$DISP_OUT" | tail -3 | tr '\n' ' ')" ;;
    *) DISP_STATUS="MANUAL"
       DISP_NOTE="report-disposition-check.sh exited $DISP_RC (unexpected) — cannot evaluate, which is not a pass" ;;
  esac
fi
printf "Report disposition (findings filed?): %s — %s\n" "$DISP_STATUS" "$DISP_NOTE"

# Script ownership (#269): INFORMATION, never a verdict and never a block. A document created by
# more than one mdlsource/ script reverts whenever an older script is replayed; field apps carried
# 99/579, 130/357 and 38/159. exec.sh warns per write; this prints the project-wide count so a
# slice close can see whether it is falling. One awk over mdlsource/, no mxcli; silent at 0.
if [ -f "$TOOLKIT_DIR/project-bin/script-owners.sh" ]; then
  OWN_CNT="$(bash "$TOOLKIT_DIR/project-bin/script-owners.sh" count "$PROJECT_DIR" 2>/dev/null || true)"
  case "$OWN_CNT" in
    0\ *|"") ;;
    *) printf "Script ownership (info): %s of %s document(s) are created by more than one mdlsource/ script — bin/script-owners.sh report lists them\n" "${OWN_CNT%% *}" "${OWN_CNT#* }" ;;
  esac
fi

# Stage P is checked outside the numeric loop (bash 3.2 arrays need integer indices).
N_PASS=0; N_PENDING=0; N_WAIVED=0; N_FAIL=0; N_MANUAL=0; NEXT_UP=""; NEXT_UP_STATUS=""; ATTENTION=""
APPROVED_OVER_FAIL=""
P_RESULT="$(check_stage_P)"
P_STATUS="${P_RESULT%%|*}"
P_NOTE="${P_RESULT#*|}"
apply_waiver P "$P_STATUS" "$P_NOTE"; P_STATUS="$AW_STATUS"; P_NOTE="$AW_NOTE"
case "$P_STATUS" in
  PASS)    N_PASS=$((N_PASS+1)) ;;
  PENDING) N_PENDING=$((N_PENDING+1)); NEXT_UP="P"; NEXT_UP_STATUS=PENDING ;;
  WAIVED)  N_WAIVED=$((N_WAIVED+1)) ;;
  FAIL)    N_FAIL=$((N_FAIL+1)); NEXT_UP="P"; NEXT_UP_STATUS=FAIL
           ATTENTION="$ATTENTION
  Stage P — $P_NOTE" ;;
  *)       N_MANUAL=$((N_MANUAL+1)) ;;
esac
printf "Stage P (Kickoff): %s%s — %s\n" "$P_STATUS" "$(stage_surface_suffix P)" "$P_NOTE"

# NOT-STARTED IS NOT FAILED — done (2026-08-20). The history is kept because the obvious fix
# is WRONG and someone will propose it again.
#
# The problem: a freshly scaffolded project printed twelve consecutive red FAILs, because every
# stage checker asks "is your artifact here?" and on day one nothing is. Twelve FAILs is
# unreadable, so the one actionable line was buried in eleven that were not, and readers
# correctly learned the output did not reward reading. Raised after a customer round:
# "we need to be careful our gates are not too hard — they create more damage than good."
#
# THE ATTEMPTED FIX, AND WHY IT WAS REVERTED THE SAME DAY. Treat the first non-PASS stage as the
# frontier; relabel every later FAIL as PENDING "not started". It reads beautifully on a bare
# project and it lies on a real one. `tests/wave2/test-bug03-gates.sh` caught it immediately: a
# Stage 2 validation report reading *"NOT clean, 14 findings outstanding"* was reported as "not
# started", because Stage P happened to be incomplete too. Stage order is not artifact order —
# people scaffold BRDs before finishing intake all the time — so "downstream of the frontier"
# does not imply "has no artifacts", and the softening cannot tell a stage with nothing in it
# from a stage with something broken in it.
#
# WHAT SHIPPED INSTEAD: the discrimination comes from the checkers, never from position in the
# list. Each check_stage_N knew all along whether it bailed on "artifact absent" or on "artifact
# present and wrong" — it just collapsed both into FAIL. Absent is now PENDING; FAIL kept its
# older, narrower meaning of "I looked at something and it was wrong". Nothing here reads the
# neighbouring stages, so the Stage 2 report above still FAILs however incomplete Stage P is.
#
# The second half of the same problem — a stage that will NEVER start, because the project
# joined the toolkit later or its entry mode does not run that stage — is WAIVED, and is
# declared in the register rather than inferred. See the block above stage_waiver().
# Interview mode as bin/interview-mode.sh resolves it (#624): only `auto` lets an auto-mode
# ASSUMED row pass Stage 3/4. AUTO_HAND is every ✋ decision still stamped auto-mode, any mode.
INTERVIEW_MODE="$(bash "$TOOLKIT_DIR/bin/interview-mode.sh" "$PROJECT_DIR" 2>/dev/null || echo steering)"
AUTO_HAND=""; AUTO_HAND_N=0
if ! reg_unavailable; then
  AUTO_HAND="$(auto_hand_pending)"
  [ -n "$AUTO_HAND" ] && AUTO_HAND_N=$(printf '%s\n' "$AUTO_HAND" | wc -l | tr -d ' ')
fi
AUTO_HAND_IDS="$(printf '%s' "$AUTO_HAND" | tr '\n' ',' | sed 's/,/, /g')"
FH_QUEUE=""   # format-hint ids owed by this run's FAILs, printed once after the stage list
for stage in "${STAGE_NAMES[@]}"; do
  case "$stage" in
    0) result="$(check_stage_0)" ;;
    1) result="$(check_stage_1)" ;;
    2) result="$(check_stage_2)" ;;
    3) result="$(check_stage_3)" ;;
    4) result="$(check_stage_4)" ;;
    5) result="$(check_stage_5)" ;;
    6) result="$(check_stage_6)" ;;
    7) result="$(check_stage_7)" ;;
    *) result="$(check_stage_manual)" ;;
  esac
  status="${result%%|*}"
  note="${result#*|}"

  apply_waiver "$stage" "$status" "$note"; status="$AW_STATUS"; note="$AW_NOTE"
  # RELEASE NEEDS A HUMAN (#624). Stage 6 is release readiness; auto mode may pass Stage 3/4 on
  # its own stamp, but nothing ships on it. After the waiver on purpose: a stage waiver does not
  # excuse an unconfirmed decision.
  if [ "$stage" = "6" ] && [ "$AUTO_HAND_N" -gt 0 ] && { [ "$status" = "PASS" ] || [ "$status" = "WAIVED" ]; }; then
    note="$AUTO_HAND_N hand-gate decision(s) assumed by auto-mode and not yet confirmed: $AUTO_HAND_IDS — nothing ships until a person confirms or overturns each (any status, consentBy a person; interview-protocol.md §\"What \`auto\` obliges you to do\") · underlying check: $status — $note"
    status="FAIL"
  fi
  # APPROVED OVER A FAILING GATE (#207). The register's CONFIRMED row is what status.sh,
  # exec.sh and every agent read afterwards; the gate under it is read by nobody. Field case,
  # 2026-10-06: a delegated Stage-4 approval was recorded while the closing-rows check was red,
  # and 47 scripts were built on that plan. Delegating the approval is legitimate; an approval
  # nobody compared to its gate is not. Same verdict, same exit code — the note names the
  # mismatch, and the summary repeats it so status.sh can quote it.
  # Approval means an exit row or a later stage's decision (stage_exit_recorded, #477), not any
  # decision taken while the stage is still open.
  if [ "$status" = "FAIL" ] && ! reg_unavailable && stage_exit_recorded "$stage"; then
    note="APPROVED OVER A FAILING GATE — Stage $stage is approved in $(basename "${REGISTER:-PROJECT.md}"), but: $note"
    APPROVED_OVER_FAIL="${APPROVED_OVER_FAIL:+$APPROVED_OVER_FAIL, }Stage $stage"
  fi
  case "$status" in
    PASS)    N_PASS=$((N_PASS+1)) ;;
    PENDING) N_PENDING=$((N_PENDING+1)); [ -z "$NEXT_UP" ] && { NEXT_UP="$stage"; NEXT_UP_STATUS=PENDING; } ;;
    WAIVED)  N_WAIVED=$((N_WAIVED+1)) ;;
    FAIL)    N_FAIL=$((N_FAIL+1)); [ -z "$NEXT_UP" ] && { NEXT_UP="$stage"; NEXT_UP_STATUS=FAIL; }
             ATTENTION="$ATTENTION
  Stage $stage — $note" ;;
    *)       N_MANUAL=$((N_MANUAL+1)) ;;
  esac

  tbl_add RESULTS_TBL "$stage" "$status"
  tbl_add NOTES_TBL "$stage" "$note"
  tbl_get "$stage" "$STAGE_TITLES_TBL" || TBL_VALUE="(untitled stage)"
  printf "Stage %s (%s): %s%s — %s\n" "$stage" "$TBL_VALUE" "$status" "$(stage_surface_suffix "$stage")" "$note"
  # A FAIL on a format this script parses owes the reader its whole accepted shape (#821 point 1).
  if [ "$status" = FAIL ]; then
    case "$stage:$note" in
      5:*"look: "*) FH_QUEUE="$FH_QUEUE look-report" ;;
    esac
    case "$stage:$note" in
      4:*"closing rows"*|4:*"depend on rows"*|4:*"no module brief"*) FH_QUEUE="$FH_QUEUE build-plan" ;;
    esac
    case "$stage:$note" in 4:*"coverage ledger"*) FH_QUEUE="$FH_QUEUE coverage-ledger" ;; esac
  fi
done
# Stage P is evaluated before the loop (P_STATUS); its FAIL is about the intake markers.
[ "${P_STATUS:-}" = FAIL ] && FH_QUEUE="intake$FH_QUEUE"
if [ -n "$FH_QUEUE" ]; then
  echo "Accepted shapes for the FAIL(s) above — a minimal example that passes, so no gate source needs reading:"
  for _fh in $FH_QUEUE; do mxtk_format_hint_once "$_fh"; done
fi
# Said once, after the list, because it calibrates every line above it. A reader who
# does not know that a missing Surface left the exit code alone will read the first one
# they see as a failure the gate somehow let through.
if [ "$AUTO_HAND_N" -gt 0 ]; then
  echo "$AUTO_HAND_N ✋ decision(s) assumed by auto-mode — confirm before release: $AUTO_HAND_IDS"
  echo "  (Interview mode: $INTERVIEW_MODE. Confirm or overturn each — any status, consentBy a person; Stage 6 FAILs until then.)"
fi
echo "Surface = the artifact a human READS to judge the stage (runbook §2). A missing one is"
echo "not a gate failure and does not affect the exit code — it is a stage nobody can review."

# ── The summary. Twelve rows is a data dump; the reader needs to know which one is theirs. ──
# Deliberately AFTER the rows, not before: the rows are the evidence and the summary is the
# claim, and a claim printed above its evidence is what people quote without checking.
echo ""
printf "Summary: %d passed · %d not started · %d waived · %d need attention · %d manual\n" \
  "$N_PASS" "$N_PENDING" "$N_WAIVED" "$N_FAIL" "$N_MANUAL"
# Declared position (project-bin/_position.sh; conversion-runbook.md → Entry Modes). The field runs
# that built with no plan (2026-11) had neither line, and this summary read like any other.
# Warn-only, and never the script's last status: an `if`, not an `&&` chain, and the text read with
# a default — a scratch copy of this script without bin/lib/ (tests/wave2/test-bug06-freshness.sh)
# has no banner text, and an unbound variable under `set -u` aborted the run with exit 1.
if [ -z "$ENTRY_MODE" ] && [ -z "$ADOPTED_AT" ] && [ -n "${MXTK_POS_BANNER:-}" ]; then
  printf '⚠ %s\n' "$MXTK_POS_BANNER"
fi
[ -n "$POC_CONFLICT" ] && echo "⚠ $POC_CONFLICT"
if [ "$ENTRY_MODE" = greenfield-retired ] && [ -n "${MXTK_POS_RETIRED:-}" ]; then
  printf '⚠ %s\n' "${MXTK_POS_RETIRED/<project>/$PROJECT_DIR}"
fi

# The stage counts above are about STAGES. They say nothing about the per-module passes and the
# per-stage artifacts checked further up, and for a long time nothing down here did either — so
# the last line of a run read "8 passed · 0 need attention" while three passes nobody had
# performed sat reporting PENDING two screens above, and an obligation reported FAULT for days
# without once appearing in anything anyone quoted.
#
# The rows remain the evidence and this remains a claim, so it stays a POINTER, not a verdict:
# it names the counts and where to look, and it never touches the exit code. Obligations and
# artifacts are informational by deliberate decision (see the blocks above); what was broken was
# not that they failed to block, it was that they could be true and invisible at the same time.
# The two halves are reported independently. A checker that did not run must read as "not
# checked", never as a count of zero — "0 pending" over a check nobody performed is the exact
# green-by-absence this whole block exists to retire.
_roll=""; _owed=0
if [ -n "${MXTK_OB_N_PENDING:-}" ]; then
  _roll="Obligations: ${MXTK_OB_N_PENDING} pending · ${MXTK_OB_N_FAULT:-0} fault"
  # A mark that says no itself (#835/#836) is counted, but only named when there is one: the
  # existing roll-up text, and what parses it, stays byte-identical for every other project.
  [ "${MXTK_OB_N_FAIL:-0}" -gt 0 ] && _roll="$_roll · ${MXTK_OB_N_FAIL} fail"
  _owed=$(( _owed + MXTK_OB_N_PENDING + ${MXTK_OB_N_FAULT:-0} + ${MXTK_OB_N_FAIL:-0} ))
else
  _roll="Obligations: NOT CHECKED"
fi
if [ -n "${MXTK_ART_N_PENDING:-}" ]; then
  _roll="$_roll    Artifacts: ${MXTK_ART_N_PENDING} owed and absent · ${MXTK_ART_N_FAULT:-0} fault"
  _owed=$(( _owed + MXTK_ART_N_PENDING + ${MXTK_ART_N_FAULT:-0} ))
else
  _roll="$_roll    Artifacts: NOT CHECKED"
fi
# Source files are the third thing a project can silently owe. Unlike the two above this one
# DOES touch the exit code at Stages 1 and 2 (see the LEDGER block); it is repeated here for
# the same reason they are — the summary is the line people quote.
case "${LEDGER_OWED:-}" in
  ""|*[!0-9]*)  _roll="$_roll    Source files: NOT CHECKED" ;;
  0)   _roll="$_roll    Source files: 0 owed" ;;
  *)   _roll="$_roll    Source files: ${LEDGER_OWED} owed (pending/fault/missing/not inventoried)"
       _owed=$(( _owed + ${LEDGER_OWED:-0} )) ;;
esac
# A stage query skipped the rows owed from later stages (#583); the counts above are for the
# requested stage and earlier, and must not read as "nothing is owed anywhere".
[ -n "${MXTK_ROWS_UPTO:-}" ] && _roll="$_roll    (obligation/artifact rows for stages after ${MXTK_ROWS_UPTO} not evaluated)"
printf "         %s\n" "$_roll"
if [ "$_owed" -gt 0 ]; then
  echo "         These do not affect the exit code and never have. They are passes and files"
  echo "         the project still owes — scroll up to the Obligation/Artifact lines for which."
fi
if [ "$N_FAIL" -gt 0 ]; then
  echo "Needs attention — something is there and it is wrong:$ATTENTION"
fi
if [ -n "$APPROVED_OVER_FAIL" ]; then
  echo "Approved over a failing gate: $APPROVED_OVER_FAIL — the approval stands in the register while"
  echo "         the gate under it is red. Fix the gate, or re-open the approval with the user."
fi
# The FIRST stage that is neither passed nor waived — whether it is empty or wrong. Skipping
# over a FAIL to name the first empty stage further down would point the reader past the thing
# actually in their way.
if [ -n "$NEXT_UP" ]; then
  tbl_get "$NEXT_UP" "$STAGE_TITLES_TBL" || TBL_VALUE="Kickoff"
  if [ "$NEXT_UP_STATUS" = "FAIL" ]; then
    printf "Next up: Stage %s (%s) — listed under 'needs attention' above.\n" "$NEXT_UP" "$TBL_VALUE"
  else
    printf "Next up: Stage %s (%s) — nothing there yet, which is not a failure.\n" "$NEXT_UP" "$TBL_VALUE"
  fi
fi
if [ "$N_WAIVED" = "0" ] && { [ "$N_PENDING" -ge 4 ] || [ "$N_FAIL" -ge 3 ]; }; then
  # Said once, and only where it could actually apply: a project with several empty stages is
  # either young (in which case this is noise it can ignore) or joined late (in which case it is
  # the whole answer, and nothing else in the output would ever tell it).
  echo ""
  echo "Already past some of these — build underway, analysis done your own way, artifacts you"
  echo "do not intend to produce? Say so once and they stop being counted against you:"
  echo "  $0 --adopt <stage> --reason \"...\" $PROJECT_DIR    (every earlier stage → WAIVED)"
  echo "  $0 --waive <stage> --reason \"...\" $PROJECT_DIR    (one stage → WAIVED)"
  echo "  $0 --waive look/<Module> --reason \"...\" $PROJECT_DIR (one PASS on one module → WAIVED)"
fi

gc_cache_end
fi   # GC_CACHE_HIT

# Regenerate index.html from these exact results — subject to three conditions, all of which
# exist because this write has destroyed a real file:
#   1. Only on a full informational run, unless --html says otherwise. A stage query is a
#      read-only question and must not dirty a working tree to answer it.
#   2. Never over a file lacking our sentinel. `> "$INDEX"` truncates before it writes, so on a
#      project whose root index.html is a real page, that page is gone — at exit 0, no warning.
#      README.md promises re-running never overwrites; this is what made that false.
#   3. Not at all when a stage request is about to be BLOCKED — a board must not be published by
#      a run that was never authorised to reach a verdict.
#
# Precedence, because these can disagree: an explicit --html overrides 1 and 3 (you asked, and
# the board shows the Sync/Drift FAIL rows, so it does not lie). Nothing overrides 2. A flag
# must not be able to destroy a file this script did not write.
INDEX="$PROJECT_DIR/index.html"
# Name the board after the resolved directory: `gate-check.sh . 2` from inside the project
# titled it ". — Conversion Dashboard" (card-disbursement requirements-driven build, 2026-09-25).
PROJECT_NAME="$(basename "$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P || printf '%s' "$PROJECT_DIR")")"
GC_SENTINEL="<!-- generated-by: mxcli-project-toolkit/bin/gate-check.sh -->"

WRITE_HTML=1
case "$HTML_MODE" in
  never)  WRITE_HTML=0 ;;
  always) WRITE_HTML=1 ;;
  auto)   [ -n "$REQUESTED_STAGE" ] && WRITE_HTML=0 ;;
esac
# A passed gate is a state change the board owes (#146). Stage queries stay read-only, but the
# --closeout run is the one runbook §1b rule 7 makes at EVERY gate, so when its stage PASSes or
# is WAIVED it writes the board. Before this, a project that followed the runbook never saw its
# board move: after gate 2 passed it still read the scaffold-time FAILs (2026-09-25).
CLOSEOUT_STATUS=""
if [ "$CLOSEOUT" = "1" ]; then
  case "$REQUESTED_STAGE" in
    P|p) CLOSEOUT_STATUS="$P_STATUS" ;;
    *)   tbl_get "$REQUESTED_STAGE" "$RESULTS_TBL" && CLOSEOUT_STATUS="$TBL_VALUE" ;;
  esac
  case "$CLOSEOUT_STATUS" in PASS|WAIVED) WRITE_HTML=1 ;; esac
fi
if [ "$WRITE_HTML" = "1" ] && [ "$HTML_MODE" != "always" ] && [ -n "$REQUESTED_STAGE" ] \
   && { [ "$SYNC_BLOCKING" = "1" ] || [ "$DRIFT_STATUS" = "FAIL" ]; }; then
  WRITE_HTML=0
fi
if [ "$WRITE_HTML" = "1" ] && [ -f "$INDEX" ] && ! grep -qF "$GC_SENTINEL" "$INDEX"; then
  # Every board written before the sentinel existed lacks it. Without this adoption step the
  # guard would refuse to touch any board already on disk — 8 of 9 wired repos on this machine —
  # so every project would warn on every run and never see its board update again. A fix whose
  # first act is to break every existing installation is not a fix.
  if grep -qF 'Conversion Dashboard' "$INDEX" && grep -qF 'Re-run bin/gate-check.sh' "$INDEX"; then
    : # legacy board from this script, pre-sentinel — adopt it; the rewrite stamps the sentinel
  else
    echo "" >&2
    echo "Refusing to overwrite $INDEX — it was not generated by this script." >&2
    echo "Move it aside, or pass --no-html to silence this. Verdicts above are unaffected." >&2
    WRITE_HTML=0
  fi
fi

if [ "$WRITE_HTML" = "1" ]; then
{
  cat <<HTML_HEAD
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
${GC_SENTINEL}
<title>${PROJECT_NAME} — Conversion Dashboard</title>
<style>
  *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
  body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; background: #f8fafc; color: #1e293b; padding: 32px 40px; }
  h1 { font-size: 22px; margin-bottom: 4px; }
  .subtitle { color: #64748b; font-size: 13px; margin-bottom: 24px; }
  table { border-collapse: collapse; width: 100%; max-width: 900px; background: #fff; border: 1px solid #e2e8f0; border-radius: 8px; overflow: hidden; }
  th, td { text-align: left; padding: 10px 14px; font-size: 13px; border-bottom: 1px solid #e2e8f0; }
  th { background: #1e293b; color: #e2e8f0; font-weight: 600; }
  tr:last-child td { border-bottom: none; }
  .status { font-weight: 700; padding: 2px 10px; border-radius: 999px; font-size: 11px; display: inline-block; }
  .PASS { background: #dcfce7; color: #166534; }
  .FAIL { background: #fee2e2; color: #991b1b; }
  .MANUAL { background: #fef3c7; color: #92400e; }
  .WARN { background: #ffedd5; color: #9a3412; }
  .NOTICE { background: #dbeafe; color: #1e40af; }
  .BYPASSED { background: #e2e8f0; color: #475569; }
  /* PENDING = downstream of work not yet done. Deliberately calm: a new project is not a broken
     one, and a board of red on day one is the reason nobody reads the board by week two. */
  .PENDING { background: #f1f5f9; color: #64748b; }
  .SKIPPED { background: #f1f5f9; color: #64748b; }
  /* WAIVED = declared out of scope for this project, in the register, with a reason. Blue-grey
     rather than green: it is settled, not achieved, and the board must not read as credit. */
  .WAIVED { background: #e0e7ff; color: #3730a3; }
  .footer { margin-top: 20px; font-size: 11px; color: #94a3b8; }
</style>
</head>
<body>
<h1>${PROJECT_NAME} — Conversion Dashboard</h1>
<div class="subtitle">Generated by bin/gate-check.sh — derived from real project files, not hand-maintained.</div>
<table>
<tr><th>Stage</th><th>Title</th><th>Status</th><th>Detail</th></tr>
HTML_HEAD

  printf '<tr><td>⟳</td><td>Protocol freshness</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$SYNC_STATUS" "$SYNC_STATUS" "$SYNC_NOTE"
  printf '<tr><td>⇄</td><td>BRD drift-sync</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$DRIFT_STATUS" "$DRIFT_STATUS" "$DRIFT_NOTE"
  printf '<tr><td>Δ</td><td>Change log (warn-only)</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$CR_STATUS" "$CR_STATUS" "$(printf '%s' "$CR_NOTE" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  printf '<tr><td>?</td><td>Open questions raised</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$OQ_STATUS" "$OQ_STATUS" "$(printf '%s' "$OQ_NOTE" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  printf '<tr><td>~</td><td>Source sufficiency assessed</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$SUFF_STATUS" "$SUFF_STATUS" "$(printf '%s' "$SUFF_NOTE" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  printf '<tr><td>≡</td><td>Source ledger (every file consumed?)</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$LEDGER_STATUS" "$LEDGER_STATUS" "$(printf '%s' "$LEDGER_NOTE" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  printf '<tr><td>⚑</td><td>Report disposition (Stage 5/6)</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$DISP_STATUS" "$DISP_STATUS" "$(printf '%s' "$DISP_NOTE" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  printf '<tr><td>P</td><td>Kickoff</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
    "$P_STATUS" "$P_STATUS" "$P_NOTE"
  for stage in "${STAGE_NAMES[@]}"; do
    tbl_get "$stage" "$STAGE_TITLES_TBL" || TBL_VALUE="(untitled stage)";  row_title="$TBL_VALUE"
    tbl_get "$stage" "$RESULTS_TBL"      || TBL_VALUE="FAIL";              row_status="$TBL_VALUE"
    tbl_get "$stage" "$NOTES_TBL"        || TBL_VALUE="no result recorded"; row_note="$TBL_VALUE"
    printf '<tr><td>%s</td><td>%s</td><td><span class="status %s">%s</span></td><td>%s</td></tr>\n' \
      "$stage" "$row_title" "$row_status" "$row_status" "$row_note"
  done

  cat <<HTML_TAIL
</table>
<div class="footer">
  <!-- generated-at: $(date -u '+%Y-%m-%dT%H:%M:%SZ') -->
  Board for root <code>$PROJECT_DIR</code>. A board carries no date in its body on purpose —
  see the comment above, which is excluded from change detection.
  Re-run bin/gate-check.sh $PROJECT_DIR to refresh.
</div>
</body>
</html>
HTML_TAIL
} > "$INDEX.tmp.$$"

  # Announce the path only when the board actually moved. The old unconditional "regenerated"
  # line printed on every run and so carried no information at all.
  #
  # The generated-at comment changes every run, so a naive cmp would report every board as
  # changed and defeat this entirely. Compare with that one line filtered out.
  if [ -f "$INDEX" ] \
     && grep -v 'generated-at:' "$INDEX.tmp.$$" > "$INDEX.cmp.$$" 2>/dev/null \
     && grep -v 'generated-at:' "$INDEX"        > "$INDEX.old.$$" 2>/dev/null \
     && cmp -s "$INDEX.cmp.$$" "$INDEX.old.$$"; then
    rm -f "$INDEX.tmp.$$" "$INDEX.cmp.$$" "$INDEX.old.$$"
  else
    rm -f "$INDEX.cmp.$$" "$INDEX.old.$$"
    mv -f "$INDEX.tmp.$$" "$INDEX"
    echo ""
    echo "index.html updated at $INDEX"
  fi
fi

# The build plan page rides along with the board, under the same rule (only when this run is
# allowed to write HTML). Before 2026-10-06 nothing but a hand-run --html refreshed it, so the
# page a project wrote at Stage 4 never changed again. --refresh never touches a page that
# build-plan-status.sh did not generate, and writes nothing when there is no build-plan.md.
if [ "$WRITE_HTML" = "1" ] && [ -f "$TOOLKIT_DIR/project-bin/build-plan-status.sh" ]; then
  bash "$TOOLKIT_DIR/project-bin/build-plan-status.sh" "$PROJECT_DIR" --refresh >/dev/null 2>&1 || true
fi

# ---------------------------------------------------------------------------
# "## Current stage" in the register — a readout, never hand-advanced.
#
# init-project.sh writes "**Stage P — Kickoff**, in progress." and until 2026-09-14 nothing
# ever touched it again: in every hand-in of the token-path A/B (nine projects, gates P–4
# passed) the header still read Stage P, because advancing it was a discipline nobody had.
# The position is a fact this run already established — the first stage that is neither
# PASS nor WAIVED — so it is written here, under the dashboard's own conditions: a full
# informational run or --html, never a run about to be blocked.
#
# Narrow exception (issue #108, 2026-09-21): a stage QUERY (`gate-check.sh . N`) is read-only
# for every OTHER stage's position, but when N is exactly the stage the readout currently
# names, and this query just resolved it PASS or WAIVED, the readout is now stale in a way
# only this query knows — nobody's normal next move is "run the full gate-check just to move
# the header." So a query is eligible too, but ONLY when it targets today's named stage; a
# query about some other, unrelated stage stays read-only, same as before. Adopt/waive lines
# stay the human's authority; this line is what they and the artifacts add up to. A MANUAL
# stage (Build) holds the position until a later stage has something in it — the script
# cannot certify Build done, and must not skip it on nothing.
_single_query=0
if [ "$WRITE_HTML" != "1" ] && [ -n "$REQUESTED_STAGE" ] && [ "$CLOSEOUT" != "1" ]; then
  _single_query=1
fi
_req_norm="$REQUESTED_STAGE"
[ "$_req_norm" = "p" ] && _req_norm="P"
if { [ "$WRITE_HTML" = "1" ] || [ "$_single_query" = "1" ]; } && [ -n "$REGISTER" ] && [ -f "$REGISTER" ] \
   && grep -q '^## Current stage' "$REGISTER"; then
  _cur=""; _cur_status=""; _passed=""; _manual=""; _prev=""; _prev_status=""; _req_status=""
  for _s in P "${STAGE_NAMES[@]}"; do
    if [ "$_s" = "P" ]; then _st="${P_STATUS:-PENDING}"
    else tbl_get "$_s" "$RESULTS_TBL" || TBL_VALUE="PENDING"; _st="$TBL_VALUE"; fi
    [ "$_s" = "$_req_norm" ] && _req_status="$_st"
    case "$_st" in
      PASS|WAIVED) _passed="$_passed${_passed:+, }$_s" ;;
      MANUAL)      _manual="$_manual${_manual:+, }$_s" ;;
      *) if [ "$_st" != "FAIL" ] && [ "$_prev_status" = "MANUAL" ]; then
           _cur="$_prev"; _cur_status="MANUAL"
         else
           _cur="$_s"; _cur_status="$_st"
         fi
         break ;;
    esac
    _prev="$_s"; _prev_status="$_st"
  done
  if [ -z "$_cur" ] && [ "$_prev_status" = "MANUAL" ]; then _cur="$_prev"; _cur_status="MANUAL"; fi
  if [ -z "$_cur" ]; then
    _line="**All gates passed** — through Stage 7 (Cutover)"
  else
    if [ "$_cur" = "P" ]; then _title="Kickoff"
    else tbl_get "$_cur" "$STAGE_TITLES_TBL" || TBL_VALUE="(untitled stage)"; _title="$TBL_VALUE"; fi
    case "$_cur_status" in
      FAIL)   _how="needs attention" ;;
      MANUAL) _how="in progress (manual gate: its verdict is a Decisions row, not a file)" ;;
      *)      _how="in progress" ;;
    esac
    _line="**Stage $_cur — $_title**, $_how"
  fi
  _line="$_line — gates passed: ${_passed:-none yet}"
  [ -n "$_manual" ] && _line="$_line · manual: $_manual"
  # "· last exec <date>" (#767): the newest docs/BUILD-LOG.md row this readout saw. Read back by
  # mxtk_stage_stale_note below and in status.sh, so a build that keeps exec-ing after its last
  # gate-check run is told its readout is stale. Inside the parenthesis on purpose: status.sh,
  # token-burn.sh and obligation-check.sh parse only the "**Stage N" prefix.
  _last_exec=""
  command -v mxtk_build_log_last_date >/dev/null 2>&1 && _last_exec="$(mxtk_build_log_last_date "$BUILD_LOG")"
  _stamp=" (derived by gate-check on $(date -u +%Y-%m-%d)${_last_exec:+ · last exec $_last_exec}; re-run it rather than editing this line)."
  # Rewrite only when the position moved — a new date alone is not a change worth a diff — and
  # ONLY over a line nobody wrote by hand: the untouched scaffold line, or this readout's own
  # earlier line. A human's line is never replaced (field run 2026-09-14, twelve real projects:
  # the first version rewrote "Stage 5 verdict: COMPLETE" as "Stage 3, needs attention" on eight
  # of them — a correct reading of the gate checks, and still the wrong thing to do to the
  # register's own words). Where they disagree, say so and leave the line alone.
  _have="$(awk '/^## Current stage/ { f = 1; next } f && /^\*\*/ { print; exit }' "$REGISTER")"
  _ours=0
  case "$_have" in
    ""|"**Stage P — Kickoff**, in progress."|*"(derived by gate-check"*) _ours=1 ;;
  esac
  # A stage query only earns the write when it is exactly the stage the readout names right
  # now, and it just resolved PASS/WAIVED — otherwise it stays the read-only query it always
  # was (e.g. `gate-check.sh . 5` while the readout still names Stage 3 touches nothing).
  if [ "$_single_query" = "1" ]; then
    case "$_req_status" in
      PASS|WAIVED) ;;
      *) _single_query=0 ;;
    esac
    _named_stage="$(printf '%s' "$_have" | sed -n 's/^\*\*Stage \([^ ]*\) —.*/\1/p')"
    [ "$_named_stage" = "$_req_norm" ] || _single_query=0
  fi
  if [ "$WRITE_HTML" = "1" ] || [ "$_single_query" = "1" ]; then
  if [ "$_ours" = "0" ]; then
    echo ""
    echo "Current stage in $(basename "$REGISTER") is hand-written and left alone: $(printf '%s' "$_have" | cut -c1-70)"
    echo "  gates derive: $(printf '%s' "$_line" | sed 's/\*\*//g')"
  elif [ "${_have%% (derived by gate-check*}" != "$_line" ] \
       || [ "$(printf '%s' "$_have" | sed -nE 's/.*· last exec ([0-9-]+).*/\1/p')" != "$_last_exec" ]; then
    _tmp="$(mktemp "${TMPDIR:-/tmp}/curstage.XXXXXX")"
    if MXTK_CUR_LINE="$_line$_stamp" awk '
         /^## Current stage/ { print; insec = 1; next }
         insec && /^\*\*/ && !done { print ENVIRON["MXTK_CUR_LINE"]; done = 1; next }
         insec && /^## / && !done { print ENVIRON["MXTK_CUR_LINE"]; print ""; done = 1; insec = 0 }
         { print }
         END { if (!done) print ENVIRON["MXTK_CUR_LINE"] }
       ' "$REGISTER" > "$_tmp"; then
      cat "$_tmp" > "$REGISTER"
      echo ""
      echo "Current stage in $(basename "$REGISTER"): $(printf '%s' "$_line" | sed 's/\*\*//g')"
    fi
    rm -f "$_tmp"
  fi
  fi
fi
# Stale readout (#767) — on EVERY run, after any rewrite above (so a full run that just refreshed
# the line says nothing). Warn-only: a stage query, a blocked run or a --no-html run keeps the old
# line and is told so; nothing refuses on it.
if [ -n "$REGISTER" ] && [ -f "$REGISTER" ] && command -v mxtk_stage_stale_note >/dev/null 2>&1; then
  _stale_note="$(mxtk_stage_stale_note "$REGISTER" "$BUILD_LOG")"
  [ -n "$_stale_note" ] && { echo ""; echo "WARN: $_stale_note"; }
fi

# ---------------------------------------------------------------------------
# --closeout — emit the block and stop. Placed AFTER every evaluation (the verdict line must
# be the real one) and BEFORE every blocking exit below (a recap never blocks; the gate does,
# on its own invocation).
if [ "$CLOSEOUT" = "1" ]; then
  exec 1>&3 2>&4
  _co_verdict=""
  if [ "$REQUESTED_STAGE" = "P" ] || [ "$REQUESTED_STAGE" = "p" ]; then
    _co_verdict="Stage P: ${P_STATUS:-?} — ${P_NOTE:-}"
  elif tbl_get "$REQUESTED_STAGE" "$RESULTS_TBL"; then
    _co_verdict="Stage $REQUESTED_STAGE: $TBL_VALUE"
    tbl_get "$REQUESTED_STAGE" "$NOTES_TBL" && _co_verdict="$_co_verdict — $TBL_VALUE"
  fi
  if [ "$DRIFT_STATUS" = "FAIL" ]; then
    _co_verdict="$_co_verdict · BLOCKED by unsynced BRD drift: $DRIFT_NOTE"
  fi
  if [ -r "$TOOLKIT_DIR/bin/lib/closeout.sh" ]; then
    # shellcheck source=lib/closeout.sh
    . "$TOOLKIT_DIR/bin/lib/closeout.sh"
    MXTK_CLOSEOUT_VERDICT="$_co_verdict" mxtk_closeout_report "$PROJECT_DIR" "$REQUESTED_STAGE" "$REGISTER"
    _bl="$(bugs_unfiled_line)"; [ -n "$_bl" ] && printf '\n%s\n' "${_bl#note: }"
    _bl="$(security_check_line)"; [ -n "$_bl" ] && printf '\n%s\n' "${_bl#note: }"
  else
    echo "closeout: FAULT — bin/lib/closeout.sh missing from $TOOLKIT_DIR; nothing was emitted (this is the checker failing, not the project)" >&2
  fi
  trap - EXIT
  rm -f "$CLOSEOUT_LOG"
  exit 0
fi

if [ -n "$REQUESTED_STAGE" ]; then
  # Protocol staleness does NOT gate anything unless --strict-protocol was asked for. The
  # notice has already been printed above, with its lettered options; the stage verdict below
  # stands on its own merits either way.
  if [ "$SYNC_BLOCKING" = "1" ]; then
    echo "" >&2
    echo "Gate BLOCKED by protocol staleness (--strict-protocol): $SYNC_NOTE" >&2
    echo "Ack it, or re-run with --force-stale to proceed and log a PROTOCOL-BYPASS." >&2
    exit 1
  fi
  # No gate passes while a decision has drifted a BRD that was never re-synced.
  if [ "$DRIFT_STATUS" = "FAIL" ]; then
    echo "" >&2
    echo "Gate BLOCKED by unsynced BRD drift: $DRIFT_NOTE" >&2
    printf '%s\n' "$UNSYNCED_ROWS" >&2
    echo "In plain words: a decision changed a requirement and the requirements document (BRD or" >&2
    echo "wireframe) has not been updated to match. ba-agent brings it in line and flips the marker" >&2
    echo "to 'synced <date>'; then this gate can be judged on its own merits." >&2
    exit 1
  fi
  # Stage 0 does not pass while the source was never characterised. Scoped to Stage 0 only —
  # later stages do not re-check it, same as Open Questions is not re-derived per stage beyond
  # its own scoping — this is the one place the toolkit already knows the source should have
  # been graded before anything gets built on top of it.
  # WARNS, does not block (2026-08-20). Stage 0's own verdict already fails when triage.md is
  # unsigned, so blocking here added no safety — it just meant a Stage 0 query printed a refusal
  # instead of an answer, on exactly the projects least able to interpret one: brand-new ones.
  # Same shape as the drift gate two blocks up, loosened the same day and for the same reason.
  if [ "$REQUESTED_STAGE" = "0" ] && { [ "$SUFF_STATUS" = "FAIL" ] || [ "$SUFF_STATUS" = "PENDING" ]; }; then
    advise "source-sufficiency" "Source sufficiency not established: $SUFF_NOTE"
  fi
  # Source ledger: advisory at Stage 0 (the inventory is that stage's own output), BLOCKING at
  # Stages 1 and 2 — no extraction is complete, and no BRD is written, while a source file has
  # no disposition that holds up or sits on disk un-inventoried. See the LEDGER block above.
  if [ "$REQUESTED_STAGE" = "0" ] && { [ "$LEDGER_STATUS" = "FAIL" ] || [ "$LEDGER_STATUS" = "PENDING" ]; }; then
    advise "source-ledger" "Source files not yet accounted for (blocks Stage 1): $LEDGER_NOTE"
  fi
  # …unless the stage itself is declared not required here — `--adopt` at a later stage,
  # `Waived stage N`, or an entry mode that skips it: the obligation and artifact checks respect
  # that declaration and this block must too (merge review, 2026-09-08: it fired on adopted
  # projects because it ran before the verdict table was consulted).
  if { [ "$REQUESTED_STAGE" = "1" ] || [ "$REQUESTED_STAGE" = "2" ]; } \
     && { [ "$LEDGER_STATUS" = "FAIL" ] || [ "$LEDGER_STATUS" = "PENDING" ]; } \
     && ! { _lw="$(stage_waiver "$REQUESTED_STAGE")" && [ "${_lw%%|*}" != "noreason" ]; }; then
    echo "" >&2
    echo "Gate BLOCKED by the source ledger: $LEDGER_NOTE" >&2
    echo "" >&2
    "$LEDGER_SCRIPT" check "$PROJECT_DIR" ${REGISTER:+--register "$REGISTER"} 2>/dev/null | sed -n '2,25p' >&2
    echo "" >&2
    echo "  Every file in the Stage 0 inventory needs one of:" >&2
    echo "    extracted  bin/source-ledger.sh mark $PROJECT_DIR <rel-or-glob> --artifact <path> [--media N] --by <who>" >&2
    echo "               (the artifact must exist, be non-empty and NAME the file — a claim is checked, not believed)" >&2
    echo "    waived     $0 $PROJECT_DIR --waive source/<rel> --reason \"...\"   (a person's decision, in the register)" >&2
    echo "  Files on disk with no inventory row: bin/source-sufficiency.sh init $PROJECT_DIR --refresh, then open them." >&2
    echo "  Full table: bin/source-ledger.sh report $PROJECT_DIR" >&2
    exit 1
  fi
  # No Stage-5/6 gate passes while the newest test/review report has un-filed findings.
  # finding-disposition.md and existing-app-assurance.md both apply at exactly these two
  # stages; report-disposition-check.sh is their mechanical backstop (see above). Unlike
  # source-sufficiency this BLOCKS rather than advises: an un-filed report is the exact failure
  # skills/close-the-loop.md was written to retire, and a warning shown once per key
  # (advise()'s own semantics) is too easy to have already been shown and forgotten by the time
  # a report goes un-filed again.
  if { [ "$REQUESTED_STAGE" = "5" ] || [ "$REQUESTED_STAGE" = "6" ]; } && [ "$DISP_STATUS" = "FAIL" ]; then
    echo "" >&2
    echo "Gate BLOCKED by report-disposition-check: $DISP_NOTE" >&2
    echo "Route the findings via skills/close-the-loop.md into docs/improvement-register.md" >&2
    echo "(skills/finding-disposition.md), then re-run this gate." >&2
    mxtk_format_hint_once report-disposition >&2
    exit 1
  fi
  # No gate passes while questions this stage owns were never put to the user.
  #
  # Deliberately invoked LAST, only on a gate that would otherwise PASS. An earlier draft ran
  # it up here, ahead of the stage's own verdict, and its "nothing examined" MANUAL then
  # hijacked stages that were already FAILing for their own reasons — turning 8 exit-1
  # verdicts into exit 2 across two existing fixtures. A stage that fails on its own evidence
  # must keep saying so; this check exists to stop a PASS, not to relabel a failure.
  enforce_open_questions() { # enforce_open_questions <stage-id>
    local st="$1" arg="" j blk counts QR_SCRIPT QR_OUT
    case "$st" in P|p) return 0 ;; esac
    case "$st" in [0-7]) arg="--stage $st" ;; esac
    # Nothing examined: only meaningful from Stage 2, when BRDs are supposed to exist.
    # Before that there is genuinely nothing to have raised, and Stage 2's own check already
    # FAILs a project with no BRDs — escalating here would just duplicate it one stage early.
    if [ "$OQ_STATUS" = "MANUAL" ]; then
      case "$st" in
        0|1) echo "" >&2; echo "Note: open questions not evaluated — $OQ_NOTE" >&2; return 0 ;;
        *)   echo "" >&2
             echo "Gate NOT EVALUATED for open questions: $OQ_NOTE" >&2
             echo "This is not a pass. Fix the collector or the project layout, then re-run." >&2
             exit 2 ;;
      esac
    fi
    j="$("$OQ_SCRIPT" "$PROJECT_DIR" $arg --json 2>/dev/null || true)"
    blk="$(printf '%s' "$j" | mxtk_jq -r '.blocking // 0' 2>/dev/null || echo 0)"
    [ "${blk:-0}" -gt 0 ] || return 0
    counts="$(printf '%s' "$j" | mxtk_jq -r '.counts | "UNRAISED=\(.UNRAISED) UNRECOGNISED=\(.UNRECOGNISED) (of \(.total) examined)"')"
    echo "" >&2
    echo "Gate BLOCKED: $blk question(s) at stage $st have never been raised with the user." >&2
    echo "  $counts" >&2
    # Write the report the user reads, alongside the batch the agent reads. A terminal dump
    # scrolls away and only the agent ever sees it; the HTML is the artefact a human can open and
    # hand to someone else. Since 2026-10-16 the questions live in the Stage 2 BRD report, under
    # the process map (bin/brd-report.sh), not in docs/open-questions.html. --no-html suppresses
    # it for the same reason it suppresses the board: a read-only query must not dirty a tree.
    QR_SCRIPT="$TOOLKIT_DIR/bin/brd-report.sh"
    QR_OUT="$PROJECT_DIR/analysis/brd-report.html"
    if [ "$HTML_MODE" != "never" ] && [ -x "$QR_SCRIPT" ]; then
      "$QR_SCRIPT" "$PROJECT_DIR" $arg --html "$QR_OUT" --quiet >/dev/null 2>&1
      [ -f "$QR_OUT" ] || QR_OUT=""
    else
      QR_OUT=""
    fi

    echo "" >&2
    echo "  See them, as a chat-ready batch:" >&2
    echo "    $OQ_SCRIPT $PROJECT_DIR${arg:+ $arg}" >&2
    [ -n "$QR_OUT" ] && echo "  BRD report, questions under the process map (open this, and give the user the path): $QR_OUT" >&2
    # Back-compat: the retired page is never read and never fails a gate; it only gets pointed away from.
    [ -f "$PROJECT_DIR/docs/open-questions.html" ] && echo "  (docs/open-questions.html is the retired page: its content is in analysis/brd-report.html now. Safe to delete.)" >&2
    echo "" >&2
    echo "  Raising is mandatory; assuming is not forbidden. Anything the user hands back" >&2
    echo "  ('you decide') is recorded ASSUMED with consentBy/consentAt and stops blocking." >&2
    echo "  An assumption they never saw does not." >&2
    echo "" >&2
    echo "  HOW to raise is not free-form — read skills/interview-protocol.md. In short:" >&2
    echo "  ask in chat, in batches, every question carrying two named options and your" >&2
    echo "  recommendation. A bare question hands your analysis back to the user." >&2
    exit 1
  }
  # Pre-build readiness: a wiring preflight, not a numeric stage.
  if [ "$REQUESTED_STAGE" = "build-ready" ]; then
    echo ""
    if check_build_ready; then
      # POC: N/A, exit 0, no open-questions escalation (a POC has no BRDs to collect them from; a
      # field run fabricated an sme-questions.md to clear it) and no stamp (it would clear the
      # auto-mode plan rule if the build type later became full).
      [ "$BUILD_TYPE" = poc ] && exit 0
      enforce_open_questions build-ready
      # The record exec.sh's plan rule reads under Interview mode: auto (project-bin/exec.sh,
      # "Declared position + plan rule"): exec cannot afford a gate-check per write. Sticky on
      # purpose — a later FAIL does not remove it, so a wiring repair is never blocked by the
      # rule it is repairing (guard rule 7). Local, gitignored, like the exec lock beside it.
      # Ignored BEFORE the stamp lands, as exec.sh does for its own stamp (a committed stamp would
      # clear the auto-mode plan rule in every clone of the repository).
      if [ -r "$TOOLKIT_DIR/bin/lib/gitignore-ensure.sh" ]; then
        . "$TOOLKIT_DIR/bin/lib/gitignore-ensure.sh"
        mxtk_gitignore_ensure "$PROJECT_DIR/.gitignore" ".mpr-snapshots" "/.mpr-snapshots/" || true
      fi
      mkdir -p "$PROJECT_DIR/.mpr-snapshots" 2>/dev/null \
        && printf '%s build-ready PASS (bin/gate-check.sh)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$PROJECT_DIR/.mpr-snapshots/.build-ready-pass" 2>/dev/null || true
      exit 0
    else
      exit 1
    fi
  fi
  if [ "$REQUESTED_STAGE" = "P" ] || [ "$REQUESTED_STAGE" = "p" ]; then
    if [ "$P_STATUS" = "WAIVED" ]; then
      echo ""
      echo "Stage P is WAIVED for this project: $P_NOTE"
      exit 0
    fi
    if [ "$P_STATUS" = "PENDING" ]; then
      echo "" >&2
      echo "Stage P NOT STARTED: $P_NOTE" >&2
      exit 3
    fi
    if [ "$P_STATUS" = "FAIL" ]; then
      echo "" >&2
      echo "Stage P gate FAILED: $P_NOTE" >&2
      exit 1
    fi
    exit 0
  fi
  if tbl_get "$REQUESTED_STAGE" "$RESULTS_TBL"; then
    requested_status="$TBL_VALUE"
  else
    requested_status=""
  fi
  if tbl_get "$REQUESTED_STAGE" "$NOTES_TBL"; then
    requested_note="$TBL_VALUE"
  else
    requested_note="no result recorded"
  fi
  if [ -z "$requested_status" ]; then
    echo "Error: unknown stage number: $REQUESTED_STAGE" >&2
    exit 1
  fi
  # STAGES 0 AND 1 ARE ADVISORY. They do not block and do not exit non-zero (2026-08-20).
  #
  # They produce INPUTS — a sufficiency grade, a signed triage sheet, an extraction. Nothing is
  # generated from them yet, so a hard gate there cannot protect anything; it can only stop
  # someone early, which on this customer round is precisely what it did. Value starts at the
  # BRDs: from Stage 2 on, everything downstream is built out of whatever the gate let through,
  # and that is where blocking earns its place. Soft until BRDs, hard from BRDs.
  #
  # NO EXCEPTIONS. A scope-confirmation exception lived here for part of 2026-08-20 and came out
  # with the gate it served — see the long note in check_stage_1 for why a string-presence test
  # could not do that job.
  # A declared waiver is an answer, and an answer is a pass for exit-code purposes. This is the
  # branch the whole adoption mechanism exists for: a project that joined at Stage 5 can ask
  # about Stage 3 all day and get a calm 0 with the reason, instead of a red it cannot ever clear.
  if [ "$requested_status" = "WAIVED" ]; then
    echo ""
    echo "Stage $REQUESTED_STAGE is WAIVED for this project: $requested_note"
    exit 0
  fi
  case "$REQUESTED_STAGE" in
    0|1)
      if [ "$requested_status" = "FAIL" ]; then
        advise "stage$REQUESTED_STAGE" "Stage $REQUESTED_STAGE not complete: $requested_note"
        exit 0
      fi
      if [ "$requested_status" = "PENDING" ]; then
        echo ""
        echo "Stage $REQUESTED_STAGE not started: $requested_note"
        echo "Stages 0 and 1 are advisory — this does not block anything."
        exit 0
      fi
      ;;
  esac
  # Every outcome below gets its plain-words paragraph (bin/lib/closeout.sh) — asked for on
  # 2026-09-02: "for every gate we have, explain why it is blocked or what is pending, in
  # human-understandable, not too technical language". The technical line stays; this is
  # printed under it, on the same stream, and never changes the exit code.
  plain_words() {
    [ -r "$TOOLKIT_DIR/bin/lib/closeout.sh" ] || return 0
    # shellcheck source=lib/closeout.sh
    . "$TOOLKIT_DIR/bin/lib/closeout.sh"
    mxtk_plain_verdict "$REQUESTED_STAGE" "Stage $REQUESTED_STAGE: $requested_status — $requested_note" "$PROJECT_DIR" "$REGISTER" \
      | sed 's/\*\*//g'
  }
  # NOT STARTED gets its own exit code, and the wording is not a telling-off. The stage you
  # ASKED about still does not pass — you asked, and the honest answer is no — but a caller can
  # now tell "nothing has been done here" (3) from "something is wrong here" (1), which is the
  # difference between a project that is early and a project that is broken.
  if [ "$requested_status" = "PENDING" ]; then
    echo "" >&2
    echo "Stage $REQUESTED_STAGE NOT STARTED: $requested_note" >&2
    echo "Nothing is wrong — there is just nothing here yet. If this project is never going to" >&2
    echo "produce it, say so once and it stops being counted:" >&2
    echo "  $0 --waive $REQUESTED_STAGE --reason \"...\" $PROJECT_DIR" >&2
    plain_words >&2
    exit 3
  fi
  if [ "$requested_status" = "FAIL" ]; then
    echo "" >&2
    echo "Stage $REQUESTED_STAGE gate FAILED: $requested_note" >&2
    plain_words >&2
    exit 1
  fi
  # MANUAL is not PASS. Only FAIL used to exit non-zero, so every manual stage —
  # including Stage 5 (Build), the stage with the most work in it — returned 0
  # against an empty directory. "The checker said 0" then reads as a passed gate.
  # Exit 2 keeps it distinguishable from both a pass (0) and a real failure (1).
  if [ "$requested_status" = "MANUAL" ]; then
    echo "" >&2
    echo "Stage $REQUESTED_STAGE is NOT machine-checkable: $requested_note" >&2
    echo "This is not a pass. Paste the stage's own evidence (for Stage 5: the" >&2
    echo "per-module coverage checklists and each script's gate result)." >&2
    plain_words >&2
    exit 2
  fi
  # The stage passes on its own evidence. Last question: was anything decided behind the
  # user's back? This is the project's own state, so unlike protocol staleness it BLOCKS.
  enforce_open_questions "$REQUESTED_STAGE"
  echo ""
  plain_words
fi

exit 0
