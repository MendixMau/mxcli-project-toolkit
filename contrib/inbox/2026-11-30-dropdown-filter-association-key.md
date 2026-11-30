# Drop-down filter in association mode: document mxcli's verified key set (`Association:` + `datasource:` + `CaptionAttribute:`)

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (skill gap) — the field form is check-level only
**Field evidence:** one app, mxcli v0.32.0, Data Widgets 3.7.0: `refEntity:` refused by `mxcli check` (MDL-WIDGET01), an `Association:` form passed `check`; never exec'd or built.
**Proposed target:** `skills/learned-dg2-patterns.md` (filter rules, after the `DROPDOWNFILTER` `Attributes:` bullet at :148).

---

## What changes

`learned-dg2-patterns.md:148` covers the drop-down filter in attribute mode only. The Data Widgets
Drop-down filter also filters on a Reference or ReferenceSet. Two sources now say how mxcli writes
that mode:

- **mxcli's own overview-pages skill** documents association mode as `Association:` +
  `datasource:` + `CaptionAttribute:`, verified there with `mx check`.
- **The toolkit's v0.32.0 retest** used the same key set on a data grid column
  (`bug-logs/mxcli-v0.32.0-retest-2026-11-20.md`, M04a):
  `dropdownfilter ddf1 (Association: Shop.Line_Order, datasource: database Shop.Order, CaptionAttribute: Name)`.
- mxcli v0.33.1 fixed CE0463 on drop-down filters (ako/mxcli#2518), so a result from v0.32.0 or
  earlier beyond `check` says little about current behaviour.

Proposed bullet (the mxcli-verified key set):

```diff
+- **Association (ref) mode on `dropdownfilter`:** `Association: Module.Assoc_A_B, datasource:
+  database Module.TargetEntity, CaptionAttribute: <Attr>` (mxcli overview-pages skill, verified
+  with `mx check`; toolkit retest M04a). Never `refEntity:` — that is the widget's internal storage
+  name and `check` refuses it with MDL-WIDGET01 ("use `Association:` instead"). Use mxcli
+  ≥ v0.33.1 (CE0463 on drop-down filters fixed, ako/mxcli#2518). After exec, `DESCRIBE PAGE` and
+  confirm the binding survived (`learned-detection-gaps.md`, dropdownfilter row).
```

**Hypothesis, not proposed for the skill:** the field run's alternative form with the widget's own
property names, `baseType: 'ref'`, `refOptions: database from …`, `refCaption: Name`,
`multiSelect: true`, passed `check` on v0.32.0 but was never exec'd, built or run. Whether mxcli
maps `refOptions` / `refCaption` to the same properties as `datasource` / `CaptionAttribute`, and
whether `multiSelect` works in association mode, is unproven. `mxcli syntax page widgets`
(v0.32.0) documents the filter for enumeration and boolean only; that gap belongs to mxcli.

**To retest on landing:** one exec + `mx check` + `DESCRIBE PAGE` of the bullet's form on a gallery
filter (the field case) as well as a data grid column (M04a), on the current mxcli.

## Field evidence

App A, mxcli v0.32.0, Data Widgets 3.7.0 (`com.mendix.widget.web.DatagridDropdownFilter.mpk`),
a gallery filter over an association; both forms run through `mxcli check` against the app:

- `refEntity: ModuleA.EntityX_EntityY` → MDL-WIDGET01: "property `refEntity` is the widget's
  internal storage name … use `Association:` instead".
- `dropdownfilter dd (baseType: 'ref', Association: ModuleA.EntityX_EntityY, refOptions: database from ModuleA.EntityY …, refCaption: Name, multiSelect: true)`
  → check passed.

Not exec'd and not built.

## The bad output it prevents

An agent that reads the widget's property names, writes `refEntity:` and gets refused, or settles
on an unproven key set that passes `check` and binds nothing at runtime.
