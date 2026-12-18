# Flows declared in one script resolve each other — drop, recreate and rewire in that one script

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (corrects stale skill text); part 3 is check-only evidence
**Field evidence:** one app, 2026-11, mxcli v0.31.0 (check) and v0.32.0 on Mendix 11.12.2 (exec.sh mxbuild gate + `mxcli test --local`): a worker → QueueSendJob → worker cycle in one script built clean; a drop and its callers' rewiring split over two scripts failed the gate with CE1613.
**Proposed target:** `skills/iterative-build-loop.md` → "Forward references" (:767, stub-first); `skills/rehost-app.md` hand-off table (:137, "stay deferred"); `skills/learned-microflow-patterns.md` (a new gotcha).

---

## What changes

1. **Mutual calls need no stub when both flows are in one script.** Plain `mxcli exec` resolves
   calls against every flow the script declares (mxcli's bundled
   `.ai-context/skills/resolve-forward-references/SKILL.md`, mendixlabs/mxcli#1405). A queued
   worker that queues its own next batch (worker → QueueSendJob → worker, `in queue`) built
   clean. The toolkit's "stub first, apply separately" rule (`iterative-build-loop.md:767`) and
   rehost-app's "mutual recursion stays deferred" (`rehost-app.md:137`) are stale for microflows
   declared in the same script.
2. **Dropping a microflow and re-pointing its caller is ONE script.** With the drop in one
   exec.sh script and the caller's rebuild in the next, the first script fails the mxbuild gate
   (CE1613 "parameter … no longer exists") and the gate restores the model. With both in the same
   script, it builds.
3. **Reshaping an existing microflow: `drop` + `create`, not `create or modify` (check-only
   evidence).** `create or modify microflow` that removes a stored Return is refused:
   `this change cannot be spliced into the stored flow … [MDL-V1-REBUILD]`. Write
   `drop microflow X;` and then `create microflow X …` in the same script. Restate its
   `grant execute`: the dropped flow's grants carry over to the create only within the same
   script or session. Put the doc comment after the drop, or MDL089 warns. Seen at `check`; the
   drop + create was not yet run through exec in this form. When the reshape changes the return
   type, drop + create is not enough — see the sibling inbox item
   `2026-11-30-same-script-retype-reads-stored-signature.md`. `learned-microflow-patterns.md` has
   no drop + create gotcha today.

**Retest before landing part 1:** `iterative-build-loop.md:289` says exec refuses MDL-ORDER01 ("a
statement referencing a document a *later* statement creates"). The field case passed, so
ORDER01 seems not to cover calls between microflows in one script on v0.32.0. Retest on the
current mxcli before rewriting the rule.

## Field evidence

App A, 2026-11:

- Run 1 (mxcli v0.31.0): `./mxcli check script.mdl -p App.mpr --references` on a
  `create or modify microflow` that removed a stored Return:
  `exec would refuse this statement: … this change cannot be spliced into the stored flow: the Return at (730, 265) is taken out … [MDL-V1-REBUILD]`.
  `check --references` passed the worker → QueueSendJob → worker cycle.
- Run 2 (mxcli v0.32.0, Mendix 11.12.2): `drop microflow X` in one exec.sh script and the
  caller's rewiring in the next → gate CE1613 "parameter … no longer exists", model
  auto-restored. Drop + caller rebuild in one script → built. The same script's queued
  worker → QueueSendJob → worker cycle built clean on mxbuild, and a `mxcli test --local` run
  proved the chain on a real runtime.

## Diff — `skills/iterative-build-loop.md`, "Forward references"

```diff
 ### Forward references
 
-`mxcli exec` hard-fails if a referenced page or microflow doesn't exist in the MPR. Pattern:
+`mxcli exec` hard-fails if a referenced page or microflow exists neither in the MPR nor in the
+same script. Microflows declared in one script resolve each other, mutual calls included
+(mxcli v0.32.0, mendixlabs/mxcli#1405): write both flows in one script, no stub. Dropping a
+microflow and rewiring its callers also go in ONE script — split, the drop fails the gate with
+CE1613 and the model is restored. For a target in another script, the stub pattern still holds:
```

## Diff — `skills/rehost-app.md`, hand-off table

```diff
-| Mutual recursion | exec refuses forward references, so both flows and their callers stay deferred |
+| Mutual recursion | emit both flows (and their callers) in one script: exec resolves calls among the flows a script declares (mxcli v0.32.0) |
```

## Diff — `skills/learned-microflow-patterns.md`, new gotcha

```diff
+- **Reshaping a stored microflow** (removing a Return, changing its end structure):
+  `create or modify` is refused with MDL-V1-REBUILD ("cannot be spliced into the stored flow").
+  Write `drop microflow X;` then `create microflow X …` in the same script, restate its
+  `grant execute`, and put the doc comment after the drop (MDL089). Seen at `check`, mxcli v0.31.0.
```

## The bad output it prevents

A stub script nobody needed, a cycle left "deferred" that could have been built, and a
drop-then-rewire split across two scripts that the gate throws away.
