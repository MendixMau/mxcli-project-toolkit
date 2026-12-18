# A microflow re-typed in one script is still read with its stored return type at `check` — rename it instead

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (mxcli) + learning
**Field evidence:** one app, Mendix 11.12.2, mxcli v0.33.1, 2026-11-25: after `drop` + `create` changing a microflow's return type Integer → DateTime in one script, `mxcli check` failed E009 on a caller with the old type; renaming the rebuilt microflow cleared it.
**Proposed target:** `skills/mdl-deltas-card.md` row 33 (:18) and `skills/learned-mdl-preflight.md` STOP #33 (:51); an mxcli entry in `bug-logs/mxcli-bugs.md` (via `bin/file-bugs.sh`).

---

Narrowed 2026-11-30. The field report had a second item — a data grid on a re-typed microflow
data source keeping the old entity's column bindings (CE1613 at mxbuild). mxcli 5fed0e65d
(2026-11-30, on main, not yet in a release) fixes that, so it is dropped here; mention it in
row 33 only as "before the release after v0.34.0" if at all. What is left:

## What changes

Row 33's "one script" is not enough when the return type changes: in the same script,
`mxcli check` types a call's result from the **stored** callee. After
`drop microflow M.ProcessData; create microflow M.ProcessData (…) returns DateTime …`, a later
`$Next = call microflow M.ProcessData(…)` in the same script, with `$Next` passed on as a
DateTime argument, fails check with the old (Integer) return type:
`E009 Parameter $Cursor … is a DateTime, but the argument passed to it is an Integer`.

Workaround that worked: create the re-typed microflow under a **new name**, point the callers at
it, and drop the old one in the same script.

## Field evidence

App A, Mendix 11.12.2, mxcli v0.33.1, 2026-11-25, `mxcli check` on the script. Renaming the rebuilt
microflow cleared E009. Not yet reduced to a minimal repro on a scratch app;
`skills/bug-submission-checklist.md` applies before filing.

## Diff — `skills/mdl-deltas-card.md`, row 33

```diff
-| 33 | Change a flow's return type | One script: the change and every caller (`show callers of M.Flow`) | CE0112 at a Studio Pro-authored caller | microflow |
+| 33 | Change a flow's return type | One script: the change and every caller (`show callers of M.Flow`). Re-typing in place (drop + create, or create or modify) is still read with the stored type by `check` in that script: create the flow under a new name, re-point callers, drop the old one | CE0112 at a Studio Pro-authored caller; E009 at `check` on a caller (v0.33.1) | microflow |
```

## Diff — `skills/learned-mdl-preflight.md`, STOP #33 evidence cell

```diff
-| v0.27.0, none→Boolean via `create or modify`: `mx check` CE0112 at a Studio Pro-authored caller after script 1 (mxcli-written: none); `check`/`exec` silent. Workflows: `learned-workflow-patterns.md` §16 |
+| v0.27.0, none→Boolean via `create or modify`: `mx check` CE0112 at a Studio Pro-authored caller after script 1 (mxcli-written: none); `check`/`exec` silent. v0.33.1, Integer→DateTime via drop + create in ONE script: `check` E009 on the caller (stored type). Fix that worked: a new name. Workflows: `learned-workflow-patterns.md` §16 |
```

## The bad output it prevents

A script that follows row 33 to the letter and still fails check with a type error the script
does not contain — and an agent that "fixes" the caller instead of the stale signature.
