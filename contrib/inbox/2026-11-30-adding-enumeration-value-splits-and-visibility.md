# Adding an enumeration value: find the splits and visibilities from the gate; `Visible: Attr in (…)` passes check and fails CE0117

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning + bug (detection gap)
**Field evidence:** one app, mxcli v0.33.1, 2026-11-23 and 2026-11-25 (Mendix 10.24 on the 11-23 run; not recorded on the 11-25 run); exec/gate output quoted below.
**Proposed target:** `skills/learned-mdl-preflight.md` (a new STOP row, kind `any`, and one line under "MDL gotchas"); `skills/learned-detection-gaps.md` (one register row); `skills/query-the-model.md` (the `SHOW IMPACT` gap).

---

## Scope after review

- **Already moving upstream, so narrowed:** mxcli [Unreleased] (ako/mxcli#2618) makes
  `create or modify microflow` change a `case`'s branches in place. The drop + create workaround
  below is therefore only for mxcli **≤ v0.34.0**; retest on the first release that carries #2618
  and drop that half of the row then. mxcli v0.33.0 also added a check of enumeration split values
  (mxcli #1258). **To retest:** whether that check now flags a split that lacks an outcome for a
  newly added value before mxbuild does (on v0.33.1 the run found the sites only through the gate).
- **Still open:** the `Visible: Attr in (…)` CE0117 gotcha, and `SHOW IMPACT` listing neither kind
  of site.

## What happens when a value is added

Every `case` split on that enumeration needs an outgoing flow for the new value (CE0079), and
every widget whose visibility is "based on attribute value" of it needs its condition updated
(CE0456). On v0.33.1 `SHOW IMPACT` listed neither, and the obvious visibility fix passes
`mxcli check` and fails mxbuild.

Proposed STOP row (number it on landing; 34 is the last one today):

```diff
+| 35 | Add a value to an enumeration that existing microflows split on or widgets show/hide on | **STOP → one script: the value, every split and every visibility.** Find the sites from the gate, not `SHOW IMPACT` (it lists neither kind, v0.33.1): exec the enum change alone once, let the gate roll it back, and read `problems[].locations[].document/element` in `.mpr-snapshots/last-mxbuild-errors.json`. For each split on mxcli ≤ v0.34.0: `drop microflow X; create microflow X (…)` from its `DESCRIBE` plus the new `when` branch (row 28: `show access on microflow` first); mark it `-- rerun: once` and keep the `DESCRIBE` of the stored result in the kept script. Newer mxcli (ako/mxcli#2618): `create or modify` with the extra branch. For each visibility: `alter page/snippet … SET (Visible: <expression>) on w` (gotcha below). | mxbuild CE0079 per split, CE0456 per widget; the exec rolls back. v0.33.1: `create or modify microflow` with the extra branch is refused at `check` (`MDL-V1-REBUILD … cannot replace the ExclusiveSplit … it has 5 paths, not two`). The rebuild leaves stacked merge nodes (MPR008 in `report`). | any |
```

Proposed gotcha:

```diff
 - **No `elseif` in page/widget expressions** (DynamicClasses, Visible, …): nest `else if … then … else …`. …
+- **`SET (Visible: …)` stores a client expression; write one.** `Visible: Kind in (ValueA)` passes `check` and fails mxbuild with CE0117 on every widget (v0.33.1). Inside a data view write `$currentObject/Kind = ModuleA.ENUM_Kind.ValueA or $currentObject/Kind = ModuleA.ENUM_Kind.ValueB`; at a snippet's top level, outside any data container, use the snippet parameter (`$Item/Kind = …`): `$currentObject` there is CE0117 too.
```

Proposed detection-gaps row:

```diff
+| `alter page … SET (Visible: Attr in (A, B))` | rungs 1–3 (`check` passes, v0.33.1) | mxbuild CE0117 per widget | Write a full expression against `$currentObject` (data view) or the snippet parameter (snippet top level) | field run, 2026-11-25 |
```

Proposed `query-the-model.md` line: *before adding an enumeration value, find the `case` splits on
attributes of that enumeration in `DESCRIBE MICROFLOW` output (or from the gate, as in the STOP
row), not with `SHOW IMPACT`; each one needs an outcome for the new value.* Whether mxcli should
record the split as a reference to the enumeration is for an upstream issue to settle.

## Field evidence

App A, mxcli v0.33.1, 2026-11-25 (adding a value `NewValue` to `ModuleA.ENUM_Kind`):

- `./bin/exec.sh` rolled back with 13 new mxbuild errors:
  `CE0079 The 'NewValue' condition value should be configured in properties for an outgoing flow.`
  (one per `case` split, 3 flows) and `CE0456 Condition for visibility needs to be updated.`
  (10 widgets on 4 pages/snippets).
- `create or modify microflow` with the extra `when NewValue` branch, refused by `mxcli check`:
  `MDL-V1-REBUILD ... cannot replace the ExclusiveSplit ... it has 5 paths, not two` /
  `... every path through the fragment ends the flow with a return`.
- What built: in one script with the enum change, `drop microflow X; create microflow X (...)`
  from its DESCRIBE plus the branch, kept as a once-only script; the kept script holds the
  DESCRIBE of the stored result, and a second exec reported 0 units changed.
- `SET (Visible: Kind in (ValueA)) on w` passed `mxcli check`; mxbuild gave CE0117 on every
  widget. The `$currentObject/… = … or …` form in data views and the snippet parameter at a
  snippet's top level built, over three exec/gate rounds.

App A, mxcli v0.33.1, Mendix 10.24, 2026-11-23 — the `SHOW IMPACT` gap, quoted:

- `./mxcli -p App.mpr -c "SHOW IMPACT OF ModuleA.ENUM_Kind"` → 24 microflows, all of them naming
  a value (`value` / `xpath` refs).
- Missing: `ModuleA.ACT_CalculateProgress` and `ModuleA.VAL_Item_Save`, both with
  `case $Item/Kind`. Found by running `DESCRIBE MICROFLOW` over every microflow in the affected
  modules and grepping the output for `case .*Kind` (3 hits).

**Not proven:** whether the drop + create keeps the flows' access grants (row 28 says to re-grant;
the run did not report on it).

## The bad output it prevents

An enum change planned from `SHOW IMPACT` that rolls back with a dozen errors at the gate. Then a
round spent on `create or modify` that `check` refuses (≤ v0.34.0), and a visibility fix that
passes `check` and fails the build on every widget.
