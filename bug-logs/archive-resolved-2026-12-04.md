# Resolved mxcli bugs — archived 2026-12-04

Entries retested on 2026-12-04 against mxcli **v0.34.0** and **v0.35.0** on Mendix **11.12.0** (Linux, a
scaffolded test project; every build verdict from `mx check` on that project). The retest covered the 21 entries
that 2026-12-01 kept in the ledger; 7 are archived here, the other 14 stay in
[mxcli-bugs.md](mxcli-bugs.md) with a "Retested 2026-12-04" line because an unfixed or untested sub-case remains.
Each archived entry carries the retest's evidence line under its heading. Earlier retest banners are kept as they were.

Binary: mxcli v0.35.0 (published 2026-12-03), `mxcli-linux-amd64`, sha256 `f781abf05142144999dda97fc75a41af4c98c379d7b4adcd1f235de7607f195b`
(no published checksum file to compare against; the digest is of the downloaded binary).

Version attribution: "FIXED on v0.34.0 and v0.35.0" means every sub-case passed on both (the ledger pointers say so; no older version is claimed); the fixing
release is not bisected (earlier retests, where present, are in each entry's own banners). The sub-cases
that 2026-12-01 listed as "not retested" (sort bars, runtime values, combobox label, runtime payload, loop and `Url` rows) were exercised this time; anything still not
exercised stays in the ledger instead of here.

---

## BUG-37: COMBOBOX in association mode rejected by mxcli despite Studio Pro requiring it

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `combobox cbItem (Association: ProbeMod.Prod_Item, DataSource: database ProbeMod.Item, CaptionAttribute: Name)` execs, `describe` keeps `Association: Prod_Item`, `mx check` 0 errors (v0.35.0; v0.34.0 with `Attribute:`). On v0.35.0 the wrong spelling `Attribute: <association>` is refused at `check` (MDL-WIDGET57); the correct form raises no MDL-WIDGET56 warning (only the unrelated layout note MPR010), so the earlier "spurious warning" gap no longer holds.


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED for the build: `combobox cbItem (Attribute: Mod.Assoc, DataSource: database Mod.Ent, CaptionAttribute: Name)` execs, `describe` keeps `Attribute`, `mx check` 0 errors. Remaining gap: `mxcli check` emits a spurious warning MDL-WIDGET56 (`attributeAssociation required and not set (CE0642)`) on that form although the build is clean; trust `mx check`.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a combobox in association mode (`attribute: Assoc` + `datasource:`) builds at 0 errors; the enumeration-mode spelling on an association is refused with guidance. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Status: ENGALAR-ONLY 2026-08-03** — RnD `504aec67` already fixed this (commit `240e7d2c`:
reads the association ref from `Association:`/`attribute:`, adds an `MDL-WIDGET16`
incomplete-binding check). Engalar `26f2866` has older, divergent combobox work that
regresses it. Report to Engalar directly with a pointer to RnD's `240e7d2c` as the reference
fix.
**Reproducible:** Reported only
**Discovered:** a WMS conversion project, `CLAUDE.md:155`

Rejected with internal tag `MDL-WIDGET01`, for a configuration Studio Pro itself requires.

---

## BUG-68: Snippet datagrid columns/sort bars cannot reference system (`autocreateddate`) or generalized (inherited) attributes — resolves fine in a PAGE datagrid, fails under native mxbuild in a SNIPPET datagrid

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: snippet DG2 over a child entity with inherited `Name` plus a `CreatedDate: AutoCreatedDate` column, both columns `Sortable`, and a gallery filter `dropdownsort` in a snippet: exec ok, `mx check` 0 errors on v0.34.0 and v0.35.0. Sort bars, not retested on 2026-12-01, now pass. Separate defect, not part of this entry: an attribute declared `Created: AutoCreatedDate` is renamed to `CreatedDate` and a DG2 column bound to `Created` fails CE1613 (BUG-DRAFT-created-autocreateddate-dg2-ce1613).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED: a snippet datagrid with an `AutoCreatedDate` column and inherited attributes (child extends base) execs, `docker check` 0 errors. (not retested: sort bars.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a snippet DG2 column on a system attribute builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**NOT REPRODUCED (mxcli v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-82: neither `create or modify entity` (full redeclare) nor `ALTER ENTITY MODIFY ATTRIBUTE` can clear an existing "not null error" validation rule — silent no-op with a misleading success message

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `create or modify entity` redeclare gives `Name: String(50)` in `describe`; `alter entity ... modify attribute Name String(50)` reports `Unchanged attribute`, exit 0; `mx check` 0 errors (v0.34.0 and v0.35.0). The `nullable` spelling the entry suggests is not valid; the redeclare is the removal route.


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED: redeclaring the attribute in `create or modify entity` without `not null error` clears the rule (`describe` shows `Name: String(50)`), and `MODIFY ATTRIBUTE` with the same type reports `Unchanged attribute`. The spelling suggested in this entry, `modify attribute X nullable`, is not valid (the error lists the expected forms); the redeclare is the removal route.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: the not-null rule clears; `describe` shows no rule, 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (FIXED in ≤v0.20.0 — the working removal spelling is `MODIFY ATTRIBUTE … NULLABLE`; redeclare-without-constraint now deliberately preserves) — retested and archived 2026-08-31, see [archive-resolved-2026-08-31.md](archive-resolved-2026-08-31.md) and [mxlabs-v0.20.0-retest-2026-08-31.md](mxlabs-v0.20.0-retest-2026-08-31.md).**

---

## BUG-98: `calculated by` on an attribute is silently dropped at write time — the attribute is stored as a plain stored value, BSON-verified

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `calculated by ProbeMod.CalcLbl` shows in `describe`, `mx check` 0 errors; runtime sub-case, not retested on 2026-12-01, now passes: a `mxcli run --local` after-startup microflow created a row and the log read `LBLVAL=L-N1` (v0.34.0 and v0.35.0).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED statically: `alter entity add attribute Lbl: String(50) calculated by Mod.CalcLbl` shows `calculated by Mod.CalcLbl` in `describe`, `docker check` 0 errors. (not retested: the runtime value.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: statically: `describe` shows `calculated by Shop.L98_Calc`, `show callers` lists the entity, 0 errors. The runtime value was not retested. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (≤v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-126: `ALTER PAGE … SET Label` reports success and discards the value

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page ... set (Label: 'New Label') on tbName` and `set (Label: 'Item NEW') on cbItem` (combobox, the field case, not retested on 2026-12-01) both show in `describe`, `mx check` 0 errors (v0.34.0 and v0.35.0).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED on a textbox: `alter page ... set (Label: 'New Label') on tbName` shows the new label in `describe`. (not retested: the combobox label, which was the field case.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `set Label` persists (`Label: 'Order name'` read back). On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **CONFIRMED STILL OPEN on v0.21.0 — verified 2026-09-14: `ALTER PAGE { SET Label = 'New Label' ON widget; }` still prints `Altered page`, and `DESCRIBE PAGE` immediately afterward shows the old Label unchanged.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Found:** 2026-09-07, script `88c`, mxcli against Mendix 11.13.0.

`88c` added a required-field marker to one combobox label. mxcli printed `Altered page
Approval.Approval_StationTask`, `mxbuild` returned 0 errors, the commit went in — and the
rendered page still showed the old label. `DESCRIBE PAGE` confirmed the model was unchanged.

Probed on a throwaway copy of the `.mpr`, same page, same session:

```
set Label   = '…' on cb100Ind     (combobox)  → "Altered page", model unchanged
set Label   = '…' on tb010Phase   (textbox)   → "Altered page", model unchanged
set Class   = 'probe-class' on cb100Ind       → applied correctly
set Caption = '…' on cb100Ind                 → Error: failed to set Caption on cb100Ind:
                                                widget has no Caption property
```

The `Caption` result is what makes this a bug rather than an unsupported property: the setter
**does** resolve the widget and **does** know its property list — it rejects `Caption` by name.
It accepts `Label`, reports success, and drops it on the floor.

This is worse than BUG-122, which at least fails loudly. Here every gate in the pipeline passes:
`mxcli check --references` passes, exec prints success, `mxbuild` returns 0 errors, and the only
way to find out is to open the page in a browser and read it. A script whose whole purpose is a
label change is silently inert, and a UI review that trusts the exec output will not look.

**Workaround:** `replace <widget> with { <the widget re-declared with the new label> }`, which
applies correctly. Re-declare every property from `DESCRIBE PAGE` verbatim so the replace cannot
quietly drop one.

**Related:** BUG-122 (`SET PageSize` rejected on a widget `CREATE` accepts). Same underlying
theme — the `ALTER PAGE` property surface disagrees with the `CREATE` one — but the failure mode
is the opposite and much more dangerous.

---

## BUG-151: `rest call … body $Var` sends the literal text `$Var`, not the variable's value

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `Body: $Body` describes as `Body: template {1} with ({1} = $Body)`; runtime sub-case, not retested on 2026-12-01, now passes: an after-startup microflow POST with `Body: $Body` reached a local listener as `BODY=[PAYLOAD-123]` (v0.34.0 and v0.35.0).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED statically: `call rest service post ... Body: $Body` describes as `Body: template {1} with ({1} = $Body)`, the BSON template has Text `{1}` and Expression `$Body`, `mx check` 0 errors. (not retested: the runtime payload.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: statically: stored as `Body: template '{1}' with ({1} = $Body)`. The runtime was not retested. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.29.0 source (ako/mxcli#1444, mendixlabs/mxcli#1546: an expression body or URL is sent as its value, template `{1}`), not named in the changelog. Retest, then archive.

**Severity:** High. The payload is wrong and nothing says so: `check`, exec and mxbuild are green.
**mxcli:** v0.24.0 · **Mendix:** 11.13.0 · **Not filed upstream.**
**Discovered:** 2026-09-26, a card-disbursement requirements-driven build, on an outbound
integration.
**Reproducible:** yes. On a scratch copy, a BSON read of the `RestCallAction` body template after
each form, plus `DESCRIBE`.

The bare-expression body form writes a StringTemplate whose text is `$Var` and whose parameter
list is empty. The endpoint therefore receives the characters `$Var`.
`body '{1}' with ({1} = $Var)` round-trips correctly. **Write the template form only.**

---

## BUG-154: MDL surface gaps on v0.24.0 — missing `if exists` forms, and spellings the syntax reference does not state

> **RESOLVED (FIXED on v0.34.0 and v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: all 8 `drop ... if exists` report `skipped (if exists)`; `max($a, $b, $c)` passes; `DataSource: microflow Mod.DS()` parses and execs; a backslash literal is stored as typed under `mdl 1`; a variable declared inside a `while` body works inside the loop; `alter page set Url` works and is listed in `syntax page.alter`; `mx check` 0 errors (v0.34.0 and v0.35.0). Using a loop-declared variable after the loop is a different defect (BUG-DRAFT-loop-variable-out-of-scope-mxcli-check-gap).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED for the drop rows: `drop enumeration | snippet | import mapping | microflow | page | entity | association | workflow if exists` all report `skipped (if exists)`, and `max($a, $b, $c)` passes `check`. Not retested, so those rows stay as written: `DataSource: MICROFLOW Mod.DS_Name()`, the backslash literal, the variable first assigned in a `while` loop, and the `Url` row.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `if exists` works for microflow, page, entity and association drops. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** PARTLY FIXED / CHANGED: `if exists` on every document-level `drop` since v0.25.0 (commit `78a35a63`, #531); v0.25.0 also changed datasource arguments to named form and, under `mdl 1`, stores a backslash as typed (ako/mxcli#810). Retest the drop rows and update the spellings.

**mxcli:** v0.24.0 · **Mendix:** 11.13.0 · **Not filed upstream.**
**Discovered:** 2026-09-25 to 2026-09-26, a card-disbursement requirements-driven build.
**Reproducible:** yes. Each row is a `check` or exec result.

| Written | What happens | Use |
|---|---|---|
| `drop enumeration if exists X` | Parse error. (`drop user role if exists` and `drop demo user if exists` do exist.) | Put the drop in a one-shot script. |
| `drop snippet if exists X` | Parse error. `drop snippet X` works. There is no rename, and CONV005 wants the `SNIPPET_` prefix. | Create the new name, then drop the old one in a one-shot script. |
| `drop import mapping X` when X is missing | Error; the script stops. There is no `if exists`. | Never drop a mapping that has callers (BUG-152 item 6). |
| `DataSource: MICROFLOW Mod.DS_Name()` | Parse error at `(`. | `DataSource: MICROFLOW Mod.DS_Name` |
| `max(a, b, c)` | "Provide 2 argument(s) for max()" | `max(max(a, b), c)` |
| A backslash in a `'…'` literal | Escapes are processed: `\\` → `\`, `\n` → newline, `\t` → tab. | Spell a literal backslash as `urlDecode('%5C')`. |
| A variable first assigned inside a `while` loop | "variable is not declared" at exec | `declare` it before the loop. |
| `alter page … { set Url = '…'; }` | Works: check, exec and mxbuild pass, and the page opens at that URL. But `syntax page.alter` does not list `Url`. | Use it. The listing is incomplete, not the command. |
