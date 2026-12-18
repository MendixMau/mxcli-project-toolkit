# Check a script set together, in order — a single-file check hides refusals

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (+ a possible mxcli issue for a person to decide)
**Field evidence:** three plan-phase runs on three apps, mxcli v0.32.0, 2026-11-19 and 2026-11-20: a later script checked alone printed `Check passed!` with `Note: 1 flow change(s) not predicted`, and the same two files checked in one call printed the `exec would refuse` error quoted below.
**Proposed target:** `skills/mdl-deltas-card.md` (the "Every script:" line, :5); the same wording in `skills/iterative-build-loop.md` Gate: SYNTAX (step 6, :515) if a reviewer wants both surfaces aligned.

---

## What changes

The card tells an agent to run `mxcli check <script> -p <app>.mpr --references` per script. When
a later script depends on something an earlier, not-yet-exec'd script creates, the single-file
check cannot predict the later script's flow changes and still prints `Check passed!`. Checking
all scripts in one call applies each file to a scratch copy in order, and then reports the
refusal `exec` would give.

```diff
-**Every script:** `mxcli check <script> -p <app>.mpr --references`, read every error and warning, exec (`./bin/exec.sh` in a wired project), then real `mx check` — `exec` writes some scripts `check` flags, and most rows below pass `check`. An identifier fails quoted or unquoted → try the other form.
+**Every script:** `mxcli check <script> -p <app>.mpr --references`, read every error and warning, exec (`./bin/exec.sh` in a wired project), then real `mx check` — `exec` writes some scripts `check` flags, and most rows below pass `check`. An identifier fails quoted or unquoted → try the other form.
+**A set of scripts not yet exec'd:** check them in one call, in exec order — `mxcli check 01-domain.mdl 02-microflows.mdl -p <app>.mpr --references`. Checked alone, a script that uses what an earlier one creates prints `Check passed!` with `Note: N flow change(s) not predicted`; that note means the flow was not checked. A pass with that note is not a pass (v0.32.0).
```

## Field evidence

App A, mxcli v0.32.0 (the app's Mendix version was not recorded). Script 1 creates enumeration
`ModuleA.FilterScope`; script 2 changes microflow `ModuleA.GetOrCreateView`, which uses it. The
agent ran both forms on the same files.

- `mxcli check 02-microflows.mdl -p App.mpr` →
  `Check passed!` and `Note: 1 flow change(s) not predicted — … enumeration 'ModuleA.FilterScope' not found`
- `mxcli check 01-domain.mdl 02-microflows.mdl -p App.mpr` →
  `✗ exec would refuse this statement: create or modify microflow ModuleA.GetOrCreateView: … a return is added where the stored flow does not end a path [MDL-V1-REBUILD]`

Two more plan-only runs on mxcli v0.32.0:

- App B, 2026-11-19:
  `./mxcli check 01.mdl 02.mdl 03.mdl test.test.mdl -p App.mpr --references` resolved the later
  files' `ALTER MICROFLOW` targets and calls to microflows 01/02 create, and printed "Checking …
  against a scratch copy of the project holding what the 2 file(s) before it write". Not shown:
  a byte comparison proving the `.mpr` unchanged — "project not touched" rests on that line.
- App C, 2026-11-20: each draft script checked alone reported "entity not found" for objects an
  earlier script creates; the scripts concatenated into one file under a single `mdl 1;` header
  gave `✓ All references valid`. The multi-file call was not tried there, so name concatenation
  only as the alternative.

The fix for the refusal itself — `drop microflow X;` then `create or modify microflow X` in the
same script — is already STOP #28 in `skills/learned-mdl-preflight.md`; this proposal is only about
the check that would have found it.

## For mxcli (a person decides whether to file)

Arguably `check` should not print `Check passed!` when it could not predict a flow change. Not
probed beyond this one case; file only after a minimal repro (`skills/bug-submission-checklist.md`).
