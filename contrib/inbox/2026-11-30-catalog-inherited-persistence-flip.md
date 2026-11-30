# The catalog reported an inherited non-persistent entity as persistent on v0.33.1, and lint totals drifted between runs

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (suspected regression) + learning
**Field evidence:** one app, one run, mxcli v0.33.1, 2026-11-23: `CATALOG.ENTITIES` said `PERSISTENT` where `DESCRIBE ENTITY` said `non-persistent`, and the same model gave 2098 then 2100 lint warnings.
**Proposed target:** mxcli (a `bug-logs/pending-github-issues/` entry once reproduced); `skills/lint-that-actually-runs.md` §4 "Ratchet, don't threshold" (one paragraph).

---

## Reproduce first

mxcli already fixed inherited persistence in the catalog (mendixlabs/mxcli#1600). A sighting on
v0.33.1 is therefore a **regression or a residual case** that #1600 did not cover, not a known open
bug. Reproduce on a probe before filing: a non-persistent parent in another module, a
specialization of it in a second module, two catalog builds (`REFRESH CATALOG FULL` between them),
and compare `CATALOG.ENTITIES.EntityType` with `DESCRIBE ENTITY` each time.

**Hypothesis (unverified):** the catalog resolves inherited persistence depending on processing
order (parent module read after the child) or on catalog state left from an earlier build.

## What changes

1. **mxcli (suspected defect).** `CATALOG.ENTITIES.EntityType` for an entity whose generalization
   is non-persistent should be `NON_PERSISTENT`, every run. Seen: `PERSISTENT`, so lint raises
   ARCH003 and SEC001 on it, and the warning total moves between runs on the same model.
2. **Toolkit, independent of the fix.** §4 has no "diff the lines, not the totals" rule. Add:

   ```diff
   +**A lint rise is not new until the lines differ.** Diff the warning lines, not the totals,
   +against the baseline. For each entity that is new in the warnings, check `DESCRIBE ENTITY`:
   +on mxcli v0.33.1 the catalog reported an inherited non-persistent entity as `PERSISTENT`
   +(ARCH003 + SEC001), and the same model gave 2098 warnings in one run and 2100 in the next.
   ```

   The rule holds whether or not the catalog case reproduces: a total can move for reasons that
   are not the change under review.

## Field evidence

App A, mxcli v0.33.1, 2026-11-23 (one run):

- `CATALOG.ENTITIES` reported `ModuleA.ValidationErrorX` (generalization
  `ModuleB.ValidationError`, non-persistent) as `EntityType PERSISTENT`; lint added ARCH003 and
  SEC001 for it. `DESCRIBE ENTITY` showed `non-persistent`.
- The unit was byte-identical to the base branch (sha1).
- The same model gave 2098 warnings in one run and 2100 in the next, also after
  `REFRESH CATALOG FULL`.

## The bad output it prevents

A reviewer or agent who reads a lint total that rose by two as a regression in an unchanged
entity, and "fixes" it by adding a business key or access rules to a non-persistent entity.
