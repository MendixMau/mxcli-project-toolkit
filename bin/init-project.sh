#!/usr/bin/env bash
# Stage P scaffold — creates intake.md / PROJECT.md skeletons for a new conversion project
# and renders the initial index.html dashboard via gate-check.sh.
#
# Idempotent: never overwrites a file that already exists. Safe to re-run.
#
# Usage: bin/init-project.sh <project-dir> [--ignore-sources|--track-sources]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# What a project gets installed — agents and project-bin scripts — comes from ONE manifest
# that sync-project.sh and init-agents.sh read too. This script used to carry its own copy
# and fell two scripts behind sync's (conformance-check.sh, graph-sweep.sh), which are the
# instruments review-agent.md needs. A fresh project got neither the agent nor its tools.
. "$SCRIPT_DIR/lib/install-manifest.sh"
. "$SCRIPT_DIR/lib/install-lint-rules.sh"
. "$SCRIPT_DIR/lib/gitignore-ensure.sh"   # CRLF-safe .gitignore appends (mxtk_gitignore_has / _ensure)

# The baseline routing block this script writes into CLAUDE.local.md is NOT a heredoc copy of
# the README's table any more. It is rendered from bin/lib/skill-routing.tsv — the same table
# gate-check.sh's stage map, the agent templates and sync-project.sh read. A hand-kept copy
# here is how facts-lock.sh ended up routed in 1 of 6 projects.
. "$SCRIPT_DIR/lib/skill-routing.sh"

# The intake.md template. ONE copy, in bin/lib/intake-template.sh, because sync-project.sh
# repairs the same file and needs the same text — see that file's header for what the two
# hand-kept copies cost.
. "$SCRIPT_DIR/lib/intake-template.sh"

# The triage.md template — Stage 0's one required artifact. Same one-copy arrangement as the
# intake template above, for the same reason: sync-project.sh refreshes untouched scaffolds and
# needs the identical text. Until this existed, gate-check.sh REQUIRED triage.md and nothing
# wrote it; the one project that hand-typed it drifted on the reuse-vs-build-new question the
# skill bolds twice. See bin/lib/triage-template.sh's header.
. "$SCRIPT_DIR/lib/triage-template.sh"

# The docs/progress/RESUME.md starter. Same one-copy arrangement as the two templates above.
# wire-agents.sh stamps "Read docs/progress/RESUME.md first, and nothing else yet" into all six
# generated entry points, and until this existed nothing in the init path created docs/ at all —
# so a project's very first instruction, in every tool, pointed at a missing file. See the header
# of bin/lib/resume-template.sh.
. "$SCRIPT_DIR/lib/resume-template.sh"

# The CLAUDE.local.md "Session-start ritual" section. Same one-copy arrangement: sync-project.sh
# heals the older, longer section and needs both texts. Why it is short: its header (#288).
. "$SCRIPT_DIR/lib/ritual-template.sh"
# The PROJECT.md "## Change log" section (skills/change-intake.md) — one copy, shared with
# sync-project.sh, which appends it to projects scaffolded before it existed.
. "$SCRIPT_DIR/lib/change-log.sh"
. "$SCRIPT_DIR/lib/register-skeleton.sh"

# SOURCES_MODE: ask | ignore | track. "ask" prompts only when stdin is a TTY; with no TTY it
# ignores and says so. Ignoring is the default because a source drop is routinely hundreds of
# MB of someone else's code, and the first time you find out it was committed is when you try
# to push. --track-sources is for the case where the source genuinely belongs in this repo.
SOURCES_MODE="ask"
PROJECT_DIR=""
REPOINT=0          # --repoint: rewrite an old toolkit root in CLAUDE.local.md / .claude/settings*.json (#996)
REPOS_MODE=""      # --repos=ask|teamserver|github|both|none: opt-in git remote setup (bin/lib/repo-setup.sh)
REPOS_UNSCANNED=0  # --repos-unscanned-ok: allow GitHub creation without a leak-guard scan (non-interactive override)
REPOS_DRY=0        # --dry-run: the repository step prints what it would create and creates nothing
COMPANY_BRAIN=""   # --company <dir>: wire a company brain (skills/company-brain.md) after scaffolding

while [ $# -gt 0 ]; do
  case "$1" in
    --ignore-sources) SOURCES_MODE="ignore" ;;
    --track-sources)  SOURCES_MODE="track" ;;
    --company)        COMPANY_BRAIN="${2:-}"; shift ;;
    --repoint)        REPOINT=1 ;;
    --repos=*)        REPOS_MODE="${1#--repos=}"
                      case "$REPOS_MODE" in ask|teamserver|github|both|none) ;; *) echo "Unknown --repos value: $REPOS_MODE (ask|teamserver|github|both|none)" >&2; exit 1 ;; esac ;;
    --dry-run)        REPOS_DRY=1 ;;
    --repos-unscanned-ok) REPOS_UNSCANNED=1 ;;
    -h|--help)
      echo "Usage: $0 <project-dir> [--ignore-sources|--track-sources] [--company <company-brain-dir>] [--repoint] [--repos=ask|teamserver|github|both|none] [--dry-run] [--repos-unscanned-ok]"
      echo "  --repos=ask         detect, then ask y/N before each create step (the default on a TTY; an earlier 'no' is remembered)"
      echo "  --repos=github|both|teamserver  an EXPLICIT yes: creates the private GitHub repo with NO y/N prompt (still leak-guarded)"
      echo "  --repos=none        do nothing (the default without a TTY, or under Interview mode: auto)"
      echo "  --dry-run           repository step only: print what would be created, create nothing"
      echo "  --repos-unscanned-ok  allow GitHub creation when the leak guard or its denylist is missing (otherwise refused)"
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 <project-dir> [--ignore-sources|--track-sources] [--company <company-brain-dir>] [--repoint] [--repos=ask|teamserver|github|both|none] [--dry-run]" >&2
      exit 1
      ;;
    *)
      if [ -n "$PROJECT_DIR" ]; then
        echo "Unexpected extra argument: $1" >&2
        exit 1
      fi
      PROJECT_DIR="$1"
      ;;
  esac
  shift
done

if [ -z "$PROJECT_DIR" ]; then
  echo "Usage: $0 <project-dir> [--ignore-sources|--track-sources] [--company <company-brain-dir>] [--repoint] [--repos=ask|teamserver|github|both|none] [--dry-run]" >&2
  exit 1
fi

if [ ! -d "$PROJECT_DIR" ]; then
  mkdir -p "$PROJECT_DIR"
  echo "Created: $PROJECT_DIR"
fi

INTAKE="$PROJECT_DIR/intake.md"
PROJECT_MD="$PROJECT_DIR/PROJECT.md"

if [ -f "$INTAKE" ]; then
  echo "Skip: intake.md already exists — not overwritten."
else
  # The pre-filled bodies must carry NO answer marker.
  #
  # They used to read "Unverified — how to verify: ...", which is one of the two forms
  # check_stage_P() accepts — so `gate-check.sh <dir> P` reported
  #   "PASS — all 9 intake questions carry an answer marker"
  # on a project that was two seconds old, before a single question had been asked. The
  # generator was manufacturing the gate's own pass condition. Reported from a Copilot/Windows
  # dry run, 2026-08-19, and reproduced here.
  #
  # "Unverified — how to verify: ..." stays a legitimate ANSWER: it means the question was
  # asked and the answer is pending. It is not a legitimate PLACEHOLDER. So the scaffold says
  # "_Not yet asked._" instead, which normalises (check_stage_P strips leading [ \t>*_-]) to
  # "not yet asked._ how to verify: ..." — matching neither marker branch, failing the gate,
  # and naming the section. Same shape as the "- Status: Not Answered" case pinned by
  # tests/wave2/test-stage-p.sh T3.
  #
  # sync-project.sh's q9_current_text() mirrors Q9 below verbatim. Change both together, or
  # --repair-intake writes the false-green back into a project.
  #
  # WHY THESE NINE, and why the interview-mode question is pinned at "## 9."
  #
  # The nine used to be almost entirely logistical — which source folder, which stray
  # documents, fresh-or-continuation, which Mendix version. Four of those broke the runbook's
  # own first rule (§1 step 1: "never ask what it can derive"), and the Copilot dry run of
  # 2026-08-19 showed it in the agent's own words: its recommendation for "fresh or
  # continuation?" was "(a) — this project was just reset to a clean slate", and for the
  # Mendix version, "let me inspect the .mpr and confirm rather than guessing". Those are not
  # questions, they are the agent asking the human to rubber-stamp its own homework. A fifth
  # (single-app vs multi-app split) could not be answered at all at Stage P — its own hint
  # said "assess during Stage 0 triage".
  #
  # Meanwhile the questions that decide how the whole pipeline should run were not asked
  # anywhere gate-check can see:
  #   - the ENTRY MODE, which conversion-runbook.md §"Entry Modes" calls "a Stage-P interview
  #     decision, not a silent inference" — and which has already caused one real misrouting
  #     (2026-07-14, a specs+source project classified greenfield, proposing to skip 0-4);
  #   - what the project IS (POC / hard-date replacement / open-ended) and what drives it,
  #     which lived only in the Stage 0 scope brainstorm (runbook §1, "What is this project
  #     actually for (POC, replacement, demo)?") — ungated, so nothing checked it happened;
  #   - the standing open-floor question the runbook mandates at every checkpoint.
  # The logistical questions were gated; the strategic ones were not. That is backwards.
  #
  # So: Q1-Q8 are the things only a human can answer, at a stage where they can answer them.
  # The derivable four become agent homework, presented as "I found X — confirm?" per the
  # six-step protocol's step 2. The multi-app split moves to Stage 0 and DTAP to Stage 3,
  # where each is actually answerable.
  #
  # Q9 STAYS AT NUMBER 9, with this exact heading. "## 9." is hardcoded as the locator for the
  # interview-mode question in gate-check.sh (q9_section, the stale-scaffold hint),
  # sync-project.sh (q9_current_text, q9_stale_scaffold_text, the append-if-missing guard) and
  # four places across tests/wave2/. Renumber it and sync stops finding it, concludes it is
  # missing, and appends a SECOND copy. Add new questions at 1-8; never renumber 9.
  mxtk_intake_template > "$INTAKE"
  echo "Created: intake.md"
fi

# Hoisted out of the PROJECT.md branch below. It used to be assigned only when
# PROJECT.md did NOT already exist, which is fine while the only reader is that
# same branch — but this scaffold is idempotent and re-run routinely, so on the
# second run the variable was simply unset. The leak-guard registration further
# down reads it, and an unset name there writes a bare `\b\b` to the denylist:
# a pattern that matches every file. Assign it once, unconditionally.
#
# Resolved first (#759): `init-project.sh .` took basename "." as the name, and the denylist
# line `\b.\b` below then matched every space and hyphen in every bug report and every file.
PROJECT_NAME="$(basename "$(cd "$PROJECT_DIR" 2>/dev/null && pwd || printf '%s' "$PROJECT_DIR")")"

# Stamp the toolkit sha this scaffold was built from.
#
# This line used to read "(set at session start — see CLAUDE.local.md)", which no sha pattern
# matches, so gate-check.sh's freshness check FAILed on a project that was seconds old and
# every stage request exited 1. A brand-new project could not pass its own freshness gate
# until a human performed the four-step ritual — the gate blocking the very state it exists
# to certify. Stamping it here is correct rather than a workaround: at this instant the
# project provably IS current, because these files were just generated from this commit.
TOOLKIT_SHA="$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || echo "")"
if [ -n "$TOOLKIT_SHA" ]; then
  TOOLKIT_COMMIT_LINE="Toolkit commit: $TOOLKIT_SHA"
else
  # Not a git clone (a tarball install, say). Leave the prose, which still FAILs the freshness
  # check — correct here, because freshness genuinely cannot be established without a repo.
  TOOLKIT_COMMIT_LINE="Toolkit commit: (set at session start — see CLAUDE.local.md's session-start ritual)"
fi
if [ -f "$PROJECT_MD" ]; then
  # A PROJECT.md that is there is never overwritten — but one without the register's structure
  # (hand-written before init ran; field run, 2026-11) gets the missing sections appended, loudly.
  _reg_added="$(mxtk_register_fill "$PROJECT_MD" "$TOOLKIT_COMMIT_LINE" | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
  if [ -n "$_reg_added" ] && ! mxtk_change_log_has_section "$PROJECT_MD"; then
    { printf '\n'; mxtk_change_log_section; } >> "$PROJECT_MD"; _reg_added="$_reg_added, Change log"
  fi
  if [ -n "$_reg_added" ]; then
    echo "⚠ PROJECT.md already existed WITHOUT the decision-register structure — appended: $_reg_added."
    echo "  init-project.sh runs BEFORE any PROJECT.md or model write; a hand-written register has no"
    echo "  Decisions table for the ✋ gates and no position. Review the appended sections."
  else
    echo "Skip: PROJECT.md already exists — not overwritten."
  fi
else
  {
  mxtk_reg_intro "$PROJECT_NAME"
  mxtk_reg_current_stage "$TOOLKIT_COMMIT_LINE"
  mxtk_reg_decisions
  # The change log — feedback captured BEFORE any edit (skills/change-intake.md). One copy of the
  # section lives in bin/lib/change-log.sh; sync-project.sh appends the same text to older projects.
  mxtk_change_log_section
  mxtk_reg_tail
  } > "$PROJECT_MD"
  echo "Created: PROJECT.md"
fi

TRIAGE="$PROJECT_DIR/triage.md"
# ENTRY MODE IS NOT KNOWN HERE, and no prompt is added to find out.
#
# triage.md is migration-scoped (conversion-runbook.md, Stage 0: a documents-rather-than-codebase
# source skips it). But entry mode is intake QUESTION 1 — it is decided in the Stage P interview,
# which happens after this script runs, and the runbook is explicit that it is "a Stage-P
# interview decision, not a silent inference". Asking here would either duplicate Q1 or, on a
# TTY-less agent shell, answer it by default — which is the silent inference the runbook forbids.
#
# So the file is written unconditionally and says so in its own header: which entry modes it
# applies to, when to delete it, and — for the documents-only case — why deleting it is the wrong
# move (gate-check then reports "triage.md not found", an unanswered gate rather than a settled
# one; the runbook's documents-only path marks the extraction rows N/A instead).
#
# It cannot self-sign: the "Confirmed by:" line ships bracketed placeholders and check_stage_0
# refuses those once the sheet is filled in. A fresh, untouched scaffold reports Stage 0
# PENDING (not started, #635); it never passes.
if [ -f "$TRIAGE" ]; then
  echo "Skip: triage.md already exists — not overwritten."
else
  mxtk_triage_template > "$TRIAGE"
  echo "Created: triage.md (Stage 0 scaffold — migration entry mode; see its header)"
fi

TOOLKIT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# docs/progress/RESUME.md — the file every generated entry point tells an agent to read FIRST.
# Written here so that instruction is true on a project that is two seconds old. Never
# overwritten: after the first close-the-loop this file is the project's own, and clobbering it
# on a re-run of init would destroy exactly the state it exists to carry.
RESUME="$PROJECT_DIR/docs/progress/RESUME.md"
if [ -f "$RESUME" ]; then
  echo "Skip: docs/progress/RESUME.md already exists — not overwritten."
else
  mkdir -p "$PROJECT_DIR/docs/progress"
  mxtk_resume_template "$TOOLKIT_ROOT" > "$RESUME"
  echo "Created: docs/progress/RESUME.md (starter — the first close-the-loop overwrites it)"
fi

# .github/workflows/toolkit-gates.yml — the CI gate an agent cannot skip (bin/ci-gates.sh). Create-if-
# absent, never overwritten (bin/lib/ci-template.sh).
. "$TOOLKIT_ROOT/bin/lib/ci-template.sh"
mxtk_ci_install "$TOOLKIT_ROOT" "$PROJECT_DIR" 0 init || true

CLAUDE_LOCAL="$PROJECT_DIR/CLAUDE.local.md"
if [ -f "$CLAUDE_LOCAL" ]; then
  echo "Skip: CLAUDE.local.md already exists — not overwritten."
else
  cat > "$CLAUDE_LOCAL" <<EOF
# CLAUDE.local.md — toolkit wiring (generated by init-project.sh)

## Wiring — single source of truth for all paths (agents read THIS block, not per-agent copies)

Every subagent resolves project paths from here. Keep it correct; refresh after a toolkit pull with
\`$TOOLKIT_ROOT/bin/sync-project.sh\`. Paths below are the toolkit conventions — **confirm each exists
at build time and correct any that differ**; a path that doesn't resolve is a wiring failure the
\`build-ready\` gate will catch.

| Key | Path | Notes |
|---|---|---|
| Toolkit root | \`$TOOLKIT_ROOT\` | The process authority |
| Toolkit commit | see \`PROJECT.md\` \`Toolkit commit:\` | Authoritative there; ritual keeps it fresh |
| Project MPR | \`$(for f in "$PROJECT_DIR"/*.mpr; do [ -e "$f" ] && { basename "$f"; exit 0; }; done; echo "<name>.mpr")\` | The model file |
| MDL source dir | \`mdlsource/\` | Numbered build scripts |
| Module briefs | \`architecture/modules/<Module>/\` | one \`module-brief.md\` per module |
| Wireframes | \`design/wireframes/\` | one annotated HTML per screen |
| Design system | \`design/ds.css\` + \`design/design-system.html\` | tokens + component showcase |
| StyleGallery MDL | \`mdlsource/gallery/\` | or "not built yet" |
| Architecture | \`architecture/blueprint.md\` | blueprint + fit-gap |
| Build plan | \`architecture/build-plan.md\` | numbered, dependency-ordered |
| Business rules | \`analysis/<source>/knowledge-base/\` | BRDs (\`F<NNN>.brd.json\`) |
| UI review reports | \`design/ui-reviews/\` | \`ui-review-<date>.html\` (\`module-review.md\`) |

$(mxtk_ritual_new "$TOOLKIT_ROOT")

## The toolkit is the process authority

This project uses the shared toolkit at \`$TOOLKIT_ROOT\`. For ANY pipeline work
(analysis, BRDs, architecture, design, build plan, build, test, cutover):

0. **This file exists because \`init-project.sh\` ran — and it runs BEFORE any \`PROJECT.md\` or
   model write.** A register written by hand first has no Decisions table and no position; re-run
   init (it appends what is missing). Unattended run? Quote the kick-off brief in
   \`$TOOLKIT_ROOT/CONVERSION-RUNBOOK.md\` → "Running unattended" instead of writing your own.
1. **Read \`$TOOLKIT_ROOT/skills/conversion-runbook.md\` §1b plus your own stage's section FIRST —
   every session; not the whole file** (\`bin/gate-check.sh <project-root> <stage>\` prints the line
   spans). It is the executable spec. The toolkit README and toolkit-guide.html are orientation only; stage
   summaries anywhere are routing, not deliverable lists. A helper agent (mdl, gate, test, review)
   runs \`$TOOLKIT_ROOT/bin/runbook-slice.sh <stage>\` instead, which prints exactly those lines.
2. **Before producing any stage artifact, open that stage's owning skill** and follow its
   full output list (e.g. Stage 3 design work = \`design-artifacts.md\`, incl. one wireframe
   per screen — not just a design system).
3. **Every gate question is asked in chat, then the turn ends and waits** (runbook §1).
   \`ASSUMED\` is earned by asking — the user said "you decide" — never by skipping.
4. **Before calling a stage done:** \`$TOOLKIT_ROOT/bin/gate-check.sh <project-root> <stage>\`.
   **READY / done on a module or the app only via** \`$TOOLKIT_ROOT/bin/ready.sh <project-root> [--module M]\`
   — it writes the READY line and commits the evidence; never write READY by hand.
5. **Before any page MDL:** read \`$TOOLKIT_ROOT/skills/ui-preflight-pages.md\` in full — its
   *text*; a delegated page draft carries the text or reads the file first. **After it:** the
   \`check-page-shell\`, \`page-fidelity\` and \`ui-loop\` rows below, then look at the page at
   one viewport (1280px; 390px too on a module's first page), run the journeys that reach it once,
   and write what you saw to \`design/ui-reviews/\` — a 100% fidelity score once matched under
   half its wireframe (2026-09-19). Both 1280px and 390px on every page, the full journey set and
   the polish loop run once at module review (\`module-review.md\`). That is \`Pipeline mode:
   balanced\` (PROJECT.md; \`high-speed\` skips the per-page look and journeys,
   \`high-quality\` adds 390px and all reached journeys per page script).

EOF
  echo "Created: CLAUDE.local.md (runbook-first wiring + baseline routing)"
  # Baseline routing is appended here, not carried in the heredoc above: one table
  # (bin/lib/skill-routing.tsv), rendered by one function, so a skill added to the table
  # reaches a brand-new project and every existing one (via sync-project.sh) alike.
  routing_sync_claude_local "$CLAUDE_LOCAL" "$TOOLKIT_ROOT" || true
fi

# Toolkit root recorded in the project vs the toolkit running now (#996 D2). Re-running init from
# another clone otherwise leaves CLAUDE.local.md and the .claude/settings*.json hooks on the old
# root without a word. --repoint rewrites exactly that path; without it, one line says so.
. "$SCRIPT_DIR/lib/repoint.sh"
if _rp_old="$(mxtk_repoint_check "$PROJECT_DIR" "$TOOLKIT_ROOT")"; then
  if [ "$REPOINT" -eq 1 ]; then
    . "$SCRIPT_DIR/lib/portable.sh"; require_py
    mxtk_repoint_apply "$PROJECT_DIR" "$_rp_old" "$TOOLKIT_ROOT"
  else
    echo "Note: this project points at another toolkit root ($_rp_old), not $TOOLKIT_ROOT. Re-run with --repoint to rewrite CLAUDE.local.md and .claude/settings*.json."
  fi
elif [ "$REPOINT" -eq 1 ]; then
  echo "Repoint: nothing to do (no differing toolkit root recorded in CLAUDE.local.md)."
fi

# Company brain (--company <dir>): one marked pointer block in CLAUDE.local.md, nothing copied.
# Idempotent in its own right, so running it on a project that already has the block is a
# rewrite in place, not a second block. See skills/company-brain.md.
if [ -n "$COMPANY_BRAIN" ]; then
  "$SCRIPT_DIR/wire-company-brain.sh" "$PROJECT_DIR" "$COMPANY_BRAIN" || echo "WARN: company brain not wired — see message above" >&2
fi

# One-command install: agents are scaffolded here too, not as a separate step.
"$SCRIPT_DIR/init-agents.sh" "$PROJECT_DIR" all

# ── Crash net ────────────────────────────────────────────────────────────────
# The guard-chain scripts are PROJECT-LOCAL: they are invoked as ./bin/exec.sh
# from the project root, resolve that project's .mpr, and call its ./mxcli. So
# they are installed into the project rather than run from the toolkit, the same
# way the agent stubs are.
#
# They were cited by README, the runbook and toolkit-guide.html for months while
# shipping nowhere — every project either hand-rolled them or went without a
# snapshot/restore net entirely. Installing them here is what makes those
# citations true.
#
# Existing files are NOT overwritten: a project may have locally hardened its
# copy, and clobbering that on a re-run of init/sync would be its own incident.
CRASHNET_SRC="$SCRIPT_DIR/../project-bin"
if [ -d "$CRASHNET_SRC" ]; then
  mkdir -p "$PROJECT_DIR/bin"
  # List from bin/lib/install-manifest.sh — the same one sync-project.sh installs from.
  for s in $MXTK_PROJECT_BIN; do
    if [ -f "$PROJECT_DIR/bin/$s" ]; then
      echo "Kept (already present): bin/$s"
    elif [ -f "$CRASHNET_SRC/$s" ]; then
      cp "$CRASHNET_SRC/$s" "$PROJECT_DIR/bin/$s"
      chmod +x "$PROJECT_DIR/bin/$s"
      echo "Created: bin/$s"
    fi
  done
  # Commit-time backstop for the mxbuild gate (bin/install-project-hooks.sh, 2026-09-17): a
  # pre-commit hook that refuses model files with no verification stamp. Only in a git repo;
  # non-fatal — the scaffold is fine either way, and sync-project.sh installs it later too.
  if [ -x "$PROJECT_DIR/bin/install-project-hooks.sh" ] && git -C "$PROJECT_DIR" rev-parse --show-toplevel >/dev/null 2>&1; then
    "$PROJECT_DIR/bin/install-project-hooks.sh" || echo "  (pre-commit hook not installed — re-run $PROJECT_DIR/bin/install-project-hooks.sh once this is a git repository)"
  fi
fi

# ── Verification engine (tests/e2e/) ─────────────────────────────────────────
# The other half of the crash net above, and it never travelled: project-bin/verify-module.sh
# HAS been installed for weeks and it DRIVES project-tests/e2e/journey-runner.js, which existed
# in exactly one project. A conductor and no orchestra — on a fresh project verify-module.sh's
# first runtime rung exits 2 and the whole gate reads as fault, i.e. the harness reporting
# itself broken. Four skills cite tests/e2e/* paths and skill-routing.tsv routes verify-module.sh
# as a BASELINE skill for stages 5-6, so every one of those citations was false here.
#
# Separate script rather than another loop, because these are .js into a nested directory while
# the loop above copies flat shell scripts into bin/. install-tests.sh is idempotent by the same
# contract as the crash net: a file the project has already changed is KEPT and reported, and
# project.config.js — the one file a project is expected to edit — is written only when absent,
# even under --force. tests/e2e/artifacts/ is run output and is never named by the manifest, so
# it is never touched.
if [ -x "$SCRIPT_DIR/install-tests.sh" ]; then
  "$SCRIPT_DIR/install-tests.sh" "$PROJECT_DIR" || {
    echo "Verification engine did not install. The scaffold is otherwise fine; re-run:"
    echo "  $SCRIPT_DIR/install-tests.sh $PROJECT_DIR"
  }
fi

# ── Agent wiring ─────────────────────────────────────────────────────────────
# Every AI coding agent gets the same entry point, not just Claude. Until this
# call existed, init-project.sh wrote CLAUDE.local.md and stopped, so a project
# opened in Copilot/Cursor/Windsurf had no routing at all: it found PROJECT.md,
# read a 60k decision register as an orientation doc, and guessed at next steps.
#
# wire-agents.sh is idempotent and preserves any file that already exists, so a
# re-run of init on a live project cannot clobber a hand-tuned CLAUDE.md.
# opencode and vibe are NOT included by default — they cannot use a pointer file
# and cost ~54k lines of duplicated skills each. Opt in with --with-skill-copies.
"$SCRIPT_DIR/wire-agents.sh" "$PROJECT_DIR" || {
  echo "Agent wiring did not complete. The scaffold is otherwise fine; re-run:"
  echo "  $SCRIPT_DIR/wire-agents.sh $PROJECT_DIR"
}

# A CLAUDE.md that wire-agents.sh preserved from an mxcli init older than v0.22 carries ~30k
# characters of command tables into every call; move them out (bin/lib/slim-claude-md.sh).
. "$SCRIPT_DIR/lib/slim-claude-md.sh"
slim_claude_md "$PROJECT_DIR" || true

# ── Per-harness auto-run allow-list ──────────────────────────────────────────────────────
# `mxcli init` (just run above, inside wire-agents.sh) writes .claude/settings.json allowing
# `Bash(./mxcli:*)` but none of the safe wrappers this toolkit tells every agent to use
# instead (bin/exec.sh, the other installed bin/*.sh scripts, mx under ~/.mxcli/mxbuild/) —
# and every OTHER harness wire-agents.sh wires (Copilot, Aider) has its own, differently-shaped
# version of the same gap. Without this, the HARNESS itself prompts on every exec through the
# safe wrapper — which defeats bin/exec-approval.sh --set auto, a knob that only decides
# whether the AGENT asks. One entry point, bin/install-harness-permissions.sh, covers all of
# them; see its header for what it does per harness. Non-fatal, same style as the wiring call
# above: the scaffold is fine either way, and re-running it is always safe.
if [ -x "$SCRIPT_DIR/install-harness-permissions.sh" ]; then
  "$SCRIPT_DIR/install-harness-permissions.sh" "$PROJECT_DIR" || {
    echo "Harness permission allow-lists did not fully install. The scaffold is otherwise fine; re-run:"
    echo "  $SCRIPT_DIR/install-harness-permissions.sh $PROJECT_DIR"
  }
fi

# ── Starlark lint rules ──────────────────────────────────────────────────────────────────
# mxcli seeds .claude/lint-rules/ with its own copies; three of them are broken as shipped
# (two match no entity at all and report a clean pass forever). Install the toolkit's fixed
# versions over the stock ones, and mxtk_ux003 (MXTK-UX003) — which mxcli does not ship — alongside them.
# Nothing a human edited is overwritten: see bin/lib/install-lint-rules.sh.
#
# THIS MUST RUN AFTER wire-agents.sh. That script runs `mxcli init`, and `mxcli init` re-seeds
# .claude/lint-rules/ from stock without asking — wire-agents.sh's PRESERVE list covers
# AGENTS.md and CLAUDE.md but not the rules directory. This call used to sit ABOVE the wiring,
# so every freshly scaffolded project ended up with all three repaired rules reverted to stock,
# and two of those report a clean pass forever in that state (lint-rules/README.md). Silent, and
# a fresh project's very first lint run was already lying. Measured on a scaffold produced by
# this script, 2026-08-19: all three differed from the toolkit copies.
#
# Running last is a real fix, not a race: install-lint-rules.sh classifies a stock-reverted rule
# explicitly ("REVERTED TO STOCK — `mxcli init` overwrote the toolkit version") and restores it,
# while still refusing to clobber anything a human edited.
mxtk_install_lint_rules "$(cd "$SCRIPT_DIR/.." && pwd)" "$PROJECT_DIR" 0 ""

# --- sources/ drop folder ----------------------------------------------------------------
#
# Intake Q1 and Q2 ask what is being migrated and where the source lives, and until now the
# scaffold gave it nowhere to go — so a Copilot dry run (2026-08-19) invented `source/`,
# singular, which nothing in the toolkit matches. `sources/` is the name the toolkit's own
# .gitignore already uses; picking it here is what stops the two spellings from both existing.
#
# Idempotent in the way that matters: an existing sources/ is never touched, and the README is
# only written when it is absent, so a user who replaced it with their own notes keeps them.
SOURCES_DIR="$PROJECT_DIR/sources"
if [ -d "$SOURCES_DIR" ]; then
  echo "Skip: sources/ already exists — not touched."
else
  mkdir -p "$SOURCES_DIR"
  echo "Created: sources/"
fi

# analysis/ — THE OUTPUT SIDE, and it was never scaffolded (fixed 2026-08-20).
#
# Every rendered surface in the pipeline lands here: triage.html (bin/triage-report.sh),
# source-sufficiency.html, brd-report.html (bin/brd-report.sh; the open questions live in it). gate-check.sh
# resolves $ANALYSIS_BASE against it. sources/ was created here from day one; analysis/ was not,
# on the unstated assumption that an extraction pipeline would `mkdir -p` it on its way past.
#
# That assumption holds for exactly one entry mode. A requirements-driven project or a POC
# runs no pipeline, so nothing ever created the folder, so every surface the runbook promises had
# nowhere to be written — reported from a customer round on 2026-08-20, where the absence of
# analysis/ was the first visible symptom of a much larger hole (Stage 0 being skipped entirely).
# The folder is cheap and mode-independent; the pipeline it was waiting on is not.
ANALYSIS_DIR="$PROJECT_DIR/analysis"
if [ -d "$ANALYSIS_DIR" ]; then
  echo "Skip: analysis/ already exists — not touched."
else
  mkdir -p "$ANALYSIS_DIR"
  echo "Created: analysis/"
fi

if [ -f "$ANALYSIS_DIR/README.md" ]; then
  echo "Skip: analysis/README.md already exists — not overwritten."
else
  cat > "$ANALYSIS_DIR/README.md" <<'EOF'
# analysis/

Generated analysis output and every customer-showable surface the pipeline renders. Unlike
`../sources/`, nothing here is hand-authored — each file has a script or skill that produces it,
and the honest way to change one is to re-run its producer.

| File | Produced by | Stage |
|---|---|---|
| `source-sufficiency.html` | `bin/source-sufficiency.sh report` | 0 |
| `triage.html` | `bin/triage-report.sh <project>` | 0 |
| `extraction-report.html` | the extraction pipeline, or `kb-generation.md` for a document corpus | 1 |
| `brd-report.html` | `bin/brd-report.sh <project> [--stage N]`: process map, requirements and open questions | 2, any gate |

**This folder exists in every entry mode.** A requirements-driven project (or a POC) runs no
extraction pipeline, but it still produces a sufficiency grade, a scope decision and a BRD report
— `bin/brd-report.sh` reads BRDs, not source, so the Stage 2 surface is the same page whatever
wrote the BRDs.

**Where the knowledge base goes:** under `analysis/<source-name>/knowledge-base/`, not at the top
level, so a project with two source systems keeps them apart. `bin/lib/discover-brds.sh` is the
one thing that resolves that path — never hardcode it.
EOF
  echo "Created: analysis/README.md"
fi

if [ -f "$SOURCES_DIR/README.md" ]; then
  echo "Skip: sources/README.md already exists — not overwritten."
else
  cat > "$SOURCES_DIR/README.md" <<'EOF'
# sources/

Drop the legacy application source here — one subfolder per source system.

```
sources/
  outsystems-export/     # .oml / .osp exports, or an unpacked OS 11 XML tree
  legacy-api/            # a clone or copy of the backing service
  docs/                  # specs, BRDs, screenshots, anything the SME hands over
```

**What this folder is for:** it is the input to Stage 0 triage. Nothing here is read
automatically — `skills/source-triage.md` decides what is in scope, and only then does an
extraction pipeline run against it.

**Where it is declared:** intake questions 1 and 2 (`../intake.md`) record *what* is being
migrated and *where* it came from. Keep those answers and this folder in agreement; if the
source lives outside this workspace (a network share, a client VPN clone), say so in Q2
rather than symlinking it in.

**Version control:** whether this folder is committed was decided at scaffold time — check
`../.gitignore`. Source drops are routinely large and frequently belong to the client, so the
default is to ignore them.
EOF
  echo "Created: sources/README.md"
fi

# Gitignore decision. Only relevant if the project is (or becomes) a git repo, but writing the
# entry unconditionally is harmless and survives a later `git init`.
GITIGNORE="$PROJECT_DIR/.gitignore"
if mxtk_gitignore_has "$GITIGNORE" sources; then
  echo "Skip: sources/ already listed in .gitignore."
else
  case "$SOURCES_MODE" in
    ask)
      if [ -t 0 ]; then
        printf 'Add sources/ to .gitignore? Source drops are often large and client-owned. [Y/n] '
        read -r _reply || _reply=""
        case "$_reply" in
          [Nn]*) SOURCES_MODE="track" ;;
          *)     SOURCES_MODE="ignore" ;;
        esac
      else
        # No TTY (CI, a piped run, an agent shell). Ignoring silently would be a decision made
        # on the user's behalf without telling them, so it is made loudly instead.
        SOURCES_MODE="ignore"
        echo "No TTY — defaulting to gitignoring sources/. Re-run with --track-sources, or"
        echo "  remove the 'sources/' line from .gitignore, to commit the source drop instead."
      fi
      ;;
  esac

  if [ "$SOURCES_MODE" = "ignore" ]; then
    mxtk_gitignore_ensure "$GITIGNORE" sources '# Legacy source drop — see sources/README.md' 'sources/'
    echo "Created/updated: .gitignore (sources/ ignored)"
  else
    echo "sources/ will be tracked by git — not added to .gitignore."
  fi
fi

# .mxtk/ holds per-machine session state (exec-approval.sh's mode file and friends) — same
# per-machine, never-shared shape as the old .claude/.exec-approval sentinel it replaces, so it
# is always ignored, unconditionally, with no ask/track choice (there is nothing here a
# teammate should ever pull down from another machine's git history).
if mxtk_gitignore_has "$GITIGNORE" .mxtk; then
  echo "Skip: .mxtk/ already listed in .gitignore."
else
  mxtk_gitignore_ensure "$GITIGNORE" .mxtk '# Per-machine session state (exec-approval.sh and friends) — never shared' '.mxtk/'
  echo "Created/updated: .gitignore (.mxtk/ ignored)"
fi

# .claude/loop/ holds append-only machine ledgers (lint, dispatch, look, verify); their summaries
# are committed elsewhere (docs/). close-task.sh, look-ledger.sh, ready.sh and gate-check.sh all
# assume it is ignored (#941).
if mxtk_gitignore_has "$GITIGNORE" .claude/loop; then
  echo "Skip: /.claude/loop/ already listed in .gitignore."
else
  mxtk_gitignore_ensure "$GITIGNORE" .claude/loop '# Machine-local loop ledgers (lint, dispatch, look, verify) — summaries are committed under docs/' '/.claude/loop/'
  echo "Created/updated: .gitignore (/.claude/loop/ ignored)"
fi

# .env holds the demo password (DEMO_PASSWORD) and any other secret the build needs; the plan
# names the variable, never the value (brd-to-build-plan.md Step 7, #893). Never shared.
if mxtk_gitignore_has "$GITIGNORE" .env; then
  echo "Skip: .env already listed in .gitignore."
else
  mxtk_gitignore_ensure "$GITIGNORE" .env '# Local secrets (DEMO_PASSWORD, ...) — never committed; the build plan names the variable only' '.env'
  echo "Created/updated: .gitignore (.env ignored)"
fi

# .claude/settings.local.json (Claude Code's own "project local" precedence tier — see
# https://code.claude.com/docs/en/settings) holds the install-claude-permissions.sh allow
# entries that embed $TOOLKIT_ROOT, an absolute path under this machine's home directory.
# Same reasoning as .mxtk/ above: never shared, so never tracked.
if mxtk_gitignore_has "$GITIGNORE" .claude/settings.local.json; then
  echo "Skip: .claude/settings.local.json already listed in .gitignore."
else
  mxtk_gitignore_ensure "$GITIGNORE" .claude/settings.local.json '# Per-machine Claude Code permissions (absolute toolkit-root paths) — never shared' '.claude/settings.local.json'
  echo "Created/updated: .gitignore (.claude/settings.local.json ignored)"
fi

# The progress report caches which session logs belong to this project: absolute paths with a
# user name and session ids. Machine-local, never tracked.
if mxtk_gitignore_has "$GITIGNORE" .claude/progress-report-sessions.txt; then
  echo "Skip: .claude/progress-report-sessions.txt already listed in .gitignore."
else
  mxtk_gitignore_ensure "$GITIGNORE" .claude/progress-report-sessions.txt '# Machine-local progress report session cache (absolute session-log paths) — never shared' '/.claude/progress-report-sessions.txt'
  echo "Created/updated: .gitignore (.claude/progress-report-sessions.txt ignored)"
fi

# The mxcli binary in the project root (`mxcli init`'s Linux build for the Dev Container,
# doctor.sh --install's mxcli.exe for Git Bash): ~100 MB, per platform, never tracked (#980).
# One comment line over whichever of the two entries is missing.
_mx_missing=""
for _mx in mxcli.exe mxcli; do
  if mxtk_gitignore_has "$GITIGNORE" "$_mx"; then
    echo "Skip: /$_mx already listed in .gitignore."
  else
    _mx_missing="$_mx_missing /$_mx"
  fi
done
if [ -n "$_mx_missing" ]; then
  _mx_first="${_mx_missing# }"; _mx_first="${_mx_first%% *}"
  # shellcheck disable=SC2086  # word-split on purpose: one argument per entry line
  mxtk_gitignore_ensure "$GITIGNORE" "$_mx_first" '# The mxcli binary (per platform, ~100 MB) — never committed' $_mx_missing
  echo "Created/updated: .gitignore ($(echo $_mx_missing) ignored)"
fi

# ---------------------------------------------------------------------------
# Register this project's name with the toolkit's leak guard.
#
# Scaffold time is the ONE moment the toolkit knows a project's name for
# certain. bin/check-no-client-data.sh hard-fails when .leakguard-deny is
# ABSENT, but has no way to notice one that is merely STALE — and a stale
# denylist reports "✅ no client data detected" just as confidently as a
# correct one.
#
# Real incident, 2026-08-20: .leakguard-deny was last edited on 5 Aug and held
# 19 patterns. Five projects started after that date. None of their names were
# in it, so ~200 occurrences across ~41 tracked files passed every pre-commit
# run in a PUBLIC repo. The guard was working perfectly; it was looking at the
# wrong list. Capturing the name here is the fix — a "is the denylist stale?"
# heuristic inside the guard would only be guessing.
#
# .leakguard-deny is gitignored by design (a tracked denylist publishes exactly
# the names it exists to suppress — the 2026-08-03 finding), so this writes to
# the toolkit CLONE, never to the project, and never to anything committed.
# MXTK_LEAKGUARD_DENYFILE overrides the target. Test fixtures set it to a scratch path: the
# wave2 fixtures scaffold throwaway projects named t0..t10 through this very script, and each
# run appended \bt0\b … \bt10\b to the developer's REAL denylist (and created one in CI),
# after which the leak guard flagged every file containing "t1" — found 2026-09-08 when the
# suites were first wired into CI and the guard went red on 200 files.
DENYFILE="${MXTK_LEAKGUARD_DENYFILE:-$TOOLKIT_ROOT/.leakguard-deny}"
if [ -w "$TOOLKIT_ROOT" ]; then
  # Dedupe with a FIXED-STRING search, not a regex one. The obvious version —
  # matching the name with `[^A-Za-z0-9]` boundaries — never fires, because the
  # stored form is `\bName\b` and the character immediately before the name is
  # the `b` of `\b`, which is alphanumeric. Every re-run appended a duplicate.
  #
  # The name is written regex-escaped (#759): a `.` or `+` in it is a metacharacter in the
  # extended-regex list, and `my.app` would also match `my-app` and `myXapp`. The dedupe looks
  # for that exact line. A name under 3 characters is not registered: as a pattern it matches
  # ordinary words everywhere.
  DENY_LINE="\\b$(printf '%s' "$PROJECT_NAME" | sed 's/[][\.*^$+?(){}|]/\\&/g')\\b"
  if [ "${#PROJECT_NAME}" -lt 3 ]; then
    echo ""
    echo "NOTE: \"$PROJECT_NAME\" is too short to register with the toolkit leak guard (it would match"
    echo "  ordinary words). Add a longer pattern for this project to $DENYFILE by hand."
  elif [ ! -f "$DENYFILE" ] || ! grep -qixF -- "$DENY_LINE" "$DENYFILE" 2>/dev/null; then
    {
      [ -f "$DENYFILE" ] || printf '# Leak-guard denylist — gitignored. See bin/check-no-client-data.sh header.\n'
      printf '%s\n' "$DENY_LINE"
    } >> "$DENYFILE" 2>/dev/null && {
      echo ""
      echo "Registered \"$PROJECT_NAME\" with the toolkit leak guard ($DENYFILE)."
      echo "  The guard will now refuse any toolkit commit that mentions it by name, and"
      echo "  bin/file-bugs.sh reads it too, so a public bug report redacts the name."
      echo "  If you also need variants (a client name, a codename, an internal host),"
      echo "  add them there — one extended-regex pattern per line."
    }
  fi
else
  # Not fatal — a read-only toolkit clone is a legitimate setup — but say so,
  # because the alternative is a name silently outside the guard's view.
  echo ""
  echo "NOTE: could not register \"$PROJECT_NAME\" with the toolkit leak guard"
  echo "  ($TOOLKIT_ROOT is not writable). Add \\b$PROJECT_NAME\\b to"
  echo "  $DENYFILE by hand, or this project's name is invisible to the guard."
fi

# --- no Dev Container ----------------------------------------------------------------
# `mxcli new` / `mxcli init` always writes `.devcontainer/`, and VS Code then offers (and later
# remembers) "Reopen in Container". That container is a second machine: no `claude` login, no
# dotfiles, and its install step is fragile. The toolkit's path is plain local use, so the
# folder is moved aside here. Real incident, 2026-10-08: a first-time user landed in the
# container with "claude: command not found" and a fresh login prompt, and asked how to get
# rid of it. Keep it with MXTK_KEEP_DEVCONTAINER=1. Nothing is deleted: the folder is parked
# under .mxtk-backup/ so it can be restored by hand.
if [ -d "$PROJECT_DIR/.devcontainer" ] && [ -z "${MXTK_KEEP_DEVCONTAINER:-}" ]; then
  mkdir -p "$PROJECT_DIR/.mxtk-backup"
  mv "$PROJECT_DIR/.devcontainer" "$PROJECT_DIR/.mxtk-backup/devcontainer-$(date +%Y%m%d-%H%M%S)"
  echo "Moved .devcontainer/ to .mxtk-backup/ — work locally; VS Code will not ask to reopen in a container."
  echo "  (MXTK_KEEP_DEVCONTAINER=1 keeps it.)"
fi

GUIDE="$SCRIPT_DIR/../toolkit-guide.html"
# First-touch sentinel. This is the same file every agent must test before opening the guide
# (see CLAUDE.md "First-touch rule"); writing it here is what stops the next session — and the
# one after that — from opening a browser tab the user has already seen.
GUIDE_SENTINEL="$PROJECT_DIR/.claude/.guide-shown"
if [ -f "$GUIDE" ] && [ -z "${MXTK_NO_GUIDE:-}" ] && [ ! -e "$GUIDE_SENTINEL" ]; then
  # Best-effort auto-open of the visual guide; never fail the scaffold over it.
  # Suppress with MXTK_NO_GUIDE=1 (e.g. headless/CI runs).
  if command -v open >/dev/null 2>&1; then open "$GUIDE" || true
  elif command -v xdg-open >/dev/null 2>&1; then xdg-open "$GUIDE" >/dev/null 2>&1 || true
  fi
  # Record it even if the open failed: a browser we could not launch is not a reason to
  # re-prompt forever, and the user can always ask for the guide by name.
  mkdir -p "$(dirname "$GUIDE_SENTINEL")" 2>/dev/null || true
  : > "$GUIDE_SENTINEL" 2>/dev/null || true
  echo ""
  echo "Opened the visual guide in your browser (toolkit-guide.html) — it explains the stages,"
  echo "the gates, and what happens when something looks broken. Set MXTK_NO_GUIDE=1 to suppress."
  echo "Recorded .claude/.guide-shown, so later sessions will not reopen it. Delete it to see it again."
fi
echo ""
echo "Next steps (not done by this script):"
echo "  - Machine preflight runs below (bin/doctor.sh). Re-run it on every OTHER machine that"
echo "    will touch this project, BEFORE its first model write. bin/exec.sh downloads a missing"
echo "    mxbuild itself and REFUSES to write when the gate still cannot run; the pre-commit hook"
echo "    refuses model commits that no gate has passed. doctor tells you up front rather than then."
echo "  - Complete each agent stub's {{PLACEHOLDER}}s per skills/agent-roles.md when its stage"
echo "    starts (ba/architect at Stage P kickoff, mdl/gate/test/review at Stage 5). Stubs refuse"
echo "    to run until completed, so a half-setup fails loudly instead of silently."
# Name them (#211): one generic line let a field project reach Stage 5 with 30 unfilled slots
# and an mdl-agent refusing work for a reason nobody could see. bin/status.sh repeats the count.
. "$SCRIPT_DIR/lib/placeholders.sh"
_ph="$(mxtk_placeholders "$PROJECT_DIR"/.claude/agents/*.md "$PROJECT_DIR/CLAUDE.local.md")"
if [ -n "$_ph" ]; then
  echo "    Unfilled right now ($(mxtk_placeholder_total "$PROJECT_DIR"/.claude/agents/*.md "$PROJECT_DIR/CLAUDE.local.md") slot(s)):"
  printf '%s\n' "$_ph" | while IFS="$(printf '\t')" read -r _f _n _names; do
    echo "      ${_f#"$PROJECT_DIR"/}: $_n — $_names"
  done
fi
echo "  - Stage 0 triage: choose/reuse an extraction pipeline (needs triage first, see source-triage.md)."
echo "  - Optional, NOT installed by this script: the context-cost hooks. They are user-global —"
echo "    they fire in every repo on this machine — so installing them is your explicit choice."
echo "    Read README.md \"Context cost\" first (the numbers are the point), then:"
echo "      bin/install-claude-hooks.sh          # prints the tier table, installs nothing"

# Auto-compact window advisory (#167). A WARNING, never a written setting: the value is user-global
# or per-model, and an override the person did not choose is worse than one line of text. Field
# evidence (contrib-promoted, 2026-09-29): a lead session left at a 1M auto-compact window averaged
# 363-466k context per call against ~128k for a comparable build — the cost gap was context re-read
# per call, not call count; re-estimated at a 250k window the build cost fell by about a fifth.
# Reads what Claude Code reads — CLAUDE_CODE_AUTO_COMPACT_WINDOW, and every "autoCompactWindow"
# value (number or string) in the project's settings.local.json / settings.json AND the user's
# settings.json; names checked against the 2.1.x CLI — and warns if ANY of them is above 250k.
# A value it cannot read is printed as "unparseable", never as "none set". Never fails the scaffold.
mxtk_compact_tokens() {   # "250k" | "1M" | "250000" -> integer tokens; "auto"/garbage -> empty
  local v n mult=1
  v="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]"')"
  case "$v" in
    *k) n="${v%k}"; mult=1000 ;;
    *m) n="${v%m}"; mult=1000000 ;;
    *)  n="$v" ;;
  esac
  case "$n" in ''|*[!0-9]*) return 0 ;; esac
  n="$(printf '%s' "$n" | sed 's/^0*//')"; [ -n "$n" ] || n=0
  # Beyond 12 digits shell arithmetic can overflow; anything that long is far above 250k anyway.
  if [ "${#n}" -gt 12 ]; then printf '999999999999'; return 0; fi
  printf '%s' "$(( n * mult ))"
}
_ac_limit=250000; _ac_over=""; _ac_ok=""; _ac_bad=""; _ac_auto=""
mxtk_compact_note() {     # $1 raw value, $2 where it came from
  local t
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]"')" in
    auto) _ac_auto="$_ac_auto; $2"; return 0 ;;
  esac
  t="$(mxtk_compact_tokens "$1")"
  if [ -z "$t" ]; then _ac_bad="$_ac_bad; unparseable: $1 ($2)"
  elif [ "$t" -gt "$_ac_limit" ]; then _ac_over="$_ac_over; $1 ($2)"
  else _ac_ok="$_ac_ok; $1 ($2)"; fi
}
[ -z "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" ] || \
  mxtk_compact_note "$CLAUDE_CODE_AUTO_COMPACT_WINDOW" "CLAUDE_CODE_AUTO_COMPACT_WINDOW"
for _ac_f in "$PROJECT_DIR/.claude/settings.local.json" "$PROJECT_DIR/.claude/settings.json" \
             "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/settings.json"; do
  [ -f "$_ac_f" ] || continue
  while IFS= read -r _ac_v; do
    [ -n "$_ac_v" ] && mxtk_compact_note "$_ac_v" "autoCompactWindow in $_ac_f"
  done <<< "$( (grep -oE '"autoCompactWindow"[[:space:]]*:[[:space:]]*("[^"]*"|[^,}[:space:]]+)' "$_ac_f" 2>/dev/null || true) \
              | sed -E 's/^"autoCompactWindow"[[:space:]]*:[[:space:]]*//')"
done
if [ -n "$_ac_over" ]; then
  echo "  - WARNING: auto-compact window is above 250k: ${_ac_over#; }."
  echo "    A field build at a 1M window averaged 363-466k context per call — every token re-read on"
  echo "    every call. Lower it with /autocompact 250k (or CLAUDE_CODE_AUTO_COMPACT_WINDOW=250k). Nothing was changed."
fi
[ -z "$_ac_bad" ] || echo "  - Auto-compact window ${_ac_bad#; } — could not read it; check it is 250k or lower."
if [ -z "$_ac_over" ] && [ -z "$_ac_bad" ]; then
  if [ -n "$_ac_ok" ]; then
    echo "  - Auto-compact window: ${_ac_ok#; } (at or below 250k — ok)."
  else
    echo "  - Auto-compact window: none set, or \"auto\" — which on a 1M-context model compacts near 1M."
    echo "    Recommended: /autocompact 250k — a field lead at 1M averaged 363-466k per call. Not set by this script."
  fi
fi
echo ""

"$SCRIPT_DIR/gate-check.sh" "$PROJECT_DIR" || true

# Machine preflight, at the one moment everyone passes through. Setup is where "this script
# does not run on this machine" must surface — mid-stage it reads as "the toolkit is broken"
# (the F-042 / CRLF lesson). Never fails the scaffold: doctor's verdict is advice, and it
# leaves .claude/.doctor-receipt either way.
echo ""
echo "Machine preflight (bin/doctor.sh):"
"$SCRIPT_DIR/doctor.sh" "$PROJECT_DIR" || true

# Leak-guard nudge, at the one moment a new client name enters the world. Advisory only —
# three lines, never a prompt, never a failure: the denylist protects the TOOLKIT repo, and
# a project scaffold must not block on it (kickoff is just the cheapest moment to remember).
echo ""
# $DENYFILE, not $TOOLKIT_ROOT/.leakguard-deny: with MXTK_LEAKGUARD_DENYFILE set, the registration above
# wrote that file and this line then said "no …/.leakguard-deny found" (real-mxcli scaffold, 2026-11-20).
if [ -f "$DENYFILE" ]; then
  echo "Leak guard: if this project is for a new client, add their name (and codename) to"
  echo "  $DENYFILE — one regex per line — and update the toolkit repo's"
  echo "  LEAKGUARD_DENY GitHub Actions secret to match. 30 seconds now beats a scrub later."
else
  echo "Leak guard: no $DENYFILE found on this machine. Create it (one"
  echo "  client-name regex per line, gitignored) so check-no-client-data.sh can catch client"
  echo "  names before they reach the public toolkit repo — see that script's header."
fi

# Opt-in repository setup (Team Server / GitHub / local). Detects, then offers; creates nothing
# without a yes. --dry-run applies to this step only. Never fails the scaffold.
. "$SCRIPT_DIR/lib/repo-setup.sh"
mxtk_repo_setup "$PROJECT_DIR" "$REPOS_MODE" "$REPOS_DRY" "$SCRIPT_DIR" "$REPOS_UNSCANNED" || true

echo ""
echo "Done. index.html dashboard rendered at $PROJECT_DIR/index.html"
