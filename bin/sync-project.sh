#!/usr/bin/env bash
# Refreshes the toolkit artifacts that were COPIED into a project (everything referenced
# from the toolkit clone updates by git pull alone — this handles only the copies).
#
# Safe by construction:
#   - intake.md: appends questions that exist in the current template but not in the file.
#     Never rewrites existing answers, and offers — never performs unprompted — a replacement
#     of a template question whose boilerplate is provably untouched (--repair-intake).
#   - bin/ crash net: installs what is MISSING and repairs a lost exec bit. A copy that is
#     byte-for-byte an OLDER toolkit version (proved against the toolkit's own git history,
#     bin/lib/past-stock.sh) is refreshed — nobody edited it, so there is nothing to lose.
#     A locally modified script is REPORTED, never overwritten, unless --upgrade-bin names it
#     (and then the local copy is backed up first). Six of this machine's projects have
#     hand-hardened their exec.sh; a blind-overwrite sync would have destroyed all six.
#     --upgrade-bin is NOT a scoped install: it only lifts that refusal, and the FULL sync
#     below still runs (skills, CLAUDE.md, hooks, tests/e2e, deletions).
#   - --only-bin X [--only-bin Y]: the scoped install. Copies ONLY the named project-bin/
#     scripts into <project>/bin/, prints each file written, and touches nothing else — no
#     section below runs. Same refusal for a locally modified copy (unless --upgrade-bin names
#     it, or --force), and an unknown name exits 1 before anything is written. Field run,
#     issue #390: an "--upgrade-bin exec.sh" install changed 244 tracked files, deleted one,
#     added ~30 and reinstalled the git hooks.
#   - tests/e2e/ engine: same three-way contract as bin/ (missing / unedited older copy /
#     locally modified). --no-refresh turns the middle case back into a report for both.
#   - triage.md: installs it if the project predates the Stage 0 scaffold, refreshes it only
#     while it is still an untouched scaffold, and otherwise KEEPS it. Same contract as the
#     agent stubs below, not the intake one — a triage document has no per-question unit to
#     append to.
#   - agent stubs: refreshes a stub (STUB marker + at least one {{PLACEHOLDER}}) only when it
#     is byte-for-byte a template version the toolkit shipped (bin/lib/past-stock.sh). A stub
#     with local edits — a changed model:/effort: line, a half-filled slot list — is kept and
#     reported (#914). Completed agents are never touched; they get a "review against current
#     template" note instead.
#   - CLAUDE.md baseline routing: report-only (merging prose is an LLM job — see
#     bootstrap-project.md audit mode).
#   - CLAUDE.md written by mxcli init before v0.22: its command tables, lint list, skills
#     index and examples move to docs/mxcli-reference.md (bin/lib/slim-claude-md.sh).
#
# Run after every `git pull` of the toolkit:  bin/sync-project.sh <project-root>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_DIR="$SCRIPT_DIR/../agents"

# THE install manifest — agents and project-bin scripts — lives in ONE file that
# init-project.sh and init-agents.sh read too. It used to be duplicated here, and the
# copies drifted: sync installed review-agent.md + conformance-check.sh + graph-sweep.sh
# and init did not, so a freshly scaffolded project never got them. Add new agents/scripts
# to bin/lib/install-manifest.sh, never to a per-script list.
. "$SCRIPT_DIR/lib/install-manifest.sh"
AGENTS="$MXTK_AGENTS"

# The OTHER thing that was copied into a project and could never be refreshed: the baseline
# skill-routing table inside CLAUDE.local.md. Everything else in this script had at least a
# warning; routing had one too ("add them from README.md"), and a warning nobody can act on
# in one command is how facts-lock.sh reached 1 of 6 projects and agent-roles.md reached 1.
# Now it is rendered from bin/lib/skill-routing.tsv and rewritten IN PLACE between markers.
. "$SCRIPT_DIR/lib/skill-routing.sh"

# Starlark lint rules. Same "missing -> install, drifted -> report, never blind-overwrite"
# contract as the crash net, plus one case the crash net does not have: `mxcli init` can
# silently revert a rule to stock, and the two rules that matter report a clean pass when
# stock. See bin/lib/install-lint-rules.sh for the full classification.
. "$SCRIPT_DIR/lib/install-lint-rules.sh"
. "$SCRIPT_DIR/lib/gitignore-ensure.sh"   # CRLF-safe .gitignore appends

# The intake.md template — the same one init-project.sh writes from. This file used to carry
# its own hand-kept copy of Q9 under a comment reading "MUST stay byte-identical to Q9 in
# bin/init-project.sh's intake heredoc". It did not stay identical: init's Q9 was fixed to
# drop the false-green marker and this copy kept it, so --repair-intake would have written a
# passing marker into a question nobody had asked.
. "$SCRIPT_DIR/lib/intake-template.sh"

# The triage.md template, and the predicate that says whether a project's copy is still an
# untouched scaffold. Same one-copy arrangement, same reason.
. "$SCRIPT_DIR/lib/triage-template.sh"

# The docs/progress/RESUME.md starter — the file every generated entry point tells an agent to
# read FIRST, and which nothing in the toolkit created until 2026-08-20. Same one-copy
# arrangement; see bin/lib/resume-template.sh's header for what was broken.
. "$SCRIPT_DIR/lib/resume-template.sh"
# The CLAUDE.local.md session-start ritual: the short text, and the long one it heals (#288).
. "$SCRIPT_DIR/lib/ritual-template.sh"
# The PROJECT.md "## Change log" section (skills/change-intake.md): same text init-project.sh writes.
. "$SCRIPT_DIR/lib/change-log.sh"
. "$SCRIPT_DIR/lib/register-skeleton.sh"

# Item 3 of wire-agents.sh's stamped block, the one text shared with the in-place repair step
# below (5c) — see that file's header for why it is not typed twice.
. "$SCRIPT_DIR/lib/wiring-item3.sh"
# slim_claude_md: moves a pre-v0.22 mxcli init CLAUDE.md's reference sections out of context.
. "$SCRIPT_DIR/lib/slim-claude-md.sh"

# "Is this copy an unedited older toolkit version?" — the test that lets sections 4 and 4b
# refresh a stale bin/ or tests/e2e/ copy without a flag. See the file's header.
. "$SCRIPT_DIR/lib/past-stock.sh"
TK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# _mxtk_slots: the line-joining placeholder scan is_pure_stub() uses (#926).
. "$SCRIPT_DIR/lib/placeholders.sh"

# copy_kind <toolkit-rel-path> <src> <dst> — classify a project copy that exists:
#   "same", "stock:<date>" (an unedited older toolkit version), or "edited".
# Defined up here because --only-bin (which exits before any section runs) classifies too.
copy_kind() {
  if cmp -s "$2" "$3"; then echo same; return; fi
  # project-bin/X was bin/X before the project-bin split; its older versions live there.
  _ck_when="$(mxtk_past_stock "$TK_ROOT" "$1" "$3" "bin/${1##*/}")" && { echo "stock:$_ck_when"; return; }
  echo edited
}

# Is this agent file an UNTOUCHED stub (safe to overwrite), or completed work?
# Two conditions, both required: it still carries the STUB GENERATED banner AND it still
# has at least one genuinely unfilled {{PLACEHOLDER}}.
#
# {{DOUBLE_BRACE}} is EXCLUDED, and the exclusion is load-bearing. Every agent template
# carries "If any {{DOUBLE_BRACE}} placeholder remains in this file, refuse to proceed" —
# that token is PROSE standing in for "double brace", not an unfilled slot, and it survives
# completion by design. Without the strip, a fully completed 8 KB agent still matched
# `{{[A-Z_]*[^}]*}}`, was judged a pure stub, and was overwritten with the 4.6 KB template.
# Measured: this would have destroyed ~33 KB of finished agent files in one project.
# bin/gate-check.sh's build-ready placeholder scan already carries the same exclusion.
#
# The slot scan joins lines first (_mxtk_slots, bin/lib/placeholders.sh): a per-line grep missed
# mdl-agent's four-line PROJECT_LOCAL_SOURCES_OF_TRUTH slot (#926). "Is a stub" no longer means
# "safe to overwrite" — section 2 also proves the file is a shipped template version (#914).
is_pure_stub() {
  local f="$1"
  grep -q "STUB GENERATED" "$f" || return 1
  local slots
  slots="$(_mxtk_slots "$f")"
  [ -n "$slots" ]
}

DIFF_COMPLETED=0
DRY_RUN=0

# EVERY write in this script must go through one of these. Enforcing --dry-run at each write
# site was tried and failed within a day: sections 1 and 4 honoured it, sections 2, 2b and 2c
# did not, so a run that printed "(--dry-run: nothing will be written)" created 11 agent files
# across 5 real projects. A promise a caller cannot verify is worse than no promise, and a flag
# enforced per-site is one new pass away from lying again.
#
# Usage:  w_to <dst>   — reads stdin, writes the file (truncating)
#         w_app <dst>  — reads stdin, appends
#         w_mkdir <d>  — creates a directory
# Each is a no-op under --dry-run, and each still CONSUMES stdin so pipelines behave identically.
w_to() {
  if [ "$DRY_RUN" -eq 1 ]; then cat >/dev/null; return 0; fi
  cat > "$1"
}
w_app() {
  if [ "$DRY_RUN" -eq 1 ]; then cat >/dev/null; return 0; fi
  cat >> "$1"
}
w_mkdir() {
  [ "$DRY_RUN" -eq 1 ] && return 0
  mkdir -p "$1"
}
STRICT=0
UPGRADE_BIN=""
ONLY_BIN=""
FORCE=0
UPGRADE_LINT=""
REPAIR_INTAKE=0
ADOPT_ROUTING=0
PIN_MODELS=0
NO_REFRESH=0
PROJECT_DIR=""
USAGE="Usage: $0 <project-root> [--diff-completed] [--dry-run] [--strict]
                          [--upgrade-bin <script.sh|all>] [--upgrade-lint-rules <rule.star|all>]
                          [--repair-intake] [--adopt-routing] [--pin-models] [--no-refresh]
       $0 <project-root> --only-bin <script.sh> [--only-bin ...] [--upgrade-bin <script.sh|all>]
                          [--force] [--dry-run] [--no-refresh]"
while [ $# -gt 0 ]; do
  case "$1" in
    --diff-completed) DIFF_COMPLETED=1; shift ;;
    --dry-run)        DRY_RUN=1; shift ;;
    --strict)         STRICT=1; shift ;;
    --repair-intake)  REPAIR_INTAKE=1; shift ;;
    --adopt-routing)  ADOPT_ROUTING=1; shift ;;
    --pin-models)     PIN_MODELS=1; shift ;;
    --no-refresh)     NO_REFRESH=1; shift ;;
    --force)          FORCE=1; shift ;;
    --only-bin)
      shift
      [ $# -gt 0 ] || { echo "--only-bin needs a script name from the toolkit's project-bin/" >&2; exit 1; }
      # One bare name per flag. An empty or space-holding value would split into nothing (and
      # "0 file(s) written", exit 0) or into several names the caller never typed.
      case "$1" in ""|*[[:space:]]*) echo "--only-bin needs ONE script name, got '$1'" >&2; exit 1 ;; esac
      ONLY_BIN="$ONLY_BIN $1"; shift ;;
    --upgrade-bin)
      shift
      [ $# -gt 0 ] || { echo "--upgrade-bin needs a script name or 'all'" >&2; exit 1; }
      # ACCUMULATE, do not assign. This was `UPGRADE_BIN="$1"`, so `--upgrade-bin _common.sh
      # --upgrade-bin exec.sh` silently upgraded only exec.sh and left _common.sh drifted --
      # with no warning, because the drift report is suppressed as soon as UPGRADE_BIN is
      # non-empty. That is the worst possible shape: the one file carrying the Windows mxbuild
      # fix stayed stale while the run looked like it had succeeded. Found 2026-08-26 by
      # actually running the command a workshop prompt was about to hand out.
      UPGRADE_BIN="$UPGRADE_BIN $1"; shift ;;
    --upgrade-lint-rules)
      shift
      [ $# -gt 0 ] || { echo "--upgrade-lint-rules needs a rule file name or 'all'" >&2; exit 1; }
      UPGRADE_LINT="$1"; shift ;;
    -h|--help)
      echo "$USAGE"
      echo
      echo "  (default)          refresh copied artifacts; never touches a completed agent,"
      echo "                     a locally-modified bin/ script, or an edited intake answer"
      echo "  --diff-completed   report-only: show how each COMPLETED agent has diverged from"
      echo "                     its template, in both directions. Nothing is written."
      echo "  --dry-run          report every action that would be taken; write nothing"
      echo "  --strict           exit 3 if any warning was emitted (for CI / gate-check)"
      echo "  --upgrade-bin X    accept the toolkit version of a LOCALLY MODIFIED bin/ crash-net"
      echo "                     script (or 'all'). The project copy is backed up first."
      echo "                     NOT a scoped install: the full sync still runs. To install"
      echo "                     just some scripts, use --only-bin."
      echo "  --only-bin X       copy ONLY project-bin/X into <project>/bin/ (repeatable) and"
      echo "                     nothing else: no skills, CLAUDE.md, hooks, tests or deletions."
      echo "                     A locally modified copy is refused unless --upgrade-bin names"
      echo "                     it or --force is given (backed up first either way)."
      echo "  --force            with --only-bin: overwrite locally modified copies too."
      echo "  --upgrade-lint-rules X  accept the toolkit version of a LOCALLY MODIFIED"
      echo "                     .claude/lint-rules/ rule (or 'all'), backing the copy up first."
      echo "  --repair-intake    accept the offered repair of a stale, still-verbatim intake"
      echo "                     question (see the OFFER printed by a plain run). Only ever"
      echo "                     rewrites boilerplate nobody has edited."
      echo "  --adopt-routing    accept the offered conversion of a hand-written, UNMARKED"
      echo "                     '## Baseline routing' section in CLAUDE.local.md into the"
      echo "                     generated, marked block. The file is backed up first, and"
      echo "                     everything outside that one section is untouched."
      echo "  --pin-models       for a COMPLETED agent whose model: line has drifted from the"
      echo "                     template, rewrite only that line to match. Reported first,"
      echo "                     acted on only with this flag."
      echo "  --no-refresh       do not refresh bin/ and tests/e2e/ copies that are unedited"
      echo "                     older toolkit versions; report them as drift instead."
      exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 1 ;;
    *)  PROJECT_DIR="$1"; shift ;;
  esac
done

if [ -z "$PROJECT_DIR" ]; then
  echo "$USAGE" >&2
  exit 1
fi
if [ -z "$ONLY_BIN" ]; then
  [ "$FORCE" -eq 0 ] || { echo "--force only applies to --only-bin" >&2; exit 1; }
elif [ "$DIFF_COMPLETED$REPAIR_INTAKE$ADOPT_ROUTING$PIN_MODELS" != "0000" ] || [ -n "$UPGRADE_LINT" ]; then
  echo "--only-bin installs bin/ scripts and nothing else; it cannot be combined with" >&2
  echo "--diff-completed, --repair-intake, --adopt-routing, --pin-models or --upgrade-lint-rules." >&2
  exit 1
fi
if [ ! -d "$PROJECT_DIR" ]; then
  echo "Error: project directory does not exist: $PROJECT_DIR" >&2
  exit 1
fi

PROJECT_NAME="$(basename "$(cd "$PROJECT_DIR" && pwd)")"

# --- --only-bin: the scoped install (issue #390) ------------------------------------------
# Everything is decided before anything is written: an unknown name or a refused overwrite
# exits 1 with the project untouched. bin/ is <project-root>/bin on both layouts (single-tree,
# and two-tree with the .mpr under app/) — the same place the crash-net section writes.
# Names must be in the install manifest ($MXTK_PROJECT_BIN): a file that sits in project-bin/
# but is deliberately not installed (MXTK_PROJECT_BIN_NOINSTALL) is refused like any other.
# The full sync's refresh hold applies too: an unedited older copy is NOT refreshed on top of a
# hand-edited bin/_common.sh unless --upgrade-bin names it (or all) or --force is given.
# `set -f` while splitting the name lists: `--only-bin '*'` must never glob into the cwd.
if [ -n "$ONLY_BIN" ]; then
  OB_SRC="$TK_ROOT/project-bin"
  OB_DST="$PROJECT_DIR/bin"
  ob_wired=0
  for m in bin PROJECT.md intake.md CLAUDE.local.md; do [ -e "$PROJECT_DIR/$m" ] && ob_wired=1; done
  [ "$ob_wired" -eq 1 ] || { echo "Error: $PROJECT_DIR has no PROJECT.md, intake.md, CLAUDE.local.md or bin/ — not a wired project. Nothing written." >&2; exit 1; }
  ob_err=0; ob_plan=""; ob_hold=""
  if [ "$NO_REFRESH" -eq 0 ] && [ -f "$OB_DST/_common.sh" ] && [ -f "$OB_SRC/_common.sh" ] \
     && [ "$(copy_kind project-bin/_common.sh "$OB_SRC/_common.sh" "$OB_DST/_common.sh")" = edited ]; then
    ob_hold="_common.sh"
  fi
  set -f
  for s in $ONLY_BIN; do
    case "$s" in */*|.*|"") echo "Error: --only-bin takes a bare file name from project-bin/, got '$s'" >&2; ob_err=1; continue ;; esac
    src="$OB_SRC/$s"; dst="$OB_DST/$s"
    if [ ! -f "$src" ]; then echo "Error: no such script in the toolkit's project-bin/: $s" >&2; ob_err=1; continue; fi
    case " $MXTK_PROJECT_BIN " in *" $s "*) ;; *)
      case " $MXTK_PROJECT_BIN_NOINSTALL " in
        *" $s "*) echo "Error: $s is deliberately not installed into projects (MXTK_PROJECT_BIN_NOINSTALL in bin/lib/install-manifest.sh)" >&2 ;;
        *)        echo "Error: $s is not in the install manifest (MXTK_PROJECT_BIN in bin/lib/install-manifest.sh)" >&2 ;;
      esac
      ob_err=1; continue ;;
    esac
    if [ ! -f "$dst" ]; then ob_plan="$ob_plan install:$s"; continue; fi
    kind="$(copy_kind "project-bin/$s" "$src" "$dst")"
    if [ "$kind" = same ]; then ob_plan="$ob_plan same:$s"; continue; fi
    if [ "$FORCE" -eq 1 ] || case " $UPGRADE_BIN " in *" all "*|*" $s "*) true ;; *) false ;; esac; then
      ob_plan="$ob_plan upgrade:$s"; continue
    fi
    if [ "${kind#stock:}" != "$kind" ]; then
      if [ "$NO_REFRESH" -eq 0 ] && { [ -z "$ob_hold" ] || [ "$s" = "$ob_hold" ]; }; then
        ob_plan="$ob_plan refresh:$s"; continue
      fi
      if [ -n "$ob_hold" ] && [ "$NO_REFRESH" -eq 0 ]; then
        echo "⚠️  OUTDATED (unedited): bin/$s is an older toolkit copy of ${kind#stock:}, NOT refreshed: bin/$ob_hold is" >&2
        echo "   locally edited and $s depends on it. Accept both together: $0 $PROJECT_DIR --upgrade-bin all" >&2
        echo "   Scoped: $0 $PROJECT_DIR --only-bin $ob_hold --only-bin $s --upgrade-bin $ob_hold --upgrade-bin $s" >&2
      else
        echo "Refused: OUTDATED (unedited): bin/$s is an older toolkit copy of ${kind#stock:} and --no-refresh keeps it." >&2
        echo "   Upgrade it (nothing local to lose): $0 $PROJECT_DIR --only-bin $s --upgrade-bin $s" >&2
      fi
    else
      echo "Refused: bin/$s is LOCALLY MODIFIED. See what differs:  diff -u $src $dst" >&2
      echo "   Accept the toolkit version (your copy is backed up): add --upgrade-bin $s (or --force)" >&2
    fi
    ob_err=1
  done
  set +f
  [ "$ob_err" -eq 0 ] || { echo "--only-bin: nothing written." >&2; exit 1; }
  echo "=== Scoped bin/ install for $PROJECT_DIR (--only-bin; nothing else is touched) ==="
  [ -d "$OB_DST" ] || w_mkdir "$OB_DST"
  ob_n=0
  set -f
  for item in $ob_plan; do
    act="${item%%:*}"; s="${item#*:}"; src="$OB_SRC/$s"; dst="$OB_DST/$s"
    if [ "$act" = same ]; then
      if [ -x "$src" ] && [ ! -x "$dst" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then echo "Would repair exec bit: bin/$s"; else chmod +x "$dst"; echo "Repaired exec bit: bin/$s"; fi
        ob_n=$((ob_n + 1))
      else
        echo "Unchanged: bin/$s (already the toolkit version)"
      fi
      continue
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
      if [ "$act" = upgrade ]; then
        echo "Would upgrade: bin/$s — local copy would be backed up first (bin/$s.local-<timestamp>)"
        ob_n=$((ob_n + 2))
      else
        echo "Would write: bin/$s ($act)"; ob_n=$((ob_n + 1))
      fi
      continue
    fi
    if [ "$act" = upgrade ]; then
      bak="$dst.local-$(date +%Y%m%d%H%M%S)"
      cp "$dst" "$bak"; chmod -x "$bak"
      echo "Wrote: bin/$(basename "$bak") (backup of your locally modified copy)"
      ob_n=$((ob_n + 1))
    fi
    cp "$src" "$dst"
    if [ -x "$src" ]; then chmod +x "$dst"; fi
    echo "Wrote: bin/$s ($act)"
    ob_n=$((ob_n + 1))
  done
  set +f
  echo "--only-bin: $ob_n file(s) $( [ "$DRY_RUN" -eq 1 ] && echo 'would be written' || echo 'written'); nothing else was touched."
  exit 0
fi

# --- 0. --diff-completed: the reverse path ----------------------------------------------
# Sync only ever flowed downhill. A completed agent was cut off from its template in BOTH
# directions: the project never saw template improvements, and the toolkit never saw what
# the project learned. The old code said "review it manually if the template changed",
# which nobody can act on without knowing WHAT changed. This makes that concrete.
#
# Report-only, always. Promotion is a human decision, per the toolkit's own rule that work
# lands in a project first and moves upstream only on explicit instruction.
if [ "$DIFF_COMPLETED" -eq 1 ]; then
  echo "=== Completed-agent divergence for $PROJECT_DIR ==="
  echo "Report-only; nothing is written."
  echo
  AGENT_DIR="$PROJECT_DIR/.claude/agents"
  if [ ! -d "$AGENT_DIR" ]; then
    echo "No .claude/agents/ here — nothing to compare."
    exit 0
  fi
  any=0
  for a in $AGENTS; do
    src="$TEMPLATE_DIR/$a"
    dst="$AGENT_DIR/$a"
    [ -f "$src" ] && [ -f "$dst" ] || continue
    # Pure stubs are handled by the normal sync path; only completed agents are interesting.
    if is_pure_stub "$dst"; then
      continue
    fi
    any=1
    TMPL=$(mktemp "${TMPDIR:-/tmp}/synctmpl.XXXXXX") || exit 2
    sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" > "$TMPL"
    tonly=$(diff "$TMPL" "$dst" | grep -c '^<' || true)
    ponly=$(diff "$TMPL" "$dst" | grep -c '^>' || true)
    echo "--- $a"
    echo "    $tonly line(s) only in TEMPLATE  → this project may be missing a template improvement"
    echo "    $ponly line(s) only in PROJECT   → candidate for promotion upstream"
    if [ "$tonly" -gt 0 ] || [ "$ponly" -gt 0 ]; then
      # `|| true` is load-bearing: diff exits 1 whenever it finds differences, which under
      # `set -e` + `pipefail` killed the loop after the FIRST diverging agent. The report
      # looked fine — it just silently stopped at 1 of 5.
      diff -u --label "template/$a" "$TMPL" --label "project/$a" "$dst" | sed 's/^/      /' || true
    fi
    rm -f "$TMPL"
    echo
  done
  [ "$any" -eq 1 ] || echo "No completed agents — all still pure stubs."
  echo "Placeholder-substitution noise is expected on project-fact lines (glossary, paths,"
  echo "commands). What matters is PROTOCOL that exists on one side only."
  exit 0
fi

echo "=== Toolkit sync for $PROJECT_DIR ==="
# Which toolkit release is this clone on? Releases are v-tags on master (CHANGELOG.md, top);
# a bug report can then say "on v2026.09.22-3" instead of a sha nobody can place.
if TK_REL="$(git -C "$SCRIPT_DIR/.." describe --tags --match 'v*' 2>/dev/null)"; then
  echo "Toolkit release: $TK_REL"   # vYYYY.MM.DD exact; vYYYY.MM.DD-N-g<sha> = N commits past it
else
  echo "Toolkit release: none tagged yet (commit $(git -C "$SCRIPT_DIR/.." rev-parse --short HEAD 2>/dev/null || echo '?'))"
fi
# Prefix every would-be-action line under --dry-run. Without it the run printed "Created: …"
# in the past tense for files it had not created — indistinguishable from a real sync in a log.
DRY=""
[ "$DRY_RUN" -eq 1 ] && { DRY="[dry-run] would be — "; echo "(--dry-run: nothing will be written)"; }
CHANGES=0
WARNINGS=0

# Every warning goes through here. Before this, a warning printed and the script still exited 0
# AND still closed with "All copied artifacts up to date" — the caller could not tell a clean
# sync from a broken one.
warn() {
  WARNINGS=$((WARNINGS + 1))
  echo "⚠️  $1"; shift
  while [ $# -gt 0 ]; do echo "   $1"; shift; done
}

# --- 1. intake.md: add questions this file lacks, and OFFER to repair stale boilerplate --
# Absence is not the only failure mode. Projects scaffolded before 12828e4 carry a Q9 whose
# body has neither an "Answered" nor an "Unverified — how to verify" line, so gate-check.sh's
# Stage P check fails on the toolkit's own scaffold — forever, because an absence-only guard
# (`! grep -q "^## 9\."`, testing the HEADING when 12828e4 changed the BODY) can add a missing
# question but can never repair a stale one.
#
# Repair is OFFERED, never forced, and only when the section is still the untouched pre-fix
# boilerplate (byte-identical — the same criterion gate-check.sh's hint uses before it names
# this command). If the user has written anything of their own there, we say so and stop:
# silently rewriting an answered intake question is data loss, and the stale text reads enough
# like an answer that someone may well have edited it into one.
#
# MUST stay byte-identical to Q9 in bin/init-project.sh's intake heredoc. It used to open with
# "Unverified — how to verify: ...", which gate-check ACCEPTS as an answer — so --repair-intake
# would have written a passing marker into a question nobody had asked, and appending a missing
# Q9 (below) shipped the same false-green. See the long comment in init-project.sh.
q9_current_text() {
  mxtk_intake_question_section 'Interview mode: attended (default) or unattended?'
}

# Byte-for-byte the pre-12828e4 body. MUST stay identical to gate-check.sh's function of the
# same name: that one decides whether to PRINT the hint, this one decides whether to ACT on it.
# If they drift, the gate points at a command that refuses.
q9_stale_scaffold_text() {
  cat <<'EOF'
## 9. Interview mode: attended (default) or unattended?

Attended unless the user explicitly says otherwise. Attended = every gate question is asked
in chat and the agent waits for the answer. Unattended (opt-in only) = recommended options
are applied as ASSUMED and questions are logged in PROJECT.md for later reconciliation.
EOF
}
# Print section "## 9." up to the next "## " heading, trailing blank lines stripped.
q9_section() {
  awk '/^## 9\./{insec=1} insec && /^## /&&!/^## 9\./{insec=0} insec{print}' "$1" \
    | awk '{a[NR]=$0} END{last=NR; while(last>0 && a[last]~/^[ \t]*$/) last--; for(i=1;i<=last;i++) print a[i]}'
}

# Grade the file gate-check.sh grades. Root first, then the documented analysis/<name>/ layout —
# otherwise the hint gate-check prints ("sync-project.sh <dir> --repair-intake") lands on a
# project where sync says "no intake.md" and the user has no path from the tool to the cause.
INTAKE=""
for cand in "$PROJECT_DIR/intake.md" "$PROJECT_DIR"/analysis/*/intake.md "$PROJECT_DIR/analysis/intake.md"; do
  [ -f "$cand" ] || continue
  if [ -z "$INTAKE" ]; then
    INTAKE="$cand"
  elif ! cmp -s "$INTAKE" "$cand"; then
    INTAKE="AMBIGUOUS"
    break
  fi
done

if [ "$INTAKE" = "AMBIGUOUS" ]; then
  warn "two different intake.md files exist under $PROJECT_DIR — gate-check.sh refuses to grade" \
       "either, and this script will not guess which one to repair. Delete or merge the stale" \
       "copy (the analysis/<name>/ one is normally the live one), then re-run."
elif [ -n "$INTAKE" ]; then
  if ! grep -q "^## 9\." "$INTAKE"; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "Would update: $INTAKE — append Q9 (interview mode)."
    else
      printf '\n' >> "$INTAKE"
      q9_current_text >> "$INTAKE"
      echo "Updated: $INTAKE — appended Q9 (interview mode). Answer it this session."
    fi
    CHANGES=$((CHANGES + 1))
  elif ! grep -q -- 'Answered\|Unverified' <<<"$(q9_section "$INTAKE")"; then
    # Present, but ungradeable by gate-check's Stage P check.
    Q9_TMP=$(mktemp "${TMPDIR:-/tmp}/q9sec.XXXXXX") || exit 2
    Q9_REF=$(mktemp "${TMPDIR:-/tmp}/q9ref.XXXXXX") || exit 2
    q9_section "$INTAKE" > "$Q9_TMP"

    # Q9 stopped carrying a marker on purpose: the CURRENT template is unanswered by design, so
    # that a generated scaffold cannot pass Stage P. Recognise that case first and say nothing
    # alarming — it is the expected state of a project whose interview has not happened yet.
    # Without this branch every freshly-scaffolded project drew the "text has been edited, NOT
    # touching it" warning below, which is both false and --strict-failing.
    # An earlier template's Q9 (body still opening "_Not yet asked._") is the same state: the
    # 2026-10-14 body rewrite (steering|assist|auto) must not turn every untouched scaffold
    # into the "edited, NOT touching it" warning below.
    q9_current_text > "$Q9_REF"
    if cmp -s "$Q9_TMP" "$Q9_REF" \
       || grep -q -- '^_Not yet asked\._' <<<"$(sed -n '2,$p' "$Q9_TMP" | grep -v '^[[:space:]]*$' | head -1)"; then
      echo "Note: $INTAKE Q9 is the unanswered template text — Stage P will FAIL until"
      echo "      the kickoff interview happens. That is correct; nothing to repair."

    elif q9_stale_scaffold_text > "$Q9_REF"; cmp -s "$Q9_TMP" "$Q9_REF"; then
      if [ "$REPAIR_INTAKE" -eq 1 ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
          echo "Would repair: $INTAKE — Q9 replaced with the current template text."
        else
          Q9_NEW=$(mktemp "${TMPDIR:-/tmp}/q9new.XXXXXX") || exit 2
          q9_current_text > "$Q9_NEW"
          AWK_OUT=$(mktemp "${TMPDIR:-/tmp}/intake.XXXXXX") || exit 2
          # BSD awk (stock macOS) rejects a newline inside -v ("awk: newline in string"), so the
          # replacement text is streamed from a file rather than passed as a variable. GNU awk
          # accepts the naive form — this breaks only on the target platform.
          awk -v repl="$Q9_NEW" '
            /^## 9\./ { insec=1; while ((getline l < repl) > 0) print l; close(repl); next }
            insec && /^## / { insec=0 }
            insec { next }
            { print }' "$INTAKE" > "$AWK_OUT"
          cat "$AWK_OUT" > "$INTAKE"
          rm -f "$Q9_NEW" "$AWK_OUT"
          echo "Repaired: $INTAKE — Q9 replaced with the current template text (it was untouched"
          echo "          pre-12828e4 boilerplate that could never pass gate-check's Stage P)."
        fi
        CHANGES=$((CHANGES + 1))
      else
        echo "OFFER: intake.md Q9 is the pre-12828e4 boilerplate — it has no 'Answered' or"
        echo "       'Unverified — how to verify' line, so gate-check.sh <dir> P can never pass."
        echo "       The text is untouched, so replacing it loses nothing. Accept with:"
        echo "         $0 $PROJECT_DIR --repair-intake"
      fi
    else
      warn "$INTAKE Q9 has no 'Answered'/'Unverified — how to verify' line, so Stage P will" \
           "FAIL — but the text has been edited, so this may be a real answer. NOT touching it." \
           "Prefix your answer with 'Answered (verified by inspection):'."
    fi
    rm -f "$Q9_TMP" "$Q9_REF"
  fi

  # --- questions the CURRENT template asks that this intake never did ---------------------
  #
  # The kickoff set was rewritten on 2026-08-19: four of the nine questions were things the
  # agent could derive for itself (which source folder, which Mendix version, fresh-or-
  # continuation, stray documents), and the ones that actually decide how the pipeline runs —
  # the ENTRY MODE above all — were asked nowhere gate-check could see. Projects scaffolded
  # before that keep the old nine, so a migration and a greenfield build sit in the same
  # workspace having answered different questions, and nothing says so.
  #
  # WHY THIS REPORTS RATHER THAN ACTS. Appending an unanswered question flips Stage P from
  # PASS to FAIL. That is HONEST — the project genuinely never answered it — but a sync is
  # something people run after every toolkit `git pull`, and having that silently fail the
  # kickoff gate of a project at Stage 4 is the kind of surprise that gets a tool routed
  # around instead of fixed. So it follows the same contract as every other drift this script
  # finds: say what is missing, print the exact command to accept it, change nothing.
  #
  # Matching is on the question TEXT, not its number. "Are there licence/security constraints
  # on storing this client's source in this workspace?" was Q2 and is now Q6, word for word; a
  # number-sensitive comparison would call it missing and append a duplicate of a question the
  # user has already answered.
  #
  # Appended questions continue from the highest number present — they do NOT renumber, and in
  # particular Q9 does not move. "## 9." is the hardcoded locator for the interview-mode
  # question in gate-check.sh, in this script, and in four places across tests/wave2/; a
  # repaired old project ends up numbered 1-9 then 10+, which is untidy and correct, in that
  # order of priority.
  MISSING_Q=""
  MISSING_N=0
  while IFS= read -r _q; do
    [ -n "$_q" ] || continue
    if ! grep -Fxq -- "$_q" <<<"$(sed -n 's/^## [0-9][0-9]*\. //p' "$INTAKE")"; then
      MISSING_Q="$MISSING_Q$_q
"
      MISSING_N=$((MISSING_N + 1))
    fi
  done <<MXTK_Q_EOF
$(mxtk_intake_question_texts)
MXTK_Q_EOF

  if [ "$MISSING_N" -gt 0 ]; then
    if [ "$REPAIR_INTAKE" -eq 1 ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "Would update: $INTAKE — append $MISSING_N question(s) from the current template."
      else
        _next=$(sed -n 's/^## \([0-9][0-9]*\)\..*/\1/p' "$INTAKE" | sort -n | tail -1)
        [ -n "$_next" ] || _next=0
        while IFS= read -r _q; do
          [ -n "$_q" ] || continue
          _next=$((_next + 1))
          printf '\n' >> "$INTAKE"
          mxtk_intake_question_section "$_q" \
            | sed "1s/^## [0-9][0-9]*\. /## $_next. /" >> "$INTAKE"
          printf '\n' >> "$INTAKE"
        done <<MXTK_APPEND_EOF
$MISSING_Q
MXTK_APPEND_EOF
        echo "Updated: $INTAKE — appended $MISSING_N question(s) from the current template,"
        echo "         numbered from $((_next - MISSING_N + 1)). Existing answers untouched."
        echo "         Stage P now FAILS until these are answered. That is the point: they were"
        echo "         never asked, and until today nothing in the gate could tell."
      fi
    else
      echo "Note: $INTAKE predates the current kickoff question set — $MISSING_N question(s)"
      echo "      the template now asks were never asked here:"
      printf '%s' "$MISSING_Q" | sed 's/^/        - /'
      echo "      Your existing answers are fine and would not be touched. Appending these will"
      echo "      make Stage P FAIL until they are answered — honest, but it is your call:"
      echo "         $0 $PROJECT_DIR --repair-intake"
    fi
  fi
else
  echo "Note: no intake.md — run bin/init-project.sh first if this project uses the pipeline."
fi

# --- 1b. triage.md: install if missing, refresh only an UNTOUCHED scaffold ----------------
# Deliberately the agent-stub contract (section 2 below), not the intake contract (section 1).
#
# intake.md is APPENDED to question by question, because its unit is a question and a project
# may legitimately have answered eight of nine. triage.md has no such unit: it is one document
# whose sections are cross-referenced, and merging a new Coverage Matrix header into a filled-in
# one is an LLM job, not a sed job. So: missing -> install; still-pristine scaffold -> refresh
# wholesale; touched -> KEEP and report, exactly as a completed agent is kept.
#
# mxtk_triage_is_pristine() (bin/lib/triage-template.sh) is the marker+placeholder test that
# is_pure_stub() uses for agents. It lives beside the template so the two cannot drift.
#
# Installed at the PROJECT ROOT, which is where init-project.sh writes it and the first of the
# two locations gate-check.sh's resolve_stage_file() looks. If this project keeps its Stage 0
# source under analysis/<name>/ instead, that copy is found first by the human and this one
# would be a second, differing triage.md — which check_stage_0 refuses as AMBIGUOUS. So a
# nested copy suppresses the install rather than racing it.
TRIAGE="$PROJECT_DIR/triage.md"
TRIAGE_NESTED=""
for _t in "$PROJECT_DIR"/analysis/*/triage.md; do
  # `|| true`: with no match the glob stays literal, the test fails, and the for loop's exit
  # status becomes the failing test's — which under `set -e` would abort the whole sync.
  [ -f "$_t" ] && TRIAGE_NESTED="$_t" || true
done
if [ -n "$TRIAGE_NESTED" ] && [ ! -f "$TRIAGE" ]; then
  echo "Kept: $TRIAGE_NESTED is this project's Stage 0 triage — not adding a second copy at the root."
elif [ ! -f "$TRIAGE" ]; then
  mxtk_triage_template | w_to "$TRIAGE"
  echo "${DRY:-}Created: triage.md (Stage 0 scaffold — new since this project was scaffolded)"
  CHANGES=$((CHANGES + 1))
elif git -C "$PROJECT_DIR" rev-parse --git-dir >/dev/null 2>&1 \
     && [ -n "$(git -C "$PROJECT_DIR" status --porcelain -- "$TRIAGE" 2>/dev/null)" ]; then
  # Belt to the predicate's braces, and deliberately NOT a fourth condition inside it.
  #
  # mxtk_triage_is_pristine() infers "has a human touched this?" from template scaffolding the
  # template itself tells the filler to KEEP. That inference has now been wrong three times, each
  # fix narrowing the guess rather than replacing it: the {{DOUBLE_BRACE}} false positive
  # (~33 KB of finished agent files), the unstripped one-line header (2026-08-20), and the
  # two-line header plus the swallowed -FILLED suffix (2026-09-08, which destroyed 73 lines of a
  # signed-off Stage 0 and was recovered only because the project had committed it).
  #
  # Git knows the answer without parsing anything. A file with uncommitted local changes has been
  # worked on, whatever the placeholder syntax says, so refuse before the predicate is consulted.
  # Cheap, and it fails in the safe direction: the cost of a false KEEP is one stale scaffold the
  # next line tells you how to refresh; the cost of a false REFRESH is a destroyed gate artifact.
  echo "Kept: triage.md has uncommitted local changes — not overwritten, whatever the scaffold"
  echo "      markers say. Commit or stash them if you do want the new template:"
  echo "      git -C \"$PROJECT_DIR\" checkout -- triage.md   # discard local work, then re-run sync"
elif mxtk_triage_is_pristine "$TRIAGE"; then
  if ! mxtk_triage_template | cmp -s - "$TRIAGE"; then
    mxtk_triage_template | w_to "$TRIAGE"
    echo "${DRY:-}Refreshed: triage.md (was an untouched scaffold; template has changed)"
    CHANGES=$((CHANGES + 1))
  fi
else
  echo "Kept: triage.md has been worked on — not overwritten. Re-read skills/source-triage.md if the toolkit moved."
fi

# --- 2. Agent stubs: refresh pure stubs, report completed ones --------------------------
AGENT_DIR="$PROJECT_DIR/.claude/agents"
if [ -d "$AGENT_DIR" ]; then
  for a in $AGENTS; do
    src="$TEMPLATE_DIR/$a"
    [ -f "$src" ] || { echo "Error: template missing: $src" >&2; continue; }
    dst="$AGENT_DIR/$a"
    if [ ! -f "$dst" ]; then
      sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | w_to "$dst"
      if grep -q "$MXTK_OWN_MARKER" "$src" && [ "$DRY_RUN" -eq 0 ]; then mxtk_own_record "$AGENT_DIR" "$a"; fi
      echo "${DRY:-}Created: .claude/agents/$a (new since this project was scaffolded)"
      CHANGES=$((CHANGES + 1))
    elif is_pure_stub "$dst"; then
      # A stub — but "still has a slot" does not mean "nobody touched it" (#914): a hand-set
      # model:/effort: line or a half-filled slot list keeps both the banner and a slot, and the
      # old test overwrote that work on every run. Refresh only a file that is byte-for-byte a
      # template version the toolkit shipped; anything else is the project's and is kept.
      if sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | cmp -s - "$dst"; then
        :
      elif _stub_when="$(mxtk_past_stock_rendered "$TK_ROOT" "agents/$a" "$dst" "$PROJECT_NAME")"; then
        sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | w_to "$dst"
        echo "${DRY:-}Refreshed: .claude/agents/$a (unedited stub from the toolkit of $_stub_when; differs from the current template)"
        CHANGES=$((CHANGES + 1))
      else
        echo "Kept: .claude/agents/$a is a stub that is not provably an unedited template version (local edits, or toolkit history unavailable: a zip or shallow clone) — not refreshed; delete it and re-run sync to take the current template"
      fi
    elif grep -q "$MXTK_OWN_MARKER" "$src" && grep -q "$MXTK_OWN_MARKER" "$dst" \
         && { mxtk_own_unchanged "$AGENT_DIR" "$a" \
              || { ! grep -q "^$a " "$AGENT_DIR/.toolkit-owned" 2>/dev/null \
                   && sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | cmp -s - "$dst"; }; }; then
      # Toolkit-owned, no slots, byte-identical to what was installed (or to today's template when
      # nothing was recorded yet): refresh it. A hand edit breaks the checksum and lands in the
      # branch below instead.
      if ! sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | cmp -s - "$dst"; then
        sed "s/{{PROJECT}}/$PROJECT_NAME/g" "$src" | w_to "$dst"
        echo "${DRY:-}Refreshed: .claude/agents/$a (toolkit-owned and unchanged since install; template has changed)"
        CHANGES=$((CHANGES + 1))
      fi
      if [ "$DRY_RUN" -eq 0 ]; then mxtk_own_record "$AGENT_DIR" "$a"; fi
    else
      echo "Kept: .claude/agents/$a is completed — see what diverged with: $0 $PROJECT_DIR --diff-completed"
      MODEL_DST="$(grep -m1 '^model:' "$dst" 2>/dev/null || true)"
      MODEL_SRC="$(grep -m1 '^model:' "$src" 2>/dev/null || true)"
      if [ -n "$MODEL_SRC" ] && [ -n "$MODEL_DST" ] && [ "$MODEL_DST" != "$MODEL_SRC" ]; then
        if [ "$PIN_MODELS" -eq 1 ]; then
          OLD_VAL="${MODEL_DST#model: }"
          NEW_VAL="${MODEL_SRC#model: }"
          PIN_TMP="$(mktemp "${TMPDIR:-/tmp}/pinmodel.XXXXXX")" || exit 2
          awk -v newline="$MODEL_SRC" '
            /^model:/ && !done { print newline; done=1; next }
            { print }
          ' "$dst" > "$PIN_TMP"
          cat "$PIN_TMP" | w_to "$dst"
          rm -f "$PIN_TMP"
          echo "${DRY:-}Pinned: .claude/agents/$a model: $OLD_VAL → $NEW_VAL"
          CHANGES=$((CHANGES + 1))
        else
          echo "  Model drift: .claude/agents/$a pins '$MODEL_DST', template pins '$MODEL_SRC' — re-pin with: $0 $PROJECT_DIR --pin-models"
        fi
      fi
    fi
  done
else
  echo "Note: no .claude/agents/ here — run bin/init-agents.sh $PROJECT_DIR if sessions run from this directory."
fi
# Name the slots still unfilled (#211). Informational, not a warning: a stub is MEANT to stay
# unfilled until its stage starts (agent-roles.md), so --strict must not fail an early-stage
# project on it. What it must not be is invisible — bin/status.sh carries the same count.
. "$SCRIPT_DIR/lib/placeholders.sh"
_ph="$(mxtk_placeholders "$AGENT_DIR"/*.md "$PROJECT_DIR/CLAUDE.local.md")"
if [ -n "$_ph" ]; then
  echo "Unfilled agent slots: $(mxtk_placeholder_total "$AGENT_DIR"/*.md "$PROJECT_DIR/CLAUDE.local.md") — complete each stub when its stage starts (agent-roles.md):"
  printf '%s\n' "$_ph" | while IFS="$(printf '\t')" read -r _f _n _names; do
    echo "  ${_f#"$PROJECT_DIR"/}: $_n — $_names"
  done
fi

CL="$PROJECT_DIR/CLAUDE.local.md"
TOOLKIT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# --- 2a2. Stale toolkit clone: report only, never fetch on the user's behalf ------------
# WHY (2026-09-16). A project session running against a toolkit clone that is not on `master`,
# or is behind origin/master, keeps re-stamping a rule master has already replaced — the real
# incident: a stale branch kept a pre-2026-09-16 wording alive across synced projects after
# master had moved past it. This only compares what the clone already has on disk; it never
# runs `git fetch`, so it costs nothing offline and never surprises anyone with network I/O.
# MXTK_SYNC_SKIP_CLONE_CHECK=1 skips this block entirely — for this toolkit's own test suite,
# which runs sync-project.sh FROM a feature-branch checkout of itself (every warning would be
# a permanent false positive there, never a signal about the PROJECT under test). Real users
# never set this; leave it unset so the check stays on by default.
if [ "${MXTK_SYNC_SKIP_CLONE_CHECK:-}" = "1" ]; then
  :
else
  _TK_BRANCH="$(git -C "$TOOLKIT_ROOT" branch --show-current 2>/dev/null || true)"
  if [ -n "$_TK_BRANCH" ] && [ "$_TK_BRANCH" != "master" ]; then
    warn "Toolkit clone ($TOOLKIT_ROOT) is on branch '$_TK_BRANCH', not master — this sync may be reading rules master has already replaced."
  elif [ -n "$_TK_BRANCH" ]; then
    _TK_BEHIND="$(git -C "$TOOLKIT_ROOT" rev-list --count "HEAD..origin/master" 2>/dev/null || true)"
    if [ -z "$_TK_BEHIND" ]; then
      echo "Toolkit clone: on master; could not compare against origin/master (no network / no such ref here)."
    elif [ "$_TK_BEHIND" != "0" ]; then
      warn "Toolkit clone ($TOOLKIT_ROOT) is $_TK_BEHIND commit(s) behind origin/master — git pull --ff-only before trusting this sync."
    fi
  fi
fi

# --- 2a3. mxcli-init prose: swap the ask-every-time exec example for the auto default ---
# WHY (2026-09-16). `mxcli init` stamps a Communication Style section into every project's
# CLAUDE.md with an instruction to execute "silently" only "after the user approves", and an
# example ending "> Shall I go ahead?" — both captured verbatim from a real `mxcli init`
# CLAUDE.md, 2026-09-16 (no project name attached, prose only). That predates this toolkit's
# exec-approval knob and describes exactly the ask-every-time ritual the knob now defaults
# away from. Exact full-line match only, via awk (never sed — these lines carry backticks and
# a leading `>`, exactly the characters sed delimiters collide with), so a project that has
# already edited either line by hand is left alone rather than half-patched.
_ci_rewrite_line() {   # $1=file  $2=old-line  $3=new-line
  f="$1"; old="$2"; new="$3"
  grep -qF -- "$old" "$f" 2>/dev/null || return 1
  [ "$DRY_RUN" -eq 1 ] && return 0
  _tmp="$(mktemp "${TMPDIR:-/tmp}/cirw.XXXXXX")" || return 1
  awk -v old="$old" -v new="$new" '{ if ($0 == old) { print new } else { print } }' "$f" > "$_tmp" && cat "$_tmp" > "$f"
  rm -f "$_tmp"
  return 0
}
f="$PROJECT_DIR/CLAUDE.md"
if [ -f "$f" ]; then
  _CI_OLD1='- After the user approves, write the MDL to a script file, validate it, and execute it silently.'
  _CI_NEW1='- Unless exec approval resolves to `ask` (`bin/exec-approval.sh <project-root>`), write the MDL to a script file, validate it, execute it through `bin/exec.sh`, and report what ran — no approval round-trip.'
  _CI_OLD2='> Shall I go ahead?'
  _CI_NEW2='> Running it now through bin/exec.sh (exec approval: auto — say "ask before exec" to switch).'
  _ci_hit=0
  _ci_rewrite_line "$f" "$_CI_OLD1" "$_CI_NEW1" && _ci_hit=1
  _ci_rewrite_line "$f" "$_CI_OLD2" "$_CI_NEW2" && _ci_hit=1
  if [ "$_ci_hit" -eq 1 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "Would rewrite: CLAUDE.md Communication Style — ask-every-time exec example replaced with the exec-approval auto default"
    else
      echo "Rewrote: CLAUDE.md Communication Style — ask-every-time exec example replaced with the exec-approval auto default."
    fi
    CHANGES=$((CHANGES + 1))
  fi
fi

# --- 2a4. CLAUDE.md: move a pre-v0.22 mxcli init file's reference sections out of context ---
# The one structural edit sync makes to CLAUDE.md, and only to a file carrying mxcli's own
# pre-v0.22 signature heading: those sections are mxcli's text, not the project's, and they
# are moved (to docs/mxcli-reference.md, original backed up), never deleted. Why and the
# bench evidence: bin/lib/slim-claude-md.sh header.
if slim_claude_md_needed "$PROJECT_DIR"; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would slim: CLAUDE.md — pre-v0.22 mxcli reference sections ($(wc -c < "$PROJECT_DIR/CLAUDE.md" | tr -d ' ') bytes, loaded on every call) move to docs/mxcli-reference.md"
    CHANGES=$((CHANGES + 1))
  elif slim_claude_md "$PROJECT_DIR"; then
    CHANGES=$((CHANGES + 1))
  fi
fi

# --- 2b. CLAUDE.local.md: append the session-start ritual if this project predates it ---
if [ -f "$CL" ] && ! grep -q "Session-start ritual" "$CL"; then
  { printf '\n'; mxtk_ritual_new "$TOOLKIT_ROOT"; } | w_app "$CL"
  echo "Updated: CLAUDE.local.md — appended the session-start ritual."
  CHANGES=$((CHANGES + 1))
fi
# --- 2b1. CLAUDE.local.md: replace the long pre-#288 ritual with the short one -----------------
# The old section re-explained the protocol-ack procedure on every turn of the main session and
# of every subagent; gate-check.sh prints that procedure in the notice it shows when an update is
# actually waiting. Exact whole-section match only (bin/lib/ritual-template.sh), so a section
# anyone edited by hand is left alone.
if mxtk_ritual_heal "$CL" "$DRY_RUN"; then
  echo "${DRY:-}Rewrote: CLAUDE.local.md session-start ritual — the short version (main session only; the ack procedure now comes from gate-check's own notice)."
  CHANGES=$((CHANGES + 1))
fi
# --- 2b0. PROJECT.md without the register's structure (hand-written before init; field run,
# 2026-11): append the missing sections from the one template (bin/lib/register-skeleton.sh),
# loudly, never touching what is there. Runs before the Toolkit-commit line below, so a register
# that gets the Current-stage section here does not also get a second commit line.
if [ -f "$PROJECT_DIR/PROJECT.md" ] && [ -n "$(mxtk_register_missing "$PROJECT_DIR/PROJECT.md")" ]; then
  _reg_added="$(mxtk_register_fill "$PROJECT_DIR/PROJECT.md" \
    "Toolkit commit: (set at session start — see CLAUDE.local.md ritual)" w_app | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
  echo "⚠ ${DRY:-}Updated: PROJECT.md had no decision-register structure — appended: $_reg_added (bin/lib/register-skeleton.sh). Review them: the ✋ gates read the Decisions table."
  CHANGES=$((CHANGES + 1))
fi
# --- 2b0a. Entry mode greenfield was RETIRED (2026-11-17, conversion-runbook.md → Entry Modes,
# "Two doors"): a real app from an idea is requirements-driven with the conversation as the
# source; a demo is Build type: poc. The register line is mapped to requirements-driven, the
# old line kept as a comment, and the project adopted at the stage its readout shows (stages it
# already passed or skipped as greenfield are not re-owed) through gate-check.sh --adopt, so the
# same rules apply: register line, BUILD-LOG row, and under Interview mode: auto a ✋
# human-pending decision for an adoption past Stage 3 or 4. Said once, here. Read-only on
# anything but PROJECT.md and docs/BUILD-LOG.md. An intake-only "greenfield" answer is not
# rewritten (it is the user's answer): gate-check and status say to re-answer it.
. "$SCRIPT_DIR/lib/entry-mode.sh"
if [ -f "$PROJECT_DIR/PROJECT.md" ]; then
  _gf_line="$(awk '
    /<!--/ { c = 1 } c { if ($0 ~ /-->/) c = 0; next }
    { l = $0; gsub(/^[ \t>*_-]+/, "", l); gsub(/\*/, "", l)
      if (tolower(l) ~ /^entry mode[ \t]*:/) { print NR "\t" $0; exit } }' "$PROJECT_DIR/PROJECT.md")"
  if [ -n "$_gf_line" ] && _gf_v="${_gf_line#*	}" && [ "$(entry_mode_token "${_gf_v#*:}" 2>/dev/null)" = greenfield-retired ]; then
    mxtk_pos_read "$PROJECT_DIR"
    _gf_n="${_gf_line%%	*}"; _gf_old="${_gf_line#*	}"; _gf_at=""; _gf_why=""
    case "$POS_ADOPTED" in "") case "$POS_READOUT" in [1-7]) _gf_at="$POS_READOUT"; _gf_why="its current stage" ;; esac ;; esac
    # A greenfield readout is usually Stage 0 or P: greenfield excused stages 1-4 by mode, never
    # Stage 0, so gate-check's readout stayed there however far the build had gone. Mapped with no
    # adoption, stages 0-4 turned PENDING and under Interview mode: auto every exec was refused
    # (exec.sh plan rule). A project with model work (an exec row in docs/BUILD-LOG.md, a
    # mdlsource/*.mdl script or a build plan) is past planning: adopt at 5. Without model work
    # nothing is adopted, and the stages it now owes are said out loud.
    if [ -z "$POS_ADOPTED" ] && [ -z "$_gf_at" ] && case "$POS_READOUT" in ""|0|[Pp]) true ;; *) false ;; esac; then
      if ls "$PROJECT_DIR"/mdlsource/*.mdl >/dev/null 2>&1 || [ -f "$PROJECT_DIR/architecture/build-plan.md" ] \
         || { [ -f "$PROJECT_DIR/docs/BUILD-LOG.md" ] && awk '/^\| 20/ && !/🚫 blocked/ { f = 1; exit } END { exit !f }' "$PROJECT_DIR/docs/BUILD-LOG.md"; }; then
        _gf_at=5; _gf_why="model work present (readout: Stage ${POS_READOUT:-none})"
      fi
    fi
    if [ -n "$_gf_at" ] || [ -n "$POS_ADOPTED" ]; then
      echo "⚠ ${DRY:-}Mapped: PROJECT.md Entry mode greenfield → requirements-driven (greenfield retired, mapped at sync)${_gf_at:+; adopted at stage $_gf_at, $_gf_why}. Stages before the adoption point are not re-owed; from here the requirements-driven steps apply (conversion-runbook.md → Entry Modes)."
    else
      echo "⚠ ${DRY:-}Mapped: PROJECT.md Entry mode greenfield → requirements-driven (greenfield retired, mapped at sync). NO adoption recorded (readout: Stage ${POS_READOUT:-none}, no model work found): stages 0-4 are now OWED — triage, analysis, BRDs, architecture, build plan (conversion-runbook.md → Entry Modes). Already building? Record it: $SCRIPT_DIR/gate-check.sh $PROJECT_DIR --adopt 5 --reason \"...\"."
    fi
    if [ "$DRY_RUN" -ne 1 ]; then
      _gf_tmp="$(mktemp "${TMPDIR:-/tmp}/sync-gf.XXXXXX")"
      awk -v n="$_gf_n" -v d="$(date -u +%Y-%m-%d)" '
        NR == n { print "Entry mode: requirements-driven"; gsub(/--/, "-", $0)
                  print "<!-- was: " $0 " — greenfield retired, mapped at sync " d " -->"; next } { print }' \
        "$PROJECT_DIR/PROJECT.md" > "$_gf_tmp" && cat "$_gf_tmp" > "$PROJECT_DIR/PROJECT.md"; rm -f "$_gf_tmp"
      mkdir -p "$PROJECT_DIR/docs"
      printf '%s  ENTRY-MODE-MAPPED greenfield -> requirements-driven: greenfield retired, mapped at sync%s\n' \
        "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${_gf_at:+ (adopted at stage $_gf_at)}" >> "$PROJECT_DIR/docs/BUILD-LOG.md"
      [ -n "$_gf_at" ] && "$SCRIPT_DIR/gate-check.sh" "$PROJECT_DIR" --adopt "$_gf_at" --reason "greenfield retired, mapped at sync" 2>&1 \
        | grep -E '^(Recorded in|✋)' | sed 's/^/   /' || true
    fi
    CHANGES=$((CHANGES + 1))
  fi
fi
if [ -f "$PROJECT_DIR/PROJECT.md" ] && ! grep -q "Toolkit commit:" "$PROJECT_DIR/PROJECT.md"; then
  printf '\nToolkit commit: (set at session start — see CLAUDE.local.md ritual)\n' | w_app "$PROJECT_DIR/PROJECT.md"
  echo "Updated: PROJECT.md — added the Toolkit commit acknowledgement line."
  CHANGES=$((CHANGES + 1))
fi

# --- 2b1a. PROJECT.md: append the "## Change log" section if this project predates it --------
# Feedback typed mid-build is logged there BEFORE any edit (skills/change-intake.md), and
# gate-check.sh counts the rows that still owe something. A project scaffolded before the section
# existed has nowhere to write the row, so the first change goes straight into MDL again. Append
# only: keyed on the heading, so a second run (or a section someone moved or reworded the legend
# of) is left alone. Same idempotence contract as the Toolkit commit line just above.
if [ -f "$PROJECT_DIR/PROJECT.md" ] && ! mxtk_change_log_has_section "$PROJECT_DIR/PROJECT.md"; then
  { printf '\n'; mxtk_change_log_section; } | w_app "$PROJECT_DIR/PROJECT.md"
  echo "${DRY:-}Updated: PROJECT.md — appended the '## Change log' section (feedback is logged there before any edit; skills/change-intake.md)."
  CHANGES=$((CHANGES + 1))
fi

# --- 2b1a2. PROJECT.md: one-time `Must-haves:` line (the must-haves obligation, #787) -------------
# The must-haves row (bin/lib/obligations.tsv, skills/must-haves.md) owes a per-module mark from
# Stage 5. A project already past Stage 5 when it arrived built every module without it, so it is
# recorded once as advisory: its row is shown, never counted. Every other project is bound. Written
# only when no `Must-haves:` line exists, so it is decided ONCE, on the first sync after the row
# landed — never re-derived from the project's position, or a new project would turn advisory the
# day it passed Stage 5 without the marks. init-project.sh writes `bound` for new projects.
# "Past Stage 5" = gate-check's derived Current stage is 6 or 7, or the register adopted at 6/7.
# The stage is the LAST line gate-check stamped into PROJECT.md; sync does not run gate-check. A
# stale or missing stamp therefore reads as bound, and the printed note names the hand edit.
# A stage nobody can read is not "past": bound, with the one line that changes it.
if [ -f "$PROJECT_DIR/PROJECT.md" ] && ! grep -qiE '^[*_ >-]*Must-haves:' "$PROJECT_DIR/PROJECT.md" \
   && [ -r "$TOOLKIT_ROOT/bin/lib/obligation-check.sh" ]; then
  _mh_stage="$( . "$TOOLKIT_ROOT/bin/lib/obligation-check.sh"
                c="$(_ob_current_stage "$PROJECT_DIR/PROJECT.md")"; a="$(_ob_adopted_stage "$PROJECT_DIR/PROJECT.md" || true)"
                case "$c" in (6|7) printf '%s' "$c"; exit 0 ;; esac
                case "$a" in (6|7) printf '%s' "$a" ;; esac )"
  if [ -n "$_mh_stage" ]; then
    printf '\nMust-haves: advisory — joined at stage %s before the must-haves row existed (skills/must-haves.md; change to `bound` to owe it)\n' "$_mh_stage" | w_app "$PROJECT_DIR/PROJECT.md"
    echo "${DRY:-}Updated: PROJECT.md — Must-haves: advisory (past Stage 5 before the row existed; the must-haves row is shown, not counted)."
  else
    printf '\nMust-haves: bound\n' | w_app "$PROJECT_DIR/PROJECT.md"
    echo "${DRY:-}Updated: PROJECT.md — Must-haves: bound (each module with pages owes docs/progress/must-haves/<Module>.md; already past Stage 5? set \`Must-haves: advisory — <reason>\`)."
  fi
  CHANGES=$((CHANGES + 1))
fi

# --- 2b1b. PROJECT.md: say out loud what a missing `Pipeline mode:` line means (#686) --------
# No line = balanced (project-bin/_common.sh mxtk_pipeline_mode), which moved journeys, the
# 390 + 1280 LOOK and the pre-push full build from per row to module close. Report only: the
# project picks the mode (intake Q15), so nothing is written here.
if [ -f "$PROJECT_DIR/PROJECT.md" ] && ! grep -qiE '^[*_ >-]*Pipeline mode:' "$PROJECT_DIR/PROJECT.md"; then
  echo "Note: Pipeline mode not set → balanced: journeys, the 390+1280 LOOK and the full build now run at module close. Set \`Pipeline mode: high-quality\` in PROJECT.md to keep the old per-row cadence."
fi

# --- 2b2. CLAUDE.local.md: retire the two "read the whole runbook" lines ------------------
# WHY (field run 2026-10-07, requirements-driven build). init-project.sh stopped telling sessions
# to read conversion-runbook.md whole on 2026-09-30, but a CLAUDE.local.md is never overwritten
# and this script refreshed only the routing block. A project scaffolded from an older clone kept
# "Read ... FIRST — every session" and "re-read ... in full", so every session still opened the
# runbook whole (~7k tokens per read, re-read on every later call) after the fix had shipped.
# Suffix match on the exact old wording, keeping whatever toolkit path the line carries; a line
# anyone has edited by hand no longer ends that way and is left alone.
_RB_OLD1='/skills/conversion-runbook.md` FIRST — every session.** It is the'
_RB_NEW1='/skills/conversion-runbook.md` §1b plus your own stage'"'"'s section FIRST — every session; not the whole file** (`bin/gate-check.sh <project-root> <stage>` prints the line spans). It is the'
_RB_OLD2='/skills/conversion-runbook.md` in full, then update that line.'
_RB_NEW2='/skills/conversion-runbook.md` §1b plus your stage'"'"'s section, then update that line.'
_rb_has_old() { awk -v a="$_RB_OLD1" -v b="$_RB_OLD2" '
  { n = length($0)
    if ((n >= length(a) && substr($0, n - length(a) + 1) == a) || (n >= length(b) && substr($0, n - length(b) + 1) == b)) { f = 1 } }
  END { exit f ? 0 : 1 }' "$1"; }
if [ -f "$CL" ] && _rb_has_old "$CL"; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would rewrite: CLAUDE.local.md — 'read the runbook whole' lines → §1b plus your stage's section."
  else
    _tmp="$(mktemp "${TMPDIR:-/tmp}/rbrw.XXXXXX")" || exit 2
    awk -v a="$_RB_OLD1" -v ra="$_RB_NEW1" -v b="$_RB_OLD2" -v rb="$_RB_NEW2" '
      { n = length($0)
        if (n >= length(a) && substr($0, n - length(a) + 1) == a) { print substr($0, 1, n - length(a)) ra; next }
        if (n >= length(b) && substr($0, n - length(b) + 1) == b) { print substr($0, 1, n - length(b)) rb; next }
        print }' "$CL" > "$_tmp" && cat "$_tmp" > "$CL"
    rm -f "$_tmp"
    echo "Rewrote: CLAUDE.local.md — sessions read runbook §1b plus their stage's section, not the whole file."
  fi
  CHANGES=$((CHANGES + 1))
fi

# --- 2c. CLAUDE.local.md: append the Wiring block if this project predates it -----------
# Agents resolve all paths from this block; a project scaffolded before it has none.
if [ -f "$CL" ] && ! grep -q "## Wiring" "$CL"; then
  MPR_NAME="$(for f in "$PROJECT_DIR"/*.mpr; do [ -e "$f" ] && { basename "$f"; exit 0; }; done; echo "<name>.mpr")"
  w_app "$CL" <<EOF

## Wiring — single source of truth for all paths (agents read THIS block, not per-agent copies)

Paths below are the toolkit conventions — **confirm each exists and correct any that differ**; a path
that doesn't resolve is a wiring failure the \`build-ready\` gate catches. Refresh after a toolkit pull.

| Key | Path | Notes |
|---|---|---|
| Toolkit root | \`$TOOLKIT_ROOT\` | The process authority |
| Toolkit commit | see \`PROJECT.md\` \`Toolkit commit:\` | Authoritative there; ritual keeps it fresh |
| Project MPR | \`$MPR_NAME\` | The model file |
| MDL source dir | \`mdlsource/\` | Numbered build scripts |
| Module briefs | \`architecture/modules/<Module>/\` | one \`module-brief.md\` per module |
| Wireframes | \`design/wireframes/\` | one annotated HTML per screen |
| Design system | \`design/ds.css\` + \`design/design-system.html\` | tokens + component showcase |
| StyleGallery MDL | \`mdlsource/gallery/\` | or "not built yet" |
| Architecture | \`architecture/blueprint.md\` | blueprint + fit-gap |
| Build plan | \`architecture/build-plan.md\` | numbered, dependency-ordered |
| Business rules | \`analysis/<source>/knowledge-base/\` | BRDs (\`F<NNN>.brd.json\`) |
| UI review reports | \`design/ui-reviews/\` | \`ui-review-<date>.html\` (\`module-review.md\`) |
EOF
  echo "Updated: CLAUDE.local.md — appended the Wiring block. CONFIRM its paths this session."
  CHANGES=$((CHANGES + 1))
fi
# --- 2d. CLAUDE.local.md: rewrite the baseline routing block from the one routing table ----
#
# 2e below depends on knowing whether the file carried the retired ledger row BEFORE this
# section rewrote the marked block, so the count is taken here.
LEDGER_ROW_RE='bug-logs/mxcli-bugs\.md'
# ledger_row_prefix <file> — the path prefix the retired row's cell carried ('' when relative).
ledger_row_prefix() {
  # `|| true`: both callers only reach here after a grep for the same row matched, but a
  # no-match under pipefail + errexit would end the whole sync with no message (see the
  # _dup_from_line note in section 3) — never leave that to the callers.
  grep -m1 "^|.*$LEDGER_ROW_RE" "$1" | sed -n 's/.*[|` ]\([^|` ]*\)bug-logs\/mxcli-bugs\.md.*/\1/p' || true
}
LEDGER_ROWS_BEFORE=0
[ -f "$CL" ] && LEDGER_ROWS_BEFORE="$(grep -c "^|.*$LEDGER_ROW_RE" "$CL" 2>/dev/null || true)"
LEDGER_ROWS_BEFORE="${LEDGER_ROWS_BEFORE:-0}"
#
# This is the seventh copy — the one inside each project, which no script could update. The
# previous code here could only WARN ("add them from README.md 'Baseline routing'"), and a
# warning that costs a human a manual merge is a warning that gets ignored: measured across
# the six wired projects on this machine on 2026-08-18, bin/facts-lock.sh was routed in 1,
# agent-roles.md in 1, source-triage.md in 1, and 17 of 43 skills in none.
#
# Only the marked block is touched. A project's CLAUDE.local.md carries hand-written wiring —
# real paths, local conventions, the session ritual — and all of it is copied byte-for-byte.
# Three cases, and the third refuses rather than guesses:
#   markers present            -> rewrite between them (idempotent; no-op when already current)
#   no markers, no such heading-> append the section, markers included
#   no markers, but a hand-written "## Baseline routing" heading exists -> REFUSE and offer
#                                 --adopt-routing, which backs the file up first. Appending a
#                                 second table would leave two disagreeing tables in the file
#                                 an agent reads first, which is worse than the drift.
if [ -f "$CL" ]; then
  if [ "$ADOPT_ROUTING" -eq 1 ] && ! grep -q 'ROUTING:BEGIN[[:space:]]\{1,\}baseline' "$CL" \
     && grep -q '^##.*[Bb]aseline routing' "$CL"; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "Would adopt: CLAUDE.local.md '## Baseline routing' section -> generated marked block."
    else
      RBAK="$(routing_adopt_claude_local "$CL" "$TOOLKIT_ROOT")"
      echo "Adopted: CLAUDE.local.md baseline routing is now generated from the routing table."
      echo "         Your previous file is kept at $(basename "$RBAK")."
    fi
    CHANGES=$((CHANGES + 1))
  else
    RRC=0; routing_sync_claude_local "$CL" "$TOOLKIT_ROOT" "$DRY_RUN" || RRC=$?
    case "$RRC" in
      0)  : ;;  # already current
      10) echo "${DRY:-}Updated: CLAUDE.local.md baseline routing block (rendered from bin/lib/skill-routing.tsv)."
          CHANGES=$((CHANGES + 1)) ;;
      11) echo "${DRY:-}Added: CLAUDE.local.md baseline routing block — this project predates it."
          CHANGES=$((CHANGES + 1)) ;;
      12) warn "CLAUDE.local.md has a hand-written '## Baseline routing' section with no" \
               "<!-- ROUTING:BEGIN baseline --> markers, so sync cannot refresh it and will not" \
               "append a second, disagreeing table. Convert it (your file is backed up first):" \
               "  $0 $PROJECT_DIR --adopt-routing" \
               "Everything outside that one section is left byte-for-byte alone." ;;
      *)  warn "could not sync CLAUDE.local.md's routing block (routing_sync_claude_local -> $RRC)." ;;
    esac
  fi
fi

# --- 2e. Retire the always-on ledger row: bug-logs/mxcli-bugs.md -> bin/bug-lookup.sh ----------
#
# WHY (2026-09-09, a Markdown+HTML requirements project). Master replaced the baseline routing
# row for bug-logs/mxcli-bugs.md — 47,500 words, a third of everything a session read before
# writing a line of MDL — with bin/bug-lookup.sh on 2026-09-08. A project scaffolded before
# that still lists the ledger as always-on in CLAUDE.local.md, and a marked block gets that
# fixed by 2d above. A project whose table is HAND-WRITTEN (no markers — every project
# bootstrapped before 2026-08-18, and every one whose author trimmed the block by hand) gets
# 2d's refusal instead, which is right for the table as a whole and wrong for this one row:
# the row is not a project's local wiring, it is a 47k-word read per session that the toolkit
# already retired. So the ONE row is rewritten in place wherever it sits, with the path prefix
# the old row used (a hand-written table carries full toolkit paths; the generated one is
# relative to the header's stated root), and the rest of the table is left byte-for-byte.
#
# This row is NOT edited in CLAUDE.md (2a4 moves only mxcli's own pre-v0.22 sections). Its "mxcli-project-toolkit Integration" block is written by
# skills/bootstrap-project.md — an LLM merge into the file `mxcli init` generates — and not by
# bin/init-project.sh (which writes CLAUDE.local.md only; wire-agents.sh PRESERVES an existing
# CLAUDE.md). A file no script produced is a file no script should rewrite (the report-only
# rule at the top of this script); the row is reported with the exact replacement instead.
if [ -f "$CL" ]; then
  LEDGER_ROWS_NOW="$(grep -c "^|.*$LEDGER_ROW_RE" "$CL" 2>/dev/null || true)"; LEDGER_ROWS_NOW="${LEDGER_ROWS_NOW:-0}"
  if [ "$LEDGER_ROWS_BEFORE" -gt 0 ] && [ "$LEDGER_ROWS_NOW" -eq 0 ]; then
    # 2d's block rewrite already carried the new row in.
    echo "${DRY:-}Retired: CLAUDE.local.md's always-on row for bug-logs/mxcli-bugs.md — retired the 47k-word ledger row → bin/bug-lookup.sh (rendered from the routing table)."
  elif [ "$LEDGER_ROWS_NOW" -gt 0 ]; then
    # The old row's path cell may carry a prefix (a hand-written table names the toolkit root
    # on every path). Keep it, so the replacement resolves the way its neighbours do.
    LEDGER_PREFIX="$(ledger_row_prefix "$CL")"
    NEW_ROW="$(routing_row bug-lookup "$LEDGER_PREFIX")"
    if [ -z "$NEW_ROW" ]; then
      warn "bin/lib/skill-routing.tsv has no 'bug-lookup' row, so the retired ledger row in CLAUDE.local.md could not be rewritten."
    elif [ "$DRY_RUN" -eq 1 ]; then
      echo "${DRY:-}Retired: CLAUDE.local.md row(s) pointing at bug-logs/mxcli-bugs.md ($LEDGER_ROWS_NOW) — retired the 47k-word ledger row → bin/bug-lookup.sh"
      CHANGES=$((CHANGES + 1))
    else
      _tmp="$(mktemp "${TMPDIR:-/tmp}/clrow.XXXXXX")"
      # No backslashes in an awk -v value: gawk (the GitHub runner's awk) processes escapes in -v,
      # so "^\\|" became "^|" — an alternation that matched EVERY line, and the whole file was
      # replaced with copies of the row (CI-only failure, 2026-09-12). Bracket expressions instead.
      awk -v re="^[|].*bug-logs/mxcli-bugs[.]md" -v repl="$NEW_ROW" '$0 ~ re { print repl; next } { print }' "$CL" > "$_tmp" \
        && cat "$_tmp" > "$CL"; rm -f "$_tmp"
      echo "Retired: CLAUDE.local.md row(s) pointing at bug-logs/mxcli-bugs.md ($LEDGER_ROWS_NOW) — retired the 47k-word ledger row → ${LEDGER_PREFIX}bin/bug-lookup.sh (the rest of the table untouched)."
      CHANGES=$((CHANGES + 1))
    fi
  fi
fi
if [ -f "$PROJECT_DIR/CLAUDE.md" ] && grep -q "^|.*$LEDGER_ROW_RE" "$PROJECT_DIR/CLAUDE.md"; then
  warn "CLAUDE.md still routes bug-logs/mxcli-bugs.md (47k words) as always-on. That block is" \
       "bootstrap-project.md's (an LLM merge), not init-project.sh's, so sync does not edit" \
       "CLAUDE.md — replace the row by hand with:" \
       "  $(routing_row bug-lookup "$(ledger_row_prefix "$PROJECT_DIR/CLAUDE.md")")"
fi

# A CLAUDE.md written by an mxcli init older than v0.22 can still teach
# `DECLARE $Var Module.Entity;` (an "entity declaration" row in the "Microflows - Supported
# Statements" table). v0.22 `check` rejects that form (MDL043/CE0053) — see
# BUG-DRAFT-stale-init-claude-md-declare-object in bug-logs/mxcli-bugs.md for the golden
# capture. The generated file carries no version stamp, so nothing else flags the drift.
# Report-only for the same reason as the ledger-row warning above: CLAUDE.md is init's file
# and bootstrap-project.md's merge, never sync's to edit.
DECLARE_OBJECT_RE='DECLARE \$[A-Za-z0-9_]+ [A-Za-z0-9_]+\.[A-Za-z0-9_]+;'
if [ -f "$PROJECT_DIR/CLAUDE.md" ] && grep -Eq "$DECLARE_OBJECT_RE" "$PROJECT_DIR/CLAUDE.md"; then
  warn "CLAUDE.md teaches \`DECLARE \$Var Module.Entity;\` — that row came from an mxcli init" \
       "older than v0.22; v0.22 \`check\` rejects it (MDL043/CE0053, an object variable" \
       "declaration). Fix: commit first, re-run \`mxcli init\` with the current binary, then" \
       "re-run the bootstrap-project.md merge. sync does not edit this row — see" \
       "BUG-DRAFT-stale-init-claude-md-declare-object in bug-logs/mxcli-bugs.md."
fi

# --- 3. Baseline routing / runbook-first wiring -----------------------------------------
if [ ! -f "$PROJECT_DIR/CLAUDE.local.md" ] && { [ ! -f "$PROJECT_DIR/CLAUDE.md" ] || ! grep -q "conversion-runbook" "$PROJECT_DIR/CLAUDE.md"; }; then
  warn "No runbook-first wiring found (no CLAUDE.local.md, and CLAUDE.md doesn't reference" \
       "conversion-runbook.md). Run: $SCRIPT_DIR/init-project.sh $PROJECT_DIR" \
       "(idempotent — it will only add the missing CLAUDE.local.md, never overwrite files)."
fi
# WHICH file owes the routing set is the whole point of the three-tier split, so ask only the
# file that owes it. CLAUDE.local.md carries the Baseline routing block (section 2d writes it).
# CLAUDE.md is regenerated by `mxcli init` and is a POINTER — per this toolkit's own authoring
# rule the per-tool entry points are pointers, never copies. Warning that a pointer "does not
# reference the Baseline routing set" told every freshly scaffolded project it was out of sync
# with itself: init-project.sh produced it, sync immediately complained about it, and --strict
# exited 3 on a project nobody had touched. Only when there is NO CLAUDE.local.md does CLAUDE.md
# inherit the obligation. Found 2026-08-19.
if [ -f "$PROJECT_DIR/CLAUDE.local.md" ]; then
  _routing_owner="$PROJECT_DIR/CLAUDE.local.md"
  # Report-only: CLAUDE.local.md owns the Baseline routing block (this file, above), but
  # bootstrap-project.md's old Step 2 told the merge to ALSO paste it into CLAUDE.md — a
  # project can end up with BOTH, and every session then loads the same table twice. Detected
  # by a mention of two Baseline-only skills surviving in CLAUDE.md (bootstrap's own "##
  # mxcli-project-toolkit Integration" section carries `skills/learned-mdl-preflight.md` /
  # `skills/query-the-model.md`). The anchor is deliberately NOT restricted to a `|`-table
  # row — a duplicate pasted as a bullet list would otherwise be invisible to this check — so
  # a CLAUDE.md that cites either skill for an unrelated reason (not a copied Baseline block)
  # can also trip it; the message below is phrased as "check whether" for that reason, not as
  # a flat assertion. Same rule as the ledger-row warn above: CLAUDE.md is bootstrap-project.md's
  # (an LLM merge), not this script's, so sync never edits it — only names the fix.
  # The toolkit's own wiring block (mxtk:wiring:start..end, written by wire-agents.sh) cites
  # skills/learned-mdl-preflight.md in its item-3 sentence, so it is stripped before the grep:
  # otherwise the toolkit flags its own text as the adopter's duplicate (#382). And the check
  # only speaks when the "mxcli-project-toolkit Integration" heading exists: with no heading
  # there is no section to name or size, and a whole-file word count described as "heading to
  # EOF" pointed the adopter at text that is not theirs to edit.
  _dup_from_line=""
  if [ -f "$PROJECT_DIR/CLAUDE.md" ]; then
    _dup_body="$(awk '/mxtk:wiring:start/{skip=1} !skip{print} /mxtk:wiring:end/{skip=0}' "$PROJECT_DIR/CLAUDE.md")"
    # `|| true`: no heading is the COMMON case (every CLAUDE.md mxcli init v0.25 writes cites
    # the skills without it). Unguarded, grep's exit 1 fails the pipeline under pipefail and
    # errexit ended the whole sync here, silently, before the bin/ and tests/e2e refresh —
    # every sync from 9a0350b (2026-09-18) to this fix. Regression: tests/wave2/test-sync-dup-heading-exit.sh.
    if grep -qE -- 'skills/(learned-mdl-preflight|query-the-model)\.md' <<<"$_dup_body"; then
      _dup_from_line="$(printf '%s\n' "$_dup_body" | grep -n 'mxcli-project-toolkit Integration' | head -1 | cut -d: -f1 || true)"
    fi
  fi
  if [ -n "$_dup_from_line" ]; then
    _dup_words="$(printf '%s\n' "$_dup_body" | tail -n "+$_dup_from_line" | wc -w | tr -d ' ')"
    warn "CLAUDE.md cites Baseline-only skills also covered by CLAUDE.local.md — check whether" \
         "its \"mxcli-project-toolkit Integration\" section (~$_dup_words word(s), heading to" \
         "EOF, not all of it necessarily routing) is a duplicated Baseline routing block." \
         "sync never edits that section; if it is a duplicate, replace that block by hand with" \
         "the pointer per bootstrap-project.md Step 2."
  fi
else
  _routing_owner="$PROJECT_DIR/CLAUDE.md"
fi
if [ -f "$_routing_owner" ] && ! grep -q "query-the-model" "$_routing_owner"; then
  warn "$(basename "$_routing_owner") does not reference the Baseline routing set — audit it per bootstrap-project.md."
fi

# --- 4. Crash net: refresh bin/ guard scripts (unedited copies only; OFFER the rest) -----
# init-project.sh installs seven project-local guard scripts into bin/. Sync did not look at
# bin/ at all, so a project kept whatever crash net it was BORN with — including versions with
# the `set -e` gap and the "restores over every successful build" bug — and the documented
# "refresh this project after a toolkit pull" command healed none of it, then printed
# "All copied artifacts up to date".
#
# It cannot simply copy over them either. Census of the 8 crash-net projects on this machine:
# 56 slots, 13 identical, 25 locally modified, 18 missing — and exec.sh is locally modified in
# ALL 6 projects that have one (PROJECT-C's carries a build-rollback fix that never went
# upstream). A blind-overwrite sync destroys real work in six projects at once. So:
#   missing          -> install (nothing local to destroy)
#   identical        -> leave alone; repair the exec bit if it was lost
#   older, unedited  -> REFRESH. The copy hashes to a version the toolkit itself shipped
#                       (bin/lib/past-stock.sh), so nobody changed it and nothing is lost.
#                       Until 2026-10-07 this case was reported like a hand edit, and a
#                       project kept the crash net it was born with until someone typed
#                       --upgrade-bin. Held back while bin/_common.sh is hand-edited: 29 of
#                       the scripts source it, and a refreshed script on a hand-edited library
#                       is a combination nobody has run. --no-refresh reports instead.
#   locally modified -> REPORT the drift, print how to see it and how to accept it.
#                       Never overwritten without --upgrade-bin, which backs the copy up first.
CRASHNET_SRC="$(cd "$SCRIPT_DIR/.." && pwd)/project-bin"
# The list comes from bin/lib/install-manifest.sh (sourced at the top), the same one
# init-project.sh copies from. Beyond the crash net it also carries the two read-only
# review instruments (conformance-check.sh, graph-sweep.sh) that review-agent.md depends
# on — not crash-net per se, but "missing -> install, drifted -> report, never
# blind-overwrite" applies identically to a project's tuned copy of either.
CRASHNET_FILES="$MXTK_PROJECT_BIN"

# The refresh hold: a hand-edited shared library keeps every older copy that depends on it as
# it is (reported), because a refreshed caller on an edited library has never been run.
BIN_HOLD=""
if [ "$NO_REFRESH" -eq 0 ] && [ -f "$PROJECT_DIR/bin/_common.sh" ] && [ -f "$CRASHNET_SRC/_common.sh" ] \
   && [ "$(copy_kind project-bin/_common.sh "$CRASHNET_SRC/_common.sh" "$PROJECT_DIR/bin/_common.sh")" = edited ]; then
  BIN_HOLD="_common.sh"
fi

# known_fix_note NAME — a one-line pointer at a specific, named fix for a crash-net file, so a
# drift warning can say WHAT was missed instead of only how many lines differ. Deliberately a flat
# case statement, not a new registry: add one line per fix worth calling out by name, nothing more.
# Empty output means "no specific fix to name" — the generic diff-stat warning still fires.
known_fix_note() {
  case "$1" in
    verify-module.sh)
      echo "bin/verify-module.sh is missing the design-audit wiring fix (toolkit, 2026-08-21) — wires tests/e2e/design-audit.js (rungs 6-7, UI/a11y) into the composed pass as an informational, non-gating rung — and/or the page-scope wiring fix (F-042, 2026-08-28), which generates .claude/loop/page-scope.json right before the audit reads it; before that fix the scope file's producer was wired into no step and the audit measured against a stale or missing denominator. Recommended upgrade." ;;
    model-stamp.sh)
      # Keyed on GIT_WORK_TREE: the fixed script pins it (with GIT_DIR/GIT_INDEX_FILE) before
      # any git call; a copy without it is the pre-fix one (#162, #236).
      if ! grep -q 'GIT_WORK_TREE' "$PROJECT_DIR/bin/model-stamp.sh" 2>/dev/null; then
        echo "bin/model-stamp.sh predates the HOOK BLIND-SPOT fix (toolkit, 2026-09-29, card-disbursement requirements-driven build): a commit made from a git worktree, or with --git-dir, runs the pre-commit hook with GIT_DIR exported, and on a two-tree checkout (.mpr under app/) 'check --staged' then looked for the model at the wrong top, printed 'no model files staged' and PASSED a model change nobody had verified. The project root it checks comes from _common.sh, which learned the app/ probe in the same fix. Upgrade BOTH: --upgrade-bin model-stamp.sh --upgrade-bin _common.sh."; return
      fi ;;
    page-scope.sh)
      echo "bin/page-scope.sh predates the HEADER_WORDS fix (F-042, 2026-08-28): SHOW PAGES header columns Excluded/Folder/Params were parsed as page rows, inflating the page denominator (measured: 6 real pages counted as 13), so every consumer of page-scope.json graded against furniture. One-line fix — recommended upgrade." ;;
    _common.sh)
      if grep -q '_mxtk_has_model' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null \
         && ! grep -q 'mxtk_mx_check_to_mxbuild' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null; then
        echo "bin/_common.sh predates the SPEED fixes (toolkit, 2026-10-29, Windows field reports): it has no quick 'mx check' gate, so every model change runs a full mxbuild (80-130 s per change on a Windows laptop). Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      if ! grep -q '_mxtk_has_model' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null; then
        echo "bin/_common.sh predates the MULTI-APP ROOT fix (#420, toolkit, 2026-10-20): in a multi-app folder (apps/<X>/X.mpr) its root search climbed to the first ancestor holding any .mpr, so ledgers, stamps and lint landed in another folder. A hand-edited copy also holds back every older script that depends on it. Take just this file (your copy is backed up): $0 $PROJECT_DIR --only-bin _common.sh --upgrade-bin _common.sh"
      fi
      if grep -q 'mxtk_ensure_mxbuild' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null \
         && ! grep -q 'mxtk_model_version' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null; then
        echo "bin/_common.sh predates the VERSION-MISMATCH FALSE GREEN fix (toolkit, 2026-09-27, field project): find_mxbuild picked the NEWEST mxbuild, which refuses a model of another Mendix version (exit 3, reason in errors[], problems[] empty), and the gate counted that as 0 errors — 29 of 29 execs logged 'mxbuild clean' on one machine and a CE0066 shipped. Now: the mxbuild matching the model's _ProductVersion is preferred, and a non-zero exit with 0 problems is unverified, never clean. Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh (and verify-model.sh)."; return
      fi
      if ! grep -q 'mxtk_ensure_mxbuild' "$PROJECT_DIR/bin/_common.sh" 2>/dev/null; then
        echo "bin/_common.sh predates the GATE-MUST-RUN fix (toolkit, 2026-09-17): mxtk_ensure_mxbuild downloads a missing mxbuild through ./mxcli, on any machine or cloud container, so exec.sh can refuse to write when the gate cannot run instead of writing unverified. Also missing native_path (Windows errors-file fix, 2026-09-15) if this copy is older still. Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      echo "bin/_common.sh predates the WINDOWS MXBUILD GATE fix (toolkit, 2026-08-25). This is where find_sp_app/find_mxbuild, JAVA_HOME resolution and mxtk_platform actually live — exec.sh only calls them. So upgrading exec.sh ALONE does not deliver the fix, and grepping exec.sh for mxtk_platform reports 0 even on a fully patched project: grep _common.sh instead. Without this file the mxbuild gate is skipped on every Windows exec and nothing checks your builds. Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh." ;;
    exec.sh)
      if grep -q 'fail_rc' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null \
         && ! grep -q 'gate_kind_decide' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates the SPEED fixes (toolkit, 2026-10-29, Windows field reports): every model change runs a full mxbuild instead of the quick 'mx check' (the full build now runs before push and at module close), and each exec starts about 60% more processes, which costs most on Windows. Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      if grep -q 'PATCH_MODE' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null \
         && ! grep -q 'fail_rc' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates the EXIT CODES fix (#443/#448, toolkit, 2026-10-20, field project): a clean build with a lint rise exited 1 like a failed gate, and an UNVERIFIED gate exited 0 like a pass, so agents learned to ignore 1 and trust 0. Now 4 = applied, lint only; 5 = applied, unverified; 1 = not applied. Its _common.sh also retries a bundle-only mxbuild exit 3 once. Upgrade BOTH: --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      if grep -q 'RESTORER=' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null \
         && ! grep -q 'PATCH_MODE' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates --patch (toolkit, 2026-09-27, field project): a one-off script that edits the .mpr directly (a Python BSON patch) had no guarded path — no snapshot, no mxbuild gate, no restore, no BUILD-LOG row — and Claude Code's auto-mode classifier refused it run bare. Now: ./bin/exec.sh --patch <script> [args] runs it through the same chain and keeps it only on a verified gate. Upgrade: --upgrade-bin exec.sh."; return
      fi
      if grep -q 'MXTK_MXBUILD_WHY' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null \
         && ! grep -q 'RESTORER=' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates the V1 AUTO-RESTORE fix (toolkit, 2026-09-27, field project): its inline restore had only the mprcontents/ arm, so on a v1 single-file .mpr a failed gate printed 'Snapshot has no mprcontents/ — refusing to restore', left the broken model in place, and then blamed the error on PRE-EXISTING. Now the restore goes through bin/restore-mpr.sh (v1 and v2). Upgrade: --upgrade-bin exec.sh (restore-mpr.sh installs with it)."; return
      fi
      if grep -q 'model-stamp' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null \
         && ! grep -q 'MXTK_MXBUILD_WHY' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates the VERSION-MISMATCH FALSE GREEN fix (toolkit, 2026-09-27, field project): an mxbuild that refused the model (exit 3, reason in errors[], empty problems[]) was logged 'pass · mxbuild clean' — 29 of 29 execs on one machine, one of them shipping a CE0066. Now it is unverified, with mxbuild's own reason in the BUILD-LOG row. This copy also lacks the V1 AUTO-RESTORE fix (a failed gate on a single-file .mpr was never rolled back). Needs the matching _common.sh: --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      if ! grep -q 'model-stamp' "$PROJECT_DIR/bin/exec.sh" 2>/dev/null; then
        echo "bin/exec.sh predates the GATE-MUST-RUN fix (toolkit, 2026-09-17): a missing mxbuild is downloaded, a gate that still cannot run REFUSES the write (ALLOW_UNVERIFIED=1 to override), and a passing gate writes the verification stamp the pre-commit hook checks. Without it every exec on a machine with no mxbuild is applied unverified — on any OS, cloud containers included. Needs the matching _common.sh (mxtk_ensure_mxbuild): --upgrade-bin _common.sh --upgrade-bin exec.sh."; return
      fi
      echo "bin/exec.sh predates two fixes worth naming. (1) The WINDOWS MXBUILD GATE (toolkit, 2026-08-25): find_sp_app/find_mxbuild and JAVA_HOME resolution were macOS-only, so under Git Bash the gate block was skipped entirely and every exec on a Windows machine went UNVERIFIED — it reported 'skipped', not a false pass, but a skip nobody acts on is the same outcome. (2) The MODULE-BRIEF GUARD (toolkit, 2026-08-25): refuses a write to a module with no module-brief.md (or no '## Module brief — <M>' section in the build plan), overridable with FORCE_EXEC=1. Strongly recommended upgrade on Windows — without (1) nothing checks your builds. NOTE: (1) mostly lives in _common.sh, so upgrade that too or the fix is incomplete." ;;
  esac
}

# Only manage bin/ in a directory that is actually a wired project. Otherwise a mistyped path
# (`sync-project.sh ~/Downloads`) scatters seven executables into somebody's folder.
WIRED=0
for m in bin PROJECT.md intake.md CLAUDE.local.md; do
  [ -e "$PROJECT_DIR/$m" ] && WIRED=1
done
# analysis/ backfill. init-project.sh has created this since 2026-08-20; every project scaffolded
# before that date lacks it, and this is the script whose whole job is bringing those forward.
# Cheap, mode-independent, and never overwrites: it only ever creates a missing empty directory.
if [ "$WIRED" -eq 1 ] && [ ! -d "$PROJECT_DIR/analysis" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would create: analysis/ (every rendered surface lands here; absent on projects scaffolded before 2026-08-20)"
  else
    mkdir -p "$PROJECT_DIR/analysis"
    echo "Created: analysis/ (every rendered surface lands here)"
  fi
  CHANGES=$((CHANGES + 1))
fi

if [ "$WIRED" -eq 0 ]; then
  warn "$PROJECT_DIR has no PROJECT.md, intake.md, CLAUDE.local.md or bin/ — this does not look" \
       "like a wired project, so the crash net was not touched. Run bin/init-project.sh first."
elif [ -d "$CRASHNET_SRC" ]; then
  DRIFTED=""
  if [ ! -d "$PROJECT_DIR/bin" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then echo "Would create: bin/"; else mkdir -p "$PROJECT_DIR/bin"; fi
  fi
  for s in $CRASHNET_FILES; do
    src="$CRASHNET_SRC/$s"
    dst="$PROJECT_DIR/bin/$s"
    [ -f "$src" ] || continue
    if [ ! -f "$dst" ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "Would install: bin/$s (missing from this project's crash net)"
      else
        cp "$src" "$dst"; chmod +x "$dst"
        echo "Installed: bin/$s (was missing from this project's crash net)"
      fi
      CHANGES=$((CHANGES + 1))
    elif cmp -s "$src" "$dst"; then
      if [ ! -x "$dst" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
          echo "Would chmod +x: bin/$s (matches the template but is not executable)"
        else
          chmod +x "$dst"
          echo "Repaired: bin/$s exec bit (matched the template but was not executable)"
        fi
        CHANGES=$((CHANGES + 1))
      fi
    else
      kind="$(copy_kind "project-bin/$s" "$src" "$dst")"
      upgrade_named=0
      case " $UPGRADE_BIN " in *" all "*|*" $s "*) upgrade_named=1 ;; esac
      if [ "${kind#stock:}" != "$kind" ] && [ "$NO_REFRESH" -eq 0 ] && [ -z "$BIN_HOLD" ] && [ "$upgrade_named" -eq 0 ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
          echo "Would refresh: bin/$s (an unedited toolkit copy of ${kind#stock:} — no local changes to lose)"
        else
          cp "$src" "$dst"; chmod +x "$dst"
          echo "Refreshed: bin/$s (was an unedited toolkit copy of ${kind#stock:})"
        fi
        CHANGES=$((CHANGES + 1))
        continue
      fi
      DRIFTED="$DRIFTED $s"
      add=$(diff "$src" "$dst" | grep -c '^>' || true)
      del=$(diff "$src" "$dst" | grep -c '^<' || true)
      if case " $UPGRADE_BIN " in *" all "*|*" $s "*) true ;; *) false ;; esac; then
        if [ "$DRY_RUN" -eq 1 ]; then
          echo "Would upgrade: bin/$s (+$add/-$del local) — local copy would be backed up first"
        else
          bak="$dst.local-$(date +%Y%m%d%H%M%S)"
          cp "$dst" "$bak"; chmod -x "$bak"   # keep it readable, not runnable by mistake
          cp "$src" "$dst"; chmod +x "$dst"
          echo "Upgraded: bin/$s to the toolkit version. Your copy is kept at $(basename "$bak")."
        fi
        CHANGES=$((CHANGES + 1))
      elif [ "${kind#stock:}" != "$kind" ]; then
        if [ -n "$BIN_HOLD" ]; then
          warn "OUTDATED (unedited): bin/$s is an older toolkit copy of ${kind#stock:}, NOT refreshed: bin/$BIN_HOLD is" \
               "locally edited and $s depends on it. Accept both together: $0 $PROJECT_DIR --upgrade-bin all"
        else
          warn "OUTDATED (unedited): bin/$s is an older toolkit copy of ${kind#stock:} (--no-refresh kept it)." \
               "Upgrade it (nothing local to lose): $0 $PROJECT_DIR --upgrade-bin $s" \
               "  (all outdated scripts at once: $0 $PROJECT_DIR --upgrade-bin all)"
        fi
      else
        warn "bin/$s is LOCALLY MODIFIED (+$add lines here / -$del lines only in the template)." \
             "Not overwritten. It may be missing crash-net fixes shipped since." \
             "See what differs:  diff -u $src $dst" \
             "Accept the toolkit version (your copy is backed up):" \
             "  $0 $PROJECT_DIR --upgrade-bin $s"
        FIX_NOTE="$(known_fix_note "$s")"
        [ -n "$FIX_NOTE" ] && echo "   → $FIX_NOTE"
        if [ ! -x "$dst" ]; then
          warn "  ...and bin/$s is not executable."
        fi
      fi
    fi
  done
  if [ -n "$DRIFTED" ] && [ -z "$UPGRADE_BIN" ]; then
    echo "   (upgrade everything drifted at once with: $0 $PROJECT_DIR --upgrade-bin all)"
  fi
else
  warn "Toolkit has no project-bin/ — cannot check this project's crash net."
fi

# --- 4c. Commit-time backstop: the model-verification pre-commit hook ---------------------
# Same contract as the crash net: missing -> install, present -> leave alone. The hook is a
# git-local file, so a fresh clone on another machine has no hook until something installs
# it — this is that something, on the sync every clone is told to run after a toolkit pull.
if [ "$WIRED" -eq 1 ] && [ -x "$PROJECT_DIR/bin/install-project-hooks.sh" ] \
   && git -C "$PROJECT_DIR" rev-parse --show-toplevel >/dev/null 2>&1; then
  if ! "$PROJECT_DIR/bin/install-project-hooks.sh" --check >/dev/null 2>&1; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "Would install: the project git hooks — model-verification pre-commit, revision notes, restatement-ledger marker (bin/install-project-hooks.sh)"
    else
      "$PROJECT_DIR/bin/install-project-hooks.sh" | sed 's/^/   /' || warn "bin/install-project-hooks.sh failed — see above"
    fi
    CHANGES=$((CHANGES + 1))
  fi
fi

# --- 4a. docs/progress/RESUME.md backfill -------------------------------------------------
# CREATE-IF-ABSENT ONLY, and that is the whole contract. RESUME.md is overwritten by every
# closing session (skills/close-the-loop.md) — it is the most project-owned file in the repo, and
# refreshing it from a template would delete the state the next session was supposed to read.
#
# Backfilled here because the instruction that depends on it is stamped into every project by
# wire-agents.sh, including every project scaffolded before init-project.sh started writing this
# file. On an in-flight project the starter is honest rather than wrong: it says no session has
# closed the loop HERE (true — there is no RESUME.md) and routes to gate-check.sh for the real
# stage instead of asserting one.
if [ "$WIRED" -eq 1 ] && [ ! -f "$PROJECT_DIR/docs/progress/RESUME.md" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would create: docs/progress/RESUME.md (the file every entry point says to read first)"
  else
    mkdir -p "$PROJECT_DIR/docs/progress"
    mxtk_resume_template "$TOOLKIT_ROOT" > "$PROJECT_DIR/docs/progress/RESUME.md"
    echo "Created: docs/progress/RESUME.md — every generated entry point already told agents to"
    echo "         read it first; until now it did not exist. Overwrite it at close-the-loop."
  fi
  CHANGES=$((CHANGES + 1))
fi

# --- 4a1. CI gate: .github/workflows/toolkit-gates.yml, create-if-absent ------------------------
# The gate an agent cannot skip (bin/ci-gates.sh, on every push and PR). Never overwritten: a copy
# that differs from templates/ci/toolkit-gates.yml is reported, not replaced (bin/lib/ci-template.sh).
if [ "$WIRED" -eq 1 ]; then
  . "$TOOLKIT_ROOT/bin/lib/ci-template.sh"
  mxtk_ci_install "$TOOLKIT_ROOT" "$PROJECT_DIR" "$DRY_RUN" sync && CHANGES=$((CHANGES + 1))
fi

# --- 4b. Verification engine: tests/e2e/ (same contract as the crash net) ----------------
# project-bin/verify-module.sh has been installed by section 4 for weeks and it DRIVES
# project-tests/e2e/journey-runner.js — which reached exactly one project, by hand, and that
# hand-copy took a partial subset: every selftest (journey-runner.selftest.js, monkey.selftest.js,
# journey-rung4-scope.test.js, example.journey.json) was left behind, so the harness there cannot
# check itself. Measured on PROJECT-A, 2026-08-20.
#
# Delivery goes through bin/install-tests.sh — the shipped script — rather than a second copy of
# its loop here, for the reason the header of bin/lib/discover-brds.sh states: the fix does not
# travel. bin/lib/install-manifest.sh's _mxtk_manifest_check_tests_wiring() greps this file for
# that name and is what proves the call is still here.
#
# ASK BEFORE ACTING, exactly like the wire-agents.sh block below: install-tests.sh re-copies
# every engine file whether or not it changed, so calling it unconditionally would report work on
# a sync where nothing was due. The cheap question is asked first, per file.
#
# WHAT IS THE PROJECT'S, NOT THE TOOLKIT'S:
#   - project.config.js  — the pages, menu paths and credentials of THIS app. install-tests.sh
#     writes it from the template only when absent and refuses even under --force, so it is not
#     considered here at all.
#   - tests/e2e/artifacts/ — run output. Named by no manifest list, so nothing copies over it.
# A drifted engine file is REPORTED and kept, never overwritten — the same call section 4 makes
# for a hand-hardened exec.sh, and for the same reason.
if [ "$WIRED" -eq 1 ] && [ -x "$SCRIPT_DIR/install-tests.sh" ]; then
  E2E_SRC="$(cd "$SCRIPT_DIR/.." && pwd)/project-tests/e2e"
  E2E_DST="$PROJECT_DIR/tests/e2e"
  E2E_MISSING=""
  E2E_DRIFTED=""
  E2E_STOCK=""
  # Same hold as the crash net: helpers.js and config.js are required by every engine file, so
  # while either is hand-edited, older copies around it stay as they are and are reported.
  E2E_HOLD=""
  for t in helpers.js config.js; do
    [ -f "$E2E_SRC/$t" ] && [ -f "$E2E_DST/$t" ] || continue
    [ "$(copy_kind "project-tests/e2e/$t" "$E2E_SRC/$t" "$E2E_DST/$t")" = edited ] && E2E_HOLD="$E2E_HOLD $t"
  done
  for t in $MXTK_PROJECT_TESTS; do
    [ -f "$E2E_SRC/$t" ] || continue
    if [ ! -f "$E2E_DST/$t" ]; then
      E2E_MISSING="$E2E_MISSING $t"
    elif ! cmp -s "$E2E_SRC/$t" "$E2E_DST/$t"; then
      kind="$(copy_kind "project-tests/e2e/$t" "$E2E_SRC/$t" "$E2E_DST/$t")"
      if [ "${kind#stock:}" != "$kind" ] && [ "$NO_REFRESH" -eq 0 ] && [ -z "$E2E_HOLD" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
          echo "Would refresh: tests/e2e/$t (an unedited toolkit copy of ${kind#stock:} — no local changes to lose)"
        else
          cp "$E2E_SRC/$t" "$E2E_DST/$t"
          echo "Refreshed: tests/e2e/$t (was an unedited toolkit copy of ${kind#stock:})"
        fi
        CHANGES=$((CHANGES + 1))
      else
        [ "${kind#stock:}" != "$kind" ] && E2E_STOCK="$E2E_STOCK $t"
        E2E_DRIFTED="$E2E_DRIFTED $t"
      fi
    fi
  done
  [ -f "$E2E_DST/project.config.js" ] || E2E_MISSING="$E2E_MISSING project.config.js"

  if [ -n "$E2E_MISSING" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "Would run: bin/install-tests.sh $PROJECT_DIR  (tests/e2e/ is missing:$E2E_MISSING)"
    else
      echo "Installing the verification engine (missing:$E2E_MISSING)"
      if "$SCRIPT_DIR/install-tests.sh" "$PROJECT_DIR" | sed 's/^/   /'; then
        :
      else
        warn "bin/install-tests.sh did not complete. Everything else in this sync stands; re-run:" \
             "  $SCRIPT_DIR/install-tests.sh $PROJECT_DIR"
      fi
    fi
    CHANGES=$((CHANGES + 1))
  fi

  # Hand-edited drift is reported, not healed (unedited older copies were refreshed above).
  # install-tests.sh already keeps a differing file and says so; naming it here is what makes
  # a sync tell you the engine is behind, which is the whole reason this script exists.
  # --force is deliberately NOT offered automatically: it is the caller's decision, exactly as
  # --upgrade-bin is for the crash net.
  if [ -n "$E2E_STOCK" ]; then
    if [ -n "$E2E_HOLD" ]; then
      warn "tests/e2e/ unedited older copies NOT refreshed:$E2E_STOCK" \
           "Held back because tests/e2e/$(echo $E2E_HOLD | sed 's/ /, tests\/e2e\//g') is locally edited and every engine file requires it."
    else
      warn "tests/e2e/ unedited older copies kept by --no-refresh:$E2E_STOCK"
    fi
  fi
  if [ -n "$E2E_DRIFTED" ]; then
    warn "tests/e2e/ file(s) differ from the toolkit engine:$E2E_DRIFTED" \
         "Not overwritten — they may be locally hardened, or they may be missing fixes shipped since." \
         "See what differs:  diff -u $E2E_SRC/<file> $E2E_DST/<file>" \
         "Accept the toolkit versions:  $SCRIPT_DIR/install-tests.sh $PROJECT_DIR --force" \
         "(--force still refuses to touch project.config.js.)"
  fi

  # project.config.js is the project's, so no sync path ever refreshes it — which means a fix to
  # the TEMPLATE reaches only projects scaffolded after the fix. The F-042 root-walk fix
  # (2026-08-28) is exactly such a fix: on a two-tree layout (model under app/, tests/e2e at the
  # repo root) the old findRoot() walked ancestors only, never entered the sibling app/, and every
  # derived path in the config pointed at the repo root instead of the model. Detection is a grep
  # for the fix's own marker; the warning fires only where the layout actually bites — a project
  # whose .mpr sits under app/. Advisory only: the file is hand-edited per project, so the fix is
  # ported by hand (copy the findRoot/designPath blocks from the template), never by overwrite.
  PC_JS="$E2E_DST/project.config.js"
  if [ -f "$PC_JS" ] && ls "$PROJECT_DIR/app/"*.mpr >/dev/null 2>&1 \
     && ! grep -q "PROJECT_ROOT" "$PC_JS"; then
    warn "tests/e2e/project.config.js predates the F-042 two-tree root fix (2026-08-28) and this" \
         "project's .mpr lives under app/ — its findRoot() cannot find the model, so every derived" \
         "path (root, mpr, ds.css) is wrong. Port the findRoot()/designPath() blocks from" \
         "$E2E_SRC/project.config.template.js by hand (this file is the project's; sync never rewrites it)."
  fi
fi

# ── Agent entry points ───────────────────────────────────────────────────────────────────
# Same story as the lint rules directly BELOW, for the same reason: `mxcli init` regenerates
# AGENTS.md, CLAUDE.md and the per-tool pointer files, dropping the block that routes an agent
# to RESUME.md. Without this call the wiring only ever reached projects created AFTER it
# existed — and the projects most likely to be opened in Copilot or Cursor are the ones already
# in flight, not the ones scaffolded today. PROJECT-C sat unwired for exactly that reason.
#
# Safe by construction, matching this script's contract: wire-agents.sh preserves every file
# that already exists, backs up to .mxtk-backup/, and reports what it suppressed rather than
# adopting it. It is a no-op on a project that is already wired.
#
# Gated on WIRED like the two blocks above, so a mistyped path cannot scatter tool config into
# an unrelated directory.
#
# ASK BEFORE ACTING. wire-agents.sh calls `mxcli init`, which REGENERATES the entry points and
# then restores the preserved originals from .mxtk-backup/ — so every invocation leaves another
# timestamped backup set behind, whether or not anything needed doing. Calling it unconditionally
# made this script's own claim above ("no-op on a project that is already wired") false: four new
# files in .mxtk-backup/ per sync, forever, on a project where nothing had changed. `--check`
# writes nothing and exits non-zero only when wiring is actually missing, so it is the cheap
# question to ask first. Found 2026-08-19 by syncing one project four times and counting.
if [ "$WIRED" -eq 1 ] && [ -x "$SCRIPT_DIR/wire-agents.sh" ]; then
  if "$SCRIPT_DIR/wire-agents.sh" "$PROJECT_DIR" --check >/dev/null 2>&1; then
    :   # already wired — say nothing and touch nothing
  elif [ "$DRY_RUN" -eq 1 ]; then
    echo "Would run: bin/wire-agents.sh $PROJECT_DIR  (entry points are missing the wiring block)"
  elif ! "$SCRIPT_DIR/wire-agents.sh" "$PROJECT_DIR"; then
    warn "Agent wiring did not complete. Everything else in this sync stands; re-run:"
    warn "  $SCRIPT_DIR/wire-agents.sh $PROJECT_DIR"
  fi
fi

# ── Exec approval knob: repair item 3 in place where wiring already exists ────────────────
#
# WHY (2026-09-15, user complaint: "I'm going a bit insane of claude keeping to asking me if
# they can run an exec mdl"). bin/exec-approval.sh gives item 3 above a switch (ask|auto), but
# the block just above only re-runs wire-agents.sh when a stamped file is MISSING its marker —
# `wire-agents.sh --check` tests has_mark(), never the CONTENT inside it — so a project wired
# before this fix carries the old "without asking the user first — every time" sentence
# through every future sync, forever, even though wire-agents.sh's own comment says the block
# "is replaced wholesale on every re-run" (true only if something re-runs it, which nothing
# did for a project already past the has_mark check).
#
# Does NOT call wire-agents.sh: that runs `mxcli init` and gives up silently ("mxcli not
# found ... Skipping generation") on a machine where the binary is not yet installed — exactly
# the kind of machine most likely to be mid-sync right after a fresh clone, which would make
# this fix depend on the one thing it must not depend on. A plain text rewrite has no such
# dependency, so it fixes the wording whether or not mxcli is on this machine.
#
# Same shape as 2e above: match each item 3's boundary by literal PREFIX (index(), never a
# backslashed regex through an awk -v value — a `-v` value passed through gawk's escape
# processing is what turned "^\\|" into "^|" and clobbered a whole file in CI, 2026-09-12;
# bin/check-portability.sh's rule. The replacement text has no backslashes in it either way).
# Bounded by the line that starts item 4, so items 1, 2, 5 and everything outside the range
# are untouched. Runs over every file wire-agents.sh itself stamps, in both its formats — the
# item-3 text itself is shared with wire-agents.sh via bin/lib/wiring-item3.sh, sourced above.
#
# TWO WORDINGS TO CATCH (2026-09-16). This block has already had to chase item 3 twice: the
# pre-2026-09-15 wording ("without asking the user first — every time", prefix "3. **Never
# run") and the 2026-09-15 wording that introduced the knob but still defaulted it to `ask`
# ("3. **Before any ...", containing the literal phrase "`ask` (the default)"). The new,
# 2026-09-16 text also starts "3. **" but with a different, unique prefix ("3. **Exec approval
# defaults"), so a plain prefix match can no longer tell "still says ask is default" apart from
# "already rewritten" — hence the optional 5th `needle` arg: when given, the block between
# start and end must contain it or nothing is rewritten. The needle is exactly the phrase the
# rewrite removes, so a second sync run is a true no-op.
_ea_rewrite_item3() {   # $1=file  $2=start-prefix  $3=end-prefix  $4=replacement text  $5=needle (optional)
  f="$1"; start="$2"; endp="$3"; repl="$4"; needle="${5:-}"
  grep -q "mxtk:wiring:start" "$f" 2>/dev/null || return 1
  grep -qF -- "$start" "$f" 2>/dev/null || return 1
  if [ -n "$needle" ]; then
    # Word-wrapped prose can split the needle phrase across two lines (this file's own item 3
    # text does exactly that: "`ask` (the" / "default) ->"), so the block is flattened to a
    # single space-normalised line before the literal search — a line-by-line grep would miss
    # a wrapped phrase and silently never repair it.
    _blk="$(awk -v start="$start" -v endp="$endp" '
      BEGIN { skip = 0 }
      { if (skip) { if (index($0, endp) == 1) { exit }; print; next }
        if (index($0, start) == 1) { print; skip = 1 } }
    ' "$f" | tr '\n' ' ' | tr -s ' ')"
    grep -qF -- "$needle" <<<"$_blk" || return 1
  fi
  [ "$DRY_RUN" -eq 1 ] && return 0
  _tmp="$(mktemp "${TMPDIR:-/tmp}/eaitem3.XXXXXX")" || return 2
  _rf="$(mktemp "${TMPDIR:-/tmp}/eaitem3r.XXXXXX")" || { rm -f "$_tmp"; return 2; }
  # BSD awk (stock macOS) rejects a newline inside -v ("awk: newline in string"), so the
  # replacement text is streamed from a file, as the Q9 repair does. Return 2 (not 0) when awk
  # fails so the caller warns instead of reporting a rewrite that never happened.
  printf '%s\n' "$repl" > "$_rf" || { rm -f "$_tmp" "$_rf"; return 2; }
  if awk -v start="$start" -v endp="$endp" -v rf="$_rf" '
    BEGIN { skip = 0 }
    { if (skip) { if (index($0, endp) == 1) { skip = 0 } else { next } }
      if (!skip && index($0, start) == 1) {
        while ((getline l < rf) > 0) print l
        close(rf); skip = 1; next }
      print }
  ' "$f" > "$_tmp" && [ -s "$_tmp" ]; then
    cat "$_tmp" > "$f"
    rm -f "$_tmp" "$_rf"
    return 0
  fi
  rm -f "$_tmp" "$_rf"
  return 2
}
# Report one item-3 rewrite attempt: $1=rc of _ea_rewrite_item3  $2=label  $3=dry text  $4=done text
_ea_report_item3() {
  case "$1" in
    0) if [ "$DRY_RUN" -eq 1 ]; then echo "Would rewrite: $2 item 3 — $3"
       else echo "Rewrote: $2 item 3 — $4"; fi
       CHANGES=$((CHANGES + 1)) ;;
    2) warn "$2 item 3 rewrite FAILED (awk error or temp file); file left unchanged." "Re-run sync, or edit item 3 by hand." ;;
  esac
}
_ea_try_item3() {   # $1=file $2=label $3=md/hash text $4=prefix of "3. **"  — tries both wordings
  _p="$4"; _rc=0
  _ea_rewrite_item3 "$1" "${_p}3. **Never run" "${_p}4. **" "$3" || _rc=$?
  if [ "$_rc" -ne 1 ]; then
    _ea_report_item3 "$_rc" "$2" "carries the old \"without asking the user first — every time\" wording" "the old \"without asking the user first — every time\" wording is now the exec-approval knob (bin/exec-approval.sh)."
    return
  fi
  _rc=0
  _ea_rewrite_item3 "$1" "${_p}3. **Before any" "${_p}4. **" "$3" '`ask` (the default)' || _rc=$?
  _ea_report_item3 "$_rc" "$2" "still says \`ask\` is the default; exec approval now defaults to \`auto\`" "flipped from \"\`ask\` (the default)\" wording to auto-default (bin/exec-approval.sh)."
}
if [ "$WIRED" -eq 1 ]; then
  _EA_NEW3_MD="$(wiring_item3_md "$TOOLKIT_ROOT")"
  _EA_NEW3_HASH="$(wiring_item3_hash "$TOOLKIT_ROOT")"
  for rel in AGENTS.md CLAUDE.md .github/copilot-instructions.md .cursorrules .windsurfrules; do
    f="$PROJECT_DIR/$rel"
    [ -f "$f" ] || continue
    _ea_try_item3 "$f" "$rel" "$_EA_NEW3_MD" ""
  done
  f="$PROJECT_DIR/.aider.conf.yml"
  [ -f "$f" ] && _ea_try_item3 "$f" ".aider.conf.yml" "$_EA_NEW3_HASH" "# "
fi

# ── Per-harness auto-run allow-list: report only, never write ────────────────────────────
# install-harness-permissions.sh merges the safe-wrapper allow-list into every harness's own
# file (Claude's .claude/settings.json + settings.local.json, Copilot's .vscode/settings.json,
# Aider's .aider.conf.yml) at scaffold time (init-project.sh). A project scaffolded before that
# call existed, or one whose file was hand-edited since, can silently fall out of sync — and
# unlike the exec-approval item-3 rewrite above, there is no safe way to REPAIR this from
# sync-project.sh itself: writing to any of these files here would race a live agent session
# reading the same file. So this only runs --check and reports what's missing, same as the
# wire-agents --check probe above; the fix is the one-line re-run this prints. ONE exception,
# below: the Claude Code hook lines, repaired only in a project that installed the profile.
if [ "$WIRED" -eq 1 ] && [ -x "$SCRIPT_DIR/install-harness-permissions.sh" ]; then
  if ! _PERM_OUT="$("$SCRIPT_DIR/install-harness-permissions.sh" "$PROJECT_DIR" --check 2>&1)"; then
    warn "$PROJECT_DIR is missing per-harness auto-run allow-list entries for the toolkit's safe wrappers (bin/exec.sh and friends) — those harnesses will prompt on every one of those calls, which defeats bin/exec-approval.sh --set auto. Re-run:" \
         "$SCRIPT_DIR/install-harness-permissions.sh $PROJECT_DIR"
    echo "$_PERM_OUT" | sed 's/^/   /'
  fi
  # The hooks (SessionStart session-check, PostToolUse look-ledger seen, PreToolUse raw-exec-guard). Without the
  # look-ledger hook seen.tsv stays empty and the owed-LOOK count reads "0 seen" for pages that
  # were looked at (field: a lab project, 22 of 31 pages had screenshots, ledger said 0 seen).
  #
  # This is the one place sync writes .claude/settings.json, so it is narrow: it repairs only a
  # project that installed the permission profile before (install-claude-permissions.sh
  # --consent-check); a project that never did (declined, or not asked yet) gets a WARN and the
  # one-line command instead. Opt out for good: touch <project>/.mxtk/no-hook-repair (also
  # silences doctor). Racing a live session: the write is one small file written once, and only
  # when a hook line is missing, i.e. at most once per project.
  _HOOKS_CMD="$SCRIPT_DIR/install-claude-permissions.sh $PROJECT_DIR --hooks-only"
  if [ -x "$SCRIPT_DIR/install-claude-permissions.sh" ] && [ ! -f "$PROJECT_DIR/.mxtk/no-hook-repair" ] \
     && ! "$SCRIPT_DIR/install-claude-permissions.sh" "$PROJECT_DIR" --hooks-only --check >/dev/null 2>&1; then
    if ! "$SCRIPT_DIR/install-claude-permissions.sh" "$PROJECT_DIR" --consent-check >/dev/null 2>&1; then
      warn "the project's .claude/settings.json has no look-ledger / session-check hook (or no raw-exec-guard hook), and this project has not installed the permission profile, so sync did not add them. The look ledger reads 0 seen without the look hook. To add just the hooks:" \
           "$_HOOKS_CMD" \
           "(to stop this warning: touch $PROJECT_DIR/.mxtk/no-hook-repair)"
    elif [ "$DRY_RUN" -eq 1 ]; then
      echo "Would add: Claude Code hooks (session-check, look-ledger seen, raw-exec-guard) to .claude/settings.json"
      CHANGES=$((CHANGES + 1))
    elif "$SCRIPT_DIR/install-claude-permissions.sh" "$PROJECT_DIR" --hooks-only >/dev/null 2>&1; then
      echo "Added: Claude Code hooks (session-check, look-ledger seen, raw-exec-guard) to .claude/settings.json (it was missing one or more). Opt out: touch $PROJECT_DIR/.mxtk/no-hook-repair"
      CHANGES=$((CHANGES + 1))
    else
      warn "could not add the Claude Code hooks to $PROJECT_DIR/.claude/settings.json (hand-formatted or invalid JSON; it was not touched). Add the hook lines yourself, or run:" \
           "$_HOOKS_CMD"
    fi
  fi
fi

# ── Local secrets file: .env stays out of git ─────────────────────────────────────────────
# .env holds DEMO_PASSWORD and other local secrets; the build plan names the variable only (#893).
if [ "$WIRED" -eq 1 ] && [ -e "$PROJECT_DIR/.git" ] \
   && ! git -C "$PROJECT_DIR" check-ignore -q --no-index .env 2>/dev/null; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would add: .env to .gitignore (local secrets, never committed)"
    CHANGES=$((CHANGES + 1))
  else
    _gi_rc=0
    mxtk_gitignore_ensure "$PROJECT_DIR/.gitignore" .env '' '# Local secrets (DEMO_PASSWORD, ...) — never committed; the build plan names the variable only' '.env' || _gi_rc=$?
    case "$_gi_rc" in
      0) echo "Added: .env to .gitignore (local secrets)"; CHANGES=$((CHANGES + 1)) ;;
      1) echo "Note: .env is already in .gitignore but git does not treat it as ignored — check for a later '!' line or the file's line endings." ;;
      *) warn "could not write $PROJECT_DIR/.gitignore — add .env to it yourself." ;;
    esac
  fi
fi

# ── Loop ledgers: .claude/loop/ is machine state, keep it out of git (#941) ──────────────
# close-task.sh, look-ledger.sh, ready.sh, ci-gates.sh and gate-check.sh all state it is ignored;
# a project scaffolded before #941 has no line for it. Same shape as the .env block above.
if [ "$WIRED" -eq 1 ] && [ -e "$PROJECT_DIR/.git" ] \
   && ! git -C "$PROJECT_DIR" check-ignore -q --no-index .claude/loop/x 2>/dev/null; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would add: /.claude/loop/ to .gitignore (machine-local loop ledgers)"
    CHANGES=$((CHANGES + 1))
  else
    _gi_rc=0
    mxtk_gitignore_ensure "$PROJECT_DIR/.gitignore" .claude/loop '' '# Machine-local loop ledgers (lint, dispatch, look, verify) — summaries are committed under docs/' '/.claude/loop/' || _gi_rc=$?
    case "$_gi_rc" in
      0) echo "Added: /.claude/loop/ to .gitignore (machine-local loop ledgers)"; CHANGES=$((CHANGES + 1)) ;;
      1) echo "Note: /.claude/loop/ is already in .gitignore but git does not treat it as ignored — check for a later '!' line or the file's line endings." ;;
      *) warn "could not write $PROJECT_DIR/.gitignore — add /.claude/loop/ to it yourself." ;;
    esac
  fi
fi

# ── Progress report session cache: machine-local, keep it out of git ─────────────────────
# It holds absolute session-log paths (user name, session ids). Same shape as doctor.sh's
# receipt and toolkit.env lines; a project synced from an older toolkit has no such line.
# -e, not -d: in a git worktree .git is a file. --no-index: a tracked file is never "ignored" otherwise.
if [ "$WIRED" -eq 1 ] && [ -e "$PROJECT_DIR/.git" ] \
   && ! git -C "$PROJECT_DIR" check-ignore -q --no-index .claude/progress-report-sessions.txt 2>/dev/null; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would add: /.claude/progress-report-sessions.txt to .gitignore (machine-local cache)"
    CHANGES=$((CHANGES + 1))
  else
    # rc 1 = the entry is already a line of the file (e.g. CRLF) yet git reports it not ignored
    # (a later `!` line, or a git that does not strip the CR): appending a duplicate would not help.
    _gi_rc=0
    mxtk_gitignore_ensure "$PROJECT_DIR/.gitignore" /.claude/progress-report-sessions.txt '' '# Machine-local progress report session cache (absolute session-log paths)' '/.claude/progress-report-sessions.txt' || _gi_rc=$?
    case "$_gi_rc" in
      0) echo "Added: /.claude/progress-report-sessions.txt to .gitignore (machine-local cache)"; CHANGES=$((CHANGES + 1)) ;;
      1) echo "Note: /.claude/progress-report-sessions.txt is already in .gitignore but git does not treat it as ignored — check for a later '!' line or the file's line endings." ;;
      *) warn "could not write $PROJECT_DIR/.gitignore — add /.claude/progress-report-sessions.txt to it yourself." ;;
    esac
  fi
fi
if [ "$WIRED" -eq 1 ] && [ -e "$PROJECT_DIR/.git" ] \
   && git -C "$PROJECT_DIR" ls-files --error-unmatch .claude/progress-report-sessions.txt >/dev/null 2>&1; then
  echo "Note: .claude/progress-report-sessions.txt is already tracked by git; untrack it with: git rm --cached .claude/progress-report-sessions.txt"
fi

# ── mxcli binary in the project root: per platform, ~100 MB, keep it out of git (#980) ──────
# doctor.sh --install fetches mxcli.exe (Git Bash) or mxcli; `mxcli init` leaves the Linux build
# for the Dev Container. A project scaffolded before #980 has no line for either; field case: a
# `git add -A` committed a 117 MB mxcli.exe. Only a binary that is actually there gets a line.
for _mx in mxcli.exe mxcli; do
  [ "$WIRED" -eq 1 ] && [ -e "$PROJECT_DIR/.git" ] && [ -f "$PROJECT_DIR/$_mx" ] || continue
  git -C "$PROJECT_DIR" check-ignore -q --no-index "$_mx" 2>/dev/null && continue
  if git -C "$PROJECT_DIR" ls-files --error-unmatch "$_mx" >/dev/null 2>&1; then
    echo "Note: $_mx is tracked by git (a per-platform ~100 MB binary); untrack it with: git rm --cached $_mx  (then sync again)"
    continue
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would add: /$_mx to .gitignore (the mxcli binary, per platform)"
    CHANGES=$((CHANGES + 1))
    continue
  fi
  _gi_rc=0
  mxtk_gitignore_ensure "$PROJECT_DIR/.gitignore" "$_mx" '' '# The mxcli binary (per platform, ~100 MB) — never committed' "/$_mx" || _gi_rc=$?
  case "$_gi_rc" in
    0) echo "Added: /$_mx to .gitignore (the mxcli binary, per platform)"; CHANGES=$((CHANGES + 1)) ;;
    1) echo "Note: /$_mx is already in .gitignore but git does not treat it as ignored — check for a later '!' line or the file's line endings." ;;
    *) warn "could not write $PROJECT_DIR/.gitignore — add /$_mx to it yourself." ;;
  esac
done

# ── Starlark lint rules ──────────────────────────────────────────────────────────────────
# Gated on WIRED for the same reason as the crash net: a mistyped path must not scatter
# .star files into an unrelated directory. Unlike the crash net this is also a REPAIR path,
# not only a first install — `mxcli init` reverts these rules on its own, so re-running sync
# is the documented way to get a project's lint back after anyone re-inits it.
#
# THIS MUST RUN AFTER THE WIRING BLOCK ABOVE, not before it. Three toolkit rules
# (conv010_act_microflow_content, data_change_microflows, entity_business_key) also ship with
# mxcli, so the `mxcli init` inside wire-agents.sh overwrites them with its stock versions.
# Installed first, they were reverted seconds later by this same script, and the next sync
# dutifully "restored" them again — 3 artifacts reported updated on every run, forever, with
# the project never actually converging. Same fix as cdec1c4 made in init-project.sh, which
# never travelled to this file. Found 2026-08-19.
if [ "$WIRED" -eq 1 ]; then
  mxtk_install_lint_rules "$(cd "$SCRIPT_DIR/.." && pwd)" "$PROJECT_DIR" "$DRY_RUN" "$UPGRADE_LINT"
  CHANGES=$((CHANGES + ${MXTK_LINT_CHANGES:-0}))
  # SEC014 says "not configured" here, on every sync, never on exec (bin/lib/sec014-notice.sh).
  # A NOTE, not warn(): a fresh scaffold has not decided yet, and a pristine sync must stay
  # clean under --strict (tests/wave2/test-bug12-sync.sh T0).
  . "$SCRIPT_DIR/lib/sec014-notice.sh"
  if _sec014_msg=$(mxtk_sec014_notice "$PROJECT_DIR"); then
    echo "NOTE: $_sec014_msg" | sed '2,$s/^/      /'
  fi
fi

# --- 4d. Studio Pro merge safety: property sets, once per mxcli version (#295) -------------
# Units an mxcli before v0.26 wrote can lack Studio Pro's full property set; the model passes
# mx check, the build and the runtime, and Studio Pro's merge/diff throws. Sync is the step a
# project runs after an upgrade, so it runs the READ-ONLY check (`doctor.sh --property-sets
# --if-stale`: skipped when it already ran for the installed mxcli) and never the repair —
# that is `doctor.sh --fix-property-sets`, through exec.sh's gate, on the user's say-so.
if [ "$WIRED" -eq 1 ] && [ -x "$SCRIPT_DIR/doctor.sh" ] \
   && { [ -x "$PROJECT_DIR/mxcli" ] || [ -x "$PROJECT_DIR/mxcli.exe" ]; }; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "Would run: bin/doctor.sh --property-sets --if-stale (read-only model check; skipped when it already ran for this mxcli)"
  else
    _ps_rc=0
    # Sync's own, shorter bound (doctor's default is 300 s): the output is captured, so say
    # up front how long this may sit quiet.
    _ps_t="${MXTK_PROPSETS_TIMEOUT:-120}"
    echo "   checking property sets (read-only, up to ${_ps_t}s)…"
    _ps_out="$(MXTK_PROPSETS_TIMEOUT="$_ps_t" "$SCRIPT_DIR/doctor.sh" --property-sets --if-stale "$PROJECT_DIR" 2>&1)" || _ps_rc=$?
    # rc 3 (an mxcli before v0.26 cannot check) and rc 4 (the check itself failed) are not
    # findings about the model, so doctor's WARN line for them is relabelled, not shown as one.
    if [ "$_ps_rc" -eq 3 ] || [ "$_ps_rc" -eq 4 ]; then
      printf '%s\n' "$_ps_out" | grep -v '^[[:space:]]*$' | sed -e 's/^  WARN  /  info  /' -e 's/^/   /' || true
    else
      printf '%s\n' "$_ps_out" | grep -v '^[[:space:]]*$' | sed 's/^/   /' || true
    fi
    case "$_ps_rc" in
      0|2) ;;
      3) echo "   (the project's mxcli predates 'fix property-sets', v0.26.0 — upgrade it before a Team Server merge)" ;;
      4) _ps_why="$(printf '%s\n' "$_ps_out" | sed -n 's/^  WARN  property sets: //p' | head -1)"
         echo "   could not check property sets: ${_ps_why:-see above} — not recorded; the next sync re-checks" ;;
      1) if grep -q -- '  NEEDS ' <<<"$_ps_out"; then
           warn "property sets: Studio Pro's merge/diff can throw on this model (see above). Repair, gated:" \
                "bin/doctor.sh --fix-property-sets '$PROJECT_DIR'"
         else  # only FAILED / MIXED rows (mxcli v0.29+): nothing the guarded repair can clear
           warn "property sets: Studio Pro's merge/diff can throw on this model (see above)." \
                "--fix-property-sets cannot clear these rows; doctor's notes above say what can"
         fi ;;
      *) echo "   property-set check exited $_ps_rc — see above" ;;
    esac
  fi
fi

# ── Script smoke — do the refreshed copies actually load on THIS machine? ────────────────
# A sync can install or refresh scripts that then cannot run here (CRLF from a Windows
# editor, a bashism this bash rejects) and nothing would say so until a stage depends on
# them. Same probe doctor.sh runs, parse-level only, seconds. A failure is a warning in the
# sync's own terms — the copies are correct, the MACHINE can't run them — and the FAIL lines
# it prints name the file.
if [ "$WIRED" -eq 1 ] && [ "$DRY_RUN" -eq 0 ] && [ -x "$SCRIPT_DIR/check-scripts.sh" ]; then
  if ! "$SCRIPT_DIR/check-scripts.sh" "$PROJECT_DIR"; then
    warn "script(s) that will not load on this machine — see the FAIL lines above, and run" \
         "bin/doctor.sh '$PROJECT_DIR' for the environment picture."
  fi
fi

echo ""
VERB="updated"; [ "$DRY_RUN" -eq 1 ] && VERB="would be updated"
if [ "$CHANGES" -gt 0 ]; then
  echo "$CHANGES artifact(s) $VERB. Also tell the active session: 'the toolkit changed —"
  echo "re-read runbook §1b plus your stage's section and CLAUDE.local.md before acting.'"
  echo "(Not README.md or the whole runbook: gate-check prints your stage's line spans.)"
elif [ "$WARNINGS" -eq 0 ]; then
  echo "All copied artifacts up to date. Referenced skills update via git pull alone —"
  echo "if the session started before the pull, have it re-read runbook §1b plus its stage's section."
fi
# Never close with "up to date" while warnings are on screen — that line is what made a stale
# crash net read as a clean sync.
if [ "$WARNINGS" -gt 0 ]; then
  echo "$WARNINGS warning(s) — this project is NOT fully in sync. Resolve them above."
  [ "$STRICT" -eq 1 ] && exit 3
fi
exit 0
