# Data Grid 2 column minimums are settable in MDL; address a re-captioned column by attribute; `adjustable: false` on an `equal` text filter gave CE0463

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (stale skill text) + bug (item 3, cause a hypothesis)
**Field evidence:** one app, one run, 2026-11-18, Mendix 10.24.21, Data Widgets as shipped with that app, mxcli version not recorded: 0 MxBuild errors after the width statements, a quoted idempotency-exec failure, and a quoted CE0463.
**Proposed target:** `skills/learned-dg2-patterns.md` ("Column sizing at phone width", :191; the CE0463 section; beside decision rule 1); `skills/learned-page-patterns.md` must-have row N3 (:402). Item 3 is also a candidate `bug-logs/mxcli-bugs.md` entry once reduced to a probe.

---

## What changes

1. **Correct "no MDL property for `minWidth`" (:191).** In the field run below,
   `set (ColumnWidth: autoFit, minWidth: manual, minWidthLimit: <px>) on <grid> column(<Attr>)`
   was written by mxcli and built with 0 MxBuild errors.

   ```diff
   -mxcli writes every DG2 column's `minWidth` as `auto` with no MDL property for it, and a column
   -`Size` is only legal with `ColumnWidth: manual` (MDL-WIDGET10). So column minimums live in the
   -theme. Two facts decide the CSS:
   +A column `Size` is only legal with `ColumnWidth: manual` (MDL-WIDGET10). A column minimum can be
   +set in MDL: `set (ColumnWidth: autoFit, minWidth: manual, minWidthLimit: <px>) on <grid>
   +column(<Attr>)` (Mendix 10.24.21, 0 MxBuild errors). Then a wide grid scrolls sideways instead
   +of truncating headers. Give EVERY autoFit column a minimum: one without collapses to a single
   +letter once the others take the width. A column holding a filter grows to the filter input's
   +width, so the rendered total exceeds the sum of the minimums. When a theme rule is needed
   +instead (custom-content cells), two facts decide the CSS:
   ```

   And N3 in `learned-page-patterns.md` (:402), unchanged so far:

   ```diff
   -| N3 | Data Grid 2 columns left on `autoFit` | columns starve to 32 px, text cut to an ellipsis | every text column has an explicit width (`autoFill` or `manual`); `autoFit` only for icon or button columns |
   +| N3 | Data Grid 2 columns left on `autoFit` with no minimum | columns starve to 32 px, text cut to an ellipsis | every text column has an explicit width (`autoFill` or `manual`), or `autoFit` with `minWidth: manual, minWidthLimit: <px>` |
   ```

   **To record on landing:** the mxcli version that writes `minWidth` / `minWidthLimit` (the run
   did not note it).

2. **New rule: an ALTER that changes a column's caption addresses the column by attribute.**
   Beside decision rule 1 in `learned-dg2-patterns.md`:

   ```diff
   +- **A `set (Caption: …)` on a DG2 column addresses it as `column(<Attribute>)`, never
   +  `column('<old caption>')`.** The caption form applies once; the second (idempotency) exec
   +  fails `mxcli check` with `column <grid> column('<old caption>') not found`.
   ```

3. **New observation (cause a hypothesis): `adjustable: false` on a column text filter with
   `FilterType: equal` gave CE0463.** For the CE0463 section of `learned-dg2-patterns.md`, as
   unverified field evidence:

   ```diff
   +- `set (adjustable: false) on <textfilter>` where the filter has `FilterType: equal` passed
   +  `mxcli check` and failed MxBuild with CE0463 (Mendix 10.24.21). The same property was fine
   +  on header filters with the default filter type. Hypothesis, not probed: mxcli does not update
   +  a property whose visibility depends on `adjustable`. To widen a squeezed filter, give its
   +  column a minimum width (item 1) instead.
   ```

   **To retest:** on mxcli ≥ v0.33.1, which fixed CE0463 on drop-down filters (ako/mxcli#2518);
   whether that also covers this text-filter case is not known.

## Field evidence

App A, 2026-11-18, Mendix 10.24.21:

- Item 1: ten-column grids at 1280 px truncated headers to "Categ…"/"Profil…" and, at 390 px,
  drew column filters as empty slivers. After the `set (ColumnWidth: autoFit, minWidth: manual,
  minWidthLimit: <px>)` statements: 0 MxBuild errors, every column readable, the grid scrolls
  sideways. Both catches (a column without a minimum collapsing; filter columns growing) were
  seen in the run's screenshots.
- Item 2: `set (Caption: '% Complete', ...) on dataGrid1 column('Percentage Complete')` applied
  once; the idempotency re-exec failed `mxcli check` with
  `column dataGrid1 column('Percentage Complete') not found`. `column(PercentageCompleted)` is
  the address that survives.
- Item 3: `alter page M.P { set (adjustable: false) on tfFilter1 }` failed MxBuild with
  `CE0463 The definition of this widget has changed ... Text filter 'tfFilter1'`; exec.sh rolled
  it back. Not reduced on a probe project.

## The bad output it prevents

- Grids whose headers read "Categ…", built by an agent that believes column minimums need SCSS.
- A page script that passes once and breaks on every re-run, so the idempotency gate fails.
- A rolled-back exec and a confusing CE0463 for a cosmetic filter change.
