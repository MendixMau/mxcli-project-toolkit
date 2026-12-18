# `alter microflow … insert after` inserts again on every exec; the idempotence paragraph names only page/navigation inserts, and its navigation example is stale

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one field run (mxcli v0.33.1, 2026-11-23) reported the duplicate insert and the run-once split that fixed it; mxcli's own `write-microflows/reference/pitfalls.md` states the same behaviour.
**Proposed target:** `skills/iterative-build-loop.md` → "Idempotence check — one `mxcli diff`, never a second exec" (:349-350, the sentence listing what is refused on a re-run by design).

---

## Status after review

Was a hypothesis; now a finding. mxcli's bundled skill `write-microflows/reference/pitfalls.md`
says re-running an `alter microflow … insert` inserts again. The toolkit paragraph does not say so.

## What changes

The paragraph (:347-350) names `alter navigation insert` (duplicates a menu item, #667) and
`alter page insert` as not re-runnable, and says nothing about `alter microflow`. Its navigation
example is also stale: mxcli [Unreleased] (ako/mxcli#2312) makes `alter navigation … insert`
re-runnable.

```diff
-35-120 s and cannot see the failure that matters: a #667 `alter navigation insert` that duplicates a
-menu item (5 -> 6 items) passes mxbuild with 0 errors. Stubs, plain `create page` and `alter page insert`
-are refused on a re-run by design: do not run the check on those and do not call a FAIL there a defect.
+35-120 s and cannot see the failure that matters: on mxcli ≤ v0.34.0 a #667 `alter navigation insert`
+that duplicates a menu item (5 -> 6 items) passes mxbuild with 0 errors (re-runnable from
+ako/mxcli#2312). Stubs, plain `create page` and `alter page insert` are refused on a re-run by design:
+do not run the check on those and do not call a FAIL there a defect. `alter microflow … insert after`
+is worse: it is not refused, it inserts again (mxcli `write-microflows/reference/pitfalls.md`; field
+run on v0.33.1). After its first successful exec, move the ALTER block to a `-- rerun: once` script and
+keep the re-runnable script free of it.
```

**To retest on landing:** the exact release that ships ako/mxcli#2312, so the version in the
navigation clause is a real one, not "≤ v0.34.0" as inferred from [Unreleased].

## Field evidence

App A, mxcli v0.33.1, 2026-11-23: the run reports that `alter microflow … insert after $X` and
`alter page … insert into layoutGrid { row … }` added again on every exec. It moved both to a
separate run-once script; the main `create or modify` script's second exec then reported
"changed nothing in the model (0 unit file(s) changed)". The split's result is quoted; the
duplicate insert itself is stated by the run, not quoted (no DESCRIBE showing the call twice) —
the mxcli pitfalls doc is the stronger source.

## The bad output it prevents

A script replayed after a fix round that calls the same sub-microflow twice in a hot flow, with
mxbuild at 0 errors.
