#!/usr/bin/env bash
# THE install manifest — what a wired project gets, in ONE place.
#
# WHY THIS FILE EXISTS. init-project.sh, init-agents.sh and sync-project.sh each carried
# their own hardcoded list of what to install. They agreed on the day they were written and
# drifted afterwards, silently, because nothing compares them:
#
#   - init-agents.sh installed 5 agents; sync-project.sh installed 6. Net effect:
#     review-agent.md NEVER reached a freshly scaffolded project. It only appeared if
#     somebody happened to run sync-project.sh later.
#   - init-project.sh copied 7 project-bin scripts; sync-project.sh copied 9. The two it
#     omitted — conformance-check.sh and graph-sweep.sh — are exactly the instruments
#     review-agent.md depends on. So the agent that was missing also had its tools missing.
#
# Anything a project should receive is named here ONCE and read by all three scripts. Adding
# a new agent or a new project-bin script is a one-word change in this file, and no installer
# can be a version behind another again.
#
# Sourced, never executed. Callers are `set -euo pipefail`, so keep this side-effect free.

# Agents installed into <project>/.claude/agents/. Explicit, NOT a glob over agents/*.md —
# a glob installs any doc that happens to sit in agents/ as an extra agent, and one without
# YAML frontmatter is silently broken in the target project.
MXTK_AGENTS="ba-agent.md architect-agent.md mdl-agent.md gate-agent.md test-agent.md review-agent.md check-agent.md"

# Stage subsets for init-agents.sh. Their union MUST equal MXTK_AGENTS — asserted below,
# so a new agent added to MXTK_AGENTS and forgotten here fails loudly at source time
# instead of quietly never being scaffolded (the exact failure this file was written for).
MXTK_AGENTS_STAGE_P="ba-agent.md architect-agent.md"
MXTK_AGENTS_STAGE_BUILD="mdl-agent.md gate-agent.md test-agent.md review-agent.md check-agent.md"

# Scripts copied from toolkit project-bin/ into <project>/bin/, in three groups:
#   1-7  the crash net            snapshot / restore / guarded exec / SP handling
#   8-9  review instruments       the read-only model-side checks review-agent.md invokes
#  10-13 verification + hygiene   the module-end deep pass, the stack precondition it depends
#                                 on, the journey-fixture probe, and the root-cleanliness
#                                 backstop the gate runs
# The same install rule applies to all three: missing -> install, already present -> keep (a
# project may have hardened its copy), never blind-overwrite.
#
# verify-module.sh and test-stack-up.sh are a pair — verify-module's rung 0 IS test-stack-up
# --check, and without it every runtime rung below runs against a guessed port. Never install
# one without the other.
#
# fixture-manifest.sh is the executable step 1-3 of skills/fixture-seeding.md. It sat in
# project-bin/ unnamed here and therefore installed into NO project at all, while the skill
# documented it as the entry point — the reverse self-check below exists because of it.
#
# close-task.sh is the executable half of skills/close-the-loop.md, which cited it by an
# absolute path into a personal clone — a path that resolves on one laptop and nowhere else.
# It now resolves the toolkit from project context ($MXTK_ROOT, then CLAUDE.local.md's
# Wiring block, then its own install location) and ships here.
# conformance-check.sh and graph-sweep.sh were once named here while existing only in a
# working tree, so at that HEAD this manifest was false: the forward self-check below returned
# 1, and because that check runs at SOURCE time under the callers' `set -euo pipefail`, every
# script that sources this file died before doing anything. They are committed to project-bin/
# now, so they are named again — and the forward check is what proves that is still true.
#
# review-module.sh joins them for the same reason: verify-module.sh calls all three, and until
# they shipped, three of its rungs faulted with "not installed" on every freshly wired project.
# That is the false green this whole harness exists to retire, produced by the harness itself.
#
# coherence-cadence.sh, build-plan-status.sh and done-drift-check.sh joined on 2026-08-20, and
# they are the reverse check below being right for the third time. All three read a PROJECT:
# mdlsource/<phase>/done- prefixes, .claude/loop/verify/<Module>/summary.tsv, docs/BUILD-LOG.md,
# architecture/build-plan.md. None of them can run from the toolkit clone. Yet:
#   - close-task.sh — which IS installed — resolves done-drift-check.sh as its own SIBLING
#     ("$(dirname "${BASH_SOURCE[0]}")/done-drift-check.sh", :86). In every wired project that
#     sibling was absent, so the drift backstop skills/iterative-build-loop.md:49 describes as
#     "surfaced automatically by close-task.sh" surfaced nothing, silently.
#   - skill-routing.tsv routes coherence-cadence.sh and build-plan-status.sh (rows 125-126) and
#     gate/review/mdl/architect-agent.md all cite them by path.
# Routed, cited, invoked by an installed script — and installed nowhere. The stderr warning
# below had been naming all three on every sourced run the whole time.
#
# page-scope.sh joined on 2026-08-22 (improvement-plan Finding 15 / P8): design-audit.js and
# page-audit.js — both shipped to every project via MXTK_PROJECT_TESTS since b22cdad — read
# .claude/loop/page-scope.json, and the producer existed nowhere, so the LOOK rung ran
# --static-only (reduced evidence) in every project by construction.
#
# check-design-reaches-app.sh joined on 2026-09-09, from the field run where the same design
# system was ported correctly and reached nothing: 0 of 35 framework knobs bound, 0 of 20
# component classes in the built stylesheet, two build phases shipped in the default blue.
# It needs a BUILD to answer, which is exactly why nothing answered it before.
#
# check-design-portability.sh joined on 2026-08-26, from a field run that found five real design
# -system defects none of which any existing instrument could see: mx check validates the model and
# CSS is not in the model; a class name is an opaque string to `mxcli check --references`; and
# `mxcli lint`'s Starlark API has no filesystem access at all, so a rule that reads a stylesheet has
# nothing to read it with (the same reasoning bin/check-portability.sh records for itself). It reads
# a PROJECT — design/ds.css, theme/web/*.scss, deployment/web/theme.compiled.css — so like
# coherence-cadence.sh it cannot run from the toolkit clone and has to be installed.
#
# render-improvement-register.sh joined on 2026-08-22: skills/improvement-register.md's whole
# point is the across-runs trend — the stakeholder-visibility story that "we are finding bugs
# and improving" — and every other stage artifact gets an HTML surface while the register had
# none; the trend view lived only as a grep in the skill.
# wf-add-path-terminators.py + mxunit_bson.py are the BUG-121 repair, and they install as a
# PAIR — the patcher imports the codec from its own directory, so shipping one without the
# other is an ImportError on first use. Since 2026-10-14 (#294) it is a TRIO: both wf-*.py
# patchers import mxpatch.py (unit lookup, write + ContentsHash), which imports the codec. They are here rather than in bin/ because a PROJECT
# runs them, against that project's own model unit, after every MDL script that rewrites a
# workflow carrying a PARALLEL SPLIT. Until MDL has a branch-ending keyword there is no other
# way to make a scripted split fan out, and every gate is blind to its absence.
# assemble-prototype.js + prototype-route.js joined on 2026-09-15 and install as a PAIR for the
# same reason as the BUG-121 pair below: the assembler requires the route module from its own
# directory. prototype-route.js is the one reader and writer of design/prototype.html's section
# format, so page-fidelity.js, check-page-shell.sh and check-prototype-links.js resolve it as a
# sibling too.
# raw-exec-guard.sh joined on 2026-12-11: the PreToolUse(Bash) hook install-claude-permissions.sh writes
# runs it from the project root; it blocks a model write that is not ./bin/exec.sh, by any spelling.
# look-shots.js joined on 2026-10-29 (speed experiment E2): look-ledger.sh shots runs it to map journey screenshots to pages.
# look-ledger.sh joined on 2026-10-02 with exec.sh's LOOK-owed call: exec.sh resolves it as its
# own sibling, and the PostToolUse(Read) hook install-claude-permissions.sh writes runs
# `bash bin/look-ledger.sh seen`. Two unattended builds built every page and opened no
# screenshot of one; the Stage 5 gate now joins what this script records.
# app-restart.sh and test-scratch.sh joined on 2026-10-13 (#289, #278): the one restart an implementer
# may run itself (stops only the pid run --local recorded for THIS project), and `mxcli test` on a
# scratch copy under the test-port lock. exec.sh names app-restart.sh in its watch advisory, so
# it has to be installed beside it.
# process-map.js + process-map.template.html joined on 2026-10-16 and install as a PAIR:
# the generator reads the template from its own directory. The project runs it at Stage 3
# (skills/process-map.md Step 4) after every change to design/process-model.json, the
# anchors, a wireframe or a BRD, and gate-check.sh check_stage_3 fails a stale render.
# script-owners.sh joined on 2026-10-21 (#269): exec.sh runs it as its sibling before every MDL
# write (co-owned documents) and records each kept write in its ledger; restore-mpr.sh marks it.
# describe-baseline.sh joined the same day (#261): exec.sh runs its verify for a script with a
# `-- baseline:` header, and it reads script-owners.sh's ledger as ITS sibling.
# mf-canvas-facts.py joined on 2026-10-21 and needs mxpatch.py and mxunit_bson.py beside it (the one
# BSON reader). Run it by hand on any flow; verify-module.sh also
# runs it per module (informational; see project-bin/mf-canvas-facts.py header).
# model-scope.py joined on 2026-10-21: it imports mxpatch.py (and through it mxunit_bson.py) from
# its own directory. It puts back units a write changed only in XPath whitespace (mxcli#1596).
# _position.sh joined on 2026-11-17: exec.sh sources it as its sibling (the register's position
# lines + the one entry-mode tokeniser; bin/lib/entry-mode.sh is a shim onto the same file).
# row-trailers.sh joined on 2026-12-16 (#969): prints the Row:/Claims: commit trailers; sources _rows.sh and _claims.sh.
# short-brief.sh joined on 2026-12-16 (#971): prints a per-module just-in-time brief; read-only.
# _rows.sh joined on 2026-12-15: exec.sh sources it as its sibling (row identity of a write: -- rows: header,
# --cr, --urgent; warn-only).
# _design-css.sh joined on 2026-12-10 (#856): check-design-reaches-app.sh sources it as its
# sibling (which file is the design system stylesheet); gate-check.sh sources the toolkit copy.
MXTK_PROJECT_BIN="reload.sh review-branch.sh module-close.sh build-tree.py row-groups.sh row-trailers.sh process-map.js process-map.template.html app-restart.sh data-snapshot.sh test-scratch.sh script-owners.sh describe-baseline.sh assemble-prototype.js prototype-route.js check-prototype-links.js wf-add-path-terminators.py wf-set-call-captions.py model-scope.py mf-canvas-facts.py mxunit_bson.py mxpatch.py _common.sh _design-css.sh _position.sh _rows.sh app-facts.sh _claims.sh snapshot-mpr.sh restore-mpr.sh exec.sh idempotence-check.sh persona-preflight.sh affected-tests.sh rollback-scan.sh rollback-scan.py rollback-effects.tsv look-ledger.sh look-shots.js save-sp.sh restart-sp.sh check-sp-health.sh verify-module.sh harness-scan.sh test-stack-up.sh fixture-manifest.sh check-root-clean.sh lint-gate.sh lint-trend.sh metrics-ledger.sh metrics-trend.sh close-task.sh conformance-check.sh coverage-preflight.sh graph-sweep.sh review-module.sh coherence-cadence.sh build-plan-status.sh progress-report.py done-drift-check.sh page-scope.sh render-improvement-register.sh check-design-portability.sh check-design-reaches-app.sh check-page-shell.sh page-fidelity.js model-stamp.sh verify-model.sh install-project-hooks.sh mx-metadata-note.py session-check.sh constants-audit.sh context-pack.sh short-brief.sh check-staged-secrets.sh project-facts.sh security-check.sh demo-login-tiles.sh theme-check.sh mxcli-reports.sh licence-budget.py raw-exec-guard.sh phase-timing.sh fill-agent-stubs.sh"

# Files in project-bin/ that are deliberately NOT installed into projects. The reverse check
# below flags anything named by NEITHER list, so a new file in project-bin/ has to be either
# installed or declared unwanted. "Nobody noticed" stops being a third option. Add a name here
# only with a one-line reason on the same line as a comment.
#
# The one entry earns its place by the rule this file exists to enforce: a project-bin/ script is
# installed because a PROJECT runs it. report-disposition-check.sh is run by gate-check.sh out of
# the toolkit clone, so a project copy would be a second copy nothing calls — which is how the
# per-script lists drifted in the first place.
MXTK_PROJECT_BIN_NOINSTALL="report-disposition-check.sh coverage-check-all.sh ts-sync.sh"  # gate-check.sh runs it from the TOOLKIT clone ($TOOLKIT_DIR/project-bin/, gate-check.sh:2149), never from a project copy — installing it would create a second copy nothing calls; coverage-check-all.sh is run by review-module.sh through its _tool lookup (beside it, then the toolkit clone), so a project copy is optional and nothing calls it from bin/; ts-sync.sh is a toolkit-side transplant helper marked UNPROVEN and SUPERSEDED in its header (#381)

# --- Starlark lint rules -----------------------------------------------------------------
# Copied from toolkit lint-rules/ into <project>/.claude/lint-rules/. Two lists, because the
# rules divide on one question: may a project edit this file?
#
# MXTK_LINT_RULES — toolkit-owned. Fixes to rules `mxcli init` seeds. Four of them, and two
# are dead on arrival as shipped: data_change_microflows (ARCH002) and entity_business_key
# (ARCH003) compare entity_type to "PERSISTENT" when the model returns "Persistent", so they
# skip every entity and report a clean pass forever. Measured on TestCLIApp 2026-08-18,
# ARCH002 went 0 -> 38 findings on the one-word fix — which proves it now reaches entities and
# nothing more: all 38 are `System` entities, because ARCH002 has no module skip. See
# lint-rules/README.md. conv010 (CONV010) is the top rule by
# volume everywhere it runs; the de-noised version here took PROJECT-C 399 -> 51.
# conv009 (CONV009, issue #267) hard-codes 15 and never calls get_option(), so the
# `maxObjects` example in the lint-config.yaml init writes does nothing; ours reads it.
#
# The toolkit repairs ONLY these four of mxcli's ~29 (MXTK_LINT_RULES_STOCK below); rules
# after them in the list are toolkit-authored, never seeded by init. Copying the rest would pin every project
# to whatever mxcli shipped the day someone copied them.
#
# MXTK_LINT_RULES_CONFIGURABLE — installed once, then owned by the project. mxtk_ux003
# (MXTK-UX003, formerly conv020/CONV020) is not an mxcli rule (init never seeds it) and MAY be
# edited: a project narrows PROJECT_MODULES or sets ACTION_PREFIX. Refreshing it on sync would silently revert that
# configuration. So: install if absent, report if the template moves, never overwrite.
#
# `mxcli init` OVERWRITES an edited .star without asking (verified 2026-08-18, mxcli v0.17.0:
# a local edit was gone after a second `init` in the same directory; exit 0, no warning). A
# project that re-runs init loses these fixes and its lint gate goes quietly blind. Re-running
# sync-project.sh restores them; lint-rules/STOCK-HASHES.txt is what lets it tell a
# reverted-to-stock file (safe to restore) from one a project deliberately tuned (hands off).
MXTK_LINT_RULES="conv010_act_microflow_content.star data_change_microflows.star entity_business_key.star conv009_max_microflow_objects.star ux001_confirm_before_destructive.star ux002_decisions_captioned.star err001_error_swallowed.star loop001_expensive_action_in_loop.star perf001_generalization_depth.star perf002_nested_data_widgets.star perf004_npe_system_user_assoc.star txt001_build_words_in_user_text.star txt002_non_iso_date_in_user_text.star ui001_widget_layout_traps.star sec014_external_role_write.star mxtk_ai001_genai_without_commons.star"
# MXTK_LINT_RULES_STOCK — the subset of MXTK_LINT_RULES that `mxcli init` ALSO seeds, i.e. the
# only files lint-rules/STOCK-HASHES.txt can ever hold a hash for. The ux001/ux002 rules are
# toolkit-authored: init never writes them, so no stock hash can exist and a coverage check
# that demanded one (tests/wave2/test-stock-hashes.sh, until 2026-10-08) went red on every
# version the day a non-stock rule joined MXTK_LINT_RULES. Every name here must also be in
# MXTK_LINT_RULES; the fixture asserts it.
MXTK_LINT_RULES_STOCK="conv010_act_microflow_content.star data_change_microflows.star entity_business_key.star conv009_max_microflow_objects.star"
MXTK_LINT_RULES_CONFIGURABLE="mxtk_ux003_action_user_feedback.star"

# MXTK_LINT_RENAMES — rules this toolkit has renamed, one per line:
#   <old file> <old RULE_ID> <new file> <new RULE_ID> <md5s of every shipped old version, comma-separated> <finding regex>
# install-lint-rules.sh (_mxtk_lint_migrate_renames) retires a project's old copy ONLY when it is
# byte-identical (CR-insensitive) to a shipped version or to its receipt row, then rekeys the
# baseline findings whose message matches the regex. Anything else gets a notice, never a write.
# The md5s are every version of the old file in git, captured with:
#   for c in $(git log --format=%h -- lint-rules/<old file>); do git show "$c:lint-rules/<old file>" | md5sum; done
# CONV020 -> MXTK-UX003 (2026-10-23): mxcli v0.28.0 ships a built-in CONV020 ("Created object never
# persisted", mendixlabs/mxcli#1518) and mxcli has no duplicate-ID guard. The regex matches only the
# toolkit rule's messages (finding + its three `_rule` self-reports); the built-in's read
# "<Noun> 'M.F' creates $X (E) without committing it, ..." (mxcli rules/conv_created_never_persisted.go).
MXTK_LINT_RENAMES="conv020_action_user_feedback.star CONV020 mxtk_ux003_action_user_feedback.star MXTK-UX003 809ddca4d767a672ee811be51e25570b,a5caa8dacbcc6a64b28b4a4b2a0942e4,d7734ec8922edf2e136316c09b7bb9cf,215582a999ed3194c03922d6c4c40797 is triggered from a page and commits/imports/deletes data, but |^CONV020 (is unconfigured|matched no microflows|could not read any microflow activities)"

# Files in lint-rules/ deliberately NOT installed. Same contract as MXTK_PROJECT_BIN_NOINSTALL:
# the reverse check below flags anything named by no list, so a new rule has to be either
# delivered or declared undelivered. README.md is documentation, not a rule.
MXTK_LINT_RULES_NOINSTALL="README.md STOCK-HASHES.txt STOCK-HASHES-BUNDLED.txt"

# --- verification engine ------------------------------------------------------------------
# Copied from toolkit project-tests/e2e/ into <project>/tests/e2e/. This is the journey-proof
# engine: the five shipped rungs, the two design rungs, the report pipeline, and their
# selftests. Unlike MXTK_PROJECT_BIN these are .js into a nested directory, not flat shell
# scripts into bin/ — which is precisely why they never travelled before. The toolkit has
# shipped project-bin/verify-module.sh for weeks; verify-module.sh drives journey-runner.js,
# and journey-runner.js existed in exactly one project. A conductor and no orchestra: on a
# fresh project the first instrument exits 2 and the whole gate reads as fault.
#
# The split is the engine/config line drawn in project.config.template.js. Everything named
# here must be portable with NO edits; anything that knows the project's name, pages, menu or
# credentials belongs in that template instead. Two known violations of that line are logged
# in the commit that added this and are NOT fixed here: helpers.js:473-540 hardcodes one app's
# AI-assistant widget names (wants a cfg.copilot block), and helpers.js dismissModal uses a
# literal .mx-name-closeButton.
#
# project.config.template.js is listed separately because it is the one file a project is
# EXPECTED to edit — installing it over an edited copy would silently revert the port.
MXTK_PROJECT_TESTS="config.js helpers.js settle.js parallel-budget.js scope-ensure.js otel.js journey-runner.js journey-lanes.js named-controls.js journey-runner.selftest.js journey-rung4-scope.test.js monkey.js monkey.selftest.js page-audit.js page-audit-rules.js design-audit.js full-app-walkthrough.js report-normalize.js report-render.js review-report.js demo-polish.js demo-polish.selftest.js example.journey.json link-proxy.js exactly-once.js link-proxy.selftest.js demo-coverage.js"
MXTK_PROJECT_TESTS_TEMPLATE="project.config.template.js"

# Deliberately not installed. Same contract as the lists above.
MXTK_PROJECT_TESTS_NOINSTALL=""

# --- self-check: subsets must cover the whole agent list -------------------------------
_mxtk_manifest_check() {
  local union all
  union="$(printf '%s\n' $MXTK_AGENTS_STAGE_P $MXTK_AGENTS_STAGE_BUILD | sort -u)"
  all="$(printf '%s\n' $MXTK_AGENTS | sort -u)"
  if [ "$union" != "$all" ]; then
    echo "install-manifest.sh: stage subsets do not cover MXTK_AGENTS." >&2
    echo "  only in MXTK_AGENTS:  $(comm -23 <(printf '%s\n' "$all") <(printf '%s\n' "$union") | tr '\n' ' ')" >&2
    echo "  only in the subsets:  $(comm -13 <(printf '%s\n' "$all") <(printf '%s\n' "$union") | tr '\n' ' ')" >&2
    return 1
  fi
}

# --- self-check: every named project-bin script must actually exist ---------------------
# The manifest's whole job is to be TRUE. A name here that has no file installs nothing and warns
# nobody — the same silent-drift failure one level down from the one this file was written for.
# Only runs when project-bin/ is reachable, i.e. when sourced from inside the toolkit; a wired
# project sources this file too and has no project-bin/ of its own.
_mxtk_manifest_check_bin() {
  local here dir f missing=""
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  dir="$here/../../project-bin"
  [ -d "$dir" ] || return 0
  for f in $MXTK_PROJECT_BIN; do
    [ -f "$dir/$f" ] || missing="$missing $f"
  done
  if [ -n "$missing" ]; then
    echo "install-manifest.sh: MXTK_PROJECT_BIN names files that do not exist in project-bin/:" >&2
    echo "  $missing" >&2
    echo "  Either add the script or remove the name — a manifest that lies installs nothing." >&2
    return 1
  fi
}

# --- self-check, the other direction: every existing project-bin script must be named --------
# The forward check above proves the manifest does not LIE. It cannot prove the manifest is
# COMPLETE, and completeness is the failure that actually happened: fixture-manifest.sh sat in
# project-bin/ for weeks, documented by skills/fixture-seeding.md as the entry point, installed
# into zero projects, and every check in this file passed the whole time.
#
# WARNING, NOT FAILURE — deliberately, and the reasoning matters because the wrong choice here
# reintroduces the bug:
#   * The forward check hard-fails because a named-but-absent file breaks the installer that is
#     running right now. An unnamed-but-present file breaks nothing at install time; it only
#     means a capability never travels. Aborting init-project.sh over it would take a working
#     scaffold down for a scratch file somebody left in project-bin/, and a check that can brick
#     the installer over an unrelated stray is a check that gets commented out within a week.
#   * The reason it stays honest anyway is MXTK_PROJECT_BIN_NOINSTALL: a genuinely
#     not-for-install file is silenced by DECLARING it, not by ignoring the message. So the
#     warning only ever fires on an undecided file, which is exactly the condition worth naming,
#     and it cannot decay into background noise that everyone learns to scroll past.
# If a caller wants this fatal (a CI gate, say), call the function and check its output — it
# prints the offending names to stderr and always returns 0.
_mxtk_manifest_check_bin_unnamed() {
  local here dir p f unnamed=""
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  dir="$here/../../project-bin"
  [ -d "$dir" ] || return 0
  for p in "$dir"/*; do
    [ -f "$p" ] || continue
    f="$(basename "$p")"
    case " $MXTK_PROJECT_BIN $MXTK_PROJECT_BIN_NOINSTALL " in *" $f "*) continue ;; esac
    unnamed="$unnamed $f"
  done
  if [ -n "$unnamed" ]; then
    echo "install-manifest.sh: project-bin/ holds file(s) named by NEITHER list:" >&2
    echo " $unnamed" >&2
    echo "  They install into no project at all. Add each to MXTK_PROJECT_BIN, or to" >&2
    echo "  MXTK_PROJECT_BIN_NOINSTALL with a reason. This is a warning, not a failure." >&2
  fi
  return 0
}

# --- self-check: lint rules exist, are marked, and none is silently undelivered ------------
# Forward (does the manifest lie?) plus reverse (is it complete?) — the same pair the
# project-bin checks above settled on, for the same reason: fixture-manifest.sh proved that a
# forward-only check passes happily while a documented file reaches zero projects.
#
# The marker requirement is load-bearing. sync-project.sh identifies "this file is ours" by
# that line alone; a rule shipped without it can never be maintained after first install,
# because it is indistinguishable from something the project wrote.
_mxtk_manifest_check_lint() {
  local here dir f missing="" unmarked="" unnamed="" rc=0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  dir="$here/../../lint-rules"
  [ -d "$dir" ] || return 0
  for f in $MXTK_LINT_RULES $MXTK_LINT_RULES_CONFIGURABLE; do
    if [ ! -f "$dir/$f" ]; then
      missing="$missing $f"
    elif ! grep -q '^# mxtk-lint-rule:' "$dir/$f"; then
      unmarked="$unmarked $f"
    fi
  done
  if [ -n "$missing" ]; then
    echo "install-manifest.sh: lint rules named here do not exist in lint-rules/:$missing" >&2
    echo "  Either add the file or remove the name — a manifest that lies installs nothing." >&2
    rc=1
  fi
  if [ -n "$unmarked" ]; then
    echo "install-manifest.sh: these lint rules lack the '# mxtk-lint-rule:' provenance marker," >&2
    echo "  so sync-project.sh could never maintain them after install:$unmarked" >&2
    rc=1
  fi
  # Reverse: a rule sitting in lint-rules/ that no list names reaches no project, and nothing
  # else would ever say so. Warning, not failure — same call as the project-bin reverse check.
  for f in "$dir"/*; do
    [ -f "$f" ] || continue
    case " $MXTK_LINT_RULES $MXTK_LINT_RULES_CONFIGURABLE $MXTK_LINT_RULES_NOINSTALL " in
      *" $(basename "$f") "*) ;;
      *) unnamed="$unnamed $(basename "$f")" ;;
    esac
  done
  if [ -n "$unnamed" ]; then
    echo "install-manifest.sh: lint-rules/ holds files no list names, so they install nowhere:" >&2
    echo " $unnamed" >&2
    echo "  Add each to MXTK_LINT_RULES, MXTK_LINT_RULES_CONFIGURABLE, or _NOINSTALL." >&2
  fi
  return $rc
}


# --- self-check: the verification engine, both directions ---------------------------------
# Same forward/reverse pair as project-bin, for the same reason. The reverse half matters more
# here than anywhere else in this file: the failure that created MXTK_PROJECT_TESTS was a whole
# directory of instruments that no manifest named, so nothing warned and nothing shipped.
_mxtk_manifest_check_tests() {
  local here dir f missing="" unnamed="" p
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  dir="$here/../../project-tests/e2e"
  [ -d "$dir" ] || return 0
  for f in $MXTK_PROJECT_TESTS $MXTK_PROJECT_TESTS_TEMPLATE; do
    [ -f "$dir/$f" ] || missing="$missing $f"
  done
  if [ -n "$missing" ]; then
    echo "install-manifest.sh: MXTK_PROJECT_TESTS names files not in project-tests/e2e/:" >&2
    echo "  $missing" >&2
    echo "  Either add the file or remove the name — a manifest that lies installs nothing." >&2
    return 1
  fi
  for p in "$dir"/*.js; do
    [ -f "$p" ] || continue
    f="$(basename "$p")"
    case " $MXTK_PROJECT_TESTS $MXTK_PROJECT_TESTS_TEMPLATE $MXTK_PROJECT_TESTS_NOINSTALL " in
      *" $f "*) continue ;;
    esac
    unnamed="$unnamed $f"
  done
  if [ -n "$unnamed" ]; then
    echo "install-manifest.sh: project-tests/e2e/ holds file(s) named by NEITHER list:" >&2
    echo " $unnamed" >&2
    echo "  They install into no project at all. Add each to MXTK_PROJECT_TESTS, or to" >&2
    echo "  MXTK_PROJECT_TESTS_NOINSTALL with a reason. This is a warning, not a failure." >&2
  fi
  return 0
}

_mxtk_manifest_check
_mxtk_manifest_check_bin
_mxtk_manifest_check_lint

# --- self-check: the lint rules are actually WIRED to a caller -----------------------------
# The rules can be perfect and still reach nobody. Delivery is two lines in each of
# init-project.sh and sync-project.sh — one `.` and one call — and two lines are exactly what
# a concurrent rewrite of those files drops without anyone noticing. The failure is silent by
# construction: projects simply never receive the rules, sync says "all copied artifacts up to
# date", and the stock rules that report a clean pass over nothing stay in place.
#
# So the manifest, which both callers load anyway, asserts its own wiring. Grep, not runtime
# introspection, because the point is to catch the line being ABSENT from the file on disk.
_mxtk_manifest_check_lint_wiring() {
  _here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
  [ -f "$_here/install-lint-rules.sh" ] || return 0
  _unwired=""
  for _c in init-project.sh sync-project.sh; do
    [ -f "$_here/../$_c" ] || continue
    grep -q 'mxtk_install_lint_rules' "$_here/../$_c" || _unwired="$_unwired $_c"
  done
  [ -z "$_unwired" ] && return 0
  echo "install-manifest.sh: lint rules are shipped but NOT WIRED into:$_unwired" >&2
  echo "  Those scripts must source bin/lib/install-lint-rules.sh and call" >&2
  echo "  mxtk_install_lint_rules <toolkit_root> <project_dir> <dry_run> <upgrade_spec>." >&2
  echo "  Until they do, no project receives the rules and nothing reports a problem." >&2
  return 1
}
_mxtk_manifest_check_lint_wiring
_mxtk_manifest_check_bin_unnamed
_mxtk_manifest_check_tests

# --- self-check: the e2e engine is actually WIRED to a caller ------------------------------
# Exactly the lint-rules wiring failure, one directory over. It WAS live: bin/install-tests.sh
# shipped the whole journey-proof engine and neither init-project.sh nor sync-project.sh called
# it (verified 2026-08-19: zero matches in each), so a freshly wired project had no tests/e2e/ at
# all and every journey rung of verify-module.sh faulted with "not installed" — the harness
# reporting itself broken.
#
# FIXED 2026-08-20: init-project.sh calls it after the crash-net loop, sync-project.sh in its
# section 4b. Both are the shipped script, not a copy of its loop.
#
# NOW A HARD FAILURE, as this comment said it should become "in the same commit that adds the
# call to both scripts". The reason it was only a warning was that a fatal check would have
# aborted every script sourcing this manifest — including the installers that had to carry the
# fix. That is no longer the situation, and the lint-rules twin directly above hard-fails for
# precisely this reason: the wiring is present, so its ABSENCE is a regression, not a to-do.
_mxtk_manifest_check_tests_wiring() {
  _here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
  [ -f "$_here/../install-tests.sh" ] || return 0
  _unwired=""
  for _c in init-project.sh sync-project.sh; do
    [ -f "$_here/../$_c" ] || continue
    grep -q 'install-tests.sh' "$_here/../$_c" || _unwired="$_unwired $_c"
  done
  [ -z "$_unwired" ] && return 0
  echo "install-manifest.sh: the e2e engine is shipped but NOT WIRED into:$_unwired" >&2
  echo "  Add: \"\$TOOLKIT/bin/install-tests.sh\" \"\$PROJECT_DIR\"" >&2
  echo "  Until then a wired project has no tests/e2e/ and every journey rung faults." >&2
  echo "  (Workaround for an existing project: bin/check-requirements.sh --fix)" >&2
  return 1
}
_mxtk_manifest_check_tests_wiring

# --- self-check: every instrument the template DECLARES has a script behind it --------------
# The third form of the same disease, and the one that stayed invisible longest, because the
# reference is not in a manifest list at all — it is a `script:` string inside a config template.
#
# Measured 2026-08-20. project.config.template.js declared TWO instruments whose scripts have
# never existed in this repo — `git log --all --diff-filter=A` finds no commit that ever added
# either `full-app-walkthrough.js` or `mobile-fieldscan.js`. report-normalize.js meanwhile treats
# `full-app-walkthrough` as a real, expected slot and asserts that no instrument is silently
# absent. So every project scaffolded from the template inherited a reference to a script nobody
# wrote, and the harness dutifully reported the APPLICATION at fault for it. A real run against
# PROJECT-A (a 6-module migration, 611 checks) recorded, verbatim: "tests/e2e/artifacts/findings.json does
# not exist — the instrument did not run, or ran without writing." Nothing was misconfigured. A
# sibling project hand-authored its own walkthrough because the toolkit never shipped one.
#
# Forward-only, and a HARD failure, for the same reason as _mxtk_manifest_check_bin: a declaration
# that names a missing file installs nothing and warns nobody. There is no reverse half — a script
# that exists without being declared is caught by _mxtk_manifest_check_tests above.
#
# Commented-out slots are deliberately ignored: commenting one out is how you legitimately park an
# instrument that has no script yet, and mobile-fieldscan is parked exactly that way today.
_mxtk_manifest_check_walkthroughs() {
  _here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
  _tpl="$_here/../../project-tests/e2e/$MXTK_PROJECT_TESTS_TEMPLATE"
  _dir="$_here/../../project-tests/e2e"
  [ -f "$_tpl" ] || return 0
  _phantom=""
  for _s in $(grep -o "^[^/]*script: *'[^']*'" "$_tpl" 2>/dev/null | sed "s/.*script: *'\([^']*\)'.*/\1/"); do
    [ -f "$_dir/$_s" ] || _phantom="$_phantom $_s"
  done
  [ -z "$_phantom" ] && return 0
  echo "install-manifest.sh: project.config.template.js declares instrument script(s) that do not exist:" >&2
  echo " $_phantom" >&2
  echo "  Write the script, or comment the slot out until it exists. A declared-but-missing" >&2
  echo "  instrument does not read as 'not built yet' — it reports the APPLICATION as faulty." >&2
  return 1
}
_mxtk_manifest_check_walkthroughs

# --- toolkit-owned stubs (check-agent.md) ----------------------------------------------------
# A template carrying MXTK_OWN_MARKER has no slots a person fills, so is_pure_stub (which keys on
# an unfilled {{SLOT}}) can never match it and every template edit would stop at "Kept … completed".
# "Unchanged since install" is recorded, not guessed: the installer writes `<name> <cksum>` into
# <project>/.claude/agents/.toolkit-owned (a dotfile — Claude Code loads only *.md). sync-project.sh
# refreshes a marked file only while its cksum still equals the recorded one; any hand edit —
# including a changed `model:` line — makes it differ, and the file is kept and reported.
MXTK_OWN_MARKER="TOOLKIT-OWNED"
mxtk_sum() { cksum < "$1" | awk '{print $1 "-" $2}'; }
mxtk_own_record() {   # <agents-dir> <file-name>
  local f="$1/.toolkit-owned"
  { grep -v "^$2 " "$f" 2>/dev/null || true; echo "$2 $(mxtk_sum "$1/$2")"; } > "$f.tmp" && mv "$f.tmp" "$f"
}
mxtk_own_unchanged() {   # <agents-dir> <file-name> — true when the file still matches its record
  local rec; rec="$(grep "^$2 " "$1/.toolkit-owned" 2>/dev/null | cut -d' ' -f2)"
  [ -n "$rec" ] && [ "$rec" = "$(mxtk_sum "$1/$2")" ]
}
