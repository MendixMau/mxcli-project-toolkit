# Six microflow MDL spellings `mxcli check` rejects (v0.32.0), and the forms it accepts

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, two plan-phase runs, mxcli v0.32.0, 2026-11-19: each rejected form and its fix were run through `./mxcli check <file> -p App.mpr --references` (check only, no exec), with the refusals quoted below.
**Proposed target:** `skills/learned-microflow-patterns.md` → "Additional MDL Syntax Rules" (:262, after the "Microflow header" bullet at :264). None of the six rules is in `skills/` today.

---

## What changes

Already in the toolkit, not repeated here: `SHOW MESSAGE WARNING 'text';` does not parse
(`skills/learned-popup-feedback-pattern.md` :45, level before the text), and
`DECLARE $L List of … = empty;` (MDL040, `skills/learned-workflow-patterns.md`). Related inbox item:
`2026-11-30-doc-comment-inside-microflow-body.md` (a `/** */` line *inside* a body; the third rule
below is a `/** */` *before* `alter microflow`).

```diff
 ## Additional MDL Syntax Rules
 
 - **Microflow header:** `create microflow M.N ()` keeps its `()` even when empty, then `returns`, then `folder '…'` (not `in`). v0.32.0-374 says so at `check`; older binaries point their errors at `returns`/`List of`.
+- **`filter $L by …` takes one `Member = value`** (v0.32.0): `filter $L by A = $x or A = $y;` is refused at `check`. Write two filters, or `where <expression>`.
+- **No arithmetic over list aggregates in one statement** (v0.32.0): `$N = count $A + count $B;` is a syntax error. Count each list into its own variable, then `declare $N Integer = $A1 + $B1;`.
+- **`/** … */` before `alter microflow` is dropped** (v0.32.0, warning MDL089): an `alter` cannot store documentation. Write the note as `--`.
+- **`show message` with placeholders** (v0.32.0, `check` only): `show message 'Added {1}' type Information with ({1} = toString($N));` is accepted, as is `show message 'text' type Warning;`.
+- **XPath "association is set": the path form, not `!= empty`** (v0.32.0, `check` only): `retrieve … where [Module.Assoc != empty]` is refused as MDL047 (CE0161 in advance). Write `[Module.Assoc/Module.TargetEntity]`.
+- **Edited DESCRIBE output of a flow with a shared annotation: use `alter microflow`** (v0.32.0, `check` only): re-running the edited dump as `create or modify` is refused with `[MDL-V1-REBUILD]` ("this change cannot be spliced into the stored flow: the ListOperation dropped at (x, y) carries an annotation shared with another activity"). The same edit as `alter microflow M.F { insert after $X …; drop loop $i in $L; replace $Var with begin … end; }` passes. When `describe` shows one annotation on several activities, plan the change as ALTER from the start.
```

## Field evidence

App A, first run, mxcli v0.32.0, 2026-11-19. Each rejected form (rules 1–4) was run through
`./mxcli check <file> -p App.mpr --references`, and the fixed version of each passed the same
command. This was a plan-phase run: `check` only, no exec, so whether the accepted forms build at
0 errors under mxbuild is not established. Keep the scope at "`check` accepts" until an exec
confirms it.

App A, second run, mxcli v0.32.0, 2026-11-19, also `check` only:

- `[ModuleA.EntityX_EntityY != empty]` in a retrieve: MDL047; the path form passed.
- `ModuleB.DS_GetItems`, its DESCRIBE output edited (the list a `filter` reads changed, a loop
  removed) and re-run as `create or modify`: refused, verbatim
  `this change cannot be spliced into the stored flow: the ListOperation dropped at (1524, 173)
  carries an annotation shared with another activity (id: n4) … [MDL-V1-REBUILD]`. The same edit
  as `alter microflow` passed `check` against the same model. Not executed, so whether the ALTER
  keeps the shared annotation intact after exec is not established.

**To retest:** these are v0.32.0 observations; run each against the current mxcli before landing.

## The bad output it prevents

A draft microflow that fails `check` on spellings that read like natural MDL (an `or` inside a
filter, `count + count`, `Assoc != empty`), a doc comment that silently disappears from an
`alter` script, and a full restatement of a large flow drafted before `check` shows it cannot be
spliced back.
