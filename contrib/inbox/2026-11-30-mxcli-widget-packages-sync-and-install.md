# `mxcli widget sync` drops configured values; `install --file` leaves two packages per widget

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (two mxcli defects) + bug-ledger entry
**Field evidence:** two apps — App A on mxcli v0.33.1 (2026-11-23, both runs of one task) and App B on mxcli v0.33/v0.34 (2026-11-30); `widget sync` took `mx check` from 0 to 43 errors, and a duplicate widget package broke `mxcli lint`/`report`.
**Proposed target:** mxcli (two `bug-logs/pending-github-issues/` entries after a repro) and `bug-logs/mxcli-bugs.md` (a new entry, so `bin/bug-lookup.sh CE0642` / "widget sync" finds it; today `widget sync` appears only in the gallery CE0463 entry, :1095 and :1120).

---

## What changes

1. **mxcli `widget sync` (defect).** After a widget `.mpk` is replaced by a newer version,
   `widget sync` should repair instances to the new definition and keep their configured values.
   On v0.33.1 it rewrote instances into CE0463 and dropped required values (CE0642).
2. **mxcli `marketplace install --file` of a widget (defect).** Installing a widget package
   should replace the package with the same widget ID in `widgets/`, or refuse and name it. On
   v0.33.1 it writes `widgets/<content-id>-<version>.mpk` beside the old file.
3. **Toolkit bug ledger.** Add the entry below until mxcli fixes both (no mxcli fix for either
   found on main as of 2026-11-30):

   ```diff
   +## `widget sync` breaks widget instances after a package update; `install --file` keeps the old package (v0.33.1)
   +
   +**What happens.** With a newer widget `.mpk` in `widgets/`, `mxcli widget sync` reported
   +`Applied: 175 property change(s) on 43 widget(s) in 42 unit(s).` and `mx check` went from 0 to
   +43 errors (CE0463). `mxcli fix widgets` afterwards left 17 × CE0642 "Property '…' is required".
   +`marketplace install --file <id>-<ver>.mpk` of a widget wrote `widgets/<id>-<ver>.mpk` and left
   +the previous package of the same widget ID in place. Two packages with one widget ID pass
   +`mx check` and mxbuild, but `mxcli lint`/`report` fail with `UNIQUE constraint failed:
   +widget_definitions_data.WidgetId`.
   +
   +**Workaround:** commit first; copy the new `.mpk` over the old file name; run
   +`mxcli fix widgets -p <app>.mpr` (Mendix's update-widgets); never `widget sync`. From the
   +snapshot this changed 0 units and gave 0 errors.
   ```

## Field evidence

App A, mxcli v0.33.1, 2026-11-23, a UI resources module upgrade, seen in both runs of the task:

- `./mxcli widget sync -p App.mpr` → `Applied: 175 property change(s) on 43 widget(s) in 42
  unit(s).`; `mx check` 0 → 43 errors (CE0463 on several Marketplace and in-house pluggable
  widgets); `./mxcli fix widgets` → 17 errors, now CE0642. Restored with `bin/restore-mpr.sh`;
  replacing the `.mpk` and running only `./mxcli fix widgets` → 0 units changed, 0 errors.
- `./mxcli marketplace install --file <id>-2.2.0.mpk` (a pluggable widget) → `Installed widget
  <id>-2.2.0.mpk into widgets/<id>-2.2.0.mpk`; the previous `<vendor>.<Widget>.mpk` (2.1.0)
  stayed in `widgets/`.

App B, 2026-11-30, mxcli v0.33/v0.34 — the duplicate is not only untidy, it breaks the catalog:

- `./mxcli marketplace install --file 224259-latest.mpk` added Events 1.3.1 as
  `widgets/224259-latest.mpk` next to `widgets/com.mendix.widget.web.Events.mpk` (1.2.0).
- `mx check` and mxbuild stayed at 0 errors. `./mxcli lint` failed with `Error building catalog:
  ... UNIQUE constraint failed: widget_definitions_data.WidgetId`, and `report` failed the same way.
- Keeping one file (`git mv -f widgets/224259-latest.mpk widgets/com.mendix.widget.web.Events.mpk`)
  fixed it.

Not yet reduced to a probe project; which widget kinds `widget sync` breaks is not isolated. Do
that before filing upstream (`skills/bug-submission-checklist.md`).

## The bad output it prevents

A widget update that leaves 43 broken widgets with their configured values gone, or a
`widgets/` folder with two versions of one widget that breaks lint and report.
