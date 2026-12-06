# Editing an existing page that mxcli cannot re-author: ALTER, column filters, `--patch` for tab pages

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (stale skill text) + bug (two mxcli defects, one a hypothesis)
**Field evidence:** one app, one run, 2026-11-17, mxcli v0.32.0 (build suffix not recorded), MxBuild 10.24.21: DESCRIBE printed `NOT re-executable` on three widgets, a mxcli-written header filter over an association failed MxBuild with CE1613, and an `ALTER … insert after <grid> column(...)` built with 0 errors.
**Proposed target:** `skills/learned-dg2-patterns.md` (decision rule 1 at :71, the "No textfilters in MDL on this form" bullet at :183); `skills/learned-mdl-preflight.md` (the "whole-page re-emit, never `ALTER PAGE`" gotcha at :62); `skills/learned-mdl-cannot-express.md` (a tab-page row); two mxcli defects for `bug-logs/pending-github-issues/` after a retest on mxcli v0.33.0+.

---

## What changes

The toolkit tells an agent changing a DG2 column to re-emit the whole page with `create or modify`
(`learned-mdl-preflight.md` :62, `learned-dg2-patterns.md` rule 1), and says "no textfilters" on the
DG2 form (`learned-dg2-patterns.md` :183). On an existing app the re-emit is the unsafe path:
DESCRIBE marks some widgets as not re-executable, and it prints header filters over associations by
leaf name, so the re-emit drops or breaks them. The `NOT re-executable` grep rule exists in the
toolkit only for `Forms$FileManager` (`bug-logs/mxcli-bugs.md` :4263-4274); this generalises it.

1. **Re-emit only what DESCRIBE says can be re-run.** Before any `create or modify` from a
   DESCRIBE dump, grep the dump for `NOT re-executable`. If any line has it, use
   `alter page|snippet … { insert … | drop <name> | set … on <name> }`. Never re-emit.
2. **DG2 header (controlbar) text filter over an association: mxcli cannot write it** (on v0.32.0).
   Put the filter in a column instead (snippet below) and set `columnsFilterable: true` on the grid.
3. **Never re-emit a page or snippet whose existing DG2 header filters use association paths.**
   DESCRIBE prints them by leaf name (hypothesis, see evidence). Re-executing the dump writes them
   as broken single-string attributes.
4. **`ALTER … insert after <gridName> column('<Caption>')` inserted a DG2 column in place** on this
   build. That contradicts the current "never ALTER PAGE" gotcha. Retest before changing the rule
   (see "Conflict to settle").
5. **Dropping a tab page:** ALTER refuses. When the document also holds a not-re-executable widget,
   the only route is a `bin/exec.sh --patch` that edits the `Forms$TabControl.TabPages` array.

Proposed diffs (toolkit text as of 2026-11-30):

```diff
--- skills/learned-mdl-preflight.md
-- **Changing an existing DataGrid 2 column is a whole-page re-emit, never `ALTER PAGE`** (`learned-dg2-patterns.md` rule 1). v0.32.0-374 refuses DG2 column `REPLACE`/`INSERT AFTER` at `check` ("… is in no data container", BUG-DRAFT-dg2-column-alter-refused); older mxcli fails at mxbuild.
+- **Changing an existing DataGrid 2 column is a whole-page re-emit, never `ALTER PAGE`** (`learned-dg2-patterns.md` rule 1) — **unless the DESCRIBE dump contains `NOT re-executable` or a header filter over an association path**, where a re-emit drops or breaks them. Then ALTER: `insert after <gridName> column('<Caption>') { column (…) }` built with 0 errors on mxcli v0.32.0 / MxBuild 10.24.21 (field run, 2026-11-17). v0.32.0-374 refuses DG2 column `REPLACE`/`INSERT AFTER` at `check` ("… is in no data container", BUG-DRAFT-dg2-column-alter-refused); retest which target spelling it refuses. Older mxcli fails at mxbuild.
```

```diff
--- skills/learned-dg2-patterns.md
 1. **Never insert, replace or re-attribute columns in any grid via `ALTER PAGE`.** New/changed
    columns go through `CREATE OR REPLACE PAGE` with the full tree written out. This retires the
    reason for the "never native DATAGRID" ban. A `REPLACE … column` with a new `Attribute:`
    passes `check` and fails mxbuild (#356).
+   **Exception — a page you did not write:** if `DESCRIBE` prints `NOT re-executable` anywhere, or
+   the grid has header filters over association paths (DESCRIBE shows them by leaf name), a
+   re-emit drops or corrupts them. Use ALTER (see `learned-mdl-preflight.md` gotcha).
@@
-- **No textfilters in MDL on this form** (CE1613, binding lost) — add via MCP.
+- **No header (controlbar) textfilters over an association in MDL on this form** (CE1613: stored as
+  one attribute string with no `IndirectEntityRef` steps). A **column** filter whose column
+  `Attribute:` is the association path builds: `column (Attribute: A_B/B_C/Attr, Caption: 'X') { textfilter tf (…) }`
+  plus `columnsFilterable: true` on the grid (mxcli v0.32.0, MxBuild 10.24.21, 0 errors).
```

```diff
--- skills/learned-mdl-cannot-express.md (table row)
+| **Removing a tab page** from an existing tab container | nothing: ALTER PAGE/SNIPPET `drop <tabPage>` is refused ("… is a tab page: drop would … remove a page from the tab container's list of pages, which ALTER PAGE does not do", mxcli v0.32.0) | ⚠️ **workaround**: `create or modify` the whole document if DESCRIBE marks nothing `NOT re-executable`; else a `bin/exec.sh --patch` that filters `Forms$TabControl.TabPages` (keep the leading array type marker, renumber the keys "0".."n"; check `DefaultPagePointer` does not point at a dropped page) |
```

## mxcli defects — retest on v0.33.0+ before filing

mxcli 354cfd4f3 and 0179334ef (in v0.33.0) fix the same shape — an association path stored as one
attribute string, and DESCRIBE printing leaf names — for **pluggable widget attributes**. Whether
they also cover the DG2 controlbar `textfilter (Attributes: [...])` case below is **not known**.
Retest both on v0.33.0+ with a minimal repro on a probe project (`skills/bug-submission-checklist.md`,
`skills/retesting-learned-rules.md`) before filing, and drop whichever is fixed:

- **A DG2 controlbar `textfilter (Attributes: [Assoc_A_B/…/Attr])` is stored as one attribute
  string with no `DomainModels$IndirectEntityRef` / `EntityRefStep`s.** Every spelling tried is
  stored this way. `mxcli check` passes it and MxBuild rejects it with CE1613. (v0.32.0) — **retest**.
- (Hypothesis, related) **DESCRIBE prints a DG2 header filter's association-path attributes by
  leaf name**, so the DESCRIBE → exec round trip does not close. (v0.32.0) — **retest**.
- **ALTER PAGE/SNIPPET has no way to drop a tab page.** (v0.32.0; not covered by the commits above.)

## Field evidence

App A, one run, 2026-11-17. mxcli v0.32.0 (build suffix not recorded), MxBuild 10.24.21.

- **NOT re-executable.** `DESCRIBE PAGE ModuleA.EntityX_Overview` printed
  `-- Forms$DataGrid (grid1)  -- NOT re-executable: mxcli cannot author this widget, so re-running this script would drop it`.
  It printed the same note for a data view bound to `selection grid1` and for a
  `Forms$InputReferenceSetSelector` in a snippet.
- **Header filter over an association.** Three spellings were tried: `textfilter (Attributes: [Assoc_A_B/Attr])`,
  the fully-qualified `Mod.Assoc/Mod.Entity/.../Attr` and `Other.Entity.Attr`. Each was stored as
  one string. `mxcli check` passed and MxBuild failed:
  `CE1613 The selected attribute 'ModuleA.EntityX.EntityX_EntityY/EntityY_EntityZ/EntityZ_EntityW/AttrA' no longer exists`
  (exec.sh restored the model). The column-filter form gave 0 errors at `mx check`. `bson dump`
  on a scratch copy compared the two: the existing filters had `DomainModels$IndirectEntityRef` with
  `EntityRefStep`s, and the mxcli-written filter had none.
- **Leaf-name DESCRIBE.** `DESCRIBE SNIPPET ModuleA.SNIP_EntityX_Overview` printed
  `Attributes: [Title, Description, Title, Name, AttrA, AttrB]`, but EntityX has no
  `Name`, `AttrA` or `AttrB` attribute. The run first logged this as a hypothesis. The
  `bson dump` above shows the existing filters on that page are association paths, but nobody
  compared each printed name with its stored path. File it as a hypothesis.
- **ALTER column insert.** `alter snippet M.S { insert after dataGrid1 column('Display Name') { column (Attribute: P/Q/Attr, Caption: 'X') { textfilter … } }; }`
  gave 0 errors at `mx check` (MxBuild 10.24.21). It left the snippet's other widgets and filters
  byte-intact. The target spelling `grid column(...)` failed `check --references` with
  `widget "grid" not found`.
- **Tab page.** `drop tabPage9` was refused with
  `"tabPage9" is a tab page: drop would … remove a page from the tab container's list of pages, which ALTER PAGE does not do`.
  The fix was a Python patch through `./bin/exec.sh --patch` that filtered the `TabPages` array.
  `DefaultPagePointer` was the null GUID, so nothing was left pointing at a dropped page. The gate
  passed, `mxcli fix hashes` was clean, and a re-run reported "already". The patch script is not
  reproduced here.

## Conflict to settle before the change

The toolkit records that v0.32.0-374 refuses DG2 column `INSERT AFTER` at `check`
(`bug-logs/mxcli-bugs.md` :3457). This run's v0.32.0 accepted `insert after <grid> column('<Caption>')`.
Two things could explain it: the builds differ, or the toolkit's refusal used a different target
spelling. Run both spellings on v0.32.0-374 and on the current mxcli (`skills/retesting-learned-rules.md`)
and record the result in the rule.

## The bad output it prevents

- A `create or modify` re-emit of an existing page that silently drops a legacy `Forms$DataGrid`
  or a reference-set selector. Or one that rewrites the working association filters into CE1613s,
  which the agent then "fixes" by deleting the filters.
- An agent that gives up on a tab removal, or re-emits a document it cannot re-author, because
  ALTER refused.
