# Two microflow shapes `mxcli check` passed and the build rejected (v0.32.0) — one to retest first

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (detection gaps) — item 1 must be retested before it lands
**Field evidence:** one app, one run, mxcli v0.32.0, Mendix 11.12.2, 2026-11: `check --references` passed `maximum $List by changedDate` and exec refused it (CE0226 named); `check` passed a loop body ending in `if … then break; end if;` and the exec.sh mxbuild gate rejected it with CE0079.
**Proposed target:** `skills/learned-detection-gaps.md` → "The register" (two new rows; neither CE0226 nor the break/CE0079 shape is there today); for item 2 also an mxcli `check --references` entry under `bug-logs/pending-github-issues/`.

---

## What changes

1. **An aggregate over a system member — retest before landing.** On v0.32.0,
   `$Last = maximum $Probe by changedDate;` passed `check --references`; exec refused it (`an
   aggregate cannot read the system member changedDate … mxbuild reports CE0226`). Workaround that
   exec and mxbuild accepted: a `reduce` over the list (below).

   This conflicts with mxcli's own test suite: `list_member_refs_1646_test.go:59` (commit
   912645fee) asserts that `check -p` and exec **both** refuse an aggregate by a system member. And
   mxcli 30691e84f (v0.34.0) now refuses `minimum`/`maximum` by a DateTime at `check` (CE0016),
   which covers `maximum … by changedDate` from another side. So the gap may be gone, or may have
   been specific to how this run invoked `check` (with or without `-p`). **Retest on v0.34.0+**
   with `check -p App.mpr --references`; land the row only if `check` still passes it, and
   otherwise keep only the `reduce` workaround as the way to get a latest date.
   Only `maximum … by changedDate` was seen; other aggregates and system members were not tried.
2. **`if … then break; end if;` as the last statement of a loop body.** mxcli writes the decision
   with no false flow. `check` passes it, and the exec.sh mxbuild gate rejects it with CE0079.
   Workaround: put the guard at the start of the loop body, so its false path leads to the next
   activity. Cause (hypothesis, not isolated): when nothing follows the `if` in the body, mxcli
   does not wire the false branch to the loop's end. Seen on v0.32.0; retest on the current mxcli
   before filing.

## Field evidence

App A, mxcli v0.32.0, Mendix 11.12.2, 2026-11:

- `./mxcli check … --references` passed `$Last = maximum $Probe by changedDate;`. `./bin/exec.sh`
  then failed and wrote nothing:
  `maximum $Probe_EntityX by changedDate: an aggregate cannot read the system member changedDate … mxbuild reports CE0226`.
  This form ran clean through exec and mxbuild:

  ```
  $Last = reduce $Probe from $Seed as DateTime using if $currentObject/changedDate > $currentResult then $currentObject/changedDate else $currentResult;
  ```

- A loop body ending in `if $ConsecutiveFailures >= $MaxConsecutiveFailures then break; end if;`
  passed `check`. The exec.sh gate rejected it:
  `CE0079 The 'false' condition value should be configured in properties for an outgoing sequence flow. at … Decision '$ConsecutiveFailures >= $MaxConsecutiveFailures'`.
  With the guard moved to the start of the body, the script built.

## Diff — `skills/learned-detection-gaps.md`, append to the register

Row 1 only if the v0.34.0+ retest still shows the gap.

```diff
 | An object created in a page-triggered microflow and saved only via `commitInSeparateDatabaseTransaction` | … | #565 |
+| An **aggregate over a system member** — `maximum $List by changedDate` (other aggregates and members not tried) | rung 1 (mxcli v0.32.0; retest — mxcli 912645fee / 30691e84f refuse it at `check`) | `mxcli exec`'s own pre-flight: "an aggregate cannot read the system member changedDate … mxbuild reports CE0226", nothing written | `reduce $List from $Seed as DateTime using if $currentObject/changedDate > $currentResult then $currentObject/changedDate else $currentResult` — accepted by exec and mxbuild | field run, Mendix 11.12.2, 2026-11 |
+| `if … then break; end if;` as the **last statement of a loop body** | rungs 1–2 (mxcli v0.32.0) | the exec.sh mxbuild gate: CE0079 "The 'false' condition value should be configured …" on the decision | Put the guard at the start of the loop body so its false path leads to the next activity. Cause not isolated (hypothesis: no false flow is wired when nothing follows the `if`) | field run, Mendix 11.12.2, 2026-11 |
```

## The bad output it prevents

A script that the pre-write check passes and exec or the gate then throws away: one full exec +
mxbuild cycle per occurrence. With the CE0079 case, the agent may also go looking for a fault in
its own decision logic when the decision is correct.
