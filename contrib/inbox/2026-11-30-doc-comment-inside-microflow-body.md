# A `/** … */` line inside a microflow body fails `mxcli check`; use `--` or `@annotation`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, mxcli v0.32.0, 2026-11-19, two drafts with quoted `check` output; reported again (no output kept) on a later run that otherwise names mxcli v0.33.1, 2026-11-23.
**Proposed target:** `skills/learned-microflow-patterns.md` :211-218 ("the three 'comment' forms" table and its Rule paragraph; one paragraph below them). Possibly a line in mxcli's own docs.

---

## What changes

The table says where each comment form lands; it does not say that `/** … */` is only accepted
above the signature. On mxcli v0.32.0 a `/** text */` line placed between statements inside
`begin … end` is a parse error, and every later statement reports unrelated errors. A `-- text`
line in the same place parses.

```diff
 **Rule:** For anything a reviewer should see *on the canvas*, use `@annotation`. Use `/** */`
 for the formal spec-facing summary (params/returns) that belongs in the Documentation field,
 and `--` only for notes to whoever reads the `.mdl`. Writing `/**` or `--` and expecting a
 canvas note is the usual cause of "we're not seeing annotations." After exec, verify with
 `describe microflow Module.Name` — `@`-annotations appear in its output; if they're missing
 there, they weren't written as `@annotation`.
+
+**`/** */` goes above the signature only.** v0.32.0: a `/** … */` line between statements in the
+body fails `mxcli check` with `missing END at '/** … */'` or `mismatched input '/** … */' expecting
+END`, and every statement after it then reports errors that look unrelated (`no viable alternative
+at input …`, "statement has no terminating `;`"). Write in-body notes as `--` (or `@annotation`
+before the statement, for a canvas note), and when a check cascades, fix the first error before
+the rest.
```

**Not established:** *why* it is refused. Hypothesis: a doc comment is accepted only where it can
attach to an element; whether one before the first body statement parses was not tried. Keep that
out of the rule until probed. **To retest:** a one-line probe on the current mxcli, so the rule can
carry "v0.32.0–v0.33.1" (or the version it was fixed in).

mxcli's own `CLAUDE.md` says "a `/** */` comment before a statement sets that element's
documentation"; on v0.32.0 that held only for top-level statements. Worth a line upstream too.

## Field evidence

App A, mxcli v0.32.0, 2026-11-19, check output only (no exec):

- Draft of `ModuleA.ACT_MergeRecords` with a `/** Read before anything is re-pointed: … */` line
  inside the body (after an `if … end if;`) → `./mxcli check`:
  `line 31:2 missing END at '/** Read before anything is re-pointed: … */'`, followed by
  `no viable alternative at input ''Database''` and "statement has no terminating `;`" on later
  statements.
- Same line rewritten as `-- …` → all of those errors gone.
- Second draft in the same task, a `/** The target's non-expired level … */` line before a
  statement inside `begin … end` of `create microflow` → `./mxcli check`:
  `line 35:4 mismatched input '/** The target's non-expired level … */' expecting END`, then
  cascading `no viable alternative` errors. Rewritten as `@annotation(text: '…')` on that
  activity → check passed (check run before and after the change).

App A, 2026-11-23 (the run's other items name mxcli v0.33.1): the run reports again that `/** */`
is not allowed inside a microflow body and `@annotation 'text'` is; no check output was kept.

## The bad output it prevents

A check run full of unrelated-looking errors, chased statement by statement, when one comment
line is the cause.
