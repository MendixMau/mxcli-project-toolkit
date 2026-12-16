# Iterative Build Loop — BRD to Running Mendix App
**Applies to:** any mxcli project (migration and new apps alike).
**Requires:** bash and Python 3 — this skill runs toolkit shell scripts. Run `bin/doctor.sh` once on a new machine; it names anything missing and how to get it. Windows: use Git Bash, and see the Prerequisites section of `conversion-runbook.md`.
**Purpose:** Per-module build discipline for mxcli-assisted Mendix development. Replaces bulk MDL generation with a verified, iterative gate per module.
**Companion skills:** `brd-to-build-plan.md` (upstream — produces the plan this loop executes), `migration-pipeline.md`, `conversion-runbook.md` (Stage 5 — where the coverage checklist below gets confirmed with the user, not just self-extracted), `mdl-cookbook-microflows.md`, `bug-logs/mxcli-bugs.md`

---

## When to Use This Skill

- You have a build plan from `brd-to-build-plan.md` (module dependency order, resolved architecture questions, script sequence) and are ready to execute it in Mendix
- You want to avoid the pattern of "pages built but wrong" — where CE-error-free ≠ functionally correct
- You are working with mxcli + MDL scripting and need to know when to fall back to Studio Pro

---

## Core Principle

The build gate is **not** "0 CE errors." It is:

1. 0 CE errors **+**
2. Happy path verified as a demo user **+**
3. Every visible source field has a real widget binding **+**
4. The module's **business-rule coverage checklist** passes — not just extracted, but confirmed with the user at Stage 5 kickoff (`conversion-runbook.md`) as the actual definition of "done," and verified by `gate-agent` alongside Gate: BUILD, not left as a step someone might skip under time pressure.

A page with a stub banner and no data below it is a missing feature, not a stub. **CE-error-free ≠ done — the coverage checklist is what "done" means.**

**Corollary — MDL is drafted just-in-time, never stockpiled.** Scripts for phase N are written only
after phase N−1 has passed this gate. A backlog of pre-written, never-executed scripts is a defect,
not a head start: each one encodes assumptions about a model state that the intervening gates may
have changed (see `brd-to-build-plan.md`, "The build plan contains no MDL").

### Marking a script DONE (completed-implemented-tested)

Once — and only once — a script has passed the **full** gate above (0 CE / mxbuild-clean **+** happy-path verified **+** coverage checklist), rename it with a `done-` filename prefix so the working set always shows *what's left to build*:

```
git mv mdlsource/<NN-name>.mdl mdlsource/done-<NN-name>.mdl
```

- **A script named `<NN-name>.mdl` = still pending or in-flight. A script named `done-<NN-name>.mdl` = executed, mxbuild-clean, and verified.** The filename itself is the "which MDL is finished" signal (no separate folder); git commits per phase remain the authoritative history.
- Rename in the **same commit** as the phase gate pass (so "done" and "committed" are atomic).
- The file stays in place and re-runnable — if a later phase invalidates it, rename back (drop the `done-` prefix), fix, re-exec, re-done.
- Do **not** rename a script that only passed `mxcli check` or only exec'd without the happy-path/coverage check — `done-` means the *feature* works, not just that the MDL ran (mirrors the Core Principle: CE-error-free ≠ done).

`progress-report.html` phase status and the `done-` prefixes should agree — when every script for a phase is `done-`, that phase flips to ✓ in the tracker.

`project-bin/exec.sh` prints this rename reminder at the moment a script's gate passes clean.
`project-bin/done-drift-check.sh` (surfaced automatically by `close-task.sh`) is the backstop for
anything missed at that moment — it flags gate-clean scripts still missing their `done-` prefix,
and flags `architecture/build-plan.md` as stale once several BUILD-LOG rows have landed since it
was last touched. Neither auto-renames or blocks anything; both are informational only.

### Reopening Studio Pro and proposing to run the app

**An `mxcli` write never reaches a *running* Studio Pro.** SP holds the model in memory, so until it reopens, the change exists on disk and nowhere the user can see. That makes the reopen part of the gate, not an afterthought — and it is the step that turns "the MDL ran" into "the feature works," which the DONE rule above already insists on.

`project-bin/exec.sh` closes this automatically on gate pass:

| `SP_RESTART` | Behaviour |
|---|---|
| `1` | reopen without asking — agent turns, CI, chained scripts |
| `0` | print the hint only (pre-2026-08-11 behaviour) |
| unset | prompt when interactive; print the hint when there is no TTY |

It delegates to `restart-sp.sh`, which targets **only** the SP holding this project's `.mpr` (via `lsof`) — two projects open at once is normal, and killing the wrong one loses unsaved work. Defaults are conservative: no TTY means nothing is touched.

**Never end a build turn with "Studio Pro needs a restart" as a note for the user to action** — offer it, and on a yes, do it.

Two mechanics worth knowing before automating this yourself:

- **A synthesized `Cmd+Q` does not register on Studio Pro.** Use `osascript -e 'tell application "Mendix Studio Pro <version>" to quit'`; SP then releases its own lock file cleanly. Verify with `pgrep -f studiopro` and confirm `*.mpr.lock` is gone **before** any mxcli write — the standing rule that mxcli must never touch a `.mpr` while SP has it open applies to reads too.
- `restart-sp.sh` prompts for confirmation by default; pass `AUTO_SP=1` when calling it from a script or an agent turn, which cannot answer it.

The loop, end to end: **close SP → exec → gate → `done-` rename → reopen SP → propose Run Locally.**

---

## Requirements Drift-Sync Rule — BRDs stay live, not just historical

BRDs (`analysis/knowledge-base/brd/*.brd.json` or the project's equivalent) are the source of truth
every downstream stage reads from — `mdl-agent` synthesizes scripts from them, `gate-agent` checks
coverage against them, a future `ba-agent` module-brief pass inherits whatever they say. `PROJECT.md`'s
Decisions table is an **append-only log** of what was decided and why — it is not itself the current
definition of behavior. If a later-stage decision (an architecture refinement, a build-time judgment
call, a bug found mid-scripting) changes what a BRD asserts and the BRD is never updated, the two
diverge silently. Nobody notices until a future agent reads the stale BRD and inherits a wrong
assumption.

**Trigger — sync immediately, same session, when a confirmed decision does any of:**
- Resolves or contradicts an `openQuestions` entry already recorded in a BRD
- Changes the documented `purpose`, `returns`, `notes`, or `validations` of a microflow/page a BRD
  already specs
- Adds or changes a business rule a BRD's behavior section already encodes

**Do not trigger** for decisions a BRD never made a claim about (internal naming, layout choice, an
enum's internal value set) — there's nothing to drift, and syncing anyway is noise.

**Wireframes** → see `conversion-runbook.md` § 3b "Wireframes" (same trigger, visually observable changes only).

**User feedback mid-build** ("also add X", a remark on a screenshot) starts one step earlier, in
`change-intake.md`. It gets a `## Change log` row before any edit, the BRD or wireframe is edited
before the MDL, and the script runs as `./bin/exec.sh --cr CR-NN`. This rule is that loop's
BRD-sync step.

**Mechanism:** the lead names which BRD/wireframe file(s) the decision touches at the moment it
logs the decision to `PROJECT.md`. A helper that reaches the decision (`mdl-agent`, `gate-agent`)
reports it to the lead rather than writing `PROJECT.md` itself (owners: `change-intake.md`). If none, say so explicitly ("no BRD touched — internal/architectural only")
— a conscious skip, not a silent one.

**Marker convention + enforcement** (ownership and cadence live in `conversion-runbook.md` §3b):
tag the decision's `PROJECT.md` Notes cell `[sync: <files> UNSYNCED]` when it's pending, and `ba-agent`
flips it to `[sync: <files> synced <YYYY-MM-DD>]` after re-syncing. `bin/gate-check.sh` greps for the
`UNSYNCED` marker and **blocks every stage gate** until it's flushed — this is the mechanical backstop
that makes the rule stick, not just this prose. `[sync: none]` records a conscious "nothing to sync".

**Don't batch by a fixed count** ("sync every N decisions"). The cost that matters is the drift
*window*, not the sync *frequency* — a stale BRD sitting for "N more decisions" is exactly how drift
becomes invisible. The actual sync is usually a small, targeted diff (one purpose string, one
validations entry, one openQuestions status flip) — cheap enough to do the moment the decision lands.

This rule closes a real gap: nothing in the stage-forward pipeline (BRD → architecture → build)
naturally flows *backward* when a later stage changes something an earlier BRD claimed. It was
written after live drift was found on a real project (a PLM parts-flow project, 2026-07-21): a Stage-3
workflow refinement changed a microflow's query behavior and added a new validation, but the BRD
still had the old (wrong) description and two already-resolved open questions still marked "Open."

---

## Pre-Module Checklist (before writing any MDL)

> **Live visibility rule:** the moment this checklist is confirmed, post it — plus the build
> sequence below — in the chat with status marks, and keep it updated as each item lands. See
> `conversion-runbook.md` §1b (Live Checklist Protocol). The user must never have to ask
> "what are we doing right now?" mid-module.

Run this before scripting each module:

- [ ] **Module brief exists and passes its ready-check.** `architecture/modules/<Module>/module-brief.md` must exist (authored by `ba-agent` translation mode, per `module-brief.md`) with every ready-check box ticked: every screen has a wireframe, the access table covers every element, no open business question blocks this phase, write mode chosen for every STOP-row element. **No brief, or an unchecked ready-check item touching this phase → STOP.** Produce/complete the brief first — do not let the `mdl-agent` synthesize the module from raw BRDs. This is the just-in-time gate. `gate-check.sh` cannot require all briefs at Stage 4 (they don't all exist yet), so the ordering guarantee lives where the build actually gets its orders: every phase opens with a **`BRIEF` row** (`brd-to-build-plan.md` Step 5) — a check-then-create carrying its own `State` cell: does the brief exist and cover this phase's rows, and if not, write or extend it. `project-bin/exec.sh` **warns** if a script writes to a module with no brief — satisfied by either `architecture/modules/<M>/module-brief.md` or a `## Module brief — <M>` heading in the build plan (the single-module merged form) — but it does not refuse, and says nothing at all in a project with no build plan. À-la-carte use of this toolkit is a supported choice; the warning is a signal that a planned row was skipped, not a gate.
- [ ] **The project brain is on — or deliberately off.** Skip this item when PROJECT.md says `Context packs: no-brain` or `off` (a CLI release changed `mxcli brain`, or the app does not use it). Otherwise: `docs/brain/` exists beside the `.mpr` (`mxcli brain init`, once per app). The module's requirements are captured into their slice with FORWARD anchors at what will be built (`mxcli brain capture "<requirement>" --slice <slice> -a @Module.Element`, then `promote`), so `mxcli brain plan` reports BUILT/PLANNED from the model — progress nobody self-reports. A *why* learned while building (pattern chosen, trap hit) is captured with a BACKWARD anchor; a person promotes it (`close-the-loop.md`).
- [ ] **Each dispatch gets a pack.** Before handing a step to `mdl-agent`: `bin/context-pack.sh <Module> <Step> --out .mxcli/packs/<Module>-<Step>.md`, and give the helper that path instead of a reading list. Exit 1 means a name in the brief's Build steps row is not in the model — fix the brief before dispatching. Exit 3 means packs are switched off (`Context packs: off` in PROJECT.md) or the brief has no Build steps table (written before packs existed — don't retrofit it mid-build): dispatch with the reading list instead (the brief, the BRD rows, the skills the step needs). A *Build step* is one dispatch, one script; a build-plan `BUILD` row is one use case and usually lists several steps (`brd-to-build-plan.md` Step 3).
- [ ] Read source screenshots for this module top-to-bottom
- [ ] Read the feature doc (F-doc or BRD) for this module
- [ ] Extract the build checklist from the feature doc:
  - **Mandatory fields** → widget `Required` settings
  - **System-derived / read-only fields** → `Editable: Never`
  - **Conditional visibility** → container `Visible` expressions
  - **Validation rules** → `VAL_` microflows to implement **and a visible validation message on the page** — the rule firing server-side is not enough; the user must see why a save failed (a silent 4xx/5xx is a P1 in the UI review loop)
  - **Enumerations / lookups** → correct widget type (combobox, radiobuttons) — set from the start, not patched later
- [ ] **Confirm this checklist with the user before scripting, not after.** This is the per-module business-rule coverage checklist `conversion-runbook.md` Stage 5 asks the user to confirm — the item that decides whether the module is actually done. `ba-agent` owns getting the confirmation; `gate-agent` owns verifying it was met, alongside Gate: BUILD (below), before the module is marked done. A checklist nobody signed off on is just a private To-Do — it doesn't count as the definition of done.
- [ ] **If this module contains a `CREATE WORKFLOW`: read `workflow-structure-rules.md` before writing it** — the whole file, in this session, not a citation of it. Then carry its §12 counts and the build plan's construct row into the module checklist: every construct the Stage-3 diagram asks for is either written in MDL here, or is a numbered **hand-add in Studio Pro** row that must be ticked before the module is marked done. A hand-add row silently dropped is invisible to `mxcli check`, to `mx check`, and to the module's own tests — the model is green and the construct is absent. Copy the hand-add rows verbatim from `brd-to-build-plan.md` → "A module carrying a workflow gets a construct row"; do not re-derive them.
- [ ] Identify all pages/microflows this module will reference that don't exist yet → create stubs first (separate script, apply before the main script)
- [ ] MPR snapshot rotation is in place (see below) — do **not** make ad-hoc copies like `Project.mpr.backup`

### MPR snapshot rotation (the crash net)

Ad-hoc backup copies (`.mpr.backup`, `.mpr.pre-something`) accumulate, rot, and nobody remembers what they were. Use a **bounded, automated rotation** instead.

**Critical:** an MPR project is two parts — `Project.mpr` (SQLite index) and `mprcontents/` (BSON unit files holding the actual model data). Snapshotting only the `.mpr` is incomplete. A corrupted `mprcontents/` file cannot be restored from the `.mpr` alone, and Studio Pro will refuse to open the project with a `KeyNotFoundException` referencing a missing GUID. **Always snapshot both.**

- Project has `bin/snapshot-mpr.sh` and `bin/restore-mpr.sh`.
- **`bin/exec.sh` calls `snapshot-mpr.sh` automatically** — use exec.sh as the standard build command. Only run `bash bin/snapshot-mpr.sh` manually if calling `mxcli exec` directly (bypassing exec.sh).
- Keeps 5 newest snapshots, prunes older ones automatically.
- Git commits per phase gate are the real history (`mprcontents/` tracked). Snapshots only cover mid-session corruption between commits.

#### `bin/snapshot-mpr.sh`

```bash
#!/usr/bin/env bash
# Snapshot MPR + mprcontents before a script batch. Prunes to 5 newest.
set -euo pipefail
cd "$(dirname "$0")/.."

MPR="$(ls *.mpr | head -1)"
CONTENTS_DIR="mprcontents"
SNAP_DIR=".mpr-snapshots"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
DEST="$SNAP_DIR/$TIMESTAMP"

mkdir -p "$DEST"
cp "$MPR" "$DEST/$MPR"
[ -d "$CONTENTS_DIR" ] && cp -r "$CONTENTS_DIR" "$DEST/$CONTENTS_DIR"

echo "Snapshot saved: $DEST"
ls -dt "$SNAP_DIR"/20* 2>/dev/null | tail -n +6 | while read -r old; do rm -rf "$old"; echo "Pruned: $old"; done
echo "$(ls -d "$SNAP_DIR"/20* 2>/dev/null | wc -l | tr -d ' ') snapshot(s) kept"
```

#### `bin/restore-mpr.sh`

```bash
#!/usr/bin/env bash
# Restore MPR + mprcontents from a snapshot.
# Usage: bash bin/restore-mpr.sh [snapshot-dir]   (defaults to newest)
set -euo pipefail
cd "$(dirname "$0")/.."

MPR="$(ls *.mpr | head -1)"
CONTENTS_DIR="mprcontents"
SNAP_DIR=".mpr-snapshots"

SNAP="${1:-$(ls -dt "$SNAP_DIR"/20* 2>/dev/null | head -1)}"
[ -z "$SNAP" ] && { echo "ERROR: no snapshots in $SNAP_DIR"; exit 1; }
[ ! -f "$SNAP/$MPR" ] && { echo "ERROR: snapshot missing $MPR"; exit 1; }

echo "Restoring from: $SNAP"
cp "$SNAP/$MPR" "$MPR" && echo "  Restored: $MPR"
if [ -d "$SNAP/$CONTENTS_DIR" ]; then
  rm -rf "$CONTENTS_DIR"
  cp -r "$SNAP/$CONTENTS_DIR" "$CONTENTS_DIR"
  echo "  Restored: $CONTENTS_DIR"
else
  echo "  WARNING: snapshot has no $CONTENTS_DIR — MPR index only (may be incomplete)"
fi
echo "Restore complete."
```

Add `.mpr-snapshots/` to the project `.gitignore`.

The two scripts above are printed to show what they do. **`project-bin/snapshot-mpr.sh` and
`project-bin/restore-mpr.sh` are the authoritative copies** — install them with
`bin/init-project.sh` rather than pasting from here.

#### When Studio Pro crashes on open (KeyNotFoundException / AggregateException)

This means a BSON unit file references a GUID that no longer exists in the model — typically caused by dropping an entity that pages or cross-module associations still point to. `mxcli` can still read/write the MPR; only `mx check` and Studio Pro fail.

**Recovery procedure:**
1. `bash bin/restore-mpr.sh` — restore both `.mpr` and `mprcontents/` from the newest snapshot
2. If no clean snapshot is available: use `mxcli` to surgically drop the documents that reference the missing GUID, then recreate them clean
3. After recovery, re-run `./bin/exec.sh` on a no-op/next script (its mxbuild gate re-validates the model), or open the project in Studio Pro to confirm it loads cleanly, before proceeding

---

## Standard Build Command — `bin/exec.sh`

Every project should have a `bin/exec.sh` wrapper that runs the full build cycle in one command:

```
uncommitted-guard → SP-open-guard → concurrent-writer-guard → snapshot → mxcli exec → mxbuild gate → (auto-restore on failure) → tell user to reopen SP manually
```

**Never auto-kill or auto-reopen Studio Pro from exec.sh.** See SP Lifecycle Rule below.

### Why this script exists — four hard-learned problems

1. **Port 8081 stays occupied.** The Mendix Java runtime keeps its socket open after Studio Pro closes. The next Run Locally fails with "port already in use." Fix: `lsof -ti :8081 | xargs kill -9` in `restart-sp.sh` only, not in exec.sh automatically.
2. **`$(pwd)` path breaks when invoked from a different cwd.** Fix: anchor with `${BASH_SOURCE[0]}` so the path is always relative to the script file.
3. **`mxcli check` does not catch BSON corruption.** It validates MDL grammar only. The only reliable gate is running the real mxbuild binary after exec — see gate below.
4. **MCP writes lost on snapshot restore.** If mxbuild fails and exec.sh auto-restores from snapshot, any MCP work done since the last `git commit` is silently lost. The uncommitted-MPR guard prevents this by refusing to exec while uncommitted changes exist.

### SP Lifecycle Rule — never auto-restart SP

**Never** `pkill` Studio Pro or `open -a` it automatically from exec.sh. This was learned after auto-restart caused stale lock files, version-selector dialogs, and "cannot open files in the data format" errors on macOS in certain environments. Instead: exec.sh prints a message and waits for the user to close and reopen SP manually. Only `restart-sp.sh` kills/reopens SP, and only when the user explicitly asks for it.

### There is no template to copy — `bin/init-project.sh` installs the real one

**The script lives at `project-bin/exec.sh` in this toolkit, and that copy is the only one.**
`bin/init-project.sh` installs it (with `_common.sh`, `snapshot-mpr.sh`, `restore-mpr.sh`,
`restart-sp.sh`, `save-sp.sh`) into the project's `bin/`. Do not hand-write one, and do not paste
one out of a document.

This section used to carry a 130-line copy of that script, and the copy is what broke:

- Its gate branched on `[[ -f "$ERRORS_FILE" && -s "$ERRORS_FILE" ]]`. But `--write-errors` writes
  the file **always** — `{"problems":[]}` on success, which is non-empty — so a *clean* build took
  the restore branch, printed `✗ mxbuild: 0 error(s) found — restoring snapshot`, exited 1, and
  rolled back good work. The `else` branch commented "Exit 0, no errors file → model is clean" was
  unreachable in the normal case.
- `project-bin/exec.sh` had the correct `CE_COUNT = 0` test from 2026-07-29. The fix reached the
  shipped script and never reached the document people paste from, and the broken copy was the
  authoritative-looking one.
- The same drift hit the SP-reopen logic: `fcf5ad0` taught `project-bin/exec.sh` to reopen Studio
  Pro, while the copy here still ended with "Please close the project in Studio Pro" — the exact
  line that commit was written to delete.

Two copies of a 140-line script is the numbering bug with a bigger blast radius. Read
`project-bin/exec.sh` when you need the detail; what follows is what the script guarantees, which
is the part worth stating twice.

**Gate invariants — true of `project-bin/exec.sh`, and the acceptance criteria for any change to it:**

| Invariant | Why |
|---|---|
| Branch on the **parsed error count**, never on the errors file's existence or size | `--write-errors` writes `{"problems":[]}` on success; "file is non-empty" reports every clean build as broken |
| `mxbuild` exit ≠ 0 **with no errors file** is a distinct failure — bad args, JVM crash, missing Java home | Treating it as "no file ⇒ clean" lets an unverified model through |
| `mxcli exec`'s status is **captured**, never allowed to trip `set -e` | Aborting skips the gate, the restore and the log. Before mxcli v0.27 exec was not transactional, so partial changes were already live; v0.27+ rolls the run back, and the gate still owes its log row |
| The pre-exec `mxcli check … --references` runs **before** the snapshot | The only gate that can reject a script before it mutates the `.mpr` |
| On mxcli ≥ v0.19.0, `exec` **also** runs its own pre-flight and refuses a script whose checks report an error — "Refusing to execute … Nothing was written." — including **MDL-ORDER01** (a statement referencing a document a *later* statement creates) | Read that refusal as the gate working, not a regression; the fix for ORDER01 is reordering the create above its first reference — pre-v0.19 the same script half-applied before dying (v0.27+ rolls back any write-time failure) |
| Every outcome writes exactly one build-log row, carrying an ISO-8601 stamp and an explicit gate verdict | A clean build that logs nothing makes "no row" mean nothing at all — see the build log section below |
| `last-mxbuild-errors.json` is cleared at the **start** of a run, not on success | An interrupted run must not leave a previous failure's file looking like its own report |
| Studio Pro is never auto-killed; the reopen is offered, then done on a yes | See the SP Lifecycle Rule above |

### Standalone SP restart — `bin/restart-sp.sh`

Only run this when the user explicitly asks to restart SP. Invoke the binary directly — `open -a` can trigger macOS's file-association picker in some environments:

```bash
#!/usr/bin/env bash
# restart-sp.sh — kill runtime + SP, then reopen. Use only when explicitly asked.
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
MPR="$PROJECT_ROOT/MyProject.mpr"
SP_APP="Mendix Studio Pro X.Y.Z"           # ← exact name as in /Applications/

lsof -ti :8081 | xargs kill -9 2>/dev/null || true
pkill -9 -f "Contents/MacOS/studiopro" 2>/dev/null || true
sleep 2
rm -f "$MPR.lock"
# Invoke binary directly — avoids macOS file-association picker (BUG-LOCAL-03)
"/Applications/$SP_APP.app/Contents/MacOS/studiopro" "$MPR" &
echo "✓ SP restarting — click Run Locally when it finishes loading."
```

### Every model write goes through `bin/exec.sh` — and what to do when a guard refuses

Every MDL script, and every one-off model patch (`--patch`), is applied with `./bin/exec.sh`.
A raw `./mxcli exec` writes no BUILD-LOG row, takes no snapshot and runs no gate, so the change
shows as "not recorded" to everything that reads the build log (status, done-drift, proof views).

When a guard refuses, the script's change is not in the model, unless exec.sh says the write is kept (exit 4 or 5, exit 1 under `Lint gate: hard`, ⚠️ PARTIAL) — then do not re-apply it.
Exit codes (defined in the `exec.sh` header): `0` applied, gate passed · `1` not applied or rolled back, or ⚠️ PARTIAL (kept: a LINT ROSE under `Lint gate: hard`) · `2` usage ·
`4` applied, gate passed, lint only (LINT ROSE/BLIND) · `5` applied, UNVERIFIED: run `./bin/verify-model.sh` before the next exec. Most refusals also write a
BUILD-LOG row (uncommitted model, `--commit-first`, a failed pre-exec check, a gate that could
not run, PRE-EXISTING errors, a NEW gate error); the plain Studio Pro refusal, the lock refusal and argument errors only print.
Your move is one of three — **commit, wait, or stop and report** — never an override:

| Refusal | Do this |
|---|---|
| Uncommitted model changes | Re-run with `--commit-first` (commits the `.mpr` + `mprcontents/` only), or commit them yourself, then re-run |
| Studio Pro holds the model (also refuses `--commit-first`) | Stop. Ask the person to save (Cmd+S) and close the project; never kill Studio Pro |
| Another session holds this project's exec lock | The lock refuses at once; it does not queue. Re-run after the other apply finishes. A dead holder is taken over automatically — never `rm` the lock |
| The mxbuild gate cannot run, even after its own download | Stop and report; run `bin/doctor.sh`. `ALLOW_UNVERIFIED=1` only when the person says so |
| Pre-exec check or a NEW mxbuild error | Fix the script. That is the gate working |
| `PRE-EXISTING <codes>` — errors already in the model before this script | Not the script's cause. Stop and report: it needs Studio Pro (e.g. "Update security") or a separate fix script, not a retry |
| `lint could not run` with "no baseline yet" (the first exec, usually the scaffold) | Take the first baseline now, with the person: `bin/lint-gate.sh --update-baseline`. Later rises then measure the build, not the template |
| `LINT ROSE` after a clean mxbuild (exit 4, or 1 under `Lint gate: hard`; write kept) | Expected often in a growing app, and not a broken script: do not re-apply it. Fix the new lint findings, or stop and report; only the person accepts a rise, with `bin/lint-gate.sh --update-baseline --reason "<why>"` |
| Any other refusal | Read the remedy exec.sh prints and do that; the table above is not the full list of guards |

**Idempotence check — one `mxcli diff`, never a second exec.** After a script applied (exit 0 or 4), when
the row claims it is re-runnable (`create or modify`, grants, microflows), run
`./bin/idempotence-check.sh <script>` (1-3 s). It runs `mxcli diff -p <mpr> <script>` and grades the
OUTPUT: `PASS` (exit 0) only when the diff says `0 new, 0 modified, 0 removed`; `FAIL` (exit 1) on any
`Refused:` line or any change; `UNPARSEABLE` (exit 2) when there is no Summary line. `mxcli diff` exits 0
even when it prints `Refused`, so the exit code alone is never the verdict. A second gated exec costs
35-120 s and cannot see the failure that matters: a #667 `alter navigation insert` that duplicates a
menu item (5 -> 6 items) passes mxbuild with 0 errors. Stubs, plain `create page` and `alter page insert`
are refused on a re-run by design: do not run the check on those and do not call a FAIL there a defect.

**Never set `FORCE_EXEC=1` on your own initiative** — only when the person tells you to, naming
the risk. The failure it causes: an agent hits the uncommitted-model guard mid-loop, sets
`FORCE_EXEC=1` to keep going, the next script's gate fails, and the auto-restore silently drops
every MCP change made since the last commit (problem 4 above). The guard is the only thing
between those two events.

**The MCP write path stays allowed** where `learned-mdl-preflight.md` prescribes it (its
Step 0 write-mode choice), and it is **accepted as unrecorded**: no exec row, no exec gate. Its record
is the commit you make before the next exec (the pre-exec sequence below, step 2), with a
message that starts `MCP:` and names what changed.

**Check before closing a phase:** every model-changing commit since the phase began is covered
by one of three things — an `✅`/`⚠️ applied`/`⚠️ PARTIAL` BUILD-LOG row for the script it commits, a
`--commit-first` commit (message `model: commit pending model changes before exec.sh …`), or an
`MCP:` commit. Blocked and failed rows have no commit, so this is a coverage check, not an
equality between counts. Done when all N model commits are covered, N of N. A commit covered by
none of the three is a raw `mxcli exec` — re-run that script through exec.sh, or record why it
cannot be. After a `⚠️ PARTIAL` row, finish the script's remaining statements; never re-run the whole script.

### The gate checks the saved file — save, then check

`exec.sh`'s mxbuild gate reads the `.mpr` on disk, never an editor's in-memory model, so after
any Studio Pro or MCP edit, **save first, then check**. The failure this prevents (field
comparison, 2026-09-29): an MCP build ran `mx check` against a stale disk copy and 229 errors
stayed hidden until a real save. Step 1 of the sequence below is that save; exec.sh's
Studio-Pro-holds-the-model refusal exists for the same reason.

### Gate cost as the model grows — what to batch, and what not to

The per-script apply grows with the model (field run, 2026-09-29: 22–30 s per script in the
first slice, 55–65 s in the second, almost all of it mxbuild). What the gate already saves:
the pre-flight baseline mxbuild is skipped when the verification stamp says the model is
unchanged since its last clean build, so a run of clean applies costs **one** mxbuild each, not
two. A second apply while one is running is refused by the exec lock instead of colliding (two
of eleven failed applies in that run were concurrent mxbuild collisions, from before the lock);
re-run it after the other apply finishes.

`exec.sh` has **no** batched-gate mode. Do not imitate one with `SKIP_CHECK`, `SKIP_BASELINE`,
`FORCE_EXEC` or raw `mxcli exec` runs between gates — each of those is an unrecorded or
unverified write. If gate time dominates, reduce the number of applies at the granularity level
(see "Iterative Granularity": layer scripts rather than per-page ones where partial recovery is
unlikely, fewer stub-then-fill passes) — never by drafting less in parallel.

Why there is no check-only gate yet (#444, probe 2026-10-26, Mendix 11.13.0 / mxcli v0.28.0, a
blank `mxcli new` app plus one entity and microflow, 4 cores, 3 runs each): `mx check` took
11–14 s where `mxbuild --target=deploy` took 24–33 s, and both reported the same model error
(CE0117 after a dropped attribute). But with the model clean and one broken file under
`javasource/`, `mx check` said **0 errors, exit 0**, while the deploy build failed in
"compiling Java actions" with an **empty** `problems[]` list. A check-only gate would have
passed a Java compile error. So a check-only gate needs a full deploy whenever `javasource/` or
`theme/` changed and at module close — a gate redesign, parked on #444.

**Draft the ready set in parallel, apply serially.** The unit is the build-plan row, and a script may
carry several rows: low-risk rows of one module that are ready together (enumerations, entities and
associations, CRUD pages over them, simple sub-microflows; pages built to a wireframe are the exception, one at a time, `dispatching.md`) go in **one script**, so the per-apply loop
(check, apply, mxbuild gate, commit) is paid once for the group. Rows that touch security (roles, access
rules), workflows, AI agents, REST, Java actions or a STOP rule 21 target stay **one row per script**:
those are where a failed apply must roll back the least. `bin/row-groups.sh` prints the groups
from the build plan; a script names its rows in a `-- rows: 16,17` header (its file name, `16-19-….mdl`,
counts only with `Row groups: on` in PROJECT.md: `brd-to-build-plan.md` numbers scripts on their own
sequence), and exec.sh refuses such a script when it splits a low-risk group or mixes a high-risk row in
(override: `MXTK_ROWS_OVERRIDE="<why>"`, logged) (run 2, 2026-10-26: arm C wrote 0.93 scripts per row against the cloud's 0.34,
and paid a 22-128 s loop per script). The same gate refuses the first such script past a module's last row
until `docs/progress/module-close/<Module>.md` exists: run `bin/module-close.sh <Module>` and act on it
(run 2, arm D skipped the Procurement close when it was only a prompt rule). The close also runs mxcli's own report pages for the module (`skills/mxcli-reports.md`; section 2b of that report, report only). The ready
set is every `BUILD` row whose "Depends on" rows are all applied, minus overlapping writers: two
rows whose scripts `create or replace`, `alter` or drop+create the same document (the row's
written documents are listed in Produces, `brd-to-build-plan.md`) are never in one ready set,
whatever "Depends on" says, and no row is drafted while its Produces overlaps a drafted but
unapplied row. Rows in the ready set run at once; within a row, its scripts go in
order, one `mdl-agent` per script. Applies go one at a time through `exec.sh` (the exec lock
refuses a second); after each apply, recompute the ready set. The failure this prevents: a run
that drafted one script at a time and sat idle while each draft finished. The risk it adds: a
queued draft can restate a document as it was before a sibling apply — STOP rule 21's incident,
where the second of two drop+creates of a shared seed aggregator silently dropped a seed call
with `mx check` at 0 errors. So before applying a draft, if an apply that landed since it was
drafted **wrote a document this draft also writes** (compare the `create or replace` / `alter` / `drop`
targets of both scripts; a `grep` of the qualified names is enough), or the draft touches a STOP rule 21
target, run `mxcli diff -p <mpr> <script> --format struct`. Drafts with no shared target skip the diff:
it is the slowest read verb (14-21 s on a 21-module model; 53.5 s lead median late in run 2) and found
0 stale restatements in 98 runs there (`learned-mdl-preflight.md` STOP
rule 23; check each `-` line against `describe` per its BUG-146 note before re-drafting): any
confirmed `-` line, or any target STOP rule 21 covers (aggregator, after-startup chain, navigation), means
re-draft from a fresh `describe` — never patch. `exec.sh`'s own
`check --references` cannot see this: a stale restatement still resolves. Report
`ready set N, drafted N, applied k`.

### Pre-exec sequence when MCP work was done

Before running exec.sh after any MCP session:

```
1. Cmd+S in Studio Pro (or run save-sp.sh)
2. git add MyProject.mpr mprcontents/ javasource/ javascriptsource/ && git commit -m "MCP: <what changed>"
3. Close the project in Studio Pro
4. ./bin/exec.sh mdlsource/my-script.mdl
```

Step 3 is required — exec.sh refuses if SP has the project open.

### Committing after an exec — enumerate, then name

`mxcli exec` rewrites the `.mpr` **and** every `mprcontents/*.mxunit` it touched. You did not
name those units, so you do not know their paths. That collides with the rule that keeps a
shared working tree safe:

- A blind `git add -A` sweeps in whatever a concurrent session has staged, and in a gutted-tree
  state commits a ~108 MB blob (`mpr-corruption-and-sp-load-errors.md`).
- So commits pass explicit pathspecs — but **an explicit pathspec cannot name a file you did
  not know changed.**

Resolve it by enumerating first, then naming:

```
mxcli exec mdlsource/my-script.mdl -p App.mpr
git status --short                      # <- the list of what exec actually wrote
git add App.mpr mprcontents/ javasource/ javascriptsource/ mdlsource/my-script.mdl
git commit -m "Row 16: <what>" -m "$(./bin/row-trailers.sh 16)"   # Row:/Claims: trailers; exec.sh prints this line
```

`mprcontents/` as a directory pathspec is the right grain: it catches every unit the exec
rewrote. `javasource/` and `javascriptsource/` catch the action bodies exec writes beside the
model (`create java action ... as $$`): left out, the app builds here and not in a clone.
Drop one the app does not have: git refuses the whole add on a missing pathspec.
This is still not `add -A` — every path is named.

**Why this is written down (2026-09-16, a MOC/PSSR app replacement).** A commit named
`App.mpr` and the script, and left the exploded navigation unit behind. Git reported
`2 files changed` and the working tree looked finished; the `.mpr` and its own contents
disagreed in the commit, which is an internally inconsistent Team Server checkout. Nothing in
the exec, the check or the commit said a word — it surfaced only because a stop hook noticed
the tree was dirty. **Read `git status --short` after every exec, before writing the
pathspecs.**

### Per-project setup checklist

- [ ] Run `bin/init-project.sh <project-root>` — it installs `exec.sh`, `_common.sh`,
      `snapshot-mpr.sh`, `restore-mpr.sh`, `restart-sp.sh` and `save-sp.sh` from `project-bin/`,
      already executable and with nothing to edit: the `.mpr`, the Studio Pro version and the
      mxbuild path are all discovered at runtime by `_common.sh`
- [ ] Confirm `bin/exec.sh` really came from `project-bin/` (`diff` them). `init-project.sh`
      deliberately never overwrites an existing `bin/exec.sh`, so a project initialised months ago
      is frozen at whatever the template was that day — every hand-edited copy found so far was
      strictly older and missing a fix
- [ ] Add `.mpr-snapshots/` to `.gitignore` (snapshot scripts use this directory — do not also create `build/snapshots/`)
- [ ] Add rule to `CLAUDE.md`: the uncommitted-MPR guard — required sequence before any exec
- [ ] Add rule to `CLAUDE.md`: never auto-restart SP; always tell the user to close and reopen manually

---

## The Build Loop

**Before the first module, once per app: the walking skeleton** (`walking-skeleton.md`) — one thin slice through every layer below, proven in the running app with a journey that can fail and a screenshot that was looked at. Do not start step 1 of the first module until its register line exists; a loop whose gate cannot execute (a wrong-arch mxbuild, a test runner nobody wired) passes every step below and proves nothing.

Repeat for each module. **This is a list, not a code block** — it was fenced for most of its life,
which is why nobody saw that its steps and its gates had drifted out of order. Gates are named, not
numbered: a gate inserted in the middle used to leave every ordinal behind it wrong, silently.

1.  Read source screenshots top-to-bottom (not the data model outward)
2.  Read feature doc section for this module
3.  Extract build checklist (mandatory, read-only, conditional, validation)
4.  Sketch page data-view nesting → derive microflow signatures
5.  Create stub pages/microflows for any forward references (separate script, apply first)
6.  **Gate: SYNTAX — `mxcli check --references` (mandatory, never skip):**
    Runs **inside `bin/exec.sh`**, before the snapshot and before `mxcli exec`, on every apply in
    the steps below. You do not run it as a separate command; `SKIP_CHECK=1` disables it and needs
    a reason written down.

    It is the **only** gate that can reject a script *before* it mutates the `.mpr`. Everything
    after it recovers by snapshot-restore, which is a rollback, not a prevention. For most of this
    loop's life the discipline was mandated in prose and enforced nowhere — `exec.sh` went
    snapshot → exec → mxbuild — so a reference error `mxcli check` catches in two seconds instead
    reached `exec`, mutated the model, and cost a full restore cycle.

    It validates MDL grammar and references only. It does **not** catch BSON corruption; that is
    Gate: BUILD's job, and neither substitutes for the other.
7.  Write + apply microflows
8.  Write + apply pages (following screenshot top-to-bottom)
9.  **Gate: BUILD — mxbuild / BSON validation (mandatory, never skip):**
    This runs **automatically inside `bin/exec.sh`** — the local `mxbuild` binary compiles the MPR
    with `--target=deploy --write-errors` right after `mxcli exec`, and auto-restores the pre-exec
    snapshot on any *new* error. You do not run a separate command; a clean exec.sh run *is*
    Gate: BUILD passing. `mxbuild` (Studio Pro's own compiler) is the reliable gate because
    `mxcli check` validates MDL grammar only and does **not** catch BSON corruption.

      - **Why the binary, not `mxcli docker check`:** the direct-binary path proved more reliable in
        practice — no per-machine `mxcli setup mxbuild` step, no Linux CDN binary that silently can't
        load `mprcontents/`, no `--no-update-widgets` crash. `docker check` remains a valid
        alternative for CI / non-macOS runners where the local Studio Pro binary isn't installed.
      - CE0066 alone = **conditional pass**: only Studio Pro can recompute the security hash.
        Open Studio Pro, open the affected domain model, click "Update security", Cmd+S. (mxbuild may
        keep reporting CE0066 until SP recomputes it — do not block the build on CE0066 alone.)
      - **Fallback if the mxbuild binary can't run** (not found, JVM error): exec.sh preserves the
        snapshot and exits non-zero rather than passing. Verify manually — open Studio Pro and check
        the project loads cleanly:

        ```bash
        open -a "Mendix Studio Pro X.Y.Z" app.mpr   # macOS
        ```

        If SP opens without an error dialog → gate passes. If it shows `AggregateException`,
        `KeyNotFoundException`, or `AttributeIdentifier` errors → restore snapshot immediately.
        **This fallback is mandatory — never mark a script DONE without Gate: BUILD passing.**
      - **Read the verdict, not the exit code.** Every run appends one row to `docs/BUILD-LOG.md`
        with an ISO-8601 stamp and a `gate` cell: `pass` · `fail` · `skipped` · `unverified` ·
        `not-run`. Only `pass` means anything looked at the model. Full error detail for the most
        recent *failing* run is at `.mpr-snapshots/last-mxbuild-errors.json`, which is cleared at
        the start of every run — if it is absent, this run did not fail, and if it is present it
        belongs to this run and no other.
10. **Grant completeness check (mandatory before happy-path):** for every page and microflow built in this phase, verify grants exist for the module roles that compose each user role. Run:

    ```
    show user roles;
    show security matrix in Module;
    show access on page Module.PageName;
    show access on microflow Module.MFName;
    ```

    For each user role, trace which module roles it composes (`show user roles`), then confirm those module roles appear in the access list of every element that user role needs to reach. A page or microflow with no grants shows a blank result — fix before proceeding. The demo user is only the login vehicle; the access check is on module roles, not the demo user account. mxbuild will not catch missing grants; only the running app reveals them otherwise.
11. If GRANT scripts were applied → Studio Pro "Update security" → Cmd+S
12. **Update the project's progress tracker** (e.g. `MIGRATION-PROGRESS.md` or equivalent) —
    mark this script/module as built and gate-verified, right after Gate: BUILD passes and Studio Pro
    is confirmed to open/run without errors. Do this BEFORE the testing steps below — a build that
    passed its gate is progress worth recording even if testing hasn't run yet; don't let the two
    get conflated or let tracker updates wait on a separate testing pass.
13. Walk the happy path as a non-admin demo user:
      - After exec.sh completes, tell the user to close and reopen the project in SP, then Run Locally
      - Wait for the user to confirm SP is running — never assume
      - Confirm the app is actually serving the new build: `curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/login.html` → `200`. The browser shows the old JS bundle until SP recompiles; screenshots taken before this check show stale state.
      - Log in as demo user (not Administrator)
      - **Navigate by clicking the nav item / button — not a direct URL** (→ see `module-review.md` § 4c)
      - Fill minimum required fields
      - Click save / next
      - Confirm record created or navigation succeeded — **and confirm the demo user actually reached the page** (a blank screen or unclickable nav is a failure, not a pass)
14. **Gate: UI — one `module-review.md` pass, scoped to this module (mandatory, per module):** this
    is not "take a screenshot" — it is the functional + visual verification that mxbuild and "record
    created" cannot do. `module-review.md` is the ONE pass for closing a module; it replaces the
    tombstoned `module-completion-loop.md` and `ui-review-loop.md`. Five stages, one report:

    > **Do not wait until here to look at a page for the first time.** This gate fires per
    > *module*, so on a single-module app it is once, at the very end, after every page already
    > exists. Run `skills/ui-loop.md` — one page, one screenshot, four questions, minutes — after
    > **each page-building script**, all through steps 8–13 above. It does not discharge this gate
    > and produces no report; it just stops a visual defect from living four scripts deep before
    > anyone sees it. Measured (2026-08-24): a detail page shipped stacked instead of two-column
    > because its layout class was never in the real theme — introduced at script 09, mxbuild clean
    > and every journey green, found only here.

    ```
    1. BUILD    already done — steps 1-9 above
    2. GATE     already done — Gate: BUILD (bin/exec.sh, 0 mxbuild errors, lint clean)
    3. PROVE    one command runs the mechanical rungs: `project-bin/verify-module.sh <Module>`
                — conformance-check + graph-sweep + coverage-check (model-side, parallel) +
                journeys (UI/Playwright + Data/OQL + Trace/OTel, one ordered walk via
                journey-runner.js) + journeys-control (positive control) + monkey.js pass
                (`monkey-test.md` — diagnostic crash/fuzz net, never proof on its own). This
                IS the UI/Data/monkey rungs, run as one instrument — not a second pass
                alongside them. `wiring-sweep.md` (every clickable element on the page gets
                clicked and checked for an effect, not just what a journey visits) runs
                alongside it but by hand, deliberately outside verify-module.sh. Deep form
                when an instrument is green and you cannot say what would have made it red:
                journey-proof.md
    4. LOOK     THE INTELLIGENCE CHECK — every page this module added, not just the
                ones the happy-path walk (step 13) visited. Is it logical? Does it
                look right? Does it match our design? Stages 1-3 cannot answer any
                of those. This is the stage that gets skipped, and the stage the
                escaped defects come from.
    5. CONFIRM  one report, explicit denominator (`N of N pages reviewed`), a human
                look, then next module
    ```

    At minimum, stage 3/4 must confirm for each page this module added:
      - **Every displayed field shows its value** → see `module-review.md` § 4c (a persistent blank is P1).
      - **Every grid/gallery** shows rows or a proper empty-state message — never nothing.
      - **Every action/View button** points at the *current* page, not a superseded one (`DESCRIBE PAGE`).
      - **Every nav item, breadcrumb, and button actually reaches working logic** — a wired affordance with no microflow behind it, or one that dead-ends, is a P1, not a cosmetic finding.
      - **Required-field validation surfaces a visible message** — a silent 4xx/5xx save is a P1.
      - **Built StyleGallery components are actually used** on this page (badges/steppers/empty-states), not reimplemented as plain text.
      - **Wireframe-vs-live** compare where a wireframe exists; degrade loudly (log it) where one doesn't — see `module-review.md`'s degradation table. The wireframe may be a per-screen file or a route into the clickable prototype (`design/prototype.html#/<route>`, `design-artifacts.md` Step 3); `page-fidelity.js`, `check-page-shell.sh` and a `PAGE-MAP.tsv` row all accept either form and give the same verdict for the same screen.

      Diagnostic only: findings go to the punch-list, fixes are a separate approved pass.
15. **Gate: COVERAGE — business-rule coverage checklist (mandatory, never skip):** `gate-agent` walks the confirmed checklist from the Pre-Module Checklist step — every mandatory/read-only/conditional/validation item — against the built module, item by item. A module with 0 CE errors and a working happy path but an unchecked validation rule is **not done**. Document any gap as an explicit sub-task; don't mark the module done with open items on this list.
16. Mark module done ✅ — only if Gate: UI's per-module review produced no open P1. Flip its
    `build-plan.md` rows to `built`; `module-close.sh` flips its ledger rows (`--mark-built`).
    `architecture/progress-report.html` refreshes after every `exec.sh` and full `gate-check.sh` run. Per PROJECT.md
    `Progress report:` (`brd-to-build-plan.md` Step 10), `ask` offers it once here: `build-plan-status.sh --open`.
17. **Every N=2–3 modules, run `process-coherence-pass.md`** on the cluster just closed — a
    cross-module seam check (does the persona journey actually chain across these modules, not
    just within each). This is not a per-module step and does not gate an individual module, but
    do not defer it to Stage 6: a wiring defect planted in module 2 and never caught survives
    every later per-module review, since each of those only looks at its own module. Leads with
    `mxcli lint` QUAL004 and the graph-analysis tables, not hand-rolled reference queries.

    **Don't rely on memory for the "every N" part.** Run
    `project-bin/coherence-cadence.sh` right after step 16 — it counts proven modules since the
    last cluster/full pass and exits 1 (DUE) once the threshold is reached. When it says DUE, run
    the pass before starting the next module's step 1; when the pass finishes, run
    `coherence-cadence.sh --record` so those modules stop counting toward the next one.

Everything from Gate: SYNTAX onward is the phase gate; the writing steps without it mean the page
may be built and still wrong. **Grant completeness (step 10) and Gate: UI are the two checks mxbuild
is blind to** — a missing grant and a blank-rendering field both pass mxbuild silently. Gate:
COVERAGE closes the gap `process-learnings.md` §C flagged and left open ("who owns the coverage
checklist review?") — `gate-agent` does, in the same pass as Gate: BUILD, not as a separate optional
step.

**Verification is scoped — once per gate, not once per script.** Gate: SYNTAX and Gate: BUILD run
inside every `exec.sh`, and they are the only per-script checks; what else runs per row is the
project's **Pipeline mode** (below). Journeys, the 390 + 1280 LOOK and the polish loop run **once at
module close** (`bin/module-close.sh`, `module-review.md` stage 4), and `bin/gate-check.sh` runs
**once per gate round**, not after every exec.

**Pipeline mode** — PROJECT.md `Pipeline mode:`, asked at intake (Q15); no line = `balanced`.
This table is the single source; `exec.sh`, the pre-push hook and `module-close.sh` read the line.

| | high-speed | balanced (default) | high-quality |
|---|---|---|---|
| Per row, visual | none (exec gate only) | one LOOK at 1280 of the changed page + one run of the journeys that reach it (~1 min) | journeys of reached pages + LOOK at 390 and 1280 |
| A module's first page row | as above | + a LOOK at 390 | as above (390 included) |
| Module close | journeys + polish loop, 75% fidelity AND a written LOOK, max 3 rounds | same, 85%, max 3 rounds | same, 90%, max 5 rounds |
| Pre-push full build | once per module | once per module | every push |
| Unit tests | per module | per module | per row |

`UI polish: <N>% / <R> rounds` in PROJECT.md overrides the polish numbers of any mode. Below
high-quality, a `## Test strategy` row `Every change` that names a unit or journeys scope still runs
that column per row. Why balanced is the default (#686): rows averaged 19 min (up to 41) under
per-row journeys and dual-viewport LOOKs, and per-row LOOKs had 0 unique catches over 42 findings;
of about 10 browser-only defects, about 7 would also be caught by one journey plus a LOOK at module
close, 1 was unsure (a second persona), and 1 was missed by every per-row and module LOOK alike.
The PR #700 mode experiment (run 2, a 5-page app): balanced 3.25 min/row net of module close vs
high-quality 4.65 and high-speed 2.05, 0 missed defects. Only journeys found the functional defects
(a save error, a blocking modal), hence one journey run per page row in balanced; the 390 LOOK at a
module's first page row caught a phone-layout defect at row 8 instead of at close; and in every arm
one polish round went to undoing a regression, hence 3 rounds for high-speed. The toolkit's full
builds (exec gate, pre-push, `module-close.sh`) run in `.mxtk/build/`, never the app's `deployment/`
(#686); only an in-place fallback leaves a `--watch` client needing `mxcli run restart`. What re-runs after a change, by whom, and when the full suite runs (per
PROJECT.md `## Test strategy`; never batch close) is `testing-shape.md` §3; `exec.sh` prints
the run's lane (`ui-only` / `logic`). Repeating a pass the artifacts already prove is the over-testing
toolkit issue #274 measured: UI-only changes re-proven 5–10×.

**Re-shoot from polish round 2** (moved from `module-review.md` stage 4, which keeps the rule):

**Re-shoot only what a polish round changed.** The first LOOK covers every page. Round 2 onward runs
`bin/look-ledger.sh reshoot <Module>`: it lists the pages built after their last seen LOOK (plus every
page when a layout, snippet or `.scss`/`.css` file changed after it) and prints `K of N page(s) to re-shoot`;
the other N-K are SEEN at their last build and are not re-shot. `NOT MEASURED` means no owed row exists:
run the full LOOK. The report keeps its headline `N of N pages reviewed` and gains an addendum (its own
`VALID AT:` and K `PROOF-OF-LOOK:` lines, stage 5): the obligation still closes against N. Failure it
prevents: 7 polish rounds each re-shooting all pages (7.5 min of close shots in speed-night run 3) while
each round touched 1-2 pages.

> **Older ordinals, for anyone arriving from a document that still cites them:** Gate 2 = Gate:
> BUILD, Gate 3 = Gate: COVERAGE, Gate 4 = Gate: UI. There was never a Gate 1 — the pre-exec
> `mxcli check` was the unwritten first gate, which is why the numbering started at 2, and it is
> now Gate: SYNTAX and actually enforced. The ordinals are retired: they ran 2 → 4 → 3 in document
> order for months because a gate was inserted in the middle and nothing renumbered.

### Trivial-change fast path (don't run the full loop on a mechanical script)

The full loop is for a build unit that adds/alters a **rendered or user-facing surface** — a
page, widget, or a microflow a user triggers. A genuinely mechanical script has no such surface and
does not need the UI passes:

| Change | Skip | Still required |
|--------|------|----------------|
| Forward-reference stub, added enum value, rename, constant, a pure domain-attribute add with no page | The happy-path walk and Gate: UI — nothing renders to verify | `learned-mdl-preflight.md` STOP check · **Gate: SYNTAX** and **Gate: BUILD** (never skip either) · grant completeness if it added a grantable element |

**The line:** anything that adds or changes a page, a widget, or a microflow a user can invoke is
**not** trivial — run the full loop. When unsure, treat it as full-discipline. This fast path exists
to stop the review machinery from taxing genuinely invisible changes, not to let UI work skip
verification. The mdl-agent applies the same rule (see its "Trivial-change fast path").

---

## Script Conventions

### Numbering and versioning

- Scripts are numbered sequentially: `01-module-domain.mdl`, `02-stubs.mdl`, `03-microflows.mdl`, ...
- Once a script has been executed against the MPR it is **frozen** — never edit it
- For fixes: write a new numbered script (`create or replace` / `create or modify`)
- The MPR is the source of truth; scripts are the historical audit trail

### Superseding a page (repoint every caller, then retire the old one)

When a new, wireframe-aligned page replaces an earlier one (common when an early build script made a
rough page before the wireframe existed), the replacement is not done until **every caller is
repointed and the old page is retired.** A page is reached from many places — overview-grid row
buttons, other pages' action buttons, microflow `Show page` activities, navigation items. Repointing
only the one you were looking at leaves the rest opening the dead page (a real WMS P1: the Orders
grid's "View" still opened the superseded detail page while the home dashboard's button opened the
new one).

Procedure:
1. Find every caller: `grep` the MDL for the old page name; check `DESCRIBE PAGE` on caller pages and
   `DESCRIBE MICROFLOW` for `Show page` activities; check navigation.
2. Repoint each to the new page.
3. Delete the old page (or, if kept temporarily, mark it dead and confirm nothing references it).
4. The Stage-6 `ba-agent` cross-check flags any page with no callers as a suspected dead page —
   don't ship those.

### Stub architecture

External integrations that aren't built yet get a boolean constant gate:

```
CONST_STUB_<Integration> = true
```

The stub branch contains hardcoded or DTO-bound values that make the UI look complete.
A stub banner with nothing below it is invisible in demos — always render at least one data field beneath it.
Mark each stub with the script number that will replace it: `[STUB: Script 44 will replace this section]`.

### Forward references

`mxcli exec` hard-fails if a referenced page or microflow doesn't exist in the MPR. Pattern:

```
15b-stub-pages.mdl   ← create stub targets (apply first)
15-page-overview.mdl ← the real script with forward references (apply second)
```

Use `SHOW PAGES IN Module` / `SHOW MICROFLOWS IN Module` to confirm a target exists before referencing it.

**Stub pages and the fidelity log.** If a stub page has a wireframe, score it with
`page-fidelity.js --stub` — the row lands in `docs/PAGE-FIDELITY.tsv` marked `stub` and
is exempt from the ≥80% first-build target; the real script's score becomes the first
non-stub row, which is the score of record. The flag must be passed **when the stub is
scored**, in the stub script's round — retro-declaring a page "it was just a stub" after
a bad first-build score does not reclassify the row. And a stub row is a promise: at
module close, any page whose *only* rows are `stub` rows is an unfinished page wearing a
stub label — the same finding as no row at all (`ui-preflight-pages.md` Step 5,
`module-review.md` rubric row 6).

**Mark the stub in the model, not only in the script name.** Give the stub page one text widget
whose caption starts `Stub:` (e.g. `Stub: built in 20-order-inbox.mdl`). `page-fidelity.js`
reads that marker: scored **without** `--stub`, a page carrying it is reported as
`STUB IN MODEL`, logged at 0% and exits 4 — so a stub that was never replaced cannot pass as
the build (field case, 2026-10-02: a stub answer page printed 100% off its one binding). The
real page script drops the caption with the rest of the stub.

---

## CE Error Triage

When a CE error appears, triage in this order — **never add model elements to silence errors without tracing to requirements first**:

1. **Is it CE0066?** → Conditional pass. This is a security hash that only Studio Pro can recompute —
   mxcli GRANT/REVOKE cycling does not clear it. Open the affected module's domain model in Studio Pro,
   click the "Update security" banner, Cmd+S, then re-run the exec.sh mxbuild gate. Do not block
   the build on CE0066 alone if all other errors are 0.
2. **Is the referenced element missing?** → Create the missing stub, don't patch the error around it
3. **Is it a binding mismatch?** → Check whether the *page is wrong* (bound to wrong attribute/entity) rather than the *model being incomplete*. The page may be the bug.
4. **Requirements justification:** Before adding any attribute, entity, or association to resolve a CE error, trace it to the feature doc. If it's not in the spec, the page binding is wrong — fix the page.
5. **Annotate the fix.** Once the CE error is resolved, add an `@annotation` on the fixed activity recording what was tried and why it changed (e.g. "Was trying to retrieve via association — failed CE0056; now passed as parameter instead"). See `learned-microflow-patterns.md`'s annotation rule — this is the one case annotations are always worth adding, even in an otherwise unannotated microflow, because the next reviewer (human or agent) has no other way to see that this shape was already tried and rejected.

**mxcli itself does not write anything back into the model on a CE error or exec failure** — `mxcli check`/`mxcli exec` only report to stdout/JSON/SARIF. Step 5 is a manual/agent discipline, not a CLI feature — there's no `--annotate-on-error` flag to reach for.

---

## Studio Pro Handoff Points

Some operations cannot be done via mxcli. Plan for these explicitly in each module's schedule:

| When | Action | Estimated time |
|------|--------|---------------|
| After any `GRANT` script | Open Studio Pro → click "Update security" banner → Ctrl+S | 2 min |
| Drop attribute with access rules | Delete in Studio Pro (BUG-01 — mxcli corrupts MPR) | 2 min |
| After XPath retrieves written by mxcli | Run binary patch script + reload Studio Pro (BUG-15b) | 3 min |

Cross-module associations: `CREATE ASSOCIATION` via mxcli. No Studio Pro handoff needed (`bin/bug-lookup.sh BUG-02`).

---

## MDL Syntax Quick Reference

### Patterns that tripped projects

```sql
-- EXTENDS goes BEFORE the opening parenthesis
CREATE PERSISTENT ENTITY Module.Entity EXTENDS System.Image (
  Caption: String(200)
);

-- Fully-qualify Module in RETURNS clause
CREATE MICROFLOW Module.GET_Foo ($Param: Module.Entity)
RETURNS Module.Entity AS $Result
BEGIN ...

-- retrieve from association traversal is NOT supported for persistent entities
-- WRONG: retrieve $X from $obj/Assoc
-- RIGHT: RETRIEVE $X FROM Module.Entity WHERE $X/Module.AssocName = $obj

-- Quote identifiers to avoid reserved keyword conflicts (quotes are stripped automatically)
CREATE PERSISTENT ENTITY Module."Customer" (
  "Name": String(200),
  "Create": DateTime
);

-- Action syntax in pages uses colon, not equals
Action: MICROFLOW Module.ACT_Save(Param: $value)

-- SHOW PAGE params use $ prefix
SHOW PAGE Module.PageName ($Param = $value);

-- CASE/WHEN is not supported — use nested IF
IF condition THEN
  ...
ELSE
  IF condition2 THEN ... END IF;
END IF;
```

### Unsupported — use alternatives

| Unsupported | Alternative |
|-------------|-------------|
| `CASE ... WHEN ... END CASE` | Nested `IF ... ELSE ... END IF` |
| `TRY ... CATCH` | `ON ERROR { ... }` blocks |
| `retrieve $X from $obj/Assoc` (persistent entities) | `RETRIEVE $X FROM Module.Entity WHERE $X/Assoc = $obj` |

---

## Iterative Granularity — Choosing Your Iteration Unit

The build loop runs *per module*, but within a module you need to decide the granularity of each MDL script. Tradeoffs:

| Granularity | Pros | Cons |
|------------|------|------|
| One script per domain (entity + assocs + microflows + pages) | Fewer files | Hard to partially recover; large CE error surface |
| One script per layer (domain / microflows / pages) | Cleaner rollback | 3× the scripts |
| One script per page or page cluster | Smallest blast radius | More forward-reference stubs needed |

**Recommended:** Layer granularity (domain → microflows → pages) for most modules. Drop to per-page granularity for complex multi-section pages where partial recovery is likely.

---

## Architecture Decisions to Resolve Before Scripting

These must be answered at the *architecture* phase, not discovered mid-build:

1. **Iteration granularity** — one script per layer or per page cluster?
2. **Cross-module association ownership** — which module's domain model holds the association? (Always Studio Pro, but which session?)
3. **Stub vs. real for each integration** — what's in scope for this sprint vs. stubbed?
4. **Demo user / role mapping** — which Mendix user roles map to source system roles? Needed before any security script.
