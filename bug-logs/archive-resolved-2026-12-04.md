# Resolved mxcli bugs — archived 2026-12-04

Entries retested on 2026-12-04 against mxcli **v0.34.0** and **v0.35.0** on Mendix **11.12.0** (Linux, a
scaffolded test project; every build verdict from `mx check` on that project). The retest covered the 21 entries
that 2026-12-01 kept in the ledger; 9 are archived here, the other 12 stay in
[mxcli-bugs.md](mxcli-bugs.md) with a "Retested 2026-12-04" line because an unfixed or untested sub-case remains.
Each archived entry carries the retest's evidence line under its heading. Earlier retest banners are kept as they were.

Binary: mxcli v0.35.0 (published 2026-12-03), `mxcli-linux-amd64`, sha256 `f781abf05142144999dda97fc75a41af4c98c379d7b4adcd1f235de7607f195b`
(no published checksum file to compare against; the digest is of the downloaded binary).

Version attribution: "FIXED on v0.35.0" means every sub-case passed on v0.35.0 and on v0.34.0; the fixing
release is not bisected (earlier retests, where present, are in each entry's own banners). The sub-cases
that 2026-12-01 listed as "not retested" (sort bars, runtime values, combobox label, image/textbox/combobox
instances, redeploy, runtime payload, loop and `Url` rows) were exercised this time; anything still not
exercised stays in the ledger instead of here.

---

## BUG-68: Snippet datagrid columns/sort bars cannot reference system (`autocreateddate`) or generalized (inherited) attributes — resolves fine in a PAGE datagrid, fails under native mxbuild in a SNIPPET datagrid

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: snippet DG2 over a child entity with inherited `Name` plus a `CreatedDate: AutoCreatedDate` column, both columns `Sortable`, and a gallery filter `dropdownsort` in a snippet: exec ok, `mx check` 0 errors on v0.34.0 and v0.35.0. Sort bars, not retested on 2026-12-01, now pass. Separate defect, not part of this entry: an attribute declared `Created: AutoCreatedDate` is renamed to `CreatedDate` and a DG2 column bound to `Created` fails CE1613 (BUG-DRAFT-created-autocreateddate-dg2-ce1613).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED: a snippet datagrid with an `AutoCreatedDate` column and inherited attributes (child extends base) execs, `docker check` 0 errors. (not retested: sort bars.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a snippet DG2 column on a system attribute builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**NOT REPRODUCED (mxcli v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-82: neither `create or modify entity` (full redeclare) nor `ALTER ENTITY MODIFY ATTRIBUTE` can clear an existing "not null error" validation rule — silent no-op with a misleading success message

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `create or modify entity` redeclare gives `Name: String(50)` in `describe`; `alter entity ... modify attribute Name String(50)` reports `Unchanged attribute`, exit 0; `mx check` 0 errors (v0.34.0 and v0.35.0). The `nullable` spelling the entry suggests is not valid; the redeclare is the removal route.


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED: redeclaring the attribute in `create or modify entity` without `not null error` clears the rule (`describe` shows `Name: String(50)`), and `MODIFY ATTRIBUTE` with the same type reports `Unchanged attribute`. The spelling suggested in this entry, `modify attribute X nullable`, is not valid (the error lists the expected forms); the redeclare is the removal route.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: the not-null rule clears; `describe` shows no rule, 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (FIXED in ≤v0.20.0 — the working removal spelling is `MODIFY ATTRIBUTE … NULLABLE`; redeclare-without-constraint now deliberately preserves) — retested and archived 2026-08-31, see [archive-resolved-2026-08-31.md](archive-resolved-2026-08-31.md) and [mxlabs-v0.20.0-retest-2026-08-31.md](mxlabs-v0.20.0-retest-2026-08-31.md).**

---

## BUG-98: `calculated by` on an attribute is silently dropped at write time — the attribute is stored as a plain stored value, BSON-verified

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `calculated by ProbeMod.CalcLbl` shows in `describe`, `mx check` 0 errors; runtime sub-case, not retested on 2026-12-01, now passes: a `mxcli run --local` after-startup microflow created a row and the log read `LBLVAL=L-N1` (v0.34.0 and v0.35.0).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED statically: `alter entity add attribute Lbl: String(50) calculated by Mod.CalcLbl` shows `calculated by Mod.CalcLbl` in `describe`, `docker check` 0 errors. (not retested: the runtime value.)

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: statically: `describe` shows `calculated by Shop.L98_Calc`, `show callers` lists the entity, 0 errors. The runtime value was not retested. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (≤v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-117: Widget-property writer silently drops any unsupported property name, on any widget type, with no MDL-WIDGET07 warning

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: listview `Pagination`/`PagingPosition` is MDL-WIDGET52; gallery and combobox `bogusProp` is MDL-WIDGET01; textbox and staticimage `bogusProp` is MDL-WIDGET52; gallery `ShowPagingButtons: 'auto'` is now refused (MDL-WIDGET10, hidden by editor config) instead of silently dropped, in every combination tried. Image, text box and combobox instances, not retested on 2026-12-01, now tested. No configuration was found in which `'auto'` is authorable.


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** CHANGED. The general case is fixed: a listview `Pagination`/`PagingPosition` is an MDL-WIDGET52 error and a gallery `bogusProp` is MDL-WIDGET01. A narrow silent drop remains: gallery `ShowPagingButtons: 'auto'` passes `check` and exec, and `bson dump` stores only `always`. For that property the workaround below still applies (hide the footer from the theme, read the value back from the unit). The image, text box and combobox instances were not retested.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: an unknown widget property is a `check` error (MDL-WIDGET52) and exec refuses. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **STILL OPEN (narrowed) on v0.21.0 — verified 2026-09-14: v0.21.0 fixed only the two properties this ledger's own upstream note named (`editable`/`contentparams` — MDL-WIDGET20/21). The general case is unfixed: a LISTVIEW with `PageSize: 1, Pagination: buttons, PagingPosition: bottom` still drops `Pagination`/`PagingPosition` silently — only `PageSize` (a real LISTVIEW property) survives `DESCRIBE PAGE`, with no MDL-WIDGET07 warning at check time.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

> **v0.24.0 field instances (2026-09-26, a card-disbursement requirements-driven build, Mendix
> 11.13.0).** Accepted by `check` and `exec`, absent after the write:
> - pluggable **Gallery** `ShowPagingButtons: 'auto'` (the key as `describe` prints it) — the
>   widget's BSON still says `always`, so an empty gallery draws "Currently showing 0 to 0 of 0"
>   and four page buttons. Silent at every rung. The schema's camelCase key
>   (`showPagingButtons: 'auto'`) passes `check` and then fails mxbuild with CE0463 "The
>   definition of this widget has changed". Read the value back from the unit before believing it.
> - **image** `imageIcon`, **text box** `ReadOnlyStyle: Text` (renders a disabled input instead),
>   **combobox** `clearable: false` — these three at least raise lint **MDL-WIDGET06** after exec.
>   An icon-only image widget cannot be written at all: without an image it is MDL-WIDGET22.
>
> Workarounds used: hide the empty gallery's footer from the theme
> (`.widget-gallery:has(> .widget-gallery-empty) > .widget-gallery-footer`); read-only-as-text is a
> label over a `form-control-static` text; the icon is a CSS mask on a class.

**Severity:** High — a silent drop that passes `check --references`, `exec` AND native `mx check`; only the running app shows it
**mxcli version:** a pre-v0.20.0 build (discovered 2026-08-25; v0.20.0 shipped 2026-08-28) — **NOT RETESTED on v0.20.0; retest before filing**
**Discovered:** 2026-08-25, an exam-prep app project
**Reproducible:** yes, two widget types, isolated single-widget files

> **Upstream already names this root cause** (merge review 2026-09-07): mxcli's 0.19.0 release
> notes, under `MDL-WIDGET20`/`MDL-WIDGET21` (mendixlabs/mxcli#928), say *"the allow-lists
> behind MDL-WIDGET01 and MDL-WIDGET07 are widget-type agnostic. `isBuiltinPropName` is a single
> flat list … both validators read it as 'is this valid on this widget'"* — and then fix only
> the two properties reported (`editable`, `contentparams`). This entry is the general case:
> any property name on the flat list is accepted on any widget. File it citing #928 as the
> acknowledged root cause and ask for per-widget-schema validation (the data `widget describe`
> already reads), plus the two doc defects (paging table is DATAGRID-only; GALLERY shorthand
> names differ from its schema keys).


### Symptom

Writing a property name that the target widget's real schema does not support round-trips
clean through every mxcli-side check and gives no indication anything was lost:
`mxcli check --references` reports "Check passed!" with zero warnings (specifically, no
MDL-WIDGET07 — the exact warning `create-page/SKILL.md` documents as existing for this class of
problem), `mxcli exec` reports success ("Replaced"/"Altered page"), and even the real,
flagless `mx check` reports 0 errors. The property is simply absent from the persisted `.mpr` —
confirmed via `DESCRIBE PAGE` after the write.

Confirmed in two independent instances against the same page (`Practice.Vocab_Flashcards`,
paging a flashcard deck one item at a time):

1. **LISTVIEW**: `listview lvTerms (PageSize: 1, Pagination: buttons, PagingPosition: bottom)`
   — after exec, `DESCRIBE PAGE` shows only `PageSize: 1` persisted; `Pagination` and
   `PagingPosition` are entirely absent from the output, not merely defaulted. The running app
   rendered a plain "Load more..." button, not Prev/Next paging, confirmed by screenshot.
   `create-page/reference/widgets.md`'s "Paging Properties" table (which documents
   `PageSize`/`Pagination`/`PagingPosition`/`ShowPagingButtons`) sits only under
   `### DATAGRID Widget` — LISTVIEW has no such paging-mode properties in its real schema at
   all, yet mxcli's shorthand grammar accepts all three names on a `listview (...)` block
   without complaint.

2. **GALLERY shorthand**: rebuilt the same flashcard as
   `gallery galTerms (DesktopColumns: 1, TabletColumns: 1, PhoneColumns: 1, PageSize: 1,
   Pagination: buttons, PagingPosition: bottom)`. Same result — `DESCRIBE PAGE` showed none of
   `PageSize`/`Pagination`/`PagingPosition` (nor, this time, `DesktopColumns`/`TabletColumns`/
   `PhoneColumns`, which `widgets.md`'s `### GALLERY Widget` section *does* document). Root-caused
   via `mxcli widget describe gallery -p ToeicBuddy.mpr`: the widget's real pluggable-widget
   schema property keys are `pageSize`/`pagination`/`pagingPosition`/`desktopItems`/
   `tabletItems`/`phoneItems` — different names entirely from the shorthand grammar's own
   documented property names. The shorthand silently accepts the wrong (shorthand-documented)
   names and drops them on write, rather than either accepting them and mapping them to the
   real schema keys, or rejecting them with MDL-WIDGET07.

### What was tried, and ruled out

- Re-reading `create-page/reference/widgets.md` for each widget type before writing — the
  properties used were exactly as documented for GALLERY; the doc itself is the source of the
  wrong names for GALLERY (case 2), and for LISTVIEW the doc never listed the properties at all
  (case 1's mistake was assuming DATAGRID-only properties would still no-op safely; instead
  they silently "succeeded" while doing nothing).
- Isolating each case in a single-widget test file with no other page content, to rule out any
  cross-widget interference — same silent-drop result each time.
- Checking `mxcli check --references` output specifically for MDL-WIDGET07 (the warning
  `create-page/SKILL.md` documents as existing for "a built-in widget carr[ying] an unrecognized
  property") — never emitted in either case, despite both being exactly the scenario that
  warning is documented to catch.

### Root cause (inferred)

mxcli's widget-property writer validates/warns for *some* unrecognized property names (per
`create-page/SKILL.md`'s documented MDL-WIDGET07 behavior) but not consistently across all
widget types and all property names — LISTVIEW accepting DATAGRID-only paging properties, and
the GALLERY shorthand accepting property names that don't match its own underlying
pluggable-widget schema, both slip through with zero warning at any check stage. This suggests
MDL-WIDGET07's unsupported-property detection is scoped to a subset of widgets/properties
rather than validating every written property against the target widget's actual schema.

### Workaround

For a pluggable widget (GALLERY, DATAGRID2, etc.), bypass the shorthand grammar entirely and
write directly against the widget's real internal schema property name using the bulk
`update widgets` command:

```
./mxcli -p ToeicBuddy.mpr -c "update widgets set 'pageSize' = 1 where name = 'galTerms' in Practice;"
```

(`mxcli widget describe <type> -p <project>.mpr` reveals the real schema key names first; the
`update widgets` catalog column for widget-name filtering is `Name`, capitalized.) This has no
equivalent for a genuinely native (non-pluggable) widget like LISTVIEW that simply doesn't
support the property at all — there, the only fix is choosing a widget type whose real schema
supports the desired behavior (in this case, rebuilding as a GALLERY).

### How to fix (suggested)

Validate every property name written to every widget type — shorthand or pluggable — against
that widget's actual resolved schema (the same data `mxcli widget describe` already reads) at
write time, and emit MDL-WIDGET07 (or fail outright) for any name that doesn't match, rather
than scoping that check to a subset of widgets. Additionally, `create-page/reference/
widgets.md`'s "Paging Properties" table should state explicitly that it applies to DATAGRID
only, and the GALLERY section should document the real schema key names since they differ from
the shorthand property names shown in its own example.

**Discovered:** 2026-08-25, ToeicBuddy-conversion field run (a Vocab_Flashcards page needing
one-card-at-a-time paging), confirmed via `DESCRIBE PAGE` round-trip, `mxcli widget describe`,
and a running-app screenshot before/after the `update widgets` workaround.

---

## BUG-121: `PARALLEL SPLIT` paths are written without their terminator node, so none of them ever opens a task (2026-09-04)

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `bson dump` shows 2 `Workflows$EndOfParallelSplitPathActivity`, `mx check` 0 errors; runtime sub-case, not exercised on 2026-12-01, now passes: workflow started from an after-startup microflow, both user tasks `one` and `two` reach `InProgress` in `System.WorkflowUserTask` (v0.34.0 and v0.35.0). Completing the tasks through the join was not exercised (needs a client).


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED, verified statically only: a workflow with a 2-path parallel split dumps two `Workflows$EndOfParallelSplitPathActivity` nodes (`bson dump --type workflow`) and `mx check` reports 0 errors. No live workflow run was performed, so runtime behaviour stays as the entry states it.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: statically: the unit holds 4 `EndOfParallelSplitPath` markers. A live run was not possible. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.22.0 — every parallel-split path now ends with `EndOfParallelSplitPathActivity`; since v0.29.0 (ako/mxcli#1163) the marker is left out below Mendix 10.21, where the type does not exist. Do NOT run `wf-add-path-terminators.py` on mxcli ≥ v0.22: it is redundant, and below 10.21 it makes the project unloadable. Retest, then archive.

**This is the most expensive class of defect this project has hit: a write mxcli itself reads
back correctly and the Mendix runtime reads as empty.** mxcli v0.20.0, Mendix 11.13.0.
It silently voids the entire parallel design of Phase 19.

Script `84` writes exactly the documented shape (`mxcli syntax workflow.parallel-split`):

```
parallel split
  path 1 { user task WFST110 'Station WFST110' page … outcomes 'Complete' { … }; }
  path 2 { user task WFST100 … }
  …
  path 7 { … };
```

Everything that can pass, passes:

- `mxcli check --references` — clean.
- **`mxbuild` (11.13.0, `--target=deploy`) — 0 errors**, on a full project copy.
- **`DESCRIBE WORKFLOW` round-trips the tasks nested inside `path 1 { … }`** — mxcli's own
  reader reproduces what the script asked for.

The Mendix runtime, reading the same `.mpr`, disagrees. From `system$workflowactivity` on a
real run (article `SPL-…`, 2026-09-04 12:10):

```
Station WFST040             | Finished | Continue | 12:09:45.907
SUB_ApprovalStationData_Project | Finished | true | 12:10:02.822
Parallel split              | Finished |          | 12:10:02.932
End of parallel split path  | Finished |          | 12:10:02.935   ← ×7, same millisecond
Merge of Parallel split     | Finished |          | 12:10:02.935
Station WFST120             | Suspended|          | 12:10:02.960
```

Seven paths, all ended in the same millisecond, no task created in any of them. The twelve band
stations (WFST060/070/080/090/100/110/160/170/180 and the nested pair) never open, never appear
in anyone's inbox, and the run walks straight from the sampling gate to the quality gate. **No
error is raised anywhere** — not at build, not at run, not in the log.

### Why it matters here

Blueprint §27's whole point is that these stations run concurrently. A scripted split produces
a workflow that *looks* right in every tool and silently omits 12 of its 16 stations at runtime.
A reviewer reading `DESCRIBE WORKFLOW` cannot see it. Only a live run can.

### How to detect it

Start a run, walk to the split, and read `system$workflowactivity` for the instance. Seven
consecutive `End of parallel split path` rows with no task between them is the signature.
`tests/e2e/split-verify-84.js` automates this — it counts the tasks the engine actually opens
rather than the ones the model claims.

### Status

Open upstream; a scripted split is usable today with the post-exec repair below. (This block
read "no scripted workaround found — build the split in Studio Pro by hand" until 2026-09-14.)

### Re-probed on mxcli v0.21.0 (2026-09-08) — NOT fixed

The same two-path probe script was executed through v0.20.0 and v0.21.0 on two separate throwaway
copies of the same project, and the stored workflow unit dumped from each with
`mxcli bson dump --type workflow`.

**The two versions write a byte-identical workflow unit** — zero diff lines after blanking the
`$ID` GUIDs. So v0.21.0 produces the identical runtime deadlock, and no live run was needed to
settle the version question.

Worth recording for whoever fixes this: the path contents *are* present in the BSON, on both
versions — `Workflows$ParallelSplitActivity` -> `Workflows$ParallelSplitOutcome` ->
`Workflows$Flow` -> `Workflows$SingleUserTaskActivity`. That is why `DESCRIBE` round-trips and why
no gate objects. Whatever the runtime reads as empty, **it is not the activity nesting**, so this
entry's title describes the symptom rather than the mechanism. The mechanism is still
unidentified; a maintainer diffing this unit against a Studio-Pro-authored split would likely
find it in one field.

The v0.21.0 changelog names no parallel-split fix.

### ROOT CAUSE FOUND, and a repair that works — 2026-09-14, mxcli v0.21.0 / Mendix 11.13.0

*(The finding itself, with its Studio-Pro-control probe and its controlled runtime experiment,
is written up in `skills/learned-workflow-patterns.md` §18. This is the ledger's record of it,
because the entry below was wrong and `bin/bug-lookup.sh` reads this file, not the skill.)*

The mechanism this entry called "still unidentified" is **one missing node per path**.

Studio Pro writes a `Workflows$EndOfParallelSplitPathActivity` as the **final element of every
path's `Flow.Activities`**. mxcli writes none, at any nesting depth, and the MDL grammar has no
keyword that would ask for one (`mxcli syntax workflow --json` lists no branch-ending activity
at all — the same gap as END WORKFLOW, `learned-workflow-patterns.md` §21 gap 2). Without that
node the runtime treats each path as ending immediately: all paths close in the same
millisecond, no task is created in any of them, and the instance proceeds to the merge. The
path *contents* are present in the BSON exactly as this entry already noted — which is why
`DESCRIBE` round-trips and no gate objects. The contents were never the problem.

**The repair.** `project-bin/wf-add-path-terminators.py` (with `project-bin/mxunit_bson.py`)
walks the stored workflow unit, appends the terminator to every unterminated
`ParallelSplitOutcome` flow, and leaves already-terminated paths alone. It recurses, so a
nested split's paths get their own. Idempotent, dry-run by default, writes a `.bak`.

**Proven end to end on the real model** (the approval app, a 16-station approval workflow, seven-leg
split with a nested two-leg split inside leg 7):

| | Stations reached | At the split |
|---|---|---|
| Scripted split, no terminators | 8 of 16 | one task at a time |
| Same definition + 9 terminators | **16 of 16** | **6 tasks open concurrently** |

Unit 87236 → 89486 bytes. Native `mx check`: **0 errors on both shapes** — the gate cannot
tell them apart, in either direction, which is the whole reason this took three weeks to find.

**Still a defect, and the workaround is fragile.** Any later MDL script that rewrites the
workflow drops the terminators again, so the patcher has to run after every such script. The
upstream fix is for mxcli to emit the terminator when it writes a path — or for MDL to gain a
branch-ending keyword, which would also close the END WORKFLOW gap. Filed with that framing.

**Status: open upstream, unblocked in practice.** The earlier advice here — "the split must be
built in Studio Pro by hand" — is withdrawn: a scripted split plus this pass runs correctly.


**Related:** BUG-76 (scripted `DECISION` corrupts the `.mpr` on load). Both are workflow
*structure* writers producing models the runtime will not execute as written; BUG-76 fails loudly
at load, BUG-121 fails silently at run, which makes it the worse of the two.

---

## BUG-126: `ALTER PAGE … SET Label` reports success and discards the value

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page ... set (Label: 'New Label') on tbName` and `set (Label: 'Item NEW') on cbItem` (combobox, the field case, not retested on 2026-12-01) both show in `describe`, `mx check` 0 errors (v0.34.0 and v0.35.0).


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

## BUG-141: workflow condition outcomes are written without a `PersistentId` — every instance paused after a decision turns `Incompatible` on the next deploy, even one that changes nothing

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `bson dump`: all 4 Boolean and 3 enumeration condition outcomes carry a `PersistentId`, `mx check` 0 errors; redeploy sub-case, not exercised on 2026-12-01, now passes: an instance past a decision/call-microflow stays `InProgress` after an entity change plus `run restart`, no `incompatible` line in the runtime log (v0.34.0 and v0.35.0). A paused instance turning `Incompatible` was not reproduced.


> **Retested 2026-12-01 on v0.33.1 / 11.12.0:** FIXED, verified statically only: `bson dump` of a workflow with a call-microflow (true/false) and decision outcomes shows all 4 `Workflows$BooleanConditionOutcome` carrying a `PersistentId`, `mx check` 0 errors. Not exercised: redeploy with a paused instance (the `Incompatible` runtime behaviour) and enumeration outcomes.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.25.0 (commit `d2352901`, #743: "Outcomes always store a Flow and a PersistentId"); v0.29.0 mints workflow persistent IDs itself. Retest once (redeploy with a paused instance), then archive.

> **NOT YET FILED** — paste-ready draft in `bug-logs/pending-github-issues/bug141-condition-outcome-no-persistent-id.md`; the fix and its test, proven on a live restart, are in `bug-logs/pending-github-issues/bug141-fix.patch`.

**Severity:** High for anything going live. It is silent on every static rung, and it strands
real work in production: the in-flight instances stop and need an admin. It does not block a
demo, because a demo stays inside one deploy.
**mxcli version when found:** v0.24.0. Still open on upstream `main` at 9509176 (2026-09-26).
**Mendix version:** 11.13.0
**Discovered:** 2026-09-26, a card-disbursement requirements-driven build. The case workflow
had two call-microflow tasks with outcomes (one Boolean, one enumeration) ahead of its user tasks.
Both those and a workflow `DECISION` go through the same outcome writer.
**Reproducible:** yes, three times in one day on the same model, with three different deploys
(below).

### Summary

`conditionOutcomeToGen()` in `mdl/backend/modelsdk/workflow_write.go` writes
`Workflows$BooleanConditionOutcome`, `Workflows$EnumerationValueConditionOutcome` and
`Workflows$VoidConditionOutcome` with no `PersistentId`. The same file gives one to every
activity, to `UserTaskOutcome` (`userTaskOutcomeToGen`) and to `ParallelSplitOutcome` through
`addFreshPersistentID(g)`. The runtime's workflow metamodel builds
`ModelBooleanConditionOutcome(id, value, persistentId, flow, container)`, so it needs one. With
none stored, the outcome gets a new identity every time the model loads.

A running instance records which outcome it took. After the next deploy that outcome no longer
exists under the recorded identity, so the engine marks the instance **`Incompatible`**:
*"A selected outcome has been replaced in the already executed path."* That hits every instance
paused **after** a decision, which in most workflows is every instance waiting at a user task.

### What it takes to see it

Nothing on the static ladder sees it. `check --references`, `exec`, `DESCRIBE WORKFLOW`, lint,
mxbuild and native `mx check` are all clean, and every journey passes, because a journey starts
and finishes its instances inside one run. It shows only when an instance **outlives a
restart**.

### Evidence

1. **Three live reproductions** (`mxcli run --local`, HSQLDB, Mendix 11.13.0). Each case was
   started, left `InProgress` at the user task after the decision, and then:
   - the app was **restarted with no model change at all** (workflow unit byte-identical). The
     case came back `Incompatible`;
   - a second case went through a redeploy that **changed only unrelated page documents**. It
     came back `Incompatible`;
   - a third went through a redeploy whose only change was **one date format on a dashboard page**. It came back
     `Incompatible`.
2. **The stored unit.** A BSON dump of the workflow document shows `PersistentId` on every
   activity and on every `UserTaskOutcome`, and on **none** of the condition outcomes.
3. **The runtime needs it.** `com.mendix.workflows-metamodel.jar` (11.13.0 runtime bundle)
   constructs `ModelBooleanConditionOutcome(id, value, persistentId, flow, container)`.
4. **The writer.** `workflow_write.go` on `main` 9509176: `conditionOutcomeToGen()` (line 649)
   returns all three outcome elements without calling `addFreshPersistentID(g)`. Its neighbours
   do call it: `userTaskOutcomeToGen` (line 639) and the `ParallelSplitOutcome` loop in
   `parallelSplitToGen` (line 573). The helper is at line 778.

### Fix (upstream)

Add one line in each of the three cases, before `return g`:

```go
addFreshPersistentID(g)
```

`Workflows$BooleanConditionOutcome.PersistentID` is already declared in
`generated/metamodel/types.go`, so no metamodel change is needed.

**Patch proven, 2026-09-27.** The ready-to-apply commit, with a regression test, is
`bug-logs/pending-github-issues/bug141-fix.patch` (`git am` on `main` 95091765). The test fails
on all three outcome types without the fix and passes with it; the `modelsdk` and
`modelsdk/canon` packages stay green. Field run, on the same card-disbursement model, with
v0.24.0 plus the three lines:
- **Stored unit:** condition outcomes carrying a `PersistentId` went from 0/30 to 30/30. Native
  `mx check`: 0 errors.
- **Runtime:** an instance paused at a user task after the decisions stayed `InProgress` across a
  restart with no model change. The released binary turns the same instance `Incompatible`
  (Evidence 1). After the restart it took its next REST call and ran to `Completed`
  (`NewOpening` → `AccountsOpened` → `ContractPrinted`).

**Re-running a workflow script does not re-mint IDs.** This was the open question; it is now
measured. Upstream's `canon.CarryPersistentIDs` pairs the rewritten unit with the stored one and
keeps the existing IDs. `create or replace workflow` with the patched binary kept all 54 IDs the
released binary had written and added the 30 new ones. A second re-run kept 84/84. So adopting
the fix costs one re-ID of the condition outcomes, on its first write: instances already past a
decision at that deploy go `Incompatible` once. The IDs are stable from then on.

### Workaround

None in MDL. There is no syntax that sets a `PersistentId`. Do not hand-patch the unit either:
that bypasses `exec.sh`'s gate, and the next `create or replace workflow` drops the patch. A
project may build mxcli with `bug141-fix.patch` and write its workflow scripts with that binary,
but only while no instances need to survive the one re-ID described above.

Until upstream ships the fix, plan for it:
- the app's workflow admin page lists **`Incompatible`** instances and gives an admin a way to
  handle them (abort, restart, or move them on with a jump-to);
- every screen that routes to an instance's task handles an instance that has no open task
  (open the case, not a dead end);
- a go-live plan either drains in-flight instances before each deploy or accepts the admin step.

Detection-gap register: `skills/learned-detection-gaps.md` (the row that cites BUG-141).

---

## BUG-151: `rest call … body $Var` sends the literal text `$Var`, not the variable's value

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `Body: $Body` describes as `Body: template {1} with ({1} = $Body)`; runtime sub-case, not retested on 2026-12-01, now passes: an after-startup microflow POST with `Body: $Body` reached a local listener as `BODY=[PAYLOAD-123]` (v0.34.0 and v0.35.0).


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

> **RESOLVED (FIXED on v0.35.0) — retested 2026-12-04 on mxcli v0.34.0 and v0.35.0 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: all 8 `drop ... if exists` report `skipped (if exists)`; `max($a, $b, $c)` passes; `DataSource: microflow Mod.DS()` parses and execs; a backslash literal is stored as typed under `mdl 1`; a variable declared inside a `while` body works inside the loop; `alter page set Url` works and is listed in `syntax page.alter`; `mx check` 0 errors (v0.34.0 and v0.35.0). Using a loop-declared variable after the loop is a different defect (BUG-DRAFT-loop-variable-out-of-scope-mxcli-check-gap).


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
