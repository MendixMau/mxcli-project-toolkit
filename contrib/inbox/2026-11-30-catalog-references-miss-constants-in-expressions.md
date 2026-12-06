# `CATALOG.STRINGS` misses string literals in microflow expressions and attribute defaults; `CATALOG.REFS` misses image references

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (catalog gap) + learning
**Field evidence:** one app, mxcli v0.32.0, 2026-11-16 to 2026-11-18: catalog queries returned 0 rows where a grep over the `.mxunit` files found 13 literals and 113 units.
**Proposed target:** `skills/query-the-model.md` (the "what to search with" table, beside the constants row at :31); mxcli's catalog (a `bug-logs/pending-github-issues/` entry once retested).

---

## Scope after review

- **Dropped, already covered:** the constant half (`SHOW REFERENCES TO <constant>` answering "no
  references found"). It is in `skills/query-the-model.md:31` and
  `bug-logs/pending-github-issues/show-references-misses-constants-in-expressions.md`.
- **Moved:** the `SHOW IMPACT OF <enumeration>` / `case`-split gap is in the companion inbox note
  `2026-11-30-adding-enumeration-value-splits-and-visibility.md`.
- **Kept here:** string literals and image references, the same family (an empty catalog answer
  about expression contents is not proof of no use) but not yet in the toolkit.

## What changes

1. **mxcli (defect, retest on the current binary first).**
   - `CATALOG.STRINGS` does not index string literals inside a microflow `change` expression, nor
     an entity attribute's default value.
   - `CATALOG.REFS` has no rows for image references (`Module.Images.<name>`) although units use them.
2. **Toolkit.** Two rows for the `query-the-model.md` table, next to the constants row:

   ```diff
   +| Where a **string literal** is used (CSS class names, status strings) | a whole-word grep over the `.mxunit` files, or `refresh catalog source` + `mxcli search -p App.mpr "<literal>" --format names` | `CATALOG.STRINGS WHERE StringValue LIKE …`: misses literals in microflow `change` expressions and attribute defaults (v0.32.0) |
   +| Where an **image** is used | `grep -rlaF "<Module>.Images." mprcontents` | `CATALOG.REFS WHERE TargetName LIKE '<Module>.Images%'`: 0 rows while units use them (v0.32.0) |
   ```

   Whether `mxcli search` (source index) finds both cases was not tried on this run; the grep did.
   Confirm on landing and keep only the commands that were run.

## Field evidence

App A, mxcli v0.32.0, 2026-11-16…18:

- `CATALOG.STRINGS WHERE StringValue LIKE '%ui-tag-%'` found none of the 13 `ui-tag--*` literals in
  a microflow `change` expression, and not an entity attribute default (`'ui-tag--grey'`). A
  whole-word grep over the `.mxunit` files found all of them.
- `CATALOG.REFS WHERE TargetName LIKE 'ModuleD.Images%'` → 0 rows, while
  `grep -rlaF "ModuleD.Images." mprcontents` listed 113 units.

## The bad output it prevents

A design-system upgrade or rename planned from the catalog that reports "unused" for CSS class
literals and images still in use, so the change silently breaks styling on pages nobody listed.
