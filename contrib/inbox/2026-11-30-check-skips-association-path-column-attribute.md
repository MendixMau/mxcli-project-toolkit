# `mxcli check` does not validate the attribute at the end of an unquoted association path in a data grid column

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (detection gap) — build-side half unconfirmed
**Field evidence:** one app, one run, mxcli v0.33.1, 2026-11-23: `check` printed "Check passed!" on a column bound to a non-existent attribute over an association, and refused the same mistake on a direct attribute (negative control quoted below).
**Proposed target:** `skills/learned-detection-gaps.md` (one register row, next to the "**Quoted** association-path bindings" row at :37); possibly an mxcli issue via `skills/upstream-feedback.md` once confirmed.

---

## Confirm with mxbuild first

The run executed only `mxcli check`. Before the row names mxbuild as the oracle, run one
`exec.sh` (or native `mx check`) on a scratch copy with the bad column and quote the error
(expected: CE1613 naming the path). Also try `check --references`, which this run did not.

## What changes

The register's :37 row covers only the **quoted** path (`attribute: "Assoc/Attr"`). This is the
**unquoted** form, the one the toolkit tells agents to write: `check` does not verify that the
attribute at the end of the path exists, while a direct attribute is checked. So a clean `check`
on a grid that binds over an association does not prove its column attributes exist.

```diff
+| An **unquoted** association path in a DataGrid column, `Attribute: Assoc_A_B/Attr`, whose `Attr` does not exist on the target entity — mxcli v0.33.1 | rung 1: `check --deprecations=error --v1=error` prints "Check passed!" (a misspelt **direct** attribute in the same script is refused, `… is not an attribute of … CE1613`) | expected: the mxbuild gate (exec.sh); to be confirmed | Before relying on a clean `check` for a grid that binds over an association, `DESCRIBE ENTITY` the target and confirm each path's last attribute exists. Then let the mxbuild gate pass before calling it done | field run, 2026-11-23 |
```

## Field evidence

App A, mxcli v0.33.1, 2026-11-23, one run:

- In an `alter page … replace grid3 with { datagrid … }`, a column
  `Attribute: EntityX_EntityY/CategoryY` passed
  `./mxcli check <file> -p App.mpr --deprecations=error --v1=error` with `Check passed!`.
  `CategoryY` does not exist on the target entity on the default branch (it existed only on an
  unmerged branch).
- Negative control, same script: changing a direct column attribute to `NoSuchDirectAttr` made
  `check` report
  `datagrid dgItems column Data1: NoSuchDirectAttr is not an attribute of ModuleA.EntityX … CE1613`.
- **Not shown:** that the mxbuild gate rejects the association-path case.

## The bad output it prevents

A grid column bound to an attribute that does not exist on the associated entity, reported
"Check passed!". The agent trusts that, and the error turns up only at the build gate — or, in a
plan-only run, never.
