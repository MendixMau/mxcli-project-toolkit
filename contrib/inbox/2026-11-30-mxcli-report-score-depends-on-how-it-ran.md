# `mxcli report` scores from different checkouts are not comparable

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (measurement is a fact; its cause is a hypothesis)
**Field evidence:** one app, 2026-11, the same model scored 31/100 in a fresh `git worktree` of the pre-build commit and 10/100 in the main checkout.
**Proposed target:** `skills/lint-that-actually-runs.md` (:168, the metrics-ledger paragraph) and `skills/mendix-best-practices-index.md` (:50, "A quality score").

---

## What changes

Say that a `mxcli report` score can be compared only with a score made the same way. Compare
per-module rows, not the overall score. Record how the report ran (checkout, catalog mode) beside
the score, so a trend never mixes the two. Neither target says anything about comparability
today.

```diff
 reads it back: applied-vs-failed counts, median elapsed first half → second half, lint total
 and report score first → last. Lint counts say whether a rule fires; this says whether the app
 got better and the sessions faster while it did.
+A report score is comparable only with one made the same way: the same model scored 31/100 in a
+fresh `git worktree` and 10/100 in the main checkout (Architecture warnings 0 vs 559), probably
+because the catalogs differed (unconfirmed). Compare per-module rows from runs made the same way,
+never a worktree score with a main-checkout one.
```

## Field evidence

App A, 2026-11. Same model, two checkouts:

| Where | Overall | Architecture warnings | Quality info |
|---|---|---|---|
| fresh `git worktree` of the pre-build commit | 31/100 | 0 | 48 |
| main checkout | 10/100 | 559 | 2228 |

The change being built cannot explain differences this large. Copying `.mxcli/` into the worktree
left it at 31.

**Hypothesis (not tested):** the difference comes from what the catalog holds (fast vs
full/source mode), not from the model. To settle it, run `refresh catalog full source` in both
checkouts and report again.

## The bad output it prevents

A before/after quality claim ("the change raised the score from 10 to 31") that measures the
checkout, not the change.
