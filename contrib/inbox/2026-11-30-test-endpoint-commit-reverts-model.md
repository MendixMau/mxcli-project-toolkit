# A commit while `run --test-endpoint` serves can revert the model in HEAD — check `git show --stat`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (cause is a hypothesis)
**Field evidence:** one app, mxcli v0.33.1, 2026-11-23: `git add <one doc> && git commit` also committed the `.mpr` and three `mprcontents/` units at their base-commit blobs, reverting the change in HEAD; seen in `git show --stat HEAD`.
**Proposed target:** `skills/e2e-harness-base.md` → "`--test-endpoint` writes into the working model for as long as the app runs" (:82-93, after the existing "no exec, no commit" rule).

---

## What changes

The skill already says: no exec, no commit and no model restore until the clean stop. It does
not say what a commit in that window can do, or how to see it afterwards. Proposed addition:

```diff
 restart". After the stop, `git status` on the model must be empty. (Field case: the same build,
 v0.24.0, 2026-09-26: 11 model paths with the endpoint up, back to 2 after the stop.)
+A commit in that window can take model files you never staged: on mxcli v0.33.1 a
+`git add <one doc> && git commit` committed the `.mpr` and three `mprcontents/` units at their
+base-commit blobs, reverting the change in HEAD while the working tree still held it. If a commit
+happened while the app ran, run `git show --stat HEAD`: any `.mpr` or `.mxunit` you did not mean
+to commit is a revert — restore those paths from the previous commit in a new commit, then
+`git diff <last verified commit> HEAD -- <app>.mpr mprcontents` must be empty.
```

**Hypothesis, not isolated:** why the index held base-commit blobs. The run saw it after a
`run stop` ("test endpoint removed; project restored") and a fresh start; whether the restore or
the injection writes the index was not isolated. Keep that out of the rule until probed.

## Field evidence

App A, mxcli v0.33.1, 2026-11-23:

- After `run stop` and a fresh start, `git add docs/progress/findings.md && git commit` also
  committed `App.mpr` and three `mprcontents/` units; their blob hashes equalled the base
  commit's.
- Detected from `git show --stat HEAD` listing `.mxunit` files. Repaired with a new commit (units
  restored from the previous commit; the `.mpr` via `git update-index --cacheinfo` so the running
  app's copy stayed untouched); then `git diff <verified-commit> HEAD -- App.mpr mprcontents` =
  0 lines.
- Afterwards, committing with explicit paths (`git commit -- <paths>`) and checking
  `git show --stat HEAD` kept model files out.

Related, already in the toolkit and not repeated: `--test-endpoint` makes the tree dirty and
exec.sh then refuses ("Uncommitted model changes"); finish model changes before starting it, or
stop it cleanly first (`e2e-harness-base.md`, `testing-shape.md`).

## The bad output it prevents

A pushed HEAD that silently undoes the story's model change while every local check, run against
the working tree, stays green.
