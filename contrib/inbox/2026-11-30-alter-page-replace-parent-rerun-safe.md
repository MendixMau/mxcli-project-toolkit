# Restamp the BUG-08 notes in `learned-page-patterns.md`: `replace` with reused names is fixed from v0.32.0-374, but the skill still says "never re-run safe"

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (stale skill text)
**Field evidence:** two apps on mxcli v0.33.1, 2026-11-24 and 2026-11-25: a parent-container `replace` re-graded clean by `mxcli diff`, while a plain `insert after` refused on re-run; output quoted below.
**Proposed target:** `skills/learned-page-patterns.md` :218 (the BUG-08 bullet in "ALTER PAGE — Known Constraints"), and the two other BUG-08 notes at :164 and :277.

---

## Scope after review

Skill half only. `bug-logs/mxcli-bugs.md` BUG-08 already carries "Fixed in v0.32.0-374 (retest
2026-11-20)": REPLACE with the same name and with a reused child name re-run cleanly. The skill
was not updated: :218 still says "a REPLACE hook is never re-run safe" with no version, and :164 /
:277 still tell agents the replacement "must use a different name".

## What changes

```diff
-- **REPLACE with same widget name (BUG-08):** fails with "duplicate widget name". On v0.24.0 the same happens for any reused **child** name (the natural case: the same grid with one column added), so a REPLACE hook is never re-run safe. Use `drop widget X;` then `insert into <parent> { … }` (or `insert after <sibling>`); that shape ran twice clean on a probe and on the real model.
+- **REPLACE with same widget name (BUG-08) — fixed in v0.32.0-374.** From that version `replace X with { … X … }` and a `replace <parent>` whose new content reuses its children's names both apply and re-run clean (`bug-logs/mxcli-bugs.md` BUG-08; field run on v0.33.1: after the first exec, `mxcli diff` reported `0 new, 0 modified, 0 removed — exec would write nothing`). So on a current mxcli, `replace <parentContainer> with { <parent with all its children plus the new widget> }` is a re-runnable way to add a widget, where a plain `alter page … { insert after w { … } }` is not (`duplicate widget name 'newBtn'` on re-run). Prove either shape with `bin/idempotence-check.sh <script>`, not a second exec. **Below v0.32.0-374** (seen on v0.24.0) any reused name, child names included, fails with "duplicate widget name": there use `drop widget X;` then `insert into <parent> { … }` (or `insert after <sibling>`).
```

At :164 and :277 ("due to BUG-08 … must use a **different name**"): prefix with "below
v0.32.0-374," or point at the bullet above.

## Field evidence

App A, mxcli v0.33.1, 2026-11-24, one overview page:

- After `alter page M.P { insert after w { actionbutton newBtn (…) } };` had been applied once,
  `./mxcli diff <script> -p App.mpr` printed:
  `Refused: exec would stop at this error, having written nothing: failed to insert: duplicate
  widget name 'newBtn': a widget with this name already exists on the page`.
- The same change rewritten as `replace <parentContainer> with { <parent with all its children
  plus the new widget> }`, applied, then diffed: `0 new, 0 modified, 0 removed — exec would write
  nothing`.

App B, mxcli v0.33.1, 2026-11-25:

- A second exec of `alter page ... insert after X { textbox t ... }` failed `duplicate widget name`.
- The run kept "exec twice, second writes nothing" true by running the insert once from a
  run-once script and putting `replace t with { ... }` (the widget's own name) in the kept
  script. The run reports the result, not the diff output.

## The bad output it prevents

An agent on a current mxcli rewriting a simple container `replace` into a `drop` + `insert` pair
(more statements, the widget's position re-derived) because the skill says REPLACE is never
re-run safe — or, the other way, trusting the new wording on v0.24.0, where it fails.
